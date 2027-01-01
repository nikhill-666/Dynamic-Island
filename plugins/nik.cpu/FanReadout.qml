import QtQuick
import qs.Commons
import qs.Ui

// One fan readout: an animated fan glyph, the fan's name, and its current RPM.
//
// The spin has three stages, chosen from the RPM so the glyph matches what the
// firmware is doing: stationary at 0, slow below `slowRpm`, medium below
// `fastRpm`, and fast at or above it. Rotation is advanced from the panel's
// shared 30fps clock rather than a per-fan animation, because changing an
// animation's duration mid-flight jumps the angle; accumulating here keeps the
// fan turning smoothly as it spins up or down.
Item {
  id: root

  property string label: "FAN"
  property real rpm: 0
  property real slowRpm: 3500
  property real fastRpm: 6000

  property bool active: true
  property real nowMs: 0

  property string fontFamily: "monospace"
  property color textPrimary: "#cacccc"
  property color textSecondary: "#aeb9bf"
  property color textMeta: "#5e6066"

  readonly property int stage: rpm <= 0 ? 0
    : rpm < slowRpm ? 1
      : rpm < fastRpm ? 2 : 3

  // One revolution's duration in milliseconds. Slow, medium, fast. The
  // displayed period eases toward this target, so crossing an RPM threshold
  // changes the spin speed gradually instead of snapping between gears.
  readonly property real targetPeriodMs: stage === 1 ? 2200
    : stage === 2 ? 900
      : stage === 3 ? 380 : 2200
  property real spinPeriodMs: targetPeriodMs

  Behavior on spinPeriodMs {
    NumberAnimation {
      duration: Style.duration(500)
      easing.type: Easing.OutCubic
    }
  }

  property real angle: 0
  property real lastTickMs: 0

  readonly property real iconBox: Style.font.iconLarge + Style.spacing.xs

  implicitWidth: iconBox + Style.spacing.sm + body.implicitWidth
  implicitHeight: body.implicitHeight

  onNowMsChanged: advance(nowMs)
  onActiveChanged: {
    if (!active) {
      angle = 0
      lastTickMs = 0
    }
  }
  onRpmChanged: if (rpm <= 0) angle = 0

  function advance(now) {
    if (!active) {
      lastTickMs = now
      return
    }
    if (lastTickMs <= 0) {
      lastTickMs = now
      return
    }

    var dt = now - lastTickMs
    lastTickMs = now

    // Reopening the panel, or a stalled UI, leaves a large gap. Treat it as a
    // single frame rather than spinning the glyph through several turns.
    if (!(dt > 0) || dt > 250) dt = 33

    if (stage <= 0) {
      angle = 0
      return
    }

    angle = (angle + 360 * dt / spinPeriodMs) % 360
  }

  Row {
    id: row
    width: parent.width
    spacing: Style.spacing.sm

    Item {
      width: root.iconBox
      height: body.implicitHeight

      // OpticalGlyph, not a bare Text: a font glyph's ink is not centered in
      // its advance box (side bearings and ascent/descent are asymmetric), so
      // rotating the Text's box makes the fan appear to wobble around an
      // off-centre axis. OpticalGlyph places the painted ink at the item's
      // centre, so rotating the item spins on the visual axis.
      OpticalGlyph {
        anchors.centerIn: parent
        width: root.iconBox
        height: root.iconBox
        // nf-md-fan, U+F0210
        text: "\u{F0210}"
        fontFamily: root.fontFamily
        fontSize: Style.font.iconLarge
        paintedSize: Style.font.iconLarge
        color: root.textSecondary
        rotation: root.angle
        transformOrigin: Item.Center
      }
    }

    Column {
      id: body
      width: parent.width - root.iconBox - row.spacing
      spacing: 0

      Text {
        text: root.label
        textFormat: Text.PlainText
        color: root.textMeta
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 1
      }

      Text {
        text: Math.round(root.rpm) + " RPM"
        textFormat: Text.PlainText
        color: root.textPrimary
        font.family: root.fontFamily
        font.pixelSize: Style.font.title
        font.bold: true
        elide: Text.ElideRight
      }
    }
  }
}
