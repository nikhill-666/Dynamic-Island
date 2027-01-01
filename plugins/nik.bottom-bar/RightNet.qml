import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// Upper-right sidebar placeholder ("1"). Replace with your own DNS / network
// panel. Replace the placeholder with your own DNS / network widgets.
PanelWindow {
  id: root

  property bool active: true
  property string fontFamily: Style.font.family
  property bool glitchEffects: true

  readonly property int hitWidth: 10
  readonly property int panelWidth: 268
  readonly property int panelHeight: 300
  readonly property int stackGap: 8
  readonly property int mediaPanelHeight: 140
  readonly property int cornerRadius: 10
  readonly property int overshootMargin: 36
  readonly property color bgColor: "#000000"
  readonly property color fg: Commons.Color.popups.text
  readonly property color accent: Commons.Color.accent
  readonly property color muted: Util.alpha(Commons.Color.popups.text, 0.52)

  readonly property real hitY: 0
  readonly property real hitHeight: root.height / 3

  property bool panelOpen: false
  property bool pinned: false
  property real reveal: 0

  anchors.top: true
  anchors.bottom: true
  anchors.right: true
  implicitWidth: root.hitWidth + root.panelWidth + root.overshootMargin
  color: "transparent"
  visible: root.active
  exclusionMode: ExclusionMode.Ignore
  exclusiveZone: 0
  WlrLayershell.namespace: "nik.bottom-bar.right-net"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

  mask: Region {
    Region {
      x: root.width - root.hitWidth
      y: root.hitY
      width: root.hitWidth
      height: root.hitHeight
    }
    Region {
      x: root.panelOpen ? card.x - 2 : 0
      y: root.panelOpen ? card.y - 4 : 0
      width: root.panelOpen ? root.width - card.x + 2 : 0
      height: root.panelOpen ? card.height + 8 : 0
    }
  }

  Behavior on reveal {
    NumberAnimation {
      duration: root.panelOpen ? 360 : 300
      easing.type: root.panelOpen ? Easing.OutBack : Easing.InBack
      easing.overshoot: root.panelOpen ? 1.7 : 1.6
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
      root.reveal = 0
      openTimer.stop()
      closeTimer.stop()
    }
  }

  Timer {
    id: openTimer
    interval: 110
    repeat: false
    onTriggered: {
      if (windowHover.hovered || barHot.containsMouse)
        root.panelOpen = true
    }
  }

  Timer {
    id: closeTimer
    interval: 160
    repeat: false
    onTriggered: {
      if (root.pinned) return
      if (!windowHover.hovered && !barHot.containsMouse && !cardHover.hovered)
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

    HoverHandler { id: cardHover }

    Item {
      id: contentColumn
      x: 12
      y: 0
      width: root.panelWidth - 24
      height: parent.height

      Text {
        id: bigNumber
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: "1"
        color: root.accent
        font.family: root.fontFamily
        font.pixelSize: 180
        font.bold: true
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
      }

      Rectangle {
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
  }

  readonly property int cardTop: 16
}
