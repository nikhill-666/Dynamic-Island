import QtQuick
import qs.Commons
import qs.Commons as Commons

// The wireframe heart of the MU/TH/UR launcher.
//
// Two transparent Canvases share one geometry:
//   • base   — orbit, graduation ticks, channel arcs, nodes and the core rim.
//              It repaints only when selection, filter, size or theme changes.
//   • motion — gyroscope, rotating collar, radar sweep, data pulses, targeting
//              brackets and the open scan. It repaints at 30 fps while open.
//
// Splitting the static wireframe from the moving marks keeps the animated dial
// light on the CPU without giving up any of its vector detail.
Item {
  id: root

  // Geometry (logical pixels, measured from the centre of the canvas).
  property real orbit: 350
  property real core: 142

  // Motion.
  property real clock: 0
  property real openPhase: 1

  // Selection and visible slice state. `items` and `sectors` only contain the
  // entries the wheel is showing (one channel, or the current search hits).
  property int selectedSlot: 0
  property int hoveredSlot: -1
  property var items: []
  property var sectors: []

  // Theme roles.
  property color foreground: "#cacccc"
  property color accentColor: "#cacccc"
  property color warningColor: "#c4a35a"
  property color urgentColor: "#c4a35a"

  function repaintBase() { base.requestPaint() }
  function repaintMotion() { motion.requestPaint() }

  onOrbitChanged: { root.repaintBase(); root.repaintMotion() }
  onCoreChanged: { root.repaintBase(); root.repaintMotion() }
  onWidthChanged: { root.repaintBase(); root.repaintMotion() }
  onHeightChanged: { root.repaintBase(); root.repaintMotion() }
  onSelectedSlotChanged: root.repaintBase()
  onHoveredSlotChanged: root.repaintBase()
  onItemsChanged: root.repaintBase()
  onSectorsChanged: root.repaintBase()
  onForegroundChanged: { root.repaintBase(); root.repaintMotion() }
  onAccentColorChanged: { root.repaintBase(); root.repaintMotion() }
  onWarningColorChanged: { root.repaintBase(); root.repaintMotion() }
  onUrgentColorChanged: { root.repaintBase(); root.repaintMotion() }
  onClockChanged: root.repaintMotion()
  onOpenPhaseChanged: root.repaintMotion()

  // ── static base ────────────────────────────────────────────────────────
  Canvas {
    id: base
    anchors.fill: parent
    antialiasing: true
    renderStrategy: Canvas.Cooperative

    onPaint: {
      var ctx = getContext("2d")
      if (!ctx) return
      ctx.clearRect(0, 0, width, height)

      var count = root.items.length
      if (width < 120 || height < 120) return

      var R = root.orbit
      var C = root.core
      var TAU = Math.PI * 2
      var HALF = Math.PI / 2
      var step = count > 0 ? TAU / count : 0
      var cx = width / 2
      var cy = height / 2

      var fg = root.foreground
      var accent = root.accentColor
      var warning = root.warningColor

      function rgba(c, a) {
        var alpha = Math.max(0, Math.min(1, a))
        return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + ","
          + Math.round(c.b * 255) + "," + alpha + ")"
      }

      function black(a) {
        return "rgba(0,0,0," + Math.max(0, Math.min(1, a)) + ")"
      }

      function catColor(id) {
        if (id === "views") return warning
        return accent
      }

      function angleOf(slot) {
        return HALF + slot * step
      }

      function strokeArc(r, a0, a1, color, alpha, w, glow, halo) {
        if (halo > 0) {
          ctx.beginPath()
          ctx.arc(0, 0, r, a0, a1)
          ctx.strokeStyle = black(halo)
          ctx.lineWidth = w + 2.4
          ctx.stroke()
        }
        if (glow > 0) {
          ctx.beginPath()
          ctx.arc(0, 0, r, a0, a1)
          ctx.strokeStyle = rgba(color, alpha * glow)
          ctx.lineWidth = w + 5.5
          ctx.stroke()
        }
        ctx.beginPath()
        ctx.arc(0, 0, r, a0, a1)
        ctx.strokeStyle = rgba(color, alpha)
        ctx.lineWidth = w
        ctx.stroke()
      }

      function strokeCircle(r, color, alpha, w, glow, halo) {
        strokeArc(r, 0, TAU, color, alpha, w, glow || 0, halo || 0)
      }

      function line(x0, y0, x1, y1, color, alpha, w) {
        ctx.beginPath()
        ctx.moveTo(x0, y0)
        ctx.lineTo(x1, y1)
        ctx.strokeStyle = rgba(color, alpha)
        ctx.lineWidth = w
        ctx.lineCap = "butt"
        ctx.stroke()
      }

      // Per-dash arcs share one path and one stroke: each moveTo lands on the
      // start of the next arc, so no chord is added between dashes.
      function dashedCircle(r, dash, gap, color, alpha, w) {
        var period = dash + gap
        ctx.beginPath()
        for (var a = 0; a < TAU - 0.0001; a += period) {
          var e = Math.min(a + dash, TAU)
          if (e <= a) continue
          ctx.moveTo(Math.cos(a) * r, Math.sin(a) * r)
          ctx.arc(0, 0, r, a, e)
        }
        ctx.strokeStyle = rgba(color, alpha)
        ctx.lineWidth = w
        ctx.stroke()
      }

      function radialDashed(angle, r0, r1, dash, gap, color, alpha, w) {
        var x = Math.cos(angle)
        var y = Math.sin(angle)
        var span = r1 - r0
        var period = dash + gap
        ctx.beginPath()
        for (var d = 0; d < span; d += period) {
          var e = Math.min(span, d + dash)
          if (e <= d) continue
          ctx.moveTo(x * (r0 + d), y * (r0 + d))
          ctx.lineTo(x * (r0 + e), y * (r0 + e))
        }
        ctx.strokeStyle = rgba(color, alpha)
        ctx.lineWidth = w
        ctx.stroke()
      }

      // A ring of ticks drawn as two paths (minor and major) instead of 70
      // individual strokes.
      function tickRing(countTicks, rBase, minorLen, majorLen, every, stepAngle) {
        for (var pass = 0; pass < 2; pass++) {
          var major = pass === 1
          ctx.beginPath()
          for (var k = 0; k < countTicks; k++) {
            if ((k % every === 0) !== major) continue
            var a = k * stepAngle
            var r1 = rBase - (major ? majorLen : minorLen)
            ctx.moveTo(Math.cos(a) * rBase, Math.sin(a) * rBase)
            ctx.lineTo(Math.cos(a) * r1, Math.sin(a) * r1)
          }
          ctx.strokeStyle = rgba(fg, major ? 0.56 : 0.26)
          ctx.lineWidth = major ? 1.1 : 0.8
          ctx.stroke()
        }
      }

      function nodeRing(nx, ny, nr, color, alpha, w, glow, halo) {
        if (halo > 0) {
          ctx.beginPath()
          ctx.arc(nx, ny, nr, 0, TAU)
          ctx.strokeStyle = black(halo)
          ctx.lineWidth = w + 2.2
          ctx.stroke()
        }
        if (glow > 0) {
          ctx.beginPath()
          ctx.arc(nx, ny, nr, 0, TAU)
          ctx.strokeStyle = rgba(color, alpha * glow)
          ctx.lineWidth = w + 5
          ctx.stroke()
        }
        ctx.beginPath()
        ctx.arc(nx, ny, nr, 0, TAU)
        ctx.strokeStyle = rgba(color, alpha)
        ctx.lineWidth = w
        ctx.stroke()
      }

      ctx.save()
      ctx.translate(cx, cy)

      // ---- outer architecture ------------------------------------------
      strokeCircle(R, accent, 0.20, 0.8, 0, 0)

      // Graduated track just inside the orbit.
      strokeCircle(R - 24, accent, 0.30, 1.0, 0, 0.30)
      tickRing(72, R - 24, 6, 11, 3, TAU / 72)
      strokeCircle(R - 40, accent, 0.12, 0.7, 0, 0)

      // Dashed band between the inner lane and the channel arcs.
      dashedCircle(R - 58, 0.030, 0.058, accent, 0.18, 0.8)

      // ---- channel arcs --------------------------------------------------
      var sectorList = root.sectors
      for (var s = 0; s < sectorList.length; s++) {
        var sec = sectorList[s]
        var col = catColor(sec.id)
        var arcR = R - 42
        // Cap the padding so a channel with few nodes or a single search hit
        // draws a focused arc around its nodes instead of a near-full circle.
        var pad = Math.min(step * 0.44, 0.1745)
        var a0 = angleOf(sec.start) - pad
        var a1 = angleOf(sec.end) + pad

        ctx.beginPath()
        ctx.arc(0, 0, arcR, a0, a1)
        ctx.strokeStyle = black(0.34)
        ctx.lineWidth = 4.8
        ctx.stroke()
        ctx.beginPath()
        ctx.arc(0, 0, arcR, a0, a1)
        ctx.strokeStyle = rgba(col, 0.22)
        ctx.lineWidth = 7.5
        ctx.stroke()
        ctx.beginPath()
        ctx.arc(0, 0, arcR, a0, a1)
        ctx.strokeStyle = rgba(col, 0.84)
        ctx.lineWidth = 2.4
        ctx.stroke()

        // End caps, like brackets closing each channel.
        for (var e = 0; e < 2; e++) {
          var ea = e === 0 ? a0 : a1
          line(Math.cos(ea) * (arcR - 6), Math.sin(ea) * (arcR - 6),
            Math.cos(ea) * (arcR + 6), Math.sin(ea) * (arcR + 6), col, 0.86, 1.5)
        }

        // Channel boundary spokes.
        var boundary = angleOf(sec.start) - step * 0.5
        radialDashed(boundary, C + 36, R - 46, 7, 6, accent, 0.16, 0.8)
      }

      // ---- core rim ------------------------------------------------------
      strokeCircle(C, accent, 0.86, 1.5, 0.26, 0.34)

      // Fine ticks around the core's outer lane (major on every fifth tick).
      for (var pass = 0; pass < 2; pass++) {
        var cmajor = pass === 1
        ctx.beginPath()
        for (var ct = 0; ct < 60; ct++) {
          if ((ct % 5 === 0) !== cmajor) continue
          var ca = ct * TAU / 60 + HALF
          var ci = C + 29
          var co = ci + (cmajor ? 7 : 3.5)
          ctx.moveTo(Math.cos(ca) * ci, Math.sin(ca) * ci)
          ctx.lineTo(Math.cos(ca) * co, Math.sin(ca) * co)
        }
        ctx.strokeStyle = rgba(fg, cmajor ? 0.42 : 0.22)
        ctx.lineWidth = cmajor ? 1.0 : 0.8
        ctx.stroke()
      }

      // ---- nodes ---------------------------------------------------------
      var sel = root.selectedSlot
      var hasSel = sel >= 0 && sel < count

      for (var i = 0; i < count; i++) {
        var item = root.items[i]
        var na = angleOf(i)
        var nx = Math.cos(na) * R
        var ny = Math.sin(na) * R
        var ncol = catColor(item.category)
        var isSel = hasSel && i === sel
        var isHover = i === root.hoveredSlot && !isSel

        // Leader tick out to the label fan.
        var leadAlpha = isSel ? 0.88 : (isHover ? 0.72 : 0.34)
        line(Math.cos(na) * (R + 18), Math.sin(na) * (R + 18),
          Math.cos(na) * (R + 31), Math.sin(na) * (R + 31),
          isSel ? fg : ncol, leadAlpha, isSel ? 1.4 : 0.9)

        var nr = isSel ? 16 : (isHover ? 14 : 11.5)
        var baseAlpha = isSel ? 1.0 : (isHover ? 0.94 : 0.58)

        // Dark halo under every node keeps the luminaire readable over a
        // bright wallpaper without drawing a panel behind the wheel.
        ctx.beginPath()
        ctx.arc(nx, ny, nr + (isSel ? 5 : 2), 0, TAU)
        ctx.fillStyle = black(isSel ? 0.46 : 0.30)
        ctx.fill()

        // A translucent centre, not a card: just enough tint for the microcode.
        ctx.beginPath()
        ctx.arc(nx, ny, nr, 0, TAU)
        ctx.fillStyle = rgba(ncol, isSel ? 0.24 : 0.13)
        ctx.fill()

        nodeRing(nx, ny, nr, ncol, baseAlpha, isSel ? 1.8 : 1.25,
          isSel ? 0.36 : 0, isSel ? 0.28 : 0)

        if (isHover && !isSel) {
          ctx.beginPath()
          ctx.arc(nx, ny, nr + 5.5, 0, TAU)
          ctx.strokeStyle = rgba(ncol, 0.45)
          ctx.lineWidth = 1.0
          ctx.stroke()
        }
      }

      ctx.restore()
    }
  }

  // ── moving marks ───────────────────────────────────────────────────────
  Canvas {
    id: motion
    anchors.fill: parent
    antialiasing: true
    renderStrategy: Canvas.Cooperative

    onPaint: {
      var ctx = getContext("2d")
      if (!ctx) return
      ctx.clearRect(0, 0, width, height)

      var count = root.items.length
      if (width < 120 || height < 120) return

      var t = root.clock
      var R = root.orbit
      var C = root.core
      var TAU = Math.PI * 2
      var HALF = Math.PI / 2
      var step = count > 0 ? TAU / count : 0
      var cx = width / 2
      var cy = height / 2

      var fg = root.foreground
      var accent = root.accentColor
      var warning = root.warningColor

      function rgba(c, a) {
        var alpha = Math.max(0, Math.min(1, a))
        return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + ","
          + Math.round(c.b * 255) + "," + alpha + ")"
      }

      function catColor(id) {
        if (id === "views") return warning
        return accent
      }

      function angleOf(slot) {
        return HALF + slot * step
      }

      function dot(x, y, radius, color, alpha, glow) {
        if (glow > 0) {
          ctx.beginPath()
          ctx.arc(x, y, radius + 5, 0, TAU)
          ctx.fillStyle = rgba(color, alpha * 0.14 * glow)
          ctx.fill()
        }
        ctx.beginPath()
        ctx.arc(x, y, radius, 0, TAU)
        ctx.fillStyle = rgba(color, alpha)
        ctx.fill()
      }

      function strokeArc(r, a0, a1, color, alpha, w, glow) {
        if (glow > 0) {
          ctx.beginPath()
          ctx.arc(0, 0, r, a0, a1)
          ctx.strokeStyle = rgba(color, alpha * glow)
          ctx.lineWidth = w + 5.5
          ctx.stroke()
        }
        ctx.beginPath()
        ctx.arc(0, 0, r, a0, a1)
        ctx.strokeStyle = rgba(color, alpha)
        ctx.lineWidth = w
        ctx.stroke()
      }

      function line(x0, y0, x1, y1, color, alpha, w) {
        ctx.beginPath()
        ctx.moveTo(x0, y0)
        ctx.lineTo(x1, y1)
        ctx.strokeStyle = rgba(color, alpha)
        ctx.lineWidth = w
        ctx.lineCap = "butt"
        ctx.stroke()
      }

      function dashedCircle(r, dash, gap, offset, color, alpha, w) {
        var period = dash + gap
        ctx.beginPath()
        for (var a = 0; a < TAU - 0.0001; a += period) {
          var s = a + offset
          var e = Math.min(s + dash, a + period, TAU + offset)
          if (e <= s) continue
          ctx.moveTo(Math.cos(s) * r, Math.sin(s) * r)
          ctx.arc(0, 0, r, s, e)
        }
        ctx.strokeStyle = rgba(color, alpha)
        ctx.lineWidth = w
        ctx.stroke()
      }

      function radialDashed(angle, r0, r1, dash, gap, color, alpha, w, phase) {
        var x = Math.cos(angle)
        var y = Math.sin(angle)
        var span = r1 - r0
        var period = dash + gap
        var start = ((phase || 0) * period) % period
        ctx.beginPath()
        for (var d = start - period; d < span; d += period) {
          var s = Math.max(0, d)
          var e = Math.min(span, d + dash)
          if (e <= s) continue
          ctx.moveTo(x * (r0 + s), y * (r0 + s))
          ctx.lineTo(x * (r0 + e), y * (r0 + e))
        }
        ctx.strokeStyle = rgba(color, alpha)
        ctx.lineWidth = w
        ctx.stroke()
      }

      function ellipseOrbit(rot, radius, squash, color, alpha, w) {
        ctx.save()
        ctx.rotate(rot)
        ctx.scale(1, squash)
        ctx.beginPath()
        ctx.arc(0, 0, radius, 0, TAU)
        ctx.strokeStyle = rgba(color, alpha)
        ctx.lineWidth = w
        ctx.stroke()
        ctx.restore()
      }

      function ellipsePoint(rot, radius, squash, a) {
        var ex = Math.cos(a) * radius
        var ey = Math.sin(a) * radius * squash
        return {
          x: ex * Math.cos(rot) - ey * Math.sin(rot),
          y: ex * Math.sin(rot) + ey * Math.cos(rot)
        }
      }

      ctx.save()
      ctx.translate(cx, cy)

      // ---- gyroscope behind the readout ----------------------------------
      var gyroR = C * 0.84
      var squash = 0.33
      var ga0 = t * 0.16
      var ga1 = -t * 0.11 + Math.PI / 3
      var ga2 = t * 0.085 + Math.PI * 2 / 3
      ellipseOrbit(ga0, gyroR, squash, accent, 0.23, 0.85)
      ellipseOrbit(ga1, gyroR, squash, fg, 0.17, 0.85)
      ellipseOrbit(ga2, gyroR, squash, accent, 0.21, 0.85)
      var gh0 = ellipsePoint(ga0, gyroR, squash, t * 0.44)
      var gh1 = ellipsePoint(ga1, gyroR, squash, -t * 0.37 + 2.0)
      var gh2 = ellipsePoint(ga2, gyroR, squash, t * 0.33 + 4.1)
      dot(gh0.x, gh0.y, 2.1, fg, 0.74, 1)
      dot(gh1.x, gh1.y, 1.8, warning, 0.68, 1)
      dot(gh2.x, gh2.y, 1.8, accent, 0.80, 1)

      // ---- rotating core collar ------------------------------------------
      var collarR = C + 12
      var collarRot = t * 0.15
      ctx.lineCap = "butt"
      for (var c = 0; c < 4; c++) {
        var c0 = collarRot + c * Math.PI / 2 + 0.18
        ctx.beginPath()
        ctx.arc(0, 0, collarR, c0, c0 + 1.02)
        ctx.strokeStyle = rgba(fg, 0.30)
        ctx.lineWidth = 5.5
        ctx.stroke()
        ctx.beginPath()
        ctx.arc(0, 0, collarR, c0, c0 + 1.02)
        ctx.strokeStyle = rgba(fg, 0.62)
        ctx.lineWidth = 1.5
        ctx.stroke()
      }
      dashedCircle(C + 22, 0.15, 0.20, -t * 0.10, accent, 0.42, 1.25)

      // ---- channel beads ---------------------------------------------------
      var sectorList = root.sectors
      for (var s = 0; s < sectorList.length; s++) {
        var sec = sectorList[s]
        var col = catColor(sec.id)
        var arcR = R - 42
        // Cap the padding so a channel with few nodes or a single search hit
        // draws a focused arc around its nodes instead of a near-full circle.
        var pad = Math.min(step * 0.44, 0.1745)
        var a0 = angleOf(sec.start) - pad
        var a1 = angleOf(sec.end) + pad
        var beadA = a0 + (a1 - a0) * ((t * 0.035 + s * 0.29) % 1)
        dot(Math.cos(beadA) * arcR, Math.sin(beadA) * arcR, 2.0, col, 0.86, 1)
      }

      // ---- radar sweep -----------------------------------------------------
      var sweep = t * 0.26 - HALF
      var trail = 0.92
      var segs = 9
      ctx.lineCap = "butt"
      for (var q = 0; q < segs; q++) {
        var qa1 = sweep - trail * q / segs
        var qa0 = sweep - trail * (q + 1) / segs
        ctx.beginPath()
        ctx.arc(0, 0, R - 9, qa0, qa1)
        ctx.strokeStyle = rgba(fg, 0.24 * (1 - q / segs))
        ctx.lineWidth = 2.0
        ctx.stroke()
      }
      line(Math.cos(sweep) * (R - 44), Math.sin(sweep) * (R - 44),
        Math.cos(sweep) * (R - 1), Math.sin(sweep) * (R - 1), fg, 0.52, 1.0)
      dot(Math.cos(sweep) * (R - 9), Math.sin(sweep) * (R - 9), 2.2, fg, 0.8, 1)

      // ---- selected spoke & targeting brackets ------------------------------
      var sel = root.selectedSlot
      var hasSel = sel >= 0 && sel < count
      if (hasSel) {
        var selColor = catColor(root.items[sel].category)
        var sa = angleOf(sel)
        var spokeIn = C + 36
        var spokeOut = R - 26
        radialDashed(sa, spokeIn, spokeOut, 6, 7, selColor, 0.42, 1.15, -t * 0.20)
        for (var p = 0; p < 2; p++) {
          var f = (t * 0.34 + p * 0.5) % 1
          var pr = spokeIn + (spokeOut - spokeIn) * f
          var fade = Math.sin(f * Math.PI)
          dot(Math.cos(sa) * pr, Math.sin(sa) * pr, 1.9, fg, 0.72 * fade, 1)
        }

        // Counter-rotating brackets around the active node (node radius 16).
        var nx = Math.cos(sa) * R
        var ny = Math.sin(sa) * R
        var br = 24
        var brot = -t * 0.55
        ctx.lineCap = "round"
        for (var b = 0; b < 4; b++) {
          var bc = brot + b * Math.PI / 2 + Math.PI / 4
          ctx.beginPath()
          ctx.arc(nx, ny, br, bc - 0.34, bc + 0.34)
          ctx.strokeStyle = rgba(fg, 0.94)
          ctx.lineWidth = 1.7
          ctx.stroke()
        }
        ctx.beginPath()
        ctx.arc(nx, ny, br, 0, TAU)
        ctx.strokeStyle = rgba(fg, 0.13)
        ctx.lineWidth = 0.8
        ctx.stroke()
      }

      // ---- open lock-on scan ------------------------------------------------
      var phase = Math.max(0, Math.min(1, root.openPhase))
      if (phase < 0.999) {
        var eased = 1 - Math.pow(1 - phase, 3)
        var scanAlpha = 1 - eased
        ctx.lineCap = "round"
        strokeArc(R - 9, HALF, HALF + TAU * eased, fg, 0.78 * scanAlpha, 2.0, 0.6)
        strokeArc(C + 12, HALF, HALF - TAU * eased, accent, 0.75 * scanAlpha, 1.5, 0.5)
        dot(Math.cos(HALF + TAU * eased) * (R - 9), Math.sin(HALF + TAU * eased) * (R - 9),
          3.0, fg, 0.95 * scanAlpha, 1)
      }

      ctx.restore()
    }
  }
}
