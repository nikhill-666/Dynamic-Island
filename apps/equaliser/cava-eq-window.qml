import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

// Equaliser — a tiled widget (normal Hyprland toplevel: tileable, resizable,
// closed by Super-Q) driven by CAVA.
//
// Follows the current panel class: TiledWindow shell + live Omarchy theme via
// Theme.qml, title + hostname overlay.
// No media info, no player status — just the stereo L/R equaliser.
//
// CAVA is configured with bars = 2 × bands and channels=stereo: the raw stream
// is N left-channel bands (high→low) followed by N right-channel bands
// (high→low), reversed into low→high and drawn as separate L and R panes.
// N is width-aware (64–512 per channel) so ultrawide panels add more frequency
// bands instead of stretching the bars. Every display mode renders both
// channels.
//
// State: /tmp/cava-eq-window-state.conf (display mode, colour, opacities,
// input source). Position/size belong to the compositor.
TiledWindow {
  id: win

  windowTitle: "Equaliser"
  subtitle: win.hostName
  minWidth: 280
  minHeight: 150
  defaultWidth: 620
  defaultHeight: 240
  overlayHeader: true
  onClosed: Qt.quit()

  // ── live theme ────────────────────────────────────────────────────────────
  Theme { id: theme }

  background: Qt.rgba(theme.colBg.r, theme.colBg.g, theme.colBg.b, win.bgOpacity)
  foreground: theme.colFg
  accent: theme.colAccent
  muted: theme.colMuted
  fontFamily: theme.fontFamily
  baseFontSize: Math.max(10, theme.fsBase)

  readonly property color cBg: theme.colBg
  readonly property color cFg: theme.colFg
  readonly property color cAccent: theme.colAccent
  readonly property color cMuted: theme.colMuted
  readonly property color cRed: theme.colRed
  readonly property color cGreen: theme.colGreen
  readonly property color cYellow: theme.colYellow
  readonly property color cOrange: theme.colOrange
  readonly property color cPurple: theme.colPurple

  readonly property int fs: Math.max(9, win.baseFontSize)
  readonly property int fsSmall: Math.max(8, win.baseFontSize - 2)
  readonly property int fsTiny: Math.max(6, win.baseFontSize - 4)
  readonly property int fsLabel: Math.max(8, win.baseFontSize - 3)

  // Hostname shown under the title, matching the other tiled panels.
  property string hostName: ""
  Process {
    id: hostProc
    command: ["hostname"]
    running: true
    stdout: SplitParser {
      onRead: function(data) {
        if (data && data.trim()) win.hostName = data.trim()
      }
    }
  }

  // ── display state ─────────────────────────────────────────────────────────
  // Band count per channel is width-aware: keep the band slot around ~10.6 px
  // so ultrawide windows add more frequency bands instead of fat stretched
  // bars. Min 64 (same as before for normal tiles), max 512 per channel.
  property int bandCount: 64
  readonly property int rawBars: win.bandCount * 2
  readonly property int targetBandCount: {
    var plotW = Math.max(1, win.contentWidth / 2 - 16)
    var bands = Math.round((plotW / 10.6) / 8) * 8
    return Math.max(64, Math.min(512, bands))
  }
  onTargetBandCountChanged: bandCountTimer.restart()

  Timer {
    id: bandCountTimer
    interval: 220
    repeat: false
    onTriggered: win.applyBandCount(win.targetBandCount)
  }

  function applyBandCount(n) {
    n = Math.max(64, Math.min(512, n))
    if (n === win.bandCount) return
    win.bandCount = n
    win.leftBars = win.makeBands()
    win.rightBars = win.makeBands()
    win.peakLeft = win.makeBands()
    win.peakRight = win.makeBands()
    if (win.stateLoaded) win.restartCava()
  }

  property int displayMode: 0
  readonly property var modeLabels: ["BARS", "SCOPE", "MIXED", "MIRROR", "FILLED", "RADIAL", "PEAK"]

  property int colorIndex: 0
  readonly property var palette: [
    theme.colAccent, theme.colFg, theme.colGreen, theme.colYellow,
    theme.colOrange, theme.colPurple, theme.colRed, theme.colMuted
  ]
  readonly property color barColor: win.palette[win.colorIndex] || theme.colAccent
  readonly property color peakColor: theme.colYellow

  property real barOpacity: 1.0
  property real bgOpacity: 1.0
  property bool showSettings: false
  property bool stateLoaded: false

  property string sourceMode: "playback" // "playback" or "mic"

  property var leftBars: win.makeBands()
  property var rightBars: win.makeBands()
  property var peakLeft: win.makeBands()
  property var peakRight: win.makeBands()

  function makeBands() {
    var a = []
    for (var i = 0; i < win.bandCount; i++) a.push(0)
    return a
  }

  // Fade the EQ + settings chrome in on pointer enter, out on leave.
  property real reveal: win.hovered ? 1 : 0
  Behavior on reveal { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
  onHoveredChanged: if (!win.hovered) win.showSettings = false

  readonly property string stateFile: "/tmp/cava-eq-window-state.conf"

  function loadState() { stateLoader.running = true }

  function scheduleSave() { stateSaveTimer.restart() }

  Process {
    id: stateLoader
    command: ["sh", "-c", "cat /tmp/cava-eq-window-state.conf 2>/dev/null || true"]
    running: false
    stdout: SplitParser {
      onRead: function(line) {
        if (!line) return
        var eq = line.indexOf("=")
        if (eq < 1) return
        var k = line.substring(0, eq).trim()
        var v = line.substring(eq + 1).trim()
        if (k === "displayMode") {
          var m = parseInt(v)
          if (!isNaN(m)) win.displayMode = Math.max(0, Math.min(win.modeLabels.length - 1, m))
        } else if (k === "colorIndex") {
          var ci = parseInt(v)
          if (!isNaN(ci)) win.colorIndex = Math.max(0, Math.min(win.palette.length - 1, ci))
        } else if (k === "barOpacity") {
          var bo = parseFloat(v)
          if (!isNaN(bo)) win.barOpacity = Math.max(0, Math.min(1, bo))
        } else if (k === "bgOpacity") {
          var bg = parseFloat(v)
          if (!isNaN(bg)) win.bgOpacity = Math.max(0, Math.min(1, bg))
        } else if (k === "sourceMode" && (v === "playback" || v === "mic")) {
          win.sourceMode = v
        }
      }
    }
    onExited: {
      win.stateLoaded = true
      win.restartCava()
    }
  }

  Timer {
    id: stateSaveTimer
    interval: 400
    running: false
    repeat: false
    onTriggered: win.saveStateNow()
  }

  Process { id: stateWriter; running: false }

  function saveStateNow() {
    stateWriter.command = ["sh", "-c",
      "printf 'displayMode=%s\\ncolorIndex=%s\\nbarOpacity=%s\\nbgOpacity=%s\\nsourceMode=%s\\n' '" +
      win.displayMode + "' '" + win.colorIndex + "' '" + win.barOpacity + "' '" +
      win.bgOpacity + "' '" + win.sourceMode + "' > " + win.stateFile]
    stateWriter.running = true
  }

  onDisplayModeChanged: if (win.stateLoaded) scheduleSave()
  onColorIndexChanged: if (win.stateLoaded) scheduleSave()
  onBarOpacityChanged: if (win.stateLoaded) scheduleSave()
  onBgOpacityChanged: if (win.stateLoaded) scheduleSave()
  onSourceModeChanged: {
    if (!win.stateLoaded) return
    scheduleSave()
    win.restartCava()
  }

  // ── CAVA — stereo, 64 bands per channel ───────────────────────────────────
  Process {
    id: cavaProcess
    running: false
    command: []
    stdout: SplitParser {
      onRead: function(line) { win.handleCavaLine(line) }
    }
  }

  Timer {
    id: cavaStartTimer
    interval: 80
    running: false
    repeat: false
    onTriggered: {
      cavaProcess.command = win.buildCavaCommand()
      cavaProcess.running = true
    }
  }

  function handleCavaLine(line) {
    var t = String(line || "").trim()
    if (!t) return
    if (t.endsWith(";")) t = t.slice(0, -1)
    var parts = t.split(";")
    if (parts.length !== win.rawBars) return
    var left = []
    var right = []
    // Raw stereo stream: left channel high→low, then right channel high→low.
    // Reverse each half so bands run low→high left to right.
    for (var i = 0; i < win.bandCount; i++) {
      left.push(parseInt(parts[win.bandCount - 1 - i]) || 0)
      right.push(parseInt(parts[win.rawBars - 1 - i]) || 0)
    }
    win.leftBars = left
    win.rightBars = right
  }

  function buildCavaCommand() {
    var mic = win.sourceMode === "mic"
    return ["bash", "-c",
      "mkdir -p /tmp/cava-eq-window && { " +
        "echo '[general]'; " +
        "echo 'bars = " + win.rawBars + "'; " +
        "echo 'framerate = 30'; " +
        "echo 'noise_reduction = 77'; " +
        (mic
          ? "src=$(pactl get-default-source 2>/dev/null || echo auto); " +
            "echo '[input]'; " +
            "echo 'method = pulse'; " +
            "echo \"source = $src\"; "
          : "") +
        "echo '[output]'; " +
        "echo 'method = raw'; " +
        "echo 'raw_target = /dev/stdout'; " +
        "echo 'data_format = ascii'; " +
        "echo 'ascii_max_range = 100'; " +
        "echo 'bar_delimiter = 59'; " +
        "echo 'frame_delimiter = 10'; " +
        "echo 'channels = stereo'; " +
      "} > /tmp/cava-eq-window/cava_eq_window.ini && " +
      "exec cava -p /tmp/cava-eq-window/cava_eq_window.ini 2>/dev/null"
    ]
  }

  function restartCava() {
    cavaProcess.running = false
    cavaStartTimer.restart()
  }

  Timer {
    id: peakTimer
    interval: 33
    running: win.displayMode === 6
    repeat: true
    onTriggered: {
      var pl = win.peakLeft.slice()
      var pr = win.peakRight.slice()
      var changed = false
      for (var i = 0; i < win.bandCount; i++) {
        var lv = win.leftBars[i] || 0
        var rv = win.rightBars[i] || 0
        if (pl[i] < lv) { pl[i] = lv; changed = true }
        else if (pl[i] > 0) { pl[i] = Math.max(0, pl[i] - 2); changed = true }
        if (pr[i] < rv) { pr[i] = rv; changed = true }
        else if (pr[i] > 0) { pr[i] = Math.max(0, pr[i] - 2); changed = true }
      }
      if (changed) {
        win.peakLeft = pl
        win.peakRight = pr
      }
    }
  }

  Shortcut {
    sequences: ["Esc"]
    enabled: win.showSettings
    onActivated: win.showSettings = false
  }

  Component.onCompleted: win.loadState()
  Component.onDestruction: {
    if (win.stateLoaded) win.saveStateNow()
  }

  // ── paint helpers ─────────────────────────────────────────────────────────
  function rgba(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }

  function roundTopRect(ctx, x, y, w, h, r) {
    r = Math.min(r, w / 2, h)
    ctx.beginPath()
    ctx.moveTo(x, y + h)
    ctx.lineTo(x, y + r)
    ctx.quadraticCurveTo(x, y, x + r, y)
    ctx.lineTo(x + w - r, y)
    ctx.quadraticCurveTo(x + w, y, x + w, y + r)
    ctx.lineTo(x + w, y + h)
    ctx.closePath()
  }

  function roundRect(ctx, x, y, w, h, r) {
    r = Math.min(r, w / 2, h / 2)
    ctx.beginPath()
    ctx.moveTo(x + r, y)
    ctx.lineTo(x + w - r, y)
    ctx.quadraticCurveTo(x + w, y, x + w, y + r)
    ctx.lineTo(x + w, y + h - r)
    ctx.quadraticCurveTo(x + w, y + h, x + w - r, y + h)
    ctx.lineTo(x + r, y + h)
    ctx.quadraticCurveTo(x, y + h, x, y + h - r)
    ctx.lineTo(x, y + r)
    ctx.quadraticCurveTo(x, y, x + r, y)
    ctx.closePath()
  }

  function paintChannel(cv, isLeft) {
    var ctx = cv.getContext("2d")
    var w = cv.width
    var h = cv.height
    if (w <= 0 || h <= 0) return
    ctx.clearRect(0, 0, w, h)

    var bars = isLeft ? win.leftBars : win.rightBars
    var peaks = isLeft ? win.peakLeft : win.peakRight
    var n = win.bandCount
    var padL = 8
    var padR = 8
    var padT = 6
    var padB = h >= 58 ? 13 : 4
    var ax = padL
    var ay = padT
    var aw = Math.max(1, w - padL - padR)
    var ah = Math.max(1, h - padT - padB)
    var cy = ay + ah / 2
    var mode = win.displayMode
    var bc = win.barColor
    var op = win.barOpacity
    var slot = aw / n
    var barW = Math.max(1, slot * 0.66)
    var barGap = slot - barW

    // ── grid ──
    if (mode === 5) {
      var rcx = ax + aw / 2
      var rrx = aw * 0.46
      var rry = ah * 0.46
      ctx.save()
      ctx.translate(rcx, cy)
      ctx.scale(1, rry / rrx)
      ctx.beginPath()
      ctx.arc(0, 0, rrx * 0.2, 0, Math.PI * 2)
      ctx.restore()
      ctx.strokeStyle = rgba(win.cMuted, 0.22)
      ctx.lineWidth = 1
      ctx.stroke()
    } else {
      ctx.strokeStyle = rgba(win.cMuted, 0.12)
      ctx.lineWidth = 1
      for (var g = 1; g < 4; g++) {
        var gy = Math.round(ay + ah * g / 4) + 0.5
        ctx.beginPath()
        ctx.moveTo(ax, gy)
        ctx.lineTo(ax + aw, gy)
        ctx.stroke()
      }
      ctx.strokeStyle = rgba(win.cMuted, 0.22)
      ctx.beginPath()
      ctx.moveTo(ax, Math.round(ay + ah) + 0.5)
      ctx.lineTo(ax + aw, Math.round(ay + ah) + 0.5)
      ctx.stroke()
    }

    // ── frequency labels ──
    if (padB > 6 && aw > 150) {
      var freqs = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
      var step = aw > 260 ? 1 : 2
      ctx.fillStyle = rgba(win.cMuted, 0.62)
      ctx.font = "600 7px '" + win.fontFamily + "'"
      ctx.textAlign = "center"
      ctx.textBaseline = "bottom"
      for (var fi = 0; fi < freqs.length; fi++) {
        if (step === 2 && fi % 2 === 1) continue
        var frac = Math.log(freqs[fi] / 20) / Math.log(20000 / 20)
        var fx = ax + frac * aw
        fx = Math.max(ax + 7, Math.min(ax + aw - 7, fx))
        var label = freqs[fi] >= 1000 ? (freqs[fi] / 1000) + "k" : String(freqs[fi])
        ctx.fillText(label, fx, h - 1)
      }
    }

    function heightFor(v) {
      v = Math.max(0, Math.min(100, v))
      return Math.max(1.5, (v / 100) * ah * 0.94)
    }

    function drawBar(i, v, alpha) {
      var bh = heightFor(v)
      var x = ax + i * slot + barGap / 2
      var y = ay + ah - bh
      var a = Math.max(0.05, (0.35 + 0.65 * Math.max(0, Math.min(1, v / 100))) * op * (alpha === undefined ? 1 : alpha))
      ctx.fillStyle = rgba(bc, a)
      roundTopRect(ctx, x, y, barW, bh, Math.min(barW / 2, 2))
      ctx.fill()
    }

    function drawCurve(strokeCol, lineW, alpha, fill) {
      var pts = []
      for (var i = 0; i < n; i++) {
        var v = Math.max(0, Math.min(100, bars[i] || 0))
        var x = ax + i * slot + slot / 2
        var y = ay + ah - heightFor(v)
        pts.push([x, y])
      }
      if (!pts.length) return
      if (fill) {
        ctx.beginPath()
        ctx.moveTo(pts[0][0], ay + ah)
        for (var k = 0; k < pts.length; k++) ctx.lineTo(pts[k][0], pts[k][1])
        ctx.lineTo(pts[pts.length - 1][0], ay + ah)
        ctx.closePath()
        var grad = ctx.createLinearGradient(0, ay, 0, ay + ah)
        grad.addColorStop(0, rgba(strokeCol, 0.55 * op))
        grad.addColorStop(1, rgba(strokeCol, 0.05 * op))
        ctx.fillStyle = grad
        ctx.fill()
      }
      ctx.beginPath()
      ctx.moveTo(pts[0][0], pts[0][1])
      for (var j = 1; j < pts.length; j++) ctx.lineTo(pts[j][0], pts[j][1])
      ctx.strokeStyle = rgba(strokeCol, Math.min(1, alpha * op))
      ctx.lineWidth = lineW
      ctx.lineJoin = "round"
      ctx.lineCap = "round"
      ctx.stroke()
    }

    // ── mode ──
    if (mode === 0) {
      // BARS
      for (var i0 = 0; i0 < n; i0++) drawBar(i0, bars[i0] || 0)
    } else if (mode === 1) {
      // SCOPE / WAVE
      drawCurve(bc, 2, 0.9, false)
    } else if (mode === 2) {
      // MIXED — bars + foreground wave line
      for (var i2 = 0; i2 < n; i2++) drawBar(i2, bars[i2] || 0, 0.85)
      drawCurve(win.cFg, 1.6, 0.85, false)
    } else if (mode === 3) {
      // MIRROR — bars grow symmetrically around the centre line
      for (var i3 = 0; i3 < n; i3++) {
        var v3 = Math.max(0, Math.min(100, bars[i3] || 0))
        var hh = Math.max(1.5, (v3 / 100) * ah * 0.46)
        var x3 = ax + i3 * slot + barGap / 2
        var a3 = Math.max(0.05, (0.35 + 0.65 * v3 / 100) * op)
        ctx.fillStyle = rgba(bc, a3)
        roundRect(ctx, x3, cy - hh, barW, hh * 2, Math.min(barW / 2, 2))
        ctx.fill()
      }
    } else if (mode === 4) {
      // FILLED
      drawCurve(bc, 1.5, 0.95, true)
    } else if (mode === 5) {
      // RADIAL — elliptical spokes around the centre
      var rrX = aw * 0.46
      var rrY = ah * 0.46
      var cx2 = ax + aw / 2
      var stepA = (Math.PI * 2) / n
      ctx.lineCap = "round"
      ctx.lineWidth = Math.max(1, Math.min(3, slot * 0.55))
      for (var i5 = 0; i5 < n; i5++) {
        var v5 = Math.max(0, Math.min(100, bars[i5] || 0))
        var ang = -Math.PI / 2 + i5 * stepA
        var t = 0.2 + (v5 / 100) * 0.74
        ctx.strokeStyle = rgba(bc, (0.35 + 0.65 * v5 / 100) * op)
        ctx.beginPath()
        ctx.moveTo(cx2 + Math.cos(ang) * rrX * 0.2, cy + Math.sin(ang) * rrY * 0.2)
        ctx.lineTo(cx2 + Math.cos(ang) * rrX * t, cy + Math.sin(ang) * rrY * t)
        ctx.stroke()
      }
    } else if (mode === 6) {
      // PEAK — bars with held peak caps
      for (var i6 = 0; i6 < n; i6++) drawBar(i6, bars[i6] || 0)
      ctx.strokeStyle = rgba(win.peakColor, Math.min(1, 0.95 * op))
      ctx.lineWidth = Math.max(1.5, Math.min(3, barW * 0.6))
      ctx.lineCap = "round"
      for (var p6 = 0; p6 < n; p6++) {
        var pv = peaks[p6] || 0
        if (pv <= 0.01) continue
        var py = ay + ah - heightFor(pv)
        var px1 = ax + p6 * slot + barGap / 2
        ctx.beginPath()
        ctx.moveTo(px1, py)
        ctx.lineTo(px1 + barW, py)
        ctx.stroke()
      }
    }
  }

  // ── body ──────────────────────────────────────────────────────────────────
  Item {
    id: body
    anchors.fill: parent

    // Right-click the EQ to open the settings card.
    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.RightButton
      enabled: !win.showSettings
      onClicked: win.showSettings = true
    }

    GridLayout {
      anchors.fill: parent
      columns: 2
      rows: 1
      columnSpacing: 0
      rowSpacing: 0

      ChannelPane {
        Layout.fillWidth: true
        Layout.fillHeight: true
        isLeft: true
      }

      ChannelPane {
        Layout.fillWidth: true
        Layout.fillHeight: true
        isLeft: false
      }
    }

    // Single dividing line between the L and R halves.
    Rectangle {
      anchors.horizontalCenter: parent.horizontalCenter
      width: 1
      height: parent.height
      color: Qt.rgba(win.cMuted.r, win.cMuted.g, win.cMuted.b, 0.42)
    }

    // Drag strip across the top (the EQ fills the whole window now).
    MouseArea {
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      height: 44
      z: 8
      acceptedButtons: Qt.LeftButton
      cursorShape: Qt.SizeAllCursor
      onPressed: function(mouse) {
        if (mouse.button === Qt.LeftButton) win.startSystemMove()
      }
    }

    // Title + subtitle overlay on top of the EQ; fade with the controls.
    Column {
      z: 10
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.topMargin: 2
      anchors.leftMargin: 2
      spacing: 1
      opacity: win.reveal

      Text {
        text: win.windowTitle.toUpperCase()
        color: win.cFg
        font.family: win.fontFamily
        font.pixelSize: 18
        font.bold: true
        font.letterSpacing: 2
      }
      Text {
        text: win.hostName
        color: Qt.rgba(win.cFg.r, win.cFg.g, win.cFg.b, 0.42)
        font.family: win.fontFamily
        font.pixelSize: 10
      }
    }

    // Mode chip + settings gear, overlaid top-right; fade with the title.
    Row {
      z: 15
      anchors.top: parent.top
      anchors.right: parent.right
      anchors.topMargin: 2
      anchors.rightMargin: 4
      spacing: 6
      opacity: win.reveal
      enabled: win.reveal > 0.5

      // Current display mode — click to cycle through all stereo modes.
      Rectangle {
        id: modeChip
        width: modeChipText.implicitWidth + 16
        height: 24
        radius: 4
        color: modeHover.hovered
          ? Qt.rgba(win.cAccent.r, win.cAccent.g, win.cAccent.b, 0.22)
          : Qt.rgba(win.cAccent.r, win.cAccent.g, win.cAccent.b, 0.12)
        border.width: 1
        border.color: Qt.rgba(win.cAccent.r, win.cAccent.g, win.cAccent.b, 0.45)

        Text {
          id: modeChipText
          anchors.centerIn: parent
          text: win.modeLabels[win.displayMode]
          color: win.cAccent
          font.family: win.fontFamily
          font.pixelSize: win.fsLabel
          font.bold: true
          font.letterSpacing: 0.8
        }
        HoverHandler { id: modeHover; cursorShape: Qt.PointingHandCursor }
        MouseArea {
          anchors.fill: parent
          onClicked: win.displayMode = (win.displayMode + 1) % win.modeLabels.length
        }
      }

      // Settings toggle
      Rectangle {
        id: gearBtn
        width: 24
        height: 24
        radius: 4
        color: gearHover.hovered
          ? Qt.rgba(win.cMuted.r, win.cMuted.g, win.cMuted.b, 0.26)
          : Qt.rgba(win.cMuted.r, win.cMuted.g, win.cMuted.b, 0.10)
        border.width: 1
        border.color: win.showSettings
          ? win.cAccent
          : Qt.rgba(win.cMuted.r, win.cMuted.g, win.cMuted.b, 0.35)

        Text {
          anchors.centerIn: parent
          text: win.showSettings ? "×" : "\u2699"
          color: win.showSettings ? win.cAccent : win.cFg
          font.family: win.fontFamily
          font.pixelSize: win.showSettings ? win.fs : win.fsSmall
          font.bold: true
        }
        HoverHandler { id: gearHover; cursorShape: Qt.PointingHandCursor }
        MouseArea {
          anchors.fill: parent
          onClicked: win.showSettings = !win.showSettings
        }
      }
    }

    // ── settings card (overlay) ─────────────────────────────────────────────
    Rectangle {
      id: settingsOverlay
      anchors.fill: parent
      z: 20
      visible: win.showSettings && win.reveal > 0.01
      opacity: win.reveal
      enabled: win.reveal > 0.5
      radius: 6
      color: Qt.rgba(win.cBg.r, win.cBg.g, win.cBg.b, 0.97)
      border.width: 1
      border.color: Qt.rgba(win.cMuted.r, win.cMuted.g, win.cMuted.b, 0.42)

      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        onClicked: win.showSettings = false
      }

      Flickable {
        id: settingsFlick
        anchors.fill: parent
        anchors.margins: 9
        contentWidth: width
        contentHeight: settingsCol.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
          id: settingsCol
          width: settingsFlick.width
          spacing: 5

          // header
          Item {
            width: parent.width
            height: 14

            Text {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              text: "EQUALISER SETTINGS"
              color: win.cAccent
              font.family: win.fontFamily
              font.pixelSize: win.fsLabel
              font.bold: true
              font.letterSpacing: 1.6
            }

            Text {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              text: "×"
              color: win.cFg
              font.family: win.fontFamily
              font.pixelSize: win.fs + 2
              MouseArea {
                anchors.fill: parent
                anchors.margins: -6
                cursorShape: Qt.PointingHandCursor
                onClicked: win.showSettings = false
              }
            }
          }

          Item {
            width: parent.width
            readonly property bool wide: settingsFlick.width >= 520
            height: wide
              ? Math.max(leftWide.height, rightWide.height)
              : leftNarrow.height + 5 + rightNarrow.height

            Row {
              id: wideRow
              visible: parent.wide
              width: parent.width
              spacing: 18

              EqOptsLeft { id: leftWide; width: (parent.width - 18) / 2 }
              EqOptsRight { id: rightWide; width: (parent.width - 18) / 2 }
            }

            Column {
              visible: !parent.wide
              width: parent.width
              spacing: 5

              EqOptsLeft { id: leftNarrow; width: parent.width }
              EqOptsRight { id: rightNarrow; width: parent.width }
            }
          }
        }
      }
    }
  }

  component EqOptsLeft: Column {
    spacing: 5

    // display mode
    Row {
      width: parent.width
      spacing: 6

      Text {
        width: 50
        anchors.verticalCenter: parent.verticalCenter
        text: "MODE"
        color: Qt.rgba(win.cFg.r, win.cFg.g, win.cFg.b, 0.5)
        font.family: win.fontFamily
        font.pixelSize: win.fsLabel
        font.bold: true
        font.letterSpacing: 1.2
      }

      Column {
        spacing: 4

        Row {
          spacing: 4
          Repeater {
            model: 4
            ModeChip {
              required property int index
              label: win.modeLabels[index]
              active: win.displayMode === index
              onClicked: win.displayMode = index
            }
          }
        }

        Row {
          spacing: 4
          Repeater {
            model: 3
            ModeChip {
              required property int index
              label: win.modeLabels[index + 4]
              active: win.displayMode === index + 4
              onClicked: win.displayMode = index + 4
            }
          }
        }
      }
    }

    // colour swatches (live theme palette)
    Row {
      width: parent.width
      spacing: 6

      Text {
        width: 50
        anchors.verticalCenter: parent.verticalCenter
        text: "COLOUR"
        color: Qt.rgba(win.cFg.r, win.cFg.g, win.cFg.b, 0.5)
        font.family: win.fontFamily
        font.pixelSize: win.fsLabel
        font.bold: true
        font.letterSpacing: 1.2
      }

      Row {
        spacing: 5
        anchors.verticalCenter: parent.verticalCenter

        Repeater {
          model: win.palette.length
          Rectangle {
            required property int index
            width: 15
            height: 15
            radius: 7.5
            color: win.palette[index]
            border.width: win.colorIndex === index ? 2 : 1
            border.color: win.colorIndex === index
              ? win.cFg
              : Qt.rgba(win.cMuted.r, win.cMuted.g, win.cMuted.b, 0.5)
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            MouseArea {
              anchors.fill: parent
              onClicked: win.colorIndex = index
            }
          }
        }
      }
    }
  }

  component EqOptsRight: Column {
    spacing: 4

    // input source
    Row {
      width: parent.width
      spacing: 6

      Text {
        width: 50
        anchors.verticalCenter: parent.verticalCenter
        text: "INPUT"
        color: Qt.rgba(win.cFg.r, win.cFg.g, win.cFg.b, 0.5)
        font.family: win.fontFamily
        font.pixelSize: win.fsLabel
        font.bold: true
        font.letterSpacing: 1.2
      }

      Row {
        spacing: 4

        ModeChip {
          label: "PLAYBACK"
          active: win.sourceMode === "playback"
          onClicked: win.sourceMode = "playback"
        }
        ModeChip {
          label: "MIC"
          active: win.sourceMode === "mic"
          onClicked: win.sourceMode = "mic"
        }
      }
    }

    // bar opacity
    Row {
      width: parent.width
      spacing: 6

      Text {
        width: 50
        anchors.verticalCenter: parent.verticalCenter
        text: "BARS"
        color: Qt.rgba(win.cFg.r, win.cFg.g, win.cFg.b, 0.5)
        font.family: win.fontFamily
        font.pixelSize: win.fsLabel
        font.bold: true
        font.letterSpacing: 1.2
      }

      SliderControl {
        width: Math.max(30, parent.width - 50 - 6 - 6 - 34)
        height: 20
        anchors.verticalCenter: parent.verticalCenter
        value: win.barOpacity
        onMoved: function(v) { win.barOpacity = v }
      }

      Text {
        width: 34
        anchors.verticalCenter: parent.verticalCenter
        horizontalAlignment: Text.AlignRight
        text: Math.round(win.barOpacity * 100) + "%"
        color: win.cFg
        font.family: win.fontFamily
        font.pixelSize: win.fsSmall
        font.bold: true
      }
    }

    // card opacity
    Row {
      width: parent.width
      spacing: 6

      Text {
        width: 50
        anchors.verticalCenter: parent.verticalCenter
        text: "CARD"
        color: Qt.rgba(win.cFg.r, win.cFg.g, win.cFg.b, 0.5)
        font.family: win.fontFamily
        font.pixelSize: win.fsLabel
        font.bold: true
        font.letterSpacing: 1.2
      }

      SliderControl {
        width: Math.max(30, parent.width - 50 - 6 - 6 - 34)
        height: 20
        anchors.verticalCenter: parent.verticalCenter
        value: win.bgOpacity
        onMoved: function(v) { win.bgOpacity = v }
      }

      Text {
        width: 34
        anchors.verticalCenter: parent.verticalCenter
        horizontalAlignment: Text.AlignRight
        text: Math.round(win.bgOpacity * 100) + "%"
        color: win.cFg
        font.family: win.fontFamily
        font.pixelSize: win.fsSmall
        font.bold: true
      }
    }
  }

  // ── inline components ─────────────────────────────────────────────────────
  component ChannelPane: Rectangle {
    id: pane
    property bool isLeft: true

    color: "transparent"
    clip: true

    Canvas {
      id: channelCanvas
      anchors.fill: parent
      onWidthChanged: requestPaint()
      onHeightChanged: requestPaint()
      onPaint: win.paintChannel(channelCanvas, pane.isLeft)
    }

    Connections {
      target: win
      function onLeftBarsChanged() { if (pane.isLeft) channelCanvas.requestPaint() }
      function onRightBarsChanged() { if (!pane.isLeft) channelCanvas.requestPaint() }
      function onPeakLeftChanged() { if (pane.isLeft) channelCanvas.requestPaint() }
      function onPeakRightChanged() { if (!pane.isLeft) channelCanvas.requestPaint() }
      function onDisplayModeChanged() { channelCanvas.requestPaint() }
      function onColorIndexChanged() { channelCanvas.requestPaint() }
      function onBarOpacityChanged() { channelCanvas.requestPaint() }
    }

    Connections {
      target: theme
      function onColBgChanged() { channelCanvas.requestPaint() }
      function onColFgChanged() { channelCanvas.requestPaint() }
      function onColAccentChanged() { channelCanvas.requestPaint() }
      function onColMutedChanged() { channelCanvas.requestPaint() }
      function onColGreenChanged() { channelCanvas.requestPaint() }
      function onColYellowChanged() { channelCanvas.requestPaint() }
      function onColOrangeChanged() { channelCanvas.requestPaint() }
      function onColPurpleChanged() { channelCanvas.requestPaint() }
      function onColRedChanged() { channelCanvas.requestPaint() }
      function onFontFamilyChanged() { channelCanvas.requestPaint() }
    }

    // L sits just left of the divider, right-aligned; R sits just right of
    // the divider, left-aligned.
    Text {
      visible: pane.isLeft
      anchors.right: parent.right
      anchors.rightMargin: 8
      y: 4
      text: "L"
      horizontalAlignment: Text.AlignRight
      color: win.cAccent
      font.family: win.fontFamily
      font.pixelSize: win.fsLabel
      font.bold: true
    }

    Text {
      visible: !pane.isLeft
      anchors.left: parent.left
      anchors.leftMargin: 8
      y: 4
      text: "R"
      horizontalAlignment: Text.AlignLeft
      color: win.cAccent
      font.family: win.fontFamily
      font.pixelSize: win.fsLabel
      font.bold: true
    }
  }

  component ModeChip: Rectangle {
    id: chip
    property string label: ""
    property bool active: false
    signal clicked()

    implicitWidth: chipText.implicitWidth + 16
    implicitHeight: 22
    radius: 4
    color: chip.active
      ? Qt.rgba(win.cAccent.r, win.cAccent.g, win.cAccent.b, 0.24)
      : Qt.rgba(win.cMuted.r, win.cMuted.g, win.cMuted.b, 0.12)
    border.width: 1
    border.color: chip.active
      ? Qt.rgba(win.cAccent.r, win.cAccent.g, win.cAccent.b, 0.60)
      : Qt.rgba(win.cMuted.r, win.cMuted.g, win.cMuted.b, 0.32)

    Text {
      id: chipText
      anchors.centerIn: parent
      text: chip.label
      color: chip.active ? win.cAccent : Qt.rgba(win.cFg.r, win.cFg.g, win.cFg.b, 0.72)
      font.family: win.fontFamily
      font.pixelSize: win.fsLabel
      font.bold: true
    }
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    MouseArea {
      anchors.fill: parent
      onClicked: chip.clicked()
    }
  }

  component SliderControl: Item {
    id: sc
    property real value: 0
    signal moved(real v)

    function setFromX(x) {
      var w = width - handle.width
      var p = w > 1 ? (x - handle.width / 2) / w : 0
      moved(Math.max(0, Math.min(1, p)))
    }

    Rectangle {
      id: track
      anchors.verticalCenter: parent.verticalCenter
      width: parent.width
      height: 4
      radius: 2
      color: Qt.rgba(win.cMuted.r, win.cMuted.g, win.cMuted.b, 0.28)
    }
    Rectangle {
      anchors.verticalCenter: parent.verticalCenter
      width: Math.max(0, (sc.width - handle.width) * sc.value + handle.width / 2)
      height: 4
      radius: 2
      color: Qt.rgba(win.barColor.r, win.barColor.g, win.barColor.b, 0.65)
    }
    Rectangle {
      id: handle
      x: (sc.width - width) * sc.value
      anchors.verticalCenter: parent.verticalCenter
      width: 12
      height: 14
      radius: 7
      color: win.barColor
    }
    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onPressed: function(mouse) { sc.setFromX(mouse.x) }
      onPositionChanged: function(mouse) { if (pressed) sc.setFromX(mouse.x) }
    }
  }
}
