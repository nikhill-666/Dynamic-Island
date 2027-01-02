import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// Configurable right-edge sidebar panel (upper or lower third).
// `panel` selects: "disabled" | "fastfetch" | "led" | "git".
// Hover the right portal strip to reveal; click the pin to keep it open.
PanelWindow {
  id: root

  property bool active: true
  property string side: "upper"          // "upper" | "lower"
  // Standalone update notch: only the Git bump and its hover panel are mapped,
  // without claiming the right-edge hit strip (used above a populated bar).
  property bool notchOnly: false
  property string panel: "fastfetch"     // disabled | fastfetch | led | git
  property string gitRepo: ""
  property string fontFamily: Style.font.family
  property bool glitchEffects: true
  property int gitBehind: 0

  readonly property int indicatorWidth: 38
  readonly property int indicatorHeight: 40
  property bool bumpShown: false
  property real bumpReveal: 0
  readonly property color bumpHighlight: root.accent

  readonly property bool lower: root.side === "lower"
  readonly property int hitWidth: 10
  readonly property int panelWidth: 268
  readonly property int panelHeight: 300
  readonly property int mediaPanelHeight: 140
  readonly property int stackGap: 8
  readonly property int cornerRadius: 10
  readonly property int overshootMargin: 36
  readonly property color bgColor: "#000000"
  readonly property color fg: Commons.Color.popups.text
  readonly property color accent: Commons.Color.accent
  readonly property color muted: Util.alpha(Commons.Color.popups.text, 0.52)

  readonly property real hitY: root.lower ? root.height * 2 / 3 : 0
  readonly property real hitHeight: root.height / 3
  readonly property real cardTop: root.lower
    ? Math.round(root.height / 2 + root.mediaPanelHeight / 2 + root.stackGap)
    : 16
  // The update notch always sits high on the right edge, matching the
  // standalone notch on the personal setup (above the left notification rail).
  readonly property real bumpY: 16

  property bool panelOpen: false
  property bool pinned: false
  property real reveal: 0

  anchors.top: true
  anchors.bottom: true
  anchors.right: true
  implicitWidth: root.hitWidth + root.panelWidth + root.overshootMargin
  color: "transparent"
  visible: root.active && root.panel !== "disabled"
    && (!root.notchOnly || root.bumpShown || root.panelOpen || root.bumpReveal > 0.001)
  exclusionMode: ExclusionMode.Ignore
  exclusiveZone: 0
  WlrLayershell.namespace: root.notchOnly
    ? "nik.bottom-bar.right-update-notch" : "nik.bottom-bar.right-" + root.side
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

  mask: Region {
    Region {
      x: root.width - root.hitWidth
      y: root.hitY
      width: root.notchOnly ? 0 : root.hitWidth
      height: root.notchOnly ? 0 : root.hitHeight
    }
    Region {
      x: root.panelOpen ? card.x - 2 : 0
      y: root.panelOpen ? card.y - 4 : 0
      width: root.panelOpen ? root.width - card.x + 2 : 0
      height: root.panelOpen ? card.height + 8 : 0
    }
    Region {
      x: root.bumpReveal > 0.001 ? gitBumpCard.x - 2 : 0
      y: root.bumpReveal > 0.001 ? gitBumpCard.y - 4 : 0
      width: root.bumpReveal > 0.001 ? gitBumpCard.width + 4 : 0
      height: root.bumpReveal > 0.001 ? gitBumpCard.height + 8 : 0
    }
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
    id: bumpAnim
    target: root
    property: "bumpReveal"
    duration: 360
    easing.type: Easing.OutBack
    easing.overshoot: 1.7
  }

  function syncBump() {
    var should = root.active && root.panel === "git" && !root.panelOpen
      && root.gitBehind > 0
    if (should === root.bumpShown) return
    root.bumpShown = should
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

  onGitBehindChanged: root.syncBump()

  onPanelOpenChanged: {
    animateReveal(root.panelOpen)
    root.syncBump()
    if (root.panelOpen) closeTimer.stop()
  }

  HoverHandler {
    id: windowHover
    onHoveredChanged: {
      if (hovered) {
        closeTimer.stop()
        openTimer.restart()
      } else {
        openTimer.stop()
        scheduleClose()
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

  onActiveChanged: {
    if (!root.active) {
      root.panelOpen = false
      root.pinned = false
      panelRevealAnim.stop()
      root.reveal = 0
      openTimer.stop()
      closeTimer.stop()
      bumpAnim.stop()
      root.bumpShown = false
      root.bumpReveal = 0
      root.gitBehind = 0
    } else {
      root.syncBump()
    }
  }

  onPanelChanged: {
    if (root.panel === "disabled") {
      root.panelOpen = false
      root.pinned = false
      panelRevealAnim.stop()
      root.reveal = 0
    }
    if (root.panel !== "git") root.gitBehind = 0
    root.syncBump()
  }

  Timer {
    id: openTimer
    interval: 110
    repeat: false
    onTriggered: {
      if (windowHover.hovered || barHot.containsMouse || bumpHot.containsMouse)
        root.panelOpen = true
    }
  }

  Timer {
    id: closeTimer
    interval: 160
    repeat: false
    onTriggered: {
      if (root.pinned) return
      if (!windowHover.hovered && !barHot.containsMouse && !cardHover.hovered
          && !bumpHot.containsMouse)
        root.panelOpen = false
    }
  }

  MouseArea {
    id: barHot
    x: root.width - root.hitWidth
    y: root.hitY
    width: root.hitWidth
    height: root.hitHeight
    hoverEnabled: true
    acceptedButtons: Qt.NoButton
    onEntered: {
      closeTimer.stop()
      openTimer.restart()
    }
    onExited: root.scheduleClose()
  }

  Rectangle {
    id: card
    x: root.width - width
    y: root.cardTop
    width: root.hitWidth + root.panelWidth * Math.max(0, root.reveal)
    height: root.panelHeight
    radius: root.cornerRadius
    color: root.bgColor
    opacity: root.reveal > 0.001 ? 1 : 0
    visible: root.panelOpen || root.reveal > 0.001
    clip: true
    z: 3

    HoverHandler { id: cardHover }

    GlitchFrame {
      id: panelGlitch
      x: 12
      y: 12
      width: root.panelWidth - 24
      height: root.panelHeight - 24
      enabled: root.glitchEffects
      active: root.reveal > 0.001
      triggerKey: root.panel
      opacity: Math.max(0, Math.min(1, root.reveal * 1.3 - 0.12))
      scale: 0.93 + 0.07 * Math.min(1.08, Math.max(0, root.reveal))
      transformOrigin: Item.Center

      Loader {
        id: contentLoader
        width: parent.width
        height: parent.height
        active: root.panel !== "" && root.panel !== "disabled"
        sourceComponent: root.panel === "fastfetch" ? fastfetchComponent
          : root.panel === "led" ? ledComponent
          : root.panel === "git" ? gitComponent
          : null
      }
    }

    // Pin button shared by every panel.
    Rectangle {
      z: 10
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: 8
      width: 18
      height: 18
      radius: 9
      color: root.pinned ? Util.alpha(root.accent, 0.16) : "transparent"
      border.width: 1
      border.color: root.pinned ? Util.alpha(root.accent, 0.45) : Util.alpha(root.fg, 0.12)

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: "󰐃"
        color: root.pinned ? root.accent : root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.togglePin()
      }
    }
  }

  // Update-available bump on the right bar, styled like the left torrents bump.
  Rectangle {
    id: gitBumpCard
    x: root.width - width
    y: root.bumpY
    width: root.hitWidth + root.indicatorWidth * Math.max(0, root.bumpReveal)
    height: root.indicatorHeight
    radius: root.cornerRadius
    color: root.bgColor
    opacity: root.bumpReveal > 0.001 ? 1 : 0
    visible: root.bumpShown || root.bumpReveal > 0.001
    clip: true
    z: 2

    MouseArea {
      id: bumpHot
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: {
        closeTimer.stop()
        openTimer.restart()
      }
      onExited: root.scheduleClose()
      onClicked: {
        root.panelOpen = true
      }
    }

    Item {
      id: bumpContent
      x: root.hitWidth
      y: 0
      width: root.indicatorWidth
      height: root.indicatorHeight
      opacity: Math.max(0, Math.min(1, root.bumpReveal))
      scale: 0.88 + 0.12 * Math.min(1.08, Math.max(0, root.bumpReveal))
      transformOrigin: Item.Center

      Item {
        id: updateHalo
        anchors.centerIn: parent
        width: 40
        height: 40
        visible: root.bumpShown && root.active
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
          color: Util.alpha(root.bumpHighlight, 0.55)
        }
        SequentialAnimation on opacity {
          running: root.bumpShown && root.active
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

      Item {
        id: updateGlyph
        anchors.centerIn: parent
        width: 30
        height: 30
        transform: Translate { id: updateIconBob }

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: "󰑓"
          color: root.bumpHighlight
          font.family: root.fontFamily
          font.pixelSize: Style.font.display
        }

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: root.gitBehind > 0 ? String(root.gitBehind) : ""
          color: root.fg
          font.family: root.fontFamily
          font.pixelSize: Math.max(8, Style.font.caption - (root.gitBehind > 9 ? 1 : 0))
          font.bold: true
        }
      }

      SequentialAnimation {
        running: root.bumpShown && root.active
        loops: Animation.Infinite
        NumberAnimation {
          target: updateIconBob
          property: "y"
          from: 0; to: 2; duration: 700
          easing.type: Easing.InOutSine
        }
        NumberAnimation {
          target: updateIconBob
          property: "y"
          from: 2; to: 0; duration: 700
          easing.type: Easing.InOutSine
        }
      }
    }
  }

  // Concave cove fillets where the update notch meets the right bar.
  Canvas {
    id: bumpTopFillet
    x: root.width - root.hitWidth - width
    y: gitBumpCard.y - root.cornerRadius
    width: Math.max(0, Math.min(root.cornerRadius + 1,
      gitBumpCard.width - root.hitWidth))
    height: root.cornerRadius + 2
    z: 6
    visible: root.bumpReveal > 0.001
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
    id: bumpBottomFillet
    x: root.width - root.hitWidth - width
    y: gitBumpCard.y + gitBumpCard.height - 2
    width: Math.max(0, Math.min(root.cornerRadius + 1,
      gitBumpCard.width - root.hitWidth))
    height: root.cornerRadius + 2
    z: 6
    visible: root.bumpReveal > 0.001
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

  Component {
    id: fastfetchComponent
    RightFastfetch {
      active: root.active && root.panelOpen
      glitchEffects: root.glitchEffects
      fontFamily: root.fontFamily
      fg: root.fg
      accent: root.accent
      muted: root.muted
    }
  }

  Component {
    id: ledComponent
    RightLed {
      active: root.active && root.panelOpen
      fontFamily: root.fontFamily
      fg: root.fg
      accent: root.accent
      muted: root.muted
    }
  }

  Component {
    id: gitComponent
    RightGit {
      active: root.active
      pollFast: root.panelOpen
      gitRepo: root.gitRepo
      fontFamily: root.fontFamily
      fg: root.fg
      accent: root.accent
      muted: root.muted
      onStatusUpdated: function(behind, ahead, ok, dirty) {
        root.gitBehind = ok ? behind : 0
      }
    }
  }
}
