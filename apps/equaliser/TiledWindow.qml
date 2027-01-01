// TiledWindow.qml — base type for the "tiled widget" class.
//
// A Quickshell FloatingWindow: a REAL Hyprland toplevel (tileable, resizable,
// movable via the compositor), unlike the layer-shell PanelWindow class the
// regular desktop widgets use. Key differences from a PanelWindow widget:
//   * The compositor owns size/position. Set implicit* sizes (the default size
//     when floated); the window fills its tile slot when tiled.
//   * No anchors/margins/exclusionMode/WlrLayershell/screen — all removed.
//   * Move by dragging the header: this file's handle calls startSystemMove(),
//     so the compositor does the moving (no hyprctl-cursor hack).
//   * No close button in the UI — it is a window, Super-Q / the WM closes it.
//
// Content laid out with a filled ColumnLayout: a draggable header on top and
// your body below via the default `body` property. Adaptive geometry comes free:
// row/col bindings can use contentWidth / contentHeight (= fill minus margin)
// so the widget reflows as Hyprland resizes it.
//
// `headerExtra` is a Component slot for live controls on the right of the
// header (the CPU Monitor puts its load-band chip and pause control there):
// give it a Component whose root is a Row of controls. The drag MouseArea is
// declared *under* the header row so those controls get the clicks and the
// empty header still drags the window.
//
// Usage (put this file next to your widget QML in ~/.config/quickshell/):
//   import QtQuick
//   import QtQuick.Layouts
//   TiledWindow {
//     windowTitle: "MY WINDOW"
//     subtitle: "host"
//     accent: "#75aadb"
//     Rectangle { Layout.fillWidth: true; Layout.fillHeight: true; color: ... }
//   }
//
// See TILED-WIDGETS.md for the full class conventions.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland

FloatingWindow {
  id: root

  // ---- head -----------------------------------------------------------------
  property string windowTitle: "TILED WIDGET"
  property string subtitle: ""
  property int headerHeight: 44   // room for title + subtitle
  // When true the built-in header is hidden and the body fills the whole
  // window height; the panel draws its own overlay title/controls.
  property bool overlayHeader: false
  property int margin: 8
  property int minWidth: 240
  property int minHeight: 150
  property int defaultWidth: 380
  property int defaultHeight: 200
  property color background: Qt.rgba(0.05, 0.07, 0.10, 0.92)
  property color foreground: Qt.rgba(0.64, 0.85, 0.88, 1)
  property color accent: Qt.rgba(0.46, 0.67, 0.86, 1)
  property color muted: Qt.rgba(0.41, 0.43, 0.45, 1)
  property string fontFamily: "JetBrainsMono Nerd Font"
  property int baseFontSize: 11

  // ---- adaptive geometry ----------------------------------------------------
  // Actual window size is compositor-owned; these are the sizes your body can
  // bind to so it reflows when Hyprland tiles/resizes the window.
  readonly property real pad: root.margin
  readonly property real contentWidth: Math.max(1, root.width - root.margin * 2)
  readonly property real contentHeight: Math.max(1, root.height - root.margin * 2 - (root.overlayHeader ? 0 : root.headerHeight + 4))

  default property alias body: bodyHost.data
  // live hover state for the whole window (full-window overlay handler below)
  readonly property bool hovered: windowHover.hovered
  property Component headerExtra: null

  title: root.windowTitle
  minimumSize: Qt.size(root.minWidth, root.minHeight)
  implicitWidth: root.defaultWidth
  implicitHeight: root.defaultHeight
  visible: true
  color: "transparent"

  Rectangle {
    anchors.fill: parent
    color: root.background
    radius: 8
  }

  ColumnLayout {
    anchors.fill: parent
    anchors.margins: root.margin
    spacing: root.overlayHeader ? 0 : 4

    // ── drag header ──
    Rectangle {
      visible: !root.overlayHeader
      Layout.fillWidth: true
      Layout.preferredHeight: root.overlayHeader ? 0 : root.headerHeight
      color: "transparent"
      radius: 4

      // Compositor-driven move: drag the whole window like any other,
      // no cursor-position tracing needed. Declared first so it sits *under*
      // the header row: controls in `headerExtra` win the clicks, while the
      // title, subtitle and empty space fall through to this area.
      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.SizeAllCursor
        onPressed: (mouse) => { if (mouse.button === Qt.LeftButton) root.startSystemMove() }
      }

      RowLayout {
        anchors.fill: parent
        spacing: 8

        // Title block matches the Network Diagnostics app: large, bold,
        // wide-tracked title in the foreground colour with a dim subtitle
        // underneath (hostname), rather than a small accent caption.
        ColumnLayout {
          spacing: 1
          Text {
            text: root.windowTitle.toUpperCase()
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: 18
            font.bold: true
            font.letterSpacing: 2
          }
          Text {
            text: root.subtitle
            visible: root.subtitle !== ""
            color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.42)
            font.family: root.fontFamily
            font.pixelSize: 10
          }
        }

        Item { Layout.fillWidth: true }

        // live controls (empty by default)
        Loader {
          id: headerExtraHost
          Layout.alignment: Qt.AlignVCenter
          sourceComponent: root.headerExtra
        }
      }
    }

    // ── body slot ──
    Item {
      id: bodyHost
      Layout.fillWidth: true
      Layout.fillHeight: true
    }
  }

  // Full-window hover tracker. Sits above the layout only as a passive
  // handler (no pointer buttons accepted), so it never blocks clicks.
  Item {
    anchors.fill: parent
    z: 1000
    HoverHandler {
      id: windowHover
    }
  }
}
