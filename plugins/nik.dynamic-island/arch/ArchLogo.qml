import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons

// The spinning wireframe Arch logo from arch-frame: a 2 s / 50 fps loop
// (arch-mask.webp) whose alpha mask is tinted on the GPU with the active
// Omarchy theme palette. The left-to-right ramp follows the original render
// (warm -> magenta -> accent -> blue -> cyan) but takes its colours from
// colors.toml, falling back to the Commons Color roles when unavailable, and
// repaints as soon as the theme changes.
Item {
  id: root

  // Driven by the weather panel: only spin while the panel is open, and hold
  // still when animations are off (`omarchy toggle animations`).
  property bool active: false

  readonly property string home: Quickshell.env("HOME")
  readonly property string themeColorsPath: home + "/.local/state/omarchy/current/theme/colors.toml"
  property var palette: ({})

  readonly property real srcW: 760
  readonly property real srcH: 740
  implicitWidth: 288
  implicitHeight: Math.round(width * srcH / srcW)

  // Left-to-right ramp: position, colors.toml keys, fallback Color role.
  readonly property var ramp: [
    [0.00, ["bright_red", "orange", "red"], "urgent"],
    [0.15, ["red", "orange", "bright_red"], "urgent"],
    [0.33, ["bright_magenta", "magenta", "red"], "warning"],
    [0.49, ["magenta", "bright_magenta", "bright_red"], "warning"],
    [0.63, ["accent", "blue", "bright_blue"], "accent"],
    [0.79, ["bright_blue", "blue", "cyan"], "accent"],
    [0.94, ["bright_cyan", "cyan", "bright_blue"], "foreground"],
    [1.00, ["bright_cyan", "cyan", "bright_blue"], "foreground"]
  ]

  function loadPalette(raw) {
    var out = {}
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var m = lines[i].match(/^\s*([A-Za-z0-9_]+)\s*=\s*["']?(#[0-9a-fA-F]{3,8})["']?/)
      if (m) out[m[1]] = m[2]
    }
    root.palette = out
  }

  function roleColor(name) {
    if (name === "accent") return Commons.Color.accent
    if (name === "foreground") return Commons.Color.foreground
    if (name === "warning") return Commons.Color.warning
    if (name === "urgent") return Commons.Color.urgent
    return Commons.Color.muted
  }

  function cssColor(c) {
    if (typeof c === "string") return c
    return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + ","
      + Math.round(c.b * 255) + "," + c.a + ")"
  }

  function themeColour(keys, role) {
    for (var i = 0; i < keys.length; i++) {
      var v = root.palette[keys[i]]
      if (typeof v === "string" && v.length > 0) return v
    }
    return cssColor(roleColor(role))
  }

  function rampColour(index) {
    var def = root.ramp[index]
    return themeColour(def[1], def[2])
  }

  readonly property color c0: rampColour(0)
  readonly property color c1: rampColour(1)
  readonly property color c2: rampColour(2)
  readonly property color c3: rampColour(3)
  readonly property color c4: rampColour(4)
  readonly property color c5: rampColour(5)
  readonly property color c6: rampColour(6)
  readonly property color c7: rampColour(7)

  Connections {
    target: Commons.Color
    function onAccentChanged() { colorsFile.reload() }
    function onForegroundChanged() { colorsFile.reload() }
    function onBackgroundChanged() { colorsFile.reload() }
    function onWarningChanged() { colorsFile.reload() }
    function onUrgentChanged() { colorsFile.reload() }
    function onMutedChanged() { colorsFile.reload() }
  }

  FileView {
    id: colorsFile
    path: root.themeColorsPath
    watchChanges: true
    printErrors: false
    onLoaded: root.loadPalette(text())
    onFileChanged: reload()
    onLoadFailed: root.palette = ({})
  }

  // The mask frames are white-on-transparent; only their alpha is sampled.
  AnimatedImage {
    id: maskFrames
    anchors.fill: parent
    source: Qt.resolvedUrl("arch-mask.webp")
    playing: root.active && root.visible && !Style.reduceMotion
    loops: AnimatedImage.Infinite
    cache: false
    smooth: true
    mipmap: false
    visible: false
    onStatusChanged: {
      if (status === AnimatedImage.Error)
        console.warn("nik.dynamic-island: arch-mask.webp failed to load")
    }
  }

  ShaderEffectSource {
    id: maskSource
    anchors.fill: parent
    sourceItem: maskFrames
    live: true
    hideSource: false
    smooth: true
    visible: false
  }

  ShaderEffect {
    anchors.fill: parent
    visible: root.active
    blending: true
    property color c0: root.c0
    property color c1: root.c1
    property color c2: root.c2
    property color c3: root.c3
    property color c4: root.c4
    property color c5: root.c5
    property color c6: root.c6
    property color c7: root.c7
    property variant mask: maskSource
    vertexShader: Qt.resolvedUrl("arch-tint.vert.qsb")
    fragmentShader: Qt.resolvedUrl("arch-tint.frag.qsb")
  }
}
