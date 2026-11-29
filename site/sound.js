// Thock sound engine for the web — a direct port of the synthesizer in main.swift.
// Every sound is a few noise impulses shaped by short, low-Q resonances (case, keycap,
// click jacket, spring), the same way the Mac app renders them.
(() => {
  const D = { tick: 0, tickF: 3800, release: 0.4, rattle: 0.2, spring: 0 };
  const PROFILES = [
    { name: 'Cream', group: 'Linear', caseF: 380, caseQ: 2.2, capF: 1600, thock: 0.9, clack: 0.6, air: 0.15, release: 0.4, rattle: 0.15 },
    { name: 'Deep Thock', group: 'Linear', caseF: 250, caseQ: 2.8, capF: 1100, thock: 1.3, clack: 0.35, air: 0.08, release: 0.3, rattle: 0.3 },
    { name: 'Marble Clack', group: 'Linear', caseF: 520, caseQ: 1.6, capF: 2600, thock: 0.5, clack: 1.1, air: 0.35, release: 0.5, rattle: 0.2 },
    { name: 'Silent Linear', group: 'Linear', caseF: 300, caseQ: 1.2, capF: 900, thock: 0.5, clack: 0.12, air: 0.02, release: 0.1, rattle: 0.05 },
    { name: 'Brown Bump', group: 'Tactile', caseF: 420, caseQ: 1.8, capF: 1800, thock: 0.7, clack: 0.6, air: 0.15, tick: 0.12, tickF: 2600, release: 0.35 },
    { name: 'Thocky Tactile', group: 'Tactile', caseF: 300, caseQ: 2.5, capF: 1300, thock: 1.1, clack: 0.5, air: 0.1, tick: 0.15, tickF: 2400, release: 0.55, rattle: 0.25 },
    { name: 'Blue Clicky', group: 'Clicky', caseF: 480, caseQ: 1.8, capF: 2200, thock: 0.6, clack: 0.7, air: 0.25, tick: 1.0, tickF: 4200, release: 0.6 },
    { name: 'Box Click', group: 'Clicky', caseF: 400, caseQ: 2.0, capF: 1900, thock: 0.8, clack: 0.6, air: 0.2, tick: 0.8, tickF: 3000, release: 0.5 },
    { name: 'Buckling Spring', group: 'Vintage', caseF: 340, caseQ: 1.8, capF: 1500, thock: 1.0, clack: 0.8, air: 0.25, tick: 0.9, tickF: 3300, release: 0.45, rattle: 0.5, spring: 0.35 },
    { name: 'Old Office', group: 'Vintage', caseF: 450, caseQ: 1.0, capF: 1200, thock: 0.45, clack: 0.45, air: 0.1, release: 0.25, rattle: 0.4 },
  ].map(p => ({ ...D, ...p }));

  const KINDS = ['normal', 'big', 'space', 'mouse'];
  const VARIANTS = 6;

  function bandpass(f, q, sr) {
    const w = 2 * Math.PI * Math.min(f, sr * 0.45) / sr, alpha = Math.sin(w) / (2 * q), a0 = 1 + alpha;
    return { b0: alpha / a0, b2: -alpha / a0, a1: -2 * Math.cos(w) / a0, a2: (1 - alpha) / a0, x1: 0, x2: 0, y1: 0, y2: 0 };
  }
  function run(f, x) {
    const y = f.b0 * x + f.b2 * f.x2 - f.a1 * f.y1 - f.a2 * f.y2;
    f.x2 = f.x1; f.x1 = x; f.y2 = f.y1; f.y1 = y;
    return y;
  }
  const rnd = () => Math.random() * 2 - 1;
  const jit = a => 1 + rnd() * a;

  function renderKey(ctx, p, kind, press, tone) {
    const SR = ctx.sampleRate, n = Math.floor(SR * 0.09), fMul = Math.pow(2, tone * 0.5);
    let caseF = p.caseF * fMul * jit(0.06), capF = p.capF * fMul * jit(0.08);
    let thock = p.thock * Math.max(0.2, 1 - tone * 0.4), clack = p.clack * (1 + tone * 0.5);
    let air = p.air * Math.max(0, 1 + tone), tick = p.tick, rattle = 0, spring = p.spring, caseQ = p.caseQ, target = 0.85;

    if (kind === 'big') { caseF *= 0.85; capF *= 0.9; thock *= 1.2; rattle = p.rattle; target = 0.9; }
    else if (kind === 'space') { caseF *= 0.7; capF *= 0.8; thock *= 1.45; rattle = p.rattle * 1.5; caseQ *= 1.1; target = 0.95; }
    else if (kind === 'mouse') { caseF = 900 * fMul; caseQ = 1.2; capF = 3200 * fMul; thock = 0.4; clack = 1; air = 0.4; tick = 0; spring = 0; target = 0.6; }

    if (!press) {
      caseF *= 1.25; capF *= 1.2; thock *= 0.35; clack *= 0.8; air *= 0.7; tick *= 0.5; spring *= 0.5; rattle *= 0.4;
      target *= kind === 'mouse' ? 0.6 : Math.min(1, Math.max(0.05, p.release));
    }

    const exc = new Float32Array(n);
    const burst = (t0, amp, decay) => {
      const s = Math.floor(t0 * SR), len = Math.min(n - s, Math.floor(decay * SR * 8));
      for (let i = 0; i < len; i++) exc[s + i] += amp * rnd() * Math.exp(-i / SR / decay);
    };
    const travel = kind === 'mouse' ? 0 : (tick > 0 && press ? 0.006 : 0.0025) * jit(0.25);
    if (kind !== 'mouse') burst(0, 0.12, 0.0006);
    burst(travel, 1, kind === 'mouse' ? 0.0003 : 0.0008);
    burst(travel + 0.0022 * jit(0.3), 0.25, 0.0006);
    if (rattle > 0) {
      burst(travel + 0.009 * jit(0.3), rattle * 0.5, 0.0007);
      burst(travel + 0.017 * jit(0.3), rattle * 0.3, 0.0007);
    }

    const low = bandpass(caseF, caseQ, SR), mid = bandpass(capF, 1.4, SR);
    const tickBP = bandpass(p.tickF * fMul, 3.5, SR), springBP = bandpass(2700 * fMul, 9, SR);
    const tickExc = new Float32Array(n);
    if (tick > 0) {
      const len = Math.min(Math.floor(SR * 0.004), n);
      for (let i = 0; i < len; i++) tickExc[i] = tick * rnd() * Math.exp(-i / SR / 0.0005);
    }
    const out = new Float32Array(n);
    const lpK = 0.35 + 0.6 * Math.max(0, Math.min(1, 0.5 + tone * 0.5));
    let sm = 0, peak = 0;
    for (let i = 0; i < n; i++) {
      const x = exc[i];
      let s = run(low, x) * thock * 3 + run(mid, x) * clack * 1.6 + x * air * 0.5;
      if (tick > 0) s += run(tickBP, tickExc[i]) * 2.2 + tickExc[i] * 0.3;
      if (spring > 0) s += run(springBP, x) * spring * 2;
      sm += lpK * (s - sm);
      out[i] = sm;
    }
    const fade = Math.floor(SR * 0.01);
    for (let i = 0; i < fade; i++) out[n - 1 - i] *= i / fade;
    for (let i = 0; i < n; i++) peak = Math.max(peak, Math.abs(out[i]));
    const g = peak > 0 ? Math.min(0.98, target * jit(0.1)) / peak : 0;
    for (let i = 0; i < n; i++) out[i] *= g;
    const buf = ctx.createBuffer(1, n, SR);
    buf.copyToChannel(out, 0);
    return buf;
  }

  // Settings (per visitor; the page still works if storage is blocked)
  const KEY = 'thock-settings';
  let saved = {};
  try { saved = JSON.parse(localStorage.getItem(KEY) || '{}'); } catch {}
  const state = Object.assign({ profile: 0, tone: 0, volume: 0.7, enabled: true, mouse: true, release: true }, saved);
  const save = () => { try { localStorage.setItem(KEY, JSON.stringify(state)); } catch {} };

  let ctx = null, master = null, bank = null;
  const listeners = new Set();

  function rebuild() {
    if (!ctx) return;
    const p = PROFILES[state.profile] || PROFILES[0];
    bank = {};
    for (const k of KINDS) for (const press of [true, false])
      bank[k + press] = Array.from({ length: VARIANTS }, () => renderKey(ctx, p, k, press, state.tone));
  }

  function unlock() {
    if (!ctx) {
      const AC = window.AudioContext || window.webkitAudioContext;
      if (!AC) return false;
      ctx = new AC();
      master = ctx.createGain();
      master.gain.value = state.volume;
      master.connect(ctx.destination);
      rebuild();
    }
    if (ctx.state === 'suspended') ctx.resume();
    return true;
  }

  function play(kind, press, pan = 0) {
    if (!state.enabled || !unlock() || !bank) return;
    if (!press && !state.release && kind !== 'mouse') return;
    if (kind === 'mouse' && !state.mouse) return;
    const set = bank[kind + press];
    const src = ctx.createBufferSource();
    src.buffer = set[(Math.random() * set.length) | 0];
    if (ctx.createStereoPanner) {
      const p = ctx.createStereoPanner();
      p.pan.value = Math.max(-1, Math.min(1, pan));
      src.connect(p).connect(master);
    } else src.connect(master);
    src.start();
  }

  function set(patch) {
    Object.assign(state, patch);
    if ('volume' in patch && master) master.gain.value = state.volume;
    if ('profile' in patch || 'tone' in patch) rebuild();
    save();
    listeners.forEach(fn => fn(state));
  }

  function preview() {
    const seq = [['normal', true, -0.3, 0], ['normal', false, -0.3, 80], ['normal', true, 0.3, 180],
                 ['normal', false, 0.3, 250], ['space', true, 0, 380], ['space', false, 0, 470]];
    seq.forEach(([k, pr, pan, t]) => setTimeout(() => play(k, pr, pan), t));
  }

  // Which sound a key gets
  const BIG = new Set(['Enter', 'NumpadEnter', 'Backspace', 'Tab', 'CapsLock', 'ShiftLeft', 'ShiftRight']);
  const kindFor = code => code === 'Space' ? 'space' : BIG.has(code) ? 'big' : 'normal';

  window.Thock = { PROFILES, state, set, play, preview, unlock, kindFor, onChange: fn => listeners.add(fn) };
})();
