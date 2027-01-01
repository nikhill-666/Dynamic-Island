// Shared helpers for the island's OpenCode / free Big Pickle stats panel.
// Adapted from the OpenCode Go stats panel helpers for the free tier:
// no Go plan, no API key, no billing windows, no peak pricing.
// All numbers come from `opencode stats --json` via opencode-ctl.py.

.pragma library

var FREE_DEFAULT = "opencode/big-pickle"

function parse(raw) {
  try {
    var obj = JSON.parse(raw)
    return obj && typeof obj === "object" ? obj : {}
  } catch (e) {
    return {}
  }
}

function isFreeModel(id) {
  var s = String(id || "")
  return s === FREE_DEFAULT || s.indexOf("-free", s.length - 5) !== -1
}

function modelLabel(id) {
  var s = String(id || "")
  if (s === "opencode/big-pickle" || s === "big-pickle") return "Big Pickle"
  var short = s.indexOf("/") >= 0 ? s.slice(s.indexOf("/") + 1) : s
  short = short.replace(/-free$/, " Free")
  return short.charAt(0).toUpperCase() + short.slice(1)
}

function configLabel(id) {
  if (!id) return "Built-in free default"
  return modelLabel(id) + (isFreeModel(id) ? " (free)" : "")
}

// ---- numbers --------------------------------------------------------------

function totalTokens(stats) {
  var t = stats && stats.tokens ? stats.tokens : {}
  var input = Number(t.input) || 0
  var output = Number(t.output) || 0
  var reasoning = Number(t.reasoning) || 0
  var cache = t.cache ? (Number(t.cache.read) || 0) + (Number(t.cache.write) || 0) : 0
  return input + output + reasoning + cache
}

function cacheHitRate(stats) {
  var t = stats && stats.tokens && stats.tokens.cache ? stats.tokens.cache : {}
  var read = Number(t.read) || 0
  var write = Number(t.write) || 0
  var total = read + write
  return total > 0 ? Math.round((read / total) * 100) : 0
}

function fmtTokens(value) {
  var v = Math.max(0, Number(value) || 0)
  if (v >= 1000000000) return (v / 1000000000).toFixed(1).replace(/\.0$/, "") + "B"
  if (v >= 1000000) return (v / 1000000).toFixed(1).replace(/\.0$/, "") + "M"
  if (v >= 1000) return (v / 1000).toFixed(1).replace(/\.0$/, "") + "K"
  return String(Math.round(v))
}

function fmtNumber(value) {
  return String(Math.max(0, Math.round(Number(value) || 0)))
}

function fmtCost(value) {
  var v = Number(value) || 0
  return "$" + v.toFixed(2)
}

function dayLabel(value) {
  var m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(value || ""))
  if (!m) return "—"
  var d = new Date(Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3])))
  return ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][d.getUTCDay()]
}

function activity(stats) {
  var list = stats && Array.isArray(stats.activity) ? stats.activity : []
  return list.slice(-7)
}

function activityPeak(list) {
  var peak = 0
  for (var i = 0; i < list.length; i++) {
    peak = Math.max(peak, Number(list[i].steps) || 0)
  }
  return peak
}

function models(stats) {
  var list = stats && Array.isArray(stats.models) ? stats.models : []
  return list.slice(0, 6)
}

function modelId(entry) {
  var m = entry && entry.model ? entry.model : {}
  var pid = String(m.providerID || "")
  var mid = String(m.id || "")
  return pid && mid ? pid + "/" + mid : (mid || "unknown")
}

function modelSteps(entry) {
  return Math.max(0, Number(entry && entry.steps) || 0)
}

function modelTokens(entry) {
  var t = entry && entry.tokens ? entry.tokens : {}
  var cache = t.cache ? (Number(t.cache.read) || 0) + (Number(t.cache.write) || 0) : 0
  return (Number(t.input) || 0) + (Number(t.output) || 0) + (Number(t.reasoning) || 0) + cache
}

function stepsPeak(list) {
  var peak = 0
  for (var i = 0; i < list.length; i++) peak = Math.max(peak, modelSteps(list[i]))
  return peak
}

// ---- status ---------------------------------------------------------------

function status(info) {
  info = info || {}
  if (!Array.isArray(info.issues)) return { label: "CHECKING…", tone: "idle" }
  var issues = info.issues
  if (issues.length === 0) return { label: "FREE · READY", tone: "ok" }
  for (var i = 0; i < issues.length; i++) {
    if (issues[i].code === "missing-opencode" || issues[i].code === "old-opencode")
      return { label: "OPENCODE NEEDED", tone: "bad" }
  }
  return { label: "SETUP NEEDED", tone: "warn" }
}

function issueCommands(info) {
  var issues = info && Array.isArray(info.issues) ? info.issues : []
  var lines = []
  for (var i = 0; i < issues.length; i++) {
    lines.push(issues[i].title + " — " + issues[i].fix)
  }
  return lines.join("\n")
}

function updatedClock(ms) {
  if (!ms) return "—"
  var d = new Date(Number(ms))
  if (isNaN(d.getTime())) return "—"
  return Qt.formatTime(d, "HH:mm:ss")
}
