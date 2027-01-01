import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A small stand-in for the stock Bar host so existing bar widgets can be
// mounted inside the island chips without any changes to the widgets.
QtObject {
  id: host

  // The IslandWindow that owns this host.
  property var owner: null
  // The scoped shell facade injected into the dynamic-island plugin.
  property var shell: null

  // ---------------------------------------------------------- bar visuals
  property color foreground: Commons.Color.bar.text
  property color barForeground: Commons.Color.bar.text
  property color background: Commons.Color.bar.background
  property color urgent: Commons.Color.bar.active
  property string fontFamily: owner ? owner.islandFontFamily : Style.font.family
  property string position: "top"
  property bool vertical: false
  property bool barHidden: false
  property bool sessionLocked: false
  property int barSize: owner ? owner.chipBarSize : Style.bar.sizeHorizontal
  property bool transparent: false
  property bool foregroundAnimationEnabled: true
  property bool traySectionDragActive: false
  property bool traySectionPopoutOpen: false
  property var activePopout: null
  property var clickTargets: []
  property var layoutConfig: ({})
  readonly property var foreignPopoutMarker: ({ foreign: true })

  // Extra tokens some custom widgets read directly off the bar.
  readonly property int iconSlot: Style.bar.iconSlot
  readonly property int iconCanvas: Style.bar.iconCanvas
  readonly property int iconFont: Style.bar.iconFont
  readonly property int iconSize: Style.bar.iconSize
  readonly property int statusSlot: Style.bar.statusSlot
  readonly property int sizeHorizontal: Style.bar.sizeHorizontal
  readonly property int sizeVertical: Style.bar.sizeVertical
  readonly property int notchHeight: 0
  readonly property string orientation: "horizontal"
  readonly property bool mirrored: false
  readonly property bool hovered: false
  readonly property bool pressed: false
  readonly property bool centerHoverRevealSuppressed: true

  function barSizeFor(screenName) {
    return host.owner ? Math.max(host.barSize, host.owner.popupTop) : host.barSize
  }

  function showTooltip(target, text) {
    if (host.owner && typeof host.owner.showHostTooltip === "function")
      host.owner.showHostTooltip(target, String(text || ""))
  }

  function hideTooltip(target) {
    if (host.owner && typeof host.owner.hideHostTooltip === "function")
      host.owner.hideHostTooltip(target)
  }

  function registerClickTarget(target) {
    if (host.clickTargets.indexOf(target) !== -1) return
    var next = host.clickTargets.slice()
    next.push(target)
    host.clickTargets = next
  }

  function unregisterClickTarget(target) {
    var at = host.clickTargets.indexOf(target)
    if (at === -1) return
    var next = host.clickTargets.slice()
    next.splice(at, 1)
    host.clickTargets = next
  }

  function requestPopout(ownerObj) {
    if (host.activePopout && host.activePopout !== ownerObj) {
      var previous = host.activePopout
      host.activePopout = null
      if (typeof previous.closeForPopoutSwitch === "function") previous.closeForPopoutSwitch()
      else if (typeof previous.close === "function") previous.close()
    }
    host.activePopout = ownerObj
  }

  function releasePopout(ownerObj) {
    if (host.activePopout === ownerObj) host.activePopout = null
  }

  function notePopoutCard(card) {
    if (host.owner && "lastPopoutCard" in host.owner) host.owner.lastPopoutCard = card
  }

  function popoutCardFor(ownerObj) {
    return null
  }

  function switchPanelFrom(ownerObj, direction) {
    return false
  }

  function targetBelongsToWindow(target, window) {
    return !!(target && target.QsWindow && target.QsWindow.window === window)
  }

  function moduleWidgets(id) {
    if (!host.owner || typeof host.owner.moduleWidgets !== "function") return []
    return host.owner.moduleWidgets(String(id || ""))
  }

  function run(command) {
    if (!host.owner || typeof host.owner.runCommand !== "function") return
    host.owner.runCommand(String(command || ""))
  }

  // No-ops for optional stock-bar APIs custom widgets sometimes poke.
  function setCenterHoverRevealSuppressed(value) {}
  function setOption() {}
  function add() {}
  function remove() {}
  function move() {}
}
