import QtQuick
import Quickshell
import Quickshell.Io

QtObject {
  id: root

  readonly property string home: Quickshell.env("HOME")
  readonly property string omarchyThemePath: home + "/.local/state/omarchy/current/theme"
  readonly property bool isOmarchy: _colorsLoaded
  property bool _colorsLoaded: false

  // ── Foundational palette (from colors.toml or kitty.conf fallback) ──
  property color colBg:       "#0C131A"
  property color colFg:       "#A2D8E0"
  property color colAccent:   "#75aadb"
  property color colMuted:    "#696d72"
  property color colRed:      "#a86b80"
  property color colCritical: "#ff4444"
  property color colGreen:    "#549e6a"
  property color colYellow:   "#e0a844"
  property color colOrange:   "#a2734b"
  property color colPurple:   "#b48fd8"

  // ── Typography ──
  property string fontFamily: "JetBrainsMono Nerd Font"
  property int fontSize: 13
  readonly property int fsBase:  Math.max(9, root.fontSize - 1)
  readonly property int fsSmall: Math.max(7, root.fontSize - 6)
  readonly property int fsMini:  Math.max(5, root.fontSize - 6)

  // ── TOML parser ──
  function parseToml(raw) {
    var out = {}
    var text = String(raw || "")
    if (!text) return out
    var lines = text.split("\n")
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i].replace(/^\s+|\s+$/g, "")
      if (!line || line.charAt(0) === "#" || line.match(/^\[/)) continue
      var m = line.match(/^([A-Za-z0-9_-]+)\s*=\s*["']([^"']+)["']/)
      if (m) { out[m[1]] = m[2]; continue }
      m = line.match(/^([A-Za-z0-9_-]+)\s*=\s*(-?\d+(?:\.\d+)?)/)
      if (m) { out[m[1]] = m[2]; continue }
    }
    return out
  }

  function resolveColor(hex) {
    if (!hex || hex.length < 4) return undefined
    var s = hex.replace(/^\s+|\s+$/g, "")
    return (s.charAt(0) === '#') ? s : undefined
  }

  function applyColors(dict) {
    var v
    v = resolveColor(dict["background"]);   if (v && v !== colBg) colBg = v
    v = resolveColor(dict["foreground"]);   if (v && v !== colFg) colFg = v
    v = resolveColor(dict["accent"]);       if (v && v !== colAccent) colAccent = v
    v = resolveColor(dict["muted"]);        if (v && v !== colMuted) colMuted = v
    v = resolveColor(dict["red"]);          if (v && v !== colRed) colRed = v
    v = resolveColor(dict["green"]);        if (v && v !== colGreen) colGreen = v
    v = resolveColor(dict["yellow"]);       if (v && v !== colYellow) colYellow = v
    v = resolveColor(dict["orange"]);       if (v && v !== colOrange) colOrange = v
    v = resolveColor(dict["purple"] || dict["magenta"]); if (v && v !== colPurple) colPurple = v
  }

  function applyShell(dict) {
    var v
    v = dict["font.base-size"]; if (v) fontSize = parseInt(v, 10) || 13
    v = dict["font.family"];    if (v) fontFamily = v
  }

  // ── kitty.conf fallback parser (non-Omarchy machines) ──
  function parseKittyConf(raw) {
    var out = {}
    var text = String(raw || "")
    if (!text) return out
    var lines = text.split("\n")
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i].replace(/^\s+|\s+$/g, "")
      if (!line || line.charAt(0) === "#") continue
      var m = line.match(/^(\S+)\s+(#[0-9A-Fa-f]{6})/)
      if (m) out[m[1]] = m[2]
    }
    return out
  }

  function applyKitty(dict) {
    var v
    v = dict["background"];  if (v) colBg = v
    v = dict["color15"];     if (v) colFg = v
    else { v = dict["foreground"]; if (v) colFg = v }
    v = dict["color12"];     if (v) colAccent = v
    else { v = dict["color4"]; if (v) colAccent = v }
    v = dict["color8"];      if (v) colMuted = v
    v = dict["color1"];      if (v) colRed = v
  }

  // ── Omarchy: read colors.toml + shell.toml ──
  property FileView colorsFile: FileView {
    path: root.omarchyThemePath + "/colors.toml"
    watchChanges: true
    printErrors: false
    onLoaded: { root._colorsLoaded = true; root.applyColors(root.parseToml(text())) }
    onFileChanged: reload()
  }

  property FileView shellFile: FileView {
    path: root.omarchyThemePath + "/shell.toml"
    watchChanges: true
    printErrors: false
    onLoaded: root.applyShell(root.parseToml(text()))
    onFileChanged: reload()
  }

  property FileView userShellFile: FileView {
    path: root.home + "/.config/omarchy/shell.toml"
    watchChanges: true
    printErrors: false
    onLoaded: root.applyShell(root.parseToml(text()))
    onFileChanged: reload()
  }

  // ── Fallback: kitty.conf (non-Omarchy) ──
  property FileView kittyFile: FileView {
    path: root.home + "/.config/aether/theme/kitty.conf"
    watchChanges: true
    printErrors: false
    onLoaded: {
      if (!root.isOmarchy) root.applyKitty(root.parseKittyConf(text()))
    }
    onFileChanged: {
      if (!root.isOmarchy) root.applyKitty(root.parseKittyConf(text()))
    }
  }

  // ── Named themes from themes.json (legacy override) ──
  property FileView themesFile: FileView {
    path: root.home + "/.config/quickshell/shell/themes.json"
    watchChanges: false
    printErrors: false
    onLoaded: applyNamedTheme(text())
  }

  property FileView themeConfFile: FileView {
    path: "/tmp/shell-theme.conf"
    watchChanges: true
    printErrors: false
    onLoaded: themesFile.reload()
  }

  // Theme switches replace files under current/theme, which can outlive an
  // inotify watch on the old inode; poll so stand-alone tiled windows follow
  // palette changes even without a watcher.
  property Timer themePollTimer: Timer {
    interval: 1500
    repeat: true
    running: true
    onTriggered: {
      colorsFile.reload()
      shellFile.reload()
      userShellFile.reload()
    }
  }

  function applyNamedTheme(themesRaw) {
    var conf = ""
    try { conf = themeConfFile.text().trim() } catch(e) {}
    if (!conf || conf === "default" || conf === "Default") return
    try {
      var themes = JSON.parse(themesRaw || "{}")
      var t = themes[conf]
      if (!t || !t.bg) return
      if (t.bg) colBg = t.bg
      if (t.fg) colFg = t.fg
      if (t.ac) colAccent = t.ac
      if (t.mu) colMuted = t.mu
      if (t.rd) colRed = t.rd
      if (t.gr) colGreen = t.gr
    } catch(e) {}
  }

  Component.onCompleted: {
    colorsFile.reload()
    shellFile.reload()
    userShellFile.reload()
    kittyFile.reload()
    themeConfFile.reload()
  }
}
