import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.UPower
import QtQuick.Effects
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "."
import "worldtime"
import "BatteryModel.js" as BModel

// The Dynamic Island surface. It is a transparent full-width top layer whose
// input region is masked to the island itself, so everything outside the pill
// stays clickable. The pill morphs between three states:
//   base   — compact clock pill
//   chips  — hover-expanded strip with live widgets from the bar registry
//   panel  — an inline plugin panel (calendar, system, audio, ...)
PanelWindow {
  id: win

  property bool opened: true
  property var islandConfig: ({})
  property var layoutEntries: ({})
  property var registry: null
  property var shellFacade: null
  property string pluginVersion: ""
  readonly property bool mediaIsPlaying: mediaController ? mediaController.isPlaying === true : false
  readonly property bool mediaHasMedia: mediaController ? mediaController.hasMedia === true : false
  readonly property string mediaTrackTitle: mediaController ? String(mediaController.title || "") : ""
  readonly property string mediaTrackArtist: mediaController ? String(mediaController.artist || "") : ""
  readonly property string mediaTrackIdentity: mediaController ? String(mediaController.identity || "") : ""

  readonly property string home: Quickshell.env("HOME")
  property int fullscreenEpoch: 0
  // A real fullscreen window (mode bit 2, not merely maximized) on the focused
  // output, including a fullscreen window on the active special workspace.
  readonly property bool fullscreenActive: {
    var revision = win.fullscreenEpoch
    var monitor = Hyprland.focusedMonitor
    if (!monitor) return false
    var special = monitor.lastIpcObject ? monitor.lastIpcObject.specialWorkspace : null
    var specialName = special && special.name ? String(special.name) : ""
    var all = Hyprland.toplevels ? Hyprland.toplevels.values : []
    if (specialName) {
      for (var t = 0; t < all.length; t++) {
        var toplevel = all[t]
        if (!toplevel || !toplevel.workspace || toplevel.workspace.name !== specialName) continue
        var topIpc = toplevel.lastIpcObject || {}
        if ((Number(topIpc.fullscreen) & 2) !== 0) return true
      }
      return false
    }
    var workspace = monitor.activeWorkspace
    if (!workspace || !workspace.hasFullscreen) return false
    var windows = workspace.toplevels ? workspace.toplevels.values : []
    for (var i = 0; i < windows.length; i++) {
      var ipc = windows[i].lastIpcObject || {}
      if ((Number(ipc.fullscreen) & 2) !== 0) return true
    }
    return false
  }
  readonly property bool surfaceFaded: fullscreenActive && mode !== "osd" && !osdActive
  // Omarchy workspace layout mode: tiling (dwindle) or scrolling docks the pill
  // flush to the top edge with the shelf + portal side bars; a floating
  // workspace keeps the pill floating below the edge.
  // Empty until the first workspace-layout probe returns; treated as floating
  // so portal side bars cannot map before the island surface exists.
  property string workspaceMode: ""
  readonly property bool floatingWorkspace: win.workspaceMode === "floating"
  readonly property bool tilingMode: win.workspaceMode !== "" && !win.floatingWorkspace
  readonly property int pillTop: win.tilingMode ? 0 : win.topOffset
  // Omarchy's Quake console (special:qconsole) is where the OpenCode agent
  // drops down. Its tab strip sits behind the centered pill, so while the
  // console is down the collapsed pill slides into the left margin and returns
  // to center once the shade closes.
  property bool opencodeConsoleOpen: false
  readonly property int collapsedPillDockX: 24
  property real opencodePillShift: (win.opencodeConsoleOpen && win.mode === "base")
    ? -Math.max(0, Math.round((win.width - win.animatedSurfaceWidth) / 2) - win.collapsedPillDockX)
    : 0
  Behavior on opencodePillShift {
    NumberAnimation { duration: Style.duration(260); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
  }
  // While docked (and until the slide back to center finishes) the pill should
  // not react to pointer movement, so passing over it does not expand it over
  // the OpenCode tabs. Hover returns only once it is centred again.
  readonly property bool pillHoverBlocked: win.mode === "base"
    && (win.opencodeConsoleOpen || Math.abs(win.opencodePillShift) > 0.5)
  function syncOpencodeConsoleOpen() {
    var monitor = Hyprland.focusedMonitor
    var special = monitor && monitor.lastIpcObject ? monitor.lastIpcObject.specialWorkspace : null
    var name = special && special.name ? String(special.name) : ""
    win.opencodeConsoleOpen = name === "special:qconsole"
  }
  function noteOpencodeConsoleEvent(data) {
    var raw = String(data || "")
    var comma = raw.lastIndexOf(",")
    var workspaceName = comma >= 0 ? raw.slice(0, comma) : raw
    win.opencodeConsoleOpen = workspaceName === "special:qconsole"
  }
  // Small top shelf reserved for tiled windows in tiling mode. The reserved
  // zone is painted as a full-width strip with concave curves flowing into the
  // pill (or open panel) beneath it.
  readonly property int zoneStripHeight: 10
  // Tiled apps butt against the thin top strip; the pill (and its fillets)
  // overlap the tiled window below it.
  readonly property int zoneReservedHeight: zoneStripHeight
  readonly property int zoneFilletRadius: 10
  readonly property int zoneShapeHeight: zoneStripHeight + zoneFilletRadius + 2
  readonly property bool reserveTopZone: win.opened && win.tilingMode && !win.fullscreenActive
  // The expanded pill is two rows: clock/date + notification toggles on the
  // first row, panel-opening chips + settings cog on the second. Docked pills
  // trim a little vertical padding so they cover less of a tiled window.
  readonly property int expandedRowHeight: 34
  readonly property int expandedRowGap: win.tilingMode ? 2 : 4
  readonly property int expandedVerticalPad: win.tilingMode ? 2 : 3
  readonly property int expandedTopPad: win.expandedVerticalPad
  readonly property int expandedRow2Y: win.expandedTopPad + win.expandedRowHeight + win.expandedRowGap
  readonly property int expandedTopHeight: win.expandedTopPad + win.expandedRowHeight
    + win.expandedRowGap + win.expandedRowHeight + win.expandedVerticalPad
  readonly property int basePillHeight: win.tilingMode ? 34 : 36
  readonly property bool showTilingAutoHide: !!(islandConfig && islandConfig.tilingAutoHide === true)
  readonly property bool showSidebarToggles: !!(islandConfig && islandConfig.sidebarToggles === true)
  readonly property bool showGlitchEffects: !(islandConfig && islandConfig.glitchEffects === false)
  readonly property bool showVpnWarning: !(islandConfig && islandConfig.vpnWarning === false)
  readonly property string rightUpperChoice: {
    var v = islandConfig && islandConfig.rightUpper ? String(islandConfig.rightUpper) : "fastfetch"
    return ["disabled", "fastfetch", "led", "git"].indexOf(v) >= 0 ? v : "fastfetch"
  }
  readonly property string rightLowerChoice: {
    var v = islandConfig && islandConfig.rightLower ? String(islandConfig.rightLower) : "led"
    return ["disabled", "fastfetch", "led", "git"].indexOf(v) >= 0 ? v : "led"
  }
  readonly property bool showSystemIndicators: !win.showSidebarToggles
  onShowSystemIndicatorsChanged: if (!win.showSystemIndicators) win.indicatorHoverKey = ""
  property bool pillRevealed: false
  readonly property bool autoHideActive: win.showTilingAutoHide && win.tilingMode
    && !win.fullscreenActive && win.opened
  readonly property bool pillTucked: win.autoHideActive && !win.pillRevealed
    && win.mode !== "panel" && win.mode !== "notify" && !win.osdActive

  function parseWorkspaceMode(raw) {
    var m = String(raw || "").trim().toLowerCase()
    if (m !== "floating" && m !== "dwindle" && m !== "scrolling" && m !== "master") m = "dwindle"
    win.workspaceMode = m
  }
  readonly property color fg: Commons.Color.popups.text
  readonly property color mutedFg: Util.alpha(Commons.Color.popups.text, 0.55)
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: Commons.Color.urgent
  // One flat chrome colour everywhere: pill, expanded panels, OSD,
  // notifications, tooltip, top shelf and the portal/dock surfaces all match.
  readonly property color surfaceBg: "#000000"
  readonly property color pillBg: "#000000"
  readonly property bool panelOpen: win.mode === "panel"
  readonly property color surfaceFill: win.panelOpen ? win.surfaceBg : win.pillBg
  readonly property color surfaceBorder: Util.alpha(Commons.Color.popups.border, 0.26)
  readonly property bool showBorder: !(islandConfig && islandConfig.border === false)
  readonly property bool showShadow: !(islandConfig && islandConfig.shadow === false)
  readonly property bool showDividers: !(islandConfig && islandConfig.dividers === false)
  readonly property string islandFontFamily: {
    var chosen = islandConfig && islandConfig.fontFamily ? String(islandConfig.fontFamily) : ""
    return chosen !== "" ? chosen : Style.font.family
  }
  property var saveOption: null
  property bool keyboardFocusRequested: false
  property bool sshActive: false
  property var sshSessions: []
  property bool sshHovered: false
  property bool tooltipIsSsh: false
  property bool tooltipIsMedia: false
  property bool tooltipIsBattery: false
  property bool tooltipIsIndicator: false
  property bool batteryHovered: false
  property string indicatorHoverKey: ""
  readonly property bool showMedia: !(islandConfig && islandConfig.media === false)
  readonly property bool showClockSeconds: !!(islandConfig && islandConfig.clockSeconds === true)
  readonly property string mediaChipId: "omarchy.media"
  readonly property string worldTimeWidgetId: "omarchy.elsewhen"
  readonly property int cogWidth: 30

  readonly property int topOffset: {
    var n = Number(islandConfig ? islandConfig.topOffset : 4)
    return isFinite(n) ? Math.max(0, Math.round(n)) : 4
  }
  readonly property int chipBarSize: 34
  readonly property int headerHeight: 20

  readonly property var inlineMap: islandConfig && islandConfig.inline ? islandConfig.inline : ({})
  readonly property string weatherWidgetId: {
    var map = inlineMap || ({})
    for (var id in map) if (String(map[id]) === "weather") return Util.canonicalWidgetId(String(id))
    return Util.canonicalWidgetId("io.github.gedankenn.omaweather")
  }
  // Storm-alert settings normally belong to the weather-radar bar widget; if
  // that widget is not on the bar layout (e.g. a machine using nik.weather),
  // reuse nik.weather's matching alert settings instead.
  readonly property string radarSettingsWidgetId: {
    var entries = layoutEntries || ({})
    if (entries["eduardodallecort.weather-radar"]) return "eduardodallecort.weather-radar"
    if (entries["nik.weather"]) return "nik.weather"
    return "eduardodallecort.weather-radar"
  }

  // Active-only status widgets shown beside the clock in the base pill.
  readonly property var statusIds: {
    var configured = islandConfig && Array.isArray(islandConfig.indicators) ? islandConfig.indicators : []
    var w = registry && registry.widgets ? registry.widgets : ({})
    var out = []
    for (var i = 0; i < configured.length; i++) {
      var id = Util.canonicalWidgetId(String(configured[i] || ""))
      if (!id || out.indexOf(id) !== -1) continue
      var entry = w[id]
      if (!entry || !entry.component) continue
      out.push(id)
    }
    return out
  }

  // Registered widgets from shell.json's bar layout, filtered to those that
  // actually have a compiled component.
  readonly property var chipIds: {
    var configured = islandConfig && Array.isArray(islandConfig.chips) ? islandConfig.chips : []
    var w = registry && registry.widgets ? registry.widgets : ({})
    var out = []
    for (var i = 0; i < configured.length; i++) {
      var id = Util.canonicalWidgetId(String(configured[i] || ""))
      if (!id || id === win.mediaChipId || out.indexOf(id) !== -1) continue
      var entry = w[id]
      if (!entry || !entry.component) continue
      out.push(id)
    }
    return out
  }

  // ---- clock -------------------------------------------------------------
  readonly property string clockWidgetId: {
    var wanted = Util.canonicalWidgetId(String(islandConfig && islandConfig.clockWidget ? islandConfig.clockWidget : "nik.calendar"))
    if (layoutEntries && layoutEntries[wanted]) return wanted
    if (layoutEntries && layoutEntries[Util.canonicalWidgetId("omarchy.clock")])
      return Util.canonicalWidgetId("omarchy.clock")
    return wanted
  }
  readonly property var clockSettings: layoutEntries && layoutEntries[clockWidgetId] ? layoutEntries[clockWidgetId] : ({})
  readonly property string clockFormat: clockSettings.format ? String(clockSettings.format) : "ddd do, HH:mm"
  readonly property bool clock12h: clockFormat.indexOf("h") !== -1 || clockFormat.indexOf("AP") !== -1 || clockFormat.indexOf("ap") !== -1
  readonly property int weekStart: {
    var raw = clockSettings.weekStartDay
    if (raw === undefined || raw === null) return 1
    if (typeof raw === "number") return ((Math.round(raw) % 7) + 7) % 7
    var s = String(raw).toLowerCase()
    var names = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
    for (var i = 0; i < names.length; i++) if (s.indexOf(names[i]) === 0) return i
    var n = parseInt(s, 10)
    return isFinite(n) ? ((n % 7) + 7) % 7 : 1
  }
  property date now: new Date()
  readonly property string baseTimeText: formatClock(now, clockFormat)
  readonly property string compactTimeMain: Qt.formatDateTime(now,
    (clock12h ? "h:mm" : "HH:mm") + (win.showClockSeconds ? ":" : ""))
  readonly property string compactTimeSeconds: win.showClockSeconds
    ? Qt.formatDateTime(now, "ss") : ""
  readonly property string compactTimeText: compactTimeMain + compactTimeSeconds
  readonly property string expandedDateText: Qt.formatDateTime(now, "ddd d MMM")

  function pad2(v) { return (v < 10 ? "0" : "") + v }
  function ordinalDay(day) {
    var n = Number(day)
    var lastTwo = n % 100
    if (lastTwo >= 11 && lastTwo <= 13) return n + "th"
    switch (n % 10) {
      case 1: return n + "st"
      case 2: return n + "nd"
      case 3: return n + "rd"
      default: return n + "th"
    }
  }
  function isoWeek(year, month, day) {
    var date = new Date(Date.UTC(year, month, day))
    var weekday = date.getUTCDay() || 7
    date.setUTCDate(date.getUTCDate() + 4 - weekday)
    var yearStart = new Date(Date.UTC(date.getUTCFullYear(), 0, 1))
    return Math.ceil(((date.getTime() - yearStart.getTime()) / 86400000 + 1) / 7)
  }
  function formatClock(date, fmt) {
    var format = String(fmt)
      .replace(/ww/g, pad2(isoWeek(date.getFullYear(), date.getMonth(), date.getDate())))
      .replace(/do/g, "'" + ordinalDay(date.getDate()) + "'")
    return Qt.formatDateTime(date, format)
  }

  Timer {
    interval: 1000
    repeat: true
    running: win.visible
    onTriggered: win.now = new Date()
  }

  Process {
    id: workspaceModeProc
    command: ["omarchy-hyprland-workspace-layout-current"]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: win.parseWorkspaceMode(text)
    }
    stderr: StdioCollector { waitForEnd: true }
  }

  Timer {
    id: workspaceModeRefresh
    interval: 60
    repeat: false
    onTriggered: if (!workspaceModeProc.running) workspaceModeProc.running = true
  }

  // Fallback poll catches saved workspace-layout changes that emit no Hyprland
  // event (empty workspaces switching mode through the layout script).
  Timer {
    interval: 1000
    repeat: true
    running: true
    onTriggered: {
      workspaceModeRefresh.restart()
      win.syncOpencodeConsoleOpen()
    }
  }

  Component.onCompleted: {
    win.animatedSurfaceWidth = win.targetWidth
    win.animatedSurfaceHeight = win.targetHeight
    win._lastTargetWidth = win.targetWidth
    win._lastTargetHeight = win.targetHeight
    win._lastMode = win.mode
    win._pillSurfaceReady = true
    win.syncOpencodeConsoleOpen()
    workspaceModeRefresh.restart()
    win.pullNotifications()
    win.refreshReminders()
    win.maybeShowNotify()
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      if (name === "fullscreen" || name === "activewindowv2" || name === "activewindow"
          || name === "moveworkspacev2" || name === "workspace" || name === "workspacev2"
          || name === "focusedmon" || name === "focusedmonv2"
          || name === "openwindow" || name === "closewindow" || name === "movewindow"
          || name === "movewindowv2" || name === "changefloatingmode") {
        Hyprland.refreshToplevels()
        Hyprland.refreshWorkspaces()
        win.fullscreenEpoch++
        workspaceModeRefresh.restart()
      } else if (name === "activespecial" || name === "activespecialv2") {
        win.noteOpencodeConsoleEvent(event.data)
        Hyprland.refreshMonitors()
        win.fullscreenEpoch++
        workspaceModeRefresh.restart()
      }
    }
  }

  // ---- state -------------------------------------------------------------
  property string mode: "base" // base | chips | panel | osd
  property real animatedSurfaceWidth: win.targetWidth
  property real animatedSurfaceHeight: win.targetHeight
  property string _lastMode: "base"
  property string _pillSizeMotion: "normal"
  property bool _pillSizeSyncScheduled: false
  property bool _pillSurfaceReady: false
  property real _lastTargetWidth: -1
  property real _lastTargetHeight: -1
  property string panelKey: ""
  property bool mediaPinned: false
  property var opencodeStatus: ({})
  property bool opencodeFirstRunStarted: false
  property bool opencodeAlertVisible: false
  property bool opencodeHovered: false
  readonly property bool mediaPanelActive: win.mode === "panel" && win.panelKey === "media"
  onMediaPanelActiveChanged: if (!win.mediaPanelActive) win.mediaPinned = false
  property bool osdActive: false
  property string osdKind: "volume"
  property real osdValue: 0
  property bool osdMuted: false
  property string osdReturnMode: "base"
  property bool pointerInside: false
  property bool suppressHover: false
  property var openChipIds: ({})
  property string tooltipText: ""
  property bool tooltipIsChip: false
  property real tooltipCenterX: 0
  property var lastPopoutCard: null
  property string hoverChipId: ""
  property bool clockHovered: false
  property bool dateHovered: false
  property bool titleHovered: false
  property bool aboutActive: false
  property bool pillMoved: false
  property bool cogHovered: false
  property bool paletteHovered: false
  property bool timerHovered: false
  property double expandedAt: 0
  property var activeStatusIds: ({})
  readonly property bool anyStatusActive: Object.keys(activeStatusIds).length > 0
  // Active indicators stay visible in the minimized pill even when
  // sidebarToggles moves the expanded toggle strip to the left popout.
  readonly property bool anySystemIndicatorActive:
    systemIndicators.stayAwake || systemIndicators.dnd
    || systemIndicators.nightLight || systemIndicators.recording
    || (win.showVpnWarning && !systemIndicators.vpnConnected)

  // ---- pill notifications -------------------------------------------------
  // Snapshots pushed by the nik.notifications service (newest first), plus
  // its DND/history state for the inline history panel.
  property var notifyLive: []
  property bool notifyDnd: false
  property int notifyHistoryRevision: 0
  property int notifyHistoryCount: 0
  property bool notifyHistoryHovered: false
  property bool notificationsHovered: false
  readonly property bool notifyHasCurrent: win.notifyLive.length > 0
  readonly property var notifyCurrent: win.notifyHasCurrent ? win.notifyLive[0] : ({})
  readonly property int notifyLiveCount: win.notifyLive.length
  readonly property int notifyBehind: Math.max(0, win.notifyLive.length - 1)
  readonly property color notifyAccent: win.notifyHasCurrent && win.notifyCurrent.urgency === 2
    ? win.urgent : win.accent

  // ---- pending reminders --------------------------------------------------
  property var reminders: []
  property bool remindersLoaded: false
  property bool remindersHovered: false
  readonly property int reminderCount: reminders ? reminders.length : 0
  readonly property bool remindersActive: reminderCount > 0
  function updateReminders(raw) {
    var list = []
    try {
      var data = JSON.parse(String(raw || ""))
      if (data && Array.isArray(data.reminders)) {
        list = data.reminders.slice()
        list.sort(function(a, b) {
          return Number(a && a.at ? a.at : 0) - Number(b && b.at ? b.at : 0)
        })
      }
    } catch (e) {
      list = []
    }
    win.reminders = list
    win.remindersLoaded = true
  }
  function refreshReminders() {
    if (!remindersProc.running) remindersProc.running = true
  }
  Process {
    id: remindersProc
    running: false
    command: ["omarchy-reminder", "show", "--json"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: win.updateReminders(text)
    }
    stderr: StdioCollector { waitForEnd: true }
  }
  Timer {
    id: remindersPollTimer
    interval: 2000
    repeat: true
    running: win.opened
    onTriggered: win.refreshReminders()
  }
  Timer {
    id: remindersRefreshSoon
    interval: 220
    repeat: false
    onTriggered: win.refreshReminders()
  }

  // ---- active-only battery status beside the clock ------------------------
  readonly property var batteryDevice: UPower.displayDevice
  readonly property bool batteryPresent: !!(batteryDevice && batteryDevice.isPresent)
  readonly property real batteryPercent: {
    if (!batteryPresent) return 100
    var v = Number(batteryDevice.percentage) * 100
    return isFinite(v) ? v : 100
  }
  readonly property bool batteryOnBattery: UPower.onBattery === true
  readonly property bool batteryCharging: {
    if (!batteryPresent) return false
    if (!batteryOnBattery) return true
    var st = batteryDevice.state
    return st === UPowerDeviceState.Charging
      || st === UPowerDeviceState.FullyCharged
      || st === UPowerDeviceState.PendingCharge
  }
  readonly property bool batteryLow: batteryPresent && batteryPercent < 20 && !batteryCharging
  // The clock-side battery icon is only for a low battery running unplugged;
  // charging while plugged in needs no icon.
  readonly property bool batteryVisible: batteryLow
  readonly property string batteryStatusGlyph: {
    if (!batteryPresent) return ""
    return BModel.batteryIcon(batteryDevice, batteryOnBattery, upowerStates())
  }
  function upowerStates() {
    return {
      Charging: UPowerDeviceState.Charging,
      Discharging: UPowerDeviceState.Discharging,
      FullyCharged: UPowerDeviceState.FullyCharged,
      PendingCharge: UPowerDeviceState.PendingCharge
    }
  }

  readonly property bool anyExternalOpen: {
    var keys = Object.keys(openChipIds)
    return keys.length > 0
  }
  readonly property string osdGlyph: {
    if (win.osdKind === "brightness") return "󰃠"
    if (win.osdMuted || win.osdValue <= 0) return "󰝟"
    if (win.osdValue < 34) return "󰕿"
    if (win.osdValue < 67) return "󰖀"
    return "󰕾"
  }
  readonly property string panelTitle: {
    if (panelKey === "calendar") return "CALENDAR"
    if (panelKey === "system") return "SYSTEM"
    if (panelKey === "audio") return "AUDIO"
    if (panelKey === "weather") return "WEATHER"
    if (panelKey === "palette") return "PALETTE"
    if (panelKey === "settings") return "OPTIONS"
    if (panelKey === "battery") return "BATTERY"
    if (panelKey === "network") return "NETWORK"
    if (panelKey === "media") return "MEDIA"
    if (panelKey === "notifications") return "NOTIFICATIONS"
    if (panelKey === "bluetooth") return "BLUETOOTH"
    if (panelKey === "worldtime") return "WORLD TIME"
    if (panelKey === "reminders") return "REMINDERS"
    if (panelKey === "timer") return "TIMER"
    if (panelKey === "opencode") return "OPENCODE · BIG PICKLE"
    return panelKey.toUpperCase()
  }

  onOpenedChanged: {
    if (!opened) {
      collapseTimer.stop()
      closeExternalPanels()
      mediaPinned = false
      panelKey = ""
      mode = "base"
      tooltipText = ""
      tooltipIsChip = false
      tooltipIsSsh = false
      tooltipIsMedia = false
      tooltipIsBattery = false
      tooltipIsIndicator = false
        hoverChipId = ""
      clockHovered = false
      dateHovered = false
      titleHovered = false
      aboutActive = false
      batteryHovered = false
      indicatorHoverKey = ""
      sshHovered = false
      cogHovered = false
      paletteHovered = false
      timerHovered = false
      remindersHovered = false
      notificationsHovered = false
      notifyHistoryHovered = false
      pointerInside = false
      keyboardFocusRequested = false
      osdTimer.stop()
      osdActive = false
    } else {
      pullNotifications()
      win.refreshReminders()
      Qt.callLater(win.maybeShowNotify)
    }
  }

  // ---- incoming SSH alert -------------------------------------------------
  readonly property string sshScript: win.home + "/.config/omarchy/plugins/nik.ssh/bin/ssh-sessions.sh"
  readonly property string sshLabel: sshSessions.length > 1
    ? "SSH ×" + sshSessions.length
    : "SSH"

  function updateSshSessions(raw) {
    var list = []
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length && list.length < 32; i++) {
      var line = lines[i]
      if (!line) continue
      var tab = line.indexOf("\t")
      var peer = tab >= 0 ? line.slice(0, tab) : line
      var host = tab >= 0 ? line.slice(tab + 1) : peer
      if (!peer) continue
      list.push({ peer: peer, host: host || peer })
    }
    win.sshSessions = list
    win.sshActive = list.length > 0
  }

  function sshTooltipText() {
    var list = win.sshSessions
    if (!list || list.length === 0) return ""
    var lines = ["INCOMING SSH · " + (list.length === 1 ? "1 SESSION" : list.length + " SESSIONS")]
    var shown = Math.min(list.length, 6)
    for (var i = 0; i < shown; i++) {
      var host = String(list[i].host || list[i].peer || "")
      var peer = String(list[i].peer || host)
      lines.push(peer !== host ? host + "  (" + peer + ")" : host)
    }
    if (list.length > shown) lines.push("+" + (list.length - shown) + " more")
    return lines.join("\n")
  }

  Process {
    id: sshProc
    running: false
    // Optional companion plugin: skip quietly when nik.ssh is not installed.
    command: ["sh", "-c", "f=\"$1\"; [ -f \"$f\" ] && exec \"$f\" || true", "sh", win.sshScript]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: win.updateSshSessions(text)
    }
    stderr: StdioCollector { waitForEnd: true }
  }

  Timer {
    id: sshTimer
    interval: 2000
    repeat: true
    running: win.opened
    triggeredOnStart: true
    onTriggered: if (!sshProc.running) sshProc.running = true
  }

  // ---- media (MPRIS + cava) ---------------------------------------------
  MediaController {
    id: mediaController
    active: win.opened && (win.mode !== "panel" || win.panelKey === "media")
    cavaEnabled: win.showMedia
    cavaBarCount: 5
  }

  function mediaTooltipText() {
    if (!mediaController.hasMedia) return "NOW PLAYING"
    var lines = [mediaController.isPlaying ? "NOW PLAYING" : "PAUSED"]
    var title = String(mediaController.title || "").trim()
    var artist = String(mediaController.artist || "").trim()
    var album = String(mediaController.album || "").trim()
    if (title !== "" || artist !== "") {
      lines.push(title !== "" && artist !== "" ? title + " — " + artist
        : (title !== "" ? title : artist))
    }
    if (album !== "") lines.push(album)
    return lines.join("\n")
  }

  // ---- Omarchy system indicators (stay awake, DND, night light, recording)
  SystemIndicators {
    id: systemIndicators
    // Keep polling in the minimized pill even with sidebarToggles on, so
    // active glyphs (stay awake, DND, night light, recording) stay current.
    active: win.opened && (win.mode === "base"
      || (win.showSystemIndicators && win.mode === "chips"))
  }

  // ---- host for live widgets --------------------------------------------
  IslandHost {
    id: chipHost
    owner: win
    shell: win.shellFacade
  }

  Component {
    id: calendarComponent
    CalendarView {
      weekStart: win.weekStart
      hour12: win.clock12h
      todayDate: win.now
      fontFamily: win.islandFontFamily
      showDividers: win.showDividers
      onCloseRequested: win.backToChips()
    }
  }
  Component {
    id: systemComponent
    SystemView {
      active: win.mode === "panel" && win.panelKey === "system"
      settings: win.widgetSettingsFor("nik.cpu")
      fontFamily: win.islandFontFamily
      showDividers: win.showDividers
    }
  }
  Component {
    id: weatherComponent
    WeatherView {
      active: win.mode === "panel" && win.panelKey === "weather"
      surfaceWidth: win.animatedSurfaceWidth
      settings: win.widgetSettingsFor(win.weatherWidgetId)
      radarSettings: win.widgetSettingsFor(win.radarSettingsWidgetId)
      radarWidgetId: win.radarSettingsWidgetId
      bar: chipHost
      fontFamily: win.islandFontFamily
      showDividers: win.showDividers
    }
  }
  Component {
    id: audioComponent
    AudioView {
      fontFamily: win.islandFontFamily
    }
  }
  Component {
    id: batteryComponent
    BatteryView {
      active: win.mode === "panel" && win.panelKey === "battery"
      fontFamily: win.islandFontFamily
    }
  }
  Component {
    id: networkComponent
    NetworkView {
      active: win.mode === "panel" && win.panelKey === "network"
      latencySettings: win.widgetSettingsFor("nik.connectivity")
      fontFamily: win.islandFontFamily
      onKeyboardRequested: function(needed) { win.keyboardFocusRequested = needed }
    }
  }
  Component {
    id: mediaComponent
    MediaView {
      active: win.mode === "panel" && win.panelKey === "media"
      controller: mediaController
      fontFamily: win.islandFontFamily
      showDividers: win.showDividers
      pinned: win.mediaPinned
      glitchEffects: win.showGlitchEffects
      onPinToggled: win.toggleMediaPin()
    }
  }
  Component {
    id: worldtimeComponent
    WorldTimeView {
      active: win.mode === "panel" && win.panelKey === "worldtime"
      fontFamily: win.islandFontFamily
      bar: chipHost
      settings: win.widgetSettingsFor(win.worldTimeWidgetId)
      onCloseRequested: win.backToChips()
      onKeyboardRequested: function(needed) { win.keyboardFocusRequested = needed }
    }
  }
  Component {
    id: bluetoothComponent
    BluetoothView {
      active: win.mode === "panel" && win.panelKey === "bluetooth"
      fontFamily: win.islandFontFamily
    }
  }
  Component {
    id: notificationsComponent
    NotificationsView {
      active: win.mode === "panel" && win.panelKey === "notifications"
      fontFamily: win.islandFontFamily
      liveRows: win.notifyLive
      dnd: win.notifyDnd
      historyRevision: win.notifyHistoryRevision
    }
  }
  Component {
    id: settingsComponent
    SettingsView {
      borderOn: win.showBorder
      shadowOn: win.showShadow
      dividersOn: win.showDividers
      fontFamily: win.islandFontFamily
      selectedFont: islandConfig && islandConfig.fontFamily ? String(islandConfig.fontFamily) : ""
      pluginVersion: win.pluginVersion
      mediaOn: win.showMedia
      clockSecondsOn: win.showClockSeconds
      tilingAutoHideOn: win.showTilingAutoHide
      bottomDockLockedOn: !!(islandConfig && islandConfig.bottomDockLocked === true)
      dockStocksOn: !(islandConfig && islandConfig.dockStocks === false)
      dockSysOn: !(islandConfig && islandConfig.dockSys === false)
      dockMediaOn: !(islandConfig && islandConfig.dockMedia === false)
      dockWeatherOn: !(islandConfig && islandConfig.dockWeather === false)
      dockDustOn: !(islandConfig && islandConfig.dockDust === false)
      dockCavaOn: !(islandConfig && islandConfig.dockCava === false)
      dockAutoCycleOn: !!(islandConfig && islandConfig.dockAutoCycle === true)
      sidebarTogglesOn: win.showSidebarToggles
      glitchEffectsOn: win.showGlitchEffects
      vpnWarningOn: win.showVpnWarning
      rightUpperPanel: win.rightUpperChoice
      rightLowerPanel: win.rightLowerChoice
      teletypeEnabledOn: !(islandConfig && islandConfig.teletypeEnabled === false)
      teletypeNotificationsOn: !(islandConfig && islandConfig.teletypeNotifications === false)
      teletypeGreetingsOn: !(islandConfig && islandConfig.teletypeGreetings === false)
      teletypeWeatherOn: !(islandConfig && islandConfig.teletypeWeather === false)
      teletypePowerOn: !(islandConfig && islandConfig.teletypePower === false)
      teletypeMediaOn: !(islandConfig && islandConfig.teletypeMedia === false)
      teletypeTorrentsOn: !(islandConfig && islandConfig.teletypeTorrents === false)
      teletypeSoundOn: !!(islandConfig && islandConfig.teletypeSound === true)
      teletypeFontSize: islandConfig && islandConfig.teletypeFontSize !== undefined
        ? Number(islandConfig.teletypeFontSize) : Style.font.heading
      teletypeShadowStrength: islandConfig && islandConfig.teletypeShadowStrength !== undefined
        ? Number(islandConfig.teletypeShadowStrength) : 0.92
      saveOption: win.saveOption
      onCheckOpenCodeRequested: win.runOpenCodeCheck(false)
    }
  }
  Component {
    id: openCodeComponent
    OpenCodeStatsView {
      active: win.mode === "panel" && win.panelKey === "opencode"
      fontFamily: win.islandFontFamily
      showDividers: win.showDividers
      statusInfo: win.opencodeStatus
      alertVisible: win.opencodeAlertVisible
      onAlertDismissed: win.opencodeAlertVisible = false
      onStatusUpdated: function(data) { win.opencodeStatus = data }
    }
  }
  Component {
    id: remindersComponent
    RemindersView {
      active: win.mode === "panel" && win.panelKey === "reminders"
      fontFamily: win.islandFontFamily
      reminders: win.reminders
      nowMs: win.now.getTime()
      onRefreshRequested: remindersRefreshSoon.restart()
      onKeyboardRequested: function(needed) { win.keyboardFocusRequested = needed }
    }
  }
  Component {
    id: timerComponent
    TimerView {
      active: win.mode === "panel" && win.panelKey === "timer"
      fontFamily: win.islandFontFamily
      onCloseRequested: win.backToChips()
      onKeyboardRequested: function(needed) { win.keyboardFocusRequested = needed }
    }
  }
  Component {
    id: paletteComponent
    PaletteView {
      active: win.mode === "panel" && win.panelKey === "palette"
      fontFamily: win.islandFontFamily
      onCloseRequested: win.backToChips()
    }
  }
  readonly property var panelComponent: {
    if (panelKey === "calendar") return calendarComponent
    if (panelKey === "system") return systemComponent
    if (panelKey === "weather") return weatherComponent
    if (panelKey === "audio") return audioComponent
    if (panelKey === "battery") return batteryComponent
    if (panelKey === "network") return networkComponent
    if (panelKey === "media") return mediaComponent
    if (panelKey === "worldtime") return worldtimeComponent
    if (panelKey === "bluetooth") return bluetoothComponent
    if (panelKey === "notifications") return notificationsComponent
    if (panelKey === "settings") return settingsComponent
    if (panelKey === "reminders") return remindersComponent
    if (panelKey === "timer") return timerComponent
    if (panelKey === "palette") return paletteComponent
    if (panelKey === "opencode") return openCodeComponent
    return null
  }

  // ---- panel window ------------------------------------------------------
  visible: opened || osdActive
  anchors {
    top: true
    left: true
    right: true
  }
  implicitHeight: Math.max(640, win.topOffset + win.targetHeight + 160)
  color: "transparent"
  exclusionMode: win.reserveTopZone ? ExclusionMode.Normal : ExclusionMode.Ignore
  exclusiveZone: win.reserveTopZone ? win.zoneReservedHeight : 0
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.namespace: "nik.dynamic-island"
  WlrLayershell.keyboardFocus: win.keyboardFocusRequested ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

  // Only the island itself takes pointer input; when auto-hidden in tiling
  // mode, the thin top strip is the wake zone. Use explicit geometry bindings
  // instead of Region.item so the Wayland input region follows monitor or
  // resolution changes; an item-shaped region can keep the old centered area,
  // leaving hover/clicks missing the pill after a display resize.
  mask: Region {
    Region {
      x: Math.round(surface.x)
      y: Math.round(surface.y)
      width: (win.opened && win.mode !== "osd" && !win.surfaceFaded && !win.pillTucked)
        ? Math.max(0, Math.round(surface.width)) : 0
      height: (win.opened && win.mode !== "osd" && !win.surfaceFaded && !win.pillTucked)
        ? Math.max(0, Math.round(surface.height)) : 0
      radius: Math.round(surface.radius)
    }
    Region {
      item: win.visible && win.mode !== "osd" && win.autoHideActive
        && !win.surfaceFaded ? autoHideWake : null
    }
  }

  // ---- metrics -----------------------------------------------------------
  readonly property real baseWidth: Math.round(16 + timeBlock.width + 16)
  // Two-row expanded pill: clock/date + notification toggles on top, and the
  // panel-opening chips + settings cog below. The expanded width is the wider
  // of the two rows instead of one long combined strip.
  readonly property real firstRowWidth: Math.round(
    14 + timeBlock.width + 14
      + (win.showSystemIndicators
        ? indicatorStrip.implicitWidth + 14
        : (win.showSidebarToggles ? teletextTitle.implicitWidth + 14 : 0))
      + dateLabel.implicitWidth + 14
  )
  // Notifications, reminders, timer, OpenCode and palette buttons each add a
  // 30px button plus a 6px gap before the settings cog.
  readonly property real secondRowWidth: Math.round(
    14 + chipsRow.implicitWidth + 6 + 30 + 6 + 30 + 6 + 30 + 6 + 30 + 6 + 30 + 6 + cogWidth + 14
  )
  readonly property real chipsWidth: Math.round(Math.max(firstRowWidth, secondRowWidth))
  readonly property real panelWidth: Math.round((panelLoader.item ? panelLoader.item.implicitWidth : 340) + 32)
  readonly property real panelHeight: Math.round(
    win.expandedTopHeight + 10 + headerHeight + 8
      + (panelLoader.item ? panelLoader.item.implicitHeight : 200) + 14
  )
  readonly property real osdWidth: 300
  readonly property real notifyWidth: Math.min(460, Math.max(320, win.width - 32))
  readonly property real notifyHeight: win.mode === "notify"
    ? Math.max(win.basePillHeight, Math.min(190, notifyLayout.implicitHeight + 18))
    : win.basePillHeight
  readonly property real targetWidth: mode === "osd"
    ? osdWidth
    : (mode === "notify"
      ? notifyWidth
      : (mode === "panel"
        ? Math.max(chipsWidth, panelWidth)
        : (mode === "chips" && chipIds.length > 0 ? chipsWidth : baseWidth)))
  readonly property real targetHeight: mode === "osd"
    ? 44
    : (mode === "notify"
      ? notifyHeight
      : (mode === "panel"
        ? panelHeight
        : (mode === "chips" && chipIds.length > 0 ? win.expandedTopHeight : win.basePillHeight)))

  // In the chips state, timeBlock switches to the compact time; its width is
  // then used by chipsWidth. In panel mode timeBlock is faded out.
  readonly property real popupTop: win.pillTop + surface.height + 6

  // Hover expand/collapse of the pill itself uses the same liquid overshoot as
  // the side popout and dock cards; panel/notify/OSD resizes keep the original
  // eased curve for now.
  function configurePillSizeAnim(anim, motion) {
    if (motion === "expand") {
      anim.duration = 360
      anim.easing.type = Easing.OutBack
      anim.easing.overshoot = 1.7
    } else if (motion === "collapse") {
      anim.duration = 300
      anim.easing.type = Easing.InBack
      anim.easing.overshoot = 1.6
    } else {
      anim.duration = Style.duration(260)
      anim.easing.type = Easing.Bezier
      anim.easing.bezierCurve = Style.easeOut
    }
  }
  function schedulePillSizeSync() {
    if (!win._pillSurfaceReady || win._pillSizeSyncScheduled) return
    win._pillSizeSyncScheduled = true
    Qt.callLater(win.syncPillSize)
  }
  function syncPillSize() {
    win._pillSizeSyncScheduled = false
    if (!win._pillSurfaceReady) return
    var tw = win.targetWidth
    var th = win.targetHeight
    var motion = win._pillSizeMotion
    var widthTargetChanged = Math.abs(tw - win._lastTargetWidth) > 0.01
    var heightTargetChanged = Math.abs(th - win._lastTargetHeight) > 0.01
    win._lastTargetWidth = tw
    win._lastTargetHeight = th
    if (widthTargetChanged) {
      if (Math.abs(win.animatedSurfaceWidth - tw) > 0.5) {
        pillWidthAnim.stop()
        win.configurePillSizeAnim(pillWidthAnim, motion)
        pillWidthAnim.from = win.animatedSurfaceWidth
        pillWidthAnim.to = tw
        pillWidthAnim.start()
      } else {
        win.animatedSurfaceWidth = tw
      }
    }
    if (heightTargetChanged) {
      if (Math.abs(win.animatedSurfaceHeight - th) > 0.5) {
        pillHeightAnim.stop()
        win.configurePillSizeAnim(pillHeightAnim, motion)
        pillHeightAnim.from = win.animatedSurfaceHeight
        pillHeightAnim.to = th
        pillHeightAnim.start()
      } else {
        win.animatedSurfaceHeight = th
      }
    }
    if (!pillWidthAnim.running && !pillHeightAnim.running) win._pillSizeMotion = "normal"
  }
  onTargetWidthChanged: win.schedulePillSizeSync()
  onTargetHeightChanged: win.schedulePillSizeSync()
  onModeChanged: {
    var from = win._lastMode
    win._lastMode = win.mode
    if (from === "base" && win.mode === "chips") {
      win._pillSizeMotion = "expand"
    } else if (from === "chips" && win.mode === "base") {
      win._pillSizeMotion = "collapse"
    } else if ((from === "base" || from === "chips") && win.mode === "notify") {
      win._pillSizeMotion = "expand"
    } else if (from === "notify" && (win.mode === "base" || win.mode === "chips")) {
      win._pillSizeMotion = "collapse"
    } else {
      win._pillSizeMotion = "normal"
    }
    win.schedulePillSizeSync()
  }

  NumberAnimation {
    id: pillWidthAnim
    target: win
    property: "animatedSurfaceWidth"
    duration: Style.duration(260)
    easing.type: Easing.Bezier
    easing.bezierCurve: Style.easeOut
    onFinished: if (!pillWidthAnim.running && !pillHeightAnim.running)
      win._pillSizeMotion = "normal"
  }
  NumberAnimation {
    id: pillHeightAnim
    target: win
    property: "animatedSurfaceHeight"
    duration: Style.duration(260)
    easing.type: Easing.Bezier
    easing.bezierCurve: Style.easeOut
    onFinished: if (!pillWidthAnim.running && !pillHeightAnim.running)
      win._pillSizeMotion = "normal"
  }

  // ---- helpers -----------------------------------------------------------
  function widgetComponentFor(id) {
    var w = registry && registry.widgets ? registry.widgets : ({})
    var entry = w[id]
    return entry ? entry.component : null
  }
  function widgetSettingsFor(id) {
    return layoutEntries && layoutEntries[id] ? layoutEntries[id] : ({})
  }
  function widgetNameFor(id) {
    var meta = registry && typeof registry.metadataFor === "function" ? registry.metadataFor(id) : null
    return meta && meta.displayName ? String(meta.displayName) : String(id)
  }
  function chipItemFor(id) {
    for (var i = 0; i < chipsRow.children.length; i++) {
      var child = chipsRow.children[i]
      if (child && child.widgetId === id) return child
    }
    return null
  }
  function chipWidgetFor(id) {
    var chip = chipItemFor(id)
    return chip ? chip.widget : null
  }
  function isOverTime(x, y) {
    if (cavaRegionContains(x, y)) return false
    if (mode === "base") return true
    if (mode !== "chips" && mode !== "panel") return false
    var tb = timeBlock.mapToItem(surface, 0, 0)
    return y >= tb.y - 4 && y <= tb.y + timeBlock.height + 4
      && x >= tb.x - 8 && x <= tb.x + timeBlock.width + 8
  }
  function isOverDate(x, y) {
    if (mode !== "chips" && mode !== "panel") return false
    if (!dateLabel.visible) return false
    var dp = dateLabel.mapToItem(surface, 0, 0)
    var cy = dp.y + dateLabel.height / 2
    return y >= cy - win.expandedRowHeight / 2 - 4
      && y <= cy + win.expandedRowHeight / 2 + 4
      && x >= dp.x - 8 && x <= dp.x + dateLabel.width + 8
  }
  function isOverTeletext(x, y) {
    if (!win.showSidebarToggles) return false
    if (mode !== "chips" && mode !== "panel") return false
    if (!teletextTitle.visible) return false
    var tp = teletextTitle.mapToItem(surface, 0, 0)
    var cy = tp.y + teletextTitle.height / 2
    return y >= cy - win.expandedRowHeight / 2 - 2
      && y <= cy + win.expandedRowHeight / 2 + 2
      && x >= tp.x - 4 && x <= tp.x + teletextTitle.width + 4
  }
  function openAbout() {
    win.aboutActive = true
  }
  function closeAbout() {
    win.aboutActive = false
  }
  function toggleAbout() {
    win.aboutActive = !win.aboutActive
  }
  function chipAt(x, y) {
    if (mode !== "chips" && mode !== "panel") return ""
    if (y < 0 || y > surface.height) return ""
    var pad = chipsRow.spacing / 2
    for (var i = 0; i < chipsRow.children.length; i++) {
      var child = chipsRow.children[i]
      if (!child || child.widgetId === undefined || !child.visible) continue
      var p = child.mapToItem(surface, 0, 0)
      if (y < p.y - pad || y > p.y + child.height + pad) continue
      if (x >= p.x - pad && x <= p.x + child.width + pad) return child.widgetId
    }
    return ""
  }
  function isOverCog(x, y) {
    if (mode !== "chips" && mode !== "panel") return false
    if (y < 0 || y > surface.height) return false
    var p = cogButton.mapToItem(surface, 0, 0)
    if (y < p.y - 3 || y > p.y + cogButton.height + 3) return false
    return x >= p.x - 3 && x <= p.x + cogButton.width + 3
  }
  function isOverPaletteButton(x, y) {
    if (mode !== "chips" && mode !== "panel") return false
    if (y < 0 || y > surface.height) return false
    var p = paletteButton.mapToItem(surface, 0, 0)
    if (y < p.y - 3 || y > p.y + paletteButton.height + 3) return false
    return x >= p.x - 3 && x <= p.x + paletteButton.width + 3
  }
  function isOverSsh(x, y) {
    if (!win.sshActive) return false
    if (y < 0 || y > surface.height) return false
    var p = sshAlertItem.mapToItem(surface, 0, 0)
    if (y < p.y - 3 || y > p.y + sshAlertItem.height + 3) return false
    return x >= p.x - 3 && x <= p.x + sshAlertItem.width + 3
  }
  function cavaRegionContains(x, y) {
    if (!win.showMedia || !mediaController.isPlaying) return false
    if (win.mode !== "base" && win.mode !== "chips" && win.mode !== "panel") return false
    if (y < 0 || y > surface.height) return false
    var p = cavaIndicator.mapToItem(surface, 0, 0)
    if (y < p.y - 4 || y > p.y + cavaIndicator.height + 4) return false
    return x >= p.x - 4 && x <= p.x + cavaIndicator.width + 4
  }
  function isOverBattery(x, y) {
    if (!win.batteryVisible) return false
    if (y < 0 || y > surface.height) return false
    var p = batteryStatusItem.mapToItem(surface, 0, 0)
    if (y < p.y - 4 || y > p.y + batteryStatusItem.height + 4) return false
    return x >= p.x - 4 && x <= p.x + batteryStatusItem.width + 4
  }
  function batteryTooltipText() {
    if (!win.batteryPresent) return "BATTERY"
    var pct = Math.round(win.batteryPercent) + "%"
    if (win.batteryCharging) return "BATTERY · " + pct + " · CHARGING"
    if (win.batteryLow) return "BATTERY · " + pct + " · LOW"
    return "BATTERY · " + pct
  }
  function batteryChipTooltipText() {
    if (!win.batteryPresent) return "Power"
    var pct = Math.round(win.batteryPercent) + "%"
    if (win.batteryCharging) return "Power · " + pct + " · charging"
    if (win.batteryLow) return "Power · " + pct + " · low"
    return "Power · " + pct
  }
  function indicatorAt(x, y) {
    if (!win.showSystemIndicators) return ""
    if (win.mode !== "chips" && win.mode !== "panel") return ""
    if (y < 0 || y > surface.height) return ""
    for (var i = 0; i < indicatorStrip.children.length; i++) {
      var child = indicatorStrip.children[i]
      if (!child || child.indicatorKey === undefined) continue
      var p = child.mapToItem(surface, 0, 0)
      if (y < p.y - 1 || y > p.y + child.height + 1) continue
      if (x >= p.x - 1 && x <= p.x + child.width + 1) return child.indicatorKey
    }
    return ""
  }
  function indicatorActive(key) {
    if (key === "stayAwake") return systemIndicators.stayAwake
    if (key === "dnd") return systemIndicators.dnd
    if (key === "nightLight") return systemIndicators.nightLight
    if (key === "recording") return systemIndicators.recording
    if (key === "vpn") return systemIndicators.vpnConnected
    return false
  }
  function indicatorTooltipText(key) {
    var label = key === "stayAwake" ? "STAY AWAKE"
      : key === "dnd" ? "DO NOT DISTURB"
      : key === "nightLight" ? "NIGHT LIGHT"
      : key === "recording" ? "SCREEN RECORDING"
      : key === "vpn" ? "WIREGUARD VPN"
      : key.toUpperCase()
    return label + " · " + (indicatorActive(key) ? "ON" : "OFF")
  }
  function clearHover() {
    hoverChipId = ""
    clockHovered = false
    dateHovered = false
    titleHovered = false
    cogHovered = false
    paletteHovered = false
    timerHovered = false
    remindersHovered = false
    notificationsHovered = false
    opencodeHovered = false
    notifyHistoryHovered = false
    sshHovered = false
    batteryHovered = false
    indicatorHoverKey = ""
    if (tooltipIsChip || tooltipIsSsh || tooltipIsMedia || tooltipIsBattery
        || tooltipIsIndicator) {
      tooltipText = ""
      tooltipIsChip = false
      tooltipIsSsh = false
      tooltipIsMedia = false
      tooltipIsBattery = false
      tooltipIsIndicator = false
      }
  }
  function updateHover(x, y) {
    if (mode === "notify") {
      hoverChipId = ""
      clockHovered = false
      dateHovered = false
      cogHovered = false
      paletteHovered = false
      timerHovered = false
      remindersHovered = false
      notificationsHovered = false
      opencodeHovered = false
      notifyHistoryHovered = isOverNotifyHistory(x, y)
      sshHovered = false
      batteryHovered = false
      titleHovered = false
      indicatorHoverKey = ""
      if (tooltipIsChip || tooltipIsSsh || tooltipIsMedia || tooltipIsBattery
          || tooltipIsIndicator) {
        tooltipText = ""
        tooltipIsChip = false
        tooltipIsSsh = false
        tooltipIsMedia = false
        tooltipIsBattery = false
        tooltipIsIndicator = false
          }
      return
    }
    if (mode !== "chips" && mode !== "panel") {
      clearHover()
      return
    }
    var overCog = isOverCog(x, y)
    var overPalette = !overCog && isOverPaletteButton(x, y)
    var overTimer = !overCog && !overPalette && isOverTimerButton(x, y)
    var overReminders = !overCog && !overPalette && !overTimer && isOverRemindersButton(x, y)
    var overNotifications = !overCog && !overPalette && !overTimer && !overReminders && isOverNotificationsButton(x, y)
    var overOpenCode = !overCog && !overPalette && !overTimer && !overReminders && !overNotifications && isOverOpenCodeButton(x, y)
    var overSsh = !overCog && !overPalette && !overTimer && !overReminders && !overNotifications && !overOpenCode && isOverSsh(x, y)
    var overBattery = !overCog && !overPalette && !overTimer && !overReminders && !overNotifications && !overOpenCode && !overSsh && isOverBattery(x, y)
    var overIndicatorKey = (!overCog && !overPalette && !overTimer && !overReminders && !overNotifications && !overOpenCode && !overSsh && !overBattery)
      ? indicatorAt(x, y) : ""
    var overIndicator = overIndicatorKey !== ""
    var id = overCog || overPalette || overTimer || overReminders || overNotifications || overOpenCode || overSsh || overBattery || overIndicator
      ? "" : chipAt(x, y)
    hoverChipId = id
    cogHovered = overCog
    paletteHovered = overPalette
    timerHovered = overTimer
    remindersHovered = overReminders
    notificationsHovered = overNotifications
    opencodeHovered = overOpenCode
    sshHovered = overSsh
    batteryHovered = overBattery
    indicatorHoverKey = overIndicatorKey
    var overTitle = !overCog && !overPalette && !overTimer && !overReminders && !overNotifications && !overOpenCode && !overSsh && !overBattery
      && !overIndicator && id === "" && isOverTeletext(x, y)
    titleHovered = overTitle
    var clearOfChips = !overCog && !overPalette && !overTimer && !overReminders && !overNotifications && !overOpenCode && !overSsh && !overBattery
      && !overIndicator && !overTitle && id === ""
    clockHovered = clearOfChips && isOverTime(x, y)
    dateHovered = clearOfChips && isOverDate(x, y)
    if (overBattery) {
      var bp = batteryStatusItem.mapToItem(surface, batteryStatusItem.width / 2, 0)
      tooltipCenterX = bp.x
      tooltipText = batteryTooltipText()
      tooltipIsChip = false
      tooltipIsSsh = false
      tooltipIsMedia = false
      tooltipIsBattery = true
      tooltipIsIndicator = false
        return
    }
    if (overIndicator) {
      var ip = indicatorStrip.mapToItem(surface, indicatorStrip.width / 2, 0)
      tooltipCenterX = ip.x
      tooltipText = indicatorTooltipText(overIndicatorKey)
      tooltipIsChip = false
      tooltipIsSsh = false
      tooltipIsMedia = false
      tooltipIsBattery = false
      tooltipIsIndicator = true
        return
    }
    var wasSsh = tooltipIsSsh
    var wasMedia = tooltipIsMedia
    var wasBattery = tooltipIsBattery
    var wasIndicator = tooltipIsIndicator
    tooltipIsSsh = false
    tooltipIsMedia = false
    tooltipIsBattery = false
    tooltipIsIndicator = false
    if (overSsh) {
      var p = sshAlertItem.mapToItem(surface, sshAlertItem.width / 2, 0)
      tooltipCenterX = p.x
      tooltipText = sshTooltipText()
      tooltipIsChip = false
      tooltipIsSsh = true
      return
    }
    if (id !== "") {
      var chip = chipItemFor(id)
      if (chip) showChipTooltip(chip, id)
    } else if (tooltipIsChip || wasSsh || wasMedia || wasBattery || wasIndicator) {
      tooltipText = ""
      tooltipIsChip = false
    }
  }
  function moduleWidgets(id) {
    var out = []
    for (var i = 0; i < chipsRow.children.length; i++) {
      var child = chipsRow.children[i]
      if (child && child.widgetId === id && child.widget) out.push(child.widget)
    }
    return out
  }
  function hasChip(id) {
    for (var i = 0; i < chipsRow.children.length; i++) {
      var child = chipsRow.children[i]
      if (child && child.widgetId === id) return true
    }
    return false
  }
  function findPanelWidget(pluginId) {
    var id = Util.canonicalWidgetId(String(pluginId || ""))
    if (!id) return null
    for (var i = 0; i < chipsRow.children.length; i++) {
      var child = chipsRow.children[i]
      if (!child || child.widgetId !== id || !child.widget) continue
      var item = child.widget
      if (typeof item.open === "function" && typeof item.close === "function"
          && item.opened !== undefined) return item
    }
    return null
  }
  function summonBarWidget(pluginId) {
    var id = Util.canonicalWidgetId(String(pluginId || ""))
    if (!id) return false
    var inline = inlineViewFor(id)
    if (inline !== "" && (id === mediaChipId || id === win.worldTimeWidgetId
        || inlineMap[id] !== undefined || hasChip(id))) {
      openInline(inline)
      return true
    }
    var widget = findPanelWidget(id)
    if (!widget) return false
    if (typeof widget.open === "function") {
      widget.open()
      return true
    }
    return false
  }
  function hideBarWidget(pluginId) {
    var id = Util.canonicalWidgetId(String(pluginId || ""))
    if (!id) return false
    var inline = inlineViewFor(id)
    if (inline !== "" && mode === "panel" && panelKey === inline) {
      backToChips()
      return true
    }
    var widget = findPanelWidget(id)
    if (!widget || typeof widget.close !== "function") return false
    widget.close()
    return true
  }
  function isBarWidgetOpen(pluginId) {
    var id = Util.canonicalWidgetId(String(pluginId || ""))
    if (!id) return false
    var inline = inlineViewFor(id)
    if (inline !== "" && mode === "panel" && panelKey === inline) return true
    var widget = findPanelWidget(id)
    return !!widget && widget.opened === true
  }
  function isChipOpen(id) {
    return openChipIds[id] === true
  }
  function setChipOpen(id, open) {
    var next = {}
    for (var key in openChipIds) next[key] = openChipIds[key]
    if (open) next[id] = true
    else delete next[id]
    openChipIds = next
    if (open) {
      collapseTimer.stop()
    } else if (!pointerInside && mode !== "panel" && Object.keys(next).length === 0) {
      collapseTimer.restart()
    }
  }
  function setStatusActive(id, active) {
    var next = {}
    for (var key in activeStatusIds) next[key] = activeStatusIds[key]
    if (active) next[id] = true
    else delete next[id]
    activeStatusIds = next
  }
  function inlineViewFor(id) {
    if (id === win.worldTimeWidgetId) return "worldtime"
    if (!inlineMap) return ""
    var key = String(inlineMap[id] || "")
    if (key === "calendar" || key === "system" || key === "weather" || key === "audio" || key === "battery" || key === "network" || key === "media" || key === "bluetooth" || key === "settings" || key === "worldtime" || key === "notifications" || key === "reminders" || key === "timer") return key
    return ""
  }
  function closeWidget(widget, id) {
    if (!widget) return
    if (typeof widget.close === "function") widget.close()
    else if (typeof widget.togglePanel === "function" && widget.opened === true) widget.togglePanel()
  }
  function closeExternalPanels(exceptId) {
    for (var i = 0; i < chipsRow.children.length; i++) {
      var child = chipsRow.children[i]
      if (!child || child.widgetId === undefined) continue
      if (typeof child.isOpen !== "function") continue
      if (exceptId !== undefined && child.widgetId === exceptId) continue
      if (child.isOpen()) closeWidget(child.widget, child.widgetId)
    }
  }
  function runCommand(command) {
    if (!command) return
    Util.execDetached(String(command))
  }

  function toggleTimer() {
    var probe = IpcRegistry.call("nik.timer", "snapshot", [])
    if (probe && probe.ran) {
      win.toggleInline("timer")
      return
    }
    Quickshell.execDetached(["omarchy-shell", "shell", "toggle", "nik.timer", "{}"])
  }

  function activateChip(id) {
    if (id === mediaChipId) {
      toggleInline("media")
      return
    }
    var inline = inlineViewFor(id)
    if (inline !== "") {
      toggleInline(inline)
      return
    }
    var widget = chipWidgetFor(id)
    if (!widget) return
    if (widget.opened === true) {
      closeWidget(widget, id)
      return
    }
    if (typeof widget.togglePanel === "function") widget.togglePanel()
    else if (typeof widget.toggle === "function") widget.toggle()
    else if (typeof widget.open === "function") widget.open()
    else if (typeof widget.toggleOpen === "function") widget.toggleOpen()
  }

  // ---- OpenCode / Big Pickle first-run check ----------------------------
  // Runs once on the first pill expansion. If OpenCode is missing or its
  // default model needs a subscription, alert via notify-send and open the
  // OpenCode stats panel with the exact fix commands.
  function runOpenCodeCheck(firstRun) {
    var args = firstRun ? ["--first-run"] : ["check"]
    opencodeCheckProc.command = ["python3",
      win.home + "/.config/omarchy/plugins/nik.dynamic-island/opencode-ctl.py"] + args
    opencodeCheckProc.running = false
    opencodeCheckProc.running = true
  }
  function maybeRunOpenCodeFirstRun() {
    if (win.opencodeFirstRunStarted) return
    win.opencodeFirstRunStarted = true
    if (islandConfig && islandConfig.opencodeFirstRunCheck === false) return
    win.runOpenCodeCheck(true)
  }

  Process {
    id: opencodeCheckProc
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var data = null
        try { data = JSON.parse(String(text || "")) } catch (e) { data = null }
        if (!data || typeof data !== "object") return
        win.opencodeStatus = data
        if (data.firstRun && data.skipped) return
        var list = Array.isArray(data.issues) ? data.issues : []
        if (list.length > 0) {
          win.opencodeAlertVisible = true
          if (data.firstRun) {
            var summary = []
            for (var i = 0; i < Math.min(2, list.length); i++) summary.push(list[i].title)
            Quickshell.execDetached(["notify-send", "-a", "Dynamic Island", "-u", "normal",
              "OpenCode setup needed", summary.join(" · ") + " — open the pill to fix"])
            Qt.callLater(function() { win.openInline("opencode") })
          }
        } else {
          win.opencodeAlertVisible = false
        }
      }
    }
  }

  function openInline(key) {
    maybeRunOpenCodeFirstRun()
    closeExternalPanels()
    clearHover()
    keyboardFocusRequested = false
    tooltipText = ""
    tooltipIsChip = false
    osdTimer.stop()
    osdActive = false
    pillRevealed = true
    autoHideTimer.stop()
    panelKey = key
    mode = "panel"
    collapseTimer.stop()
    pointerInside = surfaceHover.hovered === true
  }
  function toggleInline(key) {
    if (mode === "panel" && panelKey === key) {
      backToChips()
      return
    }
    openInline(key)
  }
  function toggleMediaPin() {
    if (!win.mediaPanelActive) return
    win.mediaPinned = !win.mediaPinned
    if (!win.mediaPinned && !win.pointerInside && !surfaceHover.hovered)
      collapseTimer.restart()
  }
  function openCalendar() {
    if (mode === "panel" && panelKey === "calendar") return
    openInline("calendar")
  }
  function toggleWorldTime() { toggleInline("worldtime") }

  // ---- pill notifications ------------------------------------------------
  //
  // notifications (nik.notifications) pushes its live snapshot on every
  // change; we also pull once on load and reconcile gently as a safety net.
  function handleNotificationSync(raw) {
    var data = null
    try { data = JSON.parse(String(raw || "")) } catch (e) { data = null }
    if (!data || typeof data !== "object") return
    var next = Array.isArray(data.live) ? data.live : []
    win.notifyLive = next
    win.notifyDnd = data.dnd === true
    win.notifyHistoryRevision = Number(data.historyRevision || 0)
    win.notifyHistoryCount = Number(data.historyCount || 0)
    if (next.length > 0) {
      if (win.mode === "base" || win.mode === "chips" || win.mode === "notify")
        win.enterNotify()
    } else if (win.mode === "notify") {
      win.leaveNotify()
    }
  }

  function pullNotifications() {
    var result = IpcRegistry.call("notifications", "pillSnapshot", [])
    if (result && result.ran && result.output)
      win.handleNotificationSync(result.output)
  }

  function enterNotify() {
    if (!win.opened || win.notifyLive.length === 0) return
    if (win.mode === "notify") return
    if (win.mode !== "base" && win.mode !== "chips") return
    win.clearHover()
    win.keyboardFocusRequested = false
    win.tooltipText = ""
    win.tooltipIsChip = false
    win.tooltipIsSsh = false
    win.tooltipIsMedia = false
    win.tooltipIsBattery = false
    win.tooltipIsIndicator = false
    win.osdActive = false
    osdTimer.stop()
    collapseTimer.stop()
    autoHideTimer.stop()
    win.panelKey = ""
    win.mode = "notify"
    win.pillRevealed = true
    win.pointerInside = surfaceHover.hovered === true
  }

  function leaveNotify() {
    if (win.mode !== "notify") return
    win.clearHover()
    win.mode = "base"
    win.panelKey = ""
    win.expandedAt = 0
    win.pillMoved = false
    win.pointerInside = surfaceHover.hovered === true
    if (win.autoHideActive && !win.pointerInside) autoHideTimer.restart()
  }

  function maybeShowNotify() {
    if (!win.opened || win.notifyLive.length === 0) return
    if (win.mode === "notify") return
    if (win.mode === "base" || win.mode === "chips") win.enterNotify()
  }

  function dropLocalNotification(key) {
    if (win.notifyLive.length === 0) return
    if (String(win.notifyLive[0].key || "") !== String(key || "")) return
    var next = win.notifyLive.slice(1)
    win.notifyLive = next
    if (next.length === 0 && win.mode === "notify") win.leaveNotify()
  }

  function dismissCurrentNotification() {
    if (!win.notifyHasCurrent) return
    var key = String(win.notifyCurrent.key || "")
    if (!key) return
    var result = IpcRegistry.call("notifications", "dismissKey", [key])
    if (result && result.ran) win.dropLocalNotification(key)
  }

  function activateCurrentNotification() {
    if (!win.notifyHasCurrent) return
    var key = String(win.notifyCurrent.key || "")
    if (!key) return
    var result = IpcRegistry.call("notifications", "activateKey", [key])
    if (result && result.ran) win.dropLocalNotification(key)
  }

  function openNotificationsHistory() { win.openInline("notifications") }

  function isOverNotifyHistory(x, y) {
    if (win.mode !== "notify") return false
    var items = [notifyHistoryButton, notifyCountBadge]
    for (var i = 0; i < items.length; i++) {
      var item = items[i]
      if (!item || !item.visible) continue
      var p = item.mapToItem(surface, 0, 0)
      if (x >= p.x - 3 && x <= p.x + item.width + 3
          && y >= p.y - 3 && y <= p.y + item.height + 3) return true
    }
    return false
  }

  function isOverNotificationsButton(x, y) {
    if (mode !== "chips" && mode !== "panel") return false
    if (y < 0 || y > surface.height) return false
    var p = notificationsButton.mapToItem(surface, 0, 0)
    if (y < p.y - 3 || y > p.y + notificationsButton.height + 3) return false
    return x >= p.x - 3 && x <= p.x + notificationsButton.width + 3
  }

  function isOverTimerButton(x, y) {
    if (mode !== "chips" && mode !== "panel") return false
    if (y < 0 || y > surface.height) return false
    var p = timerButton.mapToItem(surface, 0, 0)
    if (y < p.y - 3 || y > p.y + timerButton.height + 3) return false
    return x >= p.x - 3 && x <= p.x + timerButton.width + 3
  }

  function isOverRemindersButton(x, y) {
    if (mode !== "chips" && mode !== "panel") return false
    if (y < 0 || y > surface.height) return false
    var p = remindersButton.mapToItem(surface, 0, 0)
    if (y < p.y - 3 || y > p.y + remindersButton.height + 3) return false
    return x >= p.x - 3 && x <= p.x + remindersButton.width + 3
  }

  function isOverOpenCodeButton(x, y) {
    if (mode !== "chips" && mode !== "panel") return false
    if (y < 0 || y > surface.height) return false
    var p = opencodeButton.mapToItem(surface, 0, 0)
    if (y < p.y - 3 || y > p.y + opencodeButton.height + 3) return false
    return x >= p.x - 3 && x <= p.x + opencodeButton.width + 3
  }

  function isOverRemindersBase(x, y) {
    if (win.mode !== "base" || !reminderBaseBadgeItem.visible) return false
    var p = reminderBaseBadgeItem.mapToItem(surface, 0, 0)
    if (y < p.y - 3 || y > p.y + reminderBaseBadgeItem.height + 3) return false
    return x >= p.x - 3 && x <= p.x + reminderBaseBadgeItem.width + 3
  }

  ShellIpc {
    target: "nik.dynamic-island.notify"

    function sync(payload: string): string {
      win.handleNotificationSync(String(payload || ""))
      return "ok"
    }

    function openHistory(): string {
      if (!win.opened) return "closed"
      win.openInline("notifications")
      return "ok"
    }

    function topShelf(): string {
      return String(win.reserveTopZone ? win.zoneStripHeight : 0)
    }

    function layoutMode(): string {
      return String(win.workspaceMode)
    }

    function mediaPlaying(): string {
      return win.mediaIsPlaying ? "1" : "0"
    }

    function mediaInfo(): string {
      var mc = mediaController
      if (!mc) return "{}"
      var pos = Number(mc.position)
      if (!isFinite(pos) || pos < 0) pos = 0
      var len = Number(mc.length)
      if (!isFinite(len) || len < 0) len = 0
      return JSON.stringify({
        playing: mc.isPlaying === true,
        hasMedia: mc.hasMedia === true,
        isMusic: mc.isMusic === true,
        title: String(mc.title || ""),
        artist: String(mc.artist || ""),
        identity: String(mc.identity || ""),
        album: String(mc.album || ""),
        artUrl: String(mc.artUrl || ""),
        position: pos,
        length: len,
        canNext: mc.canGoNext === true,
        canPrevious: mc.canGoPrevious === true,
        canToggle: mc.canTogglePlaying === true
      })
    }

    function mediaControl(action: string): string {
      var mc = mediaController
      if (!mc) return "error"
      var a = String(action || "").toLowerCase()
      if (a === "next") return mc.next() ? "ok" : "no"
      if (a === "previous") return mc.previous() ? "ok" : "no"
      if (a === "playpause" || a === "toggle") return mc.playPause() ? "ok" : "no"
      return "unknown"
    }

    function mediaActivate(): string {
      var mc = mediaController
      if (!mc) return "error"
      // Movies/video open in CINEMA rather than raising/launching mpv.
      // Music keeps the existing player-raise/launch behavior below.
      if (mc.hasMedia && mc.isMusic !== true) {
        var cinemaScript = win.home + "/Work/cinema-app/toggle.sh"
        Util.execArgv(["sh", "-c",
          'if [ -x "$1" ]; then exec "$1"; fi; '
          + 'exec uwsm-app -- gtk-launch -- cinema.desktop',
          "sh", cinemaScript])
        return "launched"
      }
      var p = mc.activePlayer
      if (!p) {
        var list = mc.players || []
        for (var i = 0; i < list.length; i++) {
          if (list[i] && list[i].isPlaying === true) { p = list[i]; break }
        }
      }
      if (!p) return "none"
      if (p.canRaise === true && typeof p.raise === "function") {
        p.raise()
        return "raised"
      }
      var entry = String(p.desktopEntry || "").trim()
      if (entry !== "") {
        Util.execArgv(["uwsm-app", "--", "gtk-launch", "--", entry + ".desktop"])
        return "launched"
      }
      return "none"
    }
  }

  Timer {
    interval: 2500
    repeat: true
    running: win.opened
    onTriggered: win.pullNotifications()
  }

  function showOsd(iconName, rawValue) {
    var icon = String(iconName || "").toLowerCase()
    var kind = "brightness"
    if (icon.indexOf("volume") === 0 || icon === "muted" || icon === "mute") kind = "volume"
    var muted = kind === "volume"
      && (icon === "volume-muted" || icon === "volume-mute" || icon === "muted" || icon === "mute")
    var v = Number(rawValue)
    if (!isFinite(v)) v = 0
    v = Math.max(0, Math.min(100, Math.round(v)))

    if (!win.osdActive) {
      win.osdReturnMode = win.mode === "osd" ? "base" : win.mode
      collapseTimer.stop()
      clearHover()
      win.pillMoved = false
    }
    win.osdKind = kind
    win.osdMuted = muted
    win.osdValue = v
    win.osdActive = true
    win.mode = "osd"
    osdTimer.restart()
  }

  function endOsd() {
    if (!win.osdActive) return
    osdTimer.stop()
    win.osdActive = false
    clearHover()
    var prev = win.osdReturnMode
    if (!win.opened) {
      win.mode = "base"
      win.panelKey = ""
      return
    }
    win.pointerInside = surfaceHover.hovered === true
    if (prev === "panel" && win.panelKey !== "") {
      win.mode = "panel"
    } else if (prev === "chips" && win.pointerInside) {
      win.mode = "chips"
      win.expandedAt = Date.now()
    } else {
      win.mode = "base"
      win.panelKey = ""
    }
    win.maybeShowNotify()
  }

  Timer {
    id: osdTimer
    interval: 1500
    repeat: false
    onTriggered: win.endOsd()
  }
  function backToChips() {
    // Set the mode first so target width/height switch to the chips state
    // before panelKey unloads the panel; otherwise an intermediate fallback
    // panel height can interrupt the collapse animation.
    if (panelKey === "reminders" || panelKey === "timer") keyboardFocusRequested = false
    clearHover()
    mode = chipIds.length > 0 ? "chips" : "base"
    panelKey = ""
    expandedAt = Date.now()
    pillMoved = false
    maybeShowNotify()
  }
  function closePanelToBase() {
    keyboardFocusRequested = false
    clearHover()
    tooltipText = ""
    tooltipIsChip = false
    tooltipIsSsh = false
    tooltipIsMedia = false
    tooltipIsBattery = false
    tooltipIsIndicator = false
    suppressHover = true
    mode = "base"
    panelKey = ""
    maybeShowNotify()
  }

  function collapseToBase() {
    if (mode === "base" && panelKey === "") return
    closeExternalPanels()
    keyboardFocusRequested = false
    clearHover()
    tooltipText = ""
    tooltipIsChip = false
    tooltipIsSsh = false
    tooltipIsMedia = false
    tooltipIsBattery = false
    tooltipIsIndicator = false
    mode = "base"
    panelKey = ""
    if (win.autoHideActive) {
      autoHideTimer.stop()
      pillRevealed = false
    }
    maybeShowNotify()
  }

  function onHoverChanged(inside) {
    if (win.mode === "osd") return
    if (inside && win.pillHoverBlocked) return
    pointerInside = inside
    if (win.mode === "notify") {
      if (inside) {
        autoHideTimer.stop()
        collapseTimer.stop()
      } else if (win.notifyLive.length === 0) {
        collapseTimer.restart()
      }
      return
    }
    if (inside) {
      if (win.autoHideActive) {
        win.pillRevealed = true
        autoHideTimer.stop()
      }
      collapseTimer.stop()
      if (suppressHover) return
      if (mode === "base" && chipIds.length > 0) {
        mode = "chips"
        expandedAt = Date.now()
        win.maybeRunOpenCodeFirstRun()
        pillMoved = false
        hoverChipId = ""
        clockHovered = false
        dateHovered = false
        cogHovered = false
        paletteHovered = false
        timerHovered = false
        if (tooltipIsChip) {
          tooltipText = ""
          tooltipIsChip = false
        }
      }
    } else {
      pillMoved = false
      clearHover()
      suppressHover = false
      collapseTimer.restart()
      if (win.autoHideActive && win.mode !== "panel" && win.mode !== "notify")
        autoHideTimer.restart()
    }
  }

  Timer {
    id: autoHideTimer
    interval: 350
    repeat: false
    onTriggered: {
      if (!win.autoHideActive) return
      if (win.mode === "panel" || win.mode === "notify") return
      if (surfaceHover.hovered || wakeHover.hovered) return
      win.pillRevealed = false
    }
  }

  onAutoHideActiveChanged: {
    autoHideTimer.stop()
    if (win.autoHideActive) {
      win.pillRevealed = surfaceHover.hovered || wakeHover.hovered
    } else {
      win.pillRevealed = false
    }
  }

  function maybeCollapse() {
    if (!win.opened || win.pointerInside || surfaceHover.hovered) return
    if (win.mediaPanelActive && win.mediaPinned) return
    if (win.anyExternalOpen) return
    if (win.mode === "notify" && win.notifyLive.length > 0) return
    if (win.mode !== "base" || win.panelKey !== "") win.collapseToBase()
  }

  Timer {
    id: collapseTimer
    interval: 300
    repeat: false
    onTriggered: win.maybeCollapse()
  }

  // Host tooltip plumbing (widgets call bar.showTooltip).
  function showHostTooltip(target, text) {
    tooltipText = String(text || "")
    tooltipIsChip = false
    tooltipIsSsh = false
    tooltipIsMedia = false
    tooltipIsBattery = false
    tooltipIsIndicator = false
    tooltipCenterX = surface.width / 2
  }
  function hideHostTooltip(target) {
    tooltipText = ""
  }
  function showChipTooltip(chip, id) {
    var point = chip.mapToItem(surface, chip.width / 2, 0)
    tooltipCenterX = point.x
    if (id === mediaChipId) {
      tooltipText = mediaTooltipText()
      tooltipIsChip = true
      tooltipIsSsh = false
      tooltipIsMedia = true
      tooltipIsBattery = false
      tooltipIsIndicator = false
        return
    }
    if (id === "nik.power" || inlineViewFor(id) === "battery") {
      tooltipText = batteryChipTooltipText()
      tooltipIsChip = true
      tooltipIsSsh = false
      tooltipIsMedia = false
      tooltipIsBattery = false
      tooltipIsIndicator = false
        return
    }
    var meta = registry && typeof registry.metadataFor === "function" ? registry.metadataFor(id) : null
    var name = meta && meta.displayName ? String(meta.displayName) : String(id)
    tooltipText = name
    tooltipIsChip = true
    tooltipIsSsh = false
    tooltipIsMedia = false
    tooltipIsBattery = false
    tooltipIsIndicator = false
  }
  function hideChipTooltip(id) {
    if (tooltipIsChip) {
      tooltipText = ""
      tooltipIsChip = false
    }
  }

  // ---- visual surface ----------------------------------------------------
  // Soft drop shadow: a black rounded rect slightly larger than the pill,
  // shifted down and blurred through a MultiEffect layer behind the surface.
  Item {
    id: softShadow
    x: surface.x - 18
    y: surface.y - 4
    width: surface.width + 36
    height: surface.height + 42
    visible: win.showShadow
    opacity: (win.surfaceFaded || win.pillTucked) ? 0 : 0.55
    Behavior on opacity { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
    layer.enabled: win.showShadow
    layer.smooth: true
    layer.effect: MultiEffect {
      blurEnabled: true
      blur: 0.9
      blurMax: 28
      autoPaddingEnabled: false
    }

    Rectangle {
      x: 18
      y: 8
      width: surface.width
      height: surface.height
      radius: surface.radius
      color: "#000000"
    }
  }

  // Exclusive-zone shelf for tiling mode: a thin full-width top strip whose
  // bottom edge curves down into the pill (or panel) with concave fillets.
  // The thin strip stays visible while the pill is auto-hidden; the lobe
  // fades with the pill.
  Canvas {
    id: zoneStrip
    x: 0
    y: 0
    width: win.width
    // Bleed 1px into the content below to seal the fractional-scale seam.
    height: win.zoneStripHeight + 1
    visible: win.reserveTopZone
    opacity: win.surfaceFaded ? 0 : 1
    property real surfaceHeight: surface.height
    property color fillColor: win.surfaceBg
    onFillColorChanged: requestPaint()
    onSurfaceHeightChanged: requestPaint()
    onWidthChanged: requestPaint()
    onVisibleChanged: if (visible) requestPaint()

    onPaint: {
      var ctx = getContext("2d")
      ctx.clearRect(0, 0, width, height)
      var W = width
      if (W <= 0) return
      // Flat frame color, matching the portal side bars and bottom dock.
      ctx.fillStyle = zoneStrip.fillColor
      ctx.fillRect(0, 0, W, height)
    }
  }

  Canvas {
    id: zoneShape
    x: 0
    y: 0
    width: win.width
    height: win.zoneShapeHeight
    visible: win.reserveTopZone
    opacity: win.pillTucked ? 0 : 1
    Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
    property real surfaceX: surface.x
    property real surfaceWidth: surface.width
    property bool panelOpen: win.panelOpen
    property color fillColor: win.panelOpen ? win.surfaceBg : win.pillBg
    onPanelOpenChanged: requestPaint()
    onSurfaceXChanged: requestPaint()
    onSurfaceWidthChanged: requestPaint()
    onFillColorChanged: requestPaint()
    onWidthChanged: requestPaint()
    onVisibleChanged: if (visible) requestPaint()

    onPaint: {
      var ctx = getContext("2d")
      ctx.clearRect(0, 0, width, height)
      var W = width
      if (W <= 0) return
      var T = win.zoneStripHeight
      var F = win.zoneFilletRadius
      var B = win.zoneShapeHeight
      var sx = Math.max(0, Math.round(zoneShape.surfaceX))
      var sw = Math.max(0, Math.round(zoneShape.surfaceWidth))
      var left = sx
      var right = sx + sw

      ctx.beginPath()
      ctx.moveTo(0, 0)
      ctx.lineTo(W, 0)
      ctx.lineTo(W, T)
      ctx.lineTo(right + F, T)
      ctx.quadraticCurveTo(right, T, right, T + F)
      ctx.lineTo(right, B)
      ctx.lineTo(left, B)
      ctx.lineTo(left, T + F)
      ctx.quadraticCurveTo(left, T, left - F, T)
      ctx.lineTo(0, T)
      ctx.closePath()
      ctx.fillStyle = zoneShape.fillColor
      ctx.fill()
    }
  }

  // Wake strip for auto-hide in tiling mode: hovering the top edge reveals
  // the pill again.
  Rectangle {
    id: autoHideWake
    x: 0
    y: 0
    width: win.width
    height: Math.max(win.zoneStripHeight, 8)
    color: "transparent"
    z: 25
    visible: win.autoHideActive && win.mode !== "osd" && !win.surfaceFaded

    HoverHandler {
      id: wakeHover
      enabled: win.autoHideActive && win.mode !== "osd" && !win.surfaceFaded
      onHoveredChanged: {
        if (hovered) {
          win.pillRevealed = true
          autoHideTimer.stop()
        } else if (win.autoHideActive && win.mode !== "panel" && win.mode !== "notify"
                   && !surfaceHover.hovered) {
          autoHideTimer.restart()
        }
      }
    }
  }

  Rectangle {
    id: surface
    x: Math.round((win.width - width) / 2 + win.opencodePillShift)
    y: win.pillTop
    width: win.animatedSurfaceWidth
    height: win.animatedSurfaceHeight
    radius: Math.min(24, height / 2)
    color: win.surfaceFill
    border.width: win.showBorder ? 1 : 0
    border.color: (win.mode === "notify" && win.notifyHasCurrent && win.notifyCurrent.persistent)
      ? Util.alpha(win.notifyAccent, 0.45)
      : win.surfaceBorder
    clip: true
    opacity: (win.surfaceFaded || win.pillTucked) ? 0 : 1

    Behavior on opacity { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
    Behavior on y {
      NumberAnimation { duration: Style.duration(260); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    HoverHandler {
      id: surfaceHover
      enabled: !win.pillTucked && !win.pillHoverBlocked
      onHoveredChanged: win.onHoverChanged(surfaceHover.hovered)
    }

    // Pinned top header. Collapsed: one compact clock row. Expanded: two rows,
    // with clock/date + Omarchy status toggles on the first row and the
    // panel-opening chips + settings cog on the second. It stays anchored to
    // the screen center while the surface widens for an inline panel.
    Item {
      id: topRow
      x: surface.width > win.chipsWidth ? (surface.width - win.chipsWidth) / 2 : 0
      y: 0
      width: surface.width > win.chipsWidth ? win.chipsWidth : surface.width
      height: Math.min(win.expandedTopHeight, surface.height)
      opacity: (win.mode === "notify" || win.mode === "osd") ? 0 : 1
      enabled: win.mode !== "notify" && win.mode !== "osd"
      Behavior on opacity { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }

    GlitchFrame {
      id: pillExpandGlitch
      anchors.fill: parent
      enabled: win.showGlitchEffects
      active: win.mode === "chips" || win.mode === "panel"
      triggerKey: win.mode === "panel" ? win.panelKey : win.mode

    // Clock: the anchor of the base and chips states. Clicking the time opens
    // the inline world clock panel (based on omarchy.elsewhen).
    Item {
      id: timeBlock
      x: win.mode === "base" ? 16 : 14
      y: (win.mode === "base" || win.mode === "osd")
        ? Math.round((parent.height - height) / 2)
        : win.expandedTopPad
      width: timeRow.implicitWidth
      height: 34
      opacity: win.mode === "osd" ? 0 : 1

      Behavior on x { NumberAnimation { duration: Style.duration(200); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
      Behavior on y { NumberAnimation { duration: Style.duration(200); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
      Behavior on opacity { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }

      Row {
        id: timeRow
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8

        Item {
          id: batteryStatusItem
          visible: win.batteryVisible
          width: visible ? Math.max(16, batteryStatusText.implicitWidth + 2) : 0
          height: 34
          Text {
            id: batteryStatusText
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: win.batteryStatusGlyph
            color: win.batteryCharging ? win.accent : win.urgent
            font.family: win.islandFontFamily
            font.pixelSize: Style.font.title
          }
        }

        Row {
          id: timeLabel
          anchors.verticalCenter: parent.verticalCenter
          spacing: 0

          Text {
            id: timeMainLabel
            textFormat: Text.PlainText
            text: win.compactTimeMain
            color: win.fg
            font.family: win.islandFontFamily
            font.pixelSize: Style.font.subtitle
            font.bold: true
            font.letterSpacing: 0.4
            renderType: Text.NativeRendering
          }

          Text {
            id: timeSecondsLabel
            visible: win.showClockSeconds
            textFormat: Text.PlainText
            text: win.compactTimeSeconds
            color: win.mutedFg
            font.family: win.islandFontFamily
            font.pixelSize: Style.font.subtitle
            font.letterSpacing: 0.4
            renderType: Text.NativeRendering
            anchors.baseline: timeMainLabel.baseline
            width: visible ? implicitWidth : 0
          }
        }

        Row {
          id: statusRow
          visible: win.anyStatusActive || win.sshActive
            || (win.mode === "base" && win.remindersActive)
            || (win.showMedia && mediaController.isPlaying)
            || (win.mode === "base" && win.anySystemIndicatorActive)
            || ((win.mode === "base" || win.mode === "chips" || win.mode === "panel")
              && airpodsIndicator.active)
          anchors.verticalCenter: parent.verticalCenter
          spacing: 4

          // Minimized-pill reminder count: glanceable when away from the
          // expanded pill; clicking it opens the inline Reminders panel.
          Item {
            id: reminderBaseBadgeItem
            visible: win.mode === "base" && win.remindersActive
            width: visible ? reminderBaseBadge.width : 0
            height: 34

            Rectangle {
              id: reminderBaseBadge
              anchors.centerIn: parent
              width: reminderBaseBadgeRow.implicitWidth + 10
              height: 21
              radius: 5
              color: Util.alpha(win.accent, 0.12)
              border.width: 1
              border.color: Util.alpha(win.accent, 0.55)

              Row {
                id: reminderBaseBadgeRow
                anchors.centerIn: parent
                spacing: 3

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: "󰢌"
                  color: win.accent
                  font.family: win.islandFontFamily
                  font.pixelSize: Style.font.bodySmall
                }

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: String(win.reminderCount)
                  color: win.accent
                  font.family: win.islandFontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }
              }
            }
          }

          Item {
            id: minimizedIndicatorItem
            visible: win.mode === "base" && win.anySystemIndicatorActive
            width: visible ? minimizedIndicatorStrip.implicitWidth : 0
            height: 34

            IndicatorStrip {
              id: minimizedIndicatorStrip
              anchors.centerIn: parent
              activeOnly: true
              compact: true
              fontFamily: win.islandFontFamily
              stayAwake: systemIndicators.stayAwake
              dnd: systemIndicators.dnd
              nightLight: systemIndicators.nightLight
              recording: systemIndicators.recording
              vpn: systemIndicators.vpn
              vpnConnected: systemIndicators.vpnConnected
              vpnWarning: win.showVpnWarning
              hoveredKey: ""
            }
          }

          AirpodsIndicator {
            id: airpodsIndicator
            visible: airpodsIndicator.active
              && (win.mode === "base" || win.mode === "chips" || win.mode === "panel")
            width: visible ? implicitWidth : 0
            height: 34
            fontFamily: win.islandFontFamily
            iconColor: win.accent
          }

          Item {
            id: cavaIndicator
            visible: win.showMedia && mediaController.isPlaying
            width: visible ? (mediaController.cavaBarCount * 4 - 2) : 0
            height: 34

            Item {
              id: cavaBarsBox
              anchors.centerIn: parent
              anchors.verticalCenterOffset: -3
              width: parent.width
              height: 16

              Repeater {
                model: mediaController.cavaBarCount

                Rectangle {
                  required property int index
                  readonly property real level: Math.max(0, Math.min(100,
                    Number(mediaController.cavaMiniBars[index] || 0)))
                  x: index * 4
                  width: 2
                  height: Math.max(2, Math.round(cavaBarsBox.height * level / 100))
                  anchors.bottom: parent.bottom
                  radius: 1
                  color: win.accent
                  opacity: 0.86
                  Behavior on height {
                    NumberAnimation { duration: 70; easing.type: Easing.OutQuad }
                  }
                }
              }
            }
          }

          Item {
            id: sshAlertItem
            visible: win.sshActive
            width: visible ? sshAlertBadge.width : 0
            height: 34
            Rectangle {
              id: sshAlertBadge
              anchors.centerIn: parent
              width: Math.ceil(sshAlertText.implicitWidth) + 10
              height: 21
              radius: 3
              color: Util.alpha(win.sshHovered ? "#ff6666" : "#ff4444", 0.12)
              border.width: 1
              border.color: win.sshHovered ? "#ff6666" : "#ff4444"
              Text {
                id: sshAlertText
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: win.sshLabel
                color: win.sshHovered ? "#ff6666" : "#ff4444"
                font.family: win.islandFontFamily
                font.pixelSize: Style.font.body
                font.bold: true
                font.letterSpacing: 0.4
              }
            }
            SequentialAnimation on opacity {
              running: sshAlertItem.visible && Style.duration(1000) > 0
              loops: Animation.Infinite
              NumberAnimation { from: 1.0; to: 0.55; duration: Style.duration(650); easing.type: Easing.InOutQuad }
              NumberAnimation { from: 0.55; to: 1.0; duration: Style.duration(650); easing.type: Easing.InOutQuad }
            }
          }

          Repeater {
            model: win.statusIds
            delegate: IndicatorHost {
              required property string modelData
              widgetId: modelData
              component: win.widgetComponentFor(modelData)
              settings: win.widgetSettingsFor(modelData)
              barHost: chipHost
              onActiveChanged: function(active) { win.setStatusActive(modelData, active) }
            }
          }
        }
      }

      Rectangle {
        anchors.fill: parent
        anchors.leftMargin: -8
        anchors.rightMargin: -8
        anchors.topMargin: -3
        anchors.bottomMargin: -3
        z: -1
        radius: 9
        color: Util.alpha(win.fg, 0.08)
        visible: win.clockHovered && win.mode !== "panel"
      }

    }

    // Live chips: second row of the expanded header.
    Row {
      id: chipsRow
      x: Math.max(0, Math.round((parent.width - (implicitWidth + 6 + 30 + 6 + 30 + 6 + 30 + 6 + 30 + 6 + 30 + 6 + win.cogWidth)) / 2))
      y: win.expandedRow2Y + Math.round((win.expandedRowHeight - height) / 2)
      spacing: 4
      opacity: (win.mode === "chips" || win.mode === "panel") ? 1 : 0
      enabled: win.mode === "chips" || win.mode === "panel"
      Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }

      Repeater {
        model: win.chipIds
        delegate: ChipHost {
          id: chip
          required property string modelData
          widgetId: modelData
          component: win.widgetComponentFor(modelData)
          settings: win.widgetSettingsFor(modelData)
          barHost: chipHost
          displayName: win.widgetNameFor(modelData)
          active: win.isChipOpen(modelData)
            || (win.mode === "panel" && win.inlineViewFor(modelData) === win.panelKey)
          hovered: win.hoverChipId === modelData
          onOpenStateChanged: function(open) { win.setChipOpen(modelData, open) }
        }
      }

      // The right-side media pop-out only exists while the tiled/scrolling
      // top shelf is active. In floating mode that side panel is unavailable,
      // so the expanded pill keeps the media chip as its entry point.
      MediaChip {
        id: mediaChip
        visible: win.showMedia && win.floatingWorkspace
        width: visible ? implicitWidth : 0
        controller: mediaController
        fontFamily: win.islandFontFamily
        hovered: win.hoverChipId === widgetId
        active: win.mode === "panel" && win.panelKey === "media"
      }
    }

    // Notifications history button: between the chips and the timer button.
    Rectangle {
      id: notificationsButton
      x: chipsRow.x + chipsRow.implicitWidth + 6
      y: win.expandedRow2Y + Math.round((win.expandedRowHeight - height) / 2)
      width: 30
      height: 30
      radius: 9
      opacity: (win.mode === "chips" || win.mode === "panel") ? 1 : 0
      enabled: win.mode === "chips" || win.mode === "panel"
      color: (win.notificationsHovered || (win.mode === "panel" && win.panelKey === "notifications"))
        ? Util.alpha(win.fg, 0.14)
        : Util.alpha(win.fg, 0.04)
      border.width: 1
      border.color: win.notificationsHovered
        ? Util.alpha(win.fg, 0.24)
        : Util.alpha(win.fg, 0.08)

      Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
      Behavior on color { ColorAnimation { duration: Style.duration(120) } }

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: win.notifyDnd ? "󰂛" : "󰂚"
        color: (win.notificationsHovered || (win.mode === "panel" && win.panelKey === "notifications"))
          ? win.fg : win.mutedFg
        font.family: win.islandFontFamily
        font.pixelSize: Style.font.title
      }

      Rectangle {
        visible: win.notifyLiveCount > 0
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.rightMargin: 5
        anchors.topMargin: 5
        width: 6
        height: 6
        radius: 3
        color: win.accent
      }
    }

    // Reminders button: pending Omarchy reminders; between the notification
    // bell and the timer button. Always visible in the expanded pill; badge
    // shows the number of queued reminders and opens the inline Reminders panel.
    Rectangle {
      id: remindersButton
      x: chipsRow.x + chipsRow.implicitWidth + 6 + 30 + 6
      y: win.expandedRow2Y + Math.round((win.expandedRowHeight - height) / 2)
      width: 30
      height: 30
      radius: 9
      opacity: (win.mode === "chips" || win.mode === "panel") ? 1 : 0
      enabled: win.mode === "chips" || win.mode === "panel"
      color: (win.remindersHovered || (win.mode === "panel" && win.panelKey === "reminders"))
        ? Util.alpha(win.fg, 0.14)
        : Util.alpha(win.fg, 0.04)
      border.width: 1
      border.color: (win.remindersHovered || (win.mode === "panel" && win.panelKey === "reminders"))
        ? Util.alpha(win.fg, 0.24)
        : Util.alpha(win.fg, 0.08)

      Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
      Behavior on color { ColorAnimation { duration: Style.duration(120) } }

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: "󰢌"
        color: win.remindersActive
          ? win.accent
          : ((win.remindersHovered || (win.mode === "panel" && win.panelKey === "reminders"))
            ? win.fg : win.mutedFg)
        font.family: win.islandFontFamily
        font.pixelSize: Style.font.title
      }

      Rectangle {
        id: reminderCountBadge
        visible: win.reminderCount > 0
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.rightMargin: 1
        anchors.topMargin: 1
        width: Math.max(14, reminderCountText.implicitWidth + 7)
        height: 14
        radius: 7
        color: win.accent
        border.width: 1
        border.color: win.surfaceBg

        Text {
          id: reminderCountText
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: win.reminderCount > 99 ? "99+" : String(win.reminderCount)
          color: win.surfaceBg
          font.family: win.islandFontFamily
          font.pixelSize: Math.max(8, Style.font.caption - 2)
          font.bold: true
        }
      }
    }

    // Timer button: opens the connected inline Timer panel, between reminders and settings.
    Rectangle {
      id: timerButton
      x: chipsRow.x + chipsRow.implicitWidth + 6 + 30 + 6 + 30 + 6
      y: win.expandedRow2Y + Math.round((win.expandedRowHeight - height) / 2)
      width: 30
      height: 30
      radius: 9
      opacity: (win.mode === "chips" || win.mode === "panel") ? 1 : 0
      enabled: win.mode === "chips" || win.mode === "panel"
      color: (win.timerHovered || (win.mode === "panel" && win.panelKey === "timer"))
        ? Util.alpha(win.fg, 0.14)
        : Util.alpha(win.fg, 0.04)
      border.width: 1
      border.color: (win.timerHovered || (win.mode === "panel" && win.panelKey === "timer"))
        ? Util.alpha(win.fg, 0.24)
        : Util.alpha(win.fg, 0.08)

      Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
      Behavior on color { ColorAnimation { duration: Style.duration(120) } }

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: "󰔟"
        color: (win.timerHovered || (win.mode === "panel" && win.panelKey === "timer"))
          ? win.fg : win.mutedFg
        font.family: win.islandFontFamily
        font.pixelSize: Style.font.title
      }
    }

    // OpenCode / Big Pickle stats button: between timer and settings.
    Rectangle {
      id: opencodeButton
      x: chipsRow.x + chipsRow.implicitWidth + 6 + 30 + 6 + 30 + 6 + 30 + 6
      y: win.expandedRow2Y + Math.round((win.expandedRowHeight - height) / 2)
      width: 30
      height: 30
      radius: 9
      opacity: (win.mode === "chips" || win.mode === "panel") ? 1 : 0
      enabled: win.mode === "chips" || win.mode === "panel"
      color: (win.opencodeHovered || (win.mode === "panel" && win.panelKey === "opencode"))
        ? Util.alpha(win.fg, 0.14)
        : Util.alpha(win.fg, 0.04)
      border.width: 1
      border.color: win.opencodeHovered
        ? Util.alpha(win.fg, 0.24)
        : Util.alpha(win.fg, 0.08)

      Behavior on opacity { NumberAnimation { duration: Style.duration(180) } }
      Behavior on color { ColorAnimation { duration: Style.duration(120) } }

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: "OC"
        color: (win.opencodeHovered || (win.mode === "panel" && win.panelKey === "opencode"))
          ? win.fg : win.mutedFg
        font.family: win.islandFontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
      }

      Rectangle {
        visible: win.opencodeAlertVisible
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.rightMargin: 5
        anchors.topMargin: 5
        width: 6
        height: 6
        radius: 3
        color: win.warningFg
      }
    }

    // Palette chooser: opens the inline colour-scheme panel between the
    // OpenCode button and the settings cog.
    Rectangle {
      id: paletteButton
      x: chipsRow.x + chipsRow.implicitWidth + 6 + 30 + 6 + 30 + 6 + 30 + 6 + 30 + 6
      y: win.expandedRow2Y + Math.round((win.expandedRowHeight - height) / 2)
      width: 30
      height: 30
      radius: 9
      opacity: (win.mode === "chips" || win.mode === "panel") ? 1 : 0
      enabled: win.mode === "chips" || win.mode === "panel"
      color: (win.paletteHovered || (win.mode === "panel" && win.panelKey === "palette"))
        ? Util.alpha(win.fg, 0.14)
        : Util.alpha(win.fg, 0.04)
      border.width: 1
      border.color: (win.paletteHovered || (win.mode === "panel" && win.panelKey === "palette"))
        ? Util.alpha(win.fg, 0.24)
        : Util.alpha(win.fg, 0.08)

      Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
      Behavior on color { ColorAnimation { duration: Style.duration(120) } }

      Image {
        anchors.centerIn: parent
        width: 16
        height: 16
        source: Qt.resolvedUrl("palette-icon.svg")
        sourceSize.width: 32
        sourceSize.height: 32
        fillMode: Image.PreserveAspectFit
        smooth: true
        mipmap: true
        scale: win.paletteHovered ? 1.06 : 1
        Behavior on scale { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
      }
    }

    // Settings cog: at the end of the second row with the panel chips.
    Rectangle {
      id: cogButton
      x: chipsRow.x + chipsRow.implicitWidth + 6 + 30 + 6 + 30 + 6 + 30 + 6 + 30 + 6 + 30 + 6
      y: win.expandedRow2Y + Math.round((win.expandedRowHeight - height) / 2)
      width: win.cogWidth
      height: 30
      radius: 9
      opacity: (win.mode === "chips" || win.mode === "panel") ? 1 : 0
      enabled: win.mode === "chips" || win.mode === "panel"
      color: (win.cogHovered || (win.mode === "panel" && win.panelKey === "settings"))
        ? Util.alpha(win.fg, 0.14)
        : Util.alpha(win.fg, 0.04)
      border.width: 1
      border.color: win.cogHovered
        ? Util.alpha(win.fg, 0.24)
        : Util.alpha(win.fg, 0.08)

      Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
      Behavior on color { ColorAnimation { duration: Style.duration(120) } }

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: "󰒓"
        color: win.cogHovered ? win.fg : win.mutedFg
        font.family: win.islandFontFamily
        font.pixelSize: Style.font.title
      }
    }

    // Omarchy notification/status toggles: centered on the first row.
    IndicatorStrip {
      id: indicatorStrip
      visible: win.showSystemIndicators
      x: Math.round((parent.width - width) / 2)
      y: win.expandedTopPad + Math.round((win.expandedRowHeight - height) / 2)
      opacity: (win.mode === "chips" || win.mode === "panel") ? 1 : 0
      enabled: win.showSystemIndicators
        && (win.mode === "chips" || win.mode === "panel")
      fontFamily: win.islandFontFamily
      stayAwake: systemIndicators.stayAwake
      dnd: systemIndicators.dnd
      nightLight: systemIndicators.nightLight
      recording: systemIndicators.recording
      vpn: systemIndicators.vpn
      vpnConnected: systemIndicators.vpnConnected
      vpnWarning: win.showVpnWarning
      hoveredKey: win.indicatorHoverKey
      Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
    }

    // Sidebar mode: with the Omarchy status indicators moved to the left
    // popout, the centered strip spot shows the teletext MU/TH/UR ident.
    TeletextTitle {
      id: teletextTitle
      visible: active
      active: win.showSidebarToggles
        && (win.mode === "chips" || win.mode === "panel")
      x: Math.round((parent.width - width) / 2)
      y: win.expandedTopPad + Math.round((win.expandedRowHeight - height) / 2)
      version: win.pluginVersion
      phosphor: win.accent
      glitchRed: win.urgent
      glitchGreen: Commons.Color.warning
      hovered: win.titleHovered
    }

    // Date right-justified on the first row, bold like the time. Clicking it
    // opens the calendar.
    Rectangle {
      visible: win.dateHovered && win.mode !== "panel" && dateLabel.visible
      x: dateLabel.x - 8
      y: win.expandedTopPad - 3
      width: dateLabel.width + 16
      height: win.expandedRowHeight + 6
      z: -1
      radius: 9
      color: Util.alpha(win.fg, 0.08)
    }

    Text {
      id: dateLabel
      visible: win.mode === "chips" || win.mode === "panel"
      x: Math.round(parent.width - width - 14)
      y: win.expandedTopPad + Math.round((win.expandedRowHeight - height) / 2)
      textFormat: Text.PlainText
      horizontalAlignment: Text.AlignRight
      text: win.expandedDateText
      color: win.fg
      font.family: win.islandFontFamily
      font.pixelSize: Style.font.subtitle
      font.bold: true
      font.letterSpacing: 0.4
      renderType: Text.NativeRendering
    }
      }
    }

    // Thin separator between the pinned expanded pill row and its panel.
    Rectangle {
      id: panelTopDivider
      visible: win.mode === "panel" && win.showDividers
      x: Math.round((surface.width - win.panelWidth) / 2) + 16
      y: win.expandedTopHeight
      width: win.panelWidth - 32
      height: 1
      color: Util.alpha(win.fg, 0.10)
    }

    // Notification capsule: expands the pill to show the latest live
    // notification. Persistent rows stay until dismissed; transient rows shrink
    // away automatically when the notification service expires them.
    Item {
      id: notifyView
      anchors.fill: parent
      opacity: win.mode === "notify" ? 1 : 0
      visible: opacity > 0.01
      enabled: win.mode === "notify"
      Behavior on opacity { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }

      readonly property var row: win.notifyCurrent
      readonly property bool hasRow: win.notifyHasCurrent
      readonly property bool redacted: hasRow && row.redacted === true
      readonly property string summary: {
        if (!hasRow) return ""
        if (redacted) return Commons.I18n.t("notifications.redactedSummary", "Verification notification")
        return String(row.summary || "")
      }
      readonly property string body: {
        if (!hasRow) return ""
        if (redacted) return Commons.I18n.t("notifications.redactedBody", "[redacted]")
        return String(row.body || "")
      }
      readonly property string appName: {
        if (!hasRow) return ""
        var app = String(row.app || row.source || "").trim()
        if (app === "" || app === "notify-send") return "NOTIFICATION"
        if (app === "omarchy-action") return "OMARCHY"
        return app.toUpperCase()
      }
      readonly property string glyph: hasRow ? String(row.glyph || "") : ""
      readonly property string appIcon: hasRow ? String(row.appIcon || "") : ""
      readonly property string iconSource: {
        var icon = appIcon
        if (icon === "") return ""
        if (icon.indexOf("/") === 0) return "file://" + icon
        if (icon.indexOf("file://") === 0 || icon.indexOf("image://") === 0) return icon
        var found = Quickshell.iconPath(icon, true)
        return found ? found : ""
      }
      readonly property string ageText: {
        if (!hasRow) return ""
        var stamp = Number(row.ts || 0) * 1000
        if (!(stamp > 0)) return ""
        var date = new Date(stamp)
        var now = new Date(win.now)
        if (date.toDateString() === now.toDateString())
          return Qt.formatDateTime(date, "HH:mm")
        return Qt.formatDateTime(date, "d MMM HH:mm")
      }
      readonly property color accentColor: win.notifyAccent

      Row {
        id: notifyLayout
        x: 14
        y: 9
        width: win.notifyWidth - 28
        spacing: 10

        Item {
          width: 34
          height: 34

          Rectangle {
            anchors.fill: parent
            radius: 9
            color: Util.alpha(notifyView.accentColor, 0.18)
            border.width: 1
            border.color: Util.alpha(notifyView.accentColor, 0.36)
            visible: notifyView.glyph === "" && notifyImage.status !== Image.Ready

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: notifyView.appName.substring(0, 1)
              color: notifyView.accentColor
              font.family: win.islandFontFamily
              font.pixelSize: Style.font.title
              font.bold: true
            }
          }

          Image {
            id: notifyImage
            anchors.fill: parent
            visible: notifyView.glyph === "" && status === Image.Ready
            source: notifyView.glyph === "" ? notifyView.iconSource : ""
            fillMode: Image.PreserveAspectFit
            sourceSize.width: 34 * Screen.devicePixelRatio
            sourceSize.height: 34 * Screen.devicePixelRatio
            asynchronous: true
          }

          Text {
            anchors.centerIn: parent
            visible: notifyView.glyph !== ""
            textFormat: Text.PlainText
            text: notifyView.glyph
            color: notifyView.accentColor
            font.family: win.islandFontFamily
            font.pixelSize: Style.font.display
          }
        }

        Column {
          id: notifyTextColumn
          width: Math.max(1, notifyLayout.width - 34 - 10 - 46 - 10)
          spacing: 2

          Item {
            width: parent.width
            height: Math.max(appRow.implicitHeight, 14)

            Row {
              id: appRow
              width: parent.width
              spacing: 6

              Text {
                width: Math.max(1, parent.width - (ageLabel.visible ? ageLabel.implicitWidth + 8 : 0)
                  - (codeMark.visible ? codeMark.implicitWidth + 6 : 0))
                textFormat: Text.PlainText
                text: notifyView.appName
                color: notifyView.accentColor
                font.family: win.islandFontFamily
                font.pixelSize: Style.font.caption
                font.letterSpacing: 0.9
                font.bold: true
                elide: Text.ElideRight
              }

              Text {
                id: codeMark
                visible: notifyView.redacted
                textFormat: Text.PlainText
                text: "󰌋"
                color: notifyView.accentColor
                font.family: win.islandFontFamily
                font.pixelSize: Style.font.caption
              }

              Text {
                id: ageLabel
                visible: text !== ""
                textFormat: Text.PlainText
                text: notifyView.ageText
                color: win.mutedFg
                font.family: win.islandFontFamily
                font.pixelSize: Style.font.caption
              }
            }
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: notifyView.summary
            color: win.fg
            font.family: win.islandFontFamily
            font.pixelSize: Style.font.subtitle
            font.bold: true
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
          }

          Text {
            width: parent.width
            visible: notifyView.body !== ""
            textFormat: Text.PlainText
            text: notifyView.body
            color: win.mutedFg
            font.family: win.islandFontFamily
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
          }
        }

        Column {
          width: 46
          spacing: 6

          Rectangle {
            id: notifyCountBadge
            visible: win.notifyBehind > 0
            width: 46
            height: 24
            radius: 12
            color: Util.alpha(notifyView.accentColor, 0.16)
            border.width: 1
            border.color: Util.alpha(notifyView.accentColor, 0.36)

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "+" + win.notifyBehind
              color: notifyView.accentColor
              font.family: win.islandFontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
            }
          }

          Rectangle {
            id: notifyHistoryButton
            width: 46
            height: 26
            radius: 8
            color: win.notifyHistoryHovered
              ? Util.alpha(win.fg, 0.16)
              : Util.alpha(win.fg, 0.07)
            border.width: 1
            border.color: Util.alpha(win.fg, 0.12)

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "󰋚"
              color: win.notifyHistoryHovered ? win.fg : win.mutedFg
              font.family: win.islandFontFamily
              font.pixelSize: Style.font.title
            }
          }
        }
      }
    }

    // Volume / brightness OSD: expands from the pill on media keys.
    Item {
      id: osdContent
      anchors.fill: parent
      opacity: win.mode === "osd" ? 1 : 0
      enabled: win.mode === "osd"
      Behavior on opacity { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }

      Row {
        anchors.centerIn: parent
        spacing: 10

        Text {
          width: 24
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          horizontalAlignment: Text.AlignHCenter
          text: win.osdGlyph
          color: (win.osdKind === "volume" && win.osdMuted)
            ? win.mutedFg
            : win.accent
          font.family: win.islandFontFamily
          font.pixelSize: Style.font.title
        }

        Rectangle {
          id: osdBar
          width: 190
          height: 8
          radius: 4
          anchors.verticalCenter: parent.verticalCenter
          color: Util.alpha(win.fg, 0.14)

          Rectangle {
            id: osdFill
            height: parent.height
            radius: parent.radius
            width: parent.width * Math.max(0, Math.min(1, win.osdValue / 100))
            color: (win.osdKind === "volume" && win.osdMuted)
              ? Util.alpha(win.fg, 0.45)
              : win.accent
            Behavior on width {
              NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
            }
            Behavior on color { ColorAnimation { duration: Style.duration(140) } }
          }
        }

        Text {
          width: 44
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          horizontalAlignment: Text.AlignRight
          text: Math.round(win.osdValue) + "%"
          color: win.fg
          font.family: win.islandFontFamily
          font.pixelSize: Style.font.title
          font.bold: true
        }
      }
    }

    // Panel header title. The expanded pill above stays in place; clicking
    // the active chip again returns to the expanded pill.
    Item {
      id: panelHeader
      x: Math.round((surface.width - win.panelWidth) / 2) + 16
      y: win.expandedTopHeight + 10
      width: win.panelWidth - 32
      height: win.headerHeight
      opacity: win.mode === "panel" ? 1 : 0
      enabled: win.mode === "panel"
      Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }

      Text {
        anchors.left: parent.left
        anchors.leftMargin: 2
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: win.panelTitle
        color: win.mutedFg
        font.family: win.islandFontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 1.2
      }

    }

    // Inline panel content (expands beneath the pinned expanded pill)
    Loader {
      id: panelLoader
      x: Math.round((surface.width - win.panelWidth) / 2) + 16
      y: win.expandedTopHeight + 10 + win.headerHeight + 8
      active: win.panelComponent !== null
      sourceComponent: win.panelComponent
      width: item ? item.implicitWidth : 0
      height: item ? item.implicitHeight : 0
      opacity: win.mode === "panel" && active ? 1 : 0
      enabled: win.mode === "panel"
      Behavior on opacity { NumberAnimation { duration: Style.duration(200); easing.type: Easing.OutCubic } }
    }

    // One interaction layer owns hover and clicks for the whole pill in the
    // base and chips states. It maps the pointer onto the actual clock and
    // chip rects, keeping every module's full surface (including vertical pill
    // padding and inter-chip gaps) interactive. Inline panels disable it so
    // their own controls receive input.
    MouseArea {
      id: pillHit
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      height: win.mode === "panel" ? win.expandedTopHeight : parent.height
      z: 20
      enabled: win.mode !== "osd" && win.opened && !win.surfaceFaded && !win.pillTucked
      hoverEnabled: !win.pillHoverBlocked
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      preventStealing: true
      cursorShape: win.pillHoverBlocked
        ? Qt.ArrowCursor
        : (win.mode === "notify"
          ? Qt.PointingHandCursor
          : ((win.hoverChipId !== "" || win.clockHovered || win.dateHovered
              || win.cogHovered || win.paletteHovered || win.timerHovered || win.remindersHovered
              || win.notificationsHovered || win.opencodeHovered
              || win.indicatorHoverKey !== "" || win.titleHovered)
            ? Qt.PointingHandCursor : Qt.ArrowCursor))

      property real lastX: -1
      property real lastY: -1

      onEntered: {
        lastX = -1
        lastY = -1
        if (win.mode === "osd" || win.pillHoverBlocked) return
        win.onHoverChanged(true)
      }
      onExited: {
        lastX = -1
        lastY = -1
        // Moving down from the pill row into the attached panel leaves this
        // layer but stays inside the surface; surfaceHover governs collapse.
        if (win.mode === "panel") {
          win.clearHover()
          return
        }
        win.clearHover()
        win.onHoverChanged(false)
      }
      onPositionChanged: function(mouse) {
        lastX = mouse.x
        lastY = mouse.y
        if (win.pillHoverBlocked) return
        if (win.mode === "notify") {
          if (!win.pointerInside) win.onHoverChanged(true)
          win.updateHover(mouse.x, mouse.y)
          return
        }
        if (win.mode === "base") {
          if (!win.pointerInside) win.onHoverChanged(true)
          return
        }
        if (win.mode !== "chips" && win.mode !== "panel") return
        if (Date.now() - win.expandedAt >= 120) win.pillMoved = true
        win.updateHover(mouse.x, mouse.y)
      }
      onClicked: function(mouse) {
        if (win.mode === "notify") {
          if (mouse.button === Qt.RightButton) {
            win.dismissCurrentNotification()
          } else if (mouse.button === Qt.LeftButton) {
            if (win.isOverNotifyHistory(mouse.x, mouse.y)) win.openNotificationsHistory()
            else win.activateCurrentNotification()
          }
          return
        }
        if (mouse.button !== Qt.LeftButton) return
        if (win.mode === "base") {
          if (win.isOverRemindersBase(mouse.x, mouse.y)) {
            win.openInline("reminders")
            return
          }
          if (win.cavaRegionContains(mouse.x, mouse.y)) return
          win.toggleWorldTime()
          return
        }
        if (win.mode !== "chips" && win.mode !== "panel") return
        if (win.isOverTeletext(mouse.x, mouse.y)) {
          win.toggleAbout()
          return
        }
        if (win.isOverCog(mouse.x, mouse.y)) {
          win.toggleInline("settings")
          return
        }
        if (win.isOverPaletteButton(mouse.x, mouse.y)) {
          win.toggleInline("palette")
          return
        }
        if (win.isOverTimerButton(mouse.x, mouse.y)) {
          win.toggleTimer()
          return
        }
        if (win.isOverOpenCodeButton(mouse.x, mouse.y)) {
          win.toggleInline("opencode")
          return
        }
        if (win.isOverNotificationsButton(mouse.x, mouse.y)) {
          win.toggleInline("notifications")
          return
        }
        if (win.isOverRemindersButton(mouse.x, mouse.y)) {
          win.toggleInline("reminders")
          return
        }
        var indicatorKey = win.indicatorAt(mouse.x, mouse.y)
        if (indicatorKey !== "") {
          systemIndicators.toggleKey(indicatorKey)
          return
        }
        if (win.cavaRegionContains(mouse.x, mouse.y)) return
        if (win.isOverSsh(mouse.x, mouse.y)) return
        var id = win.chipAt(mouse.x, mouse.y)
        if (id !== "" && win.pillMoved) {
          win.activateChip(id)
          return
        }
        if (win.isOverDate(mouse.x, mouse.y)) {
          win.toggleInline("calendar")
          return
        }
        if (win.isOverTime(mouse.x, mouse.y)) {
          win.toggleWorldTime()
          return
        }
        if (id !== "") win.activateChip(id)
      }
    }
  }

  // Tooltip floating beneath the pill (not in the input mask).
  Rectangle {
    id: tip
    visible: win.tooltipText !== ""
    opacity: visible ? 1 : 0
    x: Math.max(8, Math.min(win.width - width - 8,
      Math.round(surface.x + win.tooltipCenterX - width / 2)))
    y: surface.y + (win.mode === "panel" ? win.expandedTopHeight : surface.height) + 8
    width: Math.min(400, tipText.implicitWidth + 18)
    height: Math.max(26, tipText.implicitHeight + 12)
    radius: 9
    color: win.surfaceBg
    border.width: 1
    border.color: win.surfaceBorder

    Behavior on opacity { NumberAnimation { duration: Style.duration(120) } }

    Text {
      id: tipText
      anchors.centerIn: parent
      width: Math.min(implicitWidth, 382)
      textFormat: Text.PlainText
      text: win.tooltipText
      color: win.fg
      font.family: win.islandFontFamily
      font.pixelSize: Style.font.caption
      font.letterSpacing: (win.tooltipIsSsh || win.tooltipIsMedia) ? 0.3 : 0.4
      horizontalAlignment: (win.tooltipIsSsh || win.tooltipIsMedia) ? Text.AlignLeft : Text.AlignHCenter
      lineHeight: 1.15
      wrapMode: Text.Wrap
    }
  }
}
