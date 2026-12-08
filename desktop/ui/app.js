// Tono UI: renders the `View` the Rust core returns and sends every change back as a command.
import { Curve, miniPath } from "./curve.js";

const invoke = window.__TAURI__?.core.invoke ?? (await import("./mock.js")).invoke; // mock = browser preview
const $ = (id) => document.getElementById(id);
const fmt = (db) => (db > 0.05 ? "+" : db < -0.05 ? "−" : "") + Math.abs(db).toFixed(Math.abs(db) % 1 ? 1 : 0);
const fmtDB = (db) => `${fmt(db)} dB`;
const hz = (f) => (f >= 1000 ? `${f / 1000}k` : `${f}`);
const TONES = [["bass", "Bass"], ["voice", "Voice"], ["treble", "Treble"]];

let view = null;

async function call(cmd, args = {}) {
  try {
    render(await invoke(cmd, args));
  } catch (err) {
    showError(String(err));
  }
}

function showError(msg) {
  $("error").textContent = msg ?? "";
  $("error").hidden = !msg;
}

// Band drags arrive at pointer speed: send at most one command per frame, and always the last value.
let pendingBand = null;
function sendBand(band, db, final) {
  const first = pendingBand === null;
  pendingBand = { band, db };
  if (final) { pendingBand = null; call("set_gain", { band, db }); return; }
  if (first) requestAnimationFrame(() => {
    if (!pendingBand) return;
    const { band: b, db: d } = pendingBand;
    pendingBand = null;
    call("set_gain", { band: b, db: d });
  });
}

const curve = new Curve($("graph"), sendBand);
curve.onLayout = (xs) => renderBands(xs, curve.gains);

// ---- rendering ---------------------------------------------------------------------------------------

function render(v) {
  view = v;
  const s = v.settings, a = v.availability;
  showError(v.error);

  // availability banner (PipeWire missing, Equalizer APO not installed…)
  $("banner").hidden = a.ready;
  $("bannerText").textContent = a.message ?? "";
  $("bannerHelp").hidden = !a.helpUrl;

  // output picker
  $("outputPicker").hidden = !a.canChooseOutput;
  const sel = $("output");
  const options = [["", `System output${v.systemOutput ? ` (${v.systemOutput})` : ""}`], ...v.outputs.map((o) => [o.id, o.name])];
  if (s.output && !v.outputs.some((o) => o.id === s.output)) options.push([s.output, `${s.output} (disconnected)`]);
  sel.replaceChildren(...options.map(([id, name]) => new Option(name, id, false, id === (s.output ?? ""))));

  // sound card
  setSwitch($("bypass"), s.bypass);
  setSwitch($("headroom"), s.autoHeadroom);
  if (document.activeElement !== $("preamp")) $("preamp").value = s.preamp;
  $("preampValue").textContent = fmtDB(s.preamp);
  $("outputGain").textContent = fmtDB(v.effectivePreamp);

  // quick tone
  TONES.forEach(([id], i) => {
    const input = $(`tone-${id}`);
    if (document.activeElement !== input) input.value = v.tones[i];
    $(`tone-${id}-value`).textContent = fmtDB(Math.round(v.tones[i] * 2) / 2);
  });

  // power
  const device = s.output ? v.outputs.find((o) => o.id === s.output)?.name ?? s.output : v.systemOutput;
  $("deviceName").textContent = a.canChooseOutput ? device ?? "No output" : "System sound";
  $("deviceSub").textContent = a.canChooseOutput ? (s.output ? "Chosen output" : "Follows the system output")
                                                 : "Devices are chosen in Equalizer APO";
  setSwitch($("power"), v.running);
  $("power").disabled = !a.ready;
  $("powerLabel").textContent = v.running ? (s.bypass ? "Equalizer bypassed" : "Equalizer on") : "Equalizer off";
  document.body.classList.toggle("on", v.running);

  // presets
  const current = v.presets.find((p) => p.id === s.preset);
  $("presetName").textContent = current ? current.name : "Custom";
  renderPresets(v);
  curve.update(v.frequencies, s.gains, v.running && !s.bypass); // redraws, then onLayout fills the band labels
}

function setSwitch(el, on) {
  el.setAttribute("aria-checked", String(on));
  el.classList.toggle("is-on", on);
}

function renderPresets(v) {
  const tiles = v.presets.map((p) => {
    const b = document.createElement("button");
    b.className = "preset" + (p.id === v.settings.preset ? " selected" : "");
    b.title = p.custom ? `${p.name} — right-click to delete` : p.name;
    b.innerHTML = `<svg viewBox="0 0 64 18" aria-hidden="true"><path d="${miniPath(v.frequencies, p.gains)}"/></svg>`;
    b.append(Object.assign(document.createElement("span"), { textContent: p.name }));
    b.onclick = () => call("apply_preset", { id: p.id });
    if (p.custom) b.oncontextmenu = (e) => { e.preventDefault(); call("delete_preset", { id: p.id }); };
    return b;
  });
  const save = document.createElement("button");
  save.className = "preset add";
  save.innerHTML = `<span class="plus" aria-hidden="true">+</span><span>Save Preset</span>`;
  save.onclick = () => { $("presetInput").value = ""; $("saveDialog").showModal(); };
  $("presets").replaceChildren(...tiles, save);
}

function renderBands(xs, gains) {
  const cols = view.frequencies.map((f, i) => {
    const d = document.createElement("div");
    d.className = "band" + (Math.abs(gains[i]) >= 0.05 ? " moved" : "");
    d.style.left = `${xs[i]}px`;
    d.innerHTML = `<b>${fmt(gains[i]) || "0"}</b><small>${hz(f)}</small>`;
    return d;
  });
  $("bands").replaceChildren(...cols);
}

// ---- controls ----------------------------------------------------------------------------------------

$("tones").append(...TONES.map(([id, title]) => {
  const row = document.createElement("label");
  row.className = "tone";
  row.innerHTML = `<span>${title}</span><input type="range" id="tone-${id}" min="-12" max="12" step="0.5">
                   <output class="value" id="tone-${id}-value"></output>`;
  row.querySelector("input").oninput = (e) => call("set_tone", { control: id, db: Number(e.target.value) });
  return row;
}));

$("power").onclick = () => call("set_enabled", { on: !view.running });
$("bypass").onclick = () => call("set_bypass", { on: !view.settings.bypass });
$("headroom").onclick = () => call("set_auto_headroom", { on: !view.settings.autoHeadroom });
$("preamp").oninput = (e) => call("set_preamp", { db: Number(e.target.value) });
$("output").onchange = (e) => call("set_output", { id: e.target.value || null });
$("reset").onclick = () => call("apply_preset", { id: "flat" });
$("bannerHelp").onclick = () => invoke("open_help");
$("saveDialog").addEventListener("close", () => {
  const name = $("presetInput").value.trim();
  if ($("saveDialog").returnValue === "save" && name) call("save_preset", { name });
});

document.addEventListener("keydown", (e) => {
  if (e.target.closest("input, select, dialog")) return;
  if (e.key.toLowerCase() === "b" && !e.metaKey && !e.ctrlKey) call("set_bypass", { on: !view.settings.bypass });
});

// The tray keeps the EQ running while the window is hidden; refresh devices whenever it comes back.
document.addEventListener("visibilitychange", () => { if (!document.hidden) call("get_view"); });
window.addEventListener("focus", () => call("get_view"));

call("get_view");
