import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// Top-third left-sidebar timer bump. While the nik.timer overlay has an active
// timer this peeks from the left bar as a small animated countdown ring.
// Hovering it expands the bump itself into an integrated details panel with
// live time remaining and expiry time.
PanelWindow {
  id: root

  property bool active: true
  property string fontFamily: Style.font.family
  property bool glitchEffects: true

  readonly property string stateDir:
    (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state"))
    + "/nik.timer"
  readonly property string statePath: root.stateDir + "/state.json"

  property string timerState: "idle" // idle | running | paused | finished
  property double durationMs: 0
  property double remainingMs: 0
  property double endAt: 0
  property double finishedAt: 0
  property string timerLabel: ""
  property double nowMs: Date.now()
  property real ringPulse: 0

  readonly property color bgColor: "#000000"
  readonly property color fg: Commons.Color.popups.text
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: Commons.Color.urgent
  readonly property color warning: Commons.Color.warning
  readonly property color muted: Util.alpha(Commons.Color.popups.text, 0.52)
  readonly property var clockLocale: Qt.locale(Commons.I18n.formatLocale)

  readonly property int hitWidth: 10
  readonly property int indicatorWidth: 38
  readonly property int indicatorHeight: 40
  readonly property int detailWidth: 300
  readonly property int cornerRadius: 10
  readonly property int overshootMargin: 36

  // Left sidebar timer bump and details panel.
  property int popoutCardBottom: 746
  readonly property int indicatorY: root.popoutCardBottom + 8
    + root.indicatorHeight + 4

  readonly property bool timerActive: root.timerState === "running"
    || root.timerState === "paused" || root.timerState === "finished"
  readonly property bool expired: root.timerState === "finished"
    || (root.timerState === "running" && root.endAt > 0 && root.nowMs >= root.endAt)
  readonly property double expiryStamp: root.timerState === "finished"
    ? (root.finishedAt > 0 ? root.finishedAt : root.endAt) : root.endAt
  readonly property bool stale: root.timerActive && root.expired
    && root.expiryStamp > 0 && (root.nowMs - root.expiryStamp) > 600000
  readonly property bool timerVisible: root.active && root.timerActive && !root.stale

  readonly property double remainingNow: {
    if (root.expired) return 0
    if (root.timerState === "running") return Math.max(0, root.endAt - root.nowMs)
    if (root.timerState === "paused") return Math.max(0, root.remainingMs)
    return 0
  }
  readonly property real progress: {
    if (root.expired) return 0
    if (!(root.durationMs > 0)) return 0
    return Math.max(0, Math.min(1, root.remainingNow / root.durationMs))
  }
  readonly property color highlight: root.expired || root.remainingNow <= 60000
    ? root.urgent : (root.timerState === "paused" ? root.warning : root.accent)
  readonly property string statusText: root.expired ? "TIME'S UP"
    : (root.timerState === "paused" ? "PAUSED" : "RUNNING")
  readonly property string headingText: root.expired ? "TIME'S UP"
    : (root.timerState === "paused" ? "TIMER PAUSED" : "ACTIVE TIMER")
  readonly property string durationText: root.timerLabel !== ""
    ? root.timerLabel : Math.max(1, Math.round(root.durationMs / 60000)) + " min"
  readonly property string endTimeText: {
    if (root.timerState === "paused" || !(root.expiryStamp > 0)) return "—"
    return new Date(root.expiryStamp).toLocaleTimeString(root.clockLocale, "HH:mm")
  }
  readonly property string compactRemaining: {
    if (root.expired) return "0:00"
    var total = Math.max(0, Math.ceil(root.remainingNow / 1000))
    if (total >= 3600) return Math.floor(total / 3600) + "h"
    var m = Math.floor(total / 60)
    var s = total % 60
    return (m < 10 ? "0" : "") + m + ":" + (s < 10 ? "0" : "") + s
  }

  function formatClock(ms) {
    var total = Math.max(0, Math.ceil(Number(ms) / 1000))
    if (!isFinite(total)) total = 0
    var h = Math.floor(total / 3600)
    var m = Math.floor((total % 3600) / 60)
    var s = total % 60
    function p2(n) { return (n < 10 ? "0" : "") + n }
    if (h > 0) return h + ":" + p2(m) + ":" + p2(s)
    return p2(m) + ":" + p2(s)
  }

  function rgba(color, alpha) {
    return "rgba(" + Math.round(color.r * 255) + ","
      + Math.round(color.g * 255) + "," + Math.round(color.b * 255)
      + "," + alpha + ")"
  }

  function clearTimerState() {
    root.timerState = "idle"
    root.durationMs = 0
    root.remainingMs = 0
    root.endAt = 0
    root.finishedAt = 0
    root.timerLabel = ""
    root.nowMs = Date.now()
  }

  function parseTimerState(raw) {
    var data = null
    try { data = JSON.parse(String(raw || "")) } catch (e) { data = null }
    if (!data || typeof data !== "object" || Array.isArray(data)) {
      root.clearTimerState()
      return
    }
    var st = String(data.state || "idle")
    if (st !== "running" && st !== "paused" && st !== "finished") {
      root.clearTimerState()
      return
    }
    var dur = Number(data.durationMs)
    var rem = Number(data.remainingMs)
    var endAt = Number(data.endAt)
    var finAt = Number(data.finishedAt)
    if (!isFinite(dur) || dur <= 0) { root.clearTimerState(); return }
    if (st === "running" && (!isFinite(endAt) || endAt <= 0)) {
      root.clearTimerState()
      return
    }
    if (st === "paused" && (!isFinite(rem) || rem <= 0)) {
      root.clearTimerState()
      return
    }
    root.durationMs = dur
    root.remainingMs = isFinite(rem) ? Math.max(0, rem) : 0
    root.endAt = isFinite(endAt) ? endAt : 0
    root.finishedAt = isFinite(finAt) ? finAt : 0
    root.timerLabel = typeof data.label === "string" && data.label.trim() !== ""
      ? data.label.slice(0, 80) : ""
    root.timerState = st
    root.nowMs = Date.now()
  }

  property bool bumpShown: false
  property real bumpReveal: 0
  property bool panelOpen: false
  property real panelReveal: 0
  property bool cardHot: false

  readonly property real expandedHeight: detailContent.implicitHeight + 24
  readonly property bool interactive: root.timerVisible || root.panelOpen
    || root.bumpReveal > 0.001 || root.panelReveal > 0.001

  anchors.top: true
  anchors.bottom: true
  anchors.left: true
  implicitWidth: root.hitWidth + root.detailWidth + root.overshootMargin
  color: "transparent"
  visible: root.active && root.interactive
  exclusionMode: ExclusionMode.Ignore
  exclusiveZone: 0
  WlrLayershell.namespace: "nik.bottom-bar.left-timer"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

  mask: Region {
    Region {
      x: 0
      y: root.interactive ? timerCard.y - 4 : 0
      width: root.interactive ? Math.min(root.width, timerCard.width + 2) : 0
      height: root.interactive ? timerCard.height + 8 : 0
    }
  }

  FileView {
    id: stateFile
    path: root.statePath
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.parseTimerState(text())
    onLoadFailed: root.clearTimerState()
  }

  FileView {
    id: stateDirWatch
    path: root.stateDir
    watchChanges: true
    printErrors: false
    onFileChanged: stateFile.reload()
  }

  Timer {
    interval: 250
    repeat: true
    running: root.active && root.timerActive
    onTriggered: root.nowMs = Date.now()
  }

  SequentialAnimation {
    running: root.timerVisible && root.active && !Style.reduceMotion
    loops: Animation.Infinite
    NumberAnimation {
      target: root; property: "ringPulse"
      from: 0; to: 1; duration: 850
      easing.type: Easing.InOutSine
    }
    NumberAnimation {
      target: root; property: "ringPulse"
      from: 1; to: 0; duration: 850
      easing.type: Easing.InOutSine
    }
  }

  NumberAnimation {
    id: bumpAnim
    target: root
    property: "bumpReveal"
    duration: 360
    easing.type: Easing.OutBack
    easing.overshoot: 1.7
  }

  function syncBump() {
    var should = root.timerVisible
    if (should === root.bumpShown) {
      if (!should) root.panelOpen = false
      return
    }
    root.bumpShown = should
    if (!should) root.panelOpen = false
    bumpAnim.stop()
    bumpAnim.from = root.bumpReveal
    bumpAnim.to = should ? 1 : 0
    if (should) {
      bumpAnim.duration = 360
      bumpAnim.easing.type = Easing.OutBack
      bumpAnim.easing.overshoot = 1.7
    } else {
      bumpAnim.duration = 300
      bumpAnim.easing.type = Easing.InBack
      bumpAnim.easing.overshoot = 1.6
    }
    bumpAnim.start()
  }

  NumberAnimation {
    id: panelAnim
    target: root
    property: "panelReveal"
    duration: 360
    easing.type: Easing.OutBack
    easing.overshoot: 1.7
  }

  function animatePanel(opening) {
    panelAnim.stop()
    panelAnim.from = root.panelReveal
    panelAnim.to = opening ? 1 : 0
    if (opening && root.panelReveal >= 0.98) {
      panelAnim.duration = 220
      panelAnim.easing.type = Easing.OutCubic
    } else if (opening) {
      panelAnim.duration = 360
      panelAnim.easing.type = Easing.OutBack
      panelAnim.easing.overshoot = 1.7
    } else {
      panelAnim.duration = 300
      panelAnim.easing.type = Easing.InBack
      panelAnim.easing.overshoot = 1.6
    }
    panelAnim.start()
  }

  function scheduleClose() {
    if (root.panelOpen) closeTimer.restart()
  }

  onTimerVisibleChanged: root.syncBump()

  onActiveChanged: {
    if (!root.active) {
      root.panelOpen = false
      root.bumpShown = false
      root.bumpReveal = 0
      root.panelReveal = 0
      bumpAnim.stop()
      panelAnim.stop()
      openTimer.stop()
      closeTimer.stop()
    } else {
      root.nowMs = Date.now()
      root.syncBump()
    }
  }

  onPanelOpenChanged: {
    root.animatePanel(root.panelOpen)
    if (root.panelOpen) closeTimer.stop()
  }

  Component.onCompleted: root.syncBump()

  Timer {
    id: openTimer
    interval: 110
    repeat: false
    onTriggered: {
      if (root.active && root.timerVisible && root.cardHot)
        root.panelOpen = true
    }
  }

  Timer {
    id: closeTimer
    interval: 200
    repeat: false
    onTriggered: {
      if (!root.panelOpen) return
      if (root.cardHot) return
      root.panelOpen = false
    }
  }

  component TimerRing: Canvas {
    id: ring
    property real fraction: 0
    property real pulse: 0
    property color tone: root.accent
    width: 30
    height: 30

    onFractionChanged: requestPaint()
    onPulseChanged: requestPaint()
    onToneChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    onPaint: {
      var ctx = getContext("2d")
      ctx.clearRect(0, 0, width, height)
      var cx = width / 2
      var cy = height / 2
      var r = Math.min(cx, cy) - 3
      ctx.lineCap = "round"

      // Faint full-circle track.
      ctx.lineWidth = 2.2
      ctx.strokeStyle = root.rgba(root.fg, 0.14)
      ctx.beginPath()
      ctx.arc(cx, cy, r, 0, Math.PI * 2, false)
      ctx.stroke()

      var frac = Math.max(0, Math.min(1, Number(ring.fraction) || 0))
      if (frac > 0.0001) {
        var start = -Math.PI / 2
        var end = start + Math.PI * 2 * frac
        ctx.strokeStyle = root.rgba(ring.tone, 0.96)
        ctx.beginPath()
        ctx.arc(cx, cy, r, start, end, false)
        ctx.stroke()

        // Glowing ember at the burning end of the remaining arc.
        var ex = cx + Math.cos(end) * r
        var ey = cy + Math.sin(end) * r
        ctx.fillStyle = root.rgba(ring.tone, 0.28 + 0.22 * ring.pulse)
        ctx.beginPath()
        ctx.arc(ex, ey, 4.4 + 1.8 * ring.pulse, 0, Math.PI * 2, false)
        ctx.fill()
        ctx.fillStyle = root.rgba(ring.tone, 1)
        ctx.beginPath()
        ctx.arc(ex, ey, 1.8 + 0.7 * ring.pulse, 0, Math.PI * 2, false)
        ctx.fill()
      }
    }
  }

  component InfoRow: Item {
    id: infoRow
    property string label: ""
    property string value: ""
    property color valueColor: root.fg
    width: parent ? parent.width : 0
    height: 20

    Text {
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: infoRow.label
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.letterSpacing: 0.8
    }

    Text {
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: infoRow.value
      color: infoRow.valueColor
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      font.weight: Font.DemiBold
    }
  }

  // ---- timer bump that expands into its own integrated details panel ----
  Rectangle {
    id: timerCard
    x: 0
    y: root.indicatorY
    width: root.hitWidth
      + root.indicatorWidth * Math.max(0, root.bumpReveal)
      + (root.detailWidth - root.indicatorWidth) * Math.max(0, root.panelReveal)
    height: root.indicatorHeight
      + Math.max(0, root.expandedHeight - root.indicatorHeight) * Math.max(0, root.panelReveal)
    radius: root.cornerRadius
    color: root.bgColor
    opacity: root.interactive ? 1 : 0
    clip: true
    z: 3

    onWidthChanged: {
      root.cardHot = cardHover.hovered
    }

    HoverHandler {
      id: cardHover
      onHoveredChanged: {
        root.cardHot = hovered
        if (hovered) {
          closeTimer.stop()
          openTimer.restart()
        } else {
          openTimer.stop()
          root.scheduleClose()
        }
      }
    }

    // Collapsed bump content: ring, glyph and compact remaining time.
    Item {
      id: bumpContent
      x: root.hitWidth
      y: 0
      width: root.indicatorWidth
      height: root.indicatorHeight
      opacity: Math.max(0, 1 - Math.max(0, root.panelReveal) * 1.6)
      scale: 0.88 + 0.12 * Math.min(1.08, Math.max(0, root.bumpReveal))
        - 0.06 * Math.max(0, Math.min(1, root.panelReveal))
      transformOrigin: Item.Center
      visible: root.panelReveal < 0.98

      Column {
        anchors.centerIn: parent
        spacing: -1

        Item {
          width: 30
          height: 28
          anchors.horizontalCenter: parent.horizontalCenter

          Item {
            id: halo
            anchors.centerIn: parent
            width: 40
            height: 40
            visible: root.timerVisible && root.active
            layer.enabled: visible
            layer.smooth: true
            layer.effect: MultiEffect {
              blurEnabled: true
              blur: 0.85
              blurMax: 20
            }
            Rectangle {
              anchors.fill: parent
              anchors.margins: 10
              radius: 12
              color: Util.alpha(root.highlight, 0.5)
            }
            SequentialAnimation on opacity {
              running: root.timerVisible && root.active && !Style.reduceMotion
              loops: Animation.Infinite
              NumberAnimation {
                from: 0.75; to: 0.22; duration: 900
                easing.type: Easing.InOutSine
              }
              NumberAnimation {
                from: 0.22; to: 0.75; duration: 900
                easing.type: Easing.InOutSine
              }
            }
          }

          TimerRing {
            anchors.centerIn: parent
            fraction: root.progress
            pulse: root.ringPulse
            tone: root.highlight
          }

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "󱎫"
            color: root.highlight
            font.family: root.fontFamily
            font.pixelSize: Style.font.title
            transform: Translate { id: iconBob }
          }

          SequentialAnimation {
            running: root.timerVisible && root.active && !Style.reduceMotion
            loops: Animation.Infinite
            NumberAnimation {
              target: iconBob
              property: "y"
              from: 0; to: 1.5; duration: 700
              easing.type: Easing.InOutSine
            }
            NumberAnimation {
              target: iconBob
              property: "y"
              from: 1.5; to: 0; duration: 700
              easing.type: Easing.InOutSine
            }
          }
        }

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: root.compactRemaining
          color: root.expired || root.remainingNow <= 60000
            ? root.highlight : Util.alpha(root.fg, 0.78)
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
        }
      }
    }

    // Expanded details content, inside the same card as the bump.
    GlitchFrame {
      id: detailGlitch
      x: root.hitWidth + 12
      y: 12
      width: root.detailWidth - 24
      height: detailContent.implicitHeight
      enabled: root.glitchEffects
      active: root.panelOpen
      triggerKey: root.expired ? "finished" : root.timerState
      opacity: Math.max(0, Math.min(1, (root.panelReveal - 0.12) * 1.5))
      scale: 0.93 + 0.07 * Math.min(1.08, Math.max(0, root.panelReveal))
      transformOrigin: Item.Center

      Item {
        id: detailContent
        width: parent.width
        implicitHeight: detailColumn.implicitHeight
        height: implicitHeight

        Column {
          id: detailColumn
          width: parent.width
          spacing: 10

          Item {
            width: parent.width
            height: 34

            Row {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              spacing: 9

              Item {
                width: 30
                height: 30
                anchors.verticalCenter: parent.verticalCenter

                TimerRing {
                  anchors.centerIn: parent
                  width: 30
                  height: 30
                  fraction: root.progress
                  pulse: root.ringPulse
                  tone: root.highlight
                }

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: "󱎫"
                  color: root.highlight
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.title
                }
              }

              Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1

                Text {
                  textFormat: Text.PlainText
                  text: root.headingText
                  color: root.highlight
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                  font.letterSpacing: 1.0
                }

                Text {
                  width: Math.min(implicitWidth, 150)
                  textFormat: Text.PlainText
                  text: root.durationText
                  color: root.muted
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                }
              }
            }

            Rectangle {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              width: openLabel.implicitWidth + 16
              height: 22
              radius: 8
              color: openArea.containsMouse
                ? Util.alpha(root.fg, 0.12) : Util.alpha(root.fg, 0.04)
              border.width: 1
              border.color: openArea.containsMouse
                ? Util.alpha(root.fg, 0.24) : Util.alpha(root.fg, 0.12)

              Behavior on color { ColorAnimation { duration: Style.duration(120) } }
              Behavior on border.color { ColorAnimation { duration: Style.duration(120) } }

              Text {
                id: openLabel
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "OPEN"
                color: root.fg
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.letterSpacing: 0.5
              }

              MouseArea {
                id: openArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: Quickshell.execDetached(
                  ["omarchy-shell", "shell", "toggle", "nik.timer", "{}"])
              }
            }
          }

          Column {
            width: parent.width
            spacing: 3

            Text {
              textFormat: Text.PlainText
              text: "TIME REMAINING"
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 0.9
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: root.formatClock(root.remainingNow)
              color: root.highlight
              font.family: root.fontFamily
              font.pixelSize: Style.font.displayLarge
              font.bold: true
            }
          }

          Item {
            width: parent.width
            height: 6

            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width
              height: 5
              radius: 2.5
              color: Util.alpha(root.fg, 0.12)
            }

            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              width: root.progress > 0
                ? Math.max(2, parent.width * root.progress) : 0
              height: 5
              radius: 2.5
              color: root.highlight
              Behavior on width {
                NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
              }
              Behavior on color { ColorAnimation { duration: Style.duration(180) } }
            }
          }

          Rectangle {
            width: parent.width
            height: 1
            color: Util.alpha(root.fg, 0.1)
          }

          Column {
            width: parent.width
            spacing: 1

            InfoRow {
              label: "EXPIRES"
              value: root.endTimeText
              valueColor: root.expired ? root.urgent : root.fg
            }
            InfoRow {
              label: "STATUS"
              value: root.statusText
              valueColor: root.expired ? root.urgent
                : (root.timerState === "paused" ? root.warning : root.fg)
            }
            InfoRow {
              label: "DURATION"
              value: root.durationText
            }
          }
        }
      }
    }
  }

  // Concave cove fillets where the timer card meets the left bar.
  Canvas {
    id: topFillet
    x: root.hitWidth
    y: timerCard.y - root.cornerRadius
    width: Math.max(0, Math.min(root.cornerRadius + 1,
      timerCard.width - root.hitWidth))
    height: root.cornerRadius + 2
    z: 6
    visible: root.interactive
    onWidthChanged: requestPaint()
    onPaint: {
      var ctx = getContext("2d")
      var R = root.cornerRadius
      ctx.clearRect(0, 0, width, height)
      if (width <= 0) return
      ctx.fillStyle = root.bgColor
      ctx.beginPath()
      ctx.moveTo(0, 0)
      ctx.lineTo(0, R + 2)
      ctx.lineTo(R, R + 2)
      ctx.lineTo(R, R)
      ctx.arc(R, 0, R, Math.PI / 2, Math.PI, false)
      ctx.closePath()
      ctx.fill()
    }
  }

  Canvas {
    id: bottomFillet
    x: root.hitWidth
    y: timerCard.y + timerCard.height - 2
    width: Math.max(0, Math.min(root.cornerRadius + 1,
      timerCard.width - root.hitWidth))
    height: root.cornerRadius + 2
    z: 6
    visible: root.interactive
    onWidthChanged: requestPaint()
    onPaint: {
      var ctx = getContext("2d")
      var R = root.cornerRadius
      ctx.clearRect(0, 0, width, height)
      if (width <= 0) return
      ctx.fillStyle = root.bgColor
      ctx.beginPath()
      ctx.moveTo(0, 0)
      ctx.lineTo(0, R + 2)
      ctx.arc(R, R + 2, R, Math.PI, Math.PI * 1.5, false)
      ctx.lineTo(R, 0)
      ctx.closePath()
      ctx.fill()
    }
  }
}
