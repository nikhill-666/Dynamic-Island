import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// An active-only status indicator shown beside the clock in the base pill.
// It mounts a live bar widget (for example nik.agent) so its own animation
// runs, and reveals it only while the widget reports an active state.
Item {
  id: root

  property string widgetId: ""
  property var component: null
  property var settings: ({})
  property var barHost: null

  property Item widget: loader.item
  property bool isActive: false

  signal activeChanged(bool active)

  visible: isActive
  width: isActive ? (widget ? Math.max(0, widget.implicitWidth) : 0) : 0
  height: 34

  Behavior on width {
    NumberAnimation { duration: Style.duration(200); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
  }

  Loader {
    id: loader
    anchors.centerIn: parent
    active: root.component !== null
    sourceComponent: root.component
    onLoaded: {
      Qt.callLater(root.inject)
      Qt.callLater(root.sync)
    }
  }

  onWidgetChanged: sync()
  onBarHostChanged: inject()
  onSettingsChanged: inject()
  onWidgetIdChanged: inject()

  function inject() {
    var target = loader.item
    if (!target) return
    if ("fixedEdge" in target) target.fixedEdge = "center"
    if ("inTraySection" in target) target.inTraySection = false
    if ("underFullscreen" in target) target.underFullscreen = false
    if ("bar" in target) target.bar = root.barHost
    if ("moduleName" in target) target.moduleName = root.widgetId
    if ("settings" in target) target.settings = root.settings || ({})
    // The island interaction layer owns pointer input; keep the widget itself
    // passive so it does not grab hover or clicks from the pill.
    if ("interactive" in target) target.interactive = false
  }

  function sync() {
    var target = loader.item
    var next = false
    if (target) {
      if ("displayMode" in target) {
        next = String(target.displayMode) !== "idle"
      } else if ("mode" in target) {
        var mode = String(target.mode || "")
        next = mode !== "" && mode !== "idle" && mode !== "inactive" && mode !== "off"
      } else if ("active" in target) {
        next = target.active === true
      }
    }
    if (next === isActive) return
    isActive = next
    root.activeChanged(next)
  }

  Connections {
    target: loader.item
    ignoreUnknownSignals: true
    function onDisplayModeChanged() { root.sync() }
    function onModeChanged() { root.sync() }
    function onActiveChanged() { root.sync() }
    function onStaleChanged() { root.sync() }
  }

  Timer {
    interval: 220
    repeat: true
    running: loader.item !== null
    onTriggered: root.sync()
  }
}
