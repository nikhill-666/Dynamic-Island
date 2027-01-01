.pragma library

// Auto-discovery of locally published apps for the MU/TH/UR launcher.
//
// discover-apps.sh snapshots ~/.local/share/applications; this library turns
// the snapshot into catalogue entries. An entry counts as a locally published
// app when it is a visible Application whose Exec resolves under one of
// LOCAL_PREFIXES (~/.local/bin, ~/Work, ~/.config/quickshell,
// ~/.config/omarchy/plugins), or when it opts in with X-Muthur-App=true.
// Web apps, Steam games, AppImages under ~/Applications and system packages
// are ignored. Curated entries in Catalog.js always win.
//
// Optional metadata keys in a .desktop file override derived fields:
//   X-Muthur-App=true         force include even without a local Exec
//   X-Muthur-Ignore=true      never list this entry
//   X-Muthur-Id=, -Name=, -Code=, -Description=, -Keywords=, -Source=
//
// `discover(raw, home, curated)` returns { items: [...], thumbs: {id:true} }.

var ALIASES = {}

var LOCAL_PREFIXES = [
  "/.local/bin/",
  "/Work/",
  "/.config/quickshell/",
  "/.config/omarchy/plugins/"
]

function trim(v) {
  return String(v === undefined || v === null ? "" : v).replace(/^\s+|\s+$/g, "")
}

function parseDesktop(text) {
  var out = {}
  var lines = String(text || "").split("\n")
  var inEntry = false
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i].replace(/\r$/, "")
    if (/^\s*$/.test(line) || /^\s*#/.test(line)) continue
    if (/^\[.*\]\s*$/.test(line)) {
      inEntry = /^\[Desktop Entry\]\s*$/.test(line)
      continue
    }
    if (!inEntry) continue
    var eq = line.indexOf("=")
    if (eq < 1) continue
    var k = trim(line.substring(0, eq))
    var v = trim(line.substring(eq + 1))
    if (!(k in out)) out[k] = v
  }
  return out
}

function baseName(path) {
  var s = String(path || "")
  var i = s.lastIndexOf("/")
  return i >= 0 ? s.substring(i + 1) : s
}

function parseRecords(raw) {
  var chunks = String(raw || "").split("\u001e")
  var thumbs = {}
  var files = []
  for (var i = 0; i < chunks.length; i++) {
    var chunk = chunks[i]
    if (!chunk) continue
    if (chunk.indexOf("@THUMBS\t") === 0) {
      var rest = chunk.substring(8)
      var nl = rest.indexOf("\n")
      var line = nl >= 0 ? rest.substring(0, nl) : rest
      var ids = line.split(/\s+/)
      for (var t = 0; t < ids.length; t++) if (ids[t]) thumbs[ids[t]] = true
      continue
    }
    var nl2 = chunk.indexOf("\n")
    if (nl2 <= 0) continue
    var path = trim(chunk.substring(0, nl2))
    var body = chunk.substring(nl2 + 1)
    var marker = "\n@RESOLVED="
    var mi = body.lastIndexOf(marker)
    var resolved = ""
    if (mi >= 0) {
      resolved = trim(body.substring(mi + marker.length))
      body = body.substring(0, mi)
    }
    files.push({ path: path, text: body, resolved: resolved })
  }
  return { thumbs: thumbs, files: files }
}

// Split an Exec value like a desktop-entry launcher (quotes + backslash
// escapes) and drop %f/%F/%u/%U/%d/%D/%n/%N/%i/%c/%k/%v/%m field codes.
function splitExec(exec) {
  var s = String(exec || "")
  var tokens = []
  var cur = ""
  var quote = ""
  var has = false
  for (var i = 0; i < s.length; i++) {
    var ch = s.charAt(i)
    if (quote) {
      if (ch === "\\" && quote === '"' && i + 1 < s.length) {
        cur += s.charAt(++i)
        has = true
      } else if (ch === quote) {
        quote = ""
      } else {
        cur += ch
        has = true
      }
    } else if (ch === '"' || ch === "'") {
      quote = ch
      has = true
    } else if (ch === "\\" && i + 1 < s.length) {
      cur += s.charAt(++i)
      has = true
    } else if (/\s/.test(ch)) {
      if (has) { tokens.push(cur); cur = ""; has = false }
    } else {
      cur += ch
      has = true
    }
  }
  if (has) tokens.push(cur)

  var out = []
  for (var k = 0; k < tokens.length; k++) {
    var t = tokens[k]
    if (/^%[fFuUdDnNickvm]$/.test(t)) continue
    t = t.replace(/%[fFuUdDnNickvm]/g, "").replace(/%%/g, "%")
    if (t.length > 0) out.push(t)
  }
  return out
}

function isLocalPath(path, home) {
  if (!path) return false
  var p = String(path)
  if (p.indexOf(home + "/") !== 0) return false
  for (var i = 0; i < LOCAL_PREFIXES.length; i++) {
    if (p.indexOf(home + LOCAL_PREFIXES[i]) === 0) return true
  }
  return false
}

function localExec(argv, resolved, home) {
  if (!argv || argv.length === 0) return false
  if (resolved && isLocalPath(resolved, home)) return true
  return isLocalPath(argv[0], home)
}

function cleanComment(text, name) {
  var s = trim(text)
  s = s.replace(/\s*[—–-]\s*launch,?\s*or\s*focus if already open\.?\s*$/i, "")
  s = s.replace(/\s+/g, " ")
  if (!s) s = name
  return s
}

function deriveCode(name, usedCodes) {
  var letters = String(name || "").toUpperCase().replace(/[^A-Z0-9]/g, "")
  if (!letters) letters = "APP"
  var base = letters.substring(0, 3)
  while (base.length < 3) base += "X"

  var candidates = [base]
  for (var i = 1; i < letters.length; i++) {
    var alt = letters.charAt(0) + letters.substr(i, 2)
    if (alt.length === 3 && candidates.indexOf(alt) === -1) candidates.push(alt)
  }
  for (var c = 0; c < candidates.length; c++) {
    if (!usedCodes[candidates[c]]) return candidates[c]
  }
  for (var d = 2; d <= 9; d++) {
    var nd = base.substring(0, 2) + d
    if (!usedCodes[nd]) return nd
  }
  for (var n = 10; n <= 99; n++) {
    var nn = base.substring(0, 1) + n
    if (!usedCodes[nn]) return nn
  }
  return base
}

function sourceFromArgv(argv, home) {
  if (!argv || argv.length === 0) return ""
  var p = String(argv[0])
  if (p.indexOf(home + "/") === 0) return "~" + p.substring(home.length)
  return p
}

function discover(raw, home, curated) {
  var rec = parseRecords(raw)
  var ids = {}
  var codes = {}
  var names = {}
  var curatedIds = (curated && curated.ids) || {}
  var curatedCodes = (curated && curated.codes) || {}
  var curatedNames = (curated && curated.names) || {}
  var k
  for (k in curatedIds) ids[k] = true
  for (k in curatedCodes) codes[k] = true
  for (k in curatedNames) names[k] = true

  var items = []
  var thumbs = {}

  for (var i = 0; i < rec.files.length; i++) {
    var file = rec.files[i]
    var d = parseDesktop(file.text)
    var baseId = baseName(file.path).replace(/\.desktop$/i, "")
    if (d["X-Muthur-Ignore"] === "true") continue
    if ((d["Type"] || "") !== "Application") continue
    if (d["Hidden"] === "true") continue

    var force = d["X-Muthur-App"] === "true"
    if (!force) {
      if (d["NoDisplay"] === "true") continue
      if (d["Terminal"] === "true") continue
    }

    var id = trim(d["X-Muthur-Id"]) || ALIASES[baseId] || baseId
    if (ids[id]) continue

    var argv = splitExec(d["Exec"])
    if (argv.length === 0) continue

    if (!force) {
      if (!localExec(argv, file.resolved, home)) continue
      // Mail/file handler entries (%u/%U) are registered for MimeType
      // dispatch, not launcher use.
      if ((d["MimeType"] || "").length > 0 && /%[uU]/.test(d["Exec"] || "")) continue
    }

    // Resolve a bare executable through the shell's PATH lookup.
    if (file.resolved && argv[0].indexOf("/") < 0) argv[0] = file.resolved

    var name = trim(d["X-Muthur-Name"]) || trim(d["Name"]) || id
    name = name.replace(/\s*\(tiled\)\s*$/i, "")
    if (names[name.toLowerCase()]) continue

    var code = trim(d["X-Muthur-Code"]).toUpperCase()
    if (!/^[A-Z0-9]{1,4}$/.test(code) || codes[code]) code = deriveCode(name, codes)
    codes[code] = true
    names[name.toLowerCase()] = true
    ids[id] = true
    if (rec.thumbs[id] === true || rec.thumbs[baseId] === true) thumbs[id] = true

    var keywords = [
      d["X-Muthur-Keywords"] || "",
      d["Keywords"] || "",
      d["Categories"] || "",
      d["GenericName"] || "",
      name,
      id.replace(/[-_]+/g, " ")
    ].join(";").toLowerCase()
      .replace(/[;,\/]+/g, " ")
      .replace(/\s+/g, " ")
      .replace(/^\s+|\s+$/g, "")

    items.push({
      id: id,
      name: name,
      code: code,
      category: "apps",
      description: cleanComment(d["X-Muthur-Description"] || d["Comment"] || d["GenericName"] || "", name),
      keywords: keywords,
      launch: "argv",
      argv: argv,
      source: trim(d["X-Muthur-Source"]) || sourceFromArgv(argv, home),
      discovered: true
    })
  }

  items.sort(function(a, b) {
    var an = a.name.toLowerCase(), bn = b.name.toLowerCase()
    return an < bn ? -1 : (an > bn ? 1 : 0)
  })

  return { items: items, thumbs: thumbs }
}

if (typeof module !== "undefined") {
  module.exports = {
    discover: discover, parseRecords: parseRecords, parseDesktop: parseDesktop,
    splitExec: splitExec, deriveCode: deriveCode, cleanComment: cleanComment
  }
}
