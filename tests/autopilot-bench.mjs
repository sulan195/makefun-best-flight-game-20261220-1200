// CPU-vs-course benchmark: the autopilot flies all 24 stages with the same
// stick inputs a player has. Prints completion, gates, pod error, landing
// grade and stamps per stage — the measured gameplay simulation.
import { SORTIES, REFITS, newFlight, stepFlight, autopilot } from "../game/src/sim.js";

let landed = 0, crashed = 0, gates = 0, gatesTotal = 0, stamps = 0, simSeconds = 0;
const t0 = performance.now();
for (let s = 0; s < 12; s++) {
  // refits accrue as the campaign progresses, like a real playthrough
  const owned = REFITS.slice(0, Math.min(18, s * 2)).map((r) => r.id);
  for (let st = 0; st < 2; st++) {
    const f = newFlight(s, st, owned);
    let stallTicks = 0;
    for (let i = 0; i < 14000 && !f.done; i++) {
      stepFlight(f, autopilot(f), 1 / 30);
      if (f.stall) stallTicks++;
    }
    simSeconds += f.time;
    gates += f.gatesHit; gatesTotal += f.gates.length; stamps += f.stamps;
    if (f.crashed) crashed++; else landed++;
    console.log(
      `sortie ${String(s + 1).padStart(2)} stage ${st + 1} ${SORTIES[s].isle.padEnd(18)} ` +
      `gates ${f.gatesHit}/${f.gates.length} combo x${Math.max(1, f.bestCombo)} ` +
      `pod ${f.pod.splash ? f.pod.splash.err.toFixed(0) + "m" : "—"} ` +
      `landing ${f.landing?.grade ?? "CRASH"} time ${f.time.toFixed(0)}s/${f.stage.par}s ` +
      `fuel ${Math.round(f.fuel)} stall ${(stallTicks / 30).toFixed(1)}s grade ${f.grade} stamps ${f.stamps}`);
  }
}
const wall = (performance.now() - t0) / 1000;
console.log(`\nTOTAL landed ${landed}/24 crashed ${crashed} gates ${gates}/${gatesTotal} ` +
  `stamps ${stamps} sim ${simSeconds.toFixed(0)}s flown in ${wall.toFixed(2)}s wall ` +
  `(${(simSeconds / wall).toFixed(0)}x realtime)`);
if (landed < 20) { console.error("BENCH FAIL: autopilot must land at least 20/24"); process.exit(1); }
