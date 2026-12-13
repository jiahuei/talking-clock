let context;
let tones;
let pending;
let utterance;
export let playing = null;

export function message(text) {
  const target =
    document.querySelector("#alert[open] .error") ?? document.querySelector("#editor[open] .error") ?? document.querySelector("main > .error");
  target.textContent = text;
}

// Resume from a user gesture (save, enable, preview or start), before any timed playback.
export function enableSound() {
  if (!window.AudioContext) {
    message("This browser cannot play chimes.");
    return;
  }
  context ??= new AudioContext();
  context
    .resume()
    .then(() => {
      document.querySelector("#unlock").hidden = context.state === "running";
    })
    .catch(() => message("Allow audio for this site and try again."));
}

export function chime() {
  if (context?.state !== "running") {
    message("Sound is blocked. Enable audio for this site.");
    return;
  }
  tones = context.createGain();
  tones.connect(context.destination);
  // The two notes and their spacing match the prepared iOS chime.
  for (const [delay, frequency] of [
    [0, 880],
    [0.4, 660],
  ]) {
    const start = context.currentTime + delay;
    const note = context.createOscillator();
    note.frequency.value = frequency;
    const envelope = context.createGain();
    envelope.gain.setValueAtTime(0, start);
    envelope.gain.linearRampToValueAtTime(0.2, start + 0.06);
    envelope.gain.exponentialRampToValueAtTime(0.001, start + 0.3);
    note.connect(envelope).connect(tones);
    note.start(start);
    note.stop(start + 0.31);
  }
}

function setPlaying(source) {
  playing = source;
  const saying = source === "clock";
  document.querySelector("#face").classList.toggle("speaking", saying);
  document.querySelector("#say").classList.toggle("stopping", saying);
  document.querySelector("#say span").textContent = saying ? "Stop" : "Say the time";
  document.querySelector("#preview").textContent = source === "preview" ? "Stop preview" : "Preview sound";
}

export function stopSound() {
  clearTimeout(pending);
  tones?.disconnect();
  utterance = null;
  window.speechSynthesis?.cancel();
  setPlaying(null);
}

export function play(source, text, withChime = false) {
  stopSound();
  message("");
  setPlaying(source);
  if (withChime) chime();

  function speak() {
    if (!text) return setPlaying(null);
    const synth = window.speechSynthesis;
    if (!synth) {
      message("Speech is unavailable in this browser. Try a browser with English text-to-speech.");
      return setPlaying(null);
    }
    const request = new SpeechSynthesisUtterance(text);
    utterance = request;
    request.lang = "en-US";
    const local = synth.getVoices().find((voice) => voice.localService && /^en[-_]/i.test(voice.lang));
    if (local) request.voice = local;
    request.onend = request.onerror = (event) => {
      if (request !== utterance) return;
      if (event.error) message("Couldn’t speak. Check sound permissions and the installed English voices.");
      setPlaying(null);
    };
    synth.speak(request);
  }
  if (withChime) pending = setTimeout(speak, 800);
  else speak();
}
