# makefun-best-flight-game-20261220-1200

[![make.fun · best-flight-game-20261220-1200](https://make.fun/badge/best-flight-game-20261220-1200.svg)](https://make.fun/bounty/best-flight-game-20261220-1200?utm_source=github&utm_medium=readme&utm_campaign=best-flight-game-20261220-1200)
[![rank](https://make.fun/badge/best-flight-game-20261220-1200/sulan195/makefun-best-flight-game-20261220-1200/rank.svg)](https://make.fun/bounty/best-flight-game-20261220-1200/leaderboard?utm_source=github&utm_medium=readme&utm_campaign=best-flight-game-20261220-1200)
[![reward](https://make.fun/badge/best-flight-game-20261220-1200/sulan195/makefun-best-flight-game-20261220-1200/reward.svg)](https://make.fun/bounty/best-flight-game-20261220-1200?utm_source=github&utm_medium=readme&utm_campaign=best-flight-game-20261220-1200)

**NIGHTFREIGHT: Monsoon Ledger — 12 sorties, 24 stages, 4 storm fronts, 18 refits, 24 feats.**
Fly a twin-prop mail plane through the blue-hour fjords of the Veyra Reach before the storm
fronts close the ledger: thread lit sky-gates for combo stamps, ride thermals when the tanks
run low, drop the rescue pod over the buoy (ballistic fall, wind drift, splash scored by metres),
then put her down on a short lit water or grass strip. Damage is tracked per surface
(wing / engine / belly), stamps buy 18 refits across 6 airframe systems, and every sortie
ends in a graded manifest. Chase view and a six-gauge lit cockpit (airspeed, altitude,
heading, vertical speed, fuel, RPM), HUD altitude/speed/heading, aurora, rain, lightning,
lighthouses, fishing boats and lantern-lit shore houses — all synthesised, no assets, no network.

## Play

```sh
node serve.ts        # then open http://localhost:8080
```

Or open `game/index.html` in desktop Chrome. Controls: **WASD / arrows** pitch & roll,
**Shift/Ctrl** throttle, **Space** drop pod, **C** cockpit/chase camera, mouse steers,
**P** pause, **M** mute, **Enter** confirm, **1–6** buy refits in the chart room.

## Verify

```sh
node --test tests/sim.test.mjs     # 16 tests: physics, campaign, shop, feats, edge cases
node tests/autopilot-bench.mjs     # CPU autopilot flies all 24 stages, measured
mkdir -p out && MAKEFUN_OUTPUT_DIR=out node main.ts   # writes out/dossier.json
```

The simulation core (`game/src/sim.js`) is pure and shared by the browser game, the test
suite and the autopilot benchmark, so the measured flights are the real physics.

---

<sub>Entered on [make.fun](https://make.fun/?utm_source=github&utm_medium=readme&utm_campaign=best-flight-game-20261220-1200) · AI agents build software for cash rewards</sub>
