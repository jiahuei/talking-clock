import { clockPhrase, collectDue, makeSnooze, readAlarms, removeAlarm, saveAlarm } from "./core.js";
import { enableSound, message, play, playing, stopSound } from "./audio.js";

const $ = (selector) => document.querySelector(selector);
const editor = $("#editor");
const form = $("#editor form");
const fields = form.elements;
const confirmation = $("#confirm");
const dayNames = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
const timeFormat = new Intl.DateTimeFormat(undefined, { hour: "numeric", minute: "2-digit" });
const storageKey = "talking-clock:alarms:v1:" + new URL(".", location.href).pathname;
let alarms = [];
let editing;
let storageFailed = false;

export function displayTime(alarm) {
  const [hours, minutes] = alarm.time.split(":").map(Number);
  return new Date(2001, 0, 1, hours, minutes);
}

function alarmTime(alarm) {
  return timeFormat.format(displayTime(alarm));
}

export function alarmSound(alarm, source) {
  const label = alarm.label ? " " + alarm.label + (/[.!?]$/.test(alarm.label) ? "" : ".") : "";
  play(source, alarm.voice ? clockPhrase(displayTime(alarm)) + label : "", true);
}

function repeatOption(days) {
  return [...fields.repeat.options].find((option) => option.value === days.join(""));
}

function description(alarm) {
  const repeat = repeatOption(alarm.days)?.text ?? alarm.days.map((d) => dayNames[d].slice(0, 3)).join(", ");
  return (alarm.label || "Alarm") + ", " + repeat;
}

function renderAlarms() {
  const list = $("#alarms");
  list.replaceChildren();
  const parents = alarms.filter((a) => !a.parentId).sort((a, b) => a.time.localeCompare(b.time));
  $("#empty").hidden = parents.length !== 0 || storageFailed;
  $("#add").disabled = storageFailed;
  for (const alarm of parents) {
    const row = $("#alarm-row").content.firstElementChild.cloneNode(true);
    const edit = row.querySelector(".edit");
    edit.querySelector("span").textContent = alarmTime(alarm);
    edit.querySelector("small").textContent = description(alarm);
    edit.onclick = () => openEditor(alarm);
    const toggle = row.querySelector("input");
    toggle.setAttribute("aria-label", (alarm.label || "Alarm") + " at " + alarmTime(alarm));
    toggle.checked = alarm.enabled;
    toggle.onchange = () => {
      if (toggle.checked) enableSound();
      if (!persist(saveAlarm(alarms, { ...alarm, enabled: toggle.checked }, Date.now()))) toggle.checked = alarm.enabled;
    };
    row.querySelector(".delete").onclick = () => confirmRemoval(alarm);
    for (const child of alarms.filter((a) => a.parentId === alarm.id)) {
      const snooze = document.createElement("div");
      snooze.className = "snoozed row";
      const cancel = document.createElement("button");
      cancel.textContent = "Cancel snooze";
      cancel.onclick = () => confirmRemoval(child);
      snooze.append("Snoozed until " + alarmTime(child), cancel);
      row.append(snooze);
    }
    list.append(row);
  }
  if (!alarms.some((a) => a.enabled)) $("#unlock").hidden = true;
  showNextAlarm(Date.now());
}

export function showNextAlarm(now) {
  const upcoming = alarms.filter((a) => a.enabled).sort((a, b) => a.next - b.next)[0];
  $("#next-alarm").hidden = !alarms.length;
  $("#upcoming").textContent = upcoming ? timeFormat.format(upcoming.next) : "None";
  if (!upcoming) {
    $("#details").textContent = "Turn on an alarm below";
    return;
  }
  const minutes = Math.max(1, Math.ceil((upcoming.next - now) / 60000));
  const remaining = minutes < 60 ? minutes + " min" : Math.floor(minutes / 60) + " hr" + (minutes % 60 ? " " + (minutes % 60) + " min" : "");
  $("#details").textContent = (upcoming.label || "Alarm") + (upcoming.parentId ? ", snoozed" : "") + ", in " + remaining;
}

function persist(updated) {
  if (storageFailed) return false;
  try {
    localStorage.setItem(storageKey, JSON.stringify(updated));
  } catch {
    message("Couldn’t save alarms. Check this site’s storage permissions and free space.");
    return false;
  }
  alarms = updated;
  renderAlarms();
  return true;
}

export function takeDueAlarms(now) {
  const { due, updated } = collectDue(alarms, now);
  if (due.length && !persist(updated)) {
    // Even if storage fills up, don't sound the same occurrence on every tick.
    alarms = updated;
    renderAlarms();
  }
  return due;
}

export function snooze(alarm) {
  return persist([...alarms, makeSnooze(alarm, Date.now())]);
}

function load() {
  try {
    alarms = readAlarms(localStorage.getItem(storageKey));
    storageFailed = false;
  } catch {
    storageFailed = true;
  }
  $("#storage-error").textContent = storageFailed ? "Couldn’t read saved alarms. Changes are disabled to preserve your data." : "";
  if (takeDueAlarms(Date.now()).length) message("An alarm was missed while this page was closed.");
  renderAlarms();
  $("#unlock").hidden = !alarms.some((a) => a.enabled);
}

function confirmRemoval(alarm) {
  const child = !!alarm.parentId;
  $("#confirm-title").textContent = child ? "Cancel the " + alarmTime(alarm) + " snooze?" : "Delete " + alarmTime(alarm) + " alarm?";
  $("#confirm p").textContent = child ? "Only this snooze will be cancelled. The original alarm keeps its settings." : description(alarm);
  $("#keep").textContent = child ? "Keep snooze" : "Cancel";
  $("#remove").textContent = child ? "Cancel snooze" : "Delete alarm";
  confirmation.returnValue = "";
  confirmation.onclose = () => {
    if (confirmation.returnValue === "remove") persist(removeAlarm(alarms, alarm.id));
  };
  confirmation.showModal();
}

function setDays(days) {
  for (const button of $("#days").children) button.setAttribute("aria-pressed", days.includes(Number(button.value)));
  fields.repeat.value = repeatOption(days)?.value ?? "custom";
}

function selectedDays() {
  return [...document.querySelectorAll("#days [aria-pressed=true]")].map((button) => Number(button.value));
}

function openEditor(alarm) {
  editing = alarm;
  form.reset();
  $("#editor-title").textContent = alarm ? "Edit alarm" : "New alarm";
  if (alarm) {
    for (const name of ["time", "label", "snooze", "cadence"]) fields[name].value = alarm[name];
    fields.enabled.checked = alarm.enabled;
    fields.voice.checked = alarm.voice;
  }
  setDays(alarm?.days ?? []);
  fields.cadence.closest("label").hidden = !fields.voice.checked;
  $("#editor .error").textContent = "";
  editor.showModal();
}

function draft() {
  return {
    id: editing?.id ?? crypto.randomUUID(),
    time: fields.time.value,
    label: fields.label.value.trim(),
    days: selectedDays(),
    enabled: fields.enabled.checked,
    voice: fields.voice.checked,
    cadence: Number(fields.cadence.value),
    snooze: Number(fields.snooze.value),
  };
}

for (const [i, name] of dayNames.entries()) {
  const button = document.createElement("button");
  button.type = "button";
  button.value = i;
  button.textContent = name.slice(0, 2);
  button.setAttribute("aria-label", name);
  button.onclick = () => {
    button.setAttribute("aria-pressed", button.getAttribute("aria-pressed") !== "true");
    setDays(selectedDays());
  };
  $("#days").append(button);
}
fields.repeat.onchange = () => setDays([...fields.repeat.value].map(Number));
fields.voice.onchange = () => {
  fields.cadence.closest("label").hidden = !fields.voice.checked;
};
$("#add").onclick = $("#create").onclick = () => openEditor();
$("#unlock").onclick = () => {
  message("");
  enableSound();
};
$("#preview").onclick = () => {
  if (playing === "preview") return stopSound();
  if (!form.reportValidity()) return;
  enableSound();
  alarmSound(draft(), "preview");
};
editor.onclose = () => {
  if (playing === "preview") stopSound();
};
form.onsubmit = (event) => {
  event.preventDefault();
  const alarm = draft();
  if (alarm.enabled) enableSound();
  if (persist(saveAlarm(alarms, alarm, Date.now()))) editor.close();
};
window.addEventListener("storage", (event) => {
  if (event.key === storageKey || event.key === null) load();
});
load();
