import QtQuick
import QtQuick.Effects
import qs.Commons
import qs.Commons as Commons

// Short RGB-split / slice glitch transition for dock popup cards, with an
// optional sustained mode for panels that glitch while active. The root frame
// is fixed and clipped: only the wrapped contents inside flickerLayer jitter,
// flicker and split into red/cyan ghosts. The outer panel card/background
// stays completely still.
Item {
  id: root

  property bool enabled: true
  property bool active: false
  property bool continuous: false
  property real continuousEnergy: 0.62
  property var triggerKey: undefined
  default property alias contentData: content.data

  property color ghostRed: "#ff3b5c"
  property color ghostGreen: "#38ffd0"
  property real energy: 0
  property real jitterX: 0
  property real flicker: 1
  property real ghostRedX: 0
  property real ghostGreenX: 0
  property int glitchTick: 0
  readonly property bool sustained: root.continuous && root.active
    && root.enabled && !Style.reduceMotion
  readonly property bool glitching: root.enabled && !Style.reduceMotion
    && (root.energy > 0.01 || root.sustained)

  clip: true

  function clampEnergy(value) {
    var n = Number(value)
    if (!isFinite(n)) return 0.62
    return Math.max(0.05, Math.min(1, n))
  }

  function sustain() {
    if (!root.continuous || !root.active || !root.enabled || Style.reduceMotion) return
    decay.stop()
    root.energy = root.clampEnergy(root.continuousEnergy)
    stepTimer.restart()
  }

  function burst(strength) {
    if (!root.enabled || Style.reduceMotion) return
    if (root.continuous && root.active) {
      root.sustain()
      return
    }
    var s = strength === undefined ? 1 : Number(strength)
    if (!isFinite(s)) s = 1
    s = Math.max(0.15, Math.min(1, s))
    root.energy = s
    decay.stop()
    decay.from = s
    decay.duration = 300 + Math.round(300 * s)
    decay.restart()
    stepTimer.restart()
  }

  function stop() {
    decay.stop()
    stepTimer.stop()
    root.energy = 0
    root.jitterX = 0
    root.flicker = 1
    root.ghostRedX = 0
    root.ghostGreenX = 0
  }

  onActiveChanged: {
    if (root.active) {
      if (root.continuous) root.sustain()
      else root.burst()
    } else {
      root.stop()
    }
  }
  onContinuousChanged: {
    if (!root.continuous) root.stop()
    else if (root.active && root.enabled && !Style.reduceMotion) root.sustain()
  }
  onContinuousEnergyChanged: {
    if (!root.continuous || !root.active || !root.enabled || Style.reduceMotion) return
    decay.stop()
    root.energy = root.clampEnergy(root.continuousEnergy)
  }
  onTriggerKeyChanged: {
    if (root.active) root.burst()
  }
  onEnabledChanged: {
    if (!root.enabled) root.stop()
    else if (root.continuous && root.active) root.sustain()
  }
  Component.onCompleted: {
    if (root.active) Qt.callLater(function() {
      if (!root.active) return
      if (root.continuous) root.sustain()
      else root.burst()
    })
  }

  NumberAnimation {
    id: decay
    target: root
    property: "energy"
    from: 1
    to: 0
    duration: 560
    easing.type: Easing.InQuad
  }

  Timer {
    id: stepTimer
    interval: 32
    repeat: true
    running: root.glitching
    onTriggered: {
      var e = root.energy
      root.glitchTick++
      root.jitterX = (Math.random() * 2 - 1) * 5.5 * e
      root.ghostRedX = (1.4 + Math.random() * 4.0) * e
      root.ghostGreenX = -(1.2 + Math.random() * 3.2) * e
      root.flicker = (Math.random() < 0.24 * e) ? (1 - 0.38 * e) : 1
    }
  }

  // Everything inside this layer is contents-only. The panel background/card
  // lives outside GlitchFrame, so the container never jitters.
  Item {
    id: flickerLayer
    anchors.fill: parent
    opacity: root.flicker
    transform: Translate { x: root.jitterX }

    Item {
      id: tintLayer
      anchors.fill: parent
      layer.enabled: root.glitching
      layer.smooth: true
      layer.effect: MultiEffect {
        shadowEnabled: true
        shadowColor: root.ghostRed
        shadowHorizontalOffset: root.ghostRedX
        shadowVerticalOffset: 0
        shadowBlur: 0.0
        shadowOpacity: 0.9
      }

      Item {
        id: content
        anchors.fill: parent
        layer.enabled: root.glitching
        layer.smooth: true
        layer.effect: MultiEffect {
          shadowEnabled: true
          shadowColor: root.ghostGreen
          shadowHorizontalOffset: root.ghostGreenX
          shadowVerticalOffset: 0
          shadowBlur: 0.0
          shadowOpacity: 0.8
        }
      }
    }
  }

  Canvas {
    id: bars
    anchors.fill: parent
    visible: root.glitching
    opacity: 0.85
    property int tick: root.glitchTick
    onTickChanged: if (visible) requestPaint()
    onVisibleChanged: if (visible) requestPaint()
    onPaint: {
      var ctx = getContext("2d")
      var w = width
      var h = height
      if (w <= 0 || h <= 0) return
      ctx.clearRect(0, 0, w, h)
      if (!root.glitching) return
      var e = root.energy
      for (var i = 0; i < 8; i++) {
        var y = Math.floor(Math.random() * h)
        var bh = 1 + Math.floor(Math.random() * 3)
        var bw = w * (0.22 + Math.random() * 0.78)
        var bx = (Math.random() * 2 - 1) * 16 * e
        var col = i % 3 === 0 ? root.ghostRed
          : (i % 3 === 1 ? root.ghostGreen : Commons.Color.accent)
        ctx.fillStyle = "rgba(" + Math.round(col.r * 255) + ","
          + Math.round(col.g * 255) + "," + Math.round(col.b * 255) + ","
          + (0.08 + 0.32 * e * Math.random()) + ")"
        ctx.fillRect(bx, y, bw, bh)
      }
    }
  }
}
