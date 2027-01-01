import QtQuick
import Quickshell
// IpcHandler lives in Quickshell.Io, not Quickshell. Omitting this import makes
// the plugin fail to load with "IpcHandler is not a type", which the shell
// reports only as a warning while silently dropping the widget off the bar.
import Quickshell.Io
import qs.Commons
import qs.Ui

// Bar chip for the CPU panel.
//
// A bare vertical fill bar, no glyph and no number: the height is the average
// load, the colour is the load band. Clicking opens the average trace and
// every core; the exact percentage lives in the panel and the tooltip.
//
// The sampling lives in Panel.qml. This file never reads /proc/stat, so there
// is no second code path that can disagree with the traces about the load.
BarWidget {
  id: root
  moduleName: "nik.cpu"

  readonly property var panel: panelLoader.item

  readonly property color bandColor: panel ? panel.bandColor : Color.muted
  readonly property real pct: panel ? panel.lastPct : -1
  readonly property bool hasReading: pct >= 0

  // --- light-background legibility --------------------------------------
  // The bar samples the wallpaper behind it and resolves `bar.barForeground`:
  // the theme foreground normally, or the theme background (near-black) when
  // that strip is light. The band colour vanishes on light wallpaper, so the
  // chip collapses to the bar's own adaptive foreground there.
  readonly property bool lightBackground: {
    var c = root.bar ? root.bar.barForeground : null
    if (!c) return false
    return (0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b) < 0.5
  }

  function legible(color) {
    return root.lightBackground && root.bar ? root.bar.barForeground : color
  }

  // ---- shape contract for shell.summon/hide/toggle routing ---------------
  //      Bar.findPanelWidget requires open/close/opened on the bar-widget root.
  readonly property bool opened: panel ? panel.opened === true : false

  function open() {
    if (panelLoader.item) panelLoader.item.open()
  }

  function close() {
    if (panelLoader.item) panelLoader.item.close()
  }

  function togglePanel() {
    if (panelLoader.item) panelLoader.item.toggle()
  }

  function refresh() {
    if (panelLoader.item) panelLoader.item.refresh()
  }

  function togglePin() {
    if (panelLoader.item) panelLoader.item.pinned = !panelLoader.item.pinned
  }

  function setPowerProfile(name) {
    if (panelLoader.item) panelLoader.item.setProfile(String(name))
  }

  function injectPanel() {
    var target = panelLoader.item
    if (!target) return
    if ("bar" in target) target.bar = root.bar
    if ("settings" in target) target.settings = root.settings
    if ("anchorItem" in target) target.anchorItem = button
    if ("hostWidget" in target) target.hostWidget = root
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onBarChanged: injectPanel()
  onSettingsChanged: injectPanel()

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.injectPanel)
    }
  }

  IpcHandler {
    target: "nik.cpu"

    function refresh(): void { root.refresh() }
    function pin(): void { root.togglePin() }
    function profile(name: string): void { root.setPowerProfile(name) }
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.togglePanel() }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    labelVisible: false
    hasVisualContent: true
    fixedWidth: root.vertical ? -1 : Style.space(22)
    fixedHeight: root.vertical ? Style.space(14) : -1
    foreground: root.legible(root.bandColor)
    active: false
    useActiveColor: false
    tooltipText: root.hasReading
      ? "cpu: " + Math.round(root.pct) + "% average · click for the traces"
      : "cpu: sampling /proc/stat · click for the traces"

    // The fill bar. A track at low alpha plus a solid fill from the bottom, so
    // an idle machine still reads as a gauge rather than an empty slot.
    Item {
      id: meter
      anchors.centerIn: parent
      width: Style.space(8)
      height: Math.max(6, Math.min(Style.bar.iconCanvas, parent.height - Style.space(4)))

      Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: Util.alpha(button.foreground, 0.28)
      }

      Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: root.hasReading
          ? Math.max(3, parent.height * Math.max(0, Math.min(1, root.pct / 100)))
          : 0
        radius: width / 2
        color: button.foreground

        Behavior on height {
          NumberAnimation {
            duration: Style.duration(220)
            easing.type: Easing.OutCubic
          }
        }
      }
    }

    onPressed: function(b) {
      if (b === Qt.MiddleButton) root.refresh()
      else root.togglePanel()
    }
  }
}
