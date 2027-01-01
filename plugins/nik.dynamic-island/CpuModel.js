.pragma library

// Pure helpers for the CPU panel. Numbers and strings only: no QML types, no
// colour objects, so this stays loadable from any delegate and easy to check
// against /proc/stat by hand.

// Read the per-CPU counter lines out of /proc/stat.
//
// Every sample is cumulative since boot, so a single read says nothing about
// current usage: the caller must keep the previous read and subtract. The
// aggregate "cpu" line is kept in the same list as "cpu0".."cpuN", always
// first, so the caller can treat the whole thing uniformly and pick the
// aggregate by name.
//
// `idle` deliberately includes iowait: a CPU waiting on a disk is not doing
// work, and counting it as busy would make a machine sitting in `dd` look
// pinned. `guest` and `guest_nice` are excluded from the total because the
// kernel already counts them in `user` and `nice`; adding them twice would
// depress every percentage.
function parseStat(text) {
  var lines = String(text || "").split("\n")
  var out = []

  for (var i = 0; i < lines.length; i++) {
    var line = lines[i].trim()
    if (line.length === 0) continue

    var fields = line.split(/\s+/)
    var name = fields[0]
    if (!/^cpu[0-9]*$/.test(name)) continue

    var nums = []
    for (var f = 1; f < fields.length; f++) {
      var n = parseInt(fields[f], 10)
      if (!isFinite(n)) break
      nums.push(n)
    }
    if (nums.length < 4) continue

    var idle = nums[3] + (nums.length > 4 ? nums[4] : 0)
    var total = 0
    var count = Math.min(nums.length, 8)
    for (var k = 0; k < count; k++) total += nums[k]

    out.push({ name: name, idle: idle, total: total })
  }

  return out
}

// Percentage of time each CPU spent doing work between two counter reads.
//
// Returns one entry per current CPU, in the same order as `current`, with
// `value` in 0..100. A counter that went backwards (a suspend/resume, or a
// CPU that was hot-plugged away and back) yields -1 rather than a spectacular
// negative reading; the caller drops that point instead of drawing it.
function usageDeltas(previous, current) {
  var before = {}
  for (var p = 0; p < previous.length; p++) before[previous[p].name] = previous[p]

  var out = []
  for (var i = 0; i < current.length; i++) {
    var now = current[i]
    var was = before[now.name]
    var value = -1

    if (was) {
      var dt = now.total - was.total
      var di = now.idle - was.idle
      if (dt > 0 && di >= 0) {
        value = 100 * (dt - di) / dt
        if (!isFinite(value)) value = -1
        else value = Math.max(0, Math.min(100, value))
      }
    }

    out.push({ name: now.name, value: value })
  }

  return out
}

// Severity band for a load reading. Absolute percentages, not fractions of the
// axis: the axis is fixed at 0-100, so a band that moved with the data would
// be redefining "busy" whenever the machine got busier.
function band(pct, goodPct, fairPct) {
  if (pct === null || pct === undefined || !(pct >= 0)) return "unknown"
  if (pct < goodPct) return "good"
  if (pct < fairPct) return "fair"
  return "poor"
}

// Window statistics over the samples currently inside the trace, so the numbers
// under the spark line describe exactly what is drawn above them.
function stats(samples) {
  var min = -1
  var max = -1
  var sum = 0
  var count = 0

  for (var i = 0; i < samples.length; i++) {
    var v = samples[i].v
    if (!(v >= 0)) continue
    if (min < 0 || v < min) min = v
    if (v > max) max = v
    sum += v
    count++
  }

  return {
    min: min,
    max: max,
    avg: count > 0 ? sum / count : -1,
    count: count,
    total: samples.length
  }
}

// Whole percent, matching the resolution a bar chip and a small tile can show.
// The underlying readings keep their fractions; only the readout rounds.
function fmtPct(v) {
  if (v === null || v === undefined || !(v >= 0)) return "—"
  return Math.round(v) + "%"
}

// Read the memory figures out of /proc/meminfo.
//
// `MemAvailable` is the kernel's estimate of what a new workload could get
// without swapping, so `used = total - available`: cache and reclaimable slabs
// are not "used" in the sense that matters here. Older kernels without it fall
// back to free + buffers + cached + reclaimable slab.
//
// Returns a plain object, or null when the file was not in the read (for
// example a test that fed only /proc/stat).
function parseMeminfo(text) {
  var values = {}
  var lines = String(text || "").split("\n")

  for (var i = 0; i < lines.length; i++) {
    var match = lines[i].match(/^([A-Za-z0-9_()]+):\s+([0-9]+)(?:\s+kB)?\s*$/)
    if (!match) continue
    values[match[1]] = parseInt(match[2], 10)
  }

  if (!(values.MemTotal > 0)) return null

  var totalBytes = values.MemTotal * 1024
  var availableKb = values.MemAvailable
  if (!(availableKb >= 0)) {
    availableKb = (values.MemFree || 0) + (values.Buffers || 0)
      + (values.Cached || 0) + (values.SReclaimable || 0)
  }

  var usedBytes = Math.max(0, totalBytes - availableKb * 1024)
  var usedPct = totalBytes > 0 ? Math.max(0, Math.min(100, 100 * usedBytes / totalBytes)) : -1

  var swapTotalBytes = (values.SwapTotal || 0) * 1024
  var swapFreeBytes = (values.SwapFree || 0) * 1024
  var swapUsedBytes = Math.max(0, swapTotalBytes - swapFreeBytes)
  var swapPct = swapTotalBytes > 0 ? Math.max(0, Math.min(100, 100 * swapUsedBytes / swapTotalBytes)) : -1

  return {
    totalBytes: totalBytes,
    availableBytes: availableKb * 1024,
    usedBytes: usedBytes,
    usedPct: usedPct,
    swapTotalBytes: swapTotalBytes,
    swapUsedBytes: swapUsedBytes,
    swapPct: swapPct
  }
}

// Bytes as a short human figure. One decimal below 10, none above, matching
// the resolution a 25%-wide RAM column can actually show.
function fmtBytes(bytes) {
  if (bytes === null || bytes === undefined || !(bytes >= 0)) return "—"
  var gib = bytes / 1073741824
  if (gib >= 10) return Math.round(gib) + " GB"
  if (gib >= 1) return gib.toFixed(1) + " GB"
  var mib = bytes / 1048576
  if (mib >= 10) return Math.round(mib) + " MB"
  return mib.toFixed(1) + " MB"
}

// Ease the leading edge into a new reading across one interval, so the newest
// point glides rather than stepping. Cubic ease-out matches the ping traces.
function easedHead(from, to, startMs, nowMs, intervalMs) {
  if (!(intervalMs > 0)) return to
  var p = Math.max(0, Math.min(1, (nowMs - startMs) / intervalMs))
  var e = p >= 1 ? 1 : 1 - Math.pow(1 - p, 3)
  return from + (to - from) * e
}

// A label for one core: /proc/stat's "cpu7" becomes "7". Keeps the tile's
// label column short enough to fit beside a percentage.
function coreLabel(name) {
  return String(name || "").replace(/^cpu/, "")
}
