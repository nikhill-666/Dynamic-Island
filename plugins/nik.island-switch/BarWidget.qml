import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// MU/TH/UR switch chip for the stock Omarchy bar. Visible only while the
// stock bar is active; clicking it hands the top bar back to Dynamic Island.
BarWidget {
  id: root
  moduleName: "nik.island-switch"

  readonly property string toggleScript: Quickshell.env("HOME")
    + "/.config/omarchy/plugins/nik.dynamic-island/bar-toggle.sh"
  property bool switching: false

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  function switchToPill() {
    if (root.switching) return
    root.switching = true
    // Detached so the press handler finishes before the stock bar unloads.
    Quickshell.execDetached(["/bin/bash", root.toggleScript, "island"])
    resetTimer.restart()
  }

  Timer {
    id: resetTimer
    interval: 1800
    repeat: false
    onTriggered: root.switching = false
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "MU/TH/UR"
    tooltipText: "Switch to the Dynamic Island pill"
    active: true
    activeColor: Commons.Color.accent
    fontSize: Style.font.body
    opacity: root.switching ? 0.5 : 1
    onPressed: function(mouseButton) { root.switchToPill() }
  }
}
