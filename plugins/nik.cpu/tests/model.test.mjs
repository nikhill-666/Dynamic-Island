import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const source = fs.readFileSync(path.join(here, "..", "Model.js"), "utf8")
  // `.pragma library` is QML-only; the rest is plain JavaScript.
  .replace(/^\.pragma library\s*/, "");

const Model = new Function(source + `
  return {
    parseStat, usageDeltas, band, stats, fmtPct, easedHead, coreLabel,
    parseMeminfo, fmtBytes
  }
`)();

// ---- /proc/stat parsing -----------------------------------------------------
const first = Model.parseStat(`
cpu  100 0 50 850 0 0 0 0
cpu0 50 0 25 425 0 0 0 0
cpu1 50 0 25 425 0 0 0 0
intr 12345 0 0
`);

assert.equal(first.length, 3);
assert.deepEqual(first.map(c => c.name), ["cpu", "cpu0", "cpu1"]);
assert.equal(first[0].total, 1000);
assert.equal(first[0].idle, 850);

const second = Model.parseStat(`
cpu  200 0 100 1700 0 0 0 0
cpu0 150 0 50 800 0 0 0 0
cpu1 50 0 25 425 0 0 0 0
`);

const deltas = Model.usageDeltas(first, second);
assert.equal(deltas.length, 3);
assert.ok(Math.abs(deltas[0].value - 15) < 1e-9, "aggregate is 15% busy");
assert.ok(Math.abs(deltas[1].value - 25) < 1e-9, "core0 is 25% busy");
assert.equal(deltas[2].value, -1, "a core with no elapsed time is not a reading");

// A counter that went backwards (suspend/resume, hot-plug) must not produce a
// spectacular negative or >100% reading.
const backwards = Model.usageDeltas(
  [{ name: "cpu", idle: 900, total: 1000 }],
  [{ name: "cpu", idle: 100, total: 200 }]);
assert.equal(backwards[0].value, -1);

// guest/guest_nice are already inside user/nice and must not be double-counted.
const withGuest = Model.parseStat("cpu  10 0 10 80 0 0 0 0 40 40");
assert.equal(withGuest[0].total, 100);
assert.equal(withGuest[0].idle, 80);

// ---- bands ------------------------------------------------------------------
assert.equal(Model.band(-1, 50, 80), "unknown");
assert.equal(Model.band(49.9, 50, 80), "good");
assert.equal(Model.band(50, 50, 80), "fair");
assert.equal(Model.band(79.9, 50, 80), "fair");
assert.equal(Model.band(80, 50, 80), "poor");
assert.equal(Model.band(100, 50, 80), "poor");

// ---- stats and formatting ---------------------------------------------------
const stats = Model.stats([{ v: 10 }, { v: 20 }, { v: -1 }, { v: 60 }]);
assert.deepEqual(stats, { min: 10, max: 60, avg: 30, count: 3, total: 4 });
assert.equal(Model.fmtPct(14.6), "15%");
assert.equal(Model.fmtPct(-1), "—");

// ---- easing -----------------------------------------------------------------
assert.equal(Model.easedHead(0, 100, 0, 0, 1000), 0);
assert.equal(Model.easedHead(0, 100, 0, 1000, 1000), 100);
assert.equal(Model.easedHead(0, 100, 0, 500, 1000), 87.5);

// ---- labels -----------------------------------------------------------------
assert.equal(Model.coreLabel("cpu0"), "0");
assert.equal(Model.coreLabel("cpu11"), "11");

// ---- memory -----------------------------------------------------------------
const meminfo = `
MemTotal:       16384000 kB
MemFree:         1000000 kB
MemAvailable:    8192000 kB
Buffers:          100000 kB
Cached:          2000000 kB
SwapTotal:       8388608 kB
SwapFree:        7340032 kB
`;

const mem = Model.parseMeminfo(meminfo);
assert.equal(mem.totalBytes, 16384000 * 1024);
assert.equal(mem.availableBytes, 8192000 * 1024);
assert.equal(mem.usedBytes, (16384000 - 8192000) * 1024);
assert.equal(mem.usedPct, 50);
assert.equal(mem.swapTotalBytes, 8388608 * 1024);
assert.equal(mem.swapUsedBytes, (8388608 - 7340032) * 1024);
assert.equal(mem.swapPct, (8388608 - 7340032) / 8388608 * 100);

// /proc/stat alone must not manufacture a memory reading.
assert.equal(Model.parseMeminfo("cpu  1 2 3 4 5 6 7 8\n"), null);

// Older kernels without MemAvailable fall back to free + buffers + cached.
const fallback = Model.parseMeminfo(`
MemTotal:        1000 kB
MemFree:          100 kB
Buffers:          100 kB
Cached:           300 kB
`);
assert.equal(fallback.availableBytes, 500 * 1024);
assert.equal(fallback.usedPct, 50);

assert.equal(Model.fmtBytes(16 * 1024 * 1024 * 1024), "16 GB");
assert.equal(Model.fmtBytes(1.5 * 1024 * 1024 * 1024), "1.5 GB");
assert.equal(Model.fmtBytes(512 * 1024 * 1024), "512 MB");
assert.equal(Model.fmtBytes(-1), "—");

console.log("nik.cpu model tests passed");
