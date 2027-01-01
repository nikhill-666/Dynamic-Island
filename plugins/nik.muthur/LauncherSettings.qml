import QtQuick
import qs.Commons
import qs.Commons as Commons

// Settings card for the MU/TH/UR launcher, opened by the gear at the bottom of
// the core sphere. Controls are bound by MuthurPanel; clicking a row emits a
// request and the parent updates + persists the config.
Item {
  id: root

  property bool effectsOn: true
  property bool leftTerminalOn: true
  property bool rightTerminalOn: true
  property bool scanlinesOn: true
  property bool dotMatrixOn: true
  property bool thumbnailOn: true
  property real panelOpacity: 0.5
  property color fg: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property string fontFamily: Style.font.family

  signal toggled(string key)
  signal opacityMoved(real value)

  implicitWidth: 430
  implicitHeight: 344

  Rectangle {
    anchors.fill: parent
    radius: 5
    color: Qt.rgba(0.014, 0.014, 0.019, 0.90)
    border.width: 1
    border.color: Util.alpha(root.accent, 0.48)
    clip: true

    // Absorb clicks on the card body so they never reach the launcher scrim.
    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.AllButtons
      onPressed: function(mouse) { mouse.accepted = true }
    }

    Rectangle {
      anchors.fill: parent
      anchors.margins: 2
      radius: 3
      color: "transparent"
      border.width: 1
      border.color: Util.alpha(root.accent, 0.09)
    }

    // ---- header --------------------------------------------------------
    Item {
      id: header
      x: 1
      y: 1
      width: parent.width - 2
      height: 28

      Rectangle {
        anchors.fill: parent
        color: Util.alpha(root.accent, 0.09)
      }
      Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width
        height: 1
        color: Util.alpha(root.accent, 0.32)
      }
      Text {
        anchors.left: parent.left
        anchors.leftMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "MU/TH/UR // LAUNCHER SETTINGS"
        color: Qt.lighter(root.accent, 1.22)
        font.family: root.fontFamily
        font.pixelSize: Math.max(9, Style.font.caption)
        font.bold: true
        font.letterSpacing: 1.2
        style: Text.Raised
        styleColor: Qt.rgba(0, 0, 0, 0.8)
      }
      Text {
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "CONFIG 801"
        color: root.fg
        opacity: 0.58
        font.family: root.fontFamily
        font.pixelSize: Math.max(8, Style.font.caption - 1)
        font.letterSpacing: 0.9
      }
    }

    Column {
      x: 14
      y: header.y + header.height + 12
      width: parent.width - 28
      spacing: 4

      ToggleRow {
        label: "EFFECTS // GHOST · GLITCH · TEAR"
        value: root.effectsOn
        onToggled: root.toggled("effects")
      }
      ToggleRow {
        label: "LEFT TERMINAL // ATMOS"
        value: root.leftTerminalOn
        onToggled: root.toggled("leftTerminal")
      }
      ToggleRow {
        label: "RIGHT TERMINAL // BOOT LOG"
        value: root.rightTerminalOn
        onToggled: root.toggled("rightTerminal")
      }
      ToggleRow {
        label: "THUMBNAIL // RUNNING APP FEED"
        value: root.thumbnailOn
        onToggled: root.toggled("thumbnail")
      }
      ToggleRow {
        label: "SCANLINES + SCAN BEAM"
        value: root.scanlinesOn
        onToggled: root.toggled("scanlines")
      }
      ToggleRow {
        label: "LCD DOT MATRIX"
        value: root.dotMatrixOn
        onToggled: root.toggled("dotMatrix")
      }

      SliderRow {
        label: "PANEL OPACITY"
        value: root.panelOpacity
        onMoved: function(value) { root.opacityMoved(value) }
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: "CLICK GEAR OR ESC TO CLOSE"
        horizontalAlignment: Text.AlignHCenter
        color: root.fg
        opacity: 0.46
        font.family: root.fontFamily
        font.pixelSize: Math.max(8, Style.font.caption - 1)
        font.letterSpacing: 1.0
        topPadding: 3
      }
    }
  }

  component ToggleRow: Rectangle {
    id: row
    property string label: ""
    property bool value: false
    signal toggled()

    width: parent.width
    height: 34
    radius: 4
    color: hover.hovered ? Util.alpha(root.fg, 0.09) : Util.alpha(root.fg, 0.035)
    border.width: 1
    border.color: hover.hovered ? Util.alpha(root.accent, 0.36) : Util.alpha(root.fg, 0.08)

    Behavior on color { ColorAnimation { duration: Style.duration(110) } }

    Text {
      anchors.left: parent.left
      anchors.leftMargin: 10
      anchors.right: track.left
      anchors.rightMargin: 10
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: row.label
      elide: Text.ElideRight
      color: row.value ? root.fg : Util.alpha(root.fg, 0.55)
      font.family: root.fontFamily
      font.pixelSize: Math.max(9, Style.font.caption)
      font.letterSpacing: 0.7
    }

    Rectangle {
      id: track
      anchors.right: parent.right
      anchors.rightMargin: 10
      anchors.verticalCenter: parent.verticalCenter
      width: 38
      height: 20
      radius: 10
      color: row.value ? Util.alpha(root.accent, 0.85) : Util.alpha(root.fg, 0.16)

      Behavior on color { ColorAnimation { duration: Style.duration(140) } }

      Rectangle {
        width: 16
        height: 16
        radius: 8
        anchors.verticalCenter: parent.verticalCenter
        x: row.value ? track.width - width - 2 : 2
        color: row.value ? Commons.Color.background : root.fg

        Behavior on x {
          NumberAnimation {
            duration: Style.duration(150)
            easing.type: Easing.Bezier
            easing.bezierCurve: Style.easeOut
          }
        }
      }
    }

    MouseArea {
      id: hover
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: row.toggled()
    }
  }

  component SliderRow: Item {
    id: srow
    property string label: ""
    property real value: 0.5
    signal moved(real value)

    readonly property real minValue: 0
    readonly property real frac: Math.max(0, Math.min(1, srow.value))

    width: parent.width
    height: 44

    Text {
      anchors.left: parent.left
      anchors.leftMargin: 2
      y: 4
      textFormat: Text.PlainText
      text: srow.label
      color: root.fg
      font.family: root.fontFamily
      font.pixelSize: Math.max(9, Style.font.caption)
      font.letterSpacing: 0.7
    }
    Text {
      anchors.right: parent.right
      anchors.rightMargin: 2
      y: 4
      textFormat: Text.PlainText
      text: Math.round(srow.value * 100) + "%"
      color: root.accent
      font.family: root.fontFamily
      font.pixelSize: Math.max(9, Style.font.caption)
      font.bold: true
      font.letterSpacing: 0.7
    }

    Rectangle {
      id: track
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.leftMargin: 2
      anchors.rightMargin: 2
      y: 23
      height: 16
      radius: 4
      color: "transparent"
      border.width: 1
      border.color: Util.alpha(root.fg, 0.10)

      Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 1
        anchors.rightMargin: 1
        anchors.verticalCenter: parent.verticalCenter
        height: 4
        radius: 2
        color: Util.alpha(root.fg, 0.14)
      }
      Rectangle {
        anchors.left: parent.left
        anchors.leftMargin: 1
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(4, (parent.width - 2) * srow.frac)
        height: 4
        radius: 2
        color: Util.alpha(root.accent, 0.8)
      }
    }

    Rectangle {
      width: 14
      height: 14
      radius: 7
      anchors.verticalCenter: track.verticalCenter
      x: track.x + 1 + srow.frac * (track.width - 2 - width)
      color: root.accent
      border.width: 1
      border.color: Util.alpha(root.fg, 0.55)

      Behavior on x { NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }
    }

    MouseArea {
      anchors.fill: track
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onPressed: function(mouse) { srow.applyX(mouse.x) }
      onPositionChanged: function(mouse) { if (pressed) srow.applyX(mouse.x) }
    }

    function applyX(x) {
      var t = Math.max(0, Math.min(1, x / Math.max(1, track.width)))
      var v = srow.minValue + t * (1 - srow.minValue)
      srow.moved(Math.round(v * 100) / 100)
    }
  }
}
