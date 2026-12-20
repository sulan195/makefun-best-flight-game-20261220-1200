// NIGHTFREIGHT test suite — node --test tests/
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  SORTIES, REFITS, FEATS, FRONTS, newFlight, stepFlight, autopilot,
  terrainHeight, channelCentre, newCampaign, buyRefit, awardFeats, damage, rng,
} from "../game/src/sim.js";

const flyAuto = (s, st, owned = [], max = 12000) => {
  const f = newFlight(s, st, owned);
  for (let i = 0; i < max && !f.done; i++) stepFlight(f, autopilot(f), 1 / 30);
  return f;
};

test("campaign shape: 12 sorties, 24 stages, 4 fronts, 18 refits, 24 feats", () => {
  assert.equal(SORTIES.length, 12);
  assert.equal(SORTIES.flatMap((s) => s.stages).length, 24);
  assert.equal(FRONTS.length, 4);
  assert.equal(REFITS.length, 18);
  assert.equal(FEATS.length, 24);
  assert.equal(new Set(SORTIES.map((s) => s.isle)).size, 12);
});

test("terrain is continuous: no discrete steps between neighbours", () => {
  let maxJump = 0;
  for (let d = 0; d < 6000; d += 37)
    for (let lat = -600; lat < 600; lat += 41)
      maxJump = Math.max(maxJump, Math.abs(terrainHeight(d + 6, lat + 6, 7100) - terrainHeight(d, lat, 7100)));
  assert.ok(maxJump < 26, `max neighbour jump ${maxJump}`);
  assert.ok(terrainHeight(1000, channelCentre(1000, 7100), 7100) < 8, "channel stays low");
  assert.ok(terrainHeight(1000, channelCentre(1000, 7100) + 620, 7100) > 120, "fjord walls rise");
});

test("autopilot completes early sorties without crashing", () => {
  for (const s of [0, 1, 2, 3]) for (const st of [0, 1]) {
    const f = flyAuto(s, st);
    assert.ok(f.done, `sortie ${s} stage ${st} finished`);
    assert.equal(f.crashed, false, `sortie ${s} stage ${st} landing ${f.landing?.grade}`);
    assert.ok(f.gatesHit >= Math.ceil(f.gates.length / 2), "threads most gates");
  }
});

test("autopilot survives the heavy fronts with refits fitted", () => {
  const owned = REFITS.map((r) => r.id);
  let landed = 0, total = 0;
  for (let s = 6; s < 12; s++) for (const st of [0, 1]) {
    const f = flyAuto(s, st, owned);
    total++; if (f.done && !f.crashed) landed++;
  }
  assert.ok(landed >= 9, `landed ${landed}/${total} in fronts III-IV`);
});

test("pod drop is ballistic and scored by splash distance", () => {
  const f = flyAuto(0, 0);
  assert.ok(f.pod.splash, "pod splashed");
  assert.ok(f.pod.splash.err < 160, `splash err ${f.pod.splash.err}`);
  assert.ok(f.events.some((e) => e.kind === "splash"));
});

test("stall: slow flight sinks and flags stall", () => {
  const f = newFlight(0, 0);
  f.speed = 20; f.throttle = 0; f.alt = 400;
  for (let i = 0; i < 90; i++) stepFlight(f, { pitch: 0.6, roll: 0 }, 1 / 30);
  assert.equal(f.stall, true);
  assert.ok(f.vspeed < 0);
});

test("overspeed flag and speed clamp", () => {
  const f = newFlight(0, 0);
  f.speed = 200; f.alt = 500;
  stepFlight(f, { pitch: -1, roll: 0, throttleDelta: 1 }, 0.05);
  assert.ok(f.speed <= 128);
});

test("fuel exhaustion kills thrust but thermals still lift", () => {
  const f = newFlight(0, 0);
  f.fuel = 0; f.throttle = 1; f.alt = 300; f.speed = 55;
  const th = f.thermals[0]; f.dist = th.dist; f.lateral = th.lateral;
  const before = f.alt;
  for (let i = 0; i < 60; i++) { f.dist = th.dist; f.lateral = th.lateral; stepFlight(f, { pitch: 0.2, roll: 0 }, 1 / 30); }
  assert.ok(f.thermalGain > 0, "thermal gain recorded");
  assert.ok(f.alt > before - 30);
});

test("crashing into the fjord wall damages wing and engine", () => {
  const f = newFlight(0, 0);
  f.lateral = channelCentre(f.dist, f.seed) + 620;
  f.alt = terrainHeight(f.dist, f.lateral, f.seed) + 1;
  f.speed = 70; f.vspeed = -20;
  stepFlight(f, { pitch: -1, roll: 0 }, 1 / 30);
  assert.ok(f.crashed || f.hull.wing < 100);
});

test("damage respects hull refits", () => {
  const bare = newFlight(0, 0); damage(bare, "wing", 40);
  const armoured = newFlight(0, 0, REFITS.filter((r) => r.system === "Hull").map((r) => r.id));
  damage(armoured, "wing", 40);
  assert.ok(armoured.hull.wing > bare.hull.wing);
});

test("refit shop: tier order, stamp cost, duplicate refusal", () => {
  const c = newCampaign(); c.stamps = 500;
  assert.equal(buyRefit(c, "engines-2").ok, false, "tier skip refused");
  assert.equal(buyRefit(c, "engines-1").ok, true);
  assert.equal(buyRefit(c, "engines-1").ok, false, "duplicate refused");
  const poor = newCampaign(); poor.stamps = 1;
  assert.equal(buyRefit(poor, "engines-1").ok, false, "cannot afford");
});

test("feats award from real flight records", () => {
  const c = newCampaign();
  const flights = [flyAuto(0, 0), flyAuto(0, 1)];
  c.sortie = 1;
  awardFeats(c, flights);
  assert.ok(c.feats.includes(0));
  assert.ok(c.feats.length >= 2);
});

test("determinism: same seed, same flight", () => {
  const a = flyAuto(5, 1), b = flyAuto(5, 1);
  assert.equal(a.stamps, b.stamps);
  assert.equal(a.gatesHit, b.gatesHit);
  assert.equal(a.time.toFixed(6), b.time.toFixed(6));
});

test("dt spike is clamped (background tab)", () => {
  const f = newFlight(0, 0);
  const d0 = f.dist;
  stepFlight(f, { pitch: 0, roll: 0 }, 30);
  assert.ok(f.dist - d0 < 8, "one clamped tick only");
});

test("gate miss resets combo; threading builds it", () => {
  const f = newFlight(0, 0);
  const g = f.gates[0];
  f.dist = g.dist - 1; f.lateral = g.lateral + 400; f.alt = g.alt; f.combo = 4;
  stepFlight(f, { pitch: 0, roll: 0 }, 1 / 30);
  assert.equal(f.combo, 0);
  const f2 = newFlight(0, 0);
  const g2 = f2.gates[0];
  f2.dist = g2.dist - 1; f2.lateral = g2.lateral; f2.alt = g2.alt;
  stepFlight(f2, { pitch: 0, roll: 0 }, 1 / 30);
  assert.equal(f2.combo, 1);
  assert.ok(f2.stamps > 0);
});

test("rng is deterministic and bounded", () => {
  const a = rng(42), b = rng(42);
  for (let i = 0; i < 100; i++) { const v = a(); assert.equal(v, b()); assert.ok(v >= 0 && v < 1); }
});
