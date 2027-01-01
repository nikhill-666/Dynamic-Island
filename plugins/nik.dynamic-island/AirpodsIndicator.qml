import QtQuick
import Quickshell
import Quickshell.Bluetooth
import qs.Commons

// AirPods glyph pinned beside the clock while AirPods are connected over
// Bluetooth (independent of which audio sink is currently selected).
Item {
  id: root

  property string fontFamily: Style.font.family
  property color iconColor: Commons.Color.accent

  readonly property var devices: Bluetooth.devices ? Bluetooth.devices.values : []

  readonly property bool active: {
    var list = root.devices
    for (var i = 0; i < list.length; i++) {
      var device = list[i]
      if (!device || !device.connected) continue
      var label = (String(device.deviceName || "") + " " + String(device.name || "")).toLowerCase()
      if (label.indexOf("airpods") !== -1) return true
    }
    return false
  }

  visible: active
  implicitWidth: 18
  implicitHeight: 34

  Text {
    anchors.centerIn: parent
    textFormat: Text.PlainText
    text: "󱡏"
    color: root.iconColor
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
  }
}
