import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons

// A line of lockscreen text with a ttfx decrypt intro.
//
// At lock start it asks lock_ttfx.py (which runs `ttfx --parity-dump decrypt`)
// for deterministic ANSI frames of `text`, plays them on a monospace character
// grid, then crossfades to the normal static Text in the design's own font and
// colour. When `active` is false (picker preview, snapshots) the static Text
// shows immediately. If ttfx or the helper fails, it also falls back to static.
Item {
  id: root

  property string text: ""
  property string fontFamily: Style.font.family
  property int pixelSize: Style.font.body
  property int fontWeight: Font.Normal
  property real letterSpacing: 0
  property color color: Commons.Color.foreground
  property color accentColor: Commons.Color.accent
  property color shadeColor: Commons.Color.background
  property bool active: true
  property int startDelayMs: 0
  property int durationMs: 3200
  property int textRenderType: Text.QtRendering
  property string effectFontFamily: Style.font.family

  property var frames: []
  property var palette: []
  property int frameWidth: 0
  property int frameIndex: 0
  property real frameAccum: 0
  property string curChars: ""
  property var curColors: []
  property real fxOpacity: 0
  property bool fxCover: false
  property bool fxPlaying: false

  implicitWidth: staticText.implicitWidth
  implicitHeight: staticText.implicitHeight
  width: implicitWidth
  height: implicitHeight

  readonly property string helperPath: decodeURIComponent(
    Qt.resolvedUrl("lock_ttfx.py").toString().replace(/^file:\/\//, ""))

  function colorHex(c) {
    function byte(v) {
      var n = Math.round(Math.max(0, Math.min(1, Number(v) || 0)) * 255)
      var s = n.toString(16)
      return s.length < 2 ? "0" + s : s
    }
    return byte(c.r) + byte(c.g) + byte(c.b)
  }

  function blendColor(a, b, t) {
    return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1)
  }

  readonly property string cipherHexes: {
    var muted = root.blendColor(root.color, root.shadeColor, 0.55)
    return root.colorHex(muted) + " " + root.colorHex(root.accentColor) + " " + root.colorHex(root.color)
  }
  readonly property string finalHexes: root.colorHex(root.color)

  function applyFrame(i) {
    var frame = root.frames[i]
    if (!frame) return
    root.curChars = String(frame[0] || "")
    root.curColors = frame[1] || []
  }

  function stopTimers() {
    delayTimer.stop()
    launchTimer.stop()
    fxTimeout.stop()
    fxTimer.stop()
    finishTimer.stop()
    fadeAnim.stop()
  }

  function clearFx() {
    stopTimers()
    fxProc.running = false
    root.fxPlaying = false
    root.fxCover = false
    root.fxOpacity = 0
    root.frames = []
    root.palette = []
    root.frameWidth = 0
    root.frameIndex = 0
    root.frameAccum = 0
    root.curChars = ""
    root.curColors = []
  }

  function beginEffect() {
    if (!root.active || !root.fxCover) return
    launchTimer.restart()
    fxTimeout.restart()
  }

  function startFx() {
    clearFx()
    if (!root.active || !root.text || root.text.length === 0) return
    root.fxCover = true
    if (root.startDelayMs > 0) delayTimer.restart()
    else beginEffect()
  }

  function handleOutput(raw) {
    if (!root.active || !root.fxCover) return
    fxTimeout.stop()
    var data = null
    try { data = JSON.parse(String(raw || "")) } catch (e) { data = null }
    if (!data || !Array.isArray(data.frames) || data.frames.length === 0
        || !Array.isArray(data.palette) || !(Number(data.width) > 0)) {
      root.fxCover = false
      return
    }
    root.palette = data.palette
    root.frames = data.frames
    root.frameWidth = Number(data.width) || 0
    root.frameIndex = 0
    root.frameAccum = 0
    applyFrame(0)
    root.fxOpacity = 1
    root.fxPlaying = true
    fxTimer.restart()
  }

  onActiveChanged: {
    if (active) Qt.callLater(root.startFx)
    else root.clearFx()
  }
  Component.onCompleted: if (active) Qt.callLater(root.startFx)

  Timer {
    id: delayTimer
    interval: Math.max(0, root.startDelayMs)
    repeat: false
    onTriggered: root.beginEffect()
  }

  Timer {
    id: launchTimer
    interval: 20
    repeat: false
    onTriggered: {
      if (!root.active || !root.fxCover) return
      if (fxProc.running) { restart(); return }
      fxProc.running = true
    }
  }

  Timer {
    id: fxTimeout
    interval: 1400
    repeat: false
    onTriggered: {
      if (root.fxCover && !root.fxPlaying) {
        fxProc.running = false
        root.fxCover = false
      }
    }
  }

  Timer {
    id: fxTimer
    interval: 16
    repeat: true
    running: false
    onTriggered: {
      if (!root.active) { stop(); return }
      var n = root.frames.length
      if (n === 0) { stop(); return }
      root.frameAccum += n * interval / Math.max(1, root.durationMs)
      var next = Math.floor(root.frameAccum)
      if (next >= n - 1) {
        root.frameIndex = n - 1
        applyFrame(n - 1)
        stop()
        finishTimer.restart()
      } else {
        root.frameIndex = next
        applyFrame(next)
      }
    }
  }

  Timer {
    id: finishTimer
    interval: 55
    repeat: false
    onTriggered: {
      root.fxCover = false
      root.fxPlaying = false
      fadeAnim.start()
    }
  }

  NumberAnimation {
    id: fadeAnim
    target: root
    property: "fxOpacity"
    to: 0
    duration: Style.duration(160)
    easing.type: Easing.InOutQuad
    onFinished: {
      root.frames = []
      root.palette = []
      root.frameWidth = 0
      root.curChars = ""
      root.curColors = []
    }
  }

  Process {
    id: fxProc
    running: false
    command: ["python3", root.helperPath, root.text, root.cipherHexes, root.finalHexes]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.handleOutput(text)
    }
  }

  Text {
    id: staticText
    anchors.centerIn: parent
    text: root.text
    textFormat: Text.PlainText
    color: root.color
    font.family: root.fontFamily
    font.pixelSize: root.pixelSize
    font.weight: root.fontWeight
    font.letterSpacing: root.letterSpacing
    renderType: root.textRenderType
    opacity: root.fxCover ? 0 : (1 - root.fxOpacity)
  }

  Row {
    id: fxRow
    anchors.centerIn: parent
    visible: root.fxOpacity > 0
    opacity: root.fxOpacity
    spacing: 0

    Repeater {
      model: root.frameWidth
      Text {
        required property int index
        width: root.frameWidth > 0 ? root.width / root.frameWidth : 0
        height: root.height
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        textFormat: Text.PlainText
        text: root.curChars.length > index ? root.curChars.charAt(index) : " "
        color: {
          var ci = root.curColors.length > index ? root.curColors[index] : -1
          var hex = (ci >= 0 && ci < root.palette.length) ? root.palette[ci] : ""
          return hex.length >= 6 ? "#" + hex : root.color
        }
        font.family: root.effectFontFamily
        font.pixelSize: root.pixelSize
        font.weight: Font.Normal
        renderType: Text.QtRendering
      }
    }
  }
}
