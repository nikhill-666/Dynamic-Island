import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Right-bar popout: hovering the right portal bar grows a compact media panel
// leftward from the screen edge, with concave cove fillets joining it to the
// bar. While media is playing, a half-exposed spinning vinyl disc (album art
// label over grooves) swells out of the panel's outer edge and keeps peeking
// from the sidebar after the panel collapses on mouse out; it retreats on
// pause/stop.
PanelWindow {
  id: root

  property bool active: true
  property string fontFamily: Style.font.family
  property bool glitchEffects: true
  property bool mediaIsMusic: true
  property bool mediaPlaying: false
  property bool mediaHasMedia: false
  property string mediaTitle: ""
  property string mediaArtist: ""
  property string mediaIdentity: ""
  property string mediaArtUrl: ""
  property real mediaPosition: 0
  property real mediaLength: 0
  property bool mediaCanNext: false
  property bool mediaCanPrevious: false
  property bool mediaCanToggle: false
  property var cavaBars: []
  property var cavaWaveBars: []

  signal controlRequested(string action)
  signal launchRequested()

  readonly property int hitWidth: 10
  readonly property int panelWidth: 268
  readonly property int panelHeight: 140
  readonly property int cornerRadius: 10
  readonly property int vinylRadius: Math.round(panelHeight / 2)
  readonly property int overshootMargin: 36
  // Clicking the vinyl extends a stereo cava panel leftward into the screen.
  readonly property bool cavaExtensionSupported: true
  readonly property int cavaPanelWidth: 600
  readonly property int cavaContentInset: 14
  readonly property int cavaContentRightInset: 28
  readonly property int cavaChannelGap: 14
  readonly property int cavaChannelBars: 32
  readonly property real cavaGlitchFloor: 0.10
  readonly property color bgColor: "#000000"
  readonly property color fg: Commons.Color.popups.text
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: Commons.Color.urgent
  readonly property color muted: Util.alpha(Commons.Color.popups.text, 0.52)

  readonly property string statusText: root.mediaPlaying ? "NOW PLAYING"
    : (root.mediaHasMedia ? "PAUSED" : "MEDIA")
  readonly property string displayTitle: {
    var t = String(root.mediaTitle || "").trim()
    if (t !== "") return t
    return root.mediaHasMedia ? "Untitled" : "Nothing playing"
  }
  readonly property string displayArtist: {
    var a = String(root.mediaArtist || "").trim()
    if (a !== "") return a
    if (root.mediaHasMedia) return String(root.mediaIdentity || "MEDIA")
    return "Start music or video"
  }
  readonly property string displayIdentity: String(root.mediaIdentity || "").trim().toUpperCase()
  readonly property real progress: {
    if (!(root.mediaLength > 0)) return 0
    return Math.max(0, Math.min(1, root.mediaPosition / root.mediaLength))
  }

  function formatTime(seconds) {
    var n = Number(seconds)
    if (!isFinite(n) || n < 0) return "0:00"
    var total = Math.floor(n)
    var h = Math.floor(total / 3600)
    var m = Math.floor((total % 3600) / 60)
    var s = total % 60
    if (h > 0) return h + ":" + (m < 10 ? "0" : "") + m + ":" + (s < 10 ? "0" : "") + s
    return m + ":" + (s < 10 ? "0" : "") + s
  }

  readonly property real elapsedValue: {
    var p = Number(root.mediaPosition)
    if (!isFinite(p) || p < 0) return 0
    return root.mediaLength > 0 ? Math.min(p, root.mediaLength) : p
  }
  readonly property string elapsedText: root.formatTime(root.elapsedValue)
  readonly property string remainingText: root.mediaLength > 0
    ? "-" + root.formatTime(Math.max(0, root.mediaLength - root.elapsedValue))
    : "—"
  readonly property string totalText: root.mediaLength > 0
    ? root.formatTime(root.mediaLength) : "—"

  property bool panelOpen: false
  property bool pinned: false
  property real reveal: 0
  property bool vinylOpen: false
  property real vinylReveal: 0
  property real spinAngle: 0
  property bool cavaPanelOpen: false
  property real cavaReveal: 0
  property bool cavaPersistentGlitch: false
  property real cavaGlitchTarget: 0.10
  property real cavaGlitchEnergy: 0.10
  property string cavaVisualization: "bars"

  anchors.top: true
  anchors.bottom: true
  anchors.right: true
  implicitWidth: root.hitWidth + root.panelWidth + root.vinylRadius
    + root.overshootMargin + (root.cavaExtensionSupported ? root.cavaPanelWidth : 0)
  color: "transparent"
  visible: root.active
  exclusionMode: ExclusionMode.Ignore
  exclusiveZone: 0
  WlrLayershell.namespace: "nik.bottom-bar.right-popout"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

  mask: Region {
    Region {
      x: root.width - root.hitWidth
      y: root.height / 3
      width: root.hitWidth
      height: root.height / 3
    }
    Region {
      x: root.panelOpen
        ? card.x - (root.vinylReveal > 0.001
          ? root.vinylRadius * Math.max(0, root.vinylReveal) + 2 : 0)
        : 0
      y: root.panelOpen ? card.y - 4 : 0
      width: root.panelOpen
        ? root.width - card.x + (root.vinylReveal > 0.001
          ? root.vinylRadius * Math.max(0, root.vinylReveal) + 2 : 0)
        : 0
      height: root.panelOpen ? card.height + 8 : 0
    }
    Region {
      x: root.cavaReveal > 0.001 ? cavaPanel.x - 4 : 0
      y: root.cavaReveal > 0.001 ? cavaPanel.y - 4 : 0
      width: root.cavaReveal > 0.001 ? cavaPanel.width + 8 : 0
      height: root.cavaReveal > 0.001 ? cavaPanel.height + 8 : 0
    }
  }

  function rgbaString(color, alpha) {
    return "rgba(" + Math.round(color.r * 255) + "," + Math.round(color.g * 255)
      + "," + Math.round(color.b * 255) + "," + alpha + ")"
  }

  NumberAnimation {
    id: panelRevealAnim
    target: root
    property: "reveal"
    duration: 360
    easing.type: Easing.OutBack
    easing.overshoot: 1.7
  }

  function animateReveal(opening) {
    panelRevealAnim.stop()
    var fromValue = root.reveal
    panelRevealAnim.from = fromValue
    panelRevealAnim.to = opening ? 1 : 0
    if (opening && fromValue >= 0.98) {
      panelRevealAnim.duration = 220
      panelRevealAnim.easing.type = Easing.OutCubic
    } else if (opening) {
      panelRevealAnim.duration = 360
      panelRevealAnim.easing.type = Easing.OutBack
      panelRevealAnim.easing.overshoot = 1.7
    } else {
      panelRevealAnim.duration = 300
      panelRevealAnim.easing.type = Easing.InBack
      panelRevealAnim.easing.overshoot = 1.6
    }
    panelRevealAnim.start()
  }

  NumberAnimation {
    id: vinylAnim
    target: root
    property: "vinylReveal"
    duration: 360
    easing.type: Easing.OutBack
    easing.overshoot: 1.7
  }

  NumberAnimation {
    id: cavaRevealAnim
    target: root
    property: "cavaReveal"
    duration: 360
    easing.type: Easing.OutBack
    easing.overshoot: 1.7
  }

  function animateCavaPanel(opening) {
    cavaRevealAnim.stop()
    var fromValue = root.cavaReveal
    cavaRevealAnim.from = fromValue
    cavaRevealAnim.to = opening ? 1 : 0
    if (opening && fromValue >= 0.98) {
      cavaRevealAnim.duration = 220
      cavaRevealAnim.easing.type = Easing.OutCubic
    } else if (opening) {
      cavaRevealAnim.duration = 360
      cavaRevealAnim.easing.type = Easing.OutBack
      cavaRevealAnim.easing.overshoot = 1.7
    } else {
      cavaRevealAnim.duration = 300
      cavaRevealAnim.easing.type = Easing.InBack
      cavaRevealAnim.easing.overshoot = 1.6
    }
    cavaRevealAnim.start()
  }

  function toggleCavaPanel() {
    if (!root.cavaExtensionSupported || !root.panelOpen
        || !root.mediaPlaying || !root.mediaIsMusic) return
    root.cavaPanelOpen = !root.cavaPanelOpen
  }

  function cycleCavaVisualization() {
    root.cavaVisualization = root.cavaVisualization === "bars"
      ? "waveform" : "bars"
  }

  function updateCavaGlitchEnergy() {
    var bars = (root.cavaVisualization === "waveform"
      && root.cavaWaveBars && root.cavaWaveBars.length > 0)
      ? root.cavaWaveBars : (root.cavaBars || [])
    var sum = 0
    var count = 0
    for (var i = 0; i < bars.length; i++) {
      var v = Number(bars[i])
      if (!isFinite(v)) continue
      v = Math.max(0, Math.min(100, v)) / 100
      sum += v * v
      count++
    }
    var rms = count > 0 ? Math.sqrt(sum / count) : 0
    var target = root.cavaGlitchFloor
      + (1 - root.cavaGlitchFloor) * Math.pow(Math.min(1, rms * 1.25), 0.75)
    root.cavaGlitchTarget = target
    var k = target >= root.cavaGlitchEnergy ? 0.35 : 0.08
    root.cavaGlitchEnergy += (target - root.cavaGlitchEnergy) * k
  }

  function syncVinyl() {
    // The vinyl stays peeking from the sidebar while music plays, even after
    // the track/controls card has collapsed on mouse out. Video streams keep
    // the media card available but never grow the music-oriented vinyl disc.
    var shouldOpen = root.active && root.mediaPlaying && root.mediaIsMusic
    if (shouldOpen === root.vinylOpen) return
    root.vinylOpen = shouldOpen
    vinylAnim.stop()
    vinylAnim.from = root.vinylReveal
    vinylAnim.to = shouldOpen ? 1 : 0
    if (shouldOpen) {
      vinylAnim.duration = 360
      vinylAnim.easing.type = Easing.OutBack
      vinylAnim.easing.overshoot = 1.7
    } else {
      vinylAnim.duration = 300
      vinylAnim.easing.type = Easing.InBack
      vinylAnim.easing.overshoot = 1.6
    }
    vinylAnim.start()
  }

  onPanelOpenChanged: {
    animateReveal(root.panelOpen)
    syncVinyl()
    if (root.panelOpen) closeTimer.stop()
    else root.cavaPanelOpen = false
  }

  onCavaPanelOpenChanged: {
    if (root.cavaPanelOpen && (!root.panelOpen || !root.mediaPlaying
        || !root.mediaIsMusic || !root.cavaExtensionSupported)) {
      root.cavaPanelOpen = false
      return
    }
    if (!root.cavaPanelOpen) {
      root.cavaGlitchTarget = root.cavaGlitchFloor
      root.cavaGlitchEnergy = root.cavaGlitchFloor
    }
    animateCavaPanel(root.cavaPanelOpen)
  }

  onMediaPlayingChanged: {
    root.syncVinyl()
    if (!root.mediaPlaying) root.cavaPanelOpen = false
  }
  onMediaIsMusicChanged: {
    root.syncVinyl()
    if (!root.mediaIsMusic) root.cavaPanelOpen = false
  }

  onActiveChanged: {
    if (!root.active) {
      root.panelOpen = false
      root.pinned = false
      root.reveal = 0
      root.vinylOpen = false
      root.vinylReveal = 0
      root.cavaPanelOpen = false
      root.cavaReveal = 0
      panelRevealAnim.stop()
      vinylAnim.stop()
      cavaRevealAnim.stop()
      openTimer.stop()
      closeTimer.stop()
    } else {
      root.syncVinyl()
    }
  }

  HoverHandler {
    id: windowHover
    onHoveredChanged: {
      if (hovered) {
        closeTimer.stop()
        openTimer.restart()
      } else {
        openTimer.stop()
        root.scheduleClose()
      }
    }
  }

  function scheduleClose() {
    if (root.panelOpen && !root.pinned) closeTimer.restart()
  }

  function togglePin() {
    root.pinned = !root.pinned
    if (!root.pinned && !windowHover.hovered && !barHot.containsMouse
        && !cardHover.hovered) closeTimer.restart()
  }

  Timer {
    id: openTimer
    interval: 110
    repeat: false
    onTriggered: {
      if (windowHover.hovered || barHot.containsMouse) {
        root.panelOpen = true
      }
    }
  }

  Timer {
    id: closeTimer
    interval: 160
    repeat: false
    onTriggered: {
      if (root.pinned) return
      if (!windowHover.hovered && !barHot.containsMouse && !cardHover.hovered) {
        root.panelOpen = false
      }
    }
  }

  // 16ms tick keeps the vinyl rotation smooth (about 8s per revolution).
  Timer {
    interval: 16
    repeat: true
    running: root.active && root.mediaPlaying && root.vinylReveal > 0.001
    onTriggered: root.spinAngle = (root.spinAngle + 0.72) % 360
  }

  // Invisible hover strip matching the right portal bar.
  MouseArea {
    id: barHot
    x: root.width - root.hitWidth
    y: root.height / 3
    width: root.hitWidth
    height: root.height / 3
    hoverEnabled: true
    acceptedButtons: Qt.NoButton
    onEntered: {
      closeTimer.stop()
      openTimer.restart()
    }
    onExited: root.scheduleClose()
  }

  component ControlButton: Item {
    id: btn

    property string glyph: ""
    property bool primary: false
    property bool available: true
    signal clicked()

    width: primary ? 36 : 30
    height: primary ? 36 : 30
    opacity: available ? 1.0 : 0.38

    readonly property bool hover: btnArea.containsMouse

    Rectangle {
      id: face
      anchors.fill: parent
      radius: width / 2
      color: btn.primary
        ? (btn.available ? root.accent : Util.alpha(root.fg, 0.14))
        : (btn.hover
          ? Util.alpha(root.fg, 0.13)
          : Util.alpha(root.fg, 0.05))
      border.width: btn.primary ? 0 : 1
      border.color: btn.hover
        ? Util.alpha(root.fg, 0.22)
        : Util.alpha(root.fg, 0.10)
      scale: btnArea.pressed ? 0.94 : (btn.hover && btn.available ? 1.06 : 1.0)

      Behavior on scale {
        NumberAnimation {
          duration: Style.duration(130)
          easing.type: Easing.Bezier
          easing.bezierCurve: Style.easeOut
        }
      }
      Behavior on color { ColorAnimation { duration: Style.duration(120) } }

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: btn.glyph
        color: btn.primary ? Commons.Color.background : root.fg
        font.family: root.fontFamily
        font.pixelSize: btn.primary ? Style.font.title : Style.font.body
      }
    }

    MouseArea {
      id: btnArea
      anchors.fill: parent
      hoverEnabled: true
      enabled: btn.available
      cursorShape: btn.available ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: btn.clicked()
    }
  }

  // ---- spinning vinyl disc (right half tucked behind the media panel) ----
  Item {
    id: vinyl
    x: card.x - root.vinylRadius
    y: card.y + (card.height - height) / 2
    width: root.vinylRadius * 2
    height: width
    z: 1
    visible: root.vinylReveal > 0.001
    opacity: Math.max(0, Math.min(1, root.vinylReveal * 1.5))
    scale: Math.max(0, root.vinylReveal)
    rotation: root.spinAngle
    transformOrigin: Item.Center

    Rectangle {
      anchors.fill: parent
      radius: width / 2
      color: "#070707"
    }

    Canvas {
      id: grooves
      anchors.fill: parent
      onWidthChanged: requestPaint()
      onHeightChanged: requestPaint()
      onPaint: {
        var ctx = getContext("2d")
        var w = width
        var h = height
        ctx.clearRect(0, 0, w, h)
        var cx = w / 2
        var cy = h / 2
        var r = Math.min(w, h) / 2 - 1.5
        if (r <= 0) return
        for (var i = 0; i < 9; i++) {
          var rr = r * (0.38 + i * 0.072)
          ctx.beginPath()
          ctx.arc(cx, cy, rr, 0, Math.PI * 2)
          ctx.lineWidth = i % 2 === 0 ? 1.0 : 0.7
          ctx.strokeStyle = root.rgbaString(root.fg, 0.10 - i * 0.006)
          ctx.stroke()
        }
        ctx.beginPath()
        ctx.arc(cx, cy, r * 0.97, 0, Math.PI * 2)
        ctx.lineWidth = 1
        ctx.strokeStyle = root.rgbaString(root.accent, 0.20)
        ctx.stroke()
      }
    }

    Rectangle {
      anchors.fill: parent
      radius: width / 2
      color: "transparent"
      border.width: 1
      border.color: Util.alpha(root.fg, 0.20)
    }

    // Small highlight speck so the spin reads even on dark album labels.
    Rectangle {
      x: parent.width * 0.16
      y: parent.height * 0.25
      width: 4
      height: 4
      radius: 2
      color: Util.alpha(root.fg, 0.42)
    }

    // Album art centre label.
    Rectangle {
      id: label
      anchors.centerIn: parent
      width: Math.round(parent.width * 0.52)
      height: width
      radius: width / 2
      clip: true
      color: "transparent"
      border.width: 1
      border.color: Util.alpha(root.accent, 0.45)

      Item {
        id: labelContent
        anchors.fill: parent
        anchors.margins: 1
        layer.enabled: true
        layer.smooth: true
        layer.effect: MultiEffect {
          maskEnabled: true
          maskSource: labelMask
          maskThresholdMin: 0.5
          maskSpreadAtMin: 1.0
        }

        Rectangle {
          anchors.fill: parent
          gradient: Gradient {
            GradientStop { position: 0.0; color: Util.alpha(root.accent, 0.34) }
            GradientStop { position: 1.0; color: Util.alpha(root.fg, 0.06) }
          }
        }

        Text {
          anchors.centerIn: parent
          visible: artImage.status !== Image.Ready
          textFormat: Text.PlainText
          text: "󰝚"
          color: Util.alpha(root.fg, 0.72)
          font.family: root.fontFamily
          font.pixelSize: Style.font.title
        }

        SizedImage {
          id: artImage
          anchors.fill: parent
          crop: true
          cache: false
          asynchronous: true
          url: root.active && root.mediaArtUrl !== "" ? root.mediaArtUrl : ""
          visible: status === Image.Ready
        }
      }

      Rectangle {
        id: labelMask
        anchors.fill: parent
        visible: false
        layer.enabled: true
        radius: width / 2
        color: "black"
      }
    }

    MouseArea {
      id: vinylClick
      anchors.fill: parent
      hoverEnabled: true
      enabled: root.panelOpen && root.cavaExtensionSupported
        && root.mediaPlaying && root.mediaIsMusic
      cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: root.toggleCavaPanel()
    }
  }

  // Connected stereo cava extension: grows leftward from behind the vinyl when
  // the disc is clicked, over a faint channel grid (32 left + 32 right bars).
  Rectangle {
    id: cavaPanel

    readonly property real flex: Math.min(1.08, Math.max(0, root.cavaReveal))
    x: card.x - width
    anchors.verticalCenter: parent.verticalCenter
    width: root.cavaPanelWidth * Math.max(0, root.cavaReveal)
    height: root.panelHeight * (0.88 + 0.12 * flex)
    radius: root.cornerRadius
    color: root.bgColor
    opacity: root.cavaReveal > 0.001 ? 1 : 0
    visible: root.cavaReveal > 0.001
    clip: true
    z: 0

    GlitchFrame {
      id: cavaGlitch
      x: cavaPanel.width - root.cavaContentRightInset - width
      width: Math.max(1, root.cavaPanelWidth - root.cavaContentInset
        - root.cavaContentRightInset)
      height: Math.max(1, parent.height - 20)
      anchors.verticalCenter: parent.verticalCenter
      enabled: root.glitchEffects
      active: root.cavaReveal > 0.001
      continuous: root.cavaPersistentGlitch
      continuousEnergy: root.cavaGlitchEnergy
      opacity: Math.max(0, Math.min(1, root.cavaReveal * 1.3 - 0.12))
      scale: 0.93 + 0.07 * Math.min(1.08, Math.max(0, root.cavaReveal))
      transformOrigin: Item.Center

      Item {
        anchors.fill: parent

        Item {
          id: cavaPlot
          anchors.fill: parent

          Canvas {
            id: cavaGrid
            anchors.fill: parent
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onVisibleChanged: if (visible) requestPaint()
            onPaint: {
              var ctx = getContext("2d")
              var w = width
              var h = height
              ctx.clearRect(0, 0, w, h)
              if (w <= 0 || h <= 0) return
              var half = root.cavaChannelBars
              var gap = root.cavaChannelGap
              var channelW = Math.max(1, (w - gap) / 2)
              var slot = channelW / half
              ctx.lineWidth = 1
              for (var r = 0; r <= 4; r++) {
                var y = Math.round(h * r / 4) + 0.5
                ctx.strokeStyle = root.rgbaString(root.fg,
                  r === 4 ? 0.14 : 0.065)
                ctx.beginPath()
                ctx.moveTo(0, y)
                ctx.lineTo(w, y)
                ctx.stroke()
              }
              ctx.strokeStyle = root.rgbaString(root.fg, 0.055)
              for (var side = 0; side < 2; side++) {
                var x0 = side === 0 ? 0 : channelW + gap
                for (var i = 0; i <= half; i++) {
                  var x = Math.round(x0 + i * slot) + 0.5
                  ctx.beginPath()
                  ctx.moveTo(x, 0)
                  ctx.lineTo(x, h)
                  ctx.stroke()
                }
              }
              var midX = Math.round(channelW + gap / 2) + 0.5
              ctx.strokeStyle = root.rgbaString(root.accent, 0.22)
              ctx.beginPath()
              ctx.moveTo(midX, 0)
              ctx.lineTo(midX, h)
              ctx.stroke()
            }
          }

          Canvas {
            id: cavaCanvas
            anchors.fill: parent
            visible: root.cavaVisualization === "bars"
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onVisibleChanged: if (visible) requestPaint()
            onPaint: {
              var ctx = getContext("2d")
              var w = width
              var h = height
              ctx.clearRect(0, 0, w, h)
              if (w <= 0 || h <= 0) return
              var half = root.cavaChannelBars
              var gap = root.cavaChannelGap
              var channelW = Math.max(1, (w - gap) / 2)
              var slot = channelW / half
              var barGap = Math.min(3, Math.max(1, slot * 0.32))
              var barW = Math.max(1, slot - barGap)
              var drawW = Math.max(1, Math.round(barW))
              function drawChannel(offset, x0) {
                for (var i = 0; i < half; i++) {
                  var level = Math.max(0, Math.min(100,
                    Number(root.cavaBars[offset + i] || 0)))
                  var x = Math.round(x0 + i * slot + (slot - barW) / 2)
                  if (level <= 0) {
                    ctx.fillStyle = root.rgbaString(root.accent, 0.28)
                    ctx.fillRect(x, h - 0.5, drawW, 0.5)
                    continue
                  }
                  var barH = Math.max(1, h * level / 100)
                  ctx.fillStyle = root.rgbaString(root.accent,
                    0.55 + 0.45 * level / 100)
                  ctx.fillRect(x, Math.round(h - barH), drawW,
                    Math.ceil(barH))
                }
              }
              drawChannel(0, 0)
              drawChannel(half, channelW + gap)
            }
          }

          // Waveform mode: one composite oscilloscope trace per stereo
          // channel, built from the 32 spectrum bins and overlaid across the
          // full panel. The raw cava spectrum is frequency data, so each bin
          // drives a sine component at its own spatial frequency; the sum
          // gives a smooth waveform that still reacts to the music.
          Canvas {
            id: cavaWaveCanvas
            anchors.fill: parent
            visible: root.cavaVisualization === "waveform"
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onVisibleChanged: if (visible) requestPaint()
            onPaint: {
              var ctx = getContext("2d")
              var w = width
              var h = height
              ctx.clearRect(0, 0, w, h)
              if (w <= 0 || h <= 0) return
              var half = root.cavaChannelBars
              var waveBars = (root.cavaWaveBars && root.cavaWaveBars.length > 0)
                ? root.cavaWaveBars : (root.cavaBars || [])
              var midY = h / 2
              var maxAmp = h * 0.46
              var step = 2
              var count = Math.max(2, Math.ceil(w / step) + 1)

              function drawTrace(offset, color, alpha, lineWidth) {
                var amps = []
                var sumSq = 0
                for (var i = 0; i < half; i++) {
                  var level = Math.max(0, Math.min(100,
                    Number(waveBars[offset + i] || 0))) / 100
                  sumSq += level * level
                  amps.push(Math.pow(level, 1.1))
                }
                var rms = Math.sqrt(sumSq / half)
                var amp = Math.min(1, Math.pow(rms * 4.2, 0.35) * 1.18)
                ctx.beginPath()
                if (rms < 0.001 || amp < 0.015) {
                  ctx.moveTo(0, midY)
                  ctx.lineTo(w, midY)
                } else {
                  var vals = []
                  var peakAbs = 0
                  for (var s = 0; s < count; s++) {
                    var x = Math.min(w, s * step)
                    var t = x / w
                    var sum = 0
                    for (var j = 0; j < half; j++) {
                      if (amps[j] < 0.002) continue
                      var cycles = 1 + j
                      var p = 2 * Math.PI * cycles * t
                        + j * 1.73 + j * j * 0.07
                      sum += amps[j] * Math.sin(p)
                    }
                    vals.push(sum)
                    if (Math.abs(sum) > peakAbs) peakAbs = Math.abs(sum)
                  }
                  // Normalise each stereo trace to its own peak so loud
                  // transients fill the panel height; loudness still scales
                  // the peak via amp.
                  var scale = peakAbs > 1e-7 ? (amp * maxAmp) / peakAbs : 0
                  for (var k = 0; k < count; k++) {
                    var px = Math.min(w, k * step)
                    var py = midY - vals[k] * scale
                    if (k === 0) ctx.moveTo(px, py)
                    else ctx.lineTo(px, py)
                  }
                }
                ctx.lineJoin = "round"
                ctx.lineCap = "round"
                ctx.strokeStyle = root.rgbaString(color, alpha * 0.16)
                ctx.lineWidth = lineWidth + 4
                ctx.stroke()
                ctx.strokeStyle = root.rgbaString(color, alpha)
                ctx.lineWidth = lineWidth
                ctx.stroke()
              }

              drawTrace(half, root.fg, 0.45, 1.25)
              drawTrace(0, root.accent, 0.95, 1.7)
            }
          }
        }
      }

      // Click anywhere in the extended cava panel to switch visualisation.
      MouseArea {
        id: cavaClickArea
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        cursorShape: Qt.PointingHandCursor
        onClicked: root.cycleCavaVisualization()
      }
    }

    // Soft shadow on the right edge of the Cava output, as if the vinyl disc
    // tucked just in front of it is casting shade across the bars.
    Rectangle {
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      width: 168
      z: 1
      gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0.0; color: "transparent" }
        GradientStop { position: 0.5; color: Qt.rgba(0, 0, 0, 0.26) }
        GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.72) }
      }
    }
  }

  onCavaBarsChanged: {
    if (cavaCanvas.visible) cavaCanvas.requestPaint()
    if (cavaWaveCanvas.visible
        && !(root.cavaWaveBars && root.cavaWaveBars.length > 0))
      cavaWaveCanvas.requestPaint()
    root.updateCavaGlitchEnergy()
  }

  onCavaWaveBarsChanged: {
    if (cavaWaveCanvas.visible) cavaWaveCanvas.requestPaint()
    root.updateCavaGlitchEnergy()
  }

  onCavaVisualizationChanged: {
    if (cavaCanvas.visible) cavaCanvas.requestPaint()
    if (cavaWaveCanvas.visible) cavaWaveCanvas.requestPaint()
  }

  // Opaque right bar column above the vinyl so the exposed disc reads as a
  // clean half-circle peeking out of the sidebar when the panel is collapsed.
  Rectangle {
    x: root.width - root.hitWidth
    y: 0
    width: root.hitWidth
    height: parent.height
    color: root.bgColor
    z: 2
  }

  // ---- media panel card, flush with the right bar ----
  Rectangle {
    id: card

    readonly property real flex: Math.min(1.08, Math.max(0, root.reveal))
    x: root.width - width
    anchors.verticalCenter: parent.verticalCenter
    width: root.hitWidth + root.panelWidth * Math.max(0, root.reveal)
    height: root.panelHeight * (0.88 + 0.12 * flex)
    radius: root.cornerRadius
    color: root.bgColor
    opacity: root.reveal > 0.001 ? 1 : 0
    visible: root.panelOpen || root.reveal > 0.001
    clip: true
    z: 3

    HoverHandler {
      id: cardHover
    }

    GlitchFrame {
      id: panelGlitch
      x: 12
      width: root.panelWidth - 24
      height: contentColumn.implicitHeight
      anchors.verticalCenter: parent.verticalCenter
      enabled: root.glitchEffects
      active: root.reveal > 0.001
      opacity: Math.max(0, Math.min(1, root.reveal * 1.3 - 0.12))
      scale: 0.93 + 0.07 * Math.min(1.08, Math.max(0, root.reveal))
      transformOrigin: Item.Center

      Column {
        id: contentColumn
        width: parent.width
        spacing: 4

        Item {
          width: parent.width
          height: 18

          Text {
            id: statusCaption
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.statusText
            color: root.mediaPlaying ? root.accent : root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 1.0
            font.bold: root.mediaPlaying
          }

          Rectangle {
            id: pinButton
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 18
            height: 18
            radius: 9
            color: root.pinned
              ? Util.alpha(root.accent, 0.16)
              : (pinArea.containsMouse ? Util.alpha(root.fg, 0.10) : "transparent")
            border.width: 1
            border.color: root.pinned
              ? Util.alpha(root.accent, 0.45)
              : (pinArea.containsMouse ? Util.alpha(root.fg, 0.22) : Util.alpha(root.fg, 0.10))

            Behavior on color { ColorAnimation { duration: Style.duration(120) } }
            Behavior on border.color { ColorAnimation { duration: Style.duration(120) } }

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "󰐃"
              color: root.pinned
                ? root.accent
                : (pinArea.containsMouse ? root.fg : root.muted)
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            MouseArea {
              id: pinArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.togglePin()
            }
          }

          Rectangle {
            id: openAppButton
            visible: root.mediaHasMedia
            anchors.right: pinButton.left
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            height: 17
            width: Math.min(openAppText.implicitWidth + 14,
              Math.max(44, parent.width - statusCaption.implicitWidth - pinButton.width - 24))
            radius: 8
            color: openAppArea.containsMouse
              ? Util.alpha(root.accent, 0.16)
              : Util.alpha(root.fg, 0.05)
            border.width: 1
            border.color: openAppArea.containsMouse
              ? Util.alpha(root.accent, 0.42)
              : Util.alpha(root.fg, 0.10)

            Behavior on color { ColorAnimation { duration: Style.duration(120) } }
            Behavior on border.color { ColorAnimation { duration: Style.duration(120) } }

            Text {
              id: openAppText
              anchors.fill: parent
              anchors.leftMargin: 7
              anchors.rightMargin: 7
              verticalAlignment: Text.AlignVCenter
              horizontalAlignment: Text.AlignHCenter
              textFormat: Text.PlainText
              text: (root.displayIdentity !== "" ? root.displayIdentity : "OPEN") + " ↗"
              color: openAppArea.containsMouse
                ? root.accent
                : Util.alpha(root.fg, 0.55)
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 0.4
              elide: Text.ElideRight
            }

            MouseArea {
              id: openAppArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.launchRequested()
            }
          }
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: root.displayTitle
          color: root.mediaHasMedia ? root.fg : root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.subtitle
          font.bold: true
          elide: Text.ElideRight
          maximumLineCount: 1
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: root.displayArtist
          color: Util.alpha(root.fg, 0.72)
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          elide: Text.ElideRight
          maximumLineCount: 1
        }

        Rectangle {
          width: parent.width
          height: 3
          radius: 1.5
          color: Util.alpha(root.fg, 0.14)

          Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: parent.width * root.progress
            radius: parent.radius
            color: root.mediaPlaying ? root.accent : Util.alpha(root.fg, 0.45)
            Behavior on width {
              NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
            }
          }
        }

        Item {
          id: timeRow
          width: parent.width
          height: 12
          readonly property real columnWidth: Math.max(0, (width - 10) / 2)

          Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: parent.columnWidth
            textFormat: Text.PlainText
            text: "ELAPSED " + root.elapsedText
            color: Util.alpha(root.fg, 0.58)
            font.family: root.fontFamily
            font.pixelSize: Math.max(8, Style.font.caption - 1)
            font.letterSpacing: 0.25
            elide: Text.ElideRight
            maximumLineCount: 1
            wrapMode: Text.NoWrap
          }

          Text {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: parent.columnWidth
            textFormat: Text.PlainText
            text: "REMAIN " + root.remainingText
            color: Util.alpha(root.fg, 0.58)
            font.family: root.fontFamily
            font.pixelSize: Math.max(8, Style.font.caption - 1)
            font.letterSpacing: 0.25
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideRight
            maximumLineCount: 1
            wrapMode: Text.NoWrap
          }
        }

        Item {
          width: parent.width
          height: 38

          Row {
            anchors.centerIn: parent
            spacing: 12

            ControlButton {
              glyph: "󰒮"
              available: root.mediaHasMedia && root.mediaCanPrevious
              onClicked: root.controlRequested("previous")
            }

            ControlButton {
              glyph: root.mediaPlaying ? "󰏤" : "󰐊"
              primary: true
              available: root.mediaHasMedia && root.mediaCanToggle
              onClicked: root.controlRequested("toggle")
            }

            ControlButton {
              glyph: "󰒭"
              available: root.mediaHasMedia && root.mediaCanNext
              onClicked: root.controlRequested("next")
            }
          }
        }
      }
    }

    // Bottom-left glitch toggle: sustained glitch while the cava panel is open;
    // off by default, where expansion is just the usual one-shot burst.
    Rectangle {
      id: glitchToggleButton
      anchors.left: parent.left
      anchors.leftMargin: 12
      anchors.bottom: parent.bottom
      anchors.bottomMargin: 8
      width: 18
      height: 18
      radius: 9
      z: 5
      opacity: Math.max(0, Math.min(1, root.reveal * 1.3 - 0.12))
      color: root.cavaPersistentGlitch
        ? Util.alpha(root.accent, 0.18)
        : (glitchToggleArea.containsMouse ? Util.alpha(root.fg, 0.10)
          : Util.alpha(root.fg, 0.04))
      border.width: 1
      border.color: root.cavaPersistentGlitch
        ? Util.alpha(root.accent, 0.55)
        : (glitchToggleArea.containsMouse ? Util.alpha(root.fg, 0.22)
          : Util.alpha(root.fg, 0.10))

      Behavior on color { ColorAnimation { duration: Style.duration(120) } }
      Behavior on border.color { ColorAnimation { duration: Style.duration(120) } }

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: "\u{F0E7}"
        color: root.cavaPersistentGlitch
          ? root.accent
          : (glitchToggleArea.containsMouse ? root.fg : root.muted)
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }

      MouseArea {
        id: glitchToggleArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.cavaPersistentGlitch = !root.cavaPersistentGlitch
      }
    }
  }

  // Concave cove fillets where the panel's top/bottom edges meet the right bar.
  Canvas {
    id: topFillet
    x: root.width - root.hitWidth - width
    y: card.y - root.cornerRadius
    width: Math.max(0, Math.min(root.cornerRadius + 1,
      root.panelWidth * Math.max(0, root.reveal)))
    height: root.cornerRadius + 2
    z: 4
    visible: root.reveal > 0.001
    onWidthChanged: requestPaint()
    onPaint: {
      var ctx = getContext("2d")
      var R = root.cornerRadius
      ctx.clearRect(0, 0, width, height)
      if (width <= 0) return
      ctx.save()
      ctx.translate(width, 0)
      ctx.scale(-1, 1)
      ctx.fillStyle = root.bgColor
      ctx.beginPath()
      ctx.moveTo(0, 0)
      ctx.lineTo(0, R + 2)
      ctx.lineTo(R, R + 2)
      ctx.lineTo(R, R)
      ctx.arc(R, 0, R, Math.PI / 2, Math.PI, false)
      ctx.closePath()
      ctx.fill()
      ctx.restore()
    }
  }

  Canvas {
    id: bottomFillet
    x: root.width - root.hitWidth - width
    y: card.y + card.height - 2
    width: Math.max(0, Math.min(root.cornerRadius + 1,
      root.panelWidth * Math.max(0, root.reveal)))
    height: root.cornerRadius + 2
    z: 4
    visible: root.reveal > 0.001
    onWidthChanged: requestPaint()
    onPaint: {
      var ctx = getContext("2d")
      var R = root.cornerRadius
      ctx.clearRect(0, 0, width, height)
      if (width <= 0) return
      ctx.save()
      ctx.translate(width, 0)
      ctx.scale(-1, 1)
      ctx.fillStyle = root.bgColor
      ctx.beginPath()
      ctx.moveTo(0, 0)
      ctx.lineTo(0, R + 2)
      ctx.arc(R, R + 2, R, Math.PI, Math.PI * 1.5, false)
      ctx.lineTo(R, 0)
      ctx.closePath()
      ctx.fill()
      ctx.restore()
    }
  }
}
