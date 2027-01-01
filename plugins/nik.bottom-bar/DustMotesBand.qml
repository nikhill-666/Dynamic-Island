import QtQuick
import QtQuick.Effects
import qs.Commons
import qs.Commons as Commons

// A narrow band of the lock screen's dust motes drifting through the dock's
// center slot. Same three depths, soft life-cycle fades and rare warm glowing
// ember as the screensaver, condensed into a strip ~18px tall. Display-paced
// with FrameAnimation (~60 fps) and only running while visible.
Item {
  id: root

  property bool running: false
  property color baseColor: Commons.Color.foreground
  property int moteCount: 36
  property var dust: []

  readonly property color warmGlowColor: "#ffb469"

  implicitWidth: 200
  implicitHeight: 18

  function rand(a, b) { return a + Math.random() * (b - a) }

  function spawnDust(fresh) {
    var depth = Math.pow(Math.random(), 0.72)
    var speed = 3 + depth * 11
    var warm = Math.random() < 0.03
    var base = 1.0 + depth * depth * 2.2
    return {
      depth: depth,
      warm: warm,
      x: rand(0, Math.max(1, width)),
      y: rand(2, Math.max(3, height - 2)),
      vx: rand(-1, 1) * speed,
      vy: rand(-0.7, 0.7) * speed,
      size: base * (warm ? 1.45 : 1),
      alpha: (0.14 + depth * depth * 0.50) * (warm ? 1.55 : 1),
      age: fresh ? rand(0, 8) : 0,
      life: rand(8, 18)
    }
  }

  function resetDust() {
    var list = []
    for (var i = 0; i < root.moteCount; i++) list.push(root.spawnDust(true))
    root.dust = list
  }

  function alphaOf(m) {
    var a = m.alpha
    var remain = m.life - m.age
    if (m.age < 1.6) {
      if (m.warm) {
        var spark = Math.abs(Math.sin(m.age * 53) * Math.sin(m.age * 89 + 0.7))
        a *= (0.10 + 0.90 * spark) * (0.2 + 0.8 * Math.min(1, m.age / 1.6))
      } else {
        a *= Math.min(1, m.age / 1.2)
      }
    }
    if (m.warm) {
      var p = m.age * (34 + m.depth * 26) + m.x * 0.06 + m.y * 0.04
      var fizz = Math.abs(Math.sin(p) * Math.sin(p * 1.73 + 1.3) * Math.sin(p * 0.57 + 0.4))
      a *= 0.32 + 0.68 * fizz
    }
    var span = m.warm ? 2.2 : 1.8
    if (remain < span) {
      var t = m.age + m.depth * 3
      var flicker = Math.abs(Math.sin(t * 41) * Math.sin(t * 67 + 1.7))
      a *= (0.15 + 0.85 * flicker) * Math.max(0, remain / span)
    }
    return a
  }

  function tick(dt) {
    if (!(dt > 0)) return
    var w = Math.max(1, width)
    var h = Math.max(4, height)
    if (root.dust.length !== root.moteCount) root.resetDust()
    for (var i = 0; i < root.dust.length; i++) {
      var m = root.dust[i]
      m.age += dt
      if (m.age >= m.life) {
        root.dust[i] = root.spawnDust(false)
        m = root.dust[i]
      }
      var jitter = m.warm ? 3.0 : 1
      m.vx += root.rand(-1, 1) * 7 * dt * (0.4 + m.depth) * jitter
      m.vy += root.rand(-1, 1) * 5 * dt * (0.4 + m.depth) * jitter - 0.35 * dt
      var maxV = (4 + m.depth * 10) * (m.warm ? 1.5 : 1)
      var sp = Math.sqrt(m.vx * m.vx + m.vy * m.vy)
      if (sp > maxV) {
        m.vx *= maxV / sp
        m.vy *= maxV / sp
      }
      m.x += m.vx * dt
      m.y += m.vy * dt
      if (m.x < -8) m.x = w + 8
      if (m.x > w + 8) m.x = -8
      if (m.y < 2) { m.y = 2; m.vy = Math.abs(m.vy) * 0.8 }
      if (m.y > h - 2) { m.y = h - 2; m.vy = -Math.abs(m.vy) * 0.8 }

      var it = moteField.itemAt(i)
      if (!it) continue
      var s = m.size
      it.depth = m.depth
      it.width = s
      it.height = s
      it.warm = m.warm
      it.moteColor = m.warm ? root.warmGlowColor : root.baseColor
      it.x = m.x - s / 2
      it.y = m.y - s / 2
      it.opacity = root.alphaOf(m)
    }
  }

  Component.onCompleted: {
    root.resetDust()
    Qt.callLater(function() { root.tick(0.016) })
  }
  onWidthChanged: root.resetDust()
  onHeightChanged: root.resetDust()

  FrameAnimation {
    running: root.running && root.visible
    onTriggered: root.tick(Math.min(0.05, frameTime))
  }

  Component {
    id: warmGlowComponent

    Item {
      Rectangle {
        anchors.centerIn: parent
        width: parent.width * 0.38
        height: width
        radius: width / 2
        color: "#ff9f43"
        opacity: 0.45
        layer.enabled: true
        layer.smooth: true
        layer.effect: MultiEffect {
          blurEnabled: true
          blur: 0.95
          blurMax: 20
        }
      }
      Rectangle {
        anchors.centerIn: parent
        width: parent.width * 0.18
        height: width
        radius: width / 2
        color: "#ffb469"
        opacity: 0.50
      }
    }
  }

  Repeater {
    id: moteField
    model: root.moteCount
    delegate: Item {
      id: mote
      required property int index
      property real depth: 0
      property bool warm: false
      property color moteColor: Commons.Color.foreground
      width: 1
      height: 1
      opacity: 0

      Rectangle {
        anchors.centerIn: parent
        width: mote.warm ? 0 : mote.width * (mote.depth > 0.72 ? 2.4 + mote.depth * 2.2 : 0)
        height: width
        radius: width / 2
        color: mote.moteColor
        opacity: 0.16
      }
      Loader {
        anchors.centerIn: parent
        width: mote.width * 10
        height: width
        active: mote.warm
        sourceComponent: warmGlowComponent
      }
      Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: mote.moteColor
      }
    }
  }
}
