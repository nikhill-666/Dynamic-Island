import QtQuick
import qs.Commons
import qs.Commons as Commons

// Embedded CRT terminal window for the MU/TH/UR launcher: clipped scrolling
// monospace readout with RGB ghost layers, glitch jitter, interference bands,
// scanlines and a slow scan beam. Feed text and scroll offset come from the
// parent (MuthurPanel); this item only draws it.
Item {
  id: root

  property string title: ""
  property string status: ""
  property string bodyText: ""
  property real scroll: 0
  property bool cursorOn: false
  property string cursorGlyph: "\u2588"
  property real lineHeight: 14
  property real fontSize: 9
  property color fg: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property string fontFamily: Style.font.family
  property real glitch: 0
  property real glitchX: 0
  property real glitchY: 0
  property real clock: 0
  property bool active: false
  property bool effectsOn: true
  property bool scanlinesOn: true

  readonly property string displayText: root.bodyText + (root.cursorOn ? root.cursorGlyph : "")
  readonly property real jitterX: root.effectsOn ? root.glitch * root.glitchX * 5.0 : 0
  readonly property real jitterY: root.effectsOn ? root.glitch * root.glitchY * 2.2 : 0
  readonly property real lineTop: 5
  readonly property color ghostRed: "#ff3d5a"
  readonly property color ghostBlue: "#3f8cff"

  opacity: root.effectsOn ? 1.0 - root.glitch * 0.06 * Math.abs(root.glitchY) : 1.0

  Rectangle {
    anchors.fill: parent
    radius: 3
    color: "transparent"
    border.width: 1
    border.color: Util.alpha(root.accent, 0.22)
    clip: true

    // Inner hairline only; the panel stays fully transparent so the veil and
    // desktop show through behind the type, ghosts and scanlines.
    Rectangle {
      anchors.fill: parent
      anchors.margins: 1
      radius: 2
      color: "transparent"
      border.width: 1
      border.color: Util.alpha(root.accent, 0.06)
    }

    // ---- header --------------------------------------------------------
    Item {
      id: header
      x: 1
      y: 1
      width: parent.width - 2
      height: 21

      Rectangle {
        anchors.fill: parent
        color: "transparent"
      }
      Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width
        height: 1
        color: Util.alpha(root.accent, 0.30)
      }
      Text {
        anchors.left: parent.left
        anchors.leftMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.title
        color: Qt.lighter(root.accent, 1.22)
        font.family: root.fontFamily
        font.pixelSize: Math.max(8, root.fontSize - 1)
        font.bold: true
        font.letterSpacing: 1.0
        style: Text.Raised
        styleColor: Qt.rgba(0, 0, 0, 0.78)
      }
      Text {
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.status
        color: root.fg
        opacity: 0.66
        font.family: root.fontFamily
        font.pixelSize: Math.max(8, root.fontSize - 2)
        font.letterSpacing: 0.8
      }
    }

    // ---- scrolling terminal body --------------------------------------
    Item {
      id: body
      x: 1
      y: header.height + 1
      width: parent.width - 2
      height: parent.height - header.height - 2
      clip: true

      // Persistent red/blue ghost layers plus the crisp main text. All three
      // jitter together during a glitch burst.
      Text {
        visible: root.effectsOn
        x: 8 - 1.35 + root.jitterX
        y: root.lineTop - root.scroll + root.jitterY + 0.35
        width: body.width - 16
        textFormat: Text.PlainText
        text: root.displayText
        wrapMode: Text.NoWrap
        color: root.ghostRed
        opacity: 0.16 + root.glitch * 0.34
        font.family: root.fontFamily
        font.pixelSize: root.fontSize
        lineHeightMode: Text.FixedHeight
        lineHeight: root.lineHeight
      }
      Text {
        visible: root.effectsOn
        x: 8 + 1.35 + root.jitterX
        y: root.lineTop - root.scroll - root.jitterY * 0.8 + 0.35
        width: body.width - 16
        textFormat: Text.PlainText
        text: root.displayText
        wrapMode: Text.NoWrap
        color: root.ghostBlue
        opacity: 0.18 + root.glitch * 0.40
        font.family: root.fontFamily
        font.pixelSize: root.fontSize
        lineHeightMode: Text.FixedHeight
        lineHeight: root.lineHeight
      }
      Text {
        id: mainText
        x: 8 + root.jitterX * 0.55
        y: root.lineTop - root.scroll + root.jitterY * 0.5
        width: body.width - 16
        textFormat: Text.PlainText
        text: root.displayText
        wrapMode: Text.NoWrap
        color: root.fg
        opacity: 0.93
        font.family: root.fontFamily
        font.pixelSize: root.fontSize
        lineHeightMode: Text.FixedHeight
        lineHeight: root.lineHeight
        style: Text.Raised
        styleColor: Qt.rgba(0, 0, 0, 0.72)
      }

      // Horizontal interference bands during a glitch burst.
      Rectangle {
        visible: root.effectsOn && root.glitch > 0.04
        x: 0
        y: Math.round(body.height * 0.24 + root.glitchY * 14)
        width: body.width
        height: Math.max(4, Math.round(body.height * 0.032))
        color: Util.alpha(root.accent, 0.12 * root.glitch)
        z: 2
      }
      Rectangle {
        visible: root.effectsOn && root.glitch > 0.04
        x: 0
        y: Math.round(body.height * 0.64 - root.glitchX * 11)
        width: body.width
        height: Math.max(3, Math.round(body.height * 0.022))
        color: Util.alpha(root.ghostRed, 0.12 * root.glitch)
        z: 2
      }

      // Slow phosphor scan beam.
      Rectangle {
        visible: root.active && root.scanlinesOn && !Style.reduceMotion
        x: 0
        width: body.width
        height: 38
        y: ((root.clock * 46) % (body.height + 80)) - 42
        gradient: Gradient {
          GradientStop { position: 0.0; color: "transparent" }
          GradientStop { position: 0.5; color: Util.alpha(root.accent, 0.055) }
          GradientStop { position: 1.0; color: "transparent" }
        }
        z: 2
      }

      // CRT scanlines over the whole body.
      Canvas {
        id: scanlines
        visible: root.scanlinesOn
        anchors.fill: parent
        z: 3
        antialiasing: false
        renderStrategy: Canvas.Cooperative
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onVisibleChanged: if (visible) requestPaint()
        onPaint: {
          var ctx = getContext("2d")
          if (!ctx) return
          ctx.clearRect(0, 0, width, height)
          ctx.fillStyle = "rgba(0,0,0,0.28)"
          for (var y = 0; y < height; y += 3) ctx.fillRect(0, y, width, 1)
          ctx.fillStyle = "rgba(255,255,255,0.025)"
          for (var y2 = 1; y2 < height; y2 += 3) ctx.fillRect(0, y2, width, 1)
        }
      }

    }
  }
}
