import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Catalog.js" as Catalog
import "AppDiscovery.js" as AppDiscovery
import "TerminalFeeds.js" as TerminalFeeds

// MU/TH/UR // INTERFACE 801 — a circular launch matrix over tinted glass.
//
// The shell mounts this file once (`keepLoaded: true`). A keybind calls
// `open()`, Esc or an empty click calls `close()`, and choosing an entry closes
// the wheel and hands the launch to `Commons.Util.execArgv`. The window is a
// full-screen OverlayWindow: no card, only a radial theme-tinted veil, vector
// wireframe, glyphs and nodes.
//
//   omarchy-shell shell toggle nik.muthur '{}'
//   omarchy-shell shell toggle nik.muthur '{"id":"timer"}'
//   omarchy-shell shell toggle nik.muthur '{"query":"quick timer"}'
//   omarchy-shell nik.muthur snapshot
Item {
  id: root

  property var shell: null
  property var manifest: null

  // Shell contract: toggle() reads `opened`.
  property bool opened: false
  // Keeps the layer surface mapped through the short fade-out.
  property bool closing: false

  readonly property string moduleName: "nik.muthur"

  // ── catalog ──────────────────────────────────────────────────────────
  // Curated Catalog.js entries + locally published apps discovered from
  // ~/.local/share/applications (AppDiscovery.js). catalogRevision bumps after
  // Catalog.setDynamic() so the bindings below refresh.
  property int catalogRevision: 0
  property var discoveredThumbIds: ({})
  readonly property var items: { root.catalogRevision; return Catalog.all() }
  readonly property var categories: Catalog.categories()
  readonly property int itemCount: root.items.length
  readonly property int discoveredCount: { root.catalogRevision; return Catalog.dynamicIds().length }
  readonly property string defaultChannel: root.categories.length > 0 ? root.categories[0].id : "apps"
  readonly property string homeDir: Quickshell.env("HOME")
  readonly property string applicationsDir: root.homeDir + "/.local/share/applications"
  readonly property string thumbsDir: decodeURIComponent(String(Qt.resolvedUrl("thumbs")).replace(/^file:\/\//, ""))
  readonly property string discoverScript: decodeURIComponent(String(Qt.resolvedUrl("discover-apps.sh")).replace(/^file:\/\//, ""))
  property string desktopSignature: ""
  property bool discoveryPending: false

  // ── theme ────────────────────────────────────────────────────────────
  readonly property color fgColor: Commons.Color.foreground
  readonly property color accentColor: Commons.Color.accent
  readonly property color warningColor: Commons.Color.warning
  readonly property color urgentColor: Commons.Color.urgent
  readonly property string displayFont: Style.font.family

  // ── state ────────────────────────────────────────────────────────────
  property string activeChannel: root.defaultChannel
  property int selectedSlot: 0
  property int lastSlot: 0
  property int hoveredSlot: -1
  property string query: ""
  property real clock: 0
  property real openPhase: 1
  property real glitch: 0
  property real glitchJx: 0
  property real glitchJy: 0
  property real glitchBandA: 0.28
  property real glitchBandB: 0.62
  property real decryptProgress: 1
  property int decryptFrame: 0
  property bool cursorOn: true
  property string clockText: "--:--:--"
  property var pendingArgv: []
  property real wheelAccum: 0
  property real frameAccum: 0
  // Hover only starts selecting after the pointer actually moves while the
  // launcher is open, so a resting cursor that happens to sit over a label
  // cannot steal the initial selection when the wheel fades in.
  property bool hoverArmed: false

  // Channel transition: the wheel spins/fades out, the channel swaps at the
  // midpoint, then the new channel spins/fades in.
  property bool channelSwitching: false
  property bool channelQueued: false
  property string channelTarget: ""
  property int channelDir: 1
  property real wheelOpacity: 1
  property real wheelSpin: 0
  property real wheelScale: 1
  // Wheel rotation in visible-slot units. At rest the selected visible index
  // sits at rotorOffset (mod visibleCount), putting it at the near/bottom edge
  // (+PI/2) of the tilted disc — closest to the user; animating rotorOffset
  // turns the whole dial and all labels round to it.
  property real rotorOffset: 0
  // Side terminal feeds state (left atmospheric readout, right MU/TH/UR boot).
  property var atmosLines: []
  property string atmosTyping: ""
  property string atmosTarget: ""
  property int atmosIndex: 0
  property int atmosTypeChars: 3
  property var bootLines: []
  property string bootTyping: ""
  property string bootTarget: ""
  property int bootIndex: 0
  property bool bootPaused: false
  property bool bootClearing: false
  property bool bootPendingClear: false
  property bool bootCursorOn: true
  property int bootPauseTicks: 0
  property int bootLinesSincePause: 0
  property int bootRunLines: 4
  property int bootTypeChars: 3
  property int bootLinesSinceClear: 0
  property int bootClearAfter: 14
  property int terminalTick: 0

  // ── launcher settings (persisted in ~/.config/omarchy/nik.muthur.json) ──
  property bool effectsEnabled: true
  property bool leftTerminalEnabled: true
  property bool rightTerminalEnabled: true
  // 0 = transparent, 0.5 = original veil (old 100%), 1.0 = fully opaque.
  property real panelOpacity: 0.5
  property bool scanlinesEnabled: true
  property bool dotMatrixEnabled: true
  property bool thumbnailEnabled: true
  property bool settingsOpen: false
  property var previewToplevel: null
  readonly property string settingsPath: Quickshell.env("HOME") + "/.config/omarchy/nik.muthur.json"
  // Archived thumbnails bundled for the curated quick-view panels.
  readonly property var thumbIds: ({
    "timer": true,
    "theme-picker": true,
    "updates": true,
    "bar-colors": true
  })

  // ── visible slice for the wheel ──────────────────────────────────────
  // Channel mode shows only that channel's entries. Search mode ignores the
  // channel and shows every hit across both channels (catalogue order so each
  // channel that has hits keeps one contiguous arc).
  readonly property var matches: { root.catalogRevision; return Catalog.filter(root.query) }
  readonly property int filterHits: root.matches.length
  readonly property var visibleSlots: {
    root.catalogRevision;
    if (root.query !== "") {
      var sorted = root.matches.slice()
      sorted.sort(function(a, b) { return a - b })
      return sorted
    }
    return Catalog.slotsForCategory(root.activeChannel)
  }
  readonly property int visibleCount: root.visibleSlots.length
  readonly property var visibleItems: {
    var out = []
    for (var i = 0; i < root.visibleSlots.length; i++) out.push(root.items[root.visibleSlots[i]])
    return out
  }
  readonly property var sectors: Catalog.sectorsFor(root.visibleSlots)
  readonly property int selectedVisibleIndex: root.visibleSlots.indexOf(root.selectedSlot)
  readonly property int hoveredVisibleIndex: root.visibleSlots.indexOf(root.hoveredSlot)
  readonly property var selectedItem: {
    var pos = root.selectedVisibleIndex
    return pos >= 0 && pos < root.visibleItems.length ? root.visibleItems[pos] : null
  }
  readonly property var selectedCategory: root.selectedItem ? Catalog.categoryById(root.selectedItem.category) : null
  readonly property string effectiveChannel: (root.query !== "" && root.selectedItem) ? root.selectedItem.category : root.activeChannel
  readonly property string version: root.manifest && root.manifest.version ? String(root.manifest.version) : "0.3.0"

  // ── tinted glass backdrop ────────────────────────────────────────────
  // Compositor blur is off on this machine, so legibility comes from a
  // theme-tinted veil instead: lighter at the wheel, denser at the edges.
  // The desktop stays visible; the tint is what keeps text readable over a
  // bright wallpaper. Tune the three stops to taste.
  readonly property color backdropTint: Commons.Color.background
  property real backdropCenterOpacity: 0.72
  property real backdropMidOpacity: 0.80
  property real backdropEdgeOpacity: 0.90

  // ── geometry ─────────────────────────────────────────────────────────
  // The shell's panel Loader leaves the plugin Item at 0x0, so the fullscreen
  // OverlayWindow is the only reliable source of screen geometry.
  readonly property real orbitR: Math.max(240, Math.min(window.height * 0.365, window.width * 0.30, 420))
  readonly property real coreR: root.orbitR * 0.405
  readonly property real dialSize: Math.ceil(2 * (root.orbitR + 38))
  readonly property real cx: window.width / 2
  readonly property real cy: window.height / 2
  readonly property real contentW: Math.min(root.orbitR * 1.2, 430)
  readonly property real labelPx: Math.max(10, Math.round(Style.font.caption) + 1)
  readonly property real labelRadius: root.orbitR + 38
  // 3D perspective tilt of the wheel: the disc lies back like a table/helm
  // viewed from above, so the bottom (near) edge is closest to the user and
  // the selected entry rests there. Tilt is degrees about the horizontal
  // axis; depthFactor is eye distance in window-height multiples (smaller =
  // stronger convergence between near and far edge).
  property real tiltDeg: 58
  property real tiltDepthFactor: 1.6
  property real tiltShrink: 1.0
  readonly property real tiltRad: root.tiltDeg * Math.PI / 180
  readonly property real tiltCos: Math.cos(root.tiltRad)
  readonly property real tiltSin: Math.sin(root.tiltRad)
  // Distance from the eye to the disc centre (in pixels).
  readonly property real tiltDist: Math.max(1, window.height * root.tiltDepthFactor)
  readonly property matrix4x4 tiltMatrix: {
    var spin = root.wheelSpin * Math.PI / 180
    var cs = Math.cos(spin), ss = Math.sin(spin)
    var cx = root.cx, cy = root.cy
    // The horizontal axis foreshortens by cos(tilt) and the perspective divide
    // w = D - s*y makes the near (bottom) half larger and the far (top) half
    // smaller. wheelSpin rotates the disc in its own plane (channel swap);
    // keeping z at 0 lets only w carry the perspective so nothing is culled
    // at z = 0.
    var D = root.tiltDist
    var g = root.tiltShrink
    return Qt.matrix4x4(1, 0, 0, cx, 0, 1, 0, cy, 0, 0, 1, 0, 0, 0, 0, 1)
      .times(Qt.matrix4x4(D * g * cs, -D * g * ss, 0, 0,
        D * root.tiltCos * g * ss, D * root.tiltCos * g * cs, 0, 0,
        0, 0, 1, 0,
        -root.tiltSin * ss, -root.tiltSin * cs, 0, D))
      .times(Qt.matrix4x4(1, 0, 0, -cx, 0, 1, 0, -cy, 0, 0, 1, 0, 0, 0, 0, 1))
  }
  // HUD corner crop markers and copy share one geometry: the copy sits the
  // same gap beyond the markers in both axes so no corner label touches them.
  readonly property real hudMarkerInset: 18
  readonly property real hudMarkerSize: 24
  readonly property real hudTextGap: 10
  readonly property real hudTextInset: root.hudMarkerInset + root.hudMarkerSize + root.hudTextGap
  // Embedded side terminal windows: flank the dial without colliding with the
  // fanned app labels, and stay clear of the HUD copy.
  readonly property real terminalFontPx: Math.max(8, Style.font.caption - 2)
  readonly property real terminalLineHeight: Math.round(root.terminalFontPx * 1.5)
  readonly property real terminalW: Math.max(148, Math.min(232, root.cx - root.orbitR - 194))
  readonly property real terminalH: Math.min(382, Math.max(232, window.height * 0.40))
  readonly property real terminalY: Math.round(root.cy - root.terminalH * 0.52)
  readonly property real terminalLeftX: 26
  readonly property real terminalRightX: window.width - root.terminalW - 26
  // Small thumbnail preview card overlapping the lower edge of the ATMOS
  // terminal on the left, with a leader line running out to the main dial.
  readonly property real thumbW: Math.max(152, Math.min(196, root.terminalW - 24))
  readonly property real thumbH: Math.round(root.thumbW * 0.724)
  readonly property real thumbX: root.terminalLeftX + (root.terminalW - root.thumbW)
  readonly property real thumbY: root.terminalY + root.terminalH - Math.max(22, Math.round(root.thumbH * 0.18))
  readonly property real thumbLinkY: root.thumbY + root.thumbH / 2
  readonly property real thumbLinkStartX: root.thumbX + root.thumbW
  readonly property real thumbLinkEndX: {
    var dy = root.thumbLinkY - root.cy
    var r = root.orbitR
    if (Math.abs(dy) >= r - 2) return root.cx - r
    return root.cx - Math.sqrt(r * r - dy * dy)
  }
  readonly property real thumbLinkLength: Math.max(1, Math.round(root.thumbLinkEndX) - 6 - root.thumbLinkStartX)
  readonly property bool previewVisible: root.opened && root.thumbnailEnabled && root.selectedItem !== null
  readonly property string previewAsset: {
    var item = root.selectedItem
    if (!item) return ""
    if (root.thumbIds[item.id] !== true && root.discoveredThumbIds[item.id] !== true) return ""
    return Qt.resolvedUrl("thumbs/" + item.id + ".png")
  }
  readonly property real settingsCardW: Math.min(430, Math.max(320, window.width - 240))
  readonly property real settingsCardH: 344
  readonly property real settingsCardX: Math.round((window.width - root.settingsCardW) / 2)
  readonly property real settingsCardY: Math.max(root.hudTextInset + 56,
    Math.min(root.cy - 170, root.cy + root.coreR * 0.9 - 54 - root.settingsCardH - 8))
  readonly property int bootVisibleLines: Math.max(8, Math.floor((root.terminalH - 32) / root.terminalLineHeight))
  readonly property int atmosVisibleLines: root.bootVisibleLines
  readonly property string atmosScreenText: {
    var out = root.atmosLines.join("\n")
    if (root.atmosTyping !== "") {
      if (out !== "") out += "\n"
      out += root.atmosTyping
    }
    return out
  }
  readonly property string bootScreenText: {
    var out = root.bootLines.join("\n")
    if (root.bootTyping !== "") {
      if (out !== "") out += "\n"
      out += root.bootTyping
    }
    return out
  }

  // ── readout text ─────────────────────────────────────────────────────
  readonly property string searchText: {
    if (root.query === "") return "TYPE TO FILTER"
    var q = "FILTER // " + root.query.toUpperCase() + (root.cursorOn ? "_" : " ")
    if (root.filterHits === 0) return q + "  [NO SIGNAL]"
    return q + "  [" + root.filterHits + " HIT" + (root.filterHits === 1 ? "" : "S") + "]"
  }
  readonly property string metaText: {
    if (!root.selectedItem) {
      return "00 / " + root.pad2(root.visibleCount) + "   //   NO LOCK"
    }
    var cat = root.selectedCategory
    return root.pad2(root.selectedVisibleIndex + 1) + " / " + root.pad2(root.visibleCount)
      + "   //   " + (cat ? cat.index + " " + cat.label : "") + "   //   " + root.selectedItem.code
  }
  readonly property string titleText: root.selectedItem ? root.selectedItem.name.toUpperCase() : "NO SIGNAL"
  // Decrypt-in title: while a new selection resolves, characters after the
  // left-to-right reveal front flicker through random glyphs each 32 ms tick.
  readonly property string titleDisplayText: {
    var src = root.titleText
    if (src === "" || root.decryptProgress >= 1 || Style.reduceMotion) return src
    var glyphs = "ABCDEFGHJKLMNPQRSTUVWXYZ0123456789#$%&@=+*<>/"
    var out = ""
    var n = src.length
    var reveal = root.decryptProgress * (n + 1.5)
    for (var i = 0; i < n; i++) {
      var ch = src.charAt(i)
      if (ch === " ") { out += " "; continue }
      if (i < reveal - 0.75) { out += ch; continue }
      var seed = Math.sin((i + 1) * 12.9898 + (root.decryptFrame + 1) * 78.233) * 43758.5453
      var pick = Math.floor((seed - Math.floor(seed)) * glyphs.length)
      out += glyphs.charAt(pick % glyphs.length)
    }
    return out
  }
  onTitleTextChanged: if (root.opened && !root.closing) root.startTitleDecrypt()
  readonly property string descText: {
    if (root.selectedItem) return root.selectedItem.description
    if (root.query !== "") return "No creation answers \u201C" + root.query.toUpperCase() + "\u201D. Backspace to adjust the signal."
    return "This channel is empty."
  }
  readonly property string actionText: {
    var item = root.selectedItem
    if (!item) return "BACKSPACE  ADJUST   \u00B7   ESC  ABORT"
    var cat = root.selectedCategory
    var s = "ENTER  \u203A  " + (cat ? cat.action : "ENGAGE")
    if (item.launch === "panel" && item.keybind) s += "   \u00B7   " + item.keybind
    return s
  }
  readonly property color selectedCatColor: root.selectedItem ? root.catColor(root.selectedItem.category) : root.warningColor

  // RGB title ghosts: a permanent tri-colour fringe at rest, widening, skewing
  // and lifting while a glitch burst decays.
  readonly property color rgbRed: "#ff3d5a"
  readonly property color rgbGreen: "#3dff86"
  readonly property color rgbBlue: "#3f8cff"
  readonly property real ghostSplit: 2.4 + root.glitch * (5.2 + Math.abs(root.glitchJx) * 3.2)
  readonly property real ghostSkew: root.glitch * root.glitchJx * 2.4
  readonly property real ghostLift: 1.4 + root.glitch * 1.2


  // ── helpers ──────────────────────────────────────────────────────────
  function pad2(n) {
    return (n < 10 ? "0" : "") + n
  }

  function catColor(id) {
    if (id === "views") return root.warningColor
    return root.accentColor
  }

  function angleOf(index) {
    return Math.PI / 2 + (index - root.rotorOffset) * (Math.PI * 2 / Math.max(1, root.visibleCount))
  }

  // Rotate the wheel so the selected entry is at the near/bottom edge. `instant` snaps
  // (open, channel swap, reduced motion); otherwise it eases over ~240 ms.
  // Equivalent target offsets are chosen nearest the current angle so rapid
  // arrow presses and wrapping at the ends keep rotating the same direction.
  function syncRotor(instant) {
    var count = root.visibleSlots.length
    if (count <= 0) {
      rotorAnim.stop()
      root.rotorOffset = 0
      return
    }
    var pos = root.visibleSlots.indexOf(root.selectedSlot)
    if (pos < 0) pos = 0
    var base = root.rotorOffset
    var target = pos + count * Math.round((base - pos) / count)
    rotorAnim.stop()
    if (instant === true || Style.reduceMotion) {
      root.rotorOffset = target
      return
    }
    if (Math.abs(target - base) < 0.0001) return
    rotorAnim.from = base
    rotorAnim.to = target
    rotorAnim.start()
  }

  function nodeX(index) {
    return root.cx + Math.cos(root.angleOf(index)) * root.orbitR
  }

  function nodeY(index) {
    return root.cy + Math.sin(root.angleOf(index)) * root.orbitR
  }

  // Same projection as tiltMatrix, for upright overlay text and nodes. Returns
  // the screen position on the tilted disc plus its depth scale (D / w), so
  // labels stay crisp and horizontal instead of being transformed as a texture.
  function projectDisc(px, py) {
    var spin = root.wheelSpin * Math.PI / 180
    var cs = Math.cos(spin), ss = Math.sin(spin)
    var dx = px - root.cx
    var dy = py - root.cy
    var rx = cs * dx - ss * dy
    var ry = ss * dx + cs * dy
    var D = root.tiltDist
    var w = Math.max(1, D - root.tiltSin * ry)
    var k = D * root.tiltShrink / w
    return {
      x: root.cx + k * rx,
      y: root.cy + k * root.tiltCos * ry,
      scale: D / w
    }
  }

  function channelIndex(catId) {
    for (var i = 0; i < root.categories.length; i++) {
      if (root.categories[i].id === catId) return i
    }
    return -1
  }

  function channelHitCount(catId) {
    var hits = 0
    for (var i = 0; i < root.matches.length; i++) {
      var item = root.items[root.matches[i]]
      if (item && item.category === catId) hits++
    }
    return hits
  }

  function nextChannelId(dir) {
    var order = root.categories
    if (order.length === 0) return root.defaultChannel
    // Mid-transition, step relative to the channel we are heading to, so a
    // quick double-Tab flips back instead of aiming at the same target twice.
    var base = (root.channelSwitching && root.channelTarget !== "")
      ? root.channelTarget : root.effectiveChannel
    var cur = root.channelIndex(base)
    if (cur < 0) cur = 0
    var idx = ((cur + dir) % order.length + order.length) % order.length
    return order[idx].id
  }

  // ── selection & search ───────────────────────────────────────────────
  function selectSlot(slot, flash) {
    if (slot < 0 || slot >= root.itemCount) return
    if (root.visibleSlots.indexOf(slot) === -1) return
    if (root.selectedSlot === slot) return
    root.selectedSlot = slot
    root.hoveredSlot = -1
    root.syncRotor(false)
    if (flash !== false) root.flashGlitch()
  }

  function hoverSlot(slot) {
    if (!root.opened || root.channelSwitching) return
    if (root.visibleSlots.indexOf(slot) === -1) return
    // Hover only highlights: selecting a hovered slot would rotate it to the
    // top, immediately pulling it out from under the pointer and cascading.
    root.hoveredSlot = slot
  }

  function unhoverSlot(slot) {
    if (root.hoveredSlot === slot) root.hoveredSlot = -1
  }

  function moveSelection(step) {
    if (root.channelSwitching) return
    var list = root.visibleSlots
    if (list.length === 0) return
    var pos = list.indexOf(root.selectedSlot)
    if (pos === -1) pos = step > 0 ? -1 : 0
    var next = list[((pos + step) % list.length + list.length) % list.length]
    root.selectSlot(next, true)
  }

  function appendQuery(ch) {
    if (root.channelSwitching) return
    if (root.query.length >= 32) return
    var next = root.query + ch
    var prev = root.selectedSlot
    var ranked = Catalog.filter(next)
    root.query = next
    root.hoveredSlot = -1
    root.hoverArmed = false
    if (ranked.length > 0) {
      var chosen = ranked.indexOf(prev) !== -1 ? prev : ranked[0]
      root.selectedSlot = chosen
      if (chosen !== prev) root.flashGlitch()
    }
    root.syncRotor(false)
  }

  function backspace() {
    if (root.channelSwitching) return
    if (root.query.length === 0) return
    var prev = root.selectedSlot
    var next = root.query.slice(0, -1)
    root.query = next
    root.hoveredSlot = -1
    root.hoverArmed = false
    if (next === "") {
      var channelSlots = Catalog.slotsForCategory(root.activeChannel)
      if (channelSlots.length > 0) {
        var fallback = channelSlots.indexOf(prev) !== -1 ? prev : channelSlots[0]
        root.selectedSlot = fallback
        if (fallback !== prev) root.flashGlitch()
      }
      root.syncRotor(false)
      return
    }
    var ranked = Catalog.filter(next)
    if (ranked.length > 0) {
      var chosen = ranked.indexOf(prev) !== -1 ? prev : ranked[0]
      root.selectedSlot = chosen
      if (chosen !== prev) root.flashGlitch()
    }
    root.syncRotor(false)
  }

  function clearQuery() {
    if (root.channelSwitching || root.query === "") return
    var prev = root.selectedSlot
    root.query = ""
    root.hoveredSlot = -1
    root.hoverArmed = false
    var channelSlots = Catalog.slotsForCategory(root.activeChannel)
    if (channelSlots.length > 0) {
      var fallback = channelSlots.indexOf(prev) !== -1 ? prev : channelSlots[0]
      root.selectedSlot = fallback
      if (fallback !== prev) root.flashGlitch()
    }
    root.syncRotor(false)
  }

  // ── channel switching ────────────────────────────────────────────────
  // Tab / Shift+Tab / channel tab clicks call switchChannel(). The wheel
  // animates out, the visible slice swaps at the midpoint and the new channel
  // animates in. Requests made during a transition queue the other channel so
  // a quick double-Tab still lands where the user expects.
  function switchChannel(catId, dir) {
    if (!Catalog.categoryById(catId)) return
    if (root.channelSwitching) {
      if (catId !== root.channelTarget) {
        root.channelTarget = catId
        root.channelDir = dir || 1
        root.channelQueued = true
      }
      return
    }
    if (root.query === "" && catId === root.activeChannel) return
    root.channelTarget = catId
    root.channelDir = dir || 1
    root.channelQueued = false
    root.startChannelOut()
  }

  function startChannelOut() {
    root.channelQueued = false
    root.hoveredSlot = -1
    root.hoverArmed = false
    root.wheelAccum = 0
    if (Style.reduceMotion) {
      root.applyChannelTarget()
      root.wheelOpacity = 1
      root.wheelSpin = 0
      root.wheelScale = 1
      root.channelSwitching = false
      return
    }
    root.channelSwitching = true
    channelOutAnim.restart()
  }

  function applyChannelTarget() {
    var target = root.channelTarget
    if (!Catalog.categoryById(target)) target = root.activeChannel
    root.activeChannel = target
    root.query = ""
    var first = Catalog.firstSlotOfCategory(target)
    if (first >= 0) root.selectedSlot = first
    root.hoveredSlot = -1
    root.hoverArmed = false
    root.wheelAccum = 0
    root.syncRotor(true)
    root.flashGlitch()
  }

  function channelOutFinished() {
    root.applyChannelTarget()
    root.wheelOpacity = 0
    root.wheelScale = 0.93
    root.wheelSpin = -root.channelDir * 44
    channelInAnim.restart()
  }

  function channelInFinished() {
    root.channelSwitching = false
    if (root.channelQueued) {
      root.channelQueued = false
      if (root.channelTarget && root.channelTarget !== root.activeChannel) root.startChannelOut()
    }
  }

  function toggleSettings() {
    root.settingsOpen = !root.settingsOpen
    if (root.settingsOpen) {
      root.hoveredSlot = -1
      root.hoverArmed = false
    }
  }

  // ── running-app thumbnail matching ───────────────────────────────────
  function normPreviewToken(value) {
    return String(value || "").toLowerCase().replace(/[^a-z0-9]+/g, "")
  }

  function findRunningToplevel(item) {
    if (!item || item.category !== "apps") return null
    var wins = []
    try { wins = ToplevelManager.toplevels.values || [] } catch (e) { return null }
    if (!wins || wins.length === 0) return null
    var cands = []
    function addCandidate(value) {
      var n = root.normPreviewToken(value)
      if (n.length >= 4 && cands.indexOf(n) === -1) cands.push(n)
    }
    addCandidate(item.id)
    addCandidate(item.name)
    if (item.argv && item.argv.length > 0) {
      var exe = String(item.argv[0] || "")
      var base = exe.substring(exe.lastIndexOf("/") + 1)
      if (base && base !== "toggle" && base !== "toggle.sh" && !/\.sh$/i.test(base)) addCandidate(base)
      var dir = exe.substring(0, exe.lastIndexOf("/"))
      addCandidate(dir.substring(dir.lastIndexOf("/") + 1))
    }
    if (item.source) {
      var src = String(item.source).replace(/\/+$/, "")
      addCandidate(src.substring(src.lastIndexOf("/") + 1))
    }
    for (var i = 0; i < wins.length; i++) {
      var win = wins[i]
      if (!win || win.parent) continue
      var app = root.normPreviewToken(win.appId)
      var title = root.normPreviewToken(win.title)
      for (var c = 0; c < cands.length; c++) {
        var cand = cands[c]
        if ((app && (app === cand || app.indexOf(cand) >= 0 || cand.indexOf(app) >= 0))
            || (title && (title === cand || title.indexOf(cand) >= 0))) {
          return win
        }
      }
    }
    return null
  }

  function refreshPreview() {
    var item = root.selectedItem
    var next = (root.thumbnailEnabled && item && item.category === "apps")
      ? root.findRunningToplevel(item) : null
    if (root.previewToplevel !== next) root.previewToplevel = next
  }

  onSelectedItemChanged: root.refreshPreview()
  onOpenedChanged: if (root.opened) root.refreshPreview()
  onThumbnailEnabledChanged: root.refreshPreview()

  // ── auto-discovery of locally published apps ─────────────────────────
  // Published apps are the XDG desktop entries under ~/.local/share/
  // applications whose Exec points into ~/.local/bin, ~/Work, ~/.config/
  // quickshell or ~/.config/omarchy/plugins (or that set X-Muthur-App=true).
  // A 4 s poll watches the desktop/thumbs directories by signature; when a
  // file is added, edited or removed the snapshot is re-parsed and the
  // Applications channel hot-swaps through Catalog.setDynamic().
  function onDiscoverySignature(sig) {
    var next = String(sig || "").trim()
    if (!next || next === root.desktopSignature) return
    root.desktopSignature = next
    root.reloadDiscovery()
  }

  function reloadDiscovery() {
    if (discoveryProc.running) {
      root.discoveryPending = true
      return
    }
    root.discoveryPending = false
    discoveryProc.running = true
  }

  function applyDiscovery(raw) {
    var result = AppDiscovery.discover(raw, root.homeDir, Catalog.curatedIndex())
    var previousId = root.selectedItem ? root.selectedItem.id : ""
    Catalog.setDynamic(result.items)
    root.discoveredThumbIds = result.thumbs || ({})
    root.catalogRevision++
    // Keep the current selection across the swap, falling back to a valid
    // slot (or the first search hit) if the entry vanished.
    var slot = previousId ? Catalog.slotOfId(previousId) : -1
    if (slot < 0) slot = Math.max(0, Math.min(root.itemCount - 1, root.selectedSlot))
    root.selectedSlot = slot
    root.lastSlot = Math.max(0, Math.min(root.itemCount - 1, root.lastSlot))
    if (root.query !== "") {
      var ranked = Catalog.filter(root.query)
      if (ranked.indexOf(root.selectedSlot) === -1) root.selectedSlot = ranked.length ? ranked[0] : slot
    }
    root.syncRotor(true)
    root.refreshPreview()
  }

  function getSettingBool(key) {
    if (key === "effects") return root.effectsEnabled
    if (key === "leftTerminal") return root.leftTerminalEnabled
    if (key === "rightTerminal") return root.rightTerminalEnabled
    if (key === "scanlines") return root.scanlinesEnabled
    if (key === "dotMatrix") return root.dotMatrixEnabled
    if (key === "thumbnail") return root.thumbnailEnabled
    return false
  }

  function setSettingBool(key, value) {
    value = !!value
    if (key === "effects") root.effectsEnabled = value
    else if (key === "leftTerminal") root.leftTerminalEnabled = value
    else if (key === "rightTerminal") root.rightTerminalEnabled = value
    else if (key === "scanlines") root.scanlinesEnabled = value
    else if (key === "dotMatrix") {
      root.dotMatrixEnabled = value
      backdrop.requestPaint()
    } else if (key === "thumbnail") {
      root.thumbnailEnabled = value
    }
    settingsSaveTimer.restart()
  }

  function setPanelOpacity(value) {
    var n = Number(value)
    if (!isFinite(n)) return
    root.panelOpacity = Math.max(0, Math.min(1, n))
    backdrop.requestPaint()
    settingsSaveTimer.restart()
  }

  function loadSettings(raw) {
    var parsed = null
    try { parsed = JSON.parse(String(raw || "")) } catch (e) { parsed = null }
    if (!parsed || typeof parsed !== "object") return
    root.effectsEnabled = parsed.effects !== false
    root.leftTerminalEnabled = parsed.leftTerminal !== false
    root.rightTerminalEnabled = parsed.rightTerminal !== false
    root.scanlinesEnabled = parsed.scanlines !== false
    root.dotMatrixEnabled = parsed.dotMatrix !== false
    root.thumbnailEnabled = parsed.thumbnail !== false
    var pct = Number(parsed.panelOpacity)
    if (isFinite(pct)) {
      // v1 stored 100 = old base veil; on the v2 scale that is 50%.
      var ver = Number(parsed.version)
      if (!isFinite(ver) || ver < 2) pct = pct * 0.5
      root.panelOpacity = Math.max(0, Math.min(100, pct)) / 100
    } else {
      root.panelOpacity = 0.5
    }
    backdrop.requestPaint()
  }

  function writeSettings() {
    settingsFile.setText(JSON.stringify({
      version: 2,
      effects: root.effectsEnabled,
      leftTerminal: root.leftTerminalEnabled,
      rightTerminal: root.rightTerminalEnabled,
      panelOpacity: Math.round(root.panelOpacity * 100),
      scanlines: root.scanlinesEnabled,
      dotMatrix: root.dotMatrixEnabled,
      thumbnail: root.thumbnailEnabled
    }, null, 2) + "\n")
  }

  function resetTerminalFeeds() {
    root.atmosTyping = ""
    root.atmosTarget = ""
    root.bootTyping = ""
    root.bootTarget = ""
    root.bootPaused = false
    root.bootClearing = false
    root.bootPendingClear = false
    root.bootCursorOn = true
    root.bootPauseTicks = 0
    root.bootLinesSincePause = 0
    root.bootRunLines = 3 + Math.floor(Math.random() * 5)
    root.bootLinesSinceClear = 0
    root.bootClearAfter = 10 + Math.floor(Math.random() * 13)
    root.terminalTick = 0
    if (Style.reduceMotion) {
      var a = []
      var b = []
      var limit = root.bootVisibleLines
      for (var i = 0; i < limit; i++) a.push(TerminalFeeds.atmosLine(i))
      for (var j = 0; j < limit; j++) b.push(TerminalFeeds.bootLine(j))
      root.atmosLines = a
      root.atmosIndex = limit
      root.bootLines = b
      root.bootIndex = limit
      root.bootCursorOn = true
    } else {
      root.atmosLines = []
      root.atmosIndex = 1
      root.atmosTarget = TerminalFeeds.atmosLine(0)
      root.bootLines = []
      root.bootIndex = 1
      root.bootTarget = TerminalFeeds.bootLine(0)
    }
  }

  function startTitleDecrypt() {
    titleDecryptAnim.stop()
    if (Style.reduceMotion) {
      root.decryptProgress = 1
      root.decryptFrame = 0
      return
    }
    root.decryptFrame = 0
    root.decryptProgress = 0
    titleDecryptAnim.restart()
  }

  onEffectsEnabledChanged: {
    if (!root.effectsEnabled) {
      glitchAnim.stop()
      root.glitch = 0
      root.glitchJx = 0
      root.glitchJy = 0
    } else if (root.opened && !Style.reduceMotion) {
      ambientGlitch.restart()
      root.flashGlitch()
    }
  }
  onDotMatrixEnabledChanged: backdrop.requestPaint()
  onPanelOpacityChanged: backdrop.requestPaint()

  function flashGlitch() {
    if (!root.effectsEnabled) {
      glitchAnim.stop()
      root.glitch = 0
      return
    }
    if (Style.reduceMotion) {
      root.glitch = 0
      return
    }
    glitchAnim.stop()
    root.glitchJx = Math.random() * 2 - 1
    root.glitchJy = Math.random() * 2 - 1
    root.glitchBandA = 0.06 + Math.random() * 0.70
    root.glitchBandB = 0.06 + Math.random() * 0.70
    root.glitch = 1
    glitchAnim.restart()
  }

  // ── launch & shell lifecycle ─────────────────────────────────────────
  function dispatch(argv) {
    if (!argv || argv.length === 0) return
    Commons.Util.execArgv(argv)
  }

  function engageSlot(slot) {
    if (!root.opened || root.channelSwitching) return
    if (root.visibleSlots.indexOf(slot) === -1) return
    root.selectedSlot = slot
    root.engage()
  }

  function engage() {
    if (!root.opened || root.channelSwitching) return
    var item = root.selectedItem
    if (!item) return
    root.lastSlot = root.selectedSlot
    // Remember the channel of the item launched from a cross-channel search,
    // so the next open lands on the same channel.
    if (root.activeChannel !== item.category) root.activeChannel = item.category

    var argv
    if (item.launch === "panel") {
      argv = ["omarchy-shell", "shell", "toggle", item.panel, item.payload || "{}"]
    } else {
      argv = item.argv.slice()
    }

    root.requestClose()

    // Panels are summoned just after the wheel has faded, so their own open
    // animation starts on a clean desktop instead of over a second overlay.
    if (item.launch === "panel" && !Style.reduceMotion) {
      root.pendingArgv = argv
      panelLaunchTimer.restart()
    } else {
      root.dispatch(argv)
    }
  }

  function beginClose() {
    root.settingsOpen = false
    root.hoveredSlot = -1
    root.hoverArmed = false
    channelOutAnim.stop()
    channelInAnim.stop()
    root.channelSwitching = false
    root.channelQueued = false
    root.wheelOpacity = 1
    root.wheelSpin = 0
    root.wheelScale = 1
    closeTimer.stop()
    panelLaunchTimer.stop()
    root.pendingArgv = []
    if (Style.reduceMotion) {
      root.closing = false
      return
    }
    root.closing = true
    closeTimer.restart()
  }

  // Called by omarchy-shell.hide() (and by close() below when invoked directly).
  function close() {
    if (!root.opened) return
    root.opened = false
    root.beginClose()
  }

  function requestClose() {
    if (!root.opened) return
    if (root.shell && typeof root.shell.hide === "function") root.shell.hide(root.moduleName)
    else root.close()
  }

  function open(payloadJson) {
    var payload = ({})
    try {
      var parsed = JSON.parse(payloadJson || "{}")
      if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) payload = parsed
    } catch (e) {
      payload = ({})
    }

    closeTimer.stop()
    panelLaunchTimer.stop()
    channelOutAnim.stop()
    channelInAnim.stop()
    root.pendingArgv = []
    root.channelSwitching = false
    root.channelQueued = false
    root.channelTarget = ""
    root.wheelOpacity = 1
    root.wheelSpin = 0
    root.wheelScale = 1
    root.closing = false
    root.opened = true
    root.settingsOpen = false
    root.query = ""
    root.hoveredSlot = -1
    root.hoverArmed = false
    root.glitch = 0
    root.glitchJx = 0
    root.glitchJy = 0
    root.glitchBandA = 0.28
    root.glitchBandB = 0.62
    root.cursorOn = true

    var slot = Math.max(0, Math.min(root.itemCount - 1, root.lastSlot))
    if (typeof payload.id === "string") {
      var byId = Catalog.slotOfId(payload.id)
      if (byId >= 0) slot = byId
    }
    if (typeof payload.select === "number" && isFinite(payload.select)) {
      var n = Math.round(payload.select)
      if (n >= 0 && n < root.itemCount) slot = n
    }
    // Opening normally returns to the channel of the last entry launched;
    // an explicit id/select pins that entry's channel too.
    if (root.items[slot]) root.activeChannel = root.items[slot].category
    root.selectedSlot = slot

    if (typeof payload.query === "string" && payload.query.length > 0) {
      var q = payload.query.slice(0, 32)
      var ranked = Catalog.filter(q)
      root.query = q
      if (ranked.length > 0) root.selectedSlot = ranked.indexOf(slot) !== -1 ? slot : ranked[0]
    }

    root.syncRotor(true)
    root.startTitleDecrypt()
    root.resetTerminalFeeds()
    root.clock = 0
    root.wheelAccum = 0
    root.frameAccum = 0
    root.openPhase = Style.reduceMotion ? 1 : 0
    if (!Style.reduceMotion) openScan.restart()

    root.updateClock()
    clockTimer.restart()
    cursorTimer.restart()
    root.focusKeys()
    focusBoost.restart()

    if (!Style.reduceMotion && root.effectsEnabled) {
      ambientGlitch.restart()
      root.flashGlitch()
    }
  }

  function toggle() {
    if (root.opened) root.requestClose()
    else root.open("{}")
  }

  function updateClock() {
    var d = new Date()
    root.clockText = (d.getHours() < 10 ? "0" : "") + d.getHours() + ":"
      + (d.getMinutes() < 10 ? "0" : "") + d.getMinutes() + ":"
      + (d.getSeconds() < 10 ? "0" : "") + d.getSeconds()
  }

  function focusKeys() {
    Qt.callLater(function() {
      if (root.opened && keyCatcher) keyCatcher.forceActiveFocus()
    })
  }

  function handleKey(event) {
    if (!root.opened) return
    var k = event.key

    if (k === Qt.Key_Escape) {
      if (root.settingsOpen) {
        root.settingsOpen = false
      } else {
        root.requestClose()
      }
      event.accepted = true
      return
    }
    if (root.settingsOpen) {
      event.accepted = true
      return
    }
    // Mid-transition only Escape and another channel request are accepted;
    // everything else is swallowed so a half-faded wheel cannot act on it.
    if (root.channelSwitching) {
      if (k === Qt.Key_Tab || k === Qt.Key_Backtab) {
        if (!event.isAutoRepeat) {
          var queuedDir = (k === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier)) ? -1 : 1
          root.switchChannel(root.nextChannelId(queuedDir), queuedDir)
        }
      }
      event.accepted = true
      return
    }
    if (k === Qt.Key_Return || k === Qt.Key_Enter) {
      if (!event.isAutoRepeat) root.engage()
      event.accepted = true
      return
    }
    if (k === Qt.Key_Up || k === Qt.Key_Left) {
      root.moveSelection(-1)
      event.accepted = true
      return
    }
    if (k === Qt.Key_Down || k === Qt.Key_Right) {
      root.moveSelection(1)
      event.accepted = true
      return
    }
    if (k === Qt.Key_Backspace) {
      root.backspace()
      event.accepted = true
      return
    }
    if (k === Qt.Key_Tab) {
      if (!event.isAutoRepeat) {
        var tabDir = (event.modifiers & Qt.ShiftModifier) ? -1 : 1
        root.switchChannel(root.nextChannelId(tabDir), tabDir)
      }
      event.accepted = true
      return
    }
    if (k === Qt.Key_Backtab) {
      if (!event.isAutoRepeat) root.switchChannel(root.nextChannelId(-1), -1)
      event.accepted = true
      return
    }
    if ((event.modifiers & Qt.ControlModifier) && k === Qt.Key_U) {
      root.clearQuery()
      event.accepted = true
      return
    }
    if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return

    var text = event.text || ""
    if (text.length === 1) {
      var code = text.charCodeAt(0)
      if (code >= 32 && code < 127) {
        root.appendQuery(text)
        event.accepted = true
      }
    }
  }

  // ── timers & animations ──────────────────────────────────────────────
  FileView {
    id: settingsFile
    path: root.settingsPath
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: root.loadSettings(text())
    onLoadFailed: function(error) { }
    onFileChanged: reload()
  }

  // Watch ~/.local/share/applications + thumbs for published-app changes.
  Timer {
    id: discoveryPoll
    interval: 4000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      if (!discoverySigProc.running) discoverySigProc.running = true
    }
  }

  Process {
    id: discoverySigProc
    command: ["bash", "-c",
      'ls -l --time-style=+%s "$1" "$2" 2>/dev/null | sha1sum',
      "muthur", root.applicationsDir, root.thumbsDir]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.onDiscoverySignature(text)
    }
  }

  Process {
    id: discoveryProc
    command: ["bash", root.discoverScript, root.applicationsDir, root.thumbsDir]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyDiscovery(text)
    }
    onExited: {
      if (root.discoveryPending) {
        root.discoveryPending = false
        discoveryProc.running = true
      }
    }
  }

  Timer {
    id: settingsSaveTimer
    interval: 160
    repeat: false
    onTriggered: root.writeSettings()
  }

  Timer {
    id: closeTimer
    interval: Style.duration(150)
    repeat: false
    onTriggered: root.closing = false
  }

  Timer {
    id: panelLaunchTimer
    interval: Style.duration(125)
    repeat: false
    onTriggered: {
      var argv = root.pendingArgv
      root.pendingArgv = []
      root.dispatch(argv)
    }
  }

  Timer {
    id: clockTimer
    interval: 1000
    repeat: true
    running: root.opened
    onTriggered: root.updateClock()
  }

  Timer {
    id: cursorTimer
    interval: 520
    repeat: true
    running: root.opened && !Style.reduceMotion
    onTriggered: root.cursorOn = !root.cursorOn
  }

  // Side terminal scroll: left drifts continuously; right scrolls the boot
  // log, then pauses for a beat with its cursor blinking before resuming.
  Timer {
    id: terminalTimer
    interval: 33
    repeat: true
    running: root.opened && !Style.reduceMotion && (root.leftTerminalEnabled || root.rightTerminalEnabled)
    onTriggered: {
      root.terminalTick++
      if (root.terminalTick % 14 === 0) root.bootCursorOn = !root.bootCursorOn

      // Left: type the next atmospheric line in, then commit/scroll a whole
      // line at a time once the window is full (no smooth subpixel scroll).
      if (root.leftTerminalEnabled) {
        if (root.atmosTarget === "") {
          root.atmosTarget = TerminalFeeds.atmosLine(root.atmosIndex++)
          root.atmosTyping = ""
        }
        var atake = Math.min(root.atmosTarget.length, root.atmosTyping.length + root.atmosTypeChars)
        root.atmosTyping = root.atmosTarget.slice(0, atake)
        if (atake >= root.atmosTarget.length) {
          var alines = root.atmosLines.slice()
          if (alines.length >= root.atmosVisibleLines) alines.shift()
          alines.push(root.atmosTarget)
          root.atmosLines = alines
          root.atmosTyping = ""
          root.atmosTarget = ""
        }
      }

      if (!root.rightTerminalEnabled) return
      if (root.bootPaused) {
        root.bootPauseTicks--
        if (root.bootPauseTicks <= 0) {
          if (root.bootPendingClear) {
            root.bootPendingClear = false
            root.bootLines = []
            root.bootTyping = ""
            root.bootTarget = ""
            root.bootIndex = 0
            root.bootLinesSinceClear = 0
            root.bootClearAfter = 10 + Math.floor(Math.random() * 13)
            root.bootClearing = true
            root.bootPauseTicks = 6
            root.bootCursorOn = true
          } else {
            root.bootPaused = false
            root.bootClearing = false
            root.bootCursorOn = true
          }
        }
      } else {
        if (root.bootTarget === "") {
          root.bootTarget = TerminalFeeds.bootLine(root.bootIndex++)
          root.bootTyping = ""
        }
        var take = Math.min(root.bootTarget.length, root.bootTyping.length + root.bootTypeChars)
        root.bootTyping = root.bootTarget.slice(0, take)
        if (take >= root.bootTarget.length) {
          var out = root.bootLines.slice()
          if (out.length >= root.bootVisibleLines) out.shift()
          out.push(root.bootTarget)
          root.bootLines = out
          root.bootTyping = ""
          root.bootTarget = ""
          root.bootLinesSincePause++
          root.bootLinesSinceClear++
          if (root.bootLinesSincePause >= root.bootRunLines) {
            root.bootLinesSincePause = 0
            root.bootRunLines = 3 + Math.floor(Math.random() * 5)
            root.bootPaused = true
            root.bootPauseTicks = 24 + Math.floor(Math.random() * 28)
            root.bootPendingClear = root.bootLinesSinceClear >= root.bootClearAfter
          }
        }
      }
    }
  }

  Timer {
    id: focusBoost
    interval: 70
    repeat: false
    onTriggered: if (root.opened) root.focusKeys()
  }

  // Pick up apps that start/stop while the launcher is open.
  Timer {
    id: previewRefreshTimer
    interval: 1400
    repeat: true
    running: root.opened && root.thumbnailEnabled && root.selectedItem !== null
      && root.selectedItem.category === "apps"
    onTriggered: root.refreshPreview()
  }

  // Ambient RGB title-glitch cadence: a burst every 1.5–3.9 s while open,
  // about twice as often as the previous 4.2–8.4 s.
  readonly property int titleGlitchMinInterval: 1500
  readonly property int titleGlitchSpread: 2400

  Timer {
    id: ambientGlitch
    interval: 2500
    repeat: false
    running: root.opened && !Style.reduceMotion && root.effectsEnabled
    onTriggered: {
      if (root.opened && root.glitch === 0) root.flashGlitch()
      ambientGlitch.interval = root.titleGlitchMinInterval
        + Math.floor(Math.random() * root.titleGlitchSpread)
      if (root.opened) ambientGlitch.restart()
    }
  }

  // While a glitch burst is decaying, re-roll its offsets and tear bands at
  // roughly 30 Hz so the title actually tears and flickers instead of just
  // sliding sideways once.
  Timer {
    id: glitchJitter
    interval: 32
    repeat: true
    running: root.opened && !Style.reduceMotion && root.effectsEnabled && root.glitch > 0.02
    onTriggered: {
      root.glitchJx = Math.random() * 2 - 1
      root.glitchJy = Math.random() * 2 - 1
      root.glitchBandA = 0.06 + Math.random() * 0.70
      root.glitchBandB = 0.06 + Math.random() * 0.70
    }
  }

  NumberAnimation {
    id: rotorAnim
    target: root
    property: "rotorOffset"
    duration: Style.duration(240)
    easing.type: Easing.Bezier
    easing.bezierCurve: Style.easeOut
  }

  NumberAnimation {
    id: openScan
    target: root
    property: "openPhase"
    from: 0
    to: 1
    duration: Style.duration(280)
    easing.type: Easing.OutCubic
  }

  NumberAnimation {
    id: titleDecryptAnim
    target: root
    property: "decryptProgress"
    from: 0
    to: 1
    duration: Style.duration(360)
    easing.type: Easing.OutCubic
  }

  Timer {
    id: decryptTick
    interval: 32
    repeat: true
    running: root.opened && !Style.reduceMotion && root.decryptProgress < 1
    onTriggered: root.decryptFrame++
  }

  NumberAnimation {
    id: glitchAnim
    target: root
    property: "glitch"
    from: 1
    to: 0
    duration: Style.duration(290)
    easing.type: Easing.OutCubic
  }

  // Channel swap: spin/fade the wheel out, exchange the visible channel, then
  // spin/fade the new channel in from the opposite side.
  SequentialAnimation {
    id: channelOutAnim
    ParallelAnimation {
      NumberAnimation {
        target: root
        property: "wheelOpacity"
        to: 0
        duration: Style.duration(100)
        easing.type: Easing.OutCubic
      }
      NumberAnimation {
        target: root
        property: "wheelSpin"
        to: root.channelDir * 44
        duration: Style.duration(105)
        easing.type: Easing.OutCubic
      }
      NumberAnimation {
        target: root
        property: "wheelScale"
        to: 0.93
        duration: Style.duration(105)
        easing.type: Easing.OutCubic
      }
    }
    ScriptAction { script: root.channelOutFinished() }
  }

  SequentialAnimation {
    id: channelInAnim
    ParallelAnimation {
      NumberAnimation {
        target: root
        property: "wheelOpacity"
        to: 1
        duration: Style.duration(180)
        easing.type: Easing.OutCubic
      }
      NumberAnimation {
        target: root
        property: "wheelSpin"
        to: 0
        duration: Style.duration(220)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
      NumberAnimation {
        target: root
        property: "wheelScale"
        to: 1
        duration: Style.duration(220)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }
    ScriptAction { script: root.channelInFinished() }
  }

  // The dial's marks are slow ambient motion, so repaint at 30 fps rather than
  // chasing every compositor frame. Selection and filter changes still repaint
  // immediately through Dial's property handlers.
  FrameAnimation {
    running: root.opened && !Style.reduceMotion
    onTriggered: {
      root.frameAccum += Math.min(0.1, Math.max(0, frameTime))
      if (root.frameAccum >= 1 / 30) {
        var step = Math.min(root.frameAccum, 0.1)
        root.frameAccum = 0
        root.clock += step
      }
    }
  }

  ShellIpc {
    target: "nik.muthur"

    function snapshot(): string {
      return JSON.stringify({
        opened: root.opened,
        closing: root.closing,
        activeChannel: root.activeChannel,
        effectiveChannel: root.effectiveChannel,
        channelSwitching: root.channelSwitching,
        visibleSlots: root.visibleSlots,
        visibleCount: root.visibleCount,
        query: root.query,
        selectedSlot: root.selectedSlot,
        selectedVisibleIndex: root.selectedVisibleIndex,
        rotorOffset: root.rotorOffset,
        selectedId: root.selectedItem ? root.selectedItem.id : "",
        selectedName: root.selectedItem ? root.selectedItem.name : "",
        glitch: root.glitch,
        matches: root.matches,
        itemCount: root.itemCount,
        catalogRevision: root.catalogRevision,
        discoveredIds: Catalog.dynamicIds(),
        version: root.version
      })
    }
  }

  // ── overlay ──────────────────────────────────────────────────────────
  OverlayWindow {
    id: window
    shown: root.opened || root.closing
    WlrLayershell.namespace: "nik.muthur"

    onShownChanged: if (shown && root.opened) root.focusKeys()
    onContentRevealedChanged: if (contentRevealed && root.opened) root.focusKeys()

    FocusScope {
      id: keyCatcher
      anchors.fill: parent
      focus: root.opened
      Keys.priority: Keys.BeforeItem
      Keys.onPressed: function(event) { root.handleKey(event) }

      WheelHandler {
        onWheel: function(event) {
          if (!root.opened || event.angleDelta.y === 0) return
          root.wheelAccum += event.angleDelta.y
          var steps = Math.trunc(root.wheelAccum / 120)
          if (steps !== 0) {
            root.wheelAccum -= steps * 120
            root.moveSelection(-steps)
          }
          event.accepted = true
        }
      }

      // Tinted glass: a full-screen radial veil in the theme's background
      // colour. It fades like the wheel but does not scale, so no edge of the
      // desktop is exposed during the settle. Painted once into a Canvas
      // texture, so it is a cached quad while the dial animates above it.
      Canvas {
        id: backdrop
        anchors.fill: parent
        opacity: root.opened ? 1 : 0
        antialiasing: false
        renderStrategy: Canvas.Cooperative
        z: 0

        Behavior on opacity {
          NumberAnimation {
            duration: Style.duration(root.opened ? 190 : 130)
            easing.type: Easing.OutCubic
          }
        }

        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()

        onPaint: {
          var ctx = getContext("2d")
          if (!ctx) return
          ctx.clearRect(0, 0, width, height)
          if (width < 2 || height < 2) return

          var c = root.backdropTint
          var rgb = Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255)
          var cx = width / 2
          var cy = height / 2
          var radius = Math.max(width, height) * 0.70
          var slider = Math.max(0, Math.min(1, root.panelOpacity))
          function veil(base) {
            // 0..0.5 fades from transparent to the original veil; 0.5..1
            // continues from that veil to a fully opaque panel.
            if (slider <= 0.5) return Math.max(0, Math.min(1, base * (slider / 0.5)))
            return Math.max(0, Math.min(1, base + (1 - base) * ((slider - 0.5) / 0.5)))
          }
          var grad = ctx.createRadialGradient(cx, cy, 0, cx, cy, radius)
          grad.addColorStop(0.0, "rgba(" + rgb + "," + veil(root.backdropCenterOpacity) + ")")
          grad.addColorStop(0.52, "rgba(" + rgb + "," + veil(root.backdropMidOpacity) + ")")
          grad.addColorStop(1.0, "rgba(" + rgb + "," + veil(root.backdropEdgeOpacity) + ")")
          ctx.fillStyle = grad
          ctx.fillRect(0, 0, width, height)

          if (!root.dotMatrixEnabled) return

          // Faint full-panel LCD pixel matrix behind the whole interface:
          // tiny accent-lit pixels on a 4px pitch with hairline cell gaps.
          var pitch = 4
          var accent = root.accentColor
          var ar = Math.round(accent.r * 255) + "," + Math.round(accent.g * 255) + "," + Math.round(accent.b * 255)
          var fg = root.fgColor
          var fr = Math.round(fg.r * 255) + "," + Math.round(fg.g * 255) + "," + Math.round(fg.b * 255)
          ctx.fillStyle = "rgba(" + ar + ",0.075)"
          for (var py = 1; py < height; py += pitch) {
            for (var px = 1; px < width; px += pitch) {
              ctx.fillRect(px, py, 1, 1)
            }
          }
          ctx.strokeStyle = "rgba(" + fr + ",0.022)"
          ctx.lineWidth = 1
          ctx.beginPath()
          for (var gx = 0.5; gx < width; gx += pitch) {
            ctx.moveTo(gx, 0)
            ctx.lineTo(gx, height)
          }
          for (var gy = 0.5; gy < height; gy += pitch) {
            ctx.moveTo(0, gy)
            ctx.lineTo(width, gy)
          }
          ctx.stroke()
        }

        Connections {
          target: Commons.Color
          function onBackgroundChanged() { backdrop.requestPaint() }
          function onAccentChanged() { backdrop.requestPaint() }
          function onForegroundChanged() { backdrop.requestPaint() }
        }
      }

      Item {
        id: frame
        anchors.fill: parent
        opacity: root.opened ? 1 : 0
        scale: root.opened ? 1 : 0.975
        transformOrigin: Item.Center

        Behavior on opacity {
          NumberAnimation {
            duration: Style.duration(root.opened ? 190 : 130)
            easing.type: Easing.OutCubic
          }
        }
        Behavior on scale {
          NumberAnimation {
            duration: Style.duration(root.opened ? 220 : 130)
            easing.type: Easing.OutCubic
          }
        }

        // The only full-screen interaction: an empty click aborts. There is no
        // fill, no scrim and no card here.
        MouseArea {
          anchors.fill: parent
          enabled: root.opened
          onClicked: root.requestClose()
        }

        // ── HUD corner brackets ──────────────────────────────────────────
        Repeater {
          model: [
            { right: false, bottom: false, rot: 0 },
            { right: true, bottom: false, rot: 90 },
            { right: true, bottom: true, rot: 180 },
            { right: false, bottom: true, rot: 270 }
          ]
          delegate: Item {
            id: bracket
            required property var modelData
            width: root.hudMarkerSize
            height: root.hudMarkerSize
            x: modelData.right ? frame.width - root.hudMarkerInset - width : root.hudMarkerInset
            y: modelData.bottom ? frame.height - root.hudMarkerInset - height : root.hudMarkerInset
            rotation: modelData.rot
            opacity: 0.56
            Rectangle { x: 0; y: 0; width: parent.width; height: 1; color: root.accentColor }
            Rectangle { x: 0; y: 0; width: 1; height: parent.height; color: root.accentColor }
          }
        }

        // ── HUD copy ─────────────────────────────────────────────────────
        Column {
          x: root.hudTextInset
          y: root.hudTextInset
          spacing: 2
          Text {
            textFormat: Text.PlainText
            text: "WEYLAND-YUTANI CORP"
            color: Qt.lighter(root.accentColor, 1.25)
            opacity: 0.95
            font.family: Style.font.family
            font.pixelSize: Math.max(9, Style.font.caption)
            font.bold: true
            font.letterSpacing: 1.5
            style: Text.Raised
            styleColor: Qt.rgba(0, 0, 0, 0.78)
          }
          Text {
            textFormat: Text.PlainText
            text: "MU/TH/UR 6000  //  INTERFACE 801"
            color: root.fgColor
            opacity: 0.78
            font.family: Style.font.family
            font.pixelSize: Math.max(9, Style.font.caption)
            font.letterSpacing: 1.0
            style: Text.Raised
            styleColor: Qt.rgba(0, 0, 0, 0.78)
          }
        }

        Column {
          anchors.right: parent.right
          anchors.rightMargin: root.hudTextInset
          y: root.hudTextInset
          spacing: 2
          Text {
            anchors.right: parent.right
            textFormat: Text.PlainText
            text: "SYS " + root.clockText + "  //  LINK NOMINAL"
            color: root.fgColor
            opacity: 0.82
            font.family: Style.font.family
            font.pixelSize: Math.max(9, Style.font.caption)
            font.letterSpacing: 1.0
            style: Text.Raised
            styleColor: Qt.rgba(0, 0, 0, 0.78)
          }
          Text {
            anchors.right: parent.right
            textFormat: Text.PlainText
            text: "LAUNCH MATRIX  //  " + root.visibleCount + " / " + root.itemCount + " ENTRIES"
            color: Qt.lighter(root.accentColor, 1.25)
            opacity: 0.90
            font.family: Style.font.family
            font.pixelSize: Math.max(9, Style.font.caption)
            font.letterSpacing: 1.0
            style: Text.Raised
            styleColor: Qt.rgba(0, 0, 0, 0.78)
          }
        }

        Text {
          anchors.left: parent.left
          anchors.leftMargin: root.hudTextInset
          anchors.bottom: parent.bottom
          anchors.bottomMargin: root.hudTextInset
          textFormat: Text.PlainText
          text: "[ \u2191\u2193\u2190\u2192 ] ROTATE   [ TYPE ] FILTER   [ TAB ] CHANNEL   [ ENTER ] ENGAGE   [ ESC ] ABORT"
          color: root.fgColor
          opacity: 0.72
          font.family: Style.font.family
          font.pixelSize: Math.max(9, Style.font.caption)
          font.letterSpacing: 0.9
          style: Text.Raised
          styleColor: Qt.rgba(0, 0, 0, 0.80)
        }

        Text {
          anchors.right: parent.right
          anchors.rightMargin: root.hudTextInset
          anchors.bottom: parent.bottom
          anchors.bottomMargin: root.hudTextInset
          textFormat: Text.PlainText
          text: "SPECIAL ORDER 937  //  BUILD " + root.version
          color: Qt.lighter(root.warningColor, 1.12)
          opacity: 0.66
          font.family: Style.font.family
          font.pixelSize: Math.max(9, Style.font.caption)
          font.letterSpacing: 1.0
          style: Text.Raised
          styleColor: Qt.rgba(0, 0, 0, 0.80)
        }

        // ── channel tabs ─────────────────────────────────────────────────
        // Fixed above the core, outside the spinning wheel stage so they stay
        // put while a channel transition plays. The gap at x = 0 splits the
        // tabs evenly over the far (top) edge of the tilted disc.
        Repeater {
          model: root.categories
          delegate: Item {
            id: channelTab
            required property var modelData
            required property int index
            readonly property var sec: modelData
            readonly property bool isLeft: index === 0
            readonly property bool isActive: sec.id === root.effectiveChannel && root.query === ""
            readonly property bool hasHits: root.query === "" || root.channelHitCount(sec.id) > 0
            readonly property color tone: Qt.lighter(root.catColor(sec.id), 1.26)

            width: tabText.implicitWidth
            height: tabText.implicitHeight + 8
            x: isLeft ? root.cx - 24 - width : root.cx + 24
            y: root.cy - root.coreR - 104
            z: 14

            Text {
              id: tabText
              anchors.left: parent.left
              anchors.top: parent.top
              textFormat: Text.PlainText
              text: channelTab.sec.index + " // " + channelTab.sec.label
                + (root.query !== "" ? "  [" + root.channelHitCount(channelTab.sec.id) + "]" : "")
              color: channelTab.isActive ? channelTab.tone : root.fgColor
              opacity: channelTab.isActive ? 1.0 : (channelTab.hasHits ? 0.58 : 0.30)
              font.family: Style.font.family
              font.pixelSize: Math.max(9, Style.font.caption)
              font.bold: channelTab.isActive
              font.letterSpacing: 1.4
              style: Text.Outline
              styleColor: Qt.rgba(0, 0, 0, 0.84)

              Behavior on opacity {
                NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
              }
            }

            Rectangle {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: tabText.bottom
              anchors.topMargin: 3
              height: 2
              radius: 1
              color: channelTab.tone
              opacity: channelTab.isActive ? 1.0 : 0.0

              Behavior on opacity {
                NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic }
              }
            }

            MouseArea {
              anchors.fill: parent
              anchors.margins: -8
              cursorShape: Qt.PointingHandCursor
              onClicked: root.switchChannel(channelTab.sec.id, channelTab.index === 0 ? -1 : 1)
            }
          }
        }

        // ── the wheel: only the active channel (or search hits) ──────────
        Item {
          id: wheelStage
          anchors.fill: parent
          opacity: root.wheelOpacity
          scale: root.wheelScale
          transformOrigin: Item.Center
          transform: Matrix4x4 { matrix: root.tiltMatrix }
          z: 4

          Dial {
            id: dial
            anchors.centerIn: parent
            width: root.dialSize
            height: root.dialSize
            orbit: root.orbitR
            core: root.coreR
            clock: root.clock
            openPhase: root.openPhase
            selectedSlot: root.selectedVisibleIndex
            rotation: -root.rotorOffset * 360 / Math.max(1, root.visibleCount)
            transformOrigin: Item.Center
            hoveredSlot: root.hoveredVisibleIndex
            items: root.visibleItems
            sectors: root.sectors
            foreground: root.fgColor
            accentColor: root.accentColor
            warningColor: root.warningColor
            urgentColor: root.urgentColor
            z: 2
          }

        }

        // ── upright labels + microcodes over the tilted disc ─────────────
        // Rendered as normal 2D text at projected screen positions (same maths
        // as tiltMatrix) so they stay sharp and horizontal instead of being
        // squashed/pixelated by the 3D transform.
        Item {
          id: labelStage
          anchors.fill: parent
          opacity: root.wheelOpacity
          scale: root.wheelScale
          transformOrigin: Item.Center
          z: 5

          // ── names fanned around the outside of the orbit ───────────────
          Repeater {
            model: root.visibleSlots
            delegate: Text {
              id: appLabel
              required property int modelData
              required property int index
              readonly property int slot: modelData
              readonly property int vindex: index
              readonly property var entry: root.items[slot]
              readonly property real ang: root.angleOf(vindex)
              readonly property real dir: Math.cos(ang)
              readonly property var proj: root.projectDisc(
                root.cx + Math.cos(ang) * root.labelRadius,
                root.cy + Math.sin(ang) * root.labelRadius)
              readonly property bool isSelected: slot === root.selectedSlot && root.selectedItem !== null
              readonly property bool isHovered: slot === root.hoveredSlot
              // Depth cue: labels on the far/back edge render a smaller font
              // (crisply at native size), growing towards the near/front edge.
              readonly property real depthT: Math.max(0, Math.min(1, (proj.scale - 0.82) / 0.42))

              x: dir > 0.20 ? proj.x : (dir < -0.20 ? proj.x - implicitWidth : proj.x - implicitWidth / 2)
              y: proj.y - implicitHeight / 2
              width: implicitWidth
              text: entry.name.toUpperCase()
              textFormat: Text.PlainText
              color: isSelected ? root.fgColor : Qt.lighter(root.catColor(entry.category), 1.32)
              opacity: isSelected ? 1.0 : (isHovered ? 1.0 : 0.82)
              font.family: Style.font.family
              font.pixelSize: Math.max(8, Math.round(root.labelPx * (0.72 + 0.38 * depthT))) + (isSelected ? 1 : 0)
              font.letterSpacing: 0.55
              font.bold: isSelected
              style: Text.Outline
              styleColor: Qt.rgba(0, 0, 0, 0.86)
              z: 8

              Behavior on opacity {
                NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
              }

              MouseArea {
                anchors.fill: parent
                anchors.margins: -3
                hoverEnabled: true
                enabled: root.opened && !root.channelSwitching
                cursorShape: Qt.PointingHandCursor
                onClicked: root.engageSlot(appLabel.slot)
                onEntered: if (root.hoverArmed) root.hoverSlot(appLabel.slot)
                onPositionChanged: function(mouse) {
                  root.hoverArmed = true
                  root.hoverSlot(appLabel.slot)
                }
                onExited: root.unhoverSlot(appLabel.slot)
              }
            }
          }

          // ── node microcodes ────────────────────────────────────────────
          Repeater {
            model: root.visibleSlots
            delegate: Item {
              id: node
              required property int modelData
              required property int index
              readonly property int slot: modelData
              readonly property int vindex: index
              readonly property var entry: root.items[slot]
              readonly property bool isSelected: slot === root.selectedSlot && root.selectedItem !== null
              readonly property var proj: root.projectDisc(root.nodeX(vindex), root.nodeY(vindex))
              readonly property real depthT: Math.max(0, Math.min(1, (proj.scale - 0.82) / 0.42))

              width: 46
              height: 46
              x: proj.x - width / 2
              y: proj.y - height / 2
              z: 10

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: node.entry.code
                color: node.isSelected ? root.fgColor : Qt.lighter(root.catColor(node.entry.category), 1.32)
                opacity: node.isSelected ? 1.0 : 0.92
                font.family: Style.font.family
                font.pixelSize: Math.max(7, Math.round(Math.max(8, Style.font.caption - 1) * (0.80 + 0.30 * node.depthT)))
                font.letterSpacing: 0.4
                font.bold: node.isSelected
                style: Text.Raised
                styleColor: Qt.rgba(0, 0, 0, 0.80)
              }

              MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                enabled: root.opened && !root.channelSwitching
                cursorShape: Qt.PointingHandCursor
                onClicked: root.engageSlot(node.slot)
                onEntered: if (root.hoverArmed) root.hoverSlot(node.slot)
                onPositionChanged: function(mouse) {
                  root.hoverArmed = true
                  root.hoverSlot(node.slot)
                }
                onExited: root.unhoverSlot(node.slot)
              }
            }
          }
        }

        // ── embedded side terminal windows ──────────────────────────────
        TechWindow {
          id: atmosTerminal
          visible: root.leftTerminalEnabled
          x: root.terminalLeftX
          y: root.terminalY
          width: root.terminalW
          height: root.terminalH
          z: 6
          title: "ATMOS // SECTOR 07"
          status: "LIVE"
          bodyText: root.atmosScreenText
          scroll: 0
          cursorOn: root.cursorOn
          lineHeight: root.terminalLineHeight
          fontSize: root.terminalFontPx
          fontFamily: Style.font.family
          fg: root.fgColor
          accent: root.accentColor
          glitch: root.glitch
          glitchX: root.glitchJx
          glitchY: root.glitchJy
          clock: root.clock
          active: root.opened
          effectsOn: root.effectsEnabled
          scanlinesOn: root.scanlinesEnabled
        }

        TechWindow {
          id: bootTerminal
          visible: root.rightTerminalEnabled
          x: root.terminalRightX
          y: root.terminalY
          width: root.terminalW
          height: root.terminalH
          z: 6
          title: "MU/TH/UR // BOOT LOG"
          status: root.bootClearing ? "CLS" : (root.bootPaused ? "HOLD" : "RX 801")
          bodyText: root.bootScreenText
          scroll: 0
          cursorOn: root.bootCursorOn
          lineHeight: root.terminalLineHeight
          fontSize: root.terminalFontPx
          fontFamily: Style.font.family
          fg: root.fgColor
          accent: root.accentColor
          glitch: Math.min(1, root.glitch + (root.bootPaused ? 0.20 : 0))
          glitchX: root.glitchJx
          glitchY: root.glitchJy
          clock: root.clock
          active: root.opened
          effectsOn: root.effectsEnabled
          scanlinesOn: root.scanlinesEnabled
        }

        // ── running-app / quick-view thumbnail feed ─────────────────────
        Item {
          id: thumbLink
          visible: root.previewVisible
          anchors.fill: parent
          z: 7

          // Leader line from the thumbnail card to the dial's outer orbit.
          Rectangle {
            x: Math.round(root.thumbLinkStartX)
            y: Math.round(root.thumbLinkY)
            width: root.thumbLinkLength
            height: 1
            color: Util.alpha(root.accentColor, 0.40)
          }
          Rectangle {
            x: Math.round(root.thumbLinkStartX) - 1
            y: Math.round(root.thumbLinkY) - 4
            width: 1
            height: 9
            color: Util.alpha(root.accentColor, 0.62)
          }
          Rectangle {
            x: Math.round(root.thumbLinkEndX) - 4
            y: Math.round(root.thumbLinkY) - 4
            width: 1
            height: 9
            color: Util.alpha(root.accentColor, 0.62)
          }
          Rectangle {
            x: Math.round(root.thumbLinkEndX) - 10
            y: Math.round(root.thumbLinkY) - 2
            width: 5
            height: 5
            radius: 2.5
            color: root.accentColor
            opacity: 0.88
          }
          // Small travelling pulse along the link.
          Rectangle {
            visible: root.effectsEnabled && !Style.reduceMotion
            x: Math.round(root.thumbLinkStartX)
              + ((root.clock * 74) % Math.max(1, root.thumbLinkLength - 12))
            y: Math.round(root.thumbLinkY) - 0.5
            width: 12
            height: 2
            radius: 1
            color: Util.alpha(root.accentColor, 0.78)
          }
        }

        ThumbnailPreview {
          id: thumbPreview
          visible: root.previewVisible
          x: Math.round(root.thumbX)
          y: Math.round(root.thumbY)
          width: root.thumbW
          height: root.thumbH
          z: 8
          entryCode: root.selectedItem ? String(root.selectedItem.code || "") : ""
          entryName: root.selectedItem ? String(root.selectedItem.name || "") : ""
          assetSource: root.previewAsset
          liveToplevel: root.previewToplevel
          active: root.opened
          effectsOn: root.effectsEnabled
          scanlinesOn: root.scanlinesEnabled
          fg: root.fgColor
          accent: root.accentColor
          fontFamily: Style.font.family
          glitch: root.glitch
          glitchX: root.glitchJx
          glitchY: root.glitchJy
          clock: root.clock
        }

        // ── central readout ──────────────────────────────────────────────
        Item {
          id: core
          anchors.centerIn: parent
          width: Math.max(root.contentW + 36, root.coreR * 1.8)
          height: root.coreR * 1.8
          z: 12

          MouseArea {
            anchors.fill: parent
            enabled: root.opened
            cursorShape: root.selectedItem ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: root.engage()
          }

          Column {
            id: readout
            anchors.centerIn: parent
            width: root.contentW
            spacing: 4

            // filter line
            Item {
              width: parent.width
              height: 16
              Text {
                anchors.centerIn: parent
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                text: root.searchText
                color: root.query !== "" ? Qt.lighter(root.accentColor, 1.3) : root.fgColor
                opacity: root.query !== "" ? 0.98 : 0.46
                font.family: Style.font.family
                font.pixelSize: Math.max(9, Style.font.caption)
                font.bold: root.query !== ""
                font.letterSpacing: 1.25
                style: Text.Raised
                styleColor: Qt.rgba(0, 0, 0, 0.82)
              }
            }

            // index / channel / microcode
            Item {
              width: parent.width
              height: 14
              Text {
                anchors.centerIn: parent
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                text: root.metaText
                color: root.selectedItem ? Qt.lighter(root.selectedCatColor, 1.22) : root.warningColor
                opacity: 0.96
                font.family: Style.font.family
                font.pixelSize: Math.max(9, Style.font.caption)
                font.bold: true
                font.letterSpacing: 1.2
                style: Text.Raised
                styleColor: Qt.rgba(0, 0, 0, 0.82)
              }
            }

            // title
            Item {
              id: titleBox
              width: parent.width
              height: 58

              Text {
                id: titleHalo
                visible: root.effectsEnabled
                anchors.centerIn: parent
                width: titleBox.width
                height: titleBox.height
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                textFormat: Text.PlainText
                text: root.titleDisplayText
                color: root.selectedItem ? root.selectedCatColor : root.urgentColor
                opacity: 0.56 + root.glitch * 0.32
                font.family: root.displayFont
                font.pixelSize: 38
                fontSizeMode: Text.Fit
                minimumPixelSize: 18
                font.letterSpacing: 0.6
                wrapMode: Text.NoWrap
                layer.enabled: true
                layer.smooth: true
                layer.effect: MultiEffect {
                  blurEnabled: true
                  blur: 0.95
                  blurMax: 24
                }
              }

              // RGB ghosting: red sits down-left, green up-centre and blue
              // down-right at rest; all three split, skew and jitter together
              // while a glitch burst is decaying.
              Text {
                id: titleGhostR
                visible: root.effectsEnabled
                anchors.centerIn: parent
                anchors.horizontalCenterOffset: -(root.ghostSplit + root.ghostSkew)
                anchors.verticalCenterOffset: root.ghostLift + root.glitch * root.glitchJy * 1.2
                width: titleBox.width
                height: titleBox.height
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                textFormat: Text.PlainText
                text: root.titleDisplayText
                color: root.rgbRed
                opacity: 0.22 + root.glitch * 0.54
                z: 1
                font.family: root.displayFont
                font.pixelSize: 38
                fontSizeMode: Text.Fit
                minimumPixelSize: 18
                font.letterSpacing: 0.6
                wrapMode: Text.NoWrap
              }

              Text {
                id: titleGhostG
                visible: root.effectsEnabled
                anchors.centerIn: parent
                anchors.horizontalCenterOffset: root.ghostSkew * 0.5 - root.glitch * root.glitchJy * 2.0
                anchors.verticalCenterOffset: -(root.ghostLift * 0.9) - root.glitch * root.glitchJy * 1.0
                width: titleBox.width
                height: titleBox.height
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                textFormat: Text.PlainText
                text: root.titleDisplayText
                color: root.rgbGreen
                opacity: 0.16 + root.glitch * 0.48
                z: 1
                font.family: root.displayFont
                font.pixelSize: 38
                fontSizeMode: Text.Fit
                minimumPixelSize: 18
                font.letterSpacing: 0.6
                wrapMode: Text.NoWrap
              }

              Text {
                id: titleGhostB
                visible: root.effectsEnabled
                anchors.centerIn: parent
                anchors.horizontalCenterOffset: root.ghostSplit + root.ghostSkew
                anchors.verticalCenterOffset: root.ghostLift + root.glitch * root.glitchJy * 1.2
                width: titleBox.width
                height: titleBox.height
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                textFormat: Text.PlainText
                text: root.titleDisplayText
                color: root.rgbBlue
                opacity: 0.24 + root.glitch * 0.56
                z: 1
                font.family: root.displayFont
                font.pixelSize: 38
                fontSizeMode: Text.Fit
                minimumPixelSize: 18
                font.letterSpacing: 0.6
                wrapMode: Text.NoWrap
              }

              // Horizontal RGB tear bands: clipped red, green and blue slices
              // of the title that jump sideways during a glitch burst.
              Item {
                id: tearR
                visible: root.effectsEnabled
                x: 0
                y: titleBox.height * root.glitchBandA
                width: titleBox.width
                height: Math.max(4, titleBox.height * (0.10 + 0.06 * Math.abs(root.glitchJx)))
                clip: true
                opacity: Math.min(1.0, root.glitch * 1.25)
                z: 2

                Text {
                  x: root.glitch * root.glitchJx * 18.0 + root.glitch * 3.0
                  y: -tearR.y + root.glitch * root.glitchJy * 2.0
                  width: titleBox.width
                  height: titleBox.height
                  horizontalAlignment: Text.AlignHCenter
                  verticalAlignment: Text.AlignVCenter
                  textFormat: Text.PlainText
                  text: root.titleDisplayText
                  color: root.rgbRed
                  font.family: root.displayFont
                  font.pixelSize: 38
                  fontSizeMode: Text.Fit
                  minimumPixelSize: 18
                  font.letterSpacing: 0.6
                  wrapMode: Text.NoWrap
                }
              }

              Item {
                id: tearG
                visible: root.effectsEnabled
                x: 0
                y: titleBox.height * ((root.glitchBandA + 0.37) % 1.0)
                width: titleBox.width
                height: Math.max(3, titleBox.height * (0.06 + 0.04 * Math.abs(root.glitchJy)))
                clip: true
                opacity: Math.min(1.0, root.glitch * 1.05)
                z: 2

                Text {
                  x: root.glitch * root.glitchJy * 11.0
                  y: -tearG.y + root.glitch * root.glitchJx * 1.5
                  width: titleBox.width
                  height: titleBox.height
                  horizontalAlignment: Text.AlignHCenter
                  verticalAlignment: Text.AlignVCenter
                  textFormat: Text.PlainText
                  text: root.titleDisplayText
                  color: root.rgbGreen
                  font.family: root.displayFont
                  font.pixelSize: 38
                  fontSizeMode: Text.Fit
                  minimumPixelSize: 18
                  font.letterSpacing: 0.6
                  wrapMode: Text.NoWrap
                }
              }

              Item {
                id: tearB
                visible: root.effectsEnabled
                x: 0
                y: titleBox.height * root.glitchBandB
                width: titleBox.width
                height: Math.max(3, titleBox.height * (0.07 + 0.05 * Math.abs(root.glitchJy)))
                clip: true
                opacity: Math.min(1.0, root.glitch * 1.15)
                z: 2

                Text {
                  x: -root.glitch * root.glitchJx * 13.0
                  y: -tearB.y
                  width: titleBox.width
                  height: titleBox.height
                  horizontalAlignment: Text.AlignHCenter
                  verticalAlignment: Text.AlignVCenter
                  textFormat: Text.PlainText
                  text: root.titleDisplayText
                  color: root.rgbBlue
                  font.family: root.displayFont
                  font.pixelSize: 38
                  fontSizeMode: Text.Fit
                  minimumPixelSize: 18
                  font.letterSpacing: 0.6
                  wrapMode: Text.NoWrap
                }
              }

              // Thin accent scanline that snaps with the first tear band.
              Rectangle {
                x: 0
                y: tearR.y + tearR.height * 0.5
                width: titleBox.width
                height: 1
                color: Qt.lighter(root.accentColor, 1.3)
                opacity: root.glitch * 0.55
                z: 3
              }

              Text {
                id: titleMain
                anchors.centerIn: parent
                width: titleBox.width
                height: titleBox.height
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                textFormat: Text.PlainText
                text: root.titleDisplayText
                color: root.selectedItem ? Qt.lighter(root.fgColor, 1.12) : root.warningColor
                opacity: 1.0 - root.glitch * 0.10 * Math.abs(root.glitchJy)
                font.family: root.displayFont
                font.pixelSize: 38
                fontSizeMode: Text.Fit
                minimumPixelSize: 18
                font.letterSpacing: 0.6
                wrapMode: Text.NoWrap
                layer.enabled: root.effectsEnabled
                layer.smooth: true
                layer.effect: MultiEffect {
                  shadowEnabled: true
                  shadowColor: Qt.rgba(0, 0, 0, 0.92)
                  shadowBlur: 0.95
                  shadowVerticalOffset: 0
                  shadowHorizontalOffset: 0
                  blurMax: 22
                }
              }
            }

            // description
            Item {
              width: parent.width
              height: 38
              Text {
                anchors.fill: parent
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                textFormat: Text.PlainText
                text: root.descText
                color: root.fgColor
                opacity: root.selectedItem ? 0.94 : 0.86
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
                lineHeight: 1.16
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                style: Text.Raised
                styleColor: Qt.rgba(0, 0, 0, 0.86)
                layer.enabled: true
                layer.smooth: true
                layer.effect: MultiEffect {
                  shadowEnabled: true
                  shadowColor: Qt.rgba(0, 0, 0, 0.92)
                  shadowBlur: 0.9
                  shadowVerticalOffset: 0
                  shadowHorizontalOffset: 0
                  blurMax: 18
                }
              }
            }

            // action / keybind hint
            Item {
              width: parent.width
              height: 18
              Text {
                anchors.centerIn: parent
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                text: root.actionText
                color: root.selectedItem ? Qt.lighter(root.selectedCatColor, 1.28) : root.warningColor
                opacity: 1.0
                font.family: Style.font.family
                font.pixelSize: Math.max(9, Style.font.caption)
                font.bold: true
                font.letterSpacing: 1.15
                style: Text.Raised
                styleColor: Qt.rgba(0, 0, 0, 0.88)
              }
            }
          }

          // Launcher settings gear, sitting at the bottom of the core sphere.
          Item {
            id: settingsGear
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 6
            width: 30
            height: 28
            z: 20
            opacity: root.settingsOpen || settingsArea.containsMouse ? 1 : 0.72

            Rectangle {
              anchors.fill: parent
              radius: 7
              color: root.settingsOpen || settingsArea.containsMouse
                ? Util.alpha(root.accentColor, 0.18) : "transparent"
              border.width: 1
              border.color: root.settingsOpen || settingsArea.containsMouse
                ? Util.alpha(root.accentColor, 0.55) : "transparent"

              Behavior on color { ColorAnimation { duration: Style.duration(120) } }
            }
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\u{F0493}"
              color: root.settingsOpen || settingsArea.containsMouse ? root.accentColor : root.fgColor
              font.family: Style.font.family
              font.pixelSize: Math.max(12, Style.font.body)
              style: Text.Raised
              styleColor: Qt.rgba(0, 0, 0, 0.80)
            }
            MouseArea {
              id: settingsArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              enabled: root.opened
              onClicked: root.toggleSettings()
            }
          }
        }

        // ── launcher settings scrim + card ──────────────────────────────
        Item {
          id: settingsLayer
          anchors.fill: parent
          z: 25
          visible: root.settingsOpen

          Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.22)
          }
          MouseArea {
            anchors.fill: parent
            enabled: root.settingsOpen
            onClicked: root.settingsOpen = false
          }
          LauncherSettings {
            x: root.settingsCardX
            y: root.settingsCardY
            width: root.settingsCardW
            height: root.settingsCardH
            effectsOn: root.effectsEnabled
            leftTerminalOn: root.leftTerminalEnabled
            rightTerminalOn: root.rightTerminalEnabled
            scanlinesOn: root.scanlinesEnabled
            dotMatrixOn: root.dotMatrixEnabled
            thumbnailOn: root.thumbnailEnabled
            panelOpacity: root.panelOpacity
            fg: root.fgColor
            accent: root.accentColor
            fontFamily: Style.font.family
            onToggled: function(key) { root.setSettingBool(key, !root.getSettingBool(key)) }
            onOpacityMoved: function(value) { root.setPanelOpacity(value) }
          }
        }
        // ── fullscreen CRT scanline layer ────────────────────────────────
        Item {
          id: scanlineOverlay
          anchors.fill: parent
          z: 30
          visible: root.opened && root.scanlinesEnabled

          // Faint horizontal scanline grating across the whole panel.
          Canvas {
            id: fullScanlines
            anchors.fill: parent
            antialiasing: false
            renderStrategy: Canvas.Cooperative
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
              var ctx = getContext("2d")
              if (!ctx) return
              ctx.clearRect(0, 0, width, height)
              ctx.fillStyle = "rgba(0,0,0,0.085)"
              for (var y = 0; y < height; y += 3) ctx.fillRect(0, y, width, 1)
              ctx.fillStyle = "rgba(255,255,255,0.018)"
              for (var y2 = 1; y2 < height; y2 += 3) ctx.fillRect(0, y2, width, 1)
            }
          }

          // Slow phosphor scan beam sweeping the full screen top to bottom.
          Item {
            id: fullScanBeam
            visible: root.scanlinesEnabled && !Style.reduceMotion
            x: 0
            width: parent.width
            height: 96
            y: ((root.clock * 115) % (parent.height + 140)) - 70

            Rectangle {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: parent.top
              height: parent.height
              gradient: Gradient {
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.82; color: Util.alpha(root.accentColor, 0.022) }
                GradientStop { position: 0.96; color: Util.alpha(root.accentColor, 0.080) }
                GradientStop { position: 1.0; color: Util.alpha(root.accentColor, 0.135) }
              }
            }
            Rectangle {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              height: 1
              color: Qt.lighter(root.accentColor, 1.25)
              opacity: 0.22
            }
          }
        }
      }
    }
  }
}
