import QtQuick
import QtQuick.Effects
import qs.Commons
import qs.Commons as Commons

// Omarchy status indicators (stay awake, DND, night light, recording, VPN).
// In the expanded pill inactive icons stay present but greyed out; active ones
// show their accent colour and a soft halo. In compact/activeOnly mode used by
// the minimized pill, only active toggles are drawn as small accent glyphs.
// The VPN indicator is inverted in minimized mode: shown (pulsing red, since
// the machine is unprotected) only while VPN is off, hidden while on. In the
// expanded pill it always stays visible as a normal on/off toggle (accent when
// on, pulsing red when off).
Row {
  id: root

  property string fontFamily: Style.font.family
  property bool stayAwake: false
  property bool dnd: false
  property bool nightLight: false
  property bool recording: false
  property bool vpn: false
  property bool vpnConnected: false
  // When false, hide the pulsing red VPN-off warning in the minimized pill.
  property bool vpnWarning: true
  property string hoveredKey: ""
  // Minimized pill mode: show only active toggles as small accent glyphs.
  property bool activeOnly: false
  property bool compact: false

  spacing: compact ? 2 : 1

  component IndicatorIcon: Item {
    id: cell

    property string indicatorKey: ""
    property string glyph: ""
    property bool active: false
    property bool connected: true
    property bool inverted: false
    readonly property bool displayActive: inverted
      ? (root.activeOnly ? false : connected)
      : active
    readonly property bool hot: root.hoveredKey === indicatorKey
    readonly property bool alerting: inverted && !connected
      && (!root.activeOnly || root.vpnWarning)
    readonly property color alertColor: "#ff4444"
    readonly property color ink: displayActive
      ? Commons.Color.accent
      : (hot ? Util.alpha(Commons.Color.popups.text, 0.75)
             : Util.alpha(Commons.Color.popups.text, 0.28))

    property real alertPulse: 1
    SequentialAnimation on alertPulse {
      running: cell.alerting && Style.duration(1000) > 0
      loops: Animation.Infinite
      NumberAnimation { from: 1.0; to: 0.4; duration: Style.duration(650); easing.type: Easing.InOutQuad }
      NumberAnimation { from: 0.4; to: 1.0; duration: Style.duration(650); easing.type: Easing.InOutQuad }
      onRunningChanged: if (!running) cell.alertPulse = 1
    }

    visible: inverted
      ? (root.activeOnly ? (!connected && root.vpnWarning) : true)
      : (!root.activeOnly || active)
    width: root.compact ? 18 : 26
    height: root.compact ? 26 : 30

    Item {
      anchors.centerIn: parent
      width: 48
      height: 46
      visible: !root.compact && cell.displayActive && cell.opacity > 0
      opacity: cell.displayActive ? 1 : 0
      layer.enabled: visible
      layer.smooth: true
      layer.effect: MultiEffect {
        blurEnabled: true
        blur: 0.85
        blurMax: 20
      }
      Rectangle {
        anchors.fill: parent
        anchors.margins: 11
        radius: 13
        color: Util.alpha(Commons.Color.accent, 0.34)
      }
      Behavior on opacity { NumberAnimation { duration: Style.duration(180) } }
    }

    Rectangle {
      anchors.fill: parent
      visible: !root.compact
      radius: 8
      color: cell.displayActive
        ? Util.alpha(Commons.Color.accent, 0.14)
        : (cell.alerting
          ? Util.alpha(cell.alertColor, 0.10 + 0.08 * cell.alertPulse)
          : (cell.hot ? Util.alpha(Commons.Color.popups.text, 0.09) : "transparent"))
      border.width: (cell.displayActive || cell.alerting) ? 1 : 0
      border.color: cell.displayActive
        ? Util.alpha(Commons.Color.accent, 0.38)
        : Util.alpha(cell.alertColor, 0.35 + 0.25 * cell.alertPulse)

      Behavior on color { ColorAnimation { duration: Style.duration(120) } }
    }

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: cell.glyph
      color: cell.alerting ? Util.alpha(cell.alertColor, cell.alertPulse) : cell.ink
      font.family: root.fontFamily
      font.pixelSize: root.compact ? Style.font.body : Style.font.title
      Behavior on color {
        enabled: !cell.alerting
        ColorAnimation { duration: Style.duration(140) }
      }
    }
  }

  IndicatorIcon {
    indicatorKey: "stayAwake"
    glyph: ""
    active: root.stayAwake
  }

  IndicatorIcon {
    indicatorKey: "dnd"
    glyph: "󰂛"
    active: root.dnd
  }

  IndicatorIcon {
    indicatorKey: "nightLight"
    glyph: "󰔎"
    active: root.nightLight
  }

  IndicatorIcon {
    indicatorKey: "recording"
    glyph: "󰻂"
    active: root.recording
  }

  IndicatorIcon {
    indicatorKey: "vpn"
    glyph: "󰦝"
    active: root.vpn
    connected: root.vpnConnected
    inverted: true
  }
}
