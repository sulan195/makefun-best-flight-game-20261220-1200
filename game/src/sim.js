// NIGHTFREIGHT: Monsoon Ledger — pure simulation core.
// No DOM, no canvas: the browser game, the Node test suite and the CPU
// autopilot benchmark all fly the exact same physics from this module.
//
// The ledger: 12 sorties over the Veyra Reach, 2 stages each (24 stages),
// 4 storm fronts that close in as the campaign advances, 18 refits
// (6 airframe systems x 3 tiers) bought with postage stamps, 24 feats.
// A stage is a mail run down a fjord: thread the lit sky-gates, ride
// thermals when the tanks run low, drop the rescue pod over the buoy,
// then put the twin-prop down on a short lit strip before the front hits.

export const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));
export const lerp = (a, b, t) => a + (b - a) * t;

// Deterministic RNG (mulberry32) so stages, tests and screenshots agree.
export function rng(seed) {
  let a = seed >>> 0;
  return () => {
    a |= 0; a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
export const hash2 = (x, y) => {
  let h = Math.imul(x | 0, 374761393) + Math.imul(y | 0, 668265263);
  h = Math.imul(h ^ (h >>> 13), 1274126177);
  return ((h ^ (h >>> 16)) >>> 0) / 4294967296;
};

// ---- Campaign data -------------------------------------------------------
export const FRONTS = [
  { name: "Front I — Glass Calm", wind: 0.15, rain: 0, gust: 0.1 },
  { name: "Front II — Lantern Squall", wind: 0.45, rain: 0.4, gust: 0.35 },
  { name: "Front III — Monsoon Ledger", wind: 0.8, rain: 0.75, gust: 0.65 },
  { name: "Front IV — Typhoon Veyra", wind: 1.25, rain: 1, gust: 1 },
];
const ISLES = ["Kestrel Shoal", "Marrow Island", "Lantern Cay", "Veyra Mouth",
  "Cinder Fjord", "Widow's Elbow", "Saffron Reach", "Gull Parliament",
  "Obsidian Narrows", "Tide Ledger", "Aurora Anchorage", "Last Post Rock"];
const CARGO = ["insulin pods", "storm charts", "lamp oil", "midwife's kit",
  "radio valves", "seed rice", "harbour dues", "fever medicine",
  "signal flares", "ledger pages", "winter mail", "the last stamp"];
export const SORTIES = ISLES.map((isle, i) => ({
  id: i + 1, isle, cargo: CARGO[i], front: Math.floor(i / 3),
  stages: [0, 1].map((s) => ({
    name: s === 0 ? "Outbound gates" : "Return by lantern-light",
    seed: 7100 + i * 131 + s * 17,
    length: 5200 + i * 260 + s * 420,          // metres down the fjord
    gates: 5 + Math.floor(i / 2) + s,          // sky-gates to thread
    thermals: 2 + (i % 3),
    strip: s === 0 ? "water" : (i % 2 ? "water" : "grass"),
    par: Math.round((5200 + i * 260 + s * 420) / 57),                  // par seconds
  })),
}));

export const REFIT_SYSTEMS = ["Engines", "Wings", "Hull", "Tanks", "Lanterns", "Rigging"];
export const REFITS = REFIT_SYSTEMS.flatMap((sys, s) =>
  [1, 2, 3].map((tier) => ({
    id: `${sys.toLowerCase()}-${tier}`, system: sys, tier,
    name: [`${sys} tune-up`, `${sys} refit`, `${sys} masterwork`][tier - 1],
    cost: [30, 70, 140][tier - 1] + s * 5,
    blurb: {
      Engines: "climb and top speed", Wings: "lift, stall margin, gate forgiveness",
      Hull: "damage taken per surface", Tanks: "fuel capacity and economy",
      Lanterns: "gate and strip visibility, night score", Rigging: "roll authority, gust damping",
    }[sys],
  })));

export const FEATS = [
  "First stamp earned", "Thread 5 gates clean", "Thread 25 gates clean",
  "Pod within 10 m of the buoy", "Pod dead centre", "Greased landing",
  "Landing in a squall", "Ride a thermal 300 m", "Fly a full sortie dry-tanked",
  "No damage, whole sortie", "Combo x5 on gates", "Combo x8 on gates",
  "Beat par by 20 s", "Beat par by 45 s", "Survive Front III",
  "Survive Front IV", "Buy a masterwork refit", "Own 9 refits",
  "Own all 18 refits", "12 sorties logged", "S-grade manifest",
  "Three S-grades", "Night owl: finish after dark", "Ledger closed: campaign won",
].map((name, i) => ({ id: i, name }));

// ---- Terrain -------------------------------------------------------------
// Continuous heightfield: a water channel winds between fjord walls.
// Height is a smooth sum of ridges — never discrete bands — so shading
// ramps continuously with slope light, grain and haze in the renderer.
export function channelCentre(dist, seed) {
  return Math.sin(dist * 0.00045 + seed) * 90 + Math.sin(dist * 0.0013 + seed * 2.1) * 34;
}
export function terrainHeight(dist, lateral, seed) {
  const c = channelCentre(dist, seed);
  const d = Math.abs(lateral - c);
  const wall = Math.pow(clamp((d - 55) / 260, 0, 1), 1.6) * 340;
  const ridge = Math.sin(dist * 0.004 + lateral * 0.01 + seed) * 26
    + Math.sin(dist * 0.011 - lateral * 0.023) * 13
    + Math.sin((dist + lateral) * 0.0021 + seed * 3.7) * 34;
  const isle = Math.max(0, Math.sin(dist * 0.0016 + seed * 5.3)) ** 6
    * Math.max(0, 1 - Math.abs(lateral - c - 150) / 90) * 46;
  return Math.max(-6, wall + ridge * clamp(d / 140, 0.12, 1) + isle - 4);
}

// ---- Flight state --------------------------------------------------------
export function newFlight(sortieIdx, stageIdx, owned = []) {
  const sortie = SORTIES[sortieIdx], stage = sortie.stages[stageIdx];
  const tier = (sys) => owned.filter((id) => id.startsWith(sys.toLowerCase())).length;
  const r = rng(stage.seed);
  const gates = [];
  for (let i = 0; i < stage.gates; i++) {
    const dist = stage.length * (0.14 + 0.62 * (i / Math.max(1, stage.gates - 1))) + r() * 120;
    gates.push({
      dist, lateral: channelCentre(dist, stage.seed) + (r() - 0.5) * 130,
      alt: 120 + r() * 190, radius: 34 - Math.min(10, sortieIdx) + tier("Wings") * 3,
      hit: null,
    });
  }
  const thermals = Array.from({ length: stage.thermals }, (_, i) => {
    const dist = stage.length * (0.25 + 0.55 * (i / Math.max(1, stage.thermals - 1 || 1)));
    return { dist, lateral: channelCentre(dist, stage.seed) + (r() - 0.5) * 90, radius: 85, strength: 7 + r() * 5 };
  });
  const dropDist = stage.length * 0.84;
  return {
    sortieIdx, stageIdx, stage, front: FRONTS[sortie.front], seed: stage.seed,
    dist: 0, lateral: channelCentre(0, stage.seed), alt: 210,
    speed: 52, heading: 0, pitch: 0, roll: 0, throttle: 0.62,
    vspeed: 0, fuel: 100 + tier("Tanks") * 22, fuelMax: 100 + tier("Tanks") * 22,
    hull: { wing: 100, engine: 100, belly: 100 },
    gates, thermals, combo: 0, bestCombo: 0, gatesHit: 0,
    pod: { carried: true, falling: null, splash: null },
    drop: { dist: dropDist, lateral: channelCentre(dropDist, stage.seed) + 26 },
    stripDist: stage.length, time: 0, stamps: 0, events: [],
    thermalGain: 0, stall: false, overspeed: false, done: false, crashed: false,
    landing: null, gustPhase: r() * 9, tiers: Object.fromEntries(REFIT_SYSTEMS.map((s) => [s, tier(s)])),
  };
}

const ev = (f, kind, text, points = 0) => { f.events.push({ t: f.time, kind, text, points }); f.stamps += points; };

// One physics tick. input: {pitch -1..1, roll -1..1, throttleDelta, drop}
export function stepFlight(f, input, dt) {
  if (f.done) return f;
  dt = clamp(dt, 0, 0.05);
  f.time += dt;
  const t = f.tiers;
  f.throttle = clamp(f.throttle + (input.throttleDelta || 0) * dt, 0, 1);
  const thrust = f.fuel > 0 ? f.throttle : 0;
  if (f.fuel > 0) f.fuel = Math.max(0, f.fuel - dt * (0.26 + f.throttle * 0.72) * (1 - t.Tanks * 0.09));

  // Airspeed: thrust vs drag vs gravity along the flight path.
  const topSpeed = 94 + t.Engines * 7;
  f.speed += ((thrust * topSpeed - f.speed) * 0.32 - Math.sin(f.pitch) * 26) * dt;
  f.speed = clamp(f.speed, 0, 128);
  f.stall = f.speed < 34 - t.Wings * 2.4;
  f.overspeed = f.speed > 112;

  // Attitude: pitch/roll chase the stick; rigging sharpens roll, damps gusts.
  const gust = Math.sin(f.time * 1.7 + f.gustPhase) * f.front.gust
    + Math.sin(f.time * 4.3 + f.gustPhase * 2) * f.front.gust * 0.4;
  f.pitch = lerp(f.pitch, clamp(input.pitch || 0, -1, 1) * 0.42, 1 - Math.exp(-dt * 3.2));
  f.roll = lerp(f.roll, clamp(input.roll || 0, -1, 1) * 0.85, 1 - Math.exp(-dt * (2.4 + t.Rigging * 0.5)));
  f.heading = clamp(f.roll * 46 + gust * (7 - t.Rigging * 1.6), -80, 80);

  // Vertical: lift curve, stall sink, thermal columns.
  let lift = Math.sin(f.pitch) * f.speed * 0.92 + (f.speed - 46) * 0.16;
  if (f.stall) lift -= 13;
  let thermal = 0;
  for (const th of f.thermals) {
    const dd = Math.hypot(f.dist - th.dist, f.lateral - th.lateral);
    if (dd < th.radius) thermal = Math.max(thermal, th.strength * (1 - dd / th.radius));
  }
  if (thermal > 0 && f.alt < 640) { lift += thermal; f.thermalGain += thermal * dt; }
  f.vspeed = lerp(f.vspeed, lift, 1 - Math.exp(-dt * 2.6));
  f.alt += f.vspeed * dt;
  f.dist += Math.cos(f.heading * Math.PI / 180) * f.speed * dt;
  f.lateral += (Math.sin(f.heading * Math.PI / 180) * f.speed
    + f.front.wind * 6.5 * Math.sin(f.time * 0.23 + f.gustPhase)) * dt;
  f.lateral = clamp(f.lateral, -620, 620);
  f.alt = Math.min(f.alt, 900);

  // Sky-gates: crossing the gate plane inside the ring threads it.
  for (const g of f.gates) {
    if (g.hit !== null || f.dist < g.dist) continue;
    const off = Math.hypot(f.lateral - g.lateral, f.alt - g.alt);
    g.hit = off <= g.radius;
    if (g.hit) {
      f.combo++; f.bestCombo = Math.max(f.bestCombo, f.combo); f.gatesHit++;
      const pts = 10 * Math.min(8, f.combo) + t.Lanterns * 2;
      ev(f, "gate", `Gate threaded x${f.combo}`, pts);
    } else { f.combo = 0; ev(f, "miss", "Gate missed — combo lost"); }
  }

  // Rescue pod: released with the aircraft's velocity, falls under gravity,
  // drifts with the front's wind, splashes where physics says.
  if (input.drop && f.pod.carried) {
    f.pod.carried = false;
    f.pod.falling = { dist: f.dist, lateral: f.lateral, alt: f.alt - 4, vDist: f.speed, vLat: Math.sin(f.heading * Math.PI / 180) * f.speed, vAlt: f.vspeed };
    ev(f, "drop", "Pod away!");
  }
  if (f.pod.falling) {
    const p = f.pod.falling;
    p.vAlt -= 9.8 * dt * 2.1; p.alt += p.vAlt * dt;
    p.dist += p.vDist * dt; p.lateral += (p.vLat + f.front.wind * 9) * dt;
    if (p.alt <= 2) {
      const err = Math.hypot(p.dist - f.drop.dist, p.lateral - f.drop.lateral);
      f.pod.splash = { err, dist: p.dist, lateral: p.lateral };
      f.pod.falling = null;
      const pts = err < 12 ? 120 : err < 30 ? 80 : err < 65 ? 40 : err < 130 ? 15 : 0;
      ev(f, "splash", `Pod splash ${err.toFixed(0)} m from the buoy`, pts);
    }
  }

  // Terrain / water contact: damage per surface, then landing or crash.
  const ground = terrainHeight(f.dist, f.lateral, f.seed);
  const onStrip = Math.abs(f.dist - f.stripDist) < 190
    && Math.abs(f.lateral - channelCentre(f.stripDist, f.seed)) < 46;
  if (f.alt <= Math.max(ground, 0) + 3) {
    const sink = -f.vspeed;
    if (onStrip && f.speed < 78 && sink < 9 && Math.abs(f.roll) < 0.45) {
      const grade = sink < 2.2 && Math.abs(f.lateral - channelCentre(f.stripDist, f.seed)) < 14 ? "GREASED"
        : sink < 4.5 ? "FIRM" : "ROUGH";
      f.landing = { grade, sink, speed: f.speed };
      if (grade === "ROUGH") damage(f, "belly", 14);
      ev(f, "landing", `${grade} landing on the ${f.stage.strip} strip`,
        grade === "GREASED" ? 90 : grade === "FIRM" ? 55 : 25);
      finishStage(f);
    } else if (f.speed < 30 && sink < 6 && ground <= 1) {
      f.landing = { grade: "DITCHED", sink, speed: f.speed };
      damage(f, "belly", 22); ev(f, "landing", "Ditched in the fjord — mail saved, pride dented", 5);
      finishStage(f);
    } else {
      damage(f, ground > 8 ? "wing" : "belly", 46);
      damage(f, "engine", 30);
      f.crashed = true; ev(f, "crash", ground > 8 ? "Struck the fjord wall" : "Cartwheeled on the water");
      finishStage(f);
    }
  }
  if (f.dist > f.stripDist + 900 && !f.done) { // flew past the strip into the dark
    ev(f, "lost", "Overshot the strip — sortie failed, no grade");
    f.landing = { grade: "OVERSHOT", sink: 0, speed: f.speed };
    f.crashed = true; // a failed sortie earns no completion grade
    finishStage(f);
  }
  if ((f.hull.wing <= 0 || f.hull.engine <= 0 || f.hull.belly <= 0) && !f.done) {
    f.crashed = true; ev(f, "crash", "Airframe gave up"); finishStage(f);
  }
  return f;
}

export function damage(f, surface, amount) {
  const cut = amount * (1 - f.tiers.Hull * 0.16);
  f.hull[surface] = clamp(f.hull[surface] - cut, 0, 100);
  return f.hull[surface];
}

function finishStage(f) {
  f.done = true;
  if (!f.crashed) {
    const parBonus = Math.max(0, Math.round((f.stage.par - f.time) * 1.2));
    if (parBonus > 0) ev(f, "par", `Beat par by ${(f.stage.par - f.time).toFixed(0)} s`, parBonus);
    if (f.fuel > 25) ev(f, "fuel", "Tanks still sloshing", 12);
    if (f.gatesHit === f.gates.length) ev(f, "clean", "Every gate threaded", 60);
  }
  f.grade = f.crashed ? "—"
    : f.stamps >= 520 ? "S" : f.stamps >= 400 ? "A" : f.stamps >= 280 ? "B" : f.stamps >= 150 ? "C" : "D";
}

// CPU autopilot: flies gates -> drop point -> strip with the same stick
// inputs a player has. Used by the benchmark and the ?shot= staging.
export function autopilot(f) {
  const nextGate = f.gates.find((g) => g.hit === null);
  let targetLat, targetAlt;
  if (nextGate && f.dist < nextGate.dist - 30) { targetLat = nextGate.lateral; targetAlt = nextGate.alt; }
  else if (f.pod.carried) { targetLat = f.drop.lateral; targetAlt = 150; }
  else { targetLat = channelCentre(f.stripDist, f.seed); const dts = f.stripDist - f.dist; targetAlt = dts < 1600 ? clamp(dts * 0.11, 0, 130) : 130; }
  const latErr = targetLat - f.lateral;
  const altErr = targetAlt - f.alt;
  const distToStrip = f.stripDist - f.dist;
  const wantSpeed = distToStrip < 650 && !f.pod.carried ? 46 : distToStrip < 1600 && !f.pod.carried ? 56 : 74;
  // Lead the pod: release so ballistic fall + wind drift lands on the buoy.
  let drop = false;
  if (f.pod.carried && f.dist < f.drop.dist) {
    const fallTime = Math.sqrt(Math.max(0, (f.alt - 2)) / (9.8 * 1.05));
    const lead = f.speed * fallTime;
    drop = f.dist + lead >= f.drop.dist && Math.abs(f.lateral - f.drop.lateral) < 60;
  }
  return {
    pitch: clamp(altErr / 48, -0.95, 0.95),
    roll: clamp(latErr / 130, -0.85, 0.85),
    throttleDelta: clamp((wantSpeed - f.speed) / 18, -1, 1),
    drop,
  };
}

// Campaign bookkeeping: stamps, refits, feats, manifest grade.
export function newCampaign() {
  return { sortie: 0, stamps: 40, owned: [], feats: [], log: [], totalGates: 0, sGrades: 0, won: false };
}
export function buyRefit(c, id) {
  const r = REFITS.find((x) => x.id === id);
  if (!r || c.owned.includes(id)) return { ok: false, why: "already owned" };
  const sysOwned = c.owned.filter((x) => x.startsWith(r.system.toLowerCase())).length;
  if (r.tier !== sysOwned + 1) return { ok: false, why: "buy the lower tier first" };
  if (c.stamps < r.cost) return { ok: false, why: "not enough stamps" };
  c.stamps -= r.cost; c.owned.push(id);
  return { ok: true };
}
export function awardFeats(c, flights) {
  const got = new Set(c.feats);
  const add = (i, cond) => { if (cond && !got.has(i)) { got.add(i); c.feats.push(i); } };
  const gates = flights.reduce((n, f) => n + f.gatesHit, 0);
  add(0, c.stamps > 40 || flights.length > 0);
  add(1, gates >= 5); add(2, gates >= 25);
  add(3, flights.some((f) => f.pod.splash && f.pod.splash.err < 10));
  add(4, flights.some((f) => f.pod.splash && f.pod.splash.err < 4));
  add(5, flights.some((f) => f.landing?.grade === "GREASED"));
  add(6, flights.some((f) => f.landing && f.front.rain >= 0.4 && !f.crashed));
  add(7, flights.some((f) => f.thermalGain > 300));
  add(8, flights.some((f) => !f.crashed && f.fuel <= 0));
  add(9, flights.some((f) => !f.crashed && f.hull.wing === 100 && f.hull.engine === 100 && f.hull.belly === 100));
  add(10, flights.some((f) => f.bestCombo >= 5));
  add(11, flights.some((f) => f.bestCombo >= 8));
  add(12, flights.some((f) => f.stage.par - f.time > 20 && !f.crashed));
  add(13, flights.some((f) => f.stage.par - f.time > 45 && !f.crashed));
  add(14, flights.some((f) => f.sortieIdx >= 6 && f.sortieIdx <= 8 && !f.crashed));
  add(15, flights.some((f) => f.sortieIdx >= 9 && !f.crashed));
  add(16, c.owned.some((id) => id.endsWith("-3")));
  add(17, c.owned.length >= 9); add(18, c.owned.length >= 18);
  add(19, c.sortie >= 12);
  add(20, flights.some((f) => f.grade === "S"));
  c.sGrades = (c.sGrades || 0) + flights.filter((f) => f.grade === "S").length;
  add(21, c.sGrades >= 3);
  add(22, flights.some((f) => f.stageIdx === 1 && !f.crashed));
  add(23, c.won);
  return c.feats;
}
