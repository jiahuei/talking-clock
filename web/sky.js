// Rounded sRGB stops from the Halo Ramp sky palette (PR #10), including the softened twilight colors.
// Each row holds the minute, top and bottom colors, then the three pools of light.
const night = ["#0e1730", "#0b1226", "#1f4a5e9e", "#3b357080", "#1a3e567a"];
const day = ["#eef5fb", "#e8f1f8", "#cfe6fa", "#e3f4ec", "#d9ecf7cc"];
const sky = [
  [0, ...night],
  [280, ...night],
  [310, "#202138", "#292640", "#5e54848c", "#815a7b66", "#a16f7666"],
  [340, "#3b3455", "#6a4c65", "#ab798580", "#74699e73", "#d09d8e99"],
  [360, "#e0c0b3", "#d7a99e", "#eaceb2cc", "#daaeb3b3", "#c4bad899"],
  [420, "#fbefea", "#f4e4e6", "#f9d9cf", "#e4ddf7", "#f6d6d0cc"],
  [510, ...day],
  [960, ...day],
  [1020, "#f7ecf1", "#f1e2ea", "#f6d2dd", "#dcd6f2", "#f3d5d0cc"],
  [1080, "#e1c8bf", "#d6aca3", "#e7c6a5cc", "#cf979f99", "#b7a9cc99"],
  [1120, "#c79a96", "#b98185", "#e1b79a99", "#c487938c", "#9e86b380"],
  [1140, "#443758", "#5c4159", "#b37b8773", "#6a609580", "#c48c7d59"],
  [1185, "#24233c", "#1e1f34", "#504d7b80", "#35485180", "#79566e4d"],
  [1260, ...night],
  [1440, ...night],
];

export function updateSky(date, dark) {
  const minute = date.getHours() * 60 + date.getMinutes();
  const index = sky.findIndex(([stop]) => stop > minute);
  const from = sky[index - 1],
    to = sky[index];
  const fraction = (minute - from[0]) / (to[0] - from[0]);
  const weight = 100 * fraction ** 2 * (3 - 2 * fraction);
  const root = document.documentElement;
  root.classList.toggle("night", dark || minute < 351 || minute >= 1129);
  ["top", "bottom", "light1", "light2", "light3"].forEach((name, i) => {
    let color = "color-mix(in oklch, " + from[i + 1] + ", " + to[i + 1] + " " + weight + "%)";
    if (dark) color = "color-mix(in srgb, #040812, " + color + (i < 2 ? " 3%)" : " 16%)");
    root.style.setProperty("--" + name, color);
  });
}
