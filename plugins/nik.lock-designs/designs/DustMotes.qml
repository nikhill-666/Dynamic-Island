// name: Dust Motes
// description: Fine dust drifting through a shaft of theme light, clock at its heart
//
// SmoothPixels original. Three depths of dust — tiny far specks, soft mid
// motes, a few close ones with a halo — wander at random, flicker out at the
// end of a short life and come back somewhere else. They float inside one
// slow, breathing shaft of light tinted by the theme accent; the clock, date
// and the password field or fingerprint prompt sit in the middle of it.
// Nothing is downloaded, every colour comes from the active theme, and all
// motion stops while the display is blanked or a picker thumbnail is paused.
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import qs.Commons
import qs.Commons as Commons
import qs.Ui

DesignBase {
  id: lock
  inputItem: field.input

  readonly property real u: Math.min(width, height) / 100
  readonly property int dustCount: 170
  property var dust: []

  // With a print enrolled, the lock screen opens on the same square sensor
  // card the polkit agent uses instead of the password pill. The hidden field
  // keeps keyboard focus: the first character typed brings it back (and Esc
  // empties it and returns here). A failed password stays in the field so the
  // error is visible; checking a password keeps the field up too.
  readonly property bool fingerprintMode: lock.fingerprintConfigured
    && !lock.authenticatingPassword
    && lock.passwordText.length === 0
    && lock.failureMessage.length === 0
  // Time and date decrypt first (~3.2 s); the biometrics captions wait for
  // them to finish and then follow a couple of seconds later.
  readonly property int biometricsFxDelay: 5500
  // Lift only the scanner card, leaving the caption where it sits.
  readonly property int fingerprintCardLift: 30

  function rand(a, b) { return a + Math.random() * (b - a) }

  readonly property color warmGlow: "#ffb469"

  function spawnDust(fresh) {
    // Bias toward the small, far end: plenty of specks, few big ones. About
    // one mote in fifty carries a warm glow and fizzles in instead.
    var depth = Math.pow(Math.random(), 0.72)
    var speed = 2 + depth * 11
    var warm = Math.random() < 0.02
    var base = u * (0.035 + depth * depth * 0.18)
    return {
      depth: depth,
      warm: warm,
      x: rand(0, width),
      y: rand(0, height),
      vx: rand(-1, 1) * speed,
      vy: rand(-1, 1) * speed - 1.5,
      size: base * (warm ? 1.5 : 1),
      alpha: (0.13 + depth * depth * 0.48) * (warm ? 1.6 : 1),
      age: fresh ? rand(0, 9) : 0,
      life: rand(8, 18)
    }
  }

  function resetDust() {
    var list = []
    for (var i = 0; i < dustCount; i++) list.push(spawnDust(true))
    dust = list
  }

  // Lifecycle opacity: an ordinary mote fades in, holds, then flickers out.
  // A warm one fizzles in — a fast, bright stutter that settles into its glow —
  // and goes out the same way, a little slower.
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
    // A warm mote never settles: for its whole life it keeps spitting and
    // stuttering like a spark, on top of the fizzle in and out.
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

  // One timer walks the whole field and writes position/opacity onto the
  // items. Each mote then damages only its own few pixels, which is far
  // cheaper than repainting a full-surface canvas at the same rate.
  function dustTick() {
    if (dust.length !== dustCount) resetDust()
    var dt = 1 / 24
    for (var i = 0; i < dust.length; i++) {
      var m = dust[i]
      m.age += dt
      if (m.age >= m.life) { dust[i] = spawnDust(false); continue }
      // Random walk: a little push each frame, a gentle upward draft, and a
      // speed cap so nobody streaks across the lock screen.
      var jitter = m.warm ? 3.2 : 1
      m.vx += rand(-1, 1) * 7 * dt * (0.4 + m.depth) * jitter
      m.vy += rand(-1, 1) * 7 * dt * (0.4 + m.depth) * jitter - 0.5 * dt
      var maxV = (3 + m.depth * 10) * (m.warm ? 1.6 : 1)
      var sp = Math.sqrt(m.vx * m.vx + m.vy * m.vy)
      if (sp > maxV) { m.vx *= maxV / sp; m.vy *= maxV / sp }
      m.x += m.vx * dt
      m.y += m.vy * dt
      if (m.x < -12) m.x = width + 12
      if (m.x > width + 12) m.x = -12
      if (m.y < -12) m.y = height + 12
      if (m.y > height + 12) m.y = -12

      var it = moteField.itemAt(i)
      if (!it) continue
      var s = m.size
      it.depth = m.depth
      it.width = s
      it.height = s
      it.warm = m.warm
      it.moteColor = m.warm ? warmGlow : Commons.Color.foreground
      it.x = m.x - s / 2
      it.y = m.y - s / 2
      it.opacity = alphaOf(m)
    }
  }

  Component.onCompleted: { resetDust(); Qt.callLater(dustTick) }
  onWidthChanged: resetDust()
  onHeightChanged: resetDust()

  Timer {
    interval: 42
    repeat: true
    running: lock.videoPlaying
    onTriggered: lock.dustTick()
  }

  Rectangle {
    anchors.fill: parent
    gradient: Gradient {
      GradientStop { position: 0; color: lock.deepen(Commons.Color.background, 1.62) }
      GradientStop { position: 0.48; color: lock.deepen(Commons.Color.background, 1.22) }
      GradientStop { position: 1; color: lock.deepen(Commons.Color.background, 1.5) }
    }
  }

  // The desktop wallpaper, softened with blur only. The gradient beneath is
  // only the fallback while the wallpaper loads (or when there is none).
  // Load synchronously and cache: the lock surface must never show the dark
  // fallback while the wallpaper decodes. The ?v=backgroundVersion query in
  // fileUrl() still busts the cache when the wallpaper changes.
  Image {
    id: wallpaper
    anchors.fill: parent
    source: lock.loadBackground ? lock.fileUrl(lock.backgroundPath) : ""
    fillMode: Image.PreserveAspectCrop
    asynchronous: false
    cache: true
    sourceSize.width: width
    sourceSize.height: height
  }

  MultiEffect {
    anchors.fill: wallpaper
    source: wallpaper
    autoPaddingEnabled: false
    blurEnabled: lock.loadBackground && wallpaper.status === Image.Ready
    blur: 0.3
    blurMax: 96
    blurMultiplier: 1.1
    saturation: 0
    brightness: 0
  }

  // Blur only: the wallpaper keeps its own brightness and saturation. The
  // theme-tinted scrim and bottom shade were removed so the lock screen shows
  // the same image, just softened.

  // The light itself: a soft accent bloom where the shaft enters the frame.
  Shape {
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
      strokeWidth: 0
      fillGradient: RadialGradient {
        centerX: lock.width * 0.14
        centerY: -lock.height * 0.06
        focalX: centerX
        focalY: centerY
        centerRadius: lock.height * 1.0
        GradientStop { position: 0; color: lock.withAlpha(Commons.Color.accent, 0.12) }
        GradientStop { position: 0.42; color: lock.withAlpha(Commons.Color.accent, 0.035) }
        GradientStop { position: 1; color: "transparent" }
      }
      PathSvg { path: "M 0 0 H " + lock.width + " V " + lock.height + " H 0 Z" }
    }
  }

  // The shaft: one broad band of accent light raking down from the top left,
  // breathing gently so the dust has something to move through.
  Rectangle {
    width: parent.width * 1.1
    height: parent.height * 1.7
    x: -width * 0.42
    y: -height * 0.28
    rotation: -22
    transformOrigin: Item.Center
    opacity: 0.5
    gradient: Gradient {
      orientation: Gradient.Horizontal
      GradientStop { position: 0.0; color: "transparent" }
      GradientStop { position: 0.46; color: lock.withAlpha(Commons.Color.accent, 0.07) }
      GradientStop { position: 0.62; color: lock.withAlpha(Commons.Color.accent, 0.035) }
      GradientStop { position: 1.0; color: "transparent" }
    }
  }

  // The field now sits on the blurred wallpaper alone; the old bottom shade
  // would have dimmed the lower half, so it is gone.

  Component {
    id: warmGlowComponent

    Shape {
      preferredRendererType: Shape.CurveRenderer
      ShapePath {
        strokeWidth: 0
        fillGradient: RadialGradient {
          centerX: width / 2
          centerY: height / 2
          focalX: centerX
          focalY: centerY
          centerRadius: width / 2
          GradientStop { position: 0.0; color: Qt.rgba(1.0, 0.82, 0.60, 0.75) }
          GradientStop { position: 0.2; color: Qt.rgba(1.0, 0.72, 0.42, 0.38) }
          GradientStop { position: 0.55; color: Qt.rgba(1.0, 0.64, 0.34, 0.11) }
          GradientStop { position: 1.0; color: "transparent" }
        }
        PathSvg { path: "M 0 0 H " + width + " V " + height + " H 0 Z" }
      }
    }
  }

  Repeater {
    id: moteField
    model: lock.dustCount
    delegate: Item {
      id: mote
      required property int index
      property real depth: 0
      property bool warm: false
      property color moteColor: Commons.Color.foreground
      width: 1
      height: 1
      opacity: 0

      // The closest cold motes get one soft disc. A warm one gets a real
      // radial bloom, loaded only while that mote is alive.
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
        width: mote.width * 12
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

  MouseArea {
    anchors.fill: parent
    hoverEnabled: true
    onClicked: { lock.wakeRequested(); lock.forcePasswordFocus() }
    onPositionChanged: lock.wakeRequested()
  }

  Column {
    anchors.horizontalCenter: parent.horizontalCenter
    y: Math.round(parent.height * 0.26)
    spacing: Math.round(lock.u * 1.1)

    TtfxText {
      anchors.horizontalCenter: parent.horizontalCenter
      text: lock.clock("HH:mm")
      textRenderType: Text.CurveRendering
      color: Commons.Color.foreground
      fontFamily: lock.displayFont
      pixelSize: Math.round(lock.u * 3.75)
      fontWeight: Font.Light
      letterSpacing: lock.u * 0.36
      active: lock.inputEnabled && lock.snapshotMode !== true && lock.snapshotBare !== true

      // A soft, slightly lowered shadow keeps the clock legible against a
      // bright patch of the blurred wallpaper without tinting the glyphs.
      layer.enabled: true
      layer.effect: MultiEffect {
        shadowEnabled: true
        shadowColor: "black"
        shadowBlur: 0.85
        shadowOpacity: 0.55
        shadowVerticalOffset: Math.round(lock.u * 0.2)
      }
    }
    TtfxText {
      anchors.horizontalCenter: parent.horizontalCenter
      text: Qt.formatDate(lock.now, "dddd d MMMM").toUpperCase()
      color: lock.withAlpha(Commons.Color.foreground, 0.55)
      fontFamily: lock.displayFont
      pixelSize: Math.round(lock.u * 1.2)
      letterSpacing: lock.u * 0.22
      active: lock.inputEnabled && lock.snapshotMode !== true && lock.snapshotBare !== true
    }
  }

  PasswordField {
    id: field
    lock: lock
    anchors.horizontalCenter: parent.horizontalCenter
    y: Math.round(parent.height * 0.5 + lock.u * 9)
    width: Math.round(lock.u * 34)
    height: Math.round(lock.u * 4.6)
    radius: height / 2
    outlineThickness: 0
    fontScale: 1.05
    placeholderFontScale: 0.75
    color: lock.withAlpha(Commons.Color.lock.background, 0.82)
    placeholder: "Password"
    // Still mounted and focused in fingerprint mode, only unseen, so the
    // first keystroke reveals it without losing that character.
    opacity: (lock.snapshotBare === true || lock.fingerprintMode) ? 0 : 1
    Behavior on opacity { NumberAnimation { duration: Style.duration(160); easing.type: Easing.InOutQuad } }
  }

  // The authorization card from the polkit dialog, in place of the password
  // pill while the sensor is the default way in. Typing still works: the
  // hidden PasswordField has focus and fades in on the first character.
  Column {
    id: fingerprintPrompt
    visible: lock.fingerprintMode && lock.snapshotMode !== true && lock.snapshotBare !== true
    anchors.horizontalCenter: parent.horizontalCenter
    y: field.y + field.height / 2 - height / 2
    spacing: Math.round(lock.u * 1.05)

    readonly property real cardSize: Math.round(lock.u * 10)

    Item {
      id: fingerprintCardSlot
      anchors.horizontalCenter: parent.horizontalCenter
      width: fingerprintPrompt.cardSize
      height: fingerprintPrompt.cardSize

      BorderSurface {
      anchors.horizontalCenter: parent.horizontalCenter
      y: -lock.fingerprintCardLift
      width: fingerprintPrompt.cardSize
      height: fingerprintPrompt.cardSize
      radius: Style.cornerRadius
      color: lock.withAlpha(Commons.Color.polkit.background, 0.35)
      borderSpec: Border.surfaceSpec("polkit", "border", Commons.Color.polkit.border,
        Math.max(1, Style.space(2)), "border-alpha")

      // A thin scanline sweeps the whole card up and down, lighting a fine
      // grid as it passes. The grid fades out behind the sweep and slightly
      // ahead of it, so the card reads as a live sensor rather than a static
      // icon. The field fills the card; internal grid lines and the sweep
      // limits stay clear of the rounded corners.
      Item {
        id: scanField
        anchors.fill: parent
        clip: true

        property real scanPos: edgePos
        property int dir: 1
        readonly property real edgePos: Math.max(0.06, Math.min(0.2,
          Style.cornerRadius / Math.max(1, height)))
        readonly property real scanY: scanPos * height
        readonly property int rows: 8
        readonly property int cols: 8
        readonly property int segments: 12
        readonly property real cellW: width / cols
        readonly property real cellH: height / rows
        readonly property real trail: height * 0.55
        readonly property real lead: height * 0.2

        function glowAt(y) {
          var dy = (y - scanField.scanY) * scanField.dir
          var d = dy < 0 ? -dy / scanField.trail : dy / scanField.lead
          if (d >= 1) return 0
          var f = 1 - d
          return f * f
        }

        SequentialAnimation {
          loops: Animation.Infinite
          running: fingerprintPrompt.visible && lock.videoPlaying
          NumberAnimation {
            target: scanField
            property: "scanPos"
            from: scanField.edgePos; to: 1 - scanField.edgePos
            duration: Style.duration(1700)
            easing.type: Easing.InOutSine
            onStarted: scanField.dir = 1
          }
          NumberAnimation {
            target: scanField
            property: "scanPos"
            from: 1 - scanField.edgePos; to: scanField.edgePos
            duration: Style.duration(1700)
            easing.type: Easing.InOutSine
            onStarted: scanField.dir = -1
          }
        }

        // Horizontal grid lines: whole lines at each row boundary.
        Repeater {
          model: scanField.rows - 1
          Rectangle {
            required property int index
            x: 0
            y: Math.round(scanField.cellH * (index + 1))
            width: scanField.width
            height: 1
            color: Commons.Color.polkit.accent
            opacity: scanField.glowAt(y + 0.5) * 0.65
          }
        }

        // Vertical grid lines are split into short segments so only the part
        // beside the sweep lights up and the tail fades smoothly.
        Repeater {
          model: (scanField.cols - 1) * scanField.segments
          Rectangle {
            required property int index
            readonly property int col: Math.floor(index / scanField.segments) + 1
            readonly property real segH: scanField.height / scanField.segments
            x: Math.round(scanField.cellW * col)
            y: Math.round(segH * (index % scanField.segments))
            width: 1
            height: Math.max(1, Math.round(segH) + 1)
            color: Commons.Color.polkit.accent
            opacity: scanField.glowAt(y + height / 2) * 0.45
          }
        }

        Rectangle {
          width: scanField.width
          height: Math.max(6, Math.round(Style.space(6)))
          x: 0
          y: Math.round(scanField.scanY - height / 2)
          color: Commons.Color.polkit.accent
          opacity: 0.12
        }
        Rectangle {
          width: scanField.width
          height: Math.max(1, Style.space(1))
          x: 0
          y: Math.round(scanField.scanY - height / 2)
          color: Commons.Color.polkit.accent
          opacity: 0.9
        }
      }

      OpticalGlyph {
        anchors.centerIn: parent
        width: Math.round(fingerprintPrompt.cardSize * 0.5)
        height: width
        text: "\udb80\ude37"
        fontFamily: Style.font.menuFamily
        fontSize: Math.round(fingerprintPrompt.cardSize * 0.5)
        color: lock.fingerprintSucceeded ? "#3FB950" : Commons.Color.polkit.accent
      }
      }
    }

    TtfxText {
      anchors.horizontalCenter: parent.horizontalCenter
      text: "Biometrics Identity Required"
      color: lock.withAlpha(Commons.Color.foreground, 0.82)
      fontFamily: Style.font.family
      pixelSize: Math.round(lock.u * 1.25)
      active: lock.inputEnabled && lock.snapshotMode !== true && lock.snapshotBare !== true
      startDelayMs: lock.biometricsFxDelay
    }

    // Invisible spacer keeping the old second-line height so the caption
    // above stays put while only the scanner card is lifted.
    Item {
      width: 1
      height: hintMetrics.height
      TextMetrics {
        id: hintMetrics
        font.family: Style.font.family
        font.pixelSize: Math.round(lock.u * 1.0)
        text: "Mg"
      }
    }
  }
}
