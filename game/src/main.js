// NIGHTFREIGHT: Monsoon Ledger — game shell: screens, input, audio, juice.
// Physics lives in sim.js, painting in render.js; this file conducts.
import { SORTIES, REFITS, newFlight, stepFlight, autopilot, newCampaign, buyRefit, awardFeats, clamp } from "./sim.js";
import { drawWorld, drawPlane, drawCockpit, drawMap, drawManifest, drawTitle, hud } from "./render.js";

const canvas = document.getElementById("game");
const ctx = canvas.getContext("2d");
const W = 1280, H = 720;
canvas.width = W; canvas.height = H;

const params = new URLSearchParams(location.search);
const shot = params.get("shot");

let campaign = loadCampaign();
let screen = "title";           // title | map | fly | manifest
let flight = null, stageFlights = [], camera = "chase";
let paused = false, muted = false, time = 0, seenEvents = 0;
let particles = [];
const ui = { toast: "", toastT: 0, popup: "", popupT: 0 };
const keys = new Set();
let mouse = null, mouseAt = -9;

function loadCampaign() {
  try {
    const raw = localStorage.getItem("nightfreight-ledger");
    if (raw) { const c = JSON.parse(raw); if (c && Array.isArray(c.owned)) return c; }
  } catch { /* private mode / corrupt save: start a fresh ledger */ }
  return newCampaign();
}
function saveCampaign() {
  try { localStorage.setItem("nightfreight-ledger", JSON.stringify(campaign)); } catch { /* non-fatal */ }
}

// ---- Audio: everything synthesised, no assets, no network ----------------
let audio = null;
function ensureAudio() {
  if (audio || muted) return;
  try {
    const AC = new (window.AudioContext || window.webkitAudioContext)();
    const master = AC.createGain(); master.gain.value = 0.5; master.connect(AC.destination);
    const engine = AC.createOscillator(); engine.type = "sawtooth"; engine.frequency.value = 62;
    const engineFilter = AC.createBiquadFilter(); engineFilter.type = "lowpass"; engineFilter.frequency.value = 420;
    const engineGain = AC.createGain(); engineGain.gain.value = 0;
    engine.connect(engineFilter).connect(engineGain).connect(master); engine.start();
    const noiseBuf = AC.createBuffer(1, AC.sampleRate * 2, AC.sampleRate);
    const data = noiseBuf.getChannelData(0);
    for (let i = 0; i < data.length; i++) data[i] = Math.random() * 2 - 1;
    const wind = AC.createBufferSource(); wind.buffer = noiseBuf; wind.loop = true;
    const windFilter = AC.createBiquadFilter(); windFilter.type = "bandpass"; windFilter.frequency.value = 700;
    const windGain = AC.createGain(); windGain.gain.value = 0;
    wind.connect(windFilter).connect(windGain).connect(master); wind.start();
    audio = { AC, master, engine, engineGain, windGain, noiseBuf };
  } catch { audio = null; }
}
function tone(freq, dur, type = "sine", gain = 0.22, slide = 0) {
  if (!audio || muted) return;
  const { AC, master } = audio;
  const o = AC.createOscillator(), g = AC.createGain();
  o.type = type; o.frequency.setValueAtTime(freq, AC.currentTime);
  if (slide) o.frequency.exponentialRampToValueAtTime(Math.max(30, freq + slide), AC.currentTime + dur);
  g.gain.setValueAtTime(gain, AC.currentTime);
  g.gain.exponentialRampToValueAtTime(0.001, AC.currentTime + dur);
  o.connect(g).connect(master); o.start(); o.stop(AC.currentTime + dur);
}
function noiseBurst(dur, gain, freq) {
  if (!audio || muted) return;
  const { AC, master, noiseBuf } = audio;
  const src = AC.createBufferSource(); src.buffer = noiseBuf;
  const f = AC.createBiquadFilter(); f.type = "lowpass"; f.frequency.value = freq;
  const g = AC.createGain();
  g.gain.setValueAtTime(gain, AC.currentTime);
  g.gain.exponentialRampToValueAtTime(0.001, AC.currentTime + dur);
  src.connect(f).connect(g).connect(master); src.start(); src.stop(AC.currentTime + dur);
}
const sfx = {
  gate: (combo) => { tone(660 + combo * 70, 0.28, "sine", 0.24); tone(990 + combo * 70, 0.4, "sine", 0.14); },
  miss: () => tone(196, 0.3, "triangle", 0.16, -60),
  drop: () => tone(520, 0.5, "sine", 0.12, -320),
  splash: () => noiseBurst(0.5, 0.3, 900),
  landing: () => { noiseBurst(0.35, 0.34, 300); tone(98, 0.4, "sine", 0.2); },
  crash: () => { noiseBurst(0.9, 0.5, 220); tone(64, 0.9, "sawtooth", 0.18, -30); },
  buy: () => { tone(880, 0.16, "square", 0.08); tone(1320, 0.24, "square", 0.07); },
  thunder: () => noiseBurst(1.6, 0.22, 140),
};

// ---- Flow -----------------------------------------------------------------
function startStage(stageIdx) {
  flight = newFlight(Math.min(campaign.sortie, 11), stageIdx, campaign.owned);
  seenEvents = 0; particles = []; camera = "chase"; paused = false;
  screen = "fly";
  toast(`Sortie ${flight.sortieIdx + 1} · Stage ${stageIdx + 1} — ${flight.stage.name}`);
}
function finishStage() {
  stageFlights.push(flight);
  campaign.stamps += flight.stamps;
  if (flight.stageIdx === 0 && !flight.crashed) { startStage(1); return; }
  campaign.sortie = Math.min(12, campaign.sortie + 1);
  if (campaign.sortie >= 12) campaign.won = true;
  awardFeats(campaign, stageFlights);
  saveCampaign();
  screen = "manifest";
}
function toast(text) { ui.toast = text; ui.toastT = 2.6; }
function popup(text) { ui.popup = text; ui.popupT = 1.6; }

function readInput(dt) {
  const pitch = (keys.has("arrowup") || keys.has("w") ? 1 : 0) - (keys.has("arrowdown") || keys.has("s") ? 1 : 0);
  const roll = (keys.has("arrowright") || keys.has("d") ? 1 : 0) - (keys.has("arrowleft") || keys.has("a") ? 1 : 0);
  let p = pitch, r = roll;
  if (!pitch && !roll && mouse && time - mouseAt < 4) {
    r = clamp((mouse.x - W / 2) / 340, -1, 1);
    p = clamp((H * 0.55 - mouse.y) / 260, -1, 1);
  }
  const throttleDelta = (keys.has("shift") || keys.has("r") ? 1 : 0) - (keys.has("control") || keys.has("f") ? 1 : 0);
  return { pitch: p, roll: r, throttleDelta, drop: keys.has(" ") };
}

function burst(x, y, n, col, spread = 130) {
  for (let i = 0; i < n; i++) {
    const a = Math.random() * Math.PI * 2, v = (0.3 + Math.random()) * spread;
    particles.push({ x, y, vx: Math.cos(a) * v, vy: Math.sin(a) * v - 40, r: 2 + Math.random() * 3.4, life: 0.9, col });
  }
}

function handleEvents() {
  while (seenEvents < flight.events.length) {
    const e = flight.events[seenEvents++];
    if (e.kind === "gate") { sfx.gate(flight.combo); popup(`+${e.points} ✉  ${e.text}`); burst(W / 2, H * 0.42, 26, "#5ff2c0"); }
    else if (e.kind === "miss") { sfx.miss(); popup(e.text); }
    else if (e.kind === "drop") { sfx.drop(); popup(e.text); }
    else if (e.kind === "splash") { sfx.splash(); popup(`+${e.points} ✉  ${e.text}`); burst(W / 2, H * 0.66, 30, "#9fd8ff"); }
    else if (e.kind === "landing") { sfx.landing(); toast(e.text); }
    else if (e.kind === "crash") { sfx.crash(); toast(e.text); burst(W / 2, H * 0.6, 60, "#ffb84d", 220); }
    else if (e.points) popup(`+${e.points} ✉  ${e.text}`);
  }
}

let last = performance.now();
function frame(now) {
  const dt = clamp((now - last) / 1000, 0, 0.05);
  last = now;
  if (!paused) time += dt;
  ui.toastT = Math.max(0, ui.toastT - dt);
  ui.popupT = Math.max(0, ui.popupT - dt);

  if (screen === "title") {
    if (!flight) flight = stageDemo(2, 0, 900);
    flight.dist += dt * 18; // slow drift behind the title
    drawTitle(ctx, W, H, flight, time);
  } else if (screen === "map") {
    drawMap(ctx, W, H, campaign, time);
  } else if (screen === "manifest") {
    drawManifest(ctx, W, H, campaign, stageFlights, time);
  } else if (screen === "fly") {
    if (!paused && !shot) {
      stepFlight(flight, readInput(dt), dt);
      handleEvents();
      // exhaust puffs + water spray when skimming the fjord
      if (Math.random() < 0.75) particles.push({
        x: W / 2 + (Math.random() - 0.5) * 90, y: H * 0.66 + Math.random() * 14,
        vx: (Math.random() - 0.5) * 26, vy: 66 + Math.random() * 40, r: 3 + Math.random() * 5, life: 0.55, col: "#cfd8e6",
      });
      if (flight.alt < 26 && Math.random() < 0.8) particles.push({
        x: W / 2 + (Math.random() - 0.5) * 240, y: H * 0.78,
        vx: (Math.random() - 0.5) * 160, vy: -30 - Math.random() * 60, r: 2.4, life: 0.5, col: "#bfe6ff",
      });
      if (flight.done) { flight.doneAt = (flight.doneAt || 0) + dt; if (flight.doneAt > 2.4) finishStage(); }
    }
    particles = particles.filter((p) => (p.life -= dt) > 0);
    for (const p of particles) { p.x += p.vx * dt; p.y += p.vy * dt; p.vy += 60 * dt; }
    drawWorld(ctx, W, H, flight, time, particles);
    if (camera === "cockpit") drawCockpit(ctx, W, H, flight, time);
    else drawPlane(ctx, W / 2, H * 0.6, 158, flight, time);
    ui.compact = camera === "cockpit"; hud(ctx, W, H, flight, ui);
    if (paused) {
      ctx.fillStyle = "rgba(8,14,30,0.55)"; ctx.fillRect(0, 0, W, H);
      ctx.fillStyle = "#f3e9d2"; ctx.font = "700 44px Georgia, serif"; ctx.textAlign = "center";
      ctx.fillText("PAUSED — the ledger waits", W / 2, H / 2);
      ctx.font = "600 19px Georgia, serif";
      ctx.fillText("WASD/arrows pitch & roll · SHIFT/CTRL throttle · SPACE drop · C camera · P resume", W / 2, H / 2 + 44);
    }
  }
  if (audio && !muted) {
    const flying = screen === "fly" && !paused;
    audio.engine.frequency.value = 46 + (flight ? flight.throttle * 58 : 0);
    audio.engineGain.gain.value = flying ? 0.05 + flight.throttle * 0.075 : 0;
    audio.windGain.gain.value = flying ? clamp(flight.speed / 900, 0, 0.14) : 0;
  }
  requestAnimationFrame(frame);
}

// Fly a stage on autopilot until a staging condition — used for the title
// backdrop and the deterministic ?shot= screenshots (real renders of the
// game's own code, staged by flying the real simulation).
function stageDemo(sortieIdx, stageIdx, maxSteps, until) {
  const f = newFlight(sortieIdx, stageIdx, campaign.owned);
  for (let i = 0; i < maxSteps && !f.done; i++) {
    stepFlight(f, autopilot(f), 1 / 30);
    if (until && until(f)) break;
  }
  return f;
}

function stageShot() {
  if (shot === "cover") {
    campaign = { ...newCampaign(), sortie: 7, stamps: 214, owned: REFITS.slice(0, 9).map((r) => r.id), feats: [0, 1, 5, 10] };
    flight = stageDemo(7, 0, 2600, (f) => f.gatesHit >= 3 && f.gates.find((g) => g.hit === null)
      && f.gates.find((g) => g.hit === null).dist - f.dist < 400);
    screen = "fly"; camera = "chase";
    ui.toast = "Gate threaded — combo climbing"; ui.toastT = 2.6;
    ui.popup = "+40 ✉  rescue pod aboard, strip ahead"; ui.popupT = 1.6;
    burst(W / 2, H * 0.42, 30, "#5ff2c0");
  } else if (shot === "cockpit") {
    campaign = { ...newCampaign(), sortie: 4, stamps: 150, owned: REFITS.slice(0, 6).map((r) => r.id), feats: [0, 1, 5] };
    flight = stageDemo(4, 1, 2600, (f) => f.gatesHit >= 2 && f.gates.find((g) => g.hit === null)
      && f.gates.find((g) => g.hit === null).dist - f.dist < 520);
    screen = "fly"; camera = "cockpit";
    ui.toast = "Cockpit — six gauges lit, gate ahead"; ui.toastT = 2.6;
  } else if (shot === "map") {
    campaign = { ...newCampaign(), sortie: 6, stamps: 214, owned: REFITS.slice(0, 9).map((r) => r.id), feats: [0, 1, 3, 5, 10, 12] };
    screen = "map";
  } else if (shot === "manifest") {
    campaign = { ...newCampaign(), sortie: 5, stamps: 96, owned: REFITS.slice(0, 6).map((r) => r.id), feats: [0, 1, 5] };
    stageFlights = [stageDemo(5, 0, 9000), stageDemo(5, 1, 9000)];
    campaign.stamps += stageFlights.reduce((n, f) => n + f.stamps, 0);
    campaign.sortie = 6;
    awardFeats(campaign, stageFlights);
    screen = "manifest";
  }
  time = 3.2;
}

addEventListener("keydown", (e) => {
  const k = e.key.toLowerCase();
  keys.add(k);
  ensureAudio();
  if ([" ", "arrowup", "arrowdown", "arrowleft", "arrowright"].includes(k)) e.preventDefault();
  if (k === "m") { muted = !muted; if (audio) audio.master.gain.value = muted ? 0 : 0.5; }
  if (k === "p" && screen === "fly") paused = !paused;
  if (k === "c" && screen === "fly") camera = camera === "chase" ? "cockpit" : "chase";
  if (k === "enter") {
    if (screen === "title") { flight = null; screen = "map"; }
    else if (screen === "map") { stageFlights = []; startStage(0); }
    else if (screen === "manifest") screen = "map";
  }
  if (screen === "map" && /^[1-6]$/.test(k)) {
    const systems = ["Engines", "Wings", "Hull", "Tanks", "Lanterns", "Rigging"];
    const sys = systems[Number(k) - 1];
    const nextTier = campaign.owned.filter((id) => id.startsWith(sys.toLowerCase())).length + 1;
    const refit = REFITS.find((r) => r.system === sys && r.tier === nextTier);
    if (refit) {
      const res = buyRefit(campaign, refit.id);
      if (res.ok) { sfx.buy(); saveCampaign(); }
    }
  }
});
addEventListener("keyup", (e) => keys.delete(e.key.toLowerCase()));
canvas.addEventListener("pointermove", (e) => {
  const r = canvas.getBoundingClientRect();
  mouse = { x: (e.clientX - r.left) / r.width * W, y: (e.clientY - r.top) / r.height * H };
  mouseAt = time;
});
canvas.addEventListener("pointerdown", () => {
  ensureAudio();
  if (screen === "fly" && flight && flight.pod.carried) keys.add(" ");
  setTimeout(() => keys.delete(" "), 90);
});

if (shot) stageShot();
requestAnimationFrame(frame);
