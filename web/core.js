// Match the English phrases in the Halo Ramp iOS design (PR #10).
const small =
  "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen".split(" ");
const tens = ["", "", "twenty", "thirty", "forty", "fifty"];

function words(n) {
  if (n < 20) return small[n];
  return tens[Math.floor(n / 10)] + (n % 10 ? "-" + small[n % 10] : "");
}

export function clockPhrase(date, introduction = true) {
  const m = date.getMinutes();
  const h = (date.getHours() + (m === 45 ? 1 : 0)) % 24;
  const hour = words(h % 12 || 12);
  const special = { 0: hour + " o'clock", 15: "quarter past " + hour, 30: "half past " + hour, 45: "quarter to " + hour };
  const time = special[m] ?? hour + (m < 10 ? " oh " : " ") + words(m);
  const period = h < 5 || h >= 21 ? "at night" : h < 12 ? "in the morning" : h < 17 ? "in the afternoon" : "in the evening";
  return (introduction ? "It's " + time : time[0].toUpperCase() + time.slice(1)) + " " + period + ".";
}

export function duration(seconds) {
  return [
    [Math.floor(seconds / 3600), "hour"],
    [Math.floor(seconds / 60) % 60, "minute"],
    [seconds % 60, "second"],
  ]
    .filter(([n]) => n)
    .map(([n, unit]) => words(n) + " " + unit + (n === 1 ? "" : "s"))
    .join(" ");
}

export function digits(seconds) {
  const parts = [Math.floor(seconds / 60) % 60, seconds % 60];
  if (seconds >= 3600) parts.unshift(Math.floor(seconds / 3600));
  return parts.map((n, i) => String(n).padStart(i ? 2 : 1, "0")).join(":");
}

export function nextClock(now, minutes) {
  if (!minutes) return null;
  const date = new Date(now);
  // Step in real minutes so the boundary remains local across a repeated hour.
  let next = now - date.getSeconds() * 1000 - date.getMilliseconds() + 60000;
  while (new Date(next).getMinutes() % minutes !== 0) next += 60000;
  return next;
}

export class Countdown {
  constructor(seconds = 300) {
    this.reset(seconds);
  }

  reset(seconds = this.seconds) {
    this.seconds = seconds;
    this.deadline = null;
    this.left = seconds * 1000;
    this.state = "Ready";
  }

  remaining(now) {
    return this.deadline === null ? this.left : Math.max(0, this.deadline - now);
  }

  start(now) {
    if (this.deadline !== null) return;
    this.deadline = now + (this.left || this.seconds * 1000);
    this.state = "Running";
  }

  pause(now) {
    if (this.deadline === null) return;
    this.left = this.remaining(now);
    this.deadline = null;
    this.state = this.left ? "Paused" : "Done";
  }

  nextAnnouncement(now, interval) {
    if (this.deadline === null) return null;
    const step = interval * 1000;
    const multiple = (Math.ceil(this.remaining(now) / step) - 1) * step;
    return multiple > 0 ? this.deadline - multiple : null;
  }
}

export function nextAlarm(time, days, now) {
  const [hour, minute] = time.split(":").map(Number);
  const date = new Date(now);
  for (let offset = 0; offset <= 7; offset++) {
    const next = new Date(date.getFullYear(), date.getMonth(), date.getDate() + offset, hour, minute);
    // Match AlarmCore's first valid minute after a spring-forward gap.
    if (next.getHours() !== hour) next.setMinutes(0);
    if (next > now && (!days.length || days.includes(next.getDay()))) return next.getTime();
  }
}

export function saveAlarm(alarms, alarm, now) {
  const next = alarm.enabled ? nextAlarm(alarm.time, alarm.days, now) : null;
  const others = alarms.filter((a) => a.id !== alarm.id && (alarm.enabled || a.parentId !== alarm.id));
  return [...others, { ...alarm, next }];
}

export function removeAlarm(alarms, id) {
  return alarms.filter((a) => a.id !== id && a.parentId !== id);
}

export function makeSnooze(alarm, now) {
  const next = now + alarm.snooze * 60000;
  const date = new Date(next);
  const time = [date.getHours(), date.getMinutes()].map((n) => String(n).padStart(2, "0")).join(":");
  return { ...alarm, id: crypto.randomUUID(), parentId: alarm.parentId ?? alarm.id, time, days: [], next };
}

// Advance each occurrence once before presenting it. Relaunch uses the same
// transition to retire missed one-shots without moving them to tomorrow.
export function collectDue(alarms, now) {
  const due = alarms.filter((a) => a.enabled && a.next <= now);
  let updated = alarms;
  for (const alarm of due) {
    if (alarm.parentId) updated = removeAlarm(updated, alarm.id);
    else updated = saveAlarm(updated, { ...alarm, enabled: alarm.days.length > 0 }, now);
  }
  return { due, updated };
}

export function readAlarms(json) {
  const records = JSON.parse(json ?? "[]");
  if (!Array.isArray(records)) throw new Error("Invalid alarm list");
  for (const a of records) {
    if (
      typeof a.id !== "string" ||
      (a.parentId !== undefined && typeof a.parentId !== "string") ||
      typeof a.label !== "string" ||
      typeof a.voice !== "boolean" ||
      typeof a.enabled !== "boolean" ||
      typeof a.time !== "string" ||
      !/^([01]\d|2[0-3]):[0-5]\d$/.test(a.time) ||
      ![30, 60, 120].includes(a.cadence) ||
      !Number.isInteger(a.snooze) ||
      a.snooze < 2 ||
      a.snooze > 15 ||
      !Array.isArray(a.days) ||
      !a.days.every((d) => Number.isInteger(d) && d >= 0 && d <= 6) ||
      (a.enabled ? !Number.isSafeInteger(a.next) : a.next !== null)
    )
      throw new Error("Invalid saved alarm");
  }
  return records;
}
