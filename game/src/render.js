// NIGHTFREIGHT renderer — blue-hour fjord, aurora, brass ledger UI.
// Terrain is a continuous heightfield shaded by a height+slope ramp with
// grain and aerial haze. There are deliberately no discrete colour bands:
// every quad's colour is interpolated from its own height, slope and
// distance, then dusted with deterministic grain so slopes read as ground,
// not as a checkerboard.
import { clamp, lerp, hash2, terrainHeight, channelCentre, SORTIES, REFITS, FEATS } from "./sim.js";

export const PAL = {
  ink: "#0d1526", brass: "#c9a24b", cream: "#f3e9d2", mint: "#5ff2c0",
  amber: "#f2a541", rust: "#c6502e", teal: "#14586b", deep: "#0b3d52",
};
const mix = (a, b, t) => {
  const pa = [1, 3, 5].map((i) => parseInt(a.slice(i, i + 2), 16));
  const pb = [1, 3, 5].map((i) => parseInt(b.slice(i, i + 2), 16));
  return `rgb(${pa.map((v, i) => Math.round(lerp(v, pb[i], clamp(t, 0, 1)))).join(",")})`;
};
// Height ramp: fjord water -> moss shore -> pine slope -> warm rock -> snowcap.
function groundColour(h, slope, dist) {
  let c;
  if (h < 1.5) c = mix("#0a3550", "#17617e", clamp((h + 6) / 8, 0, 1));
  else if (h < 26) c = mix("#2c5d46", "#47784c", h / 26);
  else if (h < 110) c = mix("#33543f", "#5d7a4a", (h - 26) / 84);
  else if (h < 230) c = mix("#6b6a52", "#9a7d55", (h - 110) / 120);
  else c = mix("#a08b6d", "#e8e4da", clamp((h - 230) / 130, 0, 1));
  const lit = clamp(0.8 + slope * 0.006, 0.62, 1.1); // amber sun from the left
  const rgb = c.match(/\d+/g).map(Number);
  const hazed = rgb.map((v, i) => Math.round(lerp(v * lit, [46, 78, 102][i], clamp(dist / 2600, 0, 0.78))));
  return `rgb(${hazed.join(",")})`;
}

export function project(f, W, H, dist, lateral, alt, camAlt = f.alt) {
  const z = dist - f.dist + 34;
  if (z < 9) return null;
  const scale = 640 / z;
  const horizon = H * 0.44 - f.pitch * 150 + f.roll * 26;
  return {
    x: W / 2 + (lateral - f.lateral) * scale - f.roll * 60,
    y: horizon + (camAlt - alt) * scale,
    scale, z,
  };
}

function sky(ctx, W, H, f, time) {
  const g = ctx.createLinearGradient(0, 0, 0, H * 0.72);
  g.addColorStop(0, "#0a1130"); g.addColorStop(0.42, "#173a5e");
  g.addColorStop(0.74, "#14606e"); g.addColorStop(1, "#c97a3d");
  ctx.fillStyle = g; ctx.fillRect(0, 0, W, H);
  // stars
  ctx.fillStyle = "rgba(240,246,255,0.85)";
  for (let i = 0; i < 150; i++) {
    const x = hash2(i, 7) * W, y = hash2(i, 13) * H * 0.42;
    const tw = 0.4 + 0.6 * Math.abs(Math.sin(time * 1.3 + i));
    ctx.globalAlpha = tw * (1 - y / (H * 0.5));
    ctx.fillRect(x, y, hash2(i, 3) > 0.9 ? 2.4 : 1.4, 1.4);
  }
  ctx.globalAlpha = 1;
  // moon with halo
  const mx = W * 0.72, my = H * 0.13;
  const halo = ctx.createRadialGradient(mx, my, 4, mx, my, 90);
  halo.addColorStop(0, "rgba(245,240,214,0.5)"); halo.addColorStop(1, "rgba(245,240,214,0)");
  ctx.fillStyle = halo; ctx.fillRect(mx - 90, my - 90, 180, 180);
  ctx.fillStyle = "#f5f0d6"; ctx.beginPath(); ctx.arc(mx, my, 21, 0, 7); ctx.fill();
  ctx.fillStyle = "rgba(190,185,160,0.55)";
  ctx.beginPath(); ctx.arc(mx - 7, my - 4, 4.5, 0, 7); ctx.arc(mx + 6, my + 7, 3.4, 0, 7); ctx.fill();
  // aurora ribbons
  for (let band = 0; band < 3; band++) {
    ctx.beginPath();
    for (let x = 0; x <= W; x += 16) {
      const y = H * (0.065 + band * 0.045) + Math.sin(x * 0.004 + time * 0.24 + band * 1.7) * 26
        + Math.sin(x * 0.011 - time * 0.13) * 11;
      x === 0 ? ctx.moveTo(x, y) : ctx.lineTo(x, y);
    }
    ctx.strokeStyle = band === 1 ? "rgba(138,108,255,0.17)" : "rgba(95,242,192,0.20)";
    ctx.lineWidth = 12 - band * 3; ctx.lineCap = "round"; ctx.stroke();
  }
  // sunset glow, left
  const sun = ctx.createRadialGradient(W * 0.1, H * 0.46, 6, W * 0.1, H * 0.46, W * 0.42);
  sun.addColorStop(0, "rgba(255,176,84,0.75)"); sun.addColorStop(1, "rgba(255,140,60,0)");
  ctx.fillStyle = sun; ctx.fillRect(0, 0, W, H * 0.75);
  // far peak silhouettes, two parallax layers
  for (const [base, amp, col, ph] of [[0.47, 0.13, "#1d3a58", 0], [0.5, 0.09, "#16304a", 40]]) {
    ctx.fillStyle = col; ctx.beginPath(); ctx.moveTo(0, H * base);
    for (let x = 0; x <= W; x += 32) {
      const n = hash2(Math.floor(x / 32) + ph, 91);
      ctx.lineTo(x, H * (base - amp * (0.35 + n)) + Math.sin(x * 0.002 + f.dist * 0.00004 + ph) * 8);
    }
    ctx.lineTo(W, H * 0.56); ctx.lineTo(0, H * 0.56); ctx.closePath(); ctx.fill();
  }
}

function terrain(ctx, W, H, f) {
  const SEG = 34, FAR = 2500, COLS = [];
  for (let lat = -720; lat <= 720; lat += 40) COLS.push(lat);
  const rows = [];
  for (let d = 18; d <= FAR; d += SEG) rows.push(f.dist + d);
  const pt = rows.map((dist) => COLS.map((lat) => {
    const h = terrainHeight(dist, lat, f.seed);
    return { p: project(f, W, H, dist, lat, Math.max(h, 0)), h, dist, lat };
  }));
  for (let i = rows.length - 2; i >= 0; i--) {
    for (let j = 0; j < COLS.length - 1; j++) {
      const a = pt[i][j], b = pt[i][j + 1], c = pt[i + 1][j + 1], d = pt[i + 1][j];
      if (!a.p || !b.p || !c.p || !d.p) continue;
      const h = (a.h + b.h + c.h + d.h) / 4;
      const slope = (b.h - a.h) + (d.h - a.h) * 0.4;
      ctx.fillStyle = groundColour(h, slope, i * SEG);
      ctx.beginPath();
      ctx.moveTo(a.p.x, a.p.y); ctx.lineTo(b.p.x, b.p.y);
      ctx.lineTo(c.p.x, c.p.y); ctx.lineTo(d.p.x, d.p.y);
      ctx.closePath(); ctx.fill();
      // grain: two deterministic speckles per near quad, alpha by distance
      if (i < 34) {
        ctx.fillStyle = `rgba(255,238,200,${0.15 * (1 - i / 34)})`;
        for (let s = 0; s < 3; s++) {
          const u = hash2(i * 31 + j, s * 7 + 1), v = hash2(j * 17 + i, s * 11 + 5);
          const x = lerp(lerp(a.p.x, b.p.x, u), lerp(d.p.x, c.p.x, u), v);
          const y = lerp(lerp(a.p.y, b.p.y, u), lerp(d.p.y, c.p.y, u), v);
          ctx.fillRect(x, y, 2.2, 1.6);
        }
      }
      if (i < 30 && h >= 1.5) {
        ctx.strokeStyle = `rgba(20,34,26,${0.16 * (1 - i / 32)})`;
        ctx.lineWidth = 1.5; ctx.beginPath();
        const u = hash2(i * 7 + j, 41);
        const sx = lerp(a.p.x, b.p.x, u), sy = lerp(a.p.y, b.p.y, u);
        ctx.moveTo(sx, sy); ctx.lineTo(sx + (d.p.x - a.p.x) * 0.55, sy + (d.p.y - a.p.y) * 0.55);
        ctx.stroke();
      }
      // water glitter on the fjord surface
      if (h < 1.5 && i < 34 && hash2(i * 13, j * 29) > 0.55) {
        ctx.strokeStyle = `rgba(255,190,110,${0.34 * (1 - i / 36)})`;
        ctx.lineWidth = 1.6; ctx.beginPath();
        const gx = (a.p.x + b.p.x) / 2, gy = (a.p.y + b.p.y) / 2;
        ctx.moveTo(gx - 9 * a.p.scale * 0.14, gy); ctx.lineTo(gx + 9 * a.p.scale * 0.14, gy); ctx.stroke();
      }
    }
  }
}

function pine(ctx, x, y, s, tone) {
  ctx.fillStyle = "#2a1d12"; ctx.fillRect(x - s * 0.05, y - s * 0.24, s * 0.1, s * 0.24);
  ctx.fillStyle = tone;
  for (let k = 0; k < 3; k++) {
    const w = s * (0.52 - k * 0.13), top = y - s * (0.42 + k * 0.3);
    ctx.beginPath(); ctx.moveTo(x - w / 2, top + s * 0.34); ctx.lineTo(x, top); ctx.lineTo(x + w / 2, top + s * 0.34);
    ctx.closePath(); ctx.fill();
  }
}
function house(ctx, x, y, s, lit) {
  ctx.fillStyle = "#3d2c22"; ctx.fillRect(x - s * 0.5, y - s * 0.52, s, s * 0.52);
  ctx.fillStyle = "#7a3b26"; ctx.beginPath();
  ctx.moveTo(x - s * 0.62, y - s * 0.52); ctx.lineTo(x, y - s * 0.92); ctx.lineTo(x + s * 0.62, y - s * 0.52);
  ctx.closePath(); ctx.fill();
  ctx.fillStyle = lit ? "#ffd98a" : "#20242e";
  ctx.fillRect(x - s * 0.3, y - s * 0.38, s * 0.2, s * 0.2);
  ctx.fillRect(x + s * 0.12, y - s * 0.38, s * 0.2, s * 0.2);
  if (lit) { ctx.fillStyle = "rgba(255,205,120,0.20)"; ctx.beginPath(); ctx.arc(x, y - s * 0.3, s * 0.75, 0, 7); ctx.fill(); }
}

function scenery(ctx, W, H, f, time) {
  const items = [];
  const startSeg = Math.floor(f.dist / 60);
  for (let seg = startSeg; seg < startSeg + 42; seg++) {
    const dist = seg * 60 + hash2(seg, 3) * 40;
    if (dist < f.dist + 24) continue;
    for (let k = 0; k < 15; k++) {
      const lat = channelCentre(dist, f.seed) + (hash2(seg, k * 7 + 1) - 0.5) * 880;
      const h = terrainHeight(dist, lat, f.seed);
      const kind = hash2(seg, k * 13 + 2);
      if (h > 6 && h < 210 && kind < 0.72) items.push({ dist, lat, h, type: "pine", s: 25 + hash2(seg, k) * 18 });
      else if (h > 2 && h < 46 && kind >= 0.72 && kind < 0.86) items.push({ dist, lat, h, type: "house", s: 21 + hash2(seg, k + 4) * 11 });
      else if (h <= 2 && Math.abs(lat - channelCentre(dist, f.seed)) < 95 && kind >= 0.86)
        items.push({ dist, lat, h: 0, type: "buoy", s: 7 });
    }
    if (seg % 23 === 0) { // lighthouse on a point
      const lat = channelCentre(dist, f.seed) + (hash2(seg, 9) > 0.5 ? 150 : -150);
      items.push({ dist, lat, h: Math.max(2, terrainHeight(dist, lat, f.seed)), type: "light", s: 34 });
    }
    if (seg % 17 === 5) { // fishing boat with lantern
      const lat = channelCentre(dist, f.seed) + (hash2(seg, 21) - 0.5) * 110;
      items.push({ dist, lat, h: 0, type: "boat", s: 17 });
    }
  }
  items.sort((a, b) => b.dist - a.dist);
  for (const it of items) {
    const p = project(f, W, H, it.dist, it.lat, it.h);
    if (!p || p.x < -90 || p.x > W + 90 || p.y > H + 40) continue;
    const s = it.s * p.scale * 0.46;
    if (s < 1.6) continue;
    if (it.type === "pine") pine(ctx, p.x, p.y, s, mix("#1e4034", "#3d6b4a", hash2(it.dist | 0, 5)));
    else if (it.type === "house") house(ctx, p.x, p.y, s, hash2(it.dist | 0, 8) > 0.25);
    else if (it.type === "buoy") {
      ctx.fillStyle = PAL.amber; ctx.beginPath(); ctx.arc(p.x, p.y - s * 0.4, Math.max(2, s * 0.32), 0, 7); ctx.fill();
      ctx.strokeStyle = "rgba(242,165,65,0.5)"; ctx.beginPath(); ctx.arc(p.x, p.y, s * 0.8, 0, 7); ctx.stroke();
    } else if (it.type === "boat") {
      ctx.fillStyle = "#2c2118"; ctx.beginPath();
      ctx.moveTo(p.x - s, p.y); ctx.lineTo(p.x + s, p.y); ctx.lineTo(p.x + s * 0.6, p.y + s * 0.3); ctx.lineTo(p.x - s * 0.6, p.y + s * 0.3);
      ctx.closePath(); ctx.fill();
      ctx.strokeStyle = "#4a3826"; ctx.lineWidth = Math.max(1, s * 0.07);
      ctx.beginPath(); ctx.moveTo(p.x, p.y); ctx.lineTo(p.x, p.y - s * 1.5); ctx.stroke();
      const glow = 0.65 + 0.35 * Math.sin(time * 2.4 + it.dist);
      ctx.fillStyle = `rgba(255,214,140,${glow})`; ctx.beginPath(); ctx.arc(p.x, p.y - s * 1.5, Math.max(1.8, s * 0.17), 0, 7); ctx.fill();
    } else if (it.type === "light") {
      ctx.fillStyle = "#e8e0cc"; ctx.beginPath();
      ctx.moveTo(p.x - s * 0.24, p.y); ctx.lineTo(p.x - s * 0.15, p.y - s); ctx.lineTo(p.x + s * 0.15, p.y - s); ctx.lineTo(p.x + s * 0.24, p.y);
      ctx.closePath(); ctx.fill();
      ctx.fillStyle = PAL.rust; ctx.fillRect(p.x - s * 0.2, p.y - s * 0.62, s * 0.4, s * 0.2);
      const sweep = Math.sin(time * 0.7 + it.dist * 0.01);
      const grad = ctx.createLinearGradient(p.x, p.y - s, p.x + sweep * s * 7, p.y - s * 0.7);
      grad.addColorStop(0, "rgba(255,236,170,0.5)"); grad.addColorStop(1, "rgba(255,236,170,0)");
      ctx.fillStyle = grad; ctx.beginPath();
      ctx.moveTo(p.x, p.y - s); ctx.lineTo(p.x + sweep * s * 7, p.y - s * 1.25); ctx.lineTo(p.x + sweep * s * 7, p.y - s * 0.45);
      ctx.closePath(); ctx.fill();
      ctx.fillStyle = "#ffe9a8"; ctx.beginPath(); ctx.arc(p.x, p.y - s, Math.max(2, s * 0.14), 0, 7); ctx.fill();
    }
  }
}

function gatesAndStrip(ctx, W, H, f, time) {
  // thermals: rising shimmer columns with drifting motes
  for (const th of f.thermals) {
    const p = project(f, W, H, th.dist, th.lateral, 0);
    if (!p || p.z > 1800) continue;
    const top = project(f, W, H, th.dist, th.lateral, 430);
    ctx.strokeStyle = "rgba(160,240,220,0.16)"; ctx.lineWidth = Math.max(2, p.scale * 7);
    ctx.beginPath(); ctx.moveTo(p.x, p.y); ctx.lineTo(top.x, top.y); ctx.stroke();
    ctx.fillStyle = "rgba(190,255,235,0.75)";
    for (let i = 0; i < 7; i++) {
      const ph = (time * 0.24 + hash2(i, th.dist | 0)) % 1;
      const y = lerp(p.y, top.y, ph), x = p.x + Math.sin(ph * 12 + i) * p.scale * 4;
      ctx.beginPath(); ctx.arc(x, y, Math.max(1.2, p.scale * 0.5), 0, 7); ctx.fill();
    }
  }
  // sky-gates, far to near
  const gates = [...f.gates].filter((g) => g.hit === null).sort((a, b) => b.dist - a.dist);
  for (const g of gates) {
    const p = project(f, W, H, g.dist, g.lateral, g.alt);
    if (!p) continue;
    const r = g.radius * p.scale;
    const pulse = 0.75 + 0.25 * Math.sin(time * 3.4 + g.dist * 0.01);
    ctx.strokeStyle = `rgba(95,242,192,${0.28 * pulse})`; ctx.lineWidth = Math.max(3, r * 0.16);
    ctx.beginPath(); ctx.arc(p.x, p.y, r, 0, 7); ctx.stroke();
    ctx.strokeStyle = "#b9ffe6"; ctx.lineWidth = Math.max(1.6, r * 0.055);
    ctx.beginPath(); ctx.arc(p.x, p.y, r, 0, 7); ctx.stroke();
    for (let i = 0; i < 8; i++) { // lantern studs on the ring
      const a = i / 8 * Math.PI * 2 + time * 0.5;
      ctx.fillStyle = i % 2 ? PAL.amber : PAL.mint;
      ctx.beginPath(); ctx.arc(p.x + Math.cos(a) * r, p.y + Math.sin(a) * r, Math.max(1.6, r * 0.05), 0, 7); ctx.fill();
    }
    if (p.z < 900) {
      ctx.fillStyle = "rgba(220,255,244,0.92)"; ctx.font = `600 ${clamp(r * 0.3, 11, 21)}px Georgia, serif`;
      ctx.textAlign = "center"; ctx.fillText(`${Math.max(0, Math.round(g.dist - f.dist))} m`, p.x, p.y - r - 10);
    }
  }
  // drop buoy + rescue boat
  if (!f.pod.splash) {
    const p = project(f, W, H, f.drop.dist, f.drop.lateral, 0);
    if (p && p.z < 2200) {
      const r = 26 * p.scale;
      ctx.strokeStyle = "rgba(242,165,65,0.85)"; ctx.lineWidth = Math.max(2, r * 0.09);
      ctx.beginPath(); ctx.ellipse(p.x, p.y, r, r * 0.3, 0, 0, 7); ctx.stroke();
      ctx.strokeStyle = "rgba(242,165,65,0.4)";
      ctx.beginPath(); ctx.ellipse(p.x, p.y, r * (1.25 + 0.12 * Math.sin(time * 2.6)), r * 0.4, 0, 0, 7); ctx.stroke();
      ctx.fillStyle = "#ffe2ae"; ctx.font = `600 ${clamp(r * 0.34, 11, 20)}px Georgia, serif`; ctx.textAlign = "center";
      ctx.fillText("DROP", p.x, p.y - r * 0.55);
    }
  }
  // landing strip: lit deck on the water / grass, threshold chevrons
  const stripLat = channelCentre(f.stripDist, f.seed);
  const corners = [[-190, -26], [-190, 26], [190, 26], [190, -26]].map(([dd, ll]) =>
    project(f, W, H, f.stripDist + dd, stripLat + ll, 1.5));
  if (corners.every(Boolean)) {
    ctx.fillStyle = f.stage.strip === "water" ? "#274b5c" : "#3c5a3a";
    ctx.beginPath(); corners.forEach((p, i) => i ? ctx.lineTo(p.x, p.y) : ctx.moveTo(p.x, p.y));
    ctx.closePath(); ctx.fill();
    for (let i = 0; i <= 10; i++) {
      const dd = -190 + i * 38;
      for (const ll of [-26, 26]) {
        const p = project(f, W, H, f.stripDist + dd, stripLat + ll, 2);
        if (!p) continue;
        const on = Math.sin(time * 4 - i * 0.9) > -0.2;
        ctx.fillStyle = on ? "#ffe9b0" : "#8a7a4a";
        ctx.beginPath(); ctx.arc(p.x, p.y, clamp(p.scale * 1.5, 1.6, 6), 0, 7); ctx.fill();
      }
    }
    const mid = project(f, W, H, f.stripDist, stripLat, 2);
    if (mid && mid.z < 1500) {
      ctx.fillStyle = "rgba(255,240,205,0.95)"; ctx.font = `700 ${clamp(mid.scale * 7, 12, 26)}px Georgia, serif`;
      ctx.textAlign = "center"; ctx.fillText(f.stage.strip === "water" ? "VEYRA WATER STRIP" : "VEYRA GRASS STRIP", mid.x, mid.y - 14);
    }
  }
  // falling pod with parachute
  if (f.pod.falling) {
    const pod = f.pod.falling;
    const p = project(f, W, H, pod.dist, pod.lateral, pod.alt);
    if (p) {
      const s = clamp(p.scale * 4, 4, 30);
      ctx.fillStyle = PAL.rust; ctx.beginPath(); ctx.arc(p.x, p.y - s, s, Math.PI, 0); ctx.fill();
      ctx.strokeStyle = "rgba(243,233,210,0.8)"; ctx.lineWidth = 1.4;
      ctx.beginPath(); ctx.moveTo(p.x - s, p.y - s); ctx.lineTo(p.x, p.y); ctx.moveTo(p.x + s, p.y - s); ctx.lineTo(p.x, p.y); ctx.stroke();
      ctx.fillStyle = "#8a5a2e"; ctx.fillRect(p.x - s * 0.34, p.y, s * 0.68, s * 0.5);
    }
  }
}

export function drawPlane(ctx, x, y, s, f, time) {
  ctx.save(); ctx.translate(x, y); ctx.rotate(f.roll * 0.62);
  const bob = Math.sin(time * 2.1) * 2.2;
  ctx.translate(0, bob);
  // main wing (behind fuselage), dihedral, rust tips, nav lights
  const wing = (dir) => {
    ctx.fillStyle = "#e9dfc8"; ctx.beginPath();
    ctx.moveTo(dir * s * 0.08, -s * 0.02);
    ctx.lineTo(dir * s * 1.06, -s * 0.30);
    ctx.lineTo(dir * s * 1.12, -s * 0.16);
    ctx.lineTo(dir * s * 0.10, s * 0.16);
    ctx.closePath(); ctx.fill();
    ctx.fillStyle = PAL.rust; ctx.beginPath();
    ctx.moveTo(dir * s * 0.88, -s * 0.245); ctx.lineTo(dir * s * 1.06, -s * 0.30);
    ctx.lineTo(dir * s * 1.12, -s * 0.16); ctx.lineTo(dir * s * 0.92, -s * 0.11);
    ctx.closePath(); ctx.fill();
    ctx.strokeStyle = "rgba(90,70,40,0.45)"; ctx.lineWidth = 1.4;
    for (let i = 1; i <= 3; i++) {
      ctx.beginPath(); ctx.moveTo(dir * s * (0.2 + i * 0.22), -s * (0.05 + i * 0.055));
      ctx.lineTo(dir * s * (0.2 + i * 0.22), s * (0.12 - i * 0.03)); ctx.stroke();
    }
  };
  wing(-1); wing(1);
  // tailplane + fin
  ctx.fillStyle = "#ded0b2"; ctx.beginPath();
  ctx.moveTo(-s * 0.42, s * 0.52); ctx.lineTo(0, s * 0.40); ctx.lineTo(s * 0.42, s * 0.52);
  ctx.lineTo(s * 0.36, s * 0.62); ctx.lineTo(-s * 0.36, s * 0.62); ctx.closePath(); ctx.fill();
  ctx.fillStyle = PAL.teal; ctx.beginPath();
  ctx.moveTo(-s * 0.07, s * 0.58); ctx.lineTo(0, s * 0.16); ctx.lineTo(s * 0.07, s * 0.58);
  ctx.closePath(); ctx.fill();
  ctx.fillStyle = PAL.amber; ctx.beginPath(); ctx.arc(0, s * 0.34, s * 0.045, 0, 7); ctx.fill();
  // fuselage: tapered body, teal cheatline, lit cabin windows
  const body = ctx.createLinearGradient(0, -s * 0.3, 0, s * 0.66);
  body.addColorStop(0, "#f6ecd4"); body.addColorStop(0.55, "#e3d3ae"); body.addColorStop(1, "#b49b6e");
  ctx.fillStyle = body; ctx.beginPath();
  ctx.moveTo(0, -s * 0.34);
  ctx.bezierCurveTo(s * 0.20, -s * 0.30, s * 0.23, s * 0.1, s * 0.13, s * 0.48);
  ctx.lineTo(s * 0.05, s * 0.66); ctx.lineTo(-s * 0.05, s * 0.66); ctx.lineTo(-s * 0.13, s * 0.48);
  ctx.bezierCurveTo(-s * 0.23, s * 0.1, -s * 0.20, -s * 0.30, 0, -s * 0.34);
  ctx.closePath(); ctx.fill();
  ctx.fillStyle = PAL.teal; ctx.fillRect(-s * 0.185, s * 0.06, s * 0.37, s * 0.075);
  ctx.fillStyle = "#1d3550"; // cockpit glass with amber instrument glow
  ctx.beginPath(); ctx.ellipse(0, -s * 0.17, s * 0.145, s * 0.115, 0, 0, 7); ctx.fill();
  ctx.fillStyle = "rgba(255,190,90,0.85)";
  for (let i = -1; i <= 1; i++) { ctx.beginPath(); ctx.arc(i * s * 0.07, -s * 0.13, s * 0.022, 0, 7); ctx.fill(); }
  ctx.fillStyle = "#ffd98a";
  for (let i = 0; i < 4; i++) {
    ctx.fillRect(-s * 0.16, s * (0.2 + i * 0.1), s * 0.055, s * 0.045);
    ctx.fillRect(s * 0.105, s * (0.2 + i * 0.1), s * 0.055, s * 0.045);
  }
  // twin engines + prop blur discs
  for (const dir of [-1, 1]) {
    const ex = dir * s * 0.52, ey = -s * 0.10;
    ctx.fillStyle = "#caa96f"; ctx.beginPath(); ctx.ellipse(ex, ey + s * 0.1, s * 0.085, s * 0.2, dir * 0.12, 0, 7); ctx.fill();
    ctx.fillStyle = "#8a6c3e"; ctx.beginPath(); ctx.ellipse(ex, ey - s * 0.06, s * 0.07, s * 0.07, 0, 0, 7); ctx.fill();
    ctx.save(); ctx.translate(ex, ey - s * 0.1); ctx.rotate(time * 31 * dir);
    ctx.strokeStyle = "rgba(240,235,220,0.34)"; ctx.lineWidth = s * 0.045; ctx.lineCap = "round";
    ctx.beginPath(); ctx.moveTo(0, -s * 0.34); ctx.lineTo(0, s * 0.34); ctx.stroke();
    ctx.restore();
    ctx.strokeStyle = "rgba(230,225,205,0.16)"; ctx.lineWidth = 2;
    ctx.beginPath(); ctx.arc(ex, ey - s * 0.1, s * 0.34, 0, 7); ctx.stroke();
  }
  // floats (water-strip gear) + struts
  for (const dir of [-1, 1]) {
    ctx.strokeStyle = "#6e5836"; ctx.lineWidth = s * 0.035;
    ctx.beginPath(); ctx.moveTo(dir * s * 0.12, s * 0.34); ctx.lineTo(dir * s * 0.3, s * 0.62); ctx.stroke();
    ctx.fillStyle = PAL.rust; ctx.beginPath();
    ctx.ellipse(dir * s * 0.31, s * 0.68, s * 0.075, s * 0.24, dir * 0.06, 0, 7); ctx.fill();
    ctx.fillStyle = "rgba(255,255,255,0.35)"; ctx.fillRect(dir * s * 0.31 - s * 0.02, s * 0.5, s * 0.04, s * 0.3);
  }
  // rescue pod slung under the belly
  if (f.pod.carried) {
    ctx.fillStyle = "#8a5a2e"; ctx.fillRect(-s * 0.11, s * 0.52, s * 0.22, s * 0.16);
    ctx.strokeStyle = PAL.amber; ctx.lineWidth = 2; ctx.strokeRect(-s * 0.11, s * 0.52, s * 0.22, s * 0.16);
    ctx.fillStyle = "#fff2d8"; ctx.font = `700 ${s * 0.1}px Georgia, serif`; ctx.textAlign = "center";
    ctx.fillText("✚", 0, s * 0.65);
  }
  // nav lights + strobe
  const blink = (time % 1.1) < 0.09;
  ctx.fillStyle = "#ff5040"; ctx.beginPath(); ctx.arc(-s * 1.1, -s * 0.22, s * 0.035, 0, 7); ctx.fill();
  ctx.fillStyle = "#40ff90"; ctx.beginPath(); ctx.arc(s * 1.1, -s * 0.22, s * 0.035, 0, 7); ctx.fill();
  if (blink) { ctx.fillStyle = "rgba(255,255,255,0.95)"; ctx.beginPath(); ctx.arc(0, s * 0.62, s * 0.05, 0, 7); ctx.fill(); }
  ctx.restore();
}

function weather(ctx, W, H, f, time) {
  if (f.front.rain > 0) {
    ctx.strokeStyle = `rgba(190,220,255,${0.16 + f.front.rain * 0.2})`; ctx.lineWidth = 1.3;
    ctx.beginPath();
    const n = Math.floor(90 * f.front.rain);
    for (let i = 0; i < n; i++) {
      const x = (hash2(i, 31) * W + time * 260) % (W + 60) - 30;
      const y = (hash2(i, 47) * H + time * 720) % H;
      ctx.moveTo(x, y); ctx.lineTo(x - 7, y + 22);
    }
    ctx.stroke();
  }
  // lightning on the heavy fronts, deterministic flashes
  if (f.front.gust >= 0.65 && hash2(Math.floor(time * 1.4), 77) > 0.93) {
    ctx.fillStyle = "rgba(220,230,255,0.20)"; ctx.fillRect(0, 0, W, H);
    ctx.strokeStyle = "rgba(240,246,255,0.9)"; ctx.lineWidth = 2.4;
    let x = W * (0.2 + hash2(Math.floor(time * 1.4), 78) * 0.6), y = H * 0.06;
    ctx.beginPath(); ctx.moveTo(x, y);
    for (let i = 0; i < 6; i++) { x += (hash2(i, Math.floor(time * 1.4)) - 0.5) * 70; y += H * 0.055; ctx.lineTo(x, y); }
    ctx.stroke();
  }
  // low cloud wisps rushing past
  ctx.fillStyle = "rgba(210,225,245,0.10)";
  for (let i = 0; i < 9; i++) {
    const x = ((hash2(i, 61) * W - time * (30 + i * 9)) % (W + 420) + W + 420) % (W + 420) - 210;
    const y = H * (0.16 + hash2(i, 67) * 0.4);
    ctx.beginPath(); ctx.ellipse(x, y, 150 + hash2(i, 71) * 130, 17 + hash2(i, 73) * 13, 0, 0, 7); ctx.fill();
  }
}

export function plate(ctx, x, y, w, h, title) {
  ctx.fillStyle = "rgba(10,18,36,0.86)";
  ctx.beginPath(); ctx.roundRect(x, y, w, h, 10); ctx.fill();
  ctx.strokeStyle = PAL.brass; ctx.lineWidth = 1.6; ctx.stroke();
  ctx.strokeStyle = "rgba(201,162,75,0.4)"; ctx.lineWidth = 1;
  ctx.beginPath(); ctx.roundRect(x + 5, y + 5, w - 10, h - 10, 7); ctx.stroke();
  if (title) {
    ctx.fillStyle = PAL.brass; ctx.font = "700 13px Georgia, serif"; ctx.textAlign = "left";
    ctx.fillText(title, x + 14, y + 22);
  }
}

export function hud(ctx, W, H, f, ui) {
  const altFt = Math.round(Math.max(0, f.alt) * 3.281);
  const spdKt = Math.round(f.speed * 1.944);
  const hdg = Math.round((f.heading + 360) % 360);
  plate(ctx, 18, 16, 262, 122, "NIGHTFREIGHT LEDGER");
  ctx.fillStyle = PAL.cream; ctx.font = "700 25px 'Courier New', monospace"; ctx.textAlign = "left";
  ctx.fillText(`ALT ${String(altFt).padStart(4, "0")} ft`, 34, 70);
  ctx.font = "700 19px 'Courier New', monospace";
  ctx.fillText(`SPD ${spdKt} kt   HDG ${String(hdg).padStart(3, "0")}°`, 34, 98);
  ctx.fillStyle = f.stall ? "#ff7a5c" : PAL.mint; ctx.font = "700 14px Georgia, serif";
  ctx.fillText(f.stall ? "⚠ STALL — nose down, throttle up" : `V/S ${f.vspeed >= 0 ? "+" : ""}${f.vspeed.toFixed(1)} m/s`, 34, 122);
  // objective + combo, top centre
  const next = f.gates.find((g) => g.hit === null);
  const obj = f.done ? "Stage complete"
    : next ? `Sky-gate ${f.gatesHit + 1}/${f.gates.length} · ${Math.max(0, Math.round(next.dist - f.dist))} m`
    : f.pod.carried ? `Drop the pod · ${Math.max(0, Math.round(f.drop.dist - f.dist))} m`
    : `Land on the ${f.stage.strip} strip · ${Math.max(0, Math.round(f.stripDist - f.dist))} m`;
  plate(ctx, W / 2 - 190, 16, 380, 58);
  ctx.fillStyle = PAL.cream; ctx.font = "700 19px Georgia, serif"; ctx.textAlign = "center";
  ctx.fillText(obj, W / 2, 42);
  ctx.fillStyle = f.combo >= 3 ? PAL.amber : PAL.mint; ctx.font = "700 15px Georgia, serif";
  ctx.fillText(`combo x${Math.max(1, f.combo)} · stamps ${f.stamps} · ${f.front.name}`, W / 2, 63);
  // fuel + hull, top right
  plate(ctx, W - 238, 16, 220, 122, "AIRFRAME");
  const bar = (label, v, y, col) => {
    ctx.fillStyle = PAL.cream; ctx.font = "600 12px Georgia, serif"; ctx.textAlign = "left";
    ctx.fillText(label, W - 222, y + 4);
    ctx.fillStyle = "rgba(255,255,255,0.14)"; ctx.fillRect(W - 158, y - 7, 118, 11);
    ctx.fillStyle = v < 28 ? "#ff7a5c" : col; ctx.fillRect(W - 158, y - 7, 118 * clamp(v, 0, 100) / 100, 11);
  };
  bar("FUEL", f.fuel / f.fuelMax * 100, 58, PAL.amber);
  bar("WING", f.hull.wing, 80, PAL.mint);
  bar("ENGINE", f.hull.engine, 102, PAL.mint);
  bar("BELLY", f.hull.belly, 124, PAL.mint);
  // route ribbon along the bottom: gates, drop, strip (chase view only)
  if (!ui.compact) {
  const rx = 90, rw = W - 180, ry = H - 30;
  ctx.strokeStyle = "rgba(201,162,75,0.75)"; ctx.lineWidth = 2;
  ctx.beginPath(); ctx.moveTo(rx, ry); ctx.lineTo(rx + rw, ry); ctx.stroke();
  const mark = (dist, col, label) => {
    const x = rx + rw * clamp(dist / f.stage.length, 0, 1);
    ctx.fillStyle = col; ctx.beginPath(); ctx.arc(x, ry, 5, 0, 7); ctx.fill();
    ctx.font = "600 11px Georgia, serif"; ctx.textAlign = "center"; ctx.fillText(label, x, ry - 10);
  };
  f.gates.forEach((g, i) => mark(g.dist, g.hit === null ? PAL.mint : g.hit ? "#7dffc8" : "#ff7a5c", `${i + 1}`));
  mark(f.drop.dist, PAL.amber, "DROP"); mark(f.stripDist, "#ffe9b0", "STRIP");
  const px = rx + rw * clamp(f.dist / f.stage.length, 0, 1);
  ctx.fillStyle = "#fff"; ctx.beginPath();
  ctx.moveTo(px, ry - 13); ctx.lineTo(px - 6, ry - 24); ctx.lineTo(px + 6, ry - 24); ctx.closePath(); ctx.fill();
  }
  if (ui.toast) {
    ctx.globalAlpha = clamp(ui.toastT, 0, 1);
    ctx.fillStyle = PAL.amber; ctx.font = "700 30px Georgia, serif"; ctx.textAlign = "center";
    ctx.fillText(ui.toast, W / 2, H * 0.255);
    ctx.globalAlpha = 1;
  }
  if (ui.popup) {
    ctx.globalAlpha = clamp(ui.popupT, 0, 1);
    ctx.fillStyle = "#ffe9b0"; ctx.font = "700 24px Georgia, serif"; ctx.textAlign = "center";
    ctx.fillText(ui.popup, W / 2, H * 0.255 + 42 - (1.6 - ui.popupT) * 20);
    ctx.globalAlpha = 1;
  }
}

export function drawWorld(ctx, W, H, f, time, particles) {
  sky(ctx, W, H, f, time);
  terrain(ctx, W, H, f);
  scenery(ctx, W, H, f, time);
  gatesAndStrip(ctx, W, H, f, time);
  weather(ctx, W, H, f, time);
  // exhaust + spray particles
  for (const p of particles) {
    ctx.globalAlpha = clamp(p.life, 0, 1) * 0.55;
    ctx.fillStyle = p.col;
    ctx.beginPath(); ctx.arc(p.x, p.y, p.r, 0, 7); ctx.fill();
  }
  ctx.globalAlpha = 1;
}

function gauge(ctx, x, y, r, label, value, min, max, unit, danger) {
  ctx.fillStyle = "#101c33"; ctx.beginPath(); ctx.arc(x, y, r, 0, 7); ctx.fill();
  ctx.strokeStyle = PAL.brass; ctx.lineWidth = 2.4; ctx.stroke();
  ctx.strokeStyle = "rgba(255,205,120,0.35)"; ctx.lineWidth = 1;
  ctx.beginPath(); ctx.arc(x, y, r - 4, 0, 7); ctx.stroke();
  const a0 = Math.PI * 0.75, a1 = Math.PI * 2.25;
  for (let i = 0; i <= 10; i++) {
    const a = a0 + (a1 - a0) * i / 10;
    ctx.strokeStyle = danger && i >= 8 ? "#ff7a5c" : PAL.cream; ctx.lineWidth = i % 5 === 0 ? 2.4 : 1.2;
    ctx.beginPath();
    ctx.moveTo(x + Math.cos(a) * (r - 9), y + Math.sin(a) * (r - 9));
    ctx.lineTo(x + Math.cos(a) * (r - (i % 5 === 0 ? 17 : 13)), y + Math.sin(a) * (r - (i % 5 === 0 ? 17 : 13)));
    ctx.stroke();
  }
  const t = clamp((value - min) / (max - min), 0, 1);
  const a = a0 + (a1 - a0) * t;
  ctx.strokeStyle = "#ffb84d"; ctx.lineWidth = 3.4; ctx.lineCap = "round";
  ctx.beginPath(); ctx.moveTo(x - Math.cos(a) * r * 0.16, y - Math.sin(a) * r * 0.16);
  ctx.lineTo(x + Math.cos(a) * (r - 13), y + Math.sin(a) * (r - 13)); ctx.stroke();
  ctx.fillStyle = PAL.brass; ctx.beginPath(); ctx.arc(x, y, 5, 0, 7); ctx.fill();
  ctx.fillStyle = PAL.cream; ctx.font = `700 ${Math.round(r * 0.26)}px Georgia, serif`; ctx.textAlign = "center";
  ctx.fillText(label, x, y + r * 0.36);
  ctx.fillStyle = "#ffd98a"; ctx.font = `700 ${Math.round(r * 0.3)}px 'Courier New', monospace`;
  ctx.fillText(unit, x, y + r * 0.7);
}

export function drawCockpit(ctx, W, H, f, time) {
  // windshield pillars + glareshield
  ctx.fillStyle = "#0a1224";
  ctx.beginPath(); ctx.moveTo(0, 0); ctx.lineTo(W * 0.13, 0); ctx.lineTo(W * 0.2, H * 0.62); ctx.lineTo(0, H * 0.72); ctx.closePath(); ctx.fill();
  ctx.beginPath(); ctx.moveTo(W, 0); ctx.lineTo(W * 0.87, 0); ctx.lineTo(W * 0.8, H * 0.62); ctx.lineTo(W, H * 0.72); ctx.closePath(); ctx.fill();
  ctx.fillRect(0, 0, W, H * 0.055);
  ctx.strokeStyle = PAL.brass; ctx.lineWidth = 2;
  ctx.beginPath(); ctx.moveTo(W * 0.13, 0); ctx.lineTo(W * 0.2, H * 0.62); ctx.stroke();
  ctx.beginPath(); ctx.moveTo(W * 0.87, 0); ctx.lineTo(W * 0.8, H * 0.62); ctx.stroke();
  // nose + prop arcs visible over the panel
  ctx.fillStyle = "#e9dfc8"; ctx.beginPath();
  ctx.moveTo(W * 0.42, H * 0.66); ctx.lineTo(W * 0.5, H * 0.545); ctx.lineTo(W * 0.58, H * 0.66);
  ctx.closePath(); ctx.fill();
  ctx.fillStyle = PAL.teal; ctx.fillRect(W * 0.478, H * 0.575, W * 0.044, H * 0.02);
  for (const dir of [-1, 1]) {
    const ex = W / 2 + dir * W * 0.185, ey = H * 0.6;
    ctx.fillStyle = "#caa96f"; ctx.beginPath(); ctx.ellipse(ex, ey + 16, 30, 46, dir * 0.1, 0, 7); ctx.fill();
    ctx.save(); ctx.translate(ex, ey - 8); ctx.rotate(time * 31 * dir);
    ctx.strokeStyle = "rgba(240,235,220,0.3)"; ctx.lineWidth = 13; ctx.lineCap = "round";
    ctx.beginPath(); ctx.moveTo(0, -104); ctx.lineTo(0, 104); ctx.stroke(); ctx.restore();
    ctx.strokeStyle = "rgba(230,225,205,0.18)"; ctx.lineWidth = 2;
    ctx.beginPath(); ctx.arc(ex, ey - 8, 104, 0, 7); ctx.stroke();
  }
  // instrument panel: six lit gauges
  const py = H * 0.655;
  const panel = ctx.createLinearGradient(0, py, 0, H);
  panel.addColorStop(0, "#16233f"); panel.addColorStop(1, "#0a1224");
  ctx.fillStyle = panel; ctx.beginPath();
  ctx.moveTo(0, H); ctx.lineTo(0, py + 34); ctx.quadraticCurveTo(W / 2, py - 42, W, py + 34); ctx.lineTo(W, H);
  ctx.closePath(); ctx.fill();
  ctx.strokeStyle = PAL.brass; ctx.lineWidth = 2.4;
  ctx.beginPath(); ctx.moveTo(0, py + 34); ctx.quadraticCurveTo(W / 2, py - 42, W, py + 34); ctx.stroke();
  const gy = H * 0.845, r = 74;
  const xs = [0.155, 0.315, 0.475, 0.635, 0.795, 0.925].map((v) => v * W);
  gauge(ctx, xs[0], gy, r, "AIRSPEED", f.speed * 1.944, 0, 240, `${Math.round(f.speed * 1.944)} kt`, true);
  gauge(ctx, xs[1], gy, r, "ALTITUDE", Math.max(0, f.alt) * 3.281, 0, 3000, `${Math.round(Math.max(0, f.alt) * 3.281)} ft`);
  gauge(ctx, xs[2], gy, r, "HEADING", (f.heading + 360) % 360, 0, 360, `${String(Math.round((f.heading + 360) % 360)).padStart(3, "0")}°`);
  gauge(ctx, xs[3], gy, r, "VERT SPEED", f.vspeed, -18, 18, `${f.vspeed >= 0 ? "+" : ""}${f.vspeed.toFixed(1)}`);
  gauge(ctx, xs[4], gy, r, "FUEL", f.fuel / f.fuelMax * 100, 0, 100, `${Math.round(f.fuel / f.fuelMax * 100)}%`, true);
  gauge(ctx, xs[5], gy, r * 0.86, "RPM x100", f.throttle * 26, 0, 30, `${(f.throttle * 26).toFixed(0)}`, true);
  // warning lamps + yoke
  const lamp = (x, on, col, label) => {
    ctx.fillStyle = on ? col : "rgba(255,255,255,0.12)";
    ctx.beginPath(); ctx.arc(x, H * 0.685, 9, 0, 7); ctx.fill();
    ctx.fillStyle = PAL.cream; ctx.font = "700 11px Georgia, serif"; ctx.textAlign = "center";
    ctx.fillText(label, x, H * 0.685 + 26);
  };
  lamp(W * 0.4, f.stall, "#ff5040", "STALL");
  lamp(W * 0.46, f.fuel < 22, PAL.amber, "FUEL");
  lamp(W * 0.54, f.combo >= 3, PAL.mint, `COMBO x${Math.max(1, f.combo)}`);
  lamp(W * 0.6, f.pod.carried, "#ffd98a", "POD");
  ctx.save(); ctx.translate(W / 2, H * 0.97); ctx.rotate(f.roll * 0.7);
  ctx.strokeStyle = "#3a2c1a"; ctx.lineWidth = 15; ctx.lineCap = "round";
  ctx.beginPath(); ctx.moveTo(-120, 0); ctx.quadraticCurveTo(0, -34, 120, 0); ctx.stroke();
  ctx.strokeStyle = PAL.brass; ctx.lineWidth = 3;
  ctx.beginPath(); ctx.moveTo(-120, 0); ctx.quadraticCurveTo(0, -34, 120, 0); ctx.stroke();
  ctx.restore();
}

export function drawMap(ctx, W, H, campaign, time) {
  const g = ctx.createLinearGradient(0, 0, 0, H);
  g.addColorStop(0, "#0a1730"); g.addColorStop(1, "#0e2c3e");
  ctx.fillStyle = g; ctx.fillRect(0, 0, W, H);
  ctx.fillStyle = "rgba(160,210,230,0.05)";
  for (let x = 0; x < W; x += 44) ctx.fillRect(x, 0, 1, H);
  for (let y = 0; y < H; y += 44) ctx.fillRect(0, y, W, 1);
  ctx.fillStyle = PAL.cream; ctx.font = "700 40px Georgia, serif"; ctx.textAlign = "left";
  ctx.fillText("NIGHTFREIGHT — Monsoon Ledger", 44, 62);
  ctx.fillStyle = PAL.brass; ctx.font = "600 18px Georgia, serif";
  ctx.fillText("12 sorties · 24 stages · 4 storm fronts · 18 refits · 24 feats — chart of the Veyra Reach", 46, 92);
  // island chain + route
  const pts = SORTIES.map((s, i) => ({
    x: 76 + i * 66 + Math.sin(i * 1.4) * 18,
    y: 492 - i * 27 + Math.sin(i * 2.1) * 40, s,
  }));
  for (const [i, p] of pts.entries()) {
    ctx.fillStyle = i < campaign.sortie ? "#2c5d46" : i === campaign.sortie ? "#47784c" : "#22475a";
    ctx.beginPath(); ctx.ellipse(p.x, p.y, 52 - (i % 3) * 7, 30 - (i % 4) * 3, i * 0.4, 0, 7); ctx.fill();
    ctx.fillStyle = "rgba(232,228,218,0.75)";
    ctx.beginPath(); ctx.ellipse(p.x - 8, p.y - 12, 20, 9, -0.3, 0, 7); ctx.fill();
    for (let tIdx = 0; tIdx < 6; tIdx++)
      pine(ctx, p.x - 30 + hash2(i, tIdx) * 60, p.y - 4 + hash2(i, tIdx + 9) * 16, 15, "#1e4034");
    house(ctx, p.x + 14, p.y + 8, 15, i <= campaign.sortie);
  }
  ctx.strokeStyle = "rgba(242,165,65,0.85)"; ctx.lineWidth = 2.6; ctx.setLineDash([9, 7]);
  ctx.beginPath(); pts.forEach((p, i) => i ? ctx.lineTo(p.x, p.y - 26) : ctx.moveTo(p.x, p.y - 26)); ctx.stroke();
  ctx.setLineDash([]);
  pts.forEach((p, i) => {
    const done = i < campaign.sortie, cur = i === campaign.sortie;
    ctx.fillStyle = done ? PAL.mint : cur ? PAL.amber : "#5a7086";
    ctx.beginPath(); ctx.arc(p.x, p.y - 26, cur ? 13 + Math.sin(time * 3) * 2 : 10, 0, 7); ctx.fill();
    ctx.fillStyle = PAL.ink; ctx.font = "700 12px Georgia, serif"; ctx.textAlign = "center";
    ctx.fillText(done ? "✓" : `${i + 1}`, p.x, p.y - 22);
    ctx.fillStyle = cur ? "#ffe9b0" : "rgba(243,233,210,0.78)"; ctx.font = `${cur ? "700" : "600"} 12.5px Georgia, serif`;
    ctx.fillText(p.s.isle, p.x, p.y + (i % 2 ? 52 : 40));
  });
  // storm fronts closing in from the east
  for (let fr = 0; fr < 4; fr++) {
    const x = W - 150 - fr * 130;
    ctx.fillStyle = `rgba(120,90,200,${0.05 + fr * 0.03})`;
    ctx.beginPath(); ctx.ellipse(x, 200 + fr * 36, 96, 62, 0.4, 0, 7); ctx.fill();
  }
  ctx.fillStyle = "rgba(200,180,255,0.9)"; ctx.font = "700 15px Georgia, serif"; ctx.textAlign = "right";
  ctx.fillText("⇠ storm fronts closing", W - 44, 128);
  // refit ledger, right column
  plate(ctx, W - 372, 150, 328, 400, `REFIT LEDGER · ✉ ${campaign.stamps} stamps`);
  REFITS.forEach((r, i) => {
    const col = Math.floor(i / 9), row = i % 9;
    const x = W - 358 + col * 156, y = 196 + row * 38;
    const owned = campaign.owned.includes(r.id);
    ctx.fillStyle = owned ? "rgba(95,242,192,0.16)" : "rgba(255,255,255,0.05)";
    ctx.beginPath(); ctx.roundRect(x, y - 15, 148, 32, 6); ctx.fill();
    ctx.fillStyle = owned ? PAL.mint : PAL.cream; ctx.font = "600 12px Georgia, serif"; ctx.textAlign = "left";
    ctx.fillText(`${owned ? "✓" : "·"} ${r.name}`, x + 8, y);
    ctx.fillStyle = PAL.brass; ctx.font = "600 11px Georgia, serif";
    ctx.fillText(owned ? "fitted" : `${r.cost} ✉`, x + 8, y + 13);
  });
  plate(ctx, 44, H - 140, 560, 104, "NEXT SORTIE");
  const cur = SORTIES[Math.min(campaign.sortie, 11)];
  ctx.fillStyle = PAL.cream; ctx.font = "700 21px Georgia, serif"; ctx.textAlign = "left";
  ctx.fillText(campaign.won ? "Ledger closed — campaign won. Fly it again for feats."
    : `Sortie ${cur.id}: ${cur.isle} — carry ${cur.cargo}`, 62, H - 96);
  ctx.font = "600 15px Georgia, serif"; ctx.fillStyle = PAL.mint;
  ctx.fillText(`${["Glass Calm", "Lantern Squall", "Monsoon Ledger", "Typhoon Veyra"][cur.front]} · 2 stages · gates, pod drop, lit ${cur.stages[1].strip} strip`, 62, H - 70);
  ctx.fillStyle = PAL.brass; ctx.font = "700 16px Georgia, serif";
  ctx.fillText("ENTER fly · 1–6 buy next refit tier · feats " + `${campaign.feats.length}/24`, 62, H - 44);
  plate(ctx, W - 372, H - 140, 328, 104, "FEATS");
  ctx.fillStyle = PAL.cream; ctx.font = "600 13px Georgia, serif";
  const last = campaign.feats.slice(-3).map((i) => FEATS[i].name);
  (last.length ? last : ["No feats yet — the ledger is blank."]).forEach((n, i) =>
    ctx.fillText(`★ ${n}`, W - 356, H - 96 + i * 24));
}

export function drawManifest(ctx, W, H, campaign, flights, time) {
  const g = ctx.createLinearGradient(0, 0, W, H);
  g.addColorStop(0, "#0a1730"); g.addColorStop(1, "#12303e");
  ctx.fillStyle = g; ctx.fillRect(0, 0, W, H);
  plate(ctx, 70, 46, W - 140, H - 92);
  ctx.fillStyle = PAL.cream; ctx.font = "700 38px Georgia, serif"; ctx.textAlign = "left";
  const sortie = SORTIES[flights[0].sortieIdx];
  ctx.fillText(`MANIFEST — Sortie ${sortie.id}: ${sortie.isle}`, 110, 108);
  ctx.fillStyle = PAL.brass; ctx.font = "600 18px Georgia, serif";
  ctx.fillText(`cargo: ${sortie.cargo} · ${flights[0].front.name} · stamps banked ✉ ${campaign.stamps}`, 112, 138);
  let y = 186;
  flights.forEach((f, i) => {
    ctx.fillStyle = PAL.mint; ctx.font = "700 21px Georgia, serif";
    ctx.fillText(`Stage ${i + 1} — ${f.stage.name}`, 112, y);
    ctx.fillStyle = PAL.cream; ctx.font = "600 17px Georgia, serif";
    const lines = [
      `gates ${f.gatesHit}/${f.gates.length} · best combo x${Math.max(1, f.bestCombo)} · pod ${f.pod.splash ? f.pod.splash.err.toFixed(0) + " m from buoy" : "not dropped"}`,
      `landing ${f.landing ? f.landing.grade : "—"} · time ${f.time.toFixed(0)} s (par ${f.stage.par}) · fuel left ${Math.round(f.fuel)}`,
      `damage — wing ${Math.round(100 - f.hull.wing)} · engine ${Math.round(100 - f.hull.engine)} · belly ${Math.round(100 - f.hull.belly)}`,
    ];
lines.forEach((ln, k) => ctx.fillText(ln, 132, y + 30 + k * 26));
    ctx.fillStyle = "rgba(255,217,138,0.92)"; ctx.font = "600 14.5px Georgia, serif";
    const top = [...f.events].filter((e) => e.points > 0).sort((a, b) => b.points - a.points).slice(0, 3);
    ctx.fillText(top.map((e) => `+${e.points} ${e.text}`).join("   ·   "), 132, y + 112);
    // grade stamp, rotated like ink on paper
    ctx.save(); ctx.translate(W - 230, y + 34); ctx.rotate(-0.16);
    ctx.strokeStyle = f.grade === "S" ? PAL.amber : PAL.rust; ctx.lineWidth = 3.4;
    ctx.beginPath(); ctx.roundRect(-52, -40, 104, 80, 10); ctx.stroke();
    ctx.fillStyle = f.grade === "S" ? PAL.amber : "#ff9a7a";
    ctx.font = "700 52px Georgia, serif"; ctx.textAlign = "center";
    ctx.fillText(f.grade, 0, 20); ctx.restore();
    ctx.textAlign = "left";
    y += 148;
  });
  ctx.strokeStyle = "rgba(201,162,75,0.5)"; ctx.beginPath(); ctx.moveTo(112, y - 18); ctx.lineTo(W - 112, y - 18); ctx.stroke();
  ctx.fillStyle = PAL.cream; ctx.font = "600 17px Georgia, serif";
  const feats = campaign.feats.slice(-4).map((i) => `★ ${FEATS[i].name}`).join("   ");
  ctx.fillText(feats || "No feats this sortie.", 112, y + 16);
  ctx.fillStyle = PAL.brass; ctx.font = "700 19px Georgia, serif";
  ctx.fillText("ENTER — chart room (refits & next sortie)", 112, H - 84);
  // postage-stamp perforation down the right edge
  ctx.fillStyle = "rgba(243,233,210,0.85)";
  for (let yy = 70; yy < H - 60; yy += 26) { ctx.beginPath(); ctx.arc(W - 92, yy, 5, 0, 7); ctx.fill(); }
}

export function drawTitle(ctx, W, H, f, time) {
  drawWorld(ctx, W, H, f, time, []);
  drawPlane(ctx, W / 2, H * 0.6, 150, f, time);
  ctx.fillStyle = "rgba(8,14,30,0.42)"; ctx.fillRect(0, 0, W, H * 0.4);
  ctx.fillStyle = PAL.cream; ctx.font = "700 74px Georgia, serif"; ctx.textAlign = "center";
  ctx.fillText("NIGHTFREIGHT", W / 2, 118);
  ctx.fillStyle = PAL.amber; ctx.font = "italic 700 30px Georgia, serif";
  ctx.fillText("— Monsoon Ledger —", W / 2, 162);
  ctx.fillStyle = PAL.cream; ctx.font = "600 19px Georgia, serif";
  ctx.fillText("12 sorties · 24 stages · 4 storm fronts · 18 refits · 24 feats", W / 2, 202);
  ctx.font = "600 17px Georgia, serif"; ctx.fillStyle = PAL.mint;
  ctx.fillText("Thread the sky-gates, drop the rescue pod, land before the front closes the ledger.", W / 2, 234);
  plate(ctx, W / 2 - 330, H - 148, 660, 104);
  ctx.fillStyle = PAL.cream; ctx.font = "600 17px Georgia, serif";
  ctx.fillText("WASD / arrows — pitch & roll · SHIFT/CTRL — throttle · SPACE — drop pod", W / 2, H - 108);
  ctx.fillText("C — cockpit/chase · mouse steers · P pause · M mute", W / 2, H - 80);
  ctx.fillStyle = PAL.amber; ctx.font = "700 21px Georgia, serif";
  ctx.fillText("ENTER — open the ledger", W / 2, H - 52);
}
