import { execFileSync } from "node:child_process";
import { appendFileSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";

const marker = "<!-- talking-clock-pages-preview -->";

function api(path, method, body) {
  const args = ["api", `repos/${process.env.GITHUB_REPOSITORY}/${path}`];
  if (method) args.push("--method", method, "--input", "-");
  else args.push("--paginate", "--slurp");
  const result = execFileSync("gh", args, { input: method ? JSON.stringify({ body }) : undefined, maxBuffer: 32 * 1024 * 1024 });
  if (!method) return JSON.parse(result).flat();
}

export function sources(repository, request) {
  const [main] = request("git/ref/heads/main");
  const previews = request("pulls?state=open&per_page=100")
    .filter((pr) => pr.head.repo?.full_name === repository)
    .map((pr) => ({ number: pr.number, sha: pr.head.sha }));
  for (const sha of [main.object.sha, ...previews.map((p) => p.sha)]) {
    if (!/^[0-9a-f]{40}$/.test(sha)) throw new Error("Invalid source commit");
  }
  return { main: main.object.sha, previews };
}

function git(repo, ...args) {
  return execFileSync("git", args, { cwd: repo, maxBuffer: 32 * 1024 * 1024 });
}

function copyWeb(repo, sha, destination) {
  // Read blobs directly. Never check out, run, or follow links from a preview.
  const entries = git(repo, "ls-tree", "-rz", sha, "--", "web/").toString().split("\0").filter(Boolean);
  const files = entries.map((entry) => {
    const match = /^100(?:644|755) blob ([a-f0-9]+)\tweb\/(.+)$/.exec(entry);
    if (!match || match[2].split("/").some((part) => part.startsWith(".") || part.includes("\\")) || /^pr-preview(\/|$)/.test(match[2])) {
      throw new Error("Unsafe web entry in " + sha);
    }
    return { hash: match[1], path: match[2] };
  });
  if (!files.length) return false;
  if (!files.some((file) => file.path === "index.html")) throw new Error("Missing web/index.html in " + sha);
  for (const file of files) {
    const target = join(destination, file.path);
    mkdirSync(dirname(target), { recursive: true });
    writeFileSync(target, git(repo, "cat-file", "blob", file.hash));
  }
  return true;
}

export function buildSite(repo, site, { main, previews }) {
  if (!copyWeb(repo, main, site)) {
    // Allow the first web PR to be previewed before main contains web/.
    writeFileSync(join(site, "index.html"), "<!doctype html><title>Talking Clock</title><p>Talking Clock is not yet published on main.</p>");
  }
  return previews.filter(({ number, sha }) => {
    if (!Number.isSafeInteger(number) || number < 1) throw new Error("Invalid PR number");
    const directory = join(site, "pr-preview", String(number));
    try {
      return copyWeb(repo, sha, directory);
    } catch (error) {
      rmSync(directory, { recursive: true, force: true });
      console.warn("Skipping preview for PR #" + number + ": " + error.message);
      return false;
    }
  });
}

export function commentPreviews(request, pageURL, previews) {
  const previous = new Map();
  for (const comment of request("issues/comments?per_page=100")) {
    if (comment.user?.login === "github-actions[bot]" && comment.body?.startsWith(marker)) {
      previous.set(Number(comment.issue_url.split("/").pop()), comment);
    }
  }
  function update(comment, body) {
    if (comment.body !== body) request("issues/comments/" + comment.id, "PATCH", body);
  }
  for (const { number, sha } of previews) {
    const url = new URL(`pr-preview/${number}/`, pageURL.replace(/\/?$/, "/"));
    const body = `${marker}
[Open Talking Clock preview](${url}) for ${sha}

This link updates on new commits and expires when the pull request closes.`;
    const existing = previous.get(number);
    if (existing) update(existing, body);
    else request("issues/" + number + "/comments", "POST", body);
    previous.delete(number);
  }
  // Reconcile from the deployed artifact even if a close event was superseded.
  for (const comment of previous.values()) update(comment, marker + "\nThis preview is no longer published.");
}

if (import.meta.main) {
  const env = process.env;
  if (process.argv[2] === "build") {
    const refs = sources(env.GITHUB_REPOSITORY, api);
    const repo = process.cwd();
    git(repo, "fetch", "--depth=1", "--no-tags", "origin", refs.main, ...refs.previews.map((p) => p.sha));
    const site = join(mkdtempSync(join(tmpdir(), "talking-clock-")), "site");
    mkdirSync(site);
    const deployed = buildSite(repo, site, refs);
    appendFileSync(env.GITHUB_OUTPUT, "site=" + site + "\npreviews=" + JSON.stringify(deployed) + "\n");
    console.log("Packaged main and " + deployed.length + " PR previews.");
  } else if (process.argv[2] === "comment") {
    commentPreviews(api, env.PAGE_URL, JSON.parse(env.PREVIEWS));
  } else throw new Error("Expected build or comment");
}
