import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Experimental third popout: grows out of the left portal side bar while the
// top shelf is active (tiled/scrolling mode). It duplicates the pill's
// Omarchy indicator toggles as icon-only buttons for evaluation; the pill
// keeps its own identical IndicatorStrip.
PanelWindow {
  id: root

  property bool active: true
  property string fontFamily: Style.font.family
  readonly property int hitWidth: 10
  readonly property int panelWidth: 54
  readonly property int cornerRadius: 10
  readonly property int overshootMargin: 16
  // Full-height card geometry, used by the left-sidebar tabs below so they
  // never cover the bottom row (animation toggle + OmaSettings gear) and still
  // leave room above the bottom bar for both tabs.
  readonly property int cardCenterOffset: -8
  readonly property int cardContentHeight: iconColumn.implicitHeight + 16
  readonly property int cardBottom: Math.round(root.height / 2
    + root.cardCenterOffset + root.cardContentHeight / 2)
  readonly property color bgColor: "#000000"
  readonly property color fg: Commons.Color.popups.text
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: Commons.Color.urgent
  readonly property color muted: Util.alpha(Commons.Color.popups.text, 0.52)

  property bool panelOpen: false
  property real reveal: 0
  // Pushed out: fast swell with a small surface-tension overshoot that settles.
  // Pulled back: a brief outward bulge as suction builds, then it slips in.
  Behavior on reveal {
    NumberAnimation {
      duration: root.panelOpen ? 360 : 300
      easing.type: root.panelOpen ? Easing.OutBack : Easing.InBack
      easing.overshoot: root.panelOpen ? 1.7 : 1.6
    }
  }

  // ---- duplicated Omarchy indicator state (same as SystemIndicators.qml) ---
  property bool stayAwake: false
  property bool wallpaperActive: false
  property bool dnd: false
  property bool nightLight: false
  property bool recording: false
  property bool vpn: false
  property bool vpnConnected: false
  property bool vpnBusy: false
  property string vpnState: "Unknown"
  property string vpnName: ""
  property int updatesCount: 0
  property bool updatesChecked: false
  property double updatesCheckedAt: 0
  readonly property string updatesBadgeText: !root.updatesChecked
    ? "…" : (root.updatesCount > 99 ? "99+" : String(root.updatesCount))

  readonly property string home: Quickshell.env("HOME")
  readonly property string wallpaperScript: home + "/.local/bin/wallpaper-video"
  readonly property string updatesScript: home + "/.config/omarchy/plugins/nik.updates/bin/updates"
  readonly property string stayAwakePath: home + "/.local/state/omarchy/indicators/stay-awake"
  readonly property string stayAwakeDir: home + "/.local/state/omarchy/indicators"
  readonly property string quietPath: home + "/.local/state/omarchy/notifications/quiet.json"

  anchors.top: true
  anchors.bottom: true
  anchors.left: true
  implicitWidth: root.hitWidth + root.panelWidth + root.overshootMargin
  color: "transparent"
  visible: root.active
  exclusionMode: ExclusionMode.Ignore
  exclusiveZone: 0
  WlrLayershell.namespace: "nik.bottom-bar.left-popout"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

  // Only the 10px side bar is interactive while closed, so it never steals
  // input from tiled windows beyond the already-reserved portal strip. The
  // grown card joins the input region while open.
  mask: Region {
    Region {
      x: 0
      y: 0
      width: root.hitWidth
      height: root.height
    }
    Region {
      x: 0
      y: root.panelOpen ? card.y : 0
      width: root.panelOpen ? root.hitWidth + root.panelWidth : 0
      height: root.panelOpen ? card.height : 0
    }
  }

  HoverHandler {
    id: windowHover
    onHoveredChanged: {
      if (hovered) {
        closeTimer.stop()
        openTimer.restart()
      } else {
        openTimer.stop()
        scheduleClose()
      }
    }
  }

  function scheduleClose() {
    if (root.panelOpen) closeTimer.restart()
  }

  function refresh() {
    if (!stayAwakeProc.running) stayAwakeProc.running = true
    if (!wallpaperProc.running) wallpaperProc.running = true
    if (!nightProc.running) nightProc.running = true
    if (!recProc.running) recProc.running = true
    if (!vpnProc.running) vpnProc.running = true
    quietFile.reload()
  }

  function updateVpnState(raw) {
    // WireGuard / VPN state from NetworkManager.
    var active = false
    var firstName = ""
    var activeName = ""
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var p = lines[i].split(":")
      if (p.length >= 3 && /vpn|wireguard/i.test(String(p[1] || ""))) {
        if (firstName === "") firstName = String(p[0])
        if (String(p[2]) === "yes") {
          active = true
          activeName = String(p[0])
        }
      }
    }
    root.vpnName = active ? activeName : firstName
    root.vpnState = active ? "Connected" : "Disconnected"
    root.vpnConnected = active
    root.vpn = active
  }

  function parseQuiet(raw) {
    var on = false
    try {
      var data = JSON.parse(String(raw || ""))
      on = !!(data && data.dnd === true)
    } catch (e) {
      on = false
    }
    root.dnd = on
  }

  function parseNight(raw) {
    var m = /[0-9]+/.exec(String(raw || ""))
    var temp = m ? Number(m[0]) : null
    root.nightLight = temp !== null && temp < 6000
  }

  function refreshUpdates(force) {
    if (updatesProc.running) return
    var stale = !root.updatesChecked
      || (Date.now() - root.updatesCheckedAt) > 300000
    if (force || stale) updatesProc.running = true
  }

  function parseUpdates(raw) {
    try {
      var data = JSON.parse(String(raw || ""))
      if (!data || typeof data !== "object") return
      var repo = Array.isArray(data.repo) ? data.repo.length : 0
      var aur = Array.isArray(data.aur) ? data.aur.length : 0
      root.updatesCount = repo + aur
      root.updatesChecked = true
      root.updatesCheckedAt = Date.now()
    } catch (e) {
      // Keep the previous count if the check did not return valid JSON.
    }
  }

  function toggleKey(key) {
    if (key === "stayAwake") {
      Quickshell.execDetached(["omarchy-shell", "idle", "toggle"])
    } else if (key === "dnd") {
      // Prefer the in-shell IPC registry so the toggle does not depend on the
      // omarchy-shell CLI/PATH being available; fall back to the CLI.
      var res = IpcRegistry.call("notifications", "toggleDnd", [])
      if (res && res.ran) {
        root.dnd = String(res.output || "").trim() === "on"
      } else {
        Quickshell.execDetached(["omarchy-shell", "notifications", "toggleDnd"])
      }
    } else if (key === "nightLight") {
      Quickshell.execDetached(["omarchy-shell", "nightlight", "toggle"])
    } else if (key === "recording") {
      if (root.recording) {
        Quickshell.execDetached(["omarchy-capture-screenrecording", "--stop-recording"])
      } else {
        Quickshell.execDetached(["omarchy-menu", "toggle", "trigger.capture.screenrecord"])
      }
    } else if (key === "vpn") {
      // WireGuard via NetworkManager: `vpnName` is set by updateVpnState above.
      if (!root.vpnBusy && root.vpnName !== "") {
        root.vpnBusy = true
        vpnActionProc.command = ["nmcli", "connection", root.vpnConnected ? "down" : "up", root.vpnName]
        vpnActionProc.running = true
      }
      return
    }
    refreshSoonTimer.restart()
  }

  onActiveChanged: {
    if (!root.active) {
      root.panelOpen = false
      root.reveal = 0
      openTimer.stop()
      closeTimer.stop()
      pollTimer.stop()
    } else {
      refresh()
    }
  }

  function pickWallpaper() {
    Quickshell.execDetached([root.wallpaperScript, "pick"])
    refreshSoonTimer.restart()
  }

  function toggleWallpaper() {
    Quickshell.execDetached([root.wallpaperScript, "toggle"])
    refreshSoonTimer.restart()
  }

  onPanelOpenChanged: {
    pollTimer.stop()
    if (root.panelOpen) {
      refresh()
      root.refreshUpdates(false)
      pollTimer.restart()
    }
  }

  Timer {
    id: openTimer
    interval: 110
    repeat: false
    onTriggered: {
      if (windowHover.hovered || barHot.containsMouse) {
        root.panelOpen = true
        root.reveal = 1
      }
    }
  }

  Timer {
    id: closeTimer
    interval: 160
    repeat: false
    onTriggered: {
      if (!windowHover.hovered && !barHot.containsMouse && !cardHover.hovered) {
        root.panelOpen = false
        root.reveal = 0
      }
    }
  }

  Timer {
    id: pollTimer
    interval: 1500
    repeat: true
    running: false
    onTriggered: if (root.panelOpen) root.refresh()
  }

  Timer {
    id: refreshSoonTimer
    interval: 450
    repeat: false
    onTriggered: if (root.panelOpen) root.refresh()
  }

  Timer {
    id: updatesPollTimer
    interval: 300000
    repeat: true
    running: root.active
    triggeredOnStart: true
    onTriggered: root.refreshUpdates(true)
  }

  Process {
    id: updatesProc
    running: false
    command: ["python3", root.updatesScript]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.parseUpdates(text)
    }
    stderr: StdioCollector { waitForEnd: true }
  }

  FileView {
    id: stayAwakeDirWatcher
    path: root.stayAwakeDir
    watchChanges: true
    printErrors: false
    onFileChanged: if (root.panelOpen && !stayAwakeProc.running) stayAwakeProc.running = true
  }

  Process {
    id: stayAwakeProc
    running: false
    command: ["test", "-e", root.stayAwakePath]
    onExited: function(code) { root.stayAwake = code === 0 }
  }

  Process {
    id: wallpaperProc
    running: false
    command: ["sh", "-c", "pgrep -x mpvpaper >/dev/null"]
    stdout: StdioCollector { waitForEnd: true }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(code) { root.wallpaperActive = code === 0 }
  }

  FileView {
    id: quietFile
    path: root.quietPath
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: root.parseQuiet(text())
    onLoadFailed: function() { root.dnd = false }
    onFileChanged: reload()
  }

  Process {
    id: nightProc
    running: false
    command: ["hyprctl", "hyprsunset", "temperature"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.parseNight(text)
    }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(code) { if (code !== 0) root.nightLight = false }
  }

  Process {
    id: recProc
    running: false
    command: ["omarchy-capture-screenrecording-process"]
    stdout: StdioCollector { waitForEnd: true }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(code) { root.recording = code === 0 }
  }

  Process {
    id: vpnProc
    running: false
    command: ["nmcli", "-t", "-f", "NAME,TYPE,ACTIVE", "connection", "show"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.updateVpnState(text)
    }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(code) {
      if (code !== 0) root.updateVpnState("")
    }
  }

  Process {
    id: vpnActionProc
    running: false
    command: []
    stdout: StdioCollector { waitForEnd: true }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(code) {
      root.vpnBusy = false
      refreshSoonTimer.restart()
    }
  }

  // Invisible hover strip matching the interactive side-bar column.
  MouseArea {
    id: barHot
    x: 0
    y: 0
    width: root.hitWidth
    height: parent.height
    hoverEnabled: true
    acceptedButtons: Qt.NoButton
    onEntered: {
      closeTimer.stop()
      openTimer.restart()
    }
    onExited: root.scheduleClose()
  }

  component IconToggle: Item {
    id: btn

    property string glyph: ""
    property string tooltip: ""
    property bool checked: false
    property bool busy: false
    readonly property bool hot: hoverArea.containsMouse
    signal toggled()

    width: 36
    height: 34
    scale: hot ? 1.16 : 1.0
    opacity: busy ? 0.62 : 1.0
    transformOrigin: Item.Center

    Behavior on scale {
      NumberAnimation {
        duration: btn.hot ? 210 : 140
        easing.type: btn.hot ? Easing.OutBack : Easing.InOutCubic
        easing.overshoot: 1.35
      }
    }
    Behavior on opacity {
      NumberAnimation { duration: 120 }
    }

    Item {
      anchors.centerIn: parent
      width: 48
      height: 46
      visible: btn.checked && btn.opacity > 0
      opacity: btn.checked ? 1 : 0
      layer.enabled: visible
      layer.smooth: true
      layer.effect: MultiEffect {
        blurEnabled: true
        blur: 0.85
        blurMax: 20
      }
      Rectangle {
        anchors.fill: parent
        anchors.margins: 11
        radius: 13
        color: Util.alpha(root.accent, 0.34)
      }
      Behavior on opacity { NumberAnimation { duration: 180 } }
    }

    Rectangle {
      anchors.fill: parent
      radius: 8
      color: btn.checked
        ? Util.alpha(root.accent, 0.14)
        : (btn.hot ? Util.alpha(root.fg, 0.09) : "transparent")
      border.width: btn.checked ? 1 : 0
      border.color: Util.alpha(root.accent, 0.38)

      Behavior on color { ColorAnimation { duration: Style.duration(120) } }
    }

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: btn.glyph
      color: btn.checked
        ? root.accent
        : (btn.hot ? Util.alpha(root.fg, 0.78) : Util.alpha(root.fg, 0.34))
      font.family: root.fontFamily
      font.pixelSize: Style.font.title
      Behavior on color { ColorAnimation { duration: Style.duration(140) } }
    }

    MouseArea {
      id: hoverArea
      anchors.fill: parent
      hoverEnabled: true
      enabled: !btn.busy
      cursorShape: btn.busy ? Qt.ArrowCursor : Qt.PointingHandCursor
      onClicked: btn.toggled()
    }

    PanelToolTip {
      visible: btn.hot && btn.tooltip !== ""
      text: btn.tooltip
    }
  }

  component UpdateBadge: Item {
    id: badge
    readonly property bool hot: badgeMouse.containsMouse
    readonly property bool hasUpdates: root.updatesChecked && root.updatesCount > 0

    width: 36
    height: 34
    scale: hot ? 1.16 : 1.0
    transformOrigin: Item.Center

    Behavior on scale {
      NumberAnimation {
        duration: badge.hot ? 210 : 140
        easing.type: badge.hot ? Easing.OutBack : Easing.InOutCubic
        easing.overshoot: 1.35
      }
    }

    Item {
      anchors.centerIn: parent
      width: 48
      height: 46
      visible: badge.hasUpdates
      opacity: badge.hasUpdates ? 1 : 0
      layer.enabled: visible
      layer.smooth: true
      layer.effect: MultiEffect {
        blurEnabled: true
        blur: 0.85
        blurMax: 20
      }
      Rectangle {
        anchors.fill: parent
        anchors.margins: 11
        radius: 13
        color: Util.alpha(root.accent, 0.34)
      }
      Behavior on opacity { NumberAnimation { duration: 180 } }
    }

    Rectangle {
      anchors.centerIn: parent
      width: 26
      height: 26
      radius: 13
      color: badge.hasUpdates
        ? Util.alpha(root.accent, 0.16)
        : (badge.hot ? Util.alpha(root.fg, 0.08) : "transparent")
      border.width: 1.5
      border.color: badge.hasUpdates
        ? root.accent
        : (badge.hot ? Util.alpha(root.fg, 0.7) : Util.alpha(root.fg, 0.34))

      Behavior on color { ColorAnimation { duration: Style.duration(120) } }
      Behavior on border.color { ColorAnimation { duration: Style.duration(120) } }

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: root.updatesBadgeText
        color: badge.hasUpdates
          ? root.accent
          : (badge.hot ? Util.alpha(root.fg, 0.85) : Util.alpha(root.fg, 0.52))
        font.family: root.fontFamily
        font.pixelSize: root.updatesBadgeText.length > 2
          ? Style.font.caption : Style.font.bodySmall
        font.bold: badge.hasUpdates
      }
    }

    MouseArea {
      id: badgeMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: {
        root.refreshUpdates(true)
        Quickshell.execDetached(["omarchy-shell", "shell", "toggle", "nik.updates"])
      }
    }
  }

  // The card shares the bar's left edge so the two flat-black shapes read as
  // one surface, with concave cove fillets (below) joining its top/bottom
  // edges into the bar. Its width grows from the 10px bar column to reveal
  // the icon column on the right, then collapses.
  Rectangle {
    id: card

    x: 0
    anchors.verticalCenter: parent.verticalCenter
    anchors.verticalCenterOffset: root.cardCenterOffset
    width: root.hitWidth + root.panelWidth * root.reveal
    height: (iconColumn.implicitHeight + 16)
      * (0.88 + 0.12 * Math.min(1.08, Math.max(0, root.reveal)))
    radius: root.cornerRadius
    color: root.bgColor
    opacity: root.reveal > 0.001 ? 1 : 0
    visible: root.panelOpen || root.reveal > 0.001
    clip: true

    HoverHandler {
      id: cardHover
    }

    Column {
      id: iconColumn
      anchors.right: parent.right
      anchors.rightMargin: 9
      anchors.verticalCenter: parent.verticalCenter
      spacing: 4
      opacity: Math.max(0, Math.min(1, root.reveal * 1.3 - 0.12))
      scale: 0.93 + 0.07 * Math.min(1.08, root.reveal)
      transformOrigin: Item.Center

      IconToggle {
        glyph: ""
        checked: root.stayAwake
        onToggled: root.toggleKey("stayAwake")
      }
      IconToggle {
        glyph: "󰂛"
        checked: root.dnd
        onToggled: root.toggleKey("dnd")
      }
      IconToggle {
        glyph: "󰔎"
        checked: root.nightLight
        onToggled: root.toggleKey("nightLight")
      }
      IconToggle {
        glyph: "󰻂"
        checked: root.recording
        onToggled: root.toggleKey("recording")
      }
      IconToggle {
        glyph: "󰦝"
        checked: root.vpnConnected
        busy: root.vpnBusy
        onToggled: root.toggleKey("vpn")
      }

      Item {
        width: 36
        height: 6
        Rectangle {
          anchors.centerIn: parent
          width: 22
          height: 1
          color: Util.alpha(root.fg, 0.14)
        }
      }

      UpdateBadge {}

      Item {
        width: 36
        height: 6
        Rectangle {
          anchors.centerIn: parent
          width: 22
          height: 1
          color: Util.alpha(root.fg, 0.14)
        }
      }

      IconToggle {
        glyph: "󰉋"
        tooltip: "Pick wallpaper video"
        onToggled: root.pickWallpaper()
      }
      IconToggle {
        glyph: "󰕧"
        tooltip: root.wallpaperActive ? "Turn off animated wallpaper" : "Turn on animated wallpaper"
        checked: root.wallpaperActive
        onToggled: root.toggleWallpaper()
      }
      Item {
        width: 36
        height: 6
        Rectangle {
          anchors.centerIn: parent
          width: 22
          height: 1
          color: Util.alpha(root.fg, 0.14)
        }
      }

      IconToggle {
        glyph: "\uf013"
        onToggled: {
          root.panelOpen = false
          root.reveal = 0
          Quickshell.execDetached(["omarchy-shell", "omasettings", "toggle"])
        }
      }
    }
  }

  // Concave cove fillets where the popout's top/bottom edges meet the side
  // bar, matching the flare used by the dock's pop-out panels. They track the
  // card's vertical growth and clip horizontally as the card unfolds.
  Canvas {
    id: topFillet
    x: root.hitWidth
    y: card.y - root.cornerRadius
    width: Math.max(0, Math.min(root.cornerRadius + 1,
      root.panelWidth * Math.max(0, root.reveal)))
    height: root.cornerRadius + 2
    visible: root.reveal > 0.001
    onWidthChanged: requestPaint()
    onPaint: {
      var ctx = getContext("2d")
      var R = root.cornerRadius
      ctx.clearRect(0, 0, width, height)
      if (width <= 0) return
      ctx.fillStyle = root.bgColor
      ctx.beginPath()
      ctx.moveTo(0, 0)
      ctx.lineTo(0, R + 2)
      ctx.lineTo(R, R + 2)
      ctx.lineTo(R, R)
      ctx.arc(R, 0, R, Math.PI / 2, Math.PI, false)
      ctx.closePath()
      ctx.fill()
    }
  }

  Canvas {
    id: bottomFillet
    x: root.hitWidth
    y: card.y + card.height - 2
    width: Math.max(0, Math.min(root.cornerRadius + 1,
      root.panelWidth * Math.max(0, root.reveal)))
    height: root.cornerRadius + 2
    visible: root.reveal > 0.001
    onWidthChanged: requestPaint()
    onPaint: {
      var ctx = getContext("2d")
      var R = root.cornerRadius
      ctx.clearRect(0, 0, width, height)
      if (width <= 0) return
      ctx.fillStyle = root.bgColor
      ctx.beginPath()
      ctx.moveTo(0, 0)
      ctx.lineTo(0, R + 2)
      ctx.arc(R, R + 2, R, Math.PI, Math.PI * 1.5, false)
      ctx.lineTo(R, 0)
      ctx.closePath()
      ctx.fill()
    }
  }
}
