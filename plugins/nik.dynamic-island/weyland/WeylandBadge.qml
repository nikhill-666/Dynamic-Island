import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons

// Static Weyland-Yutani Corp badge used as a faint backdrop behind the
// spinning Arch wireframe in the weather panel. The PNG is frame 0 of the
// vector-derived lockup; the GPU tint recolours its yellow W in the theme
// accent and grey triangles/text in the theme foreground, then adds a CRT
// glitch/static pass (slice tears, RGB ghost split, scanlines, grain, snow).
Item {
  id: root

  property bool active: false
  property bool glitchEnabled: true
  property real glitchStrength: 1.0
  property bool useThemeColors: true

  property real _glitchTime: 0
  readonly property bool glitching: root.active && root.visible && root.glitchEnabled
    && root.glitchStrength > 0 && !Style.reduceMotion

  readonly property color brandW: "#ffff00"
  readonly property color brandRest: "#b2b2b2"
  readonly property color wColor: root.useThemeColors ? Commons.Color.accent : root.brandW
  readonly property color restColor: root.useThemeColors ? Commons.Color.foreground : root.brandRest

  readonly property real srcW: 380
  readonly property real srcH: 192
  implicitWidth: 220
  implicitHeight: Math.round(width * srcH / srcW)

  FrameAnimation {
    running: root.glitching
    onTriggered: root._glitchTime += Math.min(0.05, frameTime)
  }

  Image {
    id: badge
    anchors.fill: parent
    source: Qt.resolvedUrl("weyland-badge.png")
    fillMode: Image.Stretch
    cache: false
    smooth: true
    visible: false
    onStatusChanged: {
      if (status === Image.Error)
        console.warn("nik.dynamic-island: weyland-badge.png failed to load")
    }
  }

  ShaderEffectSource {
    id: badgeSource
    anchors.fill: parent
    sourceItem: badge
    live: true
    hideSource: false
    smooth: true
    visible: false
    onSourceItemChanged: scheduleUpdate()
  }

  ShaderEffect {
    anchors.fill: parent
    visible: root.visible
    blending: true
    property color wColor: root.wColor
    property color restColor: root.restColor
    property real glitchTime: root._glitchTime
    property real glitchAmount: root.glitching ? root.glitchStrength : 0.0
    property variant frames: badgeSource
    vertexShader: Qt.resolvedUrl("weyland-tint.vert.qsb")
    fragmentShader: Qt.resolvedUrl("weyland-tint.frag.qsb")
  }
}
