import QtQuick
import QtQuick.Effects
import qs.Commons

// Retro teletext ident shown in the expanded pill when the sidebar owns the
// centered toggle strip. Text types out character-by-character behind a
// blinking block cursor, with a theme-accent phosphor bloom and brief
// RGB-split glitch ticks. Once the whole string has landed, a thin teletext
// frame is drawn around it (animated clockwise stroke).
Item {
  id: root

  property string version: ""
  property bool active: false
  property bool hovered: false
  property color phosphor: Commons.Color.accent
  property color glitchRed: Commons.Color.urgent
  property color glitchGreen: Commons.Color.warning
  property real cursorWidth: 6
  property real cursorGap: 2
  property real padX: 7
  property real padY: 3

  readonly property string fullText: "MU/TH/UR INTERFACE 801 " + (version !== "" ? version : "?")
  readonly property int totalChars: fullText.length
  property int typedChars: 0
  property bool cursorOn: true
  property bool glitching: false
  property real glitchOffsetX: 0
  property real ghostShiftRed: 0
  property real ghostShiftGreen: 0
  property real outlineProgress: 0
  property bool outlineStarted: false
  // Follows the island/bar font setting; compact retro badge in the pill.
  property font titleFont: Qt.font({
    family: Style.font.family,
    pixelSize: Style.font.caption,
    bold: false,
    letterSpacing: 1.0
  })

  TextMetrics {
    id: fullMetrics
    font: root.titleFont
    text: root.fullText
  }

  implicitWidth: Math.ceil(fullMetrics.advanceWidth) + root.cursorWidth + root.cursorGap + root.padX * 2
  implicitHeight: Math.ceil(fullMetrics.height) + root.padY * 2
  transformOrigin: Item.Center
  scale: root.hovered ? 1.035 : 1.0
  Behavior on scale { NumberAnimation { duration: Style.duration(130); easing.type: Easing.OutCubic } }

  readonly property string shownText: root.fullText.substring(0, root.typedChars)
  readonly property bool complete: root.typedChars >= root.totalChars

  function rgbaString(color, alpha) {
    return "rgba(" + Math.round(color.r * 255) + "," + Math.round(color.g * 255)
      + "," + Math.round(color.b * 255) + "," + alpha + ")"
  }

  function startSequence() {
    typedChars = 0
    outlineProgress = 0
    outlineStarted = false
    cursorOn = true
    glitching = false
    glitchOffsetX = 0
    ghostShiftRed = 0
    ghostShiftGreen = 0
    if (!active) return
    startDelay.restart()
    cursorTimer.restart()
    scheduleGlitch()
  }

  function stopSequence() {
    startDelay.stop()
    typeTimer.stop()
    cursorTimer.stop()
    glitchTimer.stop()
    glitchHold.stop()
    outlineDelay.stop()
    outlineAnim.stop()
  }

  function triggerGlitch() {
    if (!active) return
    glitchOffsetX = (Math.random() * 2 - 1) * 2.2
    ghostShiftRed = 1.4 + Math.random() * 1.8
    ghostShiftGreen = -(1.0 + Math.random() * 1.5)
    glitching = true
    glitchHold.interval = 38 + Math.floor(Math.random() * 58)
    glitchHold.restart()
  }

  function scheduleGlitch() {
    if (!active) return
    glitchTimer.interval = 340 + Math.floor(Math.random() * 950)
    glitchTimer.restart()
  }

  onActiveChanged: {
    if (active) startSequence()
    else stopSequence()
  }

  Component.onCompleted: if (active) startSequence()
  onOutlineProgressChanged: outline.requestPaint()
  onWidthChanged: outline.requestPaint()
  onHeightChanged: outline.requestPaint()
  onPhosphorChanged: outline.requestPaint()

  Timer {
    id: startDelay
    interval: 120
    repeat: false
    onTriggered: if (root.active) typeTimer.restart()
  }

  Timer {
    id: typeTimer
    interval: 42
    repeat: true
    onTriggered: {
      if (root.typedChars < root.totalChars) root.typedChars += 1
      if (root.typedChars >= root.totalChars) {
        typeTimer.stop()
        root.outlineStarted = false
        root.outlineProgress = 0
        root.triggerGlitch()
        outlineDelay.restart()
      }
    }
  }

  Timer {
    id: cursorTimer
    interval: 500
    repeat: true
    onTriggered: root.cursorOn = !root.cursorOn
  }

  Timer {
    id: glitchTimer
    repeat: true
    onTriggered: {
      root.triggerGlitch()
      root.scheduleGlitch()
    }
  }

  Timer {
    id: glitchHold
    repeat: false
    onTriggered: {
      root.glitching = false
      root.glitchOffsetX = 0
      root.ghostShiftRed = 0
      root.ghostShiftGreen = 0
    }
  }

  Timer {
    id: outlineDelay
    interval: 110
    repeat: false
    onTriggered: {
      if (!root.active) return
      root.outlineStarted = true
      root.outlineProgress = 0
      outlineAnim.restart()
    }
  }

  NumberAnimation {
    id: outlineAnim
    target: root
    property: "outlineProgress"
    from: 0
    to: 1
    duration: 430
    easing.type: Easing.OutCubic
  }

  // Blurred phosphor bloom behind the glyphs.
  Text {
    id: glowText
    x: root.padX
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: root.shownText
    color: root.phosphor
    font: root.titleFont
    opacity: root.glitching ? 0.95 : (root.hovered ? 0.86 : 0.68)
    layer.enabled: true
    layer.smooth: true
    layer.effect: MultiEffect {
      blurEnabled: true
      blur: 0.9
      blurMax: 14
      saturation: 0.25
    }
    Behavior on opacity { NumberAnimation { duration: 45 } }
  }

  // RGB-split ghosts flash briefly during glitch ticks.
  Text {
    x: root.padX + root.ghostShiftRed
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: root.shownText
    color: root.glitchRed
    font: root.titleFont
    opacity: root.glitching ? 0.5 : 0
    Behavior on opacity { NumberAnimation { duration: 40 } }
    Behavior on x { NumberAnimation { duration: 40; easing.type: Easing.OutQuad } }
  }

  Text {
    x: root.padX + root.ghostShiftGreen
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: root.shownText
    color: root.glitchGreen
    font: root.titleFont
    opacity: root.glitching ? 0.38 : 0
    Behavior on opacity { NumberAnimation { duration: 40 } }
    Behavior on x { NumberAnimation { duration: 40; easing.type: Easing.OutQuad } }
  }

  // Main teletext glyphs + blinking block cursor, nudged as one layer on glitch.
  Item {
    id: mainLayer
    x: root.glitchOffsetX
    width: root.width - root.padX * 2
    height: root.height
    Behavior on x { NumberAnimation { duration: 38; easing.type: Easing.OutQuad } }

    Text {
      id: mainText
      x: root.padX
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: root.shownText
      color: root.phosphor
      font: root.titleFont
      opacity: root.glitching ? 0.78 : 1
      renderType: Text.NativeRendering
      Behavior on opacity { NumberAnimation { duration: 35 } }
    }

    Rectangle {
      id: cursor
      x: root.padX + mainText.contentWidth + root.cursorGap
      anchors.verticalCenter: parent.verticalCenter
      width: root.cursorWidth
      height: Math.max(10, root.titleFont.pixelSize + 1)
      radius: 1
      color: root.phosphor
      opacity: root.cursorOn || root.typing ? 0.95 : 0
      Behavior on opacity { NumberAnimation { duration: 70 } }
    }
  }

  readonly property bool typing: active && typedChars < totalChars && startDelay.running === false

  // Teletext frame stroke drawn around the finished ident.
  Canvas {
    id: outline
    anchors.fill: parent
    visible: root.outlineProgress > 0
    onPaint: {
      var ctx = getContext("2d")
      ctx.clearRect(0, 0, width, height)
      var p = root.outlineProgress
      if (p <= 0) return
      var inset = 0.75
      var x0 = inset
      var y0 = inset
      var x1 = width - inset
      var y1 = height - inset
      var w = x1 - x0
      var h = y1 - y0
      var total = 2 * (w + h)
      var remaining = p * total

      function strokePath(lineWidth, alpha) {
        ctx.beginPath()
        ctx.lineWidth = lineWidth
        ctx.strokeStyle = root.rgbaString(root.phosphor, alpha)
        ctx.lineCap = "square"
        ctx.lineJoin = "miter"
        ctx.moveTo(x0, y0)
        var points = [
          [x1, y0],
          [x1, y1],
          [x0, y1],
          [x0, y0]
        ]
        var px = x0
        var py = y0
        var rem = remaining
        for (var i = 0; i < points.length && rem > 0; i++) {
          var nx = points[i][0]
          var ny = points[i][1]
          var segLen = Math.abs(nx - px) + Math.abs(ny - py)
          var f = segLen > 0 ? Math.min(1, rem / segLen) : 1
          ctx.lineTo(px + (nx - px) * f, py + (ny - py) * f)
          rem -= segLen
          px = nx
          py = ny
        }
        ctx.stroke()
      }

      // Soft outer bloom first, then a muted/darker 1.4px teletext rule.
      strokePath(4, 0.08)
      strokePath(1.4, 0.42)
    }
  }

  // Subtle CRT-style flicker once the frame has finished drawing.
  SequentialAnimation {
    id: outlineFlicker
    running: root.active && root.outlineProgress >= 1
    loops: Animation.Infinite
    NumberAnimation {
      target: outline
      property: "opacity"
      from: 1.0
      to: 0.78
      duration: 105
      easing.type: Easing.OutQuad
    }
    NumberAnimation {
      target: outline
      property: "opacity"
      from: 0.78
      to: 1.0
      duration: 145
      easing.type: Easing.InQuad
    }
    PauseAnimation { duration: 1200 }
    NumberAnimation {
      target: outline
      property: "opacity"
      from: 1.0
      to: 0.86
      duration: 700
      easing.type: Easing.InOutSine
    }
    NumberAnimation {
      target: outline
      property: "opacity"
      from: 0.86
      to: 1.0
      duration: 950
      easing.type: Easing.InOutSine
    }
    PauseAnimation { duration: 480 }
  }
}
