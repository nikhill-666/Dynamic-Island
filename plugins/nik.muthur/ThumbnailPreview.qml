import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// Small translucent quick-view / running-app thumbnail card. It sits over the
// lower edge of the left ATMOS terminal, framed by crop markers and wired to
// the main dial with a leader line drawn by MuthurPanel. Quick-view entries
// use archived screenshots from thumbs/; a running desktop app is captured
// live from its toplevel when one can be matched; otherwise it shows standby.
Item {
  id: root

  property string entryCode: ""
  property string entryName: ""
  property string assetSource: ""
  property var liveToplevel: null
  property bool active: false
  property bool effectsOn: true
  property bool scanlinesOn: true
  property color fg: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property string fontFamily: Style.font.family
  property real glitch: 0
  property real glitchX: 0
  property real glitchY: 0
  property real clock: 0

  readonly property bool hasAsset: root.assetSource !== ""
  readonly property bool hasLive: root.liveToplevel !== null
  readonly property string statusText: root.hasLive ? "LIVE" : (root.hasAsset ? "ARCHIVE" : "STANDBY")
  readonly property real jitterX: root.effectsOn ? root.glitch * root.glitchX * 4.2 : 0
  readonly property real jitterY: root.effectsOn ? root.glitch * root.glitchY * 2.2 : 0
  readonly property real ghostX: 1.8 + root.glitch * root.glitchX * 3.2
  readonly property color ghostRed: "#ff3d5a"
  readonly property color ghostBlue: "#3f8cff"

  implicitWidth: 196
  implicitHeight: 142

  // Crop markers sit just outside the card corners, independent of the image
  // jitter so the border stays locked like a camera viewfinder.
  Repeater {
    model: [
      { right: false, bottom: false, rot: 0 },
      { right: true, bottom: false, rot: 90 },
      { right: true, bottom: true, rot: 180 },
      { right: false, bottom: true, rot: 270 }
    ]
    delegate: Item {
      id: crop
      required property var modelData
      width: 11
      height: 11
      x: modelData.right ? root.width - width + 4 : -4
      y: modelData.bottom ? root.height - height + 4 : -4
      rotation: modelData.rot
      z: 6

      Rectangle {
        x: 0
        y: 0
        width: parent.width
        height: 1
        color: root.accent
        opacity: 0.95
      }
      Rectangle {
        x: 0
        y: 0
        width: 1
        height: parent.height
        color: root.accent
        opacity: 0.95
      }
    }
  }

  Rectangle {
    id: card
    anchors.fill: parent
    radius: 4
    color: Qt.rgba(0.012, 0.014, 0.020, 0.64)
    border.width: 1
    border.color: Util.alpha(root.accent, 0.24)
    clip: true

    Rectangle {
      anchors.fill: parent
      anchors.margins: 1
      radius: 3
      color: "transparent"
      border.width: 1
      border.color: Util.alpha(root.accent, 0.07)
    }

    // ---- header --------------------------------------------------------
    Item {
      id: header
      x: 1
      y: 1
      width: parent.width - 2
      height: 20

      Rectangle {
        anchors.fill: parent
        color: Util.alpha(root.accent, 0.10)
      }
      Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width
        height: 1
        color: Util.alpha(root.accent, 0.30)
      }

      Text {
        visible: root.effectsOn
        x: 8 - root.ghostX
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "FEED // " + (root.entryCode || "---")
        color: root.ghostRed
        opacity: 0.24 + root.glitch * 0.36
        font.family: root.fontFamily
        font.pixelSize: Math.max(8, Style.font.caption - 2)
        font.bold: true
        font.letterSpacing: 1.0
      }
      Text {
        visible: root.effectsOn
        x: 8 + root.ghostX
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "FEED // " + (root.entryCode || "---")
        color: root.ghostBlue
        opacity: 0.26 + root.glitch * 0.40
        font.family: root.fontFamily
        font.pixelSize: Math.max(8, Style.font.caption - 2)
        font.bold: true
        font.letterSpacing: 1.0
      }
      Text {
        x: 8 + root.jitterX * 0.4
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "FEED // " + (root.entryCode || "---")
        color: Qt.lighter(root.accent, 1.22)
        font.family: root.fontFamily
        font.pixelSize: Math.max(8, Style.font.caption - 2)
        font.bold: true
        font.letterSpacing: 1.0
      }
      Text {
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.statusText
        color: root.hasLive ? Qt.lighter(root.accent, 1.20)
          : (root.hasAsset ? root.fg : Qt.lighter(root.accent, 1.10))
        opacity: root.hasAsset || root.hasLive
          ? (root.hasLive ? 0.70 + 0.28 * Math.abs(Math.sin(root.clock * 2.5)) : 0.72)
          : 0.48
        font.family: root.fontFamily
        font.pixelSize: Math.max(7, Style.font.caption - 3)
        font.letterSpacing: 0.8
      }
    }

    // ---- thumbnail viewport -------------------------------------------
    Item {
      id: body
      x: 5
      y: header.y + header.height + 4
      width: parent.width - 10
      height: parent.height - header.height - 9
      clip: true

      Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0.010, 0.012, 0.018, 0.52)
      }

      // Faint viewfinder grid behind the image.
      Canvas {
        anchors.fill: parent
        opacity: root.hasAsset || root.hasLive ? 0.0 : 0.38
        onPaint: {
          var ctx = getContext("2d")
          if (!ctx) return
          ctx.clearRect(0, 0, width, height)
          ctx.strokeStyle = Qt.rgba(1, 1, 1, 0.10)
          ctx.lineWidth = 1
          for (var gx = 1; gx < width; gx += 24) {
            ctx.beginPath(); ctx.moveTo(gx + 0.5, 0); ctx.lineTo(gx + 0.5, height); ctx.stroke()
          }
          for (var gy = 1; gy < height; gy += 24) {
            ctx.beginPath(); ctx.moveTo(0, gy + 0.5); ctx.lineTo(width, gy + 0.5); ctx.stroke()
          }
        }
      }

      Item {
        id: imageStack
        x: root.jitterX
        y: root.jitterY
        width: body.width
        height: body.height

        // RGB ghost copies of the archived quick-view screenshot.
        Image {
          visible: root.effectsOn && root.hasAsset
          x: -root.ghostX
          y: root.glitch * root.glitchY * 1.2
          width: imageStack.width
          height: imageStack.height
          source: root.hasAsset ? root.assetSource : ""
          fillMode: Image.PreserveAspectCrop
          asynchronous: true
          cache: true
          opacity: 0.20 + root.glitch * 0.28
          layer.enabled: root.effectsOn && root.hasAsset
          layer.effect: MultiEffect {
            colorization: 1.0
            colorizationColor: root.ghostRed
          }
        }
        Image {
          visible: root.effectsOn && root.hasAsset
          x: root.ghostX
          y: -root.glitch * root.glitchY * 0.9
          width: imageStack.width
          height: imageStack.height
          source: root.hasAsset ? root.assetSource : ""
          fillMode: Image.PreserveAspectCrop
          asynchronous: true
          cache: true
          opacity: 0.22 + root.glitch * 0.34
          layer.enabled: root.effectsOn && root.hasAsset
          layer.effect: MultiEffect {
            colorization: 1.0
            colorizationColor: root.ghostBlue
          }
        }

        // Archived screenshot thumbnail for the quick-view panels.
        Image {
          id: mainImage
          visible: root.hasAsset && !(root.hasLive && liveLoader.item && liveLoader.item.hasContent)
          anchors.fill: parent
          source: root.hasAsset ? root.assetSource : ""
          fillMode: Image.PreserveAspectCrop
          asynchronous: true
          cache: true
          opacity: 0.88
        }

        // Live running-app window capture (matched Toplevel).
        Loader {
          id: liveLoader
          anchors.fill: parent
          active: root.hasLive && root.active
          visible: active && item && item.hasContent
          sourceComponent: Component {
            ScreencopyView {
              width: liveLoader.width
              height: liveLoader.height
              captureSource: root.liveToplevel
              paintCursor: false
              live: root.active
            }
          }
        }

        // Standby placeholder when nothing is running or archived yet.
        Item {
          visible: !(root.hasLive && liveLoader.item && liveLoader.item.hasContent) && !root.hasAsset
          anchors.fill: parent
          Text {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -7
            textFormat: Text.PlainText
            text: root.entryCode || "---"
            color: root.accent
            opacity: 0.72
            font.family: root.fontFamily
            font.pixelSize: 24
            font.bold: true
            font.letterSpacing: 2.0
            style: Text.Raised
            styleColor: Qt.rgba(0, 0, 0, 0.80)
          }
          Text {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 17
            textFormat: Text.PlainText
            text: "NO LIVE FEED"
            color: root.fg
            opacity: 0.52
            font.family: root.fontFamily
            font.pixelSize: Math.max(7, Style.font.caption - 3)
            font.letterSpacing: 1.0
          }
        }
      }

      // Horizontal interference bands during a glitch burst.
      Rectangle {
        visible: root.effectsOn && root.glitch > 0.04
        x: 0
        y: Math.round(body.height * 0.22 + root.glitchY * 12)
        width: body.width
        height: Math.max(3, Math.round(body.height * 0.055))
        color: Util.alpha(root.accent, 0.16 * root.glitch)
        z: 3
      }
      Rectangle {
        visible: root.effectsOn && root.glitch > 0.04
        x: 0
        y: Math.round(body.height * 0.64 - root.glitchX * 10)
        width: body.width
        height: Math.max(2, Math.round(body.height * 0.040))
        color: Util.alpha(root.ghostRed, 0.18 * root.glitch)
        z: 3
      }

      // CRT scanlines confined to the thumbnail viewport.
      Canvas {
        visible: root.scanlinesOn
        anchors.fill: parent
        z: 4
        antialiasing: false
        renderStrategy: Canvas.Cooperative
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onVisibleChanged: if (visible) requestPaint()
        onPaint: {
          var ctx = getContext("2d")
          if (!ctx) return
          ctx.clearRect(0, 0, width, height)
          ctx.fillStyle = "rgba(0,0,0,0.20)"
          for (var y = 0; y < height; y += 3) ctx.fillRect(0, y, width, 1)
          ctx.fillStyle = "rgba(255,255,255,0.022)"
          for (var y2 = 1; y2 < height; y2 += 3) ctx.fillRect(0, y2, width, 1)
        }
      }

      // Slow accent scan beam across the thumbnail viewport.
      Rectangle {
        visible: root.active && root.scanlinesOn && !Style.reduceMotion
        x: 0
        width: body.width
        height: 28
        z: 4
        y: ((root.clock * 26) % (body.height + 56)) - 28
        gradient: Gradient {
          GradientStop { position: 0.0; color: "transparent" }
          GradientStop { position: 0.5; color: Util.alpha(root.accent, 0.055) }
          GradientStop { position: 1.0; color: "transparent" }
        }
      }
    }
  }
}
