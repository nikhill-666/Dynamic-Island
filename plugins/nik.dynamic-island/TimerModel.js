.pragma library

// Pure helpers for the timer. Kept free of QML so the parsing and formatting
// rules can be checked on their own.

var MAX_SECONDS = 24 * 60 * 60

function clampSeconds(total) {
  var n = Math.round(Number(total))
  if (!isFinite(n) || n <= 0) return 0
  return Math.min(MAX_SECONDS, n)
}

// Accepts the ways a person might type a duration:
//   "25"      minutes
//   "1:30"    minutes:seconds
//   "1:02:03" hours:minutes:seconds
//   "90s" / "5m" / "1.5h"  explicit units
// Returns whole seconds, or 0 when the text is not a duration.
function parseInput(raw) {
  var s = String(raw == null ? "" : raw).trim().toLowerCase()
  if (s === "") return 0

  var m = s.match(/^(\d{1,3}):([0-5]?\d):([0-5]\d)$/)
  if (m) {
    return clampSeconds(Number(m[1]) * 3600 + Number(m[2]) * 60 + Number(m[3]))
  }

  m = s.match(/^(\d{1,4}):([0-5]?\d)$/)
  if (m) return clampSeconds(Number(m[1]) * 60 + Number(m[2]))

  m = s.match(/^(\d+(?:\.\d+)?)\s*([hms])$/)
  if (m) {
    var mult = m[2] === "h" ? 3600 : (m[2] === "m" ? 60 : 1)
    return clampSeconds(parseFloat(m[1]) * mult)
  }

  m = s.match(/^(\d+(?:\.\d+)?)$/)
  if (m) return clampSeconds(parseFloat(m[1]) * 60)

  return 0
}

function pad2(n) {
  return (n < 10 ? "0" : "") + n
}

// Countdown display. Rounds up so a five-minute timer reads 05:00 for its
// first whole second and only reaches 00:00 when it actually expires.
function formatTime(ms) {
  var total = Math.max(0, Math.ceil(Number(ms) / 1000))
  if (!isFinite(total)) total = 0
  var h = Math.floor(total / 3600)
  var m = Math.floor((total % 3600) / 60)
  var s = total % 60
  if (h > 0) return String(h) + ":" + pad2(m) + ":" + pad2(s)
  return pad2(m) + ":" + pad2(s)
}

function describeSeconds(totalSeconds) {
  var total = Math.max(0, Math.round(Number(totalSeconds) || 0))
  if (total <= 0) return "0 sec"
  var h = Math.floor(total / 3600)
  var m = Math.floor((total % 3600) / 60)
  var s = total % 60
  var parts = []
  if (h > 0) parts.push(h + " hr")
  if (m > 0) parts.push(m + " min")
  if (s > 0) parts.push(s + " sec")
  return parts.join(" ")
}

function describeMs(ms) {
  return describeSeconds(Math.round(Number(ms || 0) / 1000))
}
