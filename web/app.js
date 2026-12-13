import { clockPhrase, Countdown, digits, duration, nextClock } from "./core.js";
import { alarmSound, displayTime, showNextAlarm, snooze, takeDueAlarms } from "./alarms.js";
import { chime, enableSound, play, playing, stopSound } from "./audio.js";
import { updateSky } from "./sky.js";

const $ = (selector) => document.querySelector(selector);
const dateFormat = new Intl.DateTimeFormat(undefined, { weekday: "long", month: "short", day: "numeric" });
const timeFormat = new Intl.DateTimeFormat(undefined, { hour: "numeric", minute: "2-digit" });
const scheme = matchMedia("(prefers-color-scheme: dark)");
const timer = new Countdown();
let clockInterval = 0;
let clockDue = null;
let timerInterval = 60;
let timerDue = null;
let lastMinute;
let lastSecond;
let customDuration = false;

function navigate() {
  const tool = ["alarm", "timer"].includes(location.hash.slice(1)) ? location.hash.slice(1) : "clock";
  for (const section of document.querySelectorAll("main section")) section.hidden = section.id !== tool;
  for (const link of document.querySelectorAll("nav a")) {
    if (link.hash === "#" + tool) link.setAttribute("aria-current", "page");
    else link.removeAttribute("aria-current");
  }
  scrollTo(0, 0);
}

for (const halo of document.querySelectorAll(".halo")) halo.prepend($("#ring").content.cloneNode(true));
for (const cancel of document.querySelectorAll(".cancel")) cancel.onclick = () => cancel.closest("dialog").close();
window.onhashchange = navigate;
$("#info").onclick = () => $("#about").showModal();
function theme(dark) {
  $("#theme").setAttribute("aria-pressed", dark);
  updateSky(new Date(), dark);
}
$("#theme").onclick = () => theme($("#theme").getAttribute("aria-pressed") !== "true");
scheme.onchange = () => theme(scheme.matches);
theme(scheme.matches);

function select(group, value) {
  for (const option of $(group).children) option.setAttribute("aria-pressed", option.value === String(value));
}

function drawTime(halo, date) {
  const parts = timeFormat.formatToParts(date);
  const time = parts
    .filter((p) => p.type !== "dayPeriod")
    .map((p) => p.value)
    .join("")
    .trim();
  const display = halo.querySelector(".digits");
  display.textContent = time;
  display.classList.toggle("long", time.length > 4);
  halo.querySelector("em").textContent = parts.find((p) => p.type === "dayPeriod")?.value.toLowerCase() ?? "";
}

function drawClock(date) {
  updateSky(date, $("#theme").getAttribute("aria-pressed") === "true");
  drawTime($("#face"), date);
  $("#date").textContent = dateFormat.format(date);
  $("#phrase").textContent = clockPhrase(date, false);
  $("#face").setAttribute("aria-label", "Hear the time. " + clockPhrase(date));
  $("#status svg").toggleAttribute("hidden", !!clockInterval);
  $("#next-speech").textContent = "Speaking is off";
  if (clockDue) {
    $("#next-speech").textContent = "Next at " + timeFormat.format(clockDue);
    const remaining = document.createElement("small");
    remaining.textContent = "in " + Math.ceil((clockDue - date) / 60000) + " min";
    $("#next-speech").append(remaining);
  }
  showNextAlarm(date.getTime());
}

$("#say").onclick = $("#face").onclick = () => {
  if (playing === "clock") stopSound();
  else play("clock", clockPhrase(new Date()));
};
for (const button of $("#frequency").children) {
  button.onclick = () => {
    clockInterval = Number(button.value);
    select("#frequency", clockInterval);
    clockDue = nextClock(Date.now(), clockInterval);
    if (!clockInterval && playing === "clock") stopSound();
    drawClock(new Date());
    drawProgress(new Date());
  };
}

function drawProgress(date) {
  const progress = clockDue ? 1 - (clockDue - date) / (clockInterval * 60000) : date.getSeconds() / 60;
  $("#face").style.setProperty("--progress", progress);
}

function drawCountdown(now) {
  const remaining = timer.remaining(now);
  $("#timer .halo").style.setProperty("--progress", remaining / (timer.seconds * 1000));
  $("#countdown").textContent = digits(Math.ceil(remaining / 1000));
  $("#countdown").classList.toggle("long", remaining > 3599000);
}

function drawTimer(now) {
  drawCountdown(now);
  $("#state").textContent = timer.state;
  $("#total").textContent = "of " + duration(timer.seconds);
  $("#start").textContent = { Ready: "Start", Running: "Pause", Paused: "Resume", Done: "Restart" }[timer.state];
  for (const button of $("#presets").children) button.disabled = timer.state === "Running";
}

function reset(seconds = timer.seconds) {
  if (playing === "timer") stopSound();
  timer.reset(seconds);
  timerDue = null;
  select("#presets", customDuration ? "custom" : seconds);
  drawTimer(Date.now());
}

$("#reset").onclick = () => reset();
$("#start").onclick = () => {
  const now = Date.now();
  if (timer.state === "Running") {
    timer.pause(now);
    if (playing === "timer") stopSound();
    if (timer.state === "Done") ring(null);
  } else {
    enableSound();
    timer.start(now);
  }
  timerDue = timer.nextAnnouncement(now, timerInterval);
  drawTimer(now);
};
for (const button of $("#interval").children) {
  button.onclick = () => {
    timerInterval = Number(button.value);
    select("#interval", timerInterval);
    timerDue = timer.nextAnnouncement(Date.now(), timerInterval);
  };
}

const custom = $("#custom form");
const { hours, minutes, seconds } = custom.elements;
for (const preset of $("#presets").children) {
  preset.onclick = () => {
    if (preset.value === "custom") {
      hours.value = Math.floor(timer.seconds / 3600);
      minutes.value = Math.floor(timer.seconds / 60) % 60;
      seconds.value = timer.seconds % 60;
      seconds.setCustomValidity("");
      $("#custom").showModal();
    } else {
      customDuration = false;
      reset(Number(preset.value));
    }
  };
}
custom.oninput = () => seconds.setCustomValidity("");
custom.onsubmit = (event) => {
  event.preventDefault();
  const total = Number(hours.value) * 3600 + Number(minutes.value) * 60 + Number(seconds.value);
  if (!total) {
    seconds.setCustomValidity("Choose at least one second.");
    seconds.reportValidity();
    return;
  }
  customDuration = true;
  reset(total);
  $("#custom").close();
};

// Modal alerts share one audio channel. Keep simultaneous occurrences until each is answered.
const alerts = [];
const ringing = $("#alert");
let repeatSound;
let repeatVoice;

function ring(alarm) {
  alerts.push(alarm);
  if (alerts.length === 1) presentAlert();
}

function presentAlert() {
  const alarm = alerts[0];
  $("#alert-title").textContent = alarm ? "Alarm" : "Time’s up";
  if (alarm) drawTime($("#alert .halo"), displayTime(alarm));
  else {
    $("#alert .digits").textContent = "0:00";
    $("#alert em").textContent = "";
  }
  $("#alert .halo").style.setProperty("--progress", 1);
  $("#alert-label").textContent = alarm?.label || "";
  $("#snooze").hidden = !alarm;
  ringing.showModal();
  if (alarm) {
    $("#snooze").textContent = "Snooze " + alarm.snooze + " min";
    alarmSound(alarm, "alarm");
    if (alarm.voice) repeatVoice = setInterval(() => alarmSound(alarm, "alarm"), alarm.cadence * 1000);
  } else play("alarm", "Time's up.", true);
  repeatSound = setInterval(() => {
    if (!playing) chime();
  }, 5000);
}

function dismiss() {
  clearInterval(repeatSound);
  clearInterval(repeatVoice);
  stopSound();
  ringing.close();
  alerts.shift();
  if (alerts.length) presentAlert();
}
ringing.oncancel = (event) => event.preventDefault();
$("#stop").onclick = dismiss;
$("#snooze").onclick = () => {
  if (snooze(alerts[0])) dismiss();
};

function tick() {
  const now = Date.now();
  const date = new Date(now);
  for (const alarm of takeDueAlarms(now)) ring(alarm);
  if (timer.deadline !== null && timer.deadline <= now) {
    timer.pause(now);
    timerDue = null;
    drawTimer(now);
    ring(null);
  }
  // A suspended tab must not replay stale interval speech over the current time.
  if (timerDue && timerDue <= now) {
    if (!alerts.length && !playing && now - timerDue < 2000) play("timer", duration((timer.deadline - timerDue) / 1000) + " left.");
    timerDue = timer.nextAnnouncement(now, timerInterval);
  }
  if (clockDue && clockDue <= now) {
    if (!alerts.length && !playing && now - clockDue < 2000) play("clock", clockPhrase(date));
    clockDue = nextClock(now, clockInterval);
  }
  if (lastMinute !== Math.floor(now / 60000)) {
    lastMinute = Math.floor(now / 60000);
    drawClock(date);
  }
  if (lastSecond !== Math.floor(now / 1000)) {
    lastSecond = Math.floor(now / 1000);
    drawProgress(date);
  }
  if (timer.deadline !== null) drawCountdown(now);
}

navigate();
select("#frequency", clockInterval);
select("#interval", timerInterval);
select("#presets", timer.seconds);
drawTimer(Date.now());
tick();
setInterval(tick, 250);
