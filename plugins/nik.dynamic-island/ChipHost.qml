import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// One live bar widget mounted inside the expanded island pill. It intercepts
// pointer input so selecting a chip can drive the island's own interaction
// while the real widget stays alive (and its native panel stays anchored to
// its own button inside this slot).
Item {
  id: root

  property string widgetId: ""
  property var component: null
  property var settings: ({})
  property var barHost: null
  property string displayName: ""
  property bool active: false
  property bool hovered: false

  signal openStateChanged(bool open)

  property Item widget: loader.item
  property bool lastOpen: false

  readonly property real contentWidth: widget && widget.visible ? Math.max(0, widget.implicitWidth) : 0
  readonly property real contentHeight: widget && widget.visible ? Math.max(0, widget.implicitHeight) : 0

  readonly property real chipWidth: Math.max(36, contentWidth + 16)
  width: chipWidth
  height: 34
  implicitWidth: width
  implicitHeight: height

  Behavior on width {
    NumberAnimation { duration: Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
  }

  Rectangle {
    anchors.fill: parent
    radius: 10
    color: root.active
      ? Util.alpha(Commons.Color.accent, 0.20)
      : (root.hovered ? Util.alpha(Commons.Color.popups.text, 0.10) : "transparent")
    border.width: root.active ? 1 : 0
    border.color: Util.alpha(Commons.Color.accent, 0.55)

    Behavior on color {
      ColorAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
    }
  }

  Loader {
    id: loader
    anchors.centerIn: parent
    z: 1
    active: root.component !== null
    sourceComponent: root.component
    onLoaded: {
      Qt.callLater(root.inject)
      root.syncOpen()
    }
  }

  onWidgetChanged: root.syncOpen()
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
  }

  function isOpen() {
    return loader.item ? loader.item.opened === true : false
  }

  function syncOpen() {
    var open = isOpen()
    if (open === lastOpen) return
    lastOpen = open
    root.openStateChanged(open)
  }

  Connections {
    target: loader.item
    ignoreUnknownSignals: true
    function onOpenedChanged() { root.syncOpen() }
  }

  // Some cloned widgets keep the panel state inside a Loader and don't expose
  // an `opened` notify signal we can rely on; a light poll keeps the island
  // in sync with them.
  Timer {
    interval: 280
    repeat: true
    running: loader.item !== null
    onTriggered: root.syncOpen()
  }
}
