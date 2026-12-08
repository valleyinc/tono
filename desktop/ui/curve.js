// EQ math (same RBJ peaking filters as the engine) and the draggable curve on a canvas.

const FS = 48000, Q = 1.41, MAX_DB = 12;

function peaking(freq, gain) {
  const A = 10 ** (gain / 40), w0 = 2 * Math.PI * freq / FS, alpha = Math.sin(w0) / (2 * Q), c = Math.cos(w0);
  const a0 = 1 + alpha / A;
  return [(1 + alpha * A) / a0, -2 * c / a0, (1 - alpha * A) / a0, -2 * c / a0, (1 - alpha / A) / a0];
}

function magnitudeDB([b0, b1, b2, a1, a2], f) {
  const w = 2 * Math.PI * f / FS, c1 = Math.cos(w), s1 = Math.sin(w), c2 = Math.cos(2 * w), s2 = Math.sin(2 * w);
  const nr = b0 + b1 * c1 + b2 * c2, ni = -(b1 * s1 + b2 * s2);
  const dr = 1 + a1 * c1 + a2 * c2, di = -(a1 * s1 + a2 * s2);
  return 10 * Math.log10(Math.max((nr * nr + ni * ni) / Math.max(dr * dr + di * di, 1e-30), 1e-30));
}

/** Summed response, 20 Hz – 20 kHz on a log scale: [[freq, dB], …]. */
export function response(freqs, gains, points = 160) {
  const filters = freqs.map((f, i) => gains[i] ? peaking(f, gains[i]) : null).filter(Boolean);
  return Array.from({ length: points }, (_, i) => {
    const f = 20 * 1000 ** (i / (points - 1));
    return [f, filters.reduce((s, fl) => s + magnitudeDB(fl, f), 0)];
  });
}

/** Small SVG path of a preset's curve, for the preset tiles. */
export function miniPath(freqs, gains, w = 64, h = 18) {
  return response(freqs, gains, 40)
    .map(([, db], i) => `${i ? "L" : "M"}${(i / 39 * w).toFixed(1)},${(h / 2 - db / MAX_DB * h / 2).toFixed(1)}`)
    .join("");
}

const css = (name) => getComputedStyle(document.documentElement).getPropertyValue(name).trim();

/**
 * Interactive graph: drag a node (or use the arrow keys) to change a band; double-click resets it.
 * `onChange(band, db, final)` is called while dragging (final = false) and when the gesture ends.
 */
export class Curve {
  constructor(canvas, onChange) {
    this.canvas = canvas;
    this.ctx = canvas.getContext("2d");
    this.onChange = onChange;
    this.freqs = [];
    this.gains = [];
    this.active = 0;
    this.dragging = null;
    this.onLayout = null; // called after each draw, so labels can follow the node positions
    new ResizeObserver(() => this.draw()).observe(canvas);
    canvas.addEventListener("pointerdown", (e) => this.down(e));
    canvas.addEventListener("pointermove", (e) => this.move(e));
    canvas.addEventListener("pointerup", (e) => this.up(e));
    canvas.addEventListener("pointercancel", (e) => this.up(e));
    canvas.addEventListener("dblclick", (e) => {
      const band = this.hit(e);
      if (band !== null) this.set(band, 0, true);
    });
    canvas.addEventListener("keydown", (e) => this.key(e));
  }

  update(freqs, gains, enabled) {
    this.freqs = freqs;
    if (this.dragging === null) this.gains = [...gains];
    this.enabled = enabled;
    this.draw();
  }

  // geometry: nodes are spread evenly like the macOS app; the curve uses the log scale between them
  plot() {
    const r = this.canvas.getBoundingClientRect();
    const pad = { l: 44, r: 28, t: 18, b: 18 };
    return { w: r.width, h: r.height, x0: pad.l, x1: r.width - pad.r, y0: pad.t, y1: r.height - pad.b };
  }
  xOfFreq(f, p) {
    const n = this.freqs.length;
    const pos = Math.log2(f / this.freqs[0]) / Math.log2(this.freqs[n - 1] / this.freqs[0]); // 0…1 across the bands
    return p.x0 + 24 + pos * (p.x1 - p.x0 - 48);
  }
  yOfDB(db, p) { return (p.y0 + p.y1) / 2 - Math.max(-MAX_DB, Math.min(MAX_DB, db)) / MAX_DB * (p.y1 - p.y0) / 2; }
  dbOfY(y, p) { return -(y - (p.y0 + p.y1) / 2) / ((p.y1 - p.y0) / 2) * MAX_DB; }

  draw() {
    const { canvas, ctx } = this;
    const dpr = window.devicePixelRatio || 1, p = this.plot();
    const bw = Math.round(p.w * dpr), bh = Math.round(p.h * dpr);
    if (canvas.width !== bw || canvas.height !== bh) { canvas.width = bw; canvas.height = bh; }
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, p.w, p.h);
    if (!this.freqs.length) return;
    const accent = css("--accent"), grid = css("--grid"), faint = css("--text-3");

    // grid: dB lines and one vertical line per band
    ctx.font = "11px system-ui, sans-serif";
    ctx.textAlign = "right";
    ctx.textBaseline = "middle";
    for (const db of [12, 6, 0, -6, -12]) {
      const y = this.yOfDB(db, p);
      ctx.strokeStyle = grid; ctx.lineWidth = db === 0 ? 1.5 : 1;
      ctx.beginPath(); ctx.moveTo(p.x0, y); ctx.lineTo(p.x1, y); ctx.stroke();
      ctx.fillStyle = faint; ctx.fillText(db > 0 ? `+${db}` : `${db}`, p.x0 - 10, y);
    }
    for (const f of this.freqs) {
      const x = this.xOfFreq(f, p);
      ctx.strokeStyle = grid; ctx.lineWidth = 1;
      ctx.beginPath(); ctx.moveTo(x, p.y0); ctx.lineTo(x, p.y1); ctx.stroke();
    }

    // summed response, filled down to the zero line
    const zero = this.yOfDB(0, p);
    const pts = response(this.freqs, this.gains, 200)
      .filter(([f]) => f >= this.freqs[0] / 1.4 && f <= this.freqs.at(-1) * 1.25)
      .map(([f, db]) => [Math.max(p.x0, Math.min(p.x1, this.xOfFreq(f, p))), this.yOfDB(db, p)]);
    ctx.globalAlpha = this.enabled ? 1 : 0.45;
    const fill = ctx.createLinearGradient(0, p.y0, 0, p.y1);
    fill.addColorStop(0, accent + "e6"); fill.addColorStop(0.5, accent + "80"); fill.addColorStop(1, accent + "e6");
    ctx.beginPath();
    ctx.moveTo(pts[0][0], zero);
    for (const [x, y] of pts) ctx.lineTo(x, y);
    ctx.lineTo(pts.at(-1)[0], zero);
    ctx.closePath();
    ctx.fillStyle = fill; ctx.fill();
    ctx.beginPath();
    pts.forEach(([x, y], i) => i ? ctx.lineTo(x, y) : ctx.moveTo(x, y));
    ctx.strokeStyle = accent; ctx.lineWidth = 2.5; ctx.stroke();

    // nodes
    this.freqs.forEach((f, i) => {
      const x = this.xOfFreq(f, p), y = this.yOfDB(this.gains[i], p), focused = document.activeElement === this.canvas && i === this.active;
      ctx.beginPath(); ctx.arc(x, y, focused || this.dragging === i ? 10 : 8, 0, Math.PI * 2);
      ctx.shadowColor = "rgba(0,0,0,.45)"; ctx.shadowBlur = 6; ctx.shadowOffsetY = 2;
      ctx.fillStyle = "#fff"; ctx.fill();
      ctx.shadowColor = "transparent";
      if (focused) { ctx.strokeStyle = accent; ctx.lineWidth = 3; ctx.stroke(); }
    });
    ctx.globalAlpha = 1;
    this.onLayout?.(this.freqs.map((f) => this.xOfFreq(f, p)));
  }

  hit(e) {
    const p = this.plot(), r = this.canvas.getBoundingClientRect(), x = e.clientX - r.left;
    let best = null, dist = 26;
    this.freqs.forEach((f, i) => { const d = Math.abs(this.xOfFreq(f, p) - x); if (d < dist) { dist = d; best = i; } });
    return best;
  }

  down(e) {
    const band = this.hit(e);
    if (band === null) return;
    this.dragging = this.active = band;
    this.canvas.setPointerCapture(e.pointerId);
    this.move(e);
  }

  move(e) {
    if (this.dragging === null) {
      this.canvas.style.cursor = this.hit(e) === null ? "default" : "ns-resize";
      return;
    }
    const p = this.plot(), r = this.canvas.getBoundingClientRect();
    this.set(this.dragging, Math.round(this.dbOfY(e.clientY - r.top, p) * 2) / 2, false);
  }

  up(e) {
    if (this.dragging === null) return;
    const band = this.dragging;
    this.dragging = null;
    this.canvas.releasePointerCapture?.(e.pointerId);
    this.set(band, this.gains[band], true);
  }

  key(e) {
    const step = e.shiftKey ? 3 : 0.5;
    const moves = { ArrowLeft: -1, ArrowRight: 1 }, gains = { ArrowUp: step, ArrowDown: -step, PageUp: 3, PageDown: -3 };
    if (e.key in moves) this.active = Math.max(0, Math.min(this.freqs.length - 1, this.active + moves[e.key]));
    else if (e.key in gains) this.set(this.active, this.gains[this.active] + gains[e.key], true);
    else if (e.key === "0" || e.key === "Delete") this.set(this.active, 0, true);
    else return;
    e.preventDefault();
    this.draw();
  }

  set(band, db, final) {
    this.gains[band] = Math.max(-MAX_DB, Math.min(MAX_DB, db));
    this.draw();
    this.onChange(band, this.gains[band], final);
  }
}
