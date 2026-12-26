// Makes the expected results of GMSfxr's self-test from jsfxr itself (tools/ref/jsfxr, unchanged copy of
// https://github.com/chr15m/jsfxr at b7b6aa2), and writes them as GML: scripts/scr_expected/scr_expected.gml.
//     node tools/ref/make_expected.js
//
// jsfxr uses Math.random, Math.sin, Math.pow and Math.exp. Their results differ by a bit between browsers and C
// libraries, so GMSfxr uses its own versions, made of + - * / only, that give the same bits everywhere. Here jsfxr runs
// with exactly those versions in place of Math's: then GMSfxr must give the same bytes as jsfxr, on every platform.
// The script also renders every case with Math's own functions (only Math.random seeded), and says how far apart the
// two are: that is how far GMSfxr is from an unchanged jsfxr in a browser.
"use strict";
const fs = require("fs"), path = require("path");
const ROOT = path.join(__dirname, "..", "..");
const real = { random: Math.random, sin: Math.sin, pow: Math.pow, exp: Math.exp };

// ---- the same functions as in GMSfxr.gml --------------------------------------------------------------------------
let rngState = 1;
function seedOf(seed) { seed = Math.floor(Math.abs(seed)); return seed % 4294967296; }
function rand() { rngState = (rngState * 1664525 + 1013904223) % 4294967296; return rngState / 4294967296; }
const F = [6, 120, 5040, 362880, 39916800, 6227020800, 1307674368000, 355687428096000, 121645100408832000];
function dsin(x) {
  const TWO = Math.PI * 2, HALF = Math.PI / 2;
  const k = Math.floor(x / TWO + 0.5);
  let r = x - k * TWO;
  if (r > HALF) r = Math.PI - r;
  else if (r < -HALF) r = -Math.PI - r;
  const r2 = r * r;
  let s = -1 / F[8];
  s = 1 / F[7] + r2 * s;
  s = -1 / F[6] + r2 * s;
  s = 1 / F[5] + r2 * s;
  s = -1 / F[4] + r2 * s;
  s = 1 / F[3] + r2 * s;
  s = -1 / F[2] + r2 * s;
  s = 1 / F[1] + r2 * s;
  s = -1 / F[0] + r2 * s;
  return r + r * r2 * s;
}
function dexp(x) {
  let k = 0;
  while (x > 0.5 || x < -0.5) { x = x / 2; k++; }
  let term = 1, sum = 1;
  for (let n = 1; n <= 20; n++) { term = term * x / n; sum = sum + term; }
  while (k > 0) { sum = sum * sum; k--; }
  return sum;
}
function dpow(x, n) {
  if (Number.isInteger(n) && Math.abs(n) <= 64) {
    let r = 1;
    for (let i = 0; i < Math.abs(n); i++) r = r * x;
    return n < 0 ? 1 / r : r;
  }
  return real.pow(x, n);
}

function patched(on) {
  Math.random = rand;
  Math.sin = on ? dsin : real.sin;
  Math.pow = on ? dpow : real.pow;
  Math.exp = on ? dexp : real.exp;
}

function load(on) {
  patched(on);  // sfxr.js keeps Math.pow when it loads
  const file = path.join(__dirname, "jsfxr", "sfxr.js");
  delete require.cache[require.resolve(file)];
  return require(file);
}
const J = load(true), S = load(false);

// ---- the same hash as the self-test: two sums over the bytes ----------------------------------------------------------
function hashBytes(bytes) {
  let h1 = 5381, h2 = 7;
  for (const c of bytes) { h1 = (h1 * 33 + c) % 4294967296; h2 = (h2 * 131 + c + 1) % 2147483647; }
  return h1.toString(16).padStart(8, "0") + h2.toString(16).padStart(8, "0");
}

function render(lib, on, params, seed) {
  patched(on);
  rngState = seedOf(seed);
  const raw = new lib.SoundEffect(params).getRawBuffer();
  // jsfxr writes NaN for the one sample where a part of the envelope has length 0; a WAV file gets 0 there
  const bytes = raw.buffer.map(v => (Number.isNaN(v) ? 0 : v));
  return { bytes, clipped: raw.clipped };
}

function jsonOf(p) {
  const o = Object.assign({}, p);
  delete o.p_vib_delay;  // mutate writes it (NaN) though the synth never reads it
  return JSON.stringify(o);
}

const PRESETS = ["pickupCoin", "laserShoot", "explosion", "powerUp", "hitHurt", "jump", "blipSelect", "synth", "tone", "click", "random"];
const cases = [];
function preset(name, seed) {
  patched(true);
  rngState = seedOf(seed);
  return J.sfxr.generate(name);
}
function add(label, kind, p, renderSeed, extra) {
  const r = render(J, true, p, renderSeed), st = render(S, false, p, renderSeed);
  let diff = 0, maxd = 0;
  const bps = p.sample_size == 16 ? 2 : 1;
  for (let i = 0; i < Math.max(r.bytes.length, st.bytes.length); i += bps) {
    const a = bps == 2 ? ((r.bytes[i] | (r.bytes[i + 1] << 8)) << 16 >> 16) : r.bytes[i];
    const b = bps == 2 ? ((st.bytes[i] | (st.bytes[i + 1] << 8)) << 16 >> 16) : st.bytes[i];
    if (a !== b) { diff++; maxd = Math.max(maxd, Math.abs((a || 0) - (b || 0))); }
  }
  cases.push(Object.assign({ label, kind, json: jsonOf(p), b58: J.sfxr.b58encode(p), seed: renderSeed,
    bytes: r.bytes.length, hash: hashBytes(r.bytes), clipped: r.clipped,
    stockDiff: diff, stockMax: maxd, stockSame: st.bytes.length === r.bytes.length }, extra || {}));
}

for (const name of PRESETS) for (const seed of [1, 7, 12345]) {
  add(name + " " + seed, "preset", preset(name, seed), seed + 1000, { preset: name, presetSeed: seed });
}
let p = preset("laserShoot", 1); p.sample_size = 16; add("laserShoot 1, 16-bit", "params", p, 5);
p = preset("explosion", 7); p.sample_rate = 22050; p.sample_size = 16; add("explosion 7, 22050 Hz 16-bit", "params", p, 6);
p = preset("jump", 3); p.sample_rate = 11025; add("jump 3, 11025 Hz", "params", p, 7);
p = preset("powerUp", 3); p.sample_rate = 5512; add("powerUp 3, 5512 Hz", "params", p, 8);
p = preset("pickupCoin", 1); patched(true); rngState = seedOf(99); p.mutate(); add("pickupCoin 1 mutated with 99", "mutate", p, 9, { preset: "pickupCoin", presetSeed: 1, mutateSeed: 99 });
p = preset("random", 5); patched(true); rngState = seedOf(6); p.mutate(); add("random 5 mutated with 6", "mutate", p, 10, { preset: "random", presetSeed: 5, mutateSeed: 6 });
// loading jsfxr's base58 text: values come back as 32-bit floats, and the volume is jsfxr's default 0.5
for (const [name, seed] of [["laserShoot", 2], ["explosion", 3], ["synth", 4], ["random", 8]]) {
  const b58 = J.sfxr.b58encode(preset(name, seed));
  const q = new J.Params().fromB58(b58);
  add("base58 of " + name + " " + seed, "b58", q, 11, { text: b58 });
}
// every wave, every part of the synth on, at once
p = new J.Params();
Object.assign(p, { wave_type: 2, p_env_attack: 0.05, p_env_sustain: 0.2, p_env_punch: 0.5, p_env_decay: 0.3, p_base_freq: 0.45,
  p_freq_limit: 0.1, p_freq_ramp: 0.1, p_freq_dramp: -0.2, p_vib_strength: 0.4, p_vib_speed: 0.5, p_arp_mod: 0.4, p_arp_speed: 0.6,
  p_duty: 0.3, p_duty_ramp: 0.2, p_repeat_speed: 0.6, p_pha_offset: 0.2, p_pha_ramp: -0.1, p_lpf_freq: 0.6, p_lpf_ramp: -0.1,
  p_lpf_resonance: 0.5, p_hpf_freq: 0.2, p_hpf_ramp: 0.1, sound_vol: 0.3 });
for (let w = 0; w < 4; w++) { const q = Object.assign(new J.Params(), p, { wave_type: w }); add("everything on, wave " + w, "params", q, 12); }
for (let w = 0; w < 4; w++) { const q = Object.assign(new J.Params(), p, { wave_type: w, sample_size: 16 }); add("everything on, wave " + w + ", 16-bit", "params", q, 13); }
p = preset("tone", 1); p.sample_size = 16; add("tone, 16-bit", "params", p, 14);

// ---- the 32-bit float conversion: GMSfxr does it exactly; jsfxr with logarithms ----------------------------------------
// (compare over many values: where they differ, the README says so)
patched(false);
function exactBits(f) {
  if (Number.isNaN(f)) return ((0xff << 23) | 0x1337) >>> 0;
  const sign = f < 0 ? 1 : 0; let a = Math.abs(f), e = 0;
  if (a === 0) return (sign << 31) >>> 0;
  while (a >= 2) { a /= 2; e++; if (e > 127) return ((sign << 31) | (0xff << 23)) >>> 0; }
  while (a < 1) { a *= 2; e--; if (e < -126) return (sign << 31) >>> 0; }
  return ((sign << 31) | ((e + 127) << 23) | (Math.floor(a * 8388608) & 0x7fffff)) >>> 0;
}
let pp = new S.Params(), b58diff = 0, tried = 0;
for (let i = 0; i < 20000; i++) {
  const v = (real.random() * 2 - 1) * real.pow(10, -Math.floor(real.random() * 8));
  const q = new S.Params(); q.p_base_freq = v;
  const mine = exactBits(v);
  // jsfxr's own conversion, through its base58 round trip
  const back = S.sfxr.b58decode(q.toB58()).p_base_freq;
  const buf = new DataView(new ArrayBuffer(4)); buf.setUint32(0, mine);
  const mineBack = (function (b) { const s = (b & 0x80000000) ? -1 : 1, ex = ((b >> 23) & 0xff) - 127, sig = b & 0x7fffff;
    return s * ((sig | (1 << 23)) / (1 << 23)) * real.pow(2, ex); })(mine);
  tried++;
  if (back !== mineBack && v !== 0) b58diff++;
}

// ---- write the GML ------------------------------------------------------------------------------------------------
function gmlString(s) { return '"' + s.replace(/\\/g, "\\\\").replace(/"/g, '\\"') + '"'; }
let out = [];
out.push("// Written by tools/ref/make_expected.js from jsfxr (b7b6aa2) running with GMSfxr's random, sin, pow and exp. Don't edit.");
out.push("// Each case: what to make, and what jsfxr made from it: its JSON text, its base58 text, and the hash of its samples.");
out.push("function expected_cases() {");
out.push("    return [");
for (const c of cases) {
  const f = ["label: " + gmlString(c.label), "kind: " + gmlString(c.kind), "json: " + gmlString(c.json), "b58: " + gmlString(c.b58),
    "seed: " + c.seed, "bytes: " + c.bytes, "hash: " + gmlString(c.hash), "clipped: " + c.clipped];
  if (c.preset) f.push("preset: " + gmlString(c.preset), "preset_seed: " + c.presetSeed);
  if (c.mutateSeed !== undefined) f.push("mutate_seed: " + c.mutateSeed);
  if (c.text) f.push("text: " + gmlString(c.text));
  out.push("        { " + f.join(", ") + " },");
}
out.push("    ];");
out.push("}");
const dir = path.join(ROOT, "source", "GMSfxr_gml", "scripts", "scr_expected");
fs.mkdirSync(dir, { recursive: true });
fs.writeFileSync(path.join(dir, "scr_expected.gml"), out.join("\n") + "\n");

// ---- report ----------------------------------------------------------------------------------------------------------
let rep = ["# jsfxr with Math's own sin, pow and exp, against GMSfxr's (same random numbers)", "",
  "| case | bytes | samples that differ | largest difference | same length |", "|---|---|---|---|---|"];
for (const c of cases) rep.push(`| ${c.label} | ${c.bytes} | ${c.stockDiff} | ${c.stockMax} | ${c.stockSame ? "yes" : "NO"} |`);
rep.push("", `32-bit float conversion (base58 text): ${b58diff} of ${tried} random values decode differently from jsfxr's own.`);
fs.writeFileSync(path.join(ROOT, "docs", "jsfxr_compare.md"), rep.join("\n") + "\n");
console.log(cases.length + " cases written; base58 float differences: " + b58diff + "/" + tried);
for (const c of cases) console.log(c.label.padEnd(34), String(c.bytes).padStart(7), c.hash, "stock diff", c.stockDiff, "max", c.stockMax, c.stockSame ? "" : "LENGTH DIFFERS");
