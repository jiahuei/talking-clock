import assert from "node:assert/strict";
import test from "node:test";
import {
  clockPhrase,
  collectDue,
  Countdown,
  digits,
  duration,
  makeSnooze,
  nextAlarm,
  nextClock,
  readAlarms,
  removeAlarm,
  saveAlarm,
} from "../web/core.js";

process.env.TZ = "America/New_York";
const sunday = new Date(2026, 0, 4, 6, 59).getTime();
const alarm = { id: "a", label: "Test", time: "07:00", days: [0], enabled: true, voice: true, snooze: 9, cadence: 60 };

/** Ensures the time phrase matches the iOS wording, including transitions at quarter to. */
test("spoken time and display", () => {
  const at = (h, m) => new Date(2026, 0, 1, h, m);
  assert.equal(clockPhrase(at(0, 0)), "It's twelve o'clock at night.");
  assert.equal(clockPhrase(at(7, 5), false), "Seven oh five in the morning.");
  assert.equal(clockPhrase(at(11, 45)), "It's quarter to twelve in the afternoon.");
  assert.equal(clockPhrase(at(16, 45)), "It's quarter to five in the evening.");
  assert.equal(clockPhrase(at(23, 45)), "It's quarter to twelve at night.");
  assert.equal(clockPhrase(at(16, 15)), "It's quarter past four in the afternoon.");
  assert.equal(clockPhrase(at(21, 30)), "It's half past nine at night.");
});

/** Checks that intervals use the next boundary, including midnight and the repeated hour. */
test("wall clock announcements", () => {
  const now = new Date(2026, 0, 1, 23, 55).getTime();
  for (const minutes of [5, 15, 30, 60]) assert.equal(nextClock(now, minutes), now + 300000);
  assert.equal(nextClock(now, 0), null);
  assert.equal(nextClock(Date.parse("2026-11-01T01:59:59-04:00"), 15), Date.parse("2026-11-01T01:00:00-05:00"));
});

/** Ensures pause and resume preserve sub-second time and speech excludes start and finish. */
test("countdown deadlines and announcements", () => {
  const timer = new Countdown(300);
  timer.start(0);
  assert.equal(timer.nextAnnouncement(0, 60), 60000);
  assert.equal(timer.nextAnnouncement(0, 300), null);
  timer.pause(54500);
  assert.equal(timer.remaining(80000), 245500);
  assert.equal(timer.nextAnnouncement(80000, 60), null);
  timer.start(90000);
  assert.equal(timer.nextAnnouncement(90000, 30), 95500);
  assert.equal(timer.remaining(340000), 0);
  timer.pause(340000);
  assert.equal(timer.state, "Done");
  timer.start(350000);
  assert.equal(timer.remaining(350000), 300000);
  timer.reset(1);
  assert.equal(timer.state, "Ready");
  assert.equal(digits(1), "0:01");
  assert.equal(digits(86399), "23:59:59");
  assert.equal(duration(3661), "one hour one minute one second");
});

/** Covers next-valid time, first repeated time and week rollover for local alarms. */
test("calendar scheduling", () => {
  assert.equal(nextAlarm("02:30", [0], new Date(2026, 2, 8).getTime()), new Date(2026, 2, 8, 3).getTime());
  assert.equal(nextAlarm("01:30", [0], new Date(2026, 10, 1).getTime()), Date.parse("2026-11-01T01:30:00-04:00"));
  assert.equal(nextAlarm("07:00", [0], sunday + 60000), new Date(2026, 0, 11, 7).getTime());
});

/** Ensures reopening after a missed alarm never re-arms it for tomorrow. */
test("retire missed one-shots and snoozes once", () => {
  const records = saveAlarm([], { ...alarm, days: [] }, sunday);
  const { due, updated } = collectDue(records, sunday + 100000);
  assert.equal(due.length, 1);
  assert.equal(updated[0].enabled, false);
  const snooze = makeSnooze(due[0], sunday + 100000);
  assert.equal(snooze.next, sunday + 640000);
  const result = collectDue([...updated, snooze], snooze.next);
  assert.deepEqual(result.due, [snooze]);
  assert.deepEqual(result.updated, updated);
  assert.deepEqual(collectDue(result.updated, snooze.next + 1000).due, []);
});

/** Checks that edits and snooze cancellation respect the parent's weekly schedule. */
test("snooze keeps the repeat schedule and is removed on disable or deletion", () => {
  const { due, updated } = collectDue(saveAlarm([], alarm, sunday), sunday + 60000);
  const child = makeSnooze(due[0], sunday + 60000);
  const records = [...updated, child];
  assert.equal(updated[0].next, new Date(2026, 0, 11, 7).getTime());
  assert.equal(makeSnooze(child, child.next).parentId, alarm.id);
  assert.deepEqual(removeAlarm(records, child.id), updated);
  assert.deepEqual(removeAlarm(records, alarm.id), []);
  assert.ok(saveAlarm(records, { ...alarm, label: "Edited" }, sunday + 60000).includes(child));
  assert.equal(saveAlarm(records, { ...alarm, enabled: false }, sunday).length, 1);
});

/** Protects persisted alarm data against malformed or unsupported schedules. */
test("local storage round-trip and invalid data", () => {
  const records = saveAlarm([], alarm, sunday);
  assert.deepEqual(readAlarms(null), []);
  assert.deepEqual(readAlarms(JSON.stringify(records)), records);
  for (const invalid of ["{}", '""', "[", "null", "[null]"]) assert.throws(() => readAlarms(invalid));
  for (const invalid of [{ snooze: 1 }, { snooze: 16 }, { time: "24:00" }, { cadence: 0 }, { days: [7] }, { next: null }]) {
    assert.throws(() => readAlarms(JSON.stringify([{ ...records[0], ...invalid }])));
  }
});
