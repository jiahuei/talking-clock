import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { buildSite, commentPreviews, sources } from "../scripts/pages.mjs";

const repository = "test/clock";
const sha = "a".repeat(40);

/** Ensures only same-repository PR heads are included, even on a main or close event. */
test("snapshot selection excludes forks and missing repositories", () => {
  const request = (path) =>
    path.startsWith("git/")
      ? [{ object: { sha } }]
      : [
          { number: 1, head: { repo: { full_name: repository }, sha } },
          { number: 2, head: { repo: { full_name: "test/fork" }, sha } },
          { number: 3, head: { repo: null, sha } },
        ];
  assert.deepEqual(sources(repository, request), { main: sha, previews: [{ number: 1, sha }] });
  assert.throws(() => sources(repository, () => [{ object: { sha: "main" }, head: {} }]), /Invalid source/);
});

/** Exercises real Git blobs, nested binary assets, missing sites, unsafe links and preview cleanup. */
test("each deployment contains only web files from the selected snapshots", (t) => {
  const repo = mkdtempSync(join(tmpdir(), "clock-sources-"));
  t.after(() => rmSync(repo, { recursive: true, force: true }));
  const git = (...args) => execFileSync("git", args, { cwd: repo, encoding: "utf8" }).trim();
  git("init", "-q");
  writeFileSync(join(repo, "README.md"), "Private to repo");
  git("add", "README.md");
  const beforeWeb = git("write-tree");
  mkdirSync(join(repo, "web/fonts"), { recursive: true });
  const binary = Buffer.from([0, 1, 2, 255]);
  writeFileSync(join(repo, "web/fonts/test.woff2"), binary);
  function snapshot(text) {
    writeFileSync(join(repo, "web/index.html"), text);
    git("add", "web");
    return git("write-tree");
  }
  const main = snapshot("main");
  const first = { number: 1, sha: snapshot("first") };
  const second = { number: 2, sha: snapshot("second") };
  symlinkSync("../README.md", join(repo, "web/link"));
  const unsafe = { number: 3, sha: snapshot("unsafe") };
  const site = () => mkdtempSync(join(repo, "output-"));
  assert.throws(() => buildSite(repo, site(), { main, previews: [{ number: "invalid", sha: first.sha }] }), /Invalid PR number/);
  assert.throws(() => buildSite(repo, site(), { main: unsafe.sha, previews: [] }), /Unsafe web entry/);
  const initial = site();
  assert.deepEqual(buildSite(repo, initial, { main: beforeWeb, previews: [first] }), [first]);
  assert.ok(existsSync(join(initial, "index.html")));
  const all = site();
  assert.deepEqual(buildSite(repo, all, { main, previews: [first, second, unsafe, { number: 4, sha: beforeWeb }] }), [first, second]);
  assert.equal(readFileSync(join(all, "index.html"), "utf8"), "main");
  assert.equal(readFileSync(join(all, "pr-preview/1/index.html"), "utf8"), "first");
  assert.equal(readFileSync(join(all, "pr-preview/2/index.html"), "utf8"), "second");
  assert.deepEqual(readFileSync(join(all, "pr-preview/2/fonts/test.woff2")), binary);
  for (const path of ["README.md", "web", "pr-preview/3", "pr-preview/4"]) assert.ok(!existsSync(join(all, path)));
  const closed = site();
  buildSite(repo, closed, { main, previews: [second] });
  assert.ok(!existsSync(join(closed, "pr-preview/1")));
  assert.ok(existsSync(join(closed, "pr-preview/2/index.html")));
});

/** Verifies one bot comment per deployed PR, no duplicate writes and cleanup of stale links. */
test("comments track actual deployed URLs and source revisions", () => {
  const comments = [],
    writes = [];
  function request(path, method, body) {
    if (!method) return comments;
    writes.push({ path, method, body });
    if (method === "POST")
      comments.push({ id: 42, user: { login: "github-actions[bot]" }, issue_url: "https://api.github.com/repos/test/clock/issues/7", body });
    else comments[0].body = body;
  }
  const deploy = (previews) => commentPreviews(request, "https://example.github.io/clock", previews);
  deploy([{ number: 7, sha }]);
  assert.equal(writes[0].path, "issues/7/comments");
  assert.match(writes[0].body, /https:\/\/example.github.io\/clock\/pr-preview\/7\//);
  comments.push({ ...comments[0], id: 43, user: { login: "someone-else" } }, { ...comments[0], id: 44, body: "Unrelated bot comment" });
  deploy([{ number: 7, sha }]);
  assert.equal(writes.length, 1);
  deploy([{ number: 7, sha: "b".repeat(40) }]);
  assert.match(writes[1].body, /b{40}/);
  deploy([]);
  deploy([]);
  assert.equal(writes.length, 3);
  assert.equal(writes[2].method, "PATCH");
  assert.equal(writes[2].path, "issues/comments/42");
  assert.doesNotMatch(writes[2].body, /https:/);
});
