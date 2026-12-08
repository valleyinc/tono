// In-browser stand-in for the Rust core, so the UI can be previewed without Tauri
// (open desktop/ui through any static server). Not shipped logic: the real rules live in src-tauri/src.
import { response } from "./curve.js";

const freqs = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];
const presets = [
  ["flat", "Original", [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]], ["bassBoost", "Bass Boost", [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]],
  ["bassMax", "Deep Bass", [9, 8, 6, 3, 0, -1, -1, 0, 0, 0]], ["trebleBoost", "Treble Boost", [0, 0, 0, 0, 0, 1, 2, 4, 5, 6]],
  ["loudness", "Low Volume", [5, 4, 1, 0, -1, 0, -1, 1, 4, 3]], ["vocal", "Vocal", [-2, -2, -1, 1, 3, 4, 3, 2, 0, -1]],
  ["podcast", "Podcasts & Videos", [-5, -4, -1, 1, 3, 4, 4, 2, 0, -2]], ["rock", "Rock", [5, 4, 2, -1, -2, -1, 2, 3, 4, 4]],
  ["pop", "Pop", [-1, 1, 3, 4, 3, 0, -1, -1, 0, 1]], ["electronic", "Electronic", [6, 5, 2, 0, -2, 0, 1, 2, 4, 5]],
  ["hipHop", "Hip-Hop", [6, 5, 2, 3, -1, -1, 1, 0, 2, 3]], ["jazz", "Jazz", [3, 2, 1, 2, -1, -1, 0, 1, 2, 3]],
  ["classical", "Classical", [4, 3, 2, 1, -1, -1, 0, 2, 3, 4]],
].map(([id, name, gains]) => ({ id, name, gains, custom: false }));
const weights = {
  bass: [1, 1, 0.7, 0.3, 0, 0, 0, 0, 0, 0], voice: [0, 0, 0, 0.2, 0.5, 0.9, 1, 0.6, 0, 0], treble: [0, 0, 0, 0, 0, 0, 0.2, 0.6, 1, 1],
};
const s = { enabled: true, gains: [...presets[1].gains], preamp: 0, autoHeadroom: true, bypass: false,
            preset: "bassBoost", customPresets: [], output: null };
const outputs = [{ id: "usb", name: "USB Headphones" }, { id: "hdmi", name: "HDMI / DisplayPort" }];
const clamp = (v) => Math.max(-12, Math.min(12, v));
const tone = (id) => weights[id].reduce((a, w, i) => a + w * s.gains[i], 0) / weights[id].reduce((a, w) => a + w, 0);

function view() {
  const all = [...presets, ...s.customPresets];
  const boost = Math.max(0, ...response(freqs, s.gains, 96).map(([, db]) => db));
  return {
    settings: structuredClone(s), presets: all, frequencies: freqs, outputs, systemOutput: "USB Headphones",
    availability: { ready: true, message: null, helpUrl: null, canChooseOutput: true },
    running: s.enabled, effectivePreamp: s.bypass ? 0 : s.preamp - (s.autoHeadroom ? boost : 0),
    tones: ["bass", "voice", "treble"].map(tone), error: null,
  };
}

const commands = {
  get_view: () => {},
  set_enabled: ({ on }) => { s.enabled = on; },
  set_output: ({ id }) => { s.output = id; },
  set_gain: ({ band, db }) => { s.gains[band] = clamp(db); s.preset = null; },
  set_tone: ({ control, db }) => {
    const w = weights[control], k = w.reduce((a, x) => a + x, 0) / w.reduce((a, x) => a + x * x, 0);
    const delta = (clamp(db) - tone(control)) * k;
    s.gains = s.gains.map((g, i) => (w[i] ? clamp(Math.round((g + delta * w[i]) * 2) / 2) : g));
    s.preset = null;
  },
  apply_preset: ({ id }) => {
    const p = [...presets, ...s.customPresets].find((x) => x.id === id);
    if (p) { s.gains = [...p.gains]; s.preset = id; s.bypass = false; }
  },
  save_preset: ({ name }) => {
    s.customPresets = s.customPresets.filter((p) => p.id !== name);
    s.customPresets.push({ id: name, name, gains: [...s.gains], custom: true });
    s.preset = name;
  },
  delete_preset: ({ id }) => { s.customPresets = s.customPresets.filter((p) => p.id !== id); },
  set_preamp: ({ db }) => { s.preamp = clamp(db); },
  set_auto_headroom: ({ on }) => { s.autoHeadroom = on; },
  set_bypass: ({ on }) => { s.bypass = on; },
  open_help: () => {},
};

export async function invoke(cmd, args) {
  commands[cmd](args ?? {});
  return view();
}
