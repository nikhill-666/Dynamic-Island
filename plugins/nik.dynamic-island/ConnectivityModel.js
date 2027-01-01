.pragma library

// Pure helpers for the connectivity panel. Numbers and plain strings only:
// no QML types and no colour objects, so this stays loadable from any delegate
// and testable on its own.

// Severity band for a reading. Thresholds are absolute milliseconds, not
// fractions of the trace, because each trace rescales its own y-axis — a
// relative band would silently redefine "healthy" whenever the axis moved.
function band(rtt, goodMs, fairMs) {
  if (rtt === null || rtt === undefined || !(rtt >= 0)) return "down"
  if (rtt < goodMs) return "good"
  if (rtt < fairMs) return "fair"
  return "poor"
}

// Worst band across a list of band names, for the one colour the bar chip and
// the panel header carry. "unknown" is ignored: a row that has not been probed
// yet is not a row that is down.
function worstBand(bands) {
  var rank = { good: 0, fair: 1, poor: 2, down: 3 }
  var worst = "good"
  var sawKnown = false
  for (var i = 0; i < bands.length; i++) {
    var b = bands[i]
    if (b === "unknown") continue
    var r = rank[b]
    if (r === undefined) continue
    sawKnown = true
    if (r > rank[worst]) worst = b
  }
  // Nothing probed yet is not the same as everything healthy: keep the chip
  // neutral until at least one row has a real reading.
  return sawKnown ? worst : "unknown"
}

// Window statistics over the samples currently inside the trace, so a displayed
// loss figure always describes exactly the span that is drawn.
function stats(samples) {
  var min = -1
  var max = -1
  var sum = 0
  var replies = 0
  var losses = 0
  var jitterSum = 0
  var jitterPairs = 0
  var prev = -1

  for (var i = 0; i < samples.length; i++) {
    var v = samples[i].v
    if (!(v >= 0)) {
      losses++
      // Do not bridge a lost reply: the gap between two surviving pings is not
      // a jitter reading, and carrying it across would inflate a real spike.
      prev = -1
      continue
    }
    if (min < 0 || v < min) min = v
    if (v > max) max = v
    if (prev >= 0) {
      jitterSum += Math.abs(v - prev)
      jitterPairs++
    }
    prev = v
    sum += v
    replies++
  }

  return {
    min: min,
    max: max,
    avg: replies > 0 ? sum / replies : -1,
    replies: replies,
    losses: losses,
    total: samples.length,
    lossPct: samples.length > 0 ? Math.round((100 * losses) / samples.length) : 0,
    // Mean absolute successive difference: the network jitter that matters for
    // calls and games, not the spread of the whole window.
    jitterMs: jitterPairs > 0 ? jitterSum / jitterPairs : -1
  }
}

// Latency, sized for a narrow readout. Sub-10ms readings get two decimals
// because on a LAN the interesting signal is the third digit; 10-100ms keeps
// one; beyond that a whole number is all the resolution the eye can use.
function fmtMs(v) {
  if (v === null || v === undefined || !(v >= 0)) return "—"
  if (v >= 100) return v.toFixed(0)
  if (v >= 10) return v.toFixed(1)
  return v.toFixed(2)
}

function fmtPct(v) {
  if (v === null || v === undefined || !(v >= 0)) return "—"
  return Math.round(v) + "%"
}

// Same compact shape as nik.bandwidth's chip: 44.2 -> "44", 2.14 -> "2.1",
// 0.05 -> "0.05". Kept local so this plugin does not import another plugin's
// Model.js.
function fmtMbps(v) {
  var n = Number(v)
  if (!isFinite(n) || n < 0) return "0"
  if (n === 0) return "0"
  if (n >= 10) return String(Math.round(n))
  if (n >= 0.1) return n.toFixed(1)
  return n.toFixed(2)
}

// Compact counts for the DNS card: 1,284 -> "1.3K", 2.4e6 -> "2.4M".
// One decimal keeps the line the same width as the query rate moves.
function fmtCompact(value) {
  var n = Number(value)
  if (!isFinite(n) || n < 0) return "—"
  if (n >= 1000000) return (n / 1000000).toFixed(1) + "M"
  if (n >= 1000) return (n / 1000).toFixed(1) + "K"
  return String(Math.round(n))
}

function fmtBytes(bytes) {
  var n = Number(bytes)
  if (!isFinite(n) || n < 0) return "—"
  if (n < 1024) return Math.round(n) + " B"
  if (n < 1024 * 1024) return (n / 1024).toFixed(1) + " KB"
  if (n < 1024 * 1024 * 1024) return (n / (1024 * 1024)).toFixed(1) + " MB"
  return (n / (1024 * 1024 * 1024)).toFixed(2) + " GB"
}

// Map the LAN map's hub string ("Mesh - Living Room", "Mesh - Office",
// "Mesh - Bedroom") onto the backbone keys. Substring match so a small feed
// rename (prefix, casing) does not orphan a link.
function hubKey(hubName) {
  var s = String(hubName || "").toLowerCase()
  if (s.indexOf("living") >= 0) return "MAIN"
  if (s.indexOf("bedroom") >= 0) return "BEDROOM"
  if (s.indexOf("office") >= 0) return "OFFICE"
  return ""
}

// A feed colour is untrusted text, and it reaches a Canvas stroke. Accept only
// a six-digit hex colour; anything else falls back to the caller's colour.
function safeColor(value, fallback) {
  var s = String(value || "")
  return /^#[0-9a-fA-F]{6}$/.test(s) ? s : fallback
}

function msOrDown(value) {
  var n = parseFloat(String(value === undefined || value === null ? "" : value))
  return isFinite(n) && n >= 0 ? n : -1
}

function clipped(value, max) {
  return String(value === undefined || value === null ? "" : value).slice(0, max)
}

// Parse the line report emitted by fetch.sh. Everything is bounded: the whole
// body is capped, arrays stay small, and every displayed string has a maximum
// length before it ever reaches a Text element.
function parseReport(raw) {
  var out = {
    lat: {},
    cpu: {},
    gw: -1,
    mesh: {},
    switches: {},
    links: {},
    vpn: null,
    pia: null
  }

  var lines = String(raw || "").split(/\r?\n/)
  var seen = 0
  for (var i = 0; i < lines.length && seen < 200; i++) {
    var line = lines[i]
    if (line === "") continue
    var p = line.split("|")
    var kind = p[0]
    seen++

    if (kind === "LAT") {
      var idx = parseInt(p[1], 10)
      if (isFinite(idx) && idx >= 0 && idx < 8) out.lat[idx] = msOrDown(p[2])
    } else if (kind === "CPU") {
      var ci = parseInt(p[1], 10)
      if (isFinite(ci) && ci >= 0 && ci < 8) out.cpu[ci] = msOrDown(p[2])
    } else if (kind === "GW") {
      out.gw = msOrDown(p[1])
    } else if (kind === "MESH") {
      var mk = clipped(p[1], 16)
      if (mk === "") continue
      out.mesh[mk] = { ip: clipped(p[2], 64), ms: msOrDown(p[3]) }
    } else if (kind === "SWITCH") {
      var sk = clipped(p[1], 16)
      if (sk === "") continue
      out.switches[sk] = {
        label: clipped(p[2], 24),
        ip: clipped(p[3], 64),
        ms: msOrDown(p[4])
      }
    } else if (kind === "LINK") {
      var key = hubKey(p[1])
      if (key === "") continue
      out.links[key] = {
        up: p[2] === "1",
        pct: msOrDown(p[3]),
        mbps: msOrDown(p[4]),
        speed: clipped(p[5], 8),
        color: clipped(p[6], 7)
      }
    } else if (kind === "VPN") {
      var profile = clipped(p[1], 64)
      if (profile === "") {
        out.vpn = null
      } else {
        out.vpn = {
          profile: profile,
          state: clipped(p[2], 32),
          ip: clipped(p[3], 64),
          endpoint: clipped(p[4], 128),
          rtt: msOrDown(p[5]),
          rx: msOrDown(p[6]),
          tx: msOrDown(p[7])
        }
      }
    }
  }

  return out
}

function vpnUp(state) {
  return String(state || "") === "activated"
}

function vpnStateLabel(state) {
  var s = String(state || "")
  if (s === "activated") return "CONNECTED"
  if (s === "deactivated") return "DISCONNECTED"
  if (s === "") return "UNKNOWN"
  return s.toUpperCase()
}

if (typeof module !== "undefined") {
  module.exports = {
    band: band,
    worstBand: worstBand,
    stats: stats,
    fmtMs: fmtMs,
    fmtPct: fmtPct,
    fmtMbps: fmtMbps,
    fmtBytes: fmtBytes,
    hubKey: hubKey,
    safeColor: safeColor,
    msOrDown: msOrDown,
    clipped: clipped,
    parseReport: parseReport,
    vpnUp: vpnUp,
    vpnStateLabel: vpnStateLabel
  }
}
