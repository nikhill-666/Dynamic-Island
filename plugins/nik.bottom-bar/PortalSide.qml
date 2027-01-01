import QtQuick
import Quickshell
import Quickshell.Wayland

// Narrow portal side: a 3px side bar plus rounded inner-corner fillets where
// it meets the top shelf and the bottom dock. The surface is wider than the
// exclusive zone so the fillets can paint over the desktop corner while the
// exclusive area stays 3px. Input passes through (empty mask).
PanelWindow {
  id: root

  property string edge: "left"
  property bool active: true
  property int bottomLift: 0
  property int sideWidth: 10
  property int cornerRadius: 10
  property int bleed: 1
  property color bgColor: "#101315"

  anchors.top: true
  anchors.bottom: true
  anchors.left: root.edge === "left"
  anchors.right: root.edge === "right"
  implicitWidth: root.sideWidth + root.cornerRadius
  // Extend the surface into the dock by 1px so fractional scaling cannot leave
  // a translucent seam at the bottom junction.
  margins {
    bottom: -root.bleed
  }
  color: "transparent"
  visible: root.active
  exclusionMode: root.active ? ExclusionMode.Normal : ExclusionMode.Ignore
  exclusiveZone: root.active ? root.sideWidth : 0
  WlrLayershell.namespace: "nik.bottom-bar.portal-" + root.edge
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

  mask: Region {
    Region { x: 0; y: 0; width: 0; height: 0 }
  }

  function paint(ctx) {
    var W = width
    var H = height
    ctx.clearRect(0, 0, W, H)
    if (!root.active || W <= 0 || H <= 0) return

    var S = root.sideWidth
    var R = root.cornerRadius
    var dpr = root.screen && root.screen.devicePixelRatio ? root.screen.devicePixelRatio : 1
    // Snap the bar's inner edge outward to a physical pixel so the fractional
    // logical width does not left/right-blend a bright line with the wallpaper.
    var barW = Math.max(S, Math.ceil(S * dpr) / dpr)
    var baseH = H - root.bleed

    ctx.save()
    if (root.edge === "right") {
      ctx.translate(W, 0)
      ctx.scale(-1, 1)
    }
    ctx.fillStyle = root.bgColor

    // Side bar column (full surface height, including the bleed into the dock).
    ctx.fillRect(0, 0, barW, H)

    // The layer surface spans the usable height between the top shelf and the
    // bottom dock exclusive zone, so local y=0 meets the top shelf and local
    // y=baseH meets the dock. bottomLift raises the bottom fillet while the dock
    // is temporarily expanded upward over the window area (unlocked hover).
    ctx.beginPath()
    ctx.moveTo(S, 0)
    ctx.lineTo(S, R)
    ctx.arc(S + R, R, R, Math.PI, Math.PI * 1.5, false)
    ctx.closePath()
    ctx.fill()

    var y = baseH - R - root.bottomLift
    ctx.beginPath()
    ctx.moveTo(S, y + R)
    ctx.lineTo(S, y)
    ctx.arc(S + R, y, R, Math.PI, Math.PI * 0.5, true)
    ctx.closePath()
    ctx.fill()

    ctx.restore()
  }

  Canvas {
    id: canvas
    anchors.fill: parent
    onPaint: root.paint(getContext("2d"))
  }

  onActiveChanged: canvas.requestPaint()
  onBottomLiftChanged: canvas.requestPaint()
  onSideWidthChanged: canvas.requestPaint()
  onCornerRadiusChanged: canvas.requestPaint()
  onBgColorChanged: canvas.requestPaint()
  onWidthChanged: canvas.requestPaint()
  onHeightChanged: canvas.requestPaint()
  onScreenChanged: canvas.requestPaint()
  Component.onCompleted: canvas.requestPaint()
}
