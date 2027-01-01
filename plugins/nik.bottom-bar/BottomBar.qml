import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons

// Full-width bottom info bar. It reserves a 10px exclusive strip at the bottom
// of the screen and slides up to barHeight on hover without resizing windows.
Item {
  id: root

  property var shell: null
  property var manifest: null

  readonly property int stripHeight: 10
  readonly property int barHeight: 34
  readonly property int sideWidth: 10
  readonly property int cornerRadius: 10
  readonly property string home: Quickshell.env("HOME")
  readonly property string stocksScript: decodeURIComponent(
    Qt.resolvedUrl("stocks-data.sh").toString().replace(/^file:\/\//, ""))

  // Match the Dynamic Island's flat chrome so pill, shelf, side bars and dock
  // are all exactly one colour.
  readonly property color bgColor: "#000000"
  readonly property color fg: Commons.Color.popups.text
  readonly property color labelColor: Commons.Color.accent
  readonly property color faint: Util.alpha(Commons.Color.popups.text, 0.30)
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: Commons.Color.urgent
  property string configuredFontFamily: ""
  readonly property string fontFamily: configuredFontFamily !== "" ? configuredFontFamily : Style.font.family

  // ---- Hyprland workspaces (first left dock module) -----------------------
  readonly property int workspaceSlots: 10
  readonly property real workspaceBarWidth: 18
  readonly property real workspaceBarGap: 4
  readonly property int workspaceVisibleBars: 5
  readonly property real workspaceVisibleWidth: root.workspaceVisibleBars
    * root.workspaceBarWidth + (root.workspaceVisibleBars - 1) * root.workspaceBarGap
  property int workspaceRevision: 0
  readonly property var workspaceMonitor: {
    var screen = win ? win.screen : null
    return screen ? Hyprland.monitorFor(screen) : Hyprland.focusedMonitor
  }
  readonly property string workspaceMonitorName: workspaceMonitor
    ? String(workspaceMonitor.name || "") : ""
  property var workspaceBlocks: ({})
  readonly property int workspaceBlock: {
    var block = root.workspaceBlocks[root.workspaceMonitorName]
    if (block !== undefined) return block
    var active = root.activeWorkspaceId()
    return active > 0 ? root.workspaceBlockOf(active) : 0
  }

  function readWorkspaceBlocks(raw) {
    var next = {}
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var fields = lines[i].split("\t")
      if (fields.length >= 3 && fields[1] !== "")
        next[fields[1]] = parseInt(fields[0], 10)
    }
    root.workspaceBlocks = next
  }

  FileView {
    id: workspaceBlocksFile
    path: (Quickshell.env("XDG_STATE_HOME")
      || (Quickshell.env("HOME") + "/.local/state"))
      + "/omarchy/monitors/workspaces"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.readWorkspaceBlocks(text())
    onLoadFailed: root.readWorkspaceBlocks("")
  }

  function workspaceBlockOf(id) {
    return Math.floor((id - 1) / root.workspaceSlots)
  }

  function workspaceSlotOf(id) {
    return (id - 1) % root.workspaceSlots + 1
  }

  function activeWorkspaceId() {
    return root.workspaceMonitor && root.workspaceMonitor.activeWorkspace
      ? root.workspaceMonitor.activeWorkspace.id : -1
  }

  function workspaceById(id) {
    var values = Hyprland.workspaces ? Hyprland.workspaces.values : []
    for (var i = 0; i < values.length; i++) {
      if (values[i].id === id) return values[i]
    }
    return null
  }

  readonly property int workspaceActiveIndex: {
    root.workspaceRevision
    var ids = root.workspaceIds()
    var idx = ids.indexOf(root.activeWorkspaceId())
    return idx >= 0 ? idx : 0
  }

  function workspaceIds() {
    root.workspaceRevision
    var base = root.workspaceBlock * root.workspaceSlots
    var ids = []
    for (var slot = 1; slot <= root.workspaceSlots; slot++)
      ids.push(base + slot)
    var guests = []
    var values = Hyprland.workspaces ? Hyprland.workspaces.values : []
    for (var i = 0; i < values.length; i++) {
      var id = values[i].id
      if (id <= 0) continue
      if (root.workspaceBlockOf(id) === root.workspaceBlock) {
        if (ids.indexOf(id) === -1) ids.push(id)
      } else if (values[i].monitor
          && values[i].monitor.name === root.workspaceMonitorName) {
        guests.push(id)
      }
    }
    ids.sort(function(a, b) { return a - b })
    guests.sort(function(a, b) { return a - b })
    return ids.concat(guests)
  }

  function focusWorkspace(id) {
    if (root.workspaceBlockOf(id) === root.workspaceBlock) {
      Hyprland.dispatch("o.workspaces.focus(" + root.workspaceSlotOf(id)
        + ", \"" + root.workspaceMonitorName + "\")")
    } else {
      Hyprland.dispatch("hl.dsp.focus({ workspace = \"" + id + "\" })")
    }
  }

  Connections {
    id: workspaceHyprConnections
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      if (name === "workspacev2" || name === "workspace"
          || name === "moveworkspacev2" || name === "changeworkspaceid"
          || name === "createworkspacev2" || name === "destroyworkspacev2"
          || name === "focusedmonv2" || name === "monitoraddedv2"
          || name === "monitorremovedv2") {
        root.workspaceRevision++
        Hyprland.refreshMonitors()
        Hyprland.refreshWorkspaces()
      }
    }
  }

  property bool dockLocked: false
  property bool dockStocksOn: true
  property bool dockSysOn: true
  property bool dockMediaOn: true
  property bool dockWeatherOn: true
  property bool dockHomelabOn: true
  property bool dockDustOn: true
  property bool dockCavaOn: true
  property bool dockAutoCycle: false
  property bool sidebarToggles: false
  property bool glitchEffects: true

  // ---- critical dock alerts ------------------------------------------------
  readonly property color alertRed: "#ff4444"
  readonly property string alertSoundPath: root.home
    + "/.config/omarchy/plugins/nik.bottom-bar/sounds/mother6.wav"
  property int alertSeq: 0
  property var alertQueue: []
  property var activeAlert: null
  property bool alertVisible: false
  readonly property bool alertDotVisible: root.alertQueue.length > 0
  property real alertDotPulse: 1
  property var sshSeenPeers: ({})
  property bool sshBaselineReady: false
  property int netFailRun: 0
  property bool netOutageAlerted: false
  property string vpnMonState: ""
  property bool vpnWasConnected: false
  property bool vpnDropAlerted: false
  property int vpnFailRun: 0
  property int vpnConnectedRun: 0
  property double vpnLastAlertAt: 0
  property bool batteryLowAlerted: false
  property bool lidClosed: false
  property double resumeGraceUntil: 0
  property double lastHeartbeatMs: Date.now()
  readonly property int resumeGraceMs: 20000

  function resetAlertBaselines() {
    root.netFailRun = 0
    root.netOutageAlerted = false
    root.vpnDropAlerted = false
    root.vpnFailRun = 0
    root.vpnConnectedRun = 0
    root.sshSeenPeers = ({})
    root.sshBaselineReady = false
  }

  function beginNetworkGrace(ms) {
    var span = ms === undefined ? root.resumeGraceMs : Number(ms)
    if (!isFinite(span) || span < 0) span = root.resumeGraceMs
    root.resumeGraceUntil = Date.now() + span
    root.resetAlertBaselines()
  }

  function handleSystemResume(now) {
    var t = Number(now)
    if (!isFinite(t) || t <= 0) t = Date.now()
    root.lastHeartbeatMs = t
    root.beginNetworkGrace(root.resumeGraceMs)
  }

  function networkAlertsSuppressed() {
    var now = Date.now()
    if (now - root.lastHeartbeatMs > 3000) root.handleSystemResume(now)
    return root.lidClosed || now < root.resumeGraceUntil
  }

  function triggerAlert(text, key) {
    var entry = {
      id: root.alertSeq + 1,
      key: String(key || ""),
      text: String(text || "ALERT").toUpperCase(),
      ts: Date.now()
    }
    root.alertSeq = entry.id
    var q = root.alertQueue.slice()
    q.push(entry)
    if (q.length > 8) q = q.slice(q.length - 8)
    root.alertQueue = q
    root.showAlert(entry, true)
  }

  function showAlert(entry, withSound) {
    if (!entry) return
    root.activeAlert = entry
    root.alertVisible = true
    alertAutoTimer.restart()
    if (withSound) root.playAlertSound()
  }

  function reopenAlertFromDot() {
    if (root.alertQueue.length === 0) return
    root.showAlert(root.alertQueue[root.alertQueue.length - 1], false)
  }

  function dismissActiveAlert() {
    if (!root.activeAlert) {
      root.alertVisible = false
      alertAutoTimer.stop()
      return
    }
    var id = root.activeAlert.id
    var q = []
    for (var i = 0; i < root.alertQueue.length; i++) {
      if (root.alertQueue[i].id !== id) q.push(root.alertQueue[i])
    }
    root.alertQueue = q
    root.activeAlert = null
    root.alertVisible = false
    alertAutoTimer.stop()
  }

  function clearAllAlerts() {
    root.alertQueue = []
    root.activeAlert = null
    root.alertVisible = false
    alertAutoTimer.stop()
  }

  function autoDismissAlert() {
    root.alertVisible = false
    root.activeAlert = null
  }

  function playAlertSound() {
    Quickshell.execDetached(["pw-play", "--volume", "0.62", "--media-role=event",
      root.alertSoundPath])
  }

  function checkBatteryAlert() {
    if (!root.batteryPresent || root.batteryPercent < 0) return
    if (root.batteryPercent >= 10) {
      root.batteryLowAlerted = false
      return
    }
    if (!root.batteryLowAlerted) {
      root.batteryLowAlerted = true
      root.triggerAlert("BATTERY LOW · " + Math.round(root.batteryPercent) + "%", "battery")
    }
  }
  property string centerGroup: "stocks"
  property string centerAnimFrom: ""
  property string centerSettledGroup: ""
  property real centerAnimProgress: 1
  property bool centerAnimReady: false
  readonly property var enabledCenterGroups: {
    var out = []
    if (root.dockStocksOn) out.push("stocks")
    if (root.dockSysOn) out.push("sys")
    if (root.dockMediaOn) out.push("media")
    if (root.dockWeatherOn) out.push("weather")
    if (root.dockDustOn) out.push("dust")
    if (root.dockCavaOn) out.push("cava")
    return out
  }
  readonly property string activeCenterGroup: {
    // Music playback owns the center slot: force the cava visualizer over any
    // selected/cycled module until playback stops or pauses.
    if (root.mediaPlaying) return "cava"
    var list = root.enabledCenterGroups
    if (list.length === 0) return ""
    return list.indexOf(root.centerGroup) >= 0 ? root.centerGroup : list[0]
  }
  onDockStocksOnChanged: root.normalizeCenterGroup()
  onDockSysOnChanged: root.normalizeCenterGroup()
  onDockMediaOnChanged: root.normalizeCenterGroup()
  onDockWeatherOnChanged: root.normalizeCenterGroup()
  onDockHomelabOnChanged: root.normalizeCenterGroup()
  onDockDustOnChanged: root.normalizeCenterGroup()
  onDockCavaOnChanged: root.normalizeCenterGroup()
  onActiveCenterGroupChanged: root.handleCenterGroupChange()
  property bool hoverRevealed: false
  property string panelKey: ""
  property string lastPanelKey: ""
  property real panelReveal: 0
  readonly property string panelDisplayKey: root.panelKey !== "" ? root.panelKey : root.lastPanelKey
  readonly property bool revealed: dockLocked || hoverRevealed || panelKey !== ""
  // Same liquid push/pull as the left popout: OutBack swells upward with a
  // slight overshoot when opened; InBack bulges once more before slipping
  // back into the dock when the pointer leaves. Driven explicitly so the
  // curve is chosen synchronously with the open/close direction rather than
  // via a Behavior whose ternary can read the previous panelKey value.
  NumberAnimation {
    id: panelRevealAnim
    target: root
    property: "panelReveal"
    duration: 360
    easing.type: Easing.OutBack
    easing.overshoot: 1.7
  }
  function animatePanelReveal(opening) {
    panelRevealAnim.stop()
    var fromValue = root.panelReveal
    panelRevealAnim.from = fromValue
    panelRevealAnim.to = opening ? 1 : 0
    if (opening && fromValue >= 0.98) {
      // Reversing out of a closing bulge (or already essentially open):
      // settle straight home instead of launching a fresh full bounce.
      panelRevealAnim.duration = 220
      panelRevealAnim.easing.type = Easing.OutCubic
    } else if (opening) {
      panelRevealAnim.duration = 360
      panelRevealAnim.easing.type = Easing.OutBack
      panelRevealAnim.easing.overshoot = 1.7
    } else {
      panelRevealAnim.duration = 300
      panelRevealAnim.easing.type = Easing.InBack
      panelRevealAnim.easing.overshoot = 1.6
    }
    panelRevealAnim.start()
  }
  onPanelKeyChanged: {
    if (root.panelKey !== "") {
      root.lastPanelKey = root.panelKey
      if (panelRevealAnim.running && panelRevealAnim.to === 1) {
        // Already opening; let the in-flight swell finish while the card
        // swaps to the newly hovered module.
      } else if (panelRevealAnim.to === 0 && panelRevealAnim.running
          || root.panelReveal < 0.999 || root.panelReveal > 1.001) {
        root.animatePanelReveal(true)
      } else {
        root.panelReveal = 1
      }
    } else {
      if (panelRevealAnim.running && panelRevealAnim.to === 0) {
        // Already collapsing; don't restart and re-bulge it.
      } else if (root.panelReveal > 0.001) {
        root.animatePanelReveal(false)
      } else {
        panelRevealAnim.stop()
        root.panelReveal = 0
      }
    }
  }
  readonly property bool floatingMode: root.workspaceMode === "floating"
  readonly property int hiddenHeight: root.floatingMode ? 0 : root.stripHeight
  readonly property int barVisibleHeight: root.revealed ? root.barHeight : root.hiddenHeight
  readonly property int wakeHeight: 10
  readonly property int dockVisibleHeight: root.revealed ? root.barHeight : root.stripHeight
  property string workspaceMode: "dwindle"
  property int topInset: 0
  property string weatherPlace: "Dereham"
  property string weatherTemp: "—"
  property string weatherFeels: "—"
  property string weatherHumidity: "—"
  property string weatherWind: "—"
  property string weatherPrecip: "—"
  property string weatherHigh: "—"
  property string weatherLow: "—"
  property string weatherPop: "—"
  property string weatherSunrise: "—"
  property string weatherSunset: "—"
  property string weatherDaylight: "—"
  property string weatherDaylightDelta: "—"
  property real hddFreePct: -1
  property real hddFreeTb: -1
  property string weatherPressure: "—"
  property real weatherTempC: NaN
  property int weatherCode: -1
  property bool weatherWarningActive: false
  property int weatherWarningCount: 0
  property string weatherWarningLevel: ""
  property string weatherWarningHeadline: ""
  property real uptimeSec: -1
  readonly property string uptimeText: root.uptimeSec >= 0 ? root.formatUptime(root.uptimeSec) : "—"
  property bool mediaHasMedia: false
  property bool mediaIsMusic: false
  property string mediaTitle: ""
  property string mediaArtist: ""
  property string mediaIdentity: ""
  property string mediaAlbum: ""
  property string mediaArtUrl: ""
  property real mediaPosition: 0
  property real mediaLength: 0
  property bool mediaCanNext: false
  property bool mediaCanPrevious: false
  property bool mediaCanToggle: false
  property real ramPercent: 0
  property string ramText: "—"
  property string ramUsed: "—"
  property string ramTotal: "—"
  property string ramAvailable: "—"
  property string ramSwapUsed: "—"
  property string ramSwapTotal: "—"
  property string lanIp: "—"
  property string lanIface: "—"
  property string lanPrefix: ""
  property string lanGateway: "—"
  property string wanIp: "—"
  property string wanRegion: ""
  property bool wanViaVpn: false
  readonly property string wanText: {
    if (root.wanIp === "" || root.wanIp === "—") return "—"
    if (root.wanViaVpn && root.wanRegion !== "")
      return root.wanIp + " (" + root.wanRegion + ")"
    return root.wanIp
  }
  property bool mediaPlaying: false
  property var quotes: []
  property var stockBuffer: []
  property var pingSamples: []
  property real netSparkMid: 0
  property real netSparkSpan: 20
  property var cavaBars: []
  property var cavaWaveBars: []
  property bool rightPopoutCavaOpen: false
  property real tickerOffset: 0

  readonly property int maxLatencySamples: 28
  readonly property int cavaBarCount: 64
  readonly property int cavaChannelBars: 32
  readonly property int cavaLabelInset: 12
  readonly property bool cavaActive: root.mediaPlaying && (root.rightPopoutCavaOpen
    || (root.revealed
      && (root.activeCenterGroup === "media" || root.activeCenterGroup === "cava")))
  readonly property string cavaConfigPath: decodeURIComponent(
    Qt.resolvedUrl("cava.conf").toString().replace(/^file:\/\//, ""))
  readonly property string cavaWaveConfigPath: decodeURIComponent(
    Qt.resolvedUrl("cava-wave.conf").toString().replace(/^file:\/\//, ""))
  readonly property bool cavaWaveActive: root.mediaPlaying && root.rightPopoutCavaOpen
    && rightPopout.cavaVisualization === "waveform"
  readonly property int panelGap: 8
  readonly property int panelOverflow: 250
  readonly property real panelWidth: {
    switch (root.panelDisplayKey) {
    case "temp": return 252
    case "bat": return 400
    case "ram": return 204
    case "net": return 214
    case "lan": return 260
    default: return 214
    }
  }
  readonly property Item activePanelSlot: {
    switch (root.panelDisplayKey) {
    case "temp": return tempSlot
    case "bat": return batPart
    case "ram": return ramPart
    case "net": return netSlot
    case "lan": return lanSlot
    default: return null
    }
  }
  readonly property real panelCenterX: {
    var w = win && win.width ? win.width : 1536
    var slot = root.activePanelSlot
    if (!slot) return w / 2
    var p = slot.mapToItem(bar, 0, 0)
    return Math.max(0, Math.min(w, p.x + slot.width / 2))
  }
  readonly property real panelX: {
    var w = win && win.width ? win.width : 1536
    return Math.max(12, Math.min(root.panelCenterX - root.panelWidth / 2,
      w - root.panelWidth - 12))
  }
  readonly property string weatherCondition: root.weatherConditionFor(root.weatherCode)
  readonly property var netStats: {
    var list = root.pingSamples || []
    var valid = 0, fails = 0, sum = 0, minV = Infinity, maxV = -Infinity
    for (var i = 0; i < list.length; i++) {
      var n = Number(list[i])
      if (!isFinite(n) || n < 0) { fails++; continue }
      valid++
      sum += n
      if (n < minV) minV = n
      if (n > maxV) maxV = n
    }
    var last = list.length > 0 ? Number(list[list.length - 1]) : -1
    return {
      total: list.length,
      valid: valid,
      fails: fails,
      last: isFinite(last) ? last : -1,
      avg: valid > 0 ? sum / valid : -1,
      min: valid > 0 ? minV : -1,
      max: valid > 0 ? maxV : -1,
      loss: list.length > 0 ? fails * 100 / list.length : 0
    }
  }
  readonly property var battery: UPower.displayDevice
  readonly property bool batteryPresent: !!(battery && battery.isPresent)
  property var batteryInfo: ({})
  property var batterySys: ({
    powerW: -1, voltageV: -1, currentA: -1,
    energyNowWh: -1, energyFullWh: -1, energyDesignWh: -1,
    technology: "", model: "", manufacturer: ""
  })
  property var batteryProfiles: []
  property string activeBatteryProfile: ""
  readonly property real batteryPercent: {
    if (!batteryPresent) return -1
    var v = Number(battery.percentage) * 100
    return isFinite(v) ? v : -1
  }
  readonly property real batteryFraction: Math.max(0, Math.min(1, root.batteryPercent / 100))
  readonly property bool batteryCharging: {
    if (!batteryPresent) return false
    var st = battery.state
    return st === UPowerDeviceState.Charging
      || st === UPowerDeviceState.FullyCharged
      || st === UPowerDeviceState.PendingCharge
  }
  readonly property bool tempLow: isFinite(root.weatherTempC) && root.weatherTempC < 3
  readonly property bool batteryLow: batteryPresent && batteryPercent >= 0 && batteryPercent < 15
  onBatteryPercentChanged: root.checkBatteryAlert()
  onBatteryPresentChanged: root.checkBatteryAlert()
  readonly property bool ramHigh: root.ramPercent > 60
  readonly property bool netOnline: root.pingSamples.length === 0
    || Number(root.pingSamples[root.pingSamples.length - 1]) >= 0
  readonly property string batteryText: {
    if (!batteryPresent) return "—"
    var pct = batteryPercent < 0 ? "—" : Math.round(batteryPercent) + "%"
    return batteryCharging ? pct + "+" : pct
  }
  readonly property string batteryGlyph: {
    if (!batteryPresent) return ""
    var idx = Math.max(0, Math.min(9, Math.floor(root.batteryFraction * 10)))
    var chargingIcons = ["󰢜", "󰂆", "󰂇", "󰂈", "󰢝", "󰂉", "󰢞", "󰂊", "󰂋", "󰂅"]
    var defaultIcons = ["󰁺", "󰁻", "󰁼", "󰁽", "󰁾", "󰁿", "󰂀", "󰂁", "󰂂", "󰁹"]
    if (root.battery.state === UPowerDeviceState.FullyCharged) return "󰂅"
    if (root.batteryCharging) return chargingIcons[idx]
    return defaultIcons[idx]
  }
  readonly property string batteryStateLabel: {
    if (!batteryPresent) return "No battery"
    var st = battery.state
    if (st === UPowerDeviceState.Charging) return "Charging"
    if (st === UPowerDeviceState.FullyCharged) return "Fully charged"
    if (st === UPowerDeviceState.Discharging) return "Discharging"
    if (st === UPowerDeviceState.PendingCharge) return "Pending charge"
    return "Not charging"
  }
  readonly property string batteryTimeLabel: root.batteryCharging ? "TIME TO FULL" : "TIME LEFT"
  readonly property string batteryTimeText: {
    if (!batteryPresent) return "—"
    var st = battery.state
    if (st === UPowerDeviceState.Charging) return root.formatDuration(battery.timeToFull)
    if (st === UPowerDeviceState.Discharging) return root.formatDuration(battery.timeToEmpty)
    return "—"
  }
  readonly property string batteryPowerText: {
    if (!batteryPresent) return "—"
    var rate = Number(root.batterySys.powerW)
    if (!isFinite(rate) || rate < 0) rate = Number(battery.changeRate)
    if (!isFinite(rate) || Math.abs(rate) < 0.001) return "—"
    return Math.abs(rate).toFixed(1) + " W"
  }
  readonly property string batteryEnergyText: {
    var nowWh = Number(root.batterySys.energyNowWh)
    var fullWh = Number(root.batterySys.energyFullWh)
    if (isFinite(nowWh) && nowWh >= 0 && isFinite(fullWh) && fullWh > 0)
      return nowWh.toFixed(1) + " / " + fullWh.toFixed(1) + " Wh"
    if (!batteryPresent) return "—"
    var energy = Number(battery.energy)
    var cap = Number(battery.energyCapacity)
    if (!isFinite(energy) || !isFinite(cap) || cap <= 0) return "—"
    return energy.toFixed(1) + " / " + cap.toFixed(1) + " Wh"
  }
  readonly property string batteryElectricalText: {
    var parts = []
    var v = Number(root.batterySys.voltageV)
    var a = Number(root.batterySys.currentA)
    if (isFinite(v) && v > 0) parts.push(v.toFixed(2) + " V")
    if (isFinite(a) && a >= 0) parts.push(a.toFixed(2) + " A")
    return parts.length > 0 ? parts.join(" · ") : "—"
  }
  readonly property string batteryHealthText: {
    var health = String(root.batteryInfo.health || "")
    if (health !== "") return health
    var fullWh = Number(root.batterySys.energyFullWh)
    var designWh = Number(root.batterySys.energyDesignWh)
    if (isFinite(fullWh) && fullWh > 0 && isFinite(designWh) && designWh > 0)
      return Math.round(fullWh / designWh * 100) + "%"
    return "—"
  }
  readonly property bool batteryHealthLow: {
    var n = parseInt(root.batteryHealthText, 10)
    return isFinite(n) && n > 0 && n < 80
  }
  readonly property string batteryCapacityText: {
    var fullWh = Number(root.batterySys.energyFullWh)
    var designWh = Number(root.batterySys.energyDesignWh)
    if (isFinite(fullWh) && fullWh > 0 && isFinite(designWh) && designWh > 0)
      return fullWh.toFixed(1) + " / " + designWh.toFixed(1) + " Wh"
    return String(root.batteryInfo.size || "—")
  }
  readonly property string batteryCyclesText: {
    var cycles = String(root.batteryInfo.cycles || "")
    return cycles !== "" ? cycles : "—"
  }
  readonly property string batteryChemistryText: {
    var tech = String(root.batterySys.technology || "")
    return tech !== "" ? tech : "—"
  }
  readonly property string batteryLimitText: {
    if (String(root.batteryInfo.limit_supported || "") !== "1") return "—"
    var end = String(root.batteryInfo.limit_end || "")
    var state = String(root.batteryInfo.limit_state || "").toLowerCase()
    var mode = String(root.batteryInfo.limit_mode || "")
    var text = end !== "" ? end + "%" : "—"
    if (mode !== "") text += " · " + mode.toUpperCase()
    if (state !== "") text += " · " + state.toUpperCase()
    return text
  }
  readonly property string batteryModelLabel: {
    var model = String(root.batterySys.model || "").trim()
    var maker = String(root.batterySys.manufacturer || "").trim()
    if (model === "" && maker === "") return "—"
    if (maker !== "" && model !== "") return maker + " " + model
    return model !== "" ? model : maker
  }
  readonly property string batteryProfileText: {
    var profile = String(root.activeBatteryProfile || "")
    if (profile === "") return "—"
    return profile.charAt(0).toUpperCase() + profile.slice(1)
  }

  function parseBatteryStatus(raw) {
    var next = {}
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var idx = lines[i].indexOf("\t")
      if (idx <= 0) continue
      next[lines[i].substring(0, idx)] = lines[i].substring(idx + 1).trim()
    }
    return next
  }

  function parseBatteryUevent(raw) {
    var map = {}
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i].trim()
      if (!line) continue
      var idx = line.indexOf("=")
      if (idx <= 0) continue
      map[line.substring(0, idx)] = line.substring(idx + 1).trim()
    }
    function num(key) {
      var v = parseFloat(map[key])
      return isFinite(v) ? v : -1
    }
    function text(key) {
      return map[key] === undefined ? "" : String(map[key]).slice(0, 64)
    }
    var voltageMicro = num("POWER_SUPPLY_VOLTAGE_NOW")
    var powerMicro = num("POWER_SUPPLY_POWER_NOW")
    var currentMicro = num("POWER_SUPPLY_CURRENT_NOW")
    var energyNowMicro = num("POWER_SUPPLY_ENERGY_NOW")
    var energyFullMicro = num("POWER_SUPPLY_ENERGY_FULL")
    var energyDesignMicro = num("POWER_SUPPLY_ENERGY_FULL_DESIGN")
    var powerW = -1
    if (powerMicro >= 0) {
      powerW = Math.abs(powerMicro) / 1000000
    } else if (currentMicro >= 0 && voltageMicro > 0) {
      powerW = Math.abs(currentMicro * voltageMicro) / 1000000000000
    }
    var currentA = -1
    if (currentMicro >= 0) {
      currentA = Math.abs(currentMicro) / 1000000
    } else if (powerW >= 0 && voltageMicro > 0) {
      currentA = powerW / (voltageMicro / 1000000)
    }
    return {
      powerW: powerW,
      voltageV: voltageMicro > 0 ? voltageMicro / 1000000 : -1,
      currentA: currentA,
      energyNowWh: energyNowMicro >= 0 ? energyNowMicro / 1000000 : -1,
      energyFullWh: energyFullMicro >= 0 ? energyFullMicro / 1000000 : -1,
      energyDesignWh: energyDesignMicro >= 0 ? energyDesignMicro / 1000000 : -1,
      technology: text("POWER_SUPPLY_TECHNOLOGY"),
      model: text("POWER_SUPPLY_MODEL_NAME"),
      manufacturer: text("POWER_SUPPLY_MANUFACTURER")
    }
  }

  function parseBatteryProfiles(raw) {
    var list = []
    var active = ""
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i].trim()
      if (!line) continue
      var parts = line.split("\t")
      if (parts[0]) list.push(parts[0])
      if (parts[1] === "1") active = parts[0]
    }
    root.batteryProfiles = list
    root.activeBatteryProfile = active
  }

  function refreshBatteryPanel() {
    if (!dockBatteryStatusProc.running) dockBatteryStatusProc.running = true
    if (!dockBatterySysProc.running) dockBatterySysProc.running = true
    if (!dockBatteryProfilesProc.running) dockBatteryProfilesProc.running = true
  }

  Timer {
    id: dockBatteryTimer
    interval: 5000
    repeat: true
    running: root.panelKey === "bat"
    triggeredOnStart: true
    onTriggered: root.refreshBatteryPanel()
  }

  Process {
    id: dockBatteryStatusProc
    command: ["omarchy-battery-status", "--shell"]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parsed = root.parseBatteryStatus(text)
        if (Object.keys(parsed).length > 0) root.batteryInfo = parsed
      }
    }
    stderr: StdioCollector { waitForEnd: true }
  }

  Process {
    id: dockBatterySysProc
    command: ["sh", "-c",
      "for d in /sys/class/power_supply/BAT*; do " +
      "[ -r \"$d/uevent\" ] || continue; cat \"$d/uevent\"; break; done"
    ]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.batterySys = root.parseBatteryUevent(text)
    }
    stderr: StdioCollector { waitForEnd: true }
  }

  Process {
    id: dockBatteryProfilesProc
    command: ["omarchy-powerprofiles-list", "--active-state"]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.parseBatteryProfiles(text)
    }
    stderr: StdioCollector { waitForEnd: true }
  }

  function formatDuration(seconds) {
    var s = Number(seconds)
    if (!isFinite(s) || s <= 0) return "—"
    var mins = Math.round(s / 60)
    var h = Math.floor(mins / 60)
    var m = mins % 60
    return h > 0 ? h + "h " + m + "m" : m + "m"
  }

  function formatUptime(seconds) {
    var s = Number(seconds)
    if (!isFinite(s) || s < 0) return "—"
    var total = Math.floor(s)
    var days = Math.floor(total / 86400)
    var hours = Math.floor((total % 86400) / 3600)
    var mins = Math.floor((total % 3600) / 60)
    if (days > 0) return days + "d " + hours + "h"
    if (hours > 0) return hours + "h " + mins + "m"
    return mins + "m"
  }

  function formatClockTime(seconds) {
    var n = Number(seconds)
    if (!isFinite(n) || n < 0) return "0:00"
    var total = Math.floor(n)
    var h = Math.floor(total / 3600)
    var m = Math.floor((total % 3600) / 60)
    var s = total % 60
    if (h > 0) return h + ":" + (m < 10 ? "0" : "") + m + ":" + (s < 10 ? "0" : "") + s
    return m + ":" + (s < 10 ? "0" : "") + s
  }

  function clockFromIso(raw) {
    var m = /T(\d{2}:\d{2})/.exec(String(raw || ""))
    return m ? m[1] : "—"
  }

  function daylightMinutes(riseRaw, setRaw) {
    var r = /T(\d{2}):(\d{2})/.exec(String(riseRaw || ""))
    var s = /T(\d{2}):(\d{2})/.exec(String(setRaw || ""))
    if (!r || !s) return NaN
    var rise = parseInt(r[1], 10) * 60 + parseInt(r[2], 10)
    var set = parseInt(s[1], 10) * 60 + parseInt(s[2], 10)
    var diff = set - rise
    if (diff < 0) diff += 24 * 60
    return diff
  }

  function daylightBetween(riseRaw, setRaw) {
    var diff = daylightMinutes(riseRaw, setRaw)
    if (!isFinite(diff)) return "—"
    var h = Math.floor(diff / 60)
    var m = diff % 60
    return h + "h " + m + "m"
  }

  function daylightDelta(prevRise, prevSet, rise, set) {
    var a = daylightMinutes(prevRise, prevSet)
    var b = daylightMinutes(rise, set)
    if (!isFinite(a) || !isFinite(b)) return "—"
    var d = b - a
    if (d === 0) return "0m"
    var sign = d > 0 ? "+" : "-"
    var abs = Math.abs(d)
    var h = Math.floor(abs / 60)
    var m = abs % 60
    return sign + (h > 0 ? h + "h " + m + "m" : m + "m")
  }

  function formatFreeTb(tb) {
    if (!isFinite(tb) || tb < 0) return "—"
    return tb.toFixed(2) + " TB"
  }

  function storageValue(pct, tb) {
    if (!(pct >= 0) || !(tb >= 0)) return "—"
    return Math.round(pct) + "% FREE · " + root.formatFreeTb(tb)
  }

  function parseStorage(raw) {
    root.hddFreePct = -1
    root.hddFreeTb = -1
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var line = String(lines[i] || "").trim()
      if (!line) continue
      var parts = line.split("|")
      if (parts.length < 4) continue
      var path = String(parts[0] || "").trim()
      var size = Number(parts[1])
      var avail = Number(parts[2])
      var mnt = String(parts[3] || "").trim()
      if (!isFinite(size) || size <= 0 || !isFinite(avail)) continue
      var pct = Math.max(0, Math.min(100, avail / size * 100))
      var tb = avail / 1e12
      if (path === "/" && mnt === "/") {
        root.hddFreePct = pct
        root.hddFreeTb = tb
    }
  }

  function refreshStorage() {
    if (!storageProc.running) storageProc.running = true
  }

  function escHtml(value) {
    return String(value === undefined || value === null ? "" : value)
      .replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
  }

  function normalizeCenterGroup() {
    var list = root.enabledCenterGroups
    if (list.length === 0) return
    if (list.indexOf(root.centerGroup) === -1) root.centerGroup = list[0]
  }

  function cycleCenterGroup() {
    if (root.mediaPlaying) return
    var list = root.enabledCenterGroups
    if (list.length === 0) return
    var idx = list.indexOf(root.activeCenterGroup)
    if (idx < 0) idx = 0
    root.centerGroup = list[(idx + 1) % list.length]
  }

  function manualCycleCenterGroup() {
    if (root.mediaPlaying) return
    root.cycleCenterGroup()
    if (autoCycleTimer.running) autoCycleTimer.restart()
  }

  function centerEase(p) {
    var t = Math.max(0, Math.min(1, Number(p)))
    return t < 0.5
      ? 4 * t * t * t
      : 1 - Math.pow(-2 * t + 2, 3) / 2
  }

  function centerTravel() {
    return tickerViewport.height
  }

  function handleCenterGroupChange() {
    var next = root.activeCenterGroup
    if (!root.centerAnimReady) {
      root.centerSettledGroup = next
      return
    }
    if (next === "") {
      centerModuleAnim.stop()
      root.centerAnimFrom = ""
      root.centerSettledGroup = ""
      root.centerAnimProgress = 1
      return
    }
    var prev = root.centerSettledGroup
    root.centerSettledGroup = next
    if (prev === next) {
      root.centerAnimProgress = 1
      return
    }
    centerModuleAnim.stop()
    if (prev === "") {
      root.centerAnimFrom = ""
      root.centerAnimProgress = 1
      return
    }
    root.centerAnimFrom = prev
    root.centerAnimProgress = 0
    centerModuleAnim.restart()
  }

  function centerGroupVisible(group) {
    if (root.alertVisible) return false
    if (group === root.activeCenterGroup) return group !== ""
    return root.centerAnimProgress < 1 && root.centerAnimFrom === group
  }

  function centerGroupOffset(group) {
    var p = root.centerAnimProgress
    if (group === root.activeCenterGroup) {
      if (p >= 1) return 0
      return root.centerTravel() * (1 - root.centerEase(p))
    }
    if (group === root.centerAnimFrom && p < 1)
      return -root.centerTravel() * root.centerEase(p)
    return 0
  }

  function centerGroupOpacity(group) {
    var p = root.centerAnimProgress
    if (p >= 1) return group === root.activeCenterGroup ? 1 : 0
    if (group === root.activeCenterGroup) return Math.min(1, p * 1.35)
    if (group === root.centerAnimFrom) return Math.max(0, 1 - p * 1.35)
    return 0
  }

  function centerGroupScale(group) {
    var p = root.centerAnimProgress
    if (p >= 1) return 1
    if (group === root.activeCenterGroup)
      return 0.88 + 0.12 * root.centerEase(p)
    if (group === root.centerAnimFrom)
      return 1 - 0.12 * root.centerEase(p)
    return 1
  }

  function weatherConditionFor(code) {
    if (code < 0) return "—"
    if (code === 0) return "Clear sky"
    if (code === 1) return "Mainly clear"
    if (code === 2) return "Partly cloudy"
    if (code === 3) return "Overcast"
    if (code === 45 || code === 48) return "Fog"
    if (code === 51 || code === 53 || code === 55) return "Drizzle"
    if (code === 56 || code === 57) return "Freezing drizzle"
    if (code === 61 || code === 63 || code === 65) return "Rain"
    if (code === 66 || code === 67) return "Freezing rain"
    if (code === 71 || code === 73 || code === 75 || code === 77) return "Snow"
    if (code === 80 || code === 81 || code === 82) return "Rain showers"
    if (code === 85 || code === 86) return "Snow showers"
    if (code === 95) return "Thunderstorm"
    if (code === 96 || code === 99) return "Thunderstorm, hail"
    return "—"
  }

  function openPanel(key) {
    root.panelKey = key
    collapseTimer.stop()
    if (!root.dockLocked) root.hoverRevealed = true
  }

  onWorkspaceModeChanged: root.panelKey = ""

  function parseIslandConfig(raw) {
    var data = null
    try { data = JSON.parse(String(raw || "")) } catch (e) { data = null }
    var obj = data && typeof data === "object" ? data : null
    root.configuredFontFamily = obj && obj.fontFamily ? String(obj.fontFamily) : ""
    root.dockLocked = !!(obj && obj.bottomDockLocked === true)
    root.dockStocksOn = !(obj && obj.dockStocks === false)
    root.dockSysOn = !(obj && obj.dockSys === false)
    root.dockMediaOn = !(obj && obj.dockMedia === false)
    root.dockWeatherOn = !(obj && obj.dockWeather === false)
    root.dockHomelabOn = !(obj && obj.dockHomelab === false)
    root.dockDustOn = !(obj && obj.dockDust === false)
    root.dockCavaOn = !(obj && obj.dockCava === false)
    root.dockAutoCycle = !!(obj && obj.dockAutoCycle === true)
    root.sidebarToggles = !!(obj && obj.sidebarToggles === true)
    root.glitchEffects = !(obj && obj.glitchEffects === false)
    root.normalizeCenterGroup()
  }

  FileView {
    id: islandConfigFile
    path: root.home + "/.config/omarchy/dynamic-island.json"
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: root.parseIslandConfig(text())
    onLoadFailed: {
      root.configuredFontFamily = ""
      root.dockLocked = false
      root.dockStocksOn = true
      root.dockSysOn = true
      root.dockMediaOn = true
      root.dockWeatherOn = true
      root.dockHomelabOn = true
      root.dockDustOn = true
      root.dockCavaOn = true
      root.dockAutoCycle = false
      root.sidebarToggles = false
      root.glitchEffects = true
      root.centerGroup = "stocks"
    }
    onFileChanged: reload()
  }

  function refreshPortal() {
    var res = IpcRegistry.call("nik.dynamic-island.notify", "topShelf", [])
    if (res && res.ran) {
      var n = parseInt(String(res.output || "0"), 10)
      root.topInset = isFinite(n) ? Math.max(0, n) : 0
    } else {
      root.topInset = 0
    }
    var modeRes = IpcRegistry.call("nik.dynamic-island.notify", "layoutMode", [])
    if (modeRes && modeRes.ran) {
      var mode = String(modeRes.output || "").trim()
      if (mode !== "") root.workspaceMode = mode
    }
    var mediaRes = IpcRegistry.call("nik.dynamic-island.notify", "mediaPlaying", [])
    if (mediaRes && mediaRes.ran) {
      root.mediaPlaying = String(mediaRes.output || "").trim() === "1"
    }
    var infoRes = IpcRegistry.call("nik.dynamic-island.notify", "mediaInfo", [])
    if (infoRes && infoRes.ran) {
      try {
        var info = JSON.parse(String(infoRes.output || "").trim())
        if (info && typeof info === "object") {
          root.mediaPlaying = info.playing === true
          root.mediaHasMedia = info.hasMedia === true
          root.mediaIsMusic = info.isMusic === true
          root.mediaTitle = info.title ? String(info.title) : ""
          root.mediaArtist = info.artist ? String(info.artist) : ""
          root.mediaIdentity = info.identity ? String(info.identity) : ""
          root.mediaAlbum = info.album ? String(info.album) : ""
          root.mediaArtUrl = info.artUrl ? String(info.artUrl) : ""
          var pos = Number(info.position)
          root.mediaPosition = isFinite(pos) && pos >= 0 ? pos : 0
          var len = Number(info.length)
          root.mediaLength = isFinite(len) && len >= 0 ? len : 0
          root.mediaCanNext = info.canNext === true
          root.mediaCanPrevious = info.canPrevious === true
          root.mediaCanToggle = info.canToggle === true
        }
      } catch (e) {}
    }
  }

  function mediaControl(action) {
    var res = IpcRegistry.call("nik.dynamic-island.notify", "mediaControl", [String(action || "")])
    if (res && res.ran) root.refreshPortal()
  }

  function launchMediaApp() {
    var res = IpcRegistry.call("nik.dynamic-island.notify", "mediaActivate", [])
    if (res && res.ran) root.refreshPortal()
  }

  function colorToCss(c, alpha) {
    function h(v) {
      var s = Math.round(Math.max(0, Math.min(1, v)) * 255).toString(16)
      return ("0" + s).slice(-2)
    }
    if (alpha !== undefined && alpha !== null) {
      var a = Math.max(0, Math.min(1, Number(alpha)))
      return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + ","
        + Math.round(c.b * 255) + "," + a + ")"
    }
    return "#" + h(c.r) + h(c.g) + h(c.b)
  }

  readonly property string tickerMarkup: {
    if (!root.quotes || root.quotes.length === 0) return "STOCKS —"
    var symbolTone = root.colorToCss(root.accent)
    var priceTone = root.colorToCss(root.fg)
    var out = []
    for (var i = 0; i < root.quotes.length; i++) {
      var q = root.quotes[i]
      var down = q.state === "down"
      var tone = down ? root.colorToCss(root.urgent) : root.colorToCss(root.accent)
      var arrow = down ? "▼" : "▲"
      out.push("<span style=\"color:" + symbolTone + "; font-weight:bold\">" + q.sym + "</span> "
        + "<span style=\"color:" + priceTone + "\">" + q.price + "</span> "
        + "<span style=\"color:" + tone + "\">" + arrow + " " + q.pct + "</span>")
    }
    return out.join("    ·    ")
  }

  readonly property string sysInfoMarkup: {
    var l = root.colorToCss(root.labelColor)
    var v = root.colorToCss(root.fg)
    var sep = ' <span style="color:' + root.colorToCss(root.fg, 0.30) + '">·</span> '
    function item(label, value, color) {
      return '<span style="color:' + l + '; font-weight:bold">' + label + '</span> '
        + '<span style="color:' + (color || v) + '">' + root.escHtml(value) + '</span>'
    }
    return [
      item("UPTIME", root.uptimeText),
      item("DISK", root.storageValue(root.hddFreePct, root.hddFreeTb))
    ].join(sep)
  }

  readonly property string mediaInfoMarkup: {
    var l = root.colorToCss(root.labelColor)
    var v = root.colorToCss(root.fg)
    var m = root.colorToCss(root.fg, 0.34)
    if (!root.mediaHasMedia) return '<span style="color:' + m + '">NO MEDIA LOADED</span>'
    var title = String(root.mediaTitle || "").trim()
    var artist = String(root.mediaArtist || "").trim()
    var label = root.mediaPlaying ? "NOW PLAYING" : "PAUSED"
    var text = title !== "" && artist !== "" ? title + " — " + artist
      : (title !== "" ? title : (artist !== "" ? artist : String(root.mediaIdentity || "MEDIA")))
    var pos = root.mediaLength > 0
      ? root.formatClockTime(root.mediaPosition) + " / " + root.formatClockTime(root.mediaLength)
      : (root.mediaPosition > 0 ? root.formatClockTime(root.mediaPosition) : "—")
    return '<span style="color:' + l + '; font-weight:bold">' + label + '</span> '
      + '<span style="color:' + v + '">' + root.escHtml(text) + '</span>'
      + ' <span style="color:' + m + '">·</span> '
      + '<span style="color:' + v + '">' + root.escHtml(pos) + '</span>'
  }

  readonly property string weatherInfoMarkup: {
    var l = root.colorToCss(root.labelColor)
    var v = root.colorToCss(root.fg)
    var sep = ' <span style="color:' + root.colorToCss(root.fg, 0.30) + '">·</span> '
    function item(label, value) {
      return '<span style="color:' + l + '; font-weight:bold">' + label + '</span> '
        + '<span style="color:' + v + '">' + root.escHtml(value) + '</span>'
    }
    if (root.weatherCode < 0)
      return '<span style="color:' + root.colorToCss(root.fg, 0.34) + '">WEATHER —</span>'
    var cond = root.weatherPlace + " " + root.weatherCondition
    var daylight = root.weatherDaylight
    if (root.weatherDaylightDelta !== "—")
      daylight += " (" + root.weatherDaylightDelta + ")"
    return [
      item("WEATHER", cond),
      item("SUNRISE", root.weatherSunrise),
      item("SUNSET", root.weatherSunset),
      item("DAYLIGHT", daylight),
      item("PRESSURE", root.weatherPressure)
    ].join(sep)
  }

  function refreshWeather() {
    if (weatherProc.running) return
    weatherProc.running = true
  }

  function refreshStocks() {
    if (stocksProc.running) return
    stocksProc.running = true
  }

  function refreshLan() {
    if (lanProc.running) return
    lanProc.running = true
  }

  function refreshWan() {
    if (wanProc.running) return
    wanProc.running = true
  }

  function formatWanRegion(raw) {
    var s = String(raw || "").trim()
    if (s === "" || s === "auto" || s === "?") return ""
    return s.split("-").map(function(part) {
      if (part.length === 0) return part
      if (part.length <= 3 && /^[a-z]+$/.test(part)) return part.toUpperCase()
      return part.charAt(0).toUpperCase() + part.slice(1)
    }).join(" ")
  }

  function refreshRam() {
    if (ramProc.running) return
    ramProc.running = true
  }

  function updateNetSpark(samples) {
    var list = Array.isArray(samples) ? samples : []
    var minV = Infinity
    var maxV = -Infinity
    for (var i = 0; i < list.length; i++) {
      var sample = Number(list[i])
      if (!isFinite(sample) || sample < 0) continue
      if (sample < minV) minV = sample
      if (sample > maxV) maxV = sample
    }
    if (!isFinite(minV) || !isFinite(maxV)) return
    root.netSparkSpan = Math.max(20, maxV - minV)
    root.netSparkMid = (minV + maxV) / 2
  }

  function recordPing(raw) {
    var m = /time[=<]([0-9.]+)\s*ms/.exec(String(raw || ""))
    var value = m ? Number(m[1]) : -1
    var next = root.pingSamples.slice()
    next.push(value)
    while (next.length > root.maxLatencySamples) next.shift()
    root.pingSamples = next
    root.updateNetSpark(next)
    if (root.networkAlertsSuppressed()) {
      root.netFailRun = 0
      root.netOutageAlerted = false
      return
    }
    if (value < 0) {
      root.netFailRun += 1
      if (root.netFailRun >= 4 && !root.netOutageAlerted) {
        root.netOutageAlerted = true
        root.triggerAlert("INTERNET DOWN · 4 FAILED PINGS", "internet")
      }
    } else {
      root.netFailRun = 0
      root.netOutageAlerted = false
    }
  }

  function parseSshAlert(raw) {
    var current = ({})
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var line = String(lines[i] || "").trim()
      if (!line) continue
      var tab = line.indexOf("\t")
      var peer = tab >= 0 ? line.slice(0, tab) : line
      var host = tab >= 0 ? line.slice(tab + 1) : peer
      if (!peer) continue
      var key = peer + "\t" + (host || peer)
      current[key] = true
      if (root.sshBaselineReady && !root.sshSeenPeers[key]
          && !root.networkAlertsSuppressed()) {
        var label = String(host || peer || "").toUpperCase()
        root.triggerAlert("INCOMING SSH · " + label, "ssh:" + key)
      }
    }
    root.sshSeenPeers = current
    root.sshBaselineReady = true
  }

import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons

// Full-width bottom info bar. It reserves a 10px exclusive strip at the bottom
// of the screen and slides up to barHeight on hover without resizing windows.
Item {
  id: root

  property var shell: null
  property var manifest: null

  readonly property int stripHeight: 10
  readonly property int barHeight: 34
  readonly property int sideWidth: 10
  readonly property int cornerRadius: 10
  readonly property string home: Quickshell.env("HOME")
  readonly property string stocksScript: decodeURIComponent(
    Qt.resolvedUrl("stocks-data.sh").toString().replace(/^file:\/\//, ""))

  // Match the Dynamic Island's flat chrome so pill, shelf, side bars and dock
  // are all exactly one colour.
  readonly property color bgColor: "#000000"
  readonly property color fg: Commons.Color.popups.text
  readonly property color labelColor: Commons.Color.accent
  readonly property color faint: Util.alpha(Commons.Color.popups.text, 0.30)
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: Commons.Color.urgent
  property string configuredFontFamily: ""
  readonly property string fontFamily: configuredFontFamily !== "" ? configuredFontFamily : Style.font.family

  // ---- Hyprland workspaces (first left dock module) -----------------------
  readonly property int workspaceSlots: 10
  readonly property real workspaceBarWidth: 18
  readonly property real workspaceBarGap: 4
  readonly property int workspaceVisibleBars: 5
  readonly property real workspaceVisibleWidth: root.workspaceVisibleBars
    * root.workspaceBarWidth + (root.workspaceVisibleBars - 1) * root.workspaceBarGap
  property int workspaceRevision: 0
  readonly property var workspaceMonitor: {
    var screen = win ? win.screen : null
    return screen ? Hyprland.monitorFor(screen) : Hyprland.focusedMonitor
  }
  readonly property string workspaceMonitorName: workspaceMonitor
    ? String(workspaceMonitor.name || "") : ""
  property var workspaceBlocks: ({})
  readonly property int workspaceBlock: {
    var block = root.workspaceBlocks[root.workspaceMonitorName]
    if (block !== undefined) return block
    var active = root.activeWorkspaceId()
    return active > 0 ? root.workspaceBlockOf(active) : 0
  }

  function readWorkspaceBlocks(raw) {
    var next = {}
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var fields = lines[i].split("\t")
      if (fields.length >= 3 && fields[1] !== "")
        next[fields[1]] = parseInt(fields[0], 10)
    }
    root.workspaceBlocks = next
  }

  FileView {
    id: workspaceBlocksFile
    path: (Quickshell.env("XDG_STATE_HOME")
      || (Quickshell.env("HOME") + "/.local/state"))
      + "/omarchy/monitors/workspaces"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.readWorkspaceBlocks(text())
    onLoadFailed: root.readWorkspaceBlocks("")
  }

  function workspaceBlockOf(id) {
    return Math.floor((id - 1) / root.workspaceSlots)
  }

  function workspaceSlotOf(id) {
    return (id - 1) % root.workspaceSlots + 1
  }

  function activeWorkspaceId() {
    return root.workspaceMonitor && root.workspaceMonitor.activeWorkspace
      ? root.workspaceMonitor.activeWorkspace.id : -1
  }

  function workspaceById(id) {
    var values = Hyprland.workspaces ? Hyprland.workspaces.values : []
    for (var i = 0; i < values.length; i++) {
      if (values[i].id === id) return values[i]
    }
    return null
  }

  readonly property int workspaceActiveIndex: {
    root.workspaceRevision
    var ids = root.workspaceIds()
    var idx = ids.indexOf(root.activeWorkspaceId())
    return idx >= 0 ? idx : 0
  }

  function workspaceIds() {
    root.workspaceRevision
    var base = root.workspaceBlock * root.workspaceSlots
    var ids = []
    for (var slot = 1; slot <= root.workspaceSlots; slot++)
      ids.push(base + slot)
    var guests = []
    var values = Hyprland.workspaces ? Hyprland.workspaces.values : []
    for (var i = 0; i < values.length; i++) {
      var id = values[i].id
      if (id <= 0) continue
      if (root.workspaceBlockOf(id) === root.workspaceBlock) {
        if (ids.indexOf(id) === -1) ids.push(id)
      } else if (values[i].monitor
          && values[i].monitor.name === root.workspaceMonitorName) {
        guests.push(id)
      }
    }
    ids.sort(function(a, b) { return a - b })
    guests.sort(function(a, b) { return a - b })
    return ids.concat(guests)
  }

  function focusWorkspace(id) {
    if (root.workspaceBlockOf(id) === root.workspaceBlock) {
      Hyprland.dispatch("o.workspaces.focus(" + root.workspaceSlotOf(id)
        + ", \"" + root.workspaceMonitorName + "\")")
    } else {
      Hyprland.dispatch("hl.dsp.focus({ workspace = \"" + id + "\" })")
    }
  }

  Connections {
    id: workspaceHyprConnections
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      if (name === "workspacev2" || name === "workspace"
          || name === "moveworkspacev2" || name === "changeworkspaceid"
          || name === "createworkspacev2" || name === "destroyworkspacev2"
          || name === "focusedmonv2" || name === "monitoraddedv2"
          || name === "monitorremovedv2") {
        root.workspaceRevision++
        Hyprland.refreshMonitors()
        Hyprland.refreshWorkspaces()
      }
    }
  }

  property bool dockLocked: false
  property bool dockStocksOn: true
  property bool dockSysOn: true
  property bool dockMediaOn: true
  property bool dockWeatherOn: true
  property bool dockHomelabOn: true
  property bool dockDustOn: true
  property bool dockCavaOn: true
  property bool dockAutoCycle: false
  property bool sidebarToggles: false
  property bool glitchEffects: true

  // ---- critical dock alerts ------------------------------------------------
  readonly property color alertRed: "#ff4444"
  readonly property string alertSoundPath: root.home
    + "/.config/omarchy/plugins/nik.bottom-bar/sounds/mother6.wav"
  property int alertSeq: 0
  property var alertQueue: []
  property var activeAlert: null
  property bool alertVisible: false
  readonly property bool alertDotVisible: root.alertQueue.length > 0
  property real alertDotPulse: 1
  property var sshSeenPeers: ({})
  property bool sshBaselineReady: false
  property int netFailRun: 0
  property bool netOutageAlerted: false
  property string vpnMonState: ""
  property bool vpnWasConnected: false
  property bool vpnDropAlerted: false
  property int vpnFailRun: 0
  property int vpnConnectedRun: 0
  property double vpnLastAlertAt: 0
  property bool batteryLowAlerted: false
  property bool lidClosed: false
  property double resumeGraceUntil: 0
  property double lastHeartbeatMs: Date.now()
  readonly property int resumeGraceMs: 20000

  function resetAlertBaselines() {
    root.netFailRun = 0
    root.netOutageAlerted = false
    root.vpnDropAlerted = false
    root.vpnFailRun = 0
    root.vpnConnectedRun = 0
    root.sshSeenPeers = ({})
    root.sshBaselineReady = false
  }

  function beginNetworkGrace(ms) {
    var span = ms === undefined ? root.resumeGraceMs : Number(ms)
    if (!isFinite(span) || span < 0) span = root.resumeGraceMs
    root.resumeGraceUntil = Date.now() + span
    root.resetAlertBaselines()
  }

  function handleSystemResume(now) {
    var t = Number(now)
    if (!isFinite(t) || t <= 0) t = Date.now()
    root.lastHeartbeatMs = t
    root.beginNetworkGrace(root.resumeGraceMs)
  }

  function networkAlertsSuppressed() {
    var now = Date.now()
    if (now - root.lastHeartbeatMs > 3000) root.handleSystemResume(now)
    return root.lidClosed || now < root.resumeGraceUntil
  }

  function triggerAlert(text, key) {
    var entry = {
      id: root.alertSeq + 1,
      key: String(key || ""),
      text: String(text || "ALERT").toUpperCase(),
      ts: Date.now()
    }
    root.alertSeq = entry.id
    var q = root.alertQueue.slice()
    q.push(entry)
    if (q.length > 8) q = q.slice(q.length - 8)
    root.alertQueue = q
    root.showAlert(entry, true)
  }

  function showAlert(entry, withSound) {
    if (!entry) return
    root.activeAlert = entry
    root.alertVisible = true
    alertAutoTimer.restart()
    if (withSound) root.playAlertSound()
  }

  function reopenAlertFromDot() {
    if (root.alertQueue.length === 0) return
    root.showAlert(root.alertQueue[root.alertQueue.length - 1], false)
  }

  function dismissActiveAlert() {
    if (!root.activeAlert) {
      root.alertVisible = false
      alertAutoTimer.stop()
      return
    }
    var id = root.activeAlert.id
    var q = []
    for (var i = 0; i < root.alertQueue.length; i++) {
      if (root.alertQueue[i].id !== id) q.push(root.alertQueue[i])
    }
    root.alertQueue = q
    root.activeAlert = null
    root.alertVisible = false
    alertAutoTimer.stop()
  }

  function clearAllAlerts() {
    root.alertQueue = []
    root.activeAlert = null
    root.alertVisible = false
    alertAutoTimer.stop()
  }

  function autoDismissAlert() {
    root.alertVisible = false
    root.activeAlert = null
  }

  function playAlertSound() {
    Quickshell.execDetached(["pw-play", "--volume", "0.62", "--media-role=event",
      root.alertSoundPath])
  }

  function checkBatteryAlert() {
    if (!root.batteryPresent || root.batteryPercent < 0) return
    if (root.batteryPercent >= 10) {
      root.batteryLowAlerted = false
      return
    }
    if (!root.batteryLowAlerted) {
      root.batteryLowAlerted = true
      root.triggerAlert("BATTERY LOW · " + Math.round(root.batteryPercent) + "%", "battery")
    }
  }
  property string centerGroup: "stocks"
  property string centerAnimFrom: ""
  property string centerSettledGroup: ""
  property real centerAnimProgress: 1
  property bool centerAnimReady: false
  readonly property var enabledCenterGroups: {
    var out = []
    if (root.dockStocksOn) out.push("stocks")
    if (root.dockSysOn) out.push("sys")
    if (root.dockMediaOn) out.push("media")
    if (root.dockWeatherOn) out.push("weather")
    if (root.dockDustOn) out.push("dust")
    if (root.dockCavaOn) out.push("cava")
    return out
  }
  readonly property string activeCenterGroup: {
    // Music playback owns the center slot: force the cava visualizer over any
    // selected/cycled module until playback stops or pauses.
    if (root.mediaPlaying) return "cava"
    var list = root.enabledCenterGroups
    if (list.length === 0) return ""
    return list.indexOf(root.centerGroup) >= 0 ? root.centerGroup : list[0]
  }
  onDockStocksOnChanged: root.normalizeCenterGroup()
  onDockSysOnChanged: root.normalizeCenterGroup()
  onDockMediaOnChanged: root.normalizeCenterGroup()
  onDockWeatherOnChanged: root.normalizeCenterGroup()
  onDockHomelabOnChanged: root.normalizeCenterGroup()
  onDockDustOnChanged: root.normalizeCenterGroup()
  onDockCavaOnChanged: root.normalizeCenterGroup()
  onActiveCenterGroupChanged: root.handleCenterGroupChange()
  property bool hoverRevealed: false
  property string panelKey: ""
  property string lastPanelKey: ""
  property real panelReveal: 0
  readonly property string panelDisplayKey: root.panelKey !== "" ? root.panelKey : root.lastPanelKey
  readonly property bool revealed: dockLocked || hoverRevealed || panelKey !== ""
  // Same liquid push/pull as the left popout: OutBack swells upward with a
  // slight overshoot when opened; InBack bulges once more before slipping
  // back into the dock when the pointer leaves. Driven explicitly so the
  // curve is chosen synchronously with the open/close direction rather than
  // via a Behavior whose ternary can read the previous panelKey value.
  NumberAnimation {
    id: panelRevealAnim
    target: root
    property: "panelReveal"
    duration: 360
    easing.type: Easing.OutBack
    easing.overshoot: 1.7
  }
  function animatePanelReveal(opening) {
    panelRevealAnim.stop()
    var fromValue = root.panelReveal
    panelRevealAnim.from = fromValue
    panelRevealAnim.to = opening ? 1 : 0
    if (opening && fromValue >= 0.98) {
      // Reversing out of a closing bulge (or already essentially open):
      // settle straight home instead of launching a fresh full bounce.
      panelRevealAnim.duration = 220
      panelRevealAnim.easing.type = Easing.OutCubic
    } else if (opening) {
      panelRevealAnim.duration = 360
      panelRevealAnim.easing.type = Easing.OutBack
      panelRevealAnim.easing.overshoot = 1.7
    } else {
      panelRevealAnim.duration = 300
      panelRevealAnim.easing.type = Easing.InBack
      panelRevealAnim.easing.overshoot = 1.6
    }
    panelRevealAnim.start()
  }
  onPanelKeyChanged: {
    if (root.panelKey !== "") {
      root.lastPanelKey = root.panelKey
      if (panelRevealAnim.running && panelRevealAnim.to === 1) {
        // Already opening; let the in-flight swell finish while the card
        // swaps to the newly hovered module.
      } else if (panelRevealAnim.to === 0 && panelRevealAnim.running
          || root.panelReveal < 0.999 || root.panelReveal > 1.001) {
        root.animatePanelReveal(true)
      } else {
        root.panelReveal = 1
      }
    } else {
      if (panelRevealAnim.running && panelRevealAnim.to === 0) {
        // Already collapsing; don't restart and re-bulge it.
      } else if (root.panelReveal > 0.001) {
        root.animatePanelReveal(false)
      } else {
        panelRevealAnim.stop()
        root.panelReveal = 0
      }
    }
  }
  readonly property bool floatingMode: root.workspaceMode === "floating"
  readonly property int hiddenHeight: root.floatingMode ? 0 : root.stripHeight
  readonly property int barVisibleHeight: root.revealed ? root.barHeight : root.hiddenHeight
  readonly property int wakeHeight: 10
  readonly property int dockVisibleHeight: root.revealed ? root.barHeight : root.stripHeight
  property string workspaceMode: "dwindle"
  property int topInset: 0
  property string weatherPlace: "Dereham"
  property string weatherTemp: "—"
  property string weatherFeels: "—"
  property string weatherHumidity: "—"
  property string weatherWind: "—"
  property string weatherPrecip: "—"
  property string weatherHigh: "—"
  property string weatherLow: "—"
  property string weatherPop: "—"
  property string weatherSunrise: "—"
  property string weatherSunset: "—"
  property string weatherDaylight: "—"
  property string weatherDaylightDelta: "—"
  property real hddFreePct: -1
  property real hddFreeTb: -1
  property string weatherPressure: "—"
  property real weatherTempC: NaN
  property int weatherCode: -1
  property bool weatherWarningActive: false
  property int weatherWarningCount: 0
  property string weatherWarningLevel: ""
  property string weatherWarningHeadline: ""
  property real uptimeSec: -1
  readonly property string uptimeText: root.uptimeSec >= 0 ? root.formatUptime(root.uptimeSec) : "—"
  property bool mediaHasMedia: false
  property bool mediaIsMusic: false
  property string mediaTitle: ""
  property string mediaArtist: ""
  property string mediaIdentity: ""
  property string mediaAlbum: ""
  property string mediaArtUrl: ""
  property real mediaPosition: 0
  property real mediaLength: 0
  property bool mediaCanNext: false
  property bool mediaCanPrevious: false
  property bool mediaCanToggle: false
  property real ramPercent: 0
  property string ramText: "—"
  property string ramUsed: "—"
  property string ramTotal: "—"
  property string ramAvailable: "—"
  property string ramSwapUsed: "—"
  property string ramSwapTotal: "—"
  property string lanIp: "—"
  property string lanIface: "—"
  property string lanPrefix: ""
  property string lanGateway: "—"
  property string wanIp: "—"
  property string wanRegion: ""
  property bool wanViaVpn: false
  readonly property string wanText: {
    if (root.wanIp === "" || root.wanIp === "—") return "—"
    if (root.wanViaVpn && root.wanRegion !== "")
      return root.wanIp + " (" + root.wanRegion + ")"
    return root.wanIp
  }
  property bool mediaPlaying: false
  property var quotes: []
  property var stockBuffer: []
  property var pingSamples: []
  property real netSparkMid: 0
  property real netSparkSpan: 20
  property var cavaBars: []
  property var cavaWaveBars: []
  property bool rightPopoutCavaOpen: false
  property real tickerOffset: 0

  readonly property int maxLatencySamples: 28
  readonly property int cavaBarCount: 64
  readonly property int cavaChannelBars: 32
  readonly property int cavaLabelInset: 12
  readonly property bool cavaActive: root.mediaPlaying && (root.rightPopoutCavaOpen
    || (root.revealed
      && (root.activeCenterGroup === "media" || root.activeCenterGroup === "cava")))
  readonly property string cavaConfigPath: decodeURIComponent(
    Qt.resolvedUrl("cava.conf").toString().replace(/^file:\/\//, ""))
  readonly property string cavaWaveConfigPath: decodeURIComponent(
    Qt.resolvedUrl("cava-wave.conf").toString().replace(/^file:\/\//, ""))
  readonly property bool cavaWaveActive: root.mediaPlaying && root.rightPopoutCavaOpen
    && rightPopout.cavaVisualization === "waveform"
  readonly property int panelGap: 8
  readonly property int panelOverflow: 250
  readonly property real panelWidth: {
    switch (root.panelDisplayKey) {
    case "temp": return 252
    case "bat": return 400
    case "ram": return 204
    case "net": return 214
    case "lan": return 260
    default: return 214
    }
  }
  readonly property Item activePanelSlot: {
    switch (root.panelDisplayKey) {
    case "temp": return tempSlot
    case "bat": return batPart
    case "ram": return ramPart
    case "net": return netSlot
    case "lan": return lanSlot
    default: return null
    }
  }
  readonly property real panelCenterX: {
    var w = win && win.width ? win.width : 1536
    var slot = root.activePanelSlot
    if (!slot) return w / 2
    var p = slot.mapToItem(bar, 0, 0)
    return Math.max(0, Math.min(w, p.x + slot.width / 2))
  }
  readonly property real panelX: {
    var w = win && win.width ? win.width : 1536
    return Math.max(12, Math.min(root.panelCenterX - root.panelWidth / 2,
      w - root.panelWidth - 12))
  }
  readonly property string weatherCondition: root.weatherConditionFor(root.weatherCode)
  readonly property var netStats: {
    var list = root.pingSamples || []
    var valid = 0, fails = 0, sum = 0, minV = Infinity, maxV = -Infinity
    for (var i = 0; i < list.length; i++) {
      var n = Number(list[i])
      if (!isFinite(n) || n < 0) { fails++; continue }
      valid++
      sum += n
      if (n < minV) minV = n
      if (n > maxV) maxV = n
    }
    var last = list.length > 0 ? Number(list[list.length - 1]) : -1
    return {
      total: list.length,
      valid: valid,
      fails: fails,
      last: isFinite(last) ? last : -1,
      avg: valid > 0 ? sum / valid : -1,
      min: valid > 0 ? minV : -1,
      max: valid > 0 ? maxV : -1,
      loss: list.length > 0 ? fails * 100 / list.length : 0
    }
  }
  readonly property var battery: UPower.displayDevice
  readonly property bool batteryPresent: !!(battery && battery.isPresent)
  property var batteryInfo: ({})
  property var batterySys: ({
    powerW: -1, voltageV: -1, currentA: -1,
    energyNowWh: -1, energyFullWh: -1, energyDesignWh: -1,
    technology: "", model: "", manufacturer: ""
  })
  property var batteryProfiles: []
  property string activeBatteryProfile: ""
  readonly property real batteryPercent: {
    if (!batteryPresent) return -1
    var v = Number(battery.percentage) * 100
    return isFinite(v) ? v : -1
  }
  readonly property real batteryFraction: Math.max(0, Math.min(1, root.batteryPercent / 100))
  readonly property bool batteryCharging: {
    if (!batteryPresent) return false
    var st = battery.state
    return st === UPowerDeviceState.Charging
      || st === UPowerDeviceState.FullyCharged
      || st === UPowerDeviceState.PendingCharge
  }
  readonly property bool tempLow: isFinite(root.weatherTempC) && root.weatherTempC < 3
  readonly property bool batteryLow: batteryPresent && batteryPercent >= 0 && batteryPercent < 15
  onBatteryPercentChanged: root.checkBatteryAlert()
  onBatteryPresentChanged: root.checkBatteryAlert()
  readonly property bool ramHigh: root.ramPercent > 60
  readonly property bool netOnline: root.pingSamples.length === 0
    || Number(root.pingSamples[root.pingSamples.length - 1]) >= 0
  readonly property string batteryText: {
    if (!batteryPresent) return "—"
    var pct = batteryPercent < 0 ? "—" : Math.round(batteryPercent) + "%"
    return batteryCharging ? pct + "+" : pct
  }
  readonly property string batteryGlyph: {
    if (!batteryPresent) return ""
    var idx = Math.max(0, Math.min(9, Math.floor(root.batteryFraction * 10)))
    var chargingIcons = ["󰢜", "󰂆", "󰂇", "󰂈", "󰢝", "󰂉", "󰢞", "󰂊", "󰂋", "󰂅"]
    var defaultIcons = ["󰁺", "󰁻", "󰁼", "󰁽", "󰁾", "󰁿", "󰂀", "󰂁", "󰂂", "󰁹"]
    if (root.battery.state === UPowerDeviceState.FullyCharged) return "󰂅"
    if (root.batteryCharging) return chargingIcons[idx]
    return defaultIcons[idx]
  }
  readonly property string batteryStateLabel: {
    if (!batteryPresent) return "No battery"
    var st = battery.state
    if (st === UPowerDeviceState.Charging) return "Charging"
    if (st === UPowerDeviceState.FullyCharged) return "Fully charged"
    if (st === UPowerDeviceState.Discharging) return "Discharging"
    if (st === UPowerDeviceState.PendingCharge) return "Pending charge"
    return "Not charging"
  }
  readonly property string batteryTimeLabel: root.batteryCharging ? "TIME TO FULL" : "TIME LEFT"
  readonly property string batteryTimeText: {
    if (!batteryPresent) return "—"
    var st = battery.state
    if (st === UPowerDeviceState.Charging) return root.formatDuration(battery.timeToFull)
    if (st === UPowerDeviceState.Discharging) return root.formatDuration(battery.timeToEmpty)
    return "—"
  }
  readonly property string batteryPowerText: {
    if (!batteryPresent) return "—"
    var rate = Number(root.batterySys.powerW)
    if (!isFinite(rate) || rate < 0) rate = Number(battery.changeRate)
    if (!isFinite(rate) || Math.abs(rate) < 0.001) return "—"
    return Math.abs(rate).toFixed(1) + " W"
  }
  readonly property string batteryEnergyText: {
    var nowWh = Number(root.batterySys.energyNowWh)
    var fullWh = Number(root.batterySys.energyFullWh)
    if (isFinite(nowWh) && nowWh >= 0 && isFinite(fullWh) && fullWh > 0)
      return nowWh.toFixed(1) + " / " + fullWh.toFixed(1) + " Wh"
    if (!batteryPresent) return "—"
    var energy = Number(battery.energy)
    var cap = Number(battery.energyCapacity)
    if (!isFinite(energy) || !isFinite(cap) || cap <= 0) return "—"
    return energy.toFixed(1) + " / " + cap.toFixed(1) + " Wh"
  }
  readonly property string batteryElectricalText: {
    var parts = []
    var v = Number(root.batterySys.voltageV)
    var a = Number(root.batterySys.currentA)
    if (isFinite(v) && v > 0) parts.push(v.toFixed(2) + " V")
    if (isFinite(a) && a >= 0) parts.push(a.toFixed(2) + " A")
    return parts.length > 0 ? parts.join(" · ") : "—"
  }
  readonly property string batteryHealthText: {
    var health = String(root.batteryInfo.health || "")
    if (health !== "") return health
    var fullWh = Number(root.batterySys.energyFullWh)
    var designWh = Number(root.batterySys.energyDesignWh)
    if (isFinite(fullWh) && fullWh > 0 && isFinite(designWh) && designWh > 0)
      return Math.round(fullWh / designWh * 100) + "%"
    return "—"
  }
  readonly property bool batteryHealthLow: {
    var n = parseInt(root.batteryHealthText, 10)
    return isFinite(n) && n > 0 && n < 80
  }
  readonly property string batteryCapacityText: {
    var fullWh = Number(root.batterySys.energyFullWh)
    var designWh = Number(root.batterySys.energyDesignWh)
    if (isFinite(fullWh) && fullWh > 0 && isFinite(designWh) && designWh > 0)
      return fullWh.toFixed(1) + " / " + designWh.toFixed(1) + " Wh"
    return String(root.batteryInfo.size || "—")
  }
  readonly property string batteryCyclesText: {
    var cycles = String(root.batteryInfo.cycles || "")
    return cycles !== "" ? cycles : "—"
  }
  readonly property string batteryChemistryText: {
    var tech = String(root.batterySys.technology || "")
    return tech !== "" ? tech : "—"
  }
  readonly property string batteryLimitText: {
    if (String(root.batteryInfo.limit_supported || "") !== "1") return "—"
    var end = String(root.batteryInfo.limit_end || "")
    var state = String(root.batteryInfo.limit_state || "").toLowerCase()
    var mode = String(root.batteryInfo.limit_mode || "")
    var text = end !== "" ? end + "%" : "—"
    if (mode !== "") text += " · " + mode.toUpperCase()
    if (state !== "") text += " · " + state.toUpperCase()
    return text
  }
  readonly property string batteryModelLabel: {
    var model = String(root.batterySys.model || "").trim()
    var maker = String(root.batterySys.manufacturer || "").trim()
    if (model === "" && maker === "") return "—"
    if (maker !== "" && model !== "") return maker + " " + model
    return model !== "" ? model : maker
  }
  readonly property string batteryProfileText: {
    var profile = String(root.activeBatteryProfile || "")
    if (profile === "") return "—"
    return profile.charAt(0).toUpperCase() + profile.slice(1)
  }

  function parseBatteryStatus(raw) {
    var next = {}
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var idx = lines[i].indexOf("\t")
      if (idx <= 0) continue
      next[lines[i].substring(0, idx)] = lines[i].substring(idx + 1).trim()
    }
    return next
  }

  function parseBatteryUevent(raw) {
    var map = {}
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i].trim()
      if (!line) continue
      var idx = line.indexOf("=")
      if (idx <= 0) continue
      map[line.substring(0, idx)] = line.substring(idx + 1).trim()
    }
    function num(key) {
      var v = parseFloat(map[key])
      return isFinite(v) ? v : -1
    }
    function text(key) {
      return map[key] === undefined ? "" : String(map[key]).slice(0, 64)
    }
    var voltageMicro = num("POWER_SUPPLY_VOLTAGE_NOW")
    var powerMicro = num("POWER_SUPPLY_POWER_NOW")
    var currentMicro = num("POWER_SUPPLY_CURRENT_NOW")
    var energyNowMicro = num("POWER_SUPPLY_ENERGY_NOW")
    var energyFullMicro = num("POWER_SUPPLY_ENERGY_FULL")
    var energyDesignMicro = num("POWER_SUPPLY_ENERGY_FULL_DESIGN")
    var powerW = -1
    if (powerMicro >= 0) {
      powerW = Math.abs(powerMicro) / 1000000
    } else if (currentMicro >= 0 && voltageMicro > 0) {
      powerW = Math.abs(currentMicro * voltageMicro) / 1000000000000
    }
    var currentA = -1
    if (currentMicro >= 0) {
      currentA = Math.abs(currentMicro) / 1000000
    } else if (powerW >= 0 && voltageMicro > 0) {
      currentA = powerW / (voltageMicro / 1000000)
    }
    return {
      powerW: powerW,
      voltageV: voltageMicro > 0 ? voltageMicro / 1000000 : -1,
      currentA: currentA,
      energyNowWh: energyNowMicro >= 0 ? energyNowMicro / 1000000 : -1,
      energyFullWh: energyFullMicro >= 0 ? energyFullMicro / 1000000 : -1,
      energyDesignWh: energyDesignMicro >= 0 ? energyDesignMicro / 1000000 : -1,
      technology: text("POWER_SUPPLY_TECHNOLOGY"),
      model: text("POWER_SUPPLY_MODEL_NAME"),
      manufacturer: text("POWER_SUPPLY_MANUFACTURER")
    }
  }

  function parseBatteryProfiles(raw) {
    var list = []
    var active = ""
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i].trim()
      if (!line) continue
      var parts = line.split("\t")
      if (parts[0]) list.push(parts[0])
      if (parts[1] === "1") active = parts[0]
    }
    root.batteryProfiles = list
    root.activeBatteryProfile = active
  }

  function refreshBatteryPanel() {
    if (!dockBatteryStatusProc.running) dockBatteryStatusProc.running = true
    if (!dockBatterySysProc.running) dockBatterySysProc.running = true
    if (!dockBatteryProfilesProc.running) dockBatteryProfilesProc.running = true
  }

  Timer {
    id: dockBatteryTimer
    interval: 5000
    repeat: true
    running: root.panelKey === "bat"
    triggeredOnStart: true
    onTriggered: root.refreshBatteryPanel()
  }

  Process {
    id: dockBatteryStatusProc
    command: ["omarchy-battery-status", "--shell"]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parsed = root.parseBatteryStatus(text)
        if (Object.keys(parsed).length > 0) root.batteryInfo = parsed
      }
    }
    stderr: StdioCollector { waitForEnd: true }
  }

  Process {
    id: dockBatterySysProc
    command: ["sh", "-c",
      "for d in /sys/class/power_supply/BAT*; do " +
      "[ -r \"$d/uevent\" ] || continue; cat \"$d/uevent\"; break; done"
    ]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.batterySys = root.parseBatteryUevent(text)
    }
    stderr: StdioCollector { waitForEnd: true }
  }

  Process {
    id: dockBatteryProfilesProc
    command: ["omarchy-powerprofiles-list", "--active-state"]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.parseBatteryProfiles(text)
    }
    stderr: StdioCollector { waitForEnd: true }
  }

  function formatDuration(seconds) {
    var s = Number(seconds)
    if (!isFinite(s) || s <= 0) return "—"
    var mins = Math.round(s / 60)
    var h = Math.floor(mins / 60)
    var m = mins % 60
    return h > 0 ? h + "h " + m + "m" : m + "m"
  }

  function formatUptime(seconds) {
    var s = Number(seconds)
    if (!isFinite(s) || s < 0) return "—"
    var total = Math.floor(s)
    var days = Math.floor(total / 86400)
    var hours = Math.floor((total % 86400) / 3600)
    var mins = Math.floor((total % 3600) / 60)
    if (days > 0) return days + "d " + hours + "h"
    if (hours > 0) return hours + "h " + mins + "m"
    return mins + "m"
  }

  function formatClockTime(seconds) {
    var n = Number(seconds)
    if (!isFinite(n) || n < 0) return "0:00"
    var total = Math.floor(n)
    var h = Math.floor(total / 3600)
    var m = Math.floor((total % 3600) / 60)
    var s = total % 60
    if (h > 0) return h + ":" + (m < 10 ? "0" : "") + m + ":" + (s < 10 ? "0" : "") + s
    return m + ":" + (s < 10 ? "0" : "") + s
  }

  function clockFromIso(raw) {
    var m = /T(\d{2}:\d{2})/.exec(String(raw || ""))
    return m ? m[1] : "—"
  }

  function daylightMinutes(riseRaw, setRaw) {
    var r = /T(\d{2}):(\d{2})/.exec(String(riseRaw || ""))
    var s = /T(\d{2}):(\d{2})/.exec(String(setRaw || ""))
    if (!r || !s) return NaN
    var rise = parseInt(r[1], 10) * 60 + parseInt(r[2], 10)
    var set = parseInt(s[1], 10) * 60 + parseInt(s[2], 10)
    var diff = set - rise
    if (diff < 0) diff += 24 * 60
    return diff
  }

  function daylightBetween(riseRaw, setRaw) {
    var diff = daylightMinutes(riseRaw, setRaw)
    if (!isFinite(diff)) return "—"
    var h = Math.floor(diff / 60)
    var m = diff % 60
    return h + "h " + m + "m"
  }

  function daylightDelta(prevRise, prevSet, rise, set) {
    var a = daylightMinutes(prevRise, prevSet)
    var b = daylightMinutes(rise, set)
    if (!isFinite(a) || !isFinite(b)) return "—"
    var d = b - a
    if (d === 0) return "0m"
    var sign = d > 0 ? "+" : "-"
    var abs = Math.abs(d)
    var h = Math.floor(abs / 60)
    var m = abs % 60
    return sign + (h > 0 ? h + "h " + m + "m" : m + "m")
  }

  function formatFreeTb(tb) {
    if (!isFinite(tb) || tb < 0) return "—"
    return tb.toFixed(2) + " TB"
  }

  function storageValue(pct, tb) {
    if (!(pct >= 0) || !(tb >= 0)) return "—"
    return Math.round(pct) + "% FREE · " + root.formatFreeTb(tb)
  }

  function parseStorage(raw) {
    root.hddFreePct = -1
    root.hddFreeTb = -1
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var line = String(lines[i] || "").trim()
      if (!line) continue
      var parts = line.split("|")
      if (parts.length < 4) continue
      var path = String(parts[0] || "").trim()
      var size = Number(parts[1])
      var avail = Number(parts[2])
      var mnt = String(parts[3] || "").trim()
      if (!isFinite(size) || size <= 0 || !isFinite(avail)) continue
      var pct = Math.max(0, Math.min(100, avail / size * 100))
      var tb = avail / 1e12
      if (path === "/" && mnt === "/") {
        root.hddFreePct = pct
        root.hddFreeTb = tb
    }
  }

  function refreshStorage() {
    if (!storageProc.running) storageProc.running = true
  }

  function escHtml(value) {
    return String(value === undefined || value === null ? "" : value)
      .replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
  }

  function normalizeCenterGroup() {
    var list = root.enabledCenterGroups
    if (list.length === 0) return
    if (list.indexOf(root.centerGroup) === -1) root.centerGroup = list[0]
  }

  function cycleCenterGroup() {
    if (root.mediaPlaying) return
    var list = root.enabledCenterGroups
    if (list.length === 0) return
    var idx = list.indexOf(root.activeCenterGroup)
    if (idx < 0) idx = 0
    root.centerGroup = list[(idx + 1) % list.length]
  }

  function manualCycleCenterGroup() {
    if (root.mediaPlaying) return
    root.cycleCenterGroup()
    if (autoCycleTimer.running) autoCycleTimer.restart()
  }

  function centerEase(p) {
    var t = Math.max(0, Math.min(1, Number(p)))
    return t < 0.5
      ? 4 * t * t * t
      : 1 - Math.pow(-2 * t + 2, 3) / 2
  }

  function centerTravel() {
    return tickerViewport.height
  }

  function handleCenterGroupChange() {
    var next = root.activeCenterGroup
    if (!root.centerAnimReady) {
      root.centerSettledGroup = next
      return
    }
    if (next === "") {
      centerModuleAnim.stop()
      root.centerAnimFrom = ""
      root.centerSettledGroup = ""
      root.centerAnimProgress = 1
      return
    }
    var prev = root.centerSettledGroup
    root.centerSettledGroup = next
    if (prev === next) {
      root.centerAnimProgress = 1
      return
    }
    centerModuleAnim.stop()
    if (prev === "") {
      root.centerAnimFrom = ""
      root.centerAnimProgress = 1
      return
    }
    root.centerAnimFrom = prev
    root.centerAnimProgress = 0
    centerModuleAnim.restart()
  }

  function centerGroupVisible(group) {
    if (root.alertVisible) return false
    if (group === root.activeCenterGroup) return group !== ""
    return root.centerAnimProgress < 1 && root.centerAnimFrom === group
  }

  function centerGroupOffset(group) {
    var p = root.centerAnimProgress
    if (group === root.activeCenterGroup) {
      if (p >= 1) return 0
      return root.centerTravel() * (1 - root.centerEase(p))
    }
    if (group === root.centerAnimFrom && p < 1)
      return -root.centerTravel() * root.centerEase(p)
    return 0
  }

  function centerGroupOpacity(group) {
    var p = root.centerAnimProgress
    if (p >= 1) return group === root.activeCenterGroup ? 1 : 0
    if (group === root.activeCenterGroup) return Math.min(1, p * 1.35)
    if (group === root.centerAnimFrom) return Math.max(0, 1 - p * 1.35)
    return 0
  }

  function centerGroupScale(group) {
    var p = root.centerAnimProgress
    if (p >= 1) return 1
    if (group === root.activeCenterGroup)
      return 0.88 + 0.12 * root.centerEase(p)
    if (group === root.centerAnimFrom)
      return 1 - 0.12 * root.centerEase(p)
    return 1
  }

  function weatherConditionFor(code) {
    if (code < 0) return "—"
    if (code === 0) return "Clear sky"
    if (code === 1) return "Mainly clear"
    if (code === 2) return "Partly cloudy"
    if (code === 3) return "Overcast"
    if (code === 45 || code === 48) return "Fog"
    if (code === 51 || code === 53 || code === 55) return "Drizzle"
    if (code === 56 || code === 57) return "Freezing drizzle"
    if (code === 61 || code === 63 || code === 65) return "Rain"
    if (code === 66 || code === 67) return "Freezing rain"
    if (code === 71 || code === 73 || code === 75 || code === 77) return "Snow"
    if (code === 80 || code === 81 || code === 82) return "Rain showers"
    if (code === 85 || code === 86) return "Snow showers"
    if (code === 95) return "Thunderstorm"
    if (code === 96 || code === 99) return "Thunderstorm, hail"
    return "—"
  }

  function openPanel(key) {
    root.panelKey = key
    collapseTimer.stop()
    if (!root.dockLocked) root.hoverRevealed = true
  }

  onWorkspaceModeChanged: root.panelKey = ""

  function parseIslandConfig(raw) {
    var data = null
    try { data = JSON.parse(String(raw || "")) } catch (e) { data = null }
    var obj = data && typeof data === "object" ? data : null
    root.configuredFontFamily = obj && obj.fontFamily ? String(obj.fontFamily) : ""
    root.dockLocked = !!(obj && obj.bottomDockLocked === true)
    root.dockStocksOn = !(obj && obj.dockStocks === false)
    root.dockSysOn = !(obj && obj.dockSys === false)
    root.dockMediaOn = !(obj && obj.dockMedia === false)
    root.dockWeatherOn = !(obj && obj.dockWeather === false)
    root.dockHomelabOn = !(obj && obj.dockHomelab === false)
    root.dockDustOn = !(obj && obj.dockDust === false)
    root.dockCavaOn = !(obj && obj.dockCava === false)
    root.dockAutoCycle = !!(obj && obj.dockAutoCycle === true)
    root.sidebarToggles = !!(obj && obj.sidebarToggles === true)
    root.glitchEffects = !(obj && obj.glitchEffects === false)
    root.normalizeCenterGroup()
  }

  FileView {
    id: islandConfigFile
    path: root.home + "/.config/omarchy/dynamic-island.json"
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: root.parseIslandConfig(text())
    onLoadFailed: {
      root.configuredFontFamily = ""
      root.dockLocked = false
      root.dockStocksOn = true
      root.dockSysOn = true
      root.dockMediaOn = true
      root.dockWeatherOn = true
      root.dockHomelabOn = true
      root.dockDustOn = true
      root.dockCavaOn = true
      root.dockAutoCycle = false
      root.sidebarToggles = false
      root.glitchEffects = true
      root.centerGroup = "stocks"
    }
    onFileChanged: reload()
  }

  function refreshPortal() {
    var res = IpcRegistry.call("nik.dynamic-island.notify", "topShelf", [])
    if (res && res.ran) {
      var n = parseInt(String(res.output || "0"), 10)
      root.topInset = isFinite(n) ? Math.max(0, n) : 0
    } else {
      root.topInset = 0
    }
    var modeRes = IpcRegistry.call("nik.dynamic-island.notify", "layoutMode", [])
    if (modeRes && modeRes.ran) {
      var mode = String(modeRes.output || "").trim()
      if (mode !== "") root.workspaceMode = mode
    }
    var mediaRes = IpcRegistry.call("nik.dynamic-island.notify", "mediaPlaying", [])
    if (mediaRes && mediaRes.ran) {
      root.mediaPlaying = String(mediaRes.output || "").trim() === "1"
    }
    var infoRes = IpcRegistry.call("nik.dynamic-island.notify", "mediaInfo", [])
    if (infoRes && infoRes.ran) {
      try {
        var info = JSON.parse(String(infoRes.output || "").trim())
        if (info && typeof info === "object") {
          root.mediaPlaying = info.playing === true
          root.mediaHasMedia = info.hasMedia === true
          root.mediaIsMusic = info.isMusic === true
          root.mediaTitle = info.title ? String(info.title) : ""
          root.mediaArtist = info.artist ? String(info.artist) : ""
          root.mediaIdentity = info.identity ? String(info.identity) : ""
          root.mediaAlbum = info.album ? String(info.album) : ""
          root.mediaArtUrl = info.artUrl ? String(info.artUrl) : ""
          var pos = Number(info.position)
          root.mediaPosition = isFinite(pos) && pos >= 0 ? pos : 0
          var len = Number(info.length)
          root.mediaLength = isFinite(len) && len >= 0 ? len : 0
          root.mediaCanNext = info.canNext === true
          root.mediaCanPrevious = info.canPrevious === true
          root.mediaCanToggle = info.canToggle === true
        }
      } catch (e) {}
    }
  }

  function mediaControl(action) {
    var res = IpcRegistry.call("nik.dynamic-island.notify", "mediaControl", [String(action || "")])
    if (res && res.ran) root.refreshPortal()
  }

  function launchMediaApp() {
    var res = IpcRegistry.call("nik.dynamic-island.notify", "mediaActivate", [])
    if (res && res.ran) root.refreshPortal()
  }

  function colorToCss(c, alpha) {
    function h(v) {
      var s = Math.round(Math.max(0, Math.min(1, v)) * 255).toString(16)
      return ("0" + s).slice(-2)
    }
    if (alpha !== undefined && alpha !== null) {
      var a = Math.max(0, Math.min(1, Number(alpha)))
      return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + ","
        + Math.round(c.b * 255) + "," + a + ")"
    }
    return "#" + h(c.r) + h(c.g) + h(c.b)
  }

  readonly property string tickerMarkup: {
    if (!root.quotes || root.quotes.length === 0) return "STOCKS —"
    var symbolTone = root.colorToCss(root.accent)
    var priceTone = root.colorToCss(root.fg)
    var out = []
    for (var i = 0; i < root.quotes.length; i++) {
      var q = root.quotes[i]
      var down = q.state === "down"
      var tone = down ? root.colorToCss(root.urgent) : root.colorToCss(root.accent)
      var arrow = down ? "▼" : "▲"
      out.push("<span style=\"color:" + symbolTone + "; font-weight:bold\">" + q.sym + "</span> "
        + "<span style=\"color:" + priceTone + "\">" + q.price + "</span> "
        + "<span style=\"color:" + tone + "\">" + arrow + " " + q.pct + "</span>")
    }
    return out.join("    ·    ")
  }

  readonly property string sysInfoMarkup: {
    var l = root.colorToCss(root.labelColor)
    var v = root.colorToCss(root.fg)
    var sep = ' <span style="color:' + root.colorToCss(root.fg, 0.30) + '">·</span> '
    function item(label, value, color) {
      return '<span style="color:' + l + '; font-weight:bold">' + label + '</span> '
        + '<span style="color:' + (color || v) + '">' + root.escHtml(value) + '</span>'
    }
    return [
      item("UPTIME", root.uptimeText),
      item("DISK", root.storageValue(root.hddFreePct, root.hddFreeTb))
    ].join(sep)
  }

  readonly property string mediaInfoMarkup: {
    var l = root.colorToCss(root.labelColor)
    var v = root.colorToCss(root.fg)
    var m = root.colorToCss(root.fg, 0.34)
    if (!root.mediaHasMedia) return '<span style="color:' + m + '">NO MEDIA LOADED</span>'
    var title = String(root.mediaTitle || "").trim()
    var artist = String(root.mediaArtist || "").trim()
    var label = root.mediaPlaying ? "NOW PLAYING" : "PAUSED"
    var text = title !== "" && artist !== "" ? title + " — " + artist
      : (title !== "" ? title : (artist !== "" ? artist : String(root.mediaIdentity || "MEDIA")))
    var pos = root.mediaLength > 0
      ? root.formatClockTime(root.mediaPosition) + " / " + root.formatClockTime(root.mediaLength)
      : (root.mediaPosition > 0 ? root.formatClockTime(root.mediaPosition) : "—")
    return '<span style="color:' + l + '; font-weight:bold">' + label + '</span> '
      + '<span style="color:' + v + '">' + root.escHtml(text) + '</span>'
      + ' <span style="color:' + m + '">·</span> '
      + '<span style="color:' + v + '">' + root.escHtml(pos) + '</span>'
  }

  readonly property string weatherInfoMarkup: {
    var l = root.colorToCss(root.labelColor)
    var v = root.colorToCss(root.fg)
    var sep = ' <span style="color:' + root.colorToCss(root.fg, 0.30) + '">·</span> '
    function item(label, value) {
      return '<span style="color:' + l + '; font-weight:bold">' + label + '</span> '
        + '<span style="color:' + v + '">' + root.escHtml(value) + '</span>'
    }
    if (root.weatherCode < 0)
      return '<span style="color:' + root.colorToCss(root.fg, 0.34) + '">WEATHER —</span>'
    var cond = root.weatherPlace + " " + root.weatherCondition
    var daylight = root.weatherDaylight
    if (root.weatherDaylightDelta !== "—")
      daylight += " (" + root.weatherDaylightDelta + ")"
    return [
      item("WEATHER", cond),
      item("SUNRISE", root.weatherSunrise),
      item("SUNSET", root.weatherSunset),
      item("DAYLIGHT", daylight),
      item("PRESSURE", root.weatherPressure)
    ].join(sep)
  }

  function refreshWeather() {
    if (weatherProc.running) return
    weatherProc.running = true
  }

  function refreshStocks() {
    if (stocksProc.running) return
    stocksProc.running = true
  }

  function refreshLan() {
    if (lanProc.running) return
    lanProc.running = true
  }

  function refreshWan() {
    if (wanProc.running) return
    wanProc.running = true
  }

  function formatWanRegion(raw) {
    var s = String(raw || "").trim()
    if (s === "" || s === "auto" || s === "?") return ""
    return s.split("-").map(function(part) {
      if (part.length === 0) return part
      if (part.length <= 3 && /^[a-z]+$/.test(part)) return part.toUpperCase()
      return part.charAt(0).toUpperCase() + part.slice(1)
    }).join(" ")
  }

  function refreshRam() {
    if (ramProc.running) return
    ramProc.running = true
  }

  function updateNetSpark(samples) {
    var list = Array.isArray(samples) ? samples : []
    var minV = Infinity
    var maxV = -Infinity
    for (var i = 0; i < list.length; i++) {
      var sample = Number(list[i])
      if (!isFinite(sample) || sample < 0) continue
      if (sample < minV) minV = sample
      if (sample > maxV) maxV = sample
    }
    if (!isFinite(minV) || !isFinite(maxV)) return
    root.netSparkSpan = Math.max(20, maxV - minV)
    root.netSparkMid = (minV + maxV) / 2
  }

  function recordPing(raw) {
    var m = /time[=<]([0-9.]+)\s*ms/.exec(String(raw || ""))
    var value = m ? Number(m[1]) : -1
    var next = root.pingSamples.slice()
    next.push(value)
    while (next.length > root.maxLatencySamples) next.shift()
    root.pingSamples = next
    root.updateNetSpark(next)
    if (root.networkAlertsSuppressed()) {
      root.netFailRun = 0
      root.netOutageAlerted = false
      return
    }
    if (value < 0) {
      root.netFailRun += 1
      if (root.netFailRun >= 4 && !root.netOutageAlerted) {
        root.netOutageAlerted = true
        root.triggerAlert("INTERNET DOWN · 4 FAILED PINGS", "internet")
      }
    } else {
      root.netFailRun = 0
      root.netOutageAlerted = false
    }
  }

  function parseSshAlert(raw) {
    var current = ({})
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var line = String(lines[i] || "").trim()
      if (!line) continue
      var tab = line.indexOf("\t")
      var peer = tab >= 0 ? line.slice(0, tab) : line
      var host = tab >= 0 ? line.slice(tab + 1) : peer
      if (!peer) continue
      var key = peer + "\t" + (host || peer)
      current[key] = true
      if (root.sshBaselineReady && !root.sshSeenPeers[key]
          && !root.networkAlertsSuppressed()) {
        var label = String(host || peer || "").toUpperCase()
        root.triggerAlert("INCOMING SSH · " + label, "ssh:" + key)
      }
    }
    root.sshSeenPeers = current
    root.sshBaselineReady = true
  }

  function parseVpnMonitor(raw) {
    var s = String(raw || "").trim()
    if (s === "") s = "Unknown"
    root.vpnMonState = s
    if (root.networkAlertsSuppressed()) {
      root.vpnWasConnected = false
      root.vpnDropAlerted = false
      root.vpnFailRun = 0
      root.vpnConnectedRun = 0
      return
    }
    if (s === "Connected") {
      root.vpnFailRun = 0
      root.vpnConnectedRun += 1
      if (!root.vpnWasConnected) root.vpnWasConnected = true
      if (root.vpnConnectedRun >= 3) root.vpnDropAlerted = false
      return
    }
    root.vpnConnectedRun = 0
    if (s === "Disconnected") {
      root.vpnWasConnected = false
      root.vpnDropAlerted = false
      root.vpnFailRun = 0
      return
    }
    if (s === "Unavailable" || s === "Interrupted" || s === "Unknown") {
      if (!root.vpnWasConnected || root.vpnDropAlerted) return
      root.vpnFailRun += 1
      // Require sustained failure (3 polls = ~7.5s) before calling it a drop,
      // and cool down after alert.
      if (root.vpnFailRun >= 3) {
        root.vpnFailRun = 0
        root.vpnWasConnected = false
        root.vpnDropAlerted = true
        var now = Date.now()
        if (now - root.vpnLastAlertAt >= 60000) {
          root.vpnLastAlertAt = now
          root.triggerAlert("VPN QUIT UNEXPECTEDLY", "vpn")
        }
      }
      return
    }
    root.vpnWasConnected = false
  }

  Component.onCompleted: {
    root.centerSettledGroup = root.activeCenterGroup
    root.centerAnimReady = true
    refreshWeather()
    refreshStocks()
    refreshLan()
    if (root.cavaActive) cavaRestartTimer.restart()
  }

  Timer {
    interval: 600000
    repeat: true
    running: true
    triggeredOnStart: true
    onTriggered: root.refreshWeather()
  }

  Timer {
    interval: 60000
    repeat: true
    running: true
    triggeredOnStart: true
    onTriggered: root.refreshStocks()
  }

  Timer {
    interval: 30000
    repeat: true
    running: true
    triggeredOnStart: true
    onTriggered: root.refreshLan()
  }

  Timer {
    interval: 5000
    repeat: true
    running: true
    triggeredOnStart: true
    onTriggered: root.refreshRam()
  }

  // Critical network/infra alerts are meaningless while a laptop lid is shut
  // or while the machine is waking: network, VPN and SSH teardown. Suppress
  // them while closed and re-baseline for a short grace period on wake.
  Process {
    id: lidStateProc
    running: false
    command: ["sh", "-c", "grep -qs closed /proc/acpi/button/lid/LID*/state"]
    onExited: function(code) {
      var closed = code === 0
      if (closed === root.lidClosed) return
      root.lidClosed = closed
      root.resetAlertBaselines()
      if (!closed) root.beginNetworkGrace(root.resumeGraceMs)
    }
  }

  Timer {
    id: lidPollTimer
    interval: 500
    repeat: true
    running: true
    triggeredOnStart: true
    onTriggered: if (!lidStateProc.running) lidStateProc.running = true
  }

  Timer {
    id: alertHeartbeatTimer
    interval: 1000
    repeat: true
    running: true
    onTriggered: {
      var now = Date.now()
      if (now - root.lastHeartbeatMs > 3000) root.handleSystemResume(now)
      else root.lastHeartbeatMs = now
    }
  }

  Timer {
    interval: 1000
    repeat: true
    running: true
    triggeredOnStart: true
    onTriggered: {
      if (!pingProc.running) pingProc.running = true
    }
  }

  SequentialAnimation {
    running: root.alertDotVisible && Style.duration(1000) > 0
    loops: Animation.Infinite
    NumberAnimation {
      target: root
      property: "alertDotPulse"
      from: 1.0
      to: 0.35
      duration: 700
      easing.type: Easing.InOutQuad
    }
    NumberAnimation {
      target: root
      property: "alertDotPulse"
      from: 0.35
      to: 1.0
      duration: 700
      easing.type: Easing.InOutQuad
    }
  }

  Timer {
    id: alertAutoTimer
    interval: 7000
    repeat: false
    onTriggered: root.autoDismissAlert()
  }

  Timer {
    interval: 2500
    repeat: true
    running: true
    triggeredOnStart: true
    onTriggered: {
      if (!sshMonitorProc.running) sshMonitorProc.running = true
    }
  }

  Process {
    id: sshMonitorProc
    running: false
    command: ["bash", root.home + "/.config/omarchy/plugins/nik.ssh/bin/ssh-sessions.sh"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.parseSshAlert(text)
    }
    stderr: StdioCollector { waitForEnd: true }
  }

  Timer {
    interval: 250
    repeat: true
    running: true
    triggeredOnStart: true
    onTriggered: root.refreshPortal()
  }

  Timer {
    id: autoCycleTimer
    interval: 30000
    repeat: true
    running: root.dockAutoCycle && root.enabledCenterGroups.length > 1
      && !root.mediaPlaying
    onTriggered: root.cycleCenterGroup()
  }

  NumberAnimation {
    id: centerModuleAnim
    target: root
    property: "centerAnimProgress"
    from: 0
    to: 1
    duration: 420
    easing.type: Easing.Linear
    onFinished: {
      root.centerAnimProgress = 1
      root.centerAnimFrom = ""
    }
  }

  Timer {
    id: collapseTimer
    interval: 300
    repeat: false
    onTriggered: {
      if (root.panelKey !== "") root.panelKey = ""
      if (!root.dockLocked) root.hoverRevealed = false
    }
  }

  Timer {
    id: wanRefreshTimer
    interval: 60000
    repeat: true
    running: root.panelKey === "lan"
    triggeredOnStart: true
    onTriggered: root.refreshWan()
  }





  Process {
    id: weatherProc
    running: false
    command: ["sh", "-c", `f="$HOME/.local/state/omarchy/settings/weather.json"; name=$(jq -r '.name // empty' "$f" 2>/dev/null); lat=$(jq -r '.latitude // empty' "$f" 2>/dev/null); lon=$(jq -r '.longitude // empty' "$f" 2>/dev/null); [ -z "$lat" ] && lat=52.68333; [ -z "$lon" ] && lon=0.93333; out=$(curl -fsS --max-time 8 "https://api.open-meteo.com/v1/forecast?latitude=$lat&longitude=$lon&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m,precipitation,pressure_msl&daily=temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset&timezone=auto&past_days=1&forecast_days=2" 2>/dev/null | jq -r '[.current.temperature_2m, .current.apparent_temperature, .current.relative_humidity_2m, .current.weather_code, .current.wind_speed_10m, .current.precipitation, .current.pressure_msl, .daily.temperature_2m_max[1], .daily.temperature_2m_min[1], .daily.precipitation_probability_max[1], .daily.sunrise[1], .daily.sunset[1], .daily.sunrise[0], .daily.sunset[0]] | @tsv' 2>/dev/null); [ -n "$out" ] && printf '%s\\t%s\\n' "$name" "$out"`]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var raw = String(text || "").trim()
        if (raw === "") return
        var nl = raw.indexOf("\t")
        var rest = nl >= 0 ? raw.slice(nl + 1) : raw
        var place = nl >= 0 ? raw.slice(0, nl).trim() : ""
        var parts = rest.split("\t")
        if (parts.length < 12) return
        function numAt(i, fallback) {
          var rawVal = parts[i]
          var s = rawVal === undefined || rawVal === null ? "" : String(rawVal).trim()
          if (s === "" || s === "null") return fallback
          var n = Number(s)
          return isFinite(n) ? n : fallback
        }
        var cur = numAt(0, NaN)
        if (!isFinite(cur)) return
        if (place !== "") root.weatherPlace = place
        root.weatherTempC = cur
        root.weatherTemp = Math.round(cur) + "°C"
        root.weatherFeels = Math.round(numAt(1, cur)) + "°C"
        root.weatherHumidity = Math.round(numAt(2, 0)) + "%"
        root.weatherCode = Math.round(numAt(3, -1))
        root.weatherWind = Math.round(numAt(4, 0)) + " km/h"
        root.weatherPrecip = numAt(5, 0).toFixed(1) + " mm"
        var pressure = numAt(6, NaN)
        root.weatherPressure = isFinite(pressure) ? Math.round(pressure) + " hPa" : "—"
        root.weatherHigh = Math.round(numAt(7, cur)) + "°C"
        root.weatherLow = Math.round(numAt(8, cur)) + "°C"
        var pop = numAt(9, -1)
        root.weatherPop = pop >= 0 ? Math.round(pop) + "%" : "—"
        var sunriseRaw = String(parts[10] === undefined || parts[10] === null ? "" : parts[10]).trim()
        var sunsetRaw = String(parts[11] === undefined || parts[11] === null ? "" : parts[11]).trim()
        root.weatherSunrise = root.clockFromIso(sunriseRaw)
        root.weatherSunset = root.clockFromIso(sunsetRaw)
        root.weatherDaylight = root.daylightBetween(sunriseRaw, sunsetRaw)
        var prevRiseRaw = String(parts[12] === undefined || parts[12] === null ? "" : parts[12]).trim()
        var prevSetRaw = String(parts[13] === undefined || parts[13] === null ? "" : parts[13]).trim()
        root.weatherDaylightDelta = root.daylightDelta(prevRiseRaw, prevSetRaw, sunriseRaw, sunsetRaw)
      }
    }
  }

  Timer {
    interval: 30000
    repeat: true
    running: true
    triggeredOnStart: true
    onTriggered: root.refreshStorage()
  }

  Process {
    id: storageProc
    running: false
    command: ["sh", "-c",
      "for p in /; do df -P -B1 \"$p\" 2>/dev/null | " +
      "awk -v p=\"$p\" 'NR==2 {print p \"|\" $2 \"|\" $4 \"|\" $6}'; done"
    ]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.parseStorage(text)
    }
    stderr: StdioCollector { waitForEnd: true }
  }

  Timer {
    interval: 30000
    repeat: true
    running: true
    triggeredOnStart: true
    onTriggered: if (!uptimeProc.running) uptimeProc.running = true
  }

  Process {
    id: uptimeProc
    running: false
    command: ["sh", "-c", "cut -d' ' -f1 /proc/uptime 2>/dev/null"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var n = parseFloat(String(text || "").trim())
        root.uptimeSec = isFinite(n) && n >= 0 ? n : -1
      }
    }
    stderr: StdioCollector { waitForEnd: true }
  }

  Process {
    id: stocksProc
    running: false
    command: ["sh", root.stocksScript]
    onRunningChanged: if (running) root.stockBuffer = []
    stdout: SplitParser {
      onRead: data => {
        var line = String(data || "").trim()
        if (!line) return
        var parts = line.split("|")
        if (parts.length < 6) return
        if (parts[1] === "--" || parts[1] === "") return
        root.stockBuffer = root.stockBuffer.concat([{
          sym: parts[0], price: parts[1], change: parts[2],
          pct: parts[3], state: parts[4]
        }])
      }
    }
    onExited: {
      if (root.stockBuffer.length > 0) {
        root.quotes = root.stockBuffer
        root.tickerOffset = 0
      }
      root.stockBuffer = []
    }
  }

  Process {
    id: ramProc
    running: false
    command: ["sh", "-c", "awk '/^MemTotal:/{t=$2} /^MemAvailable:/{a=$2} /^SwapTotal:/{st=$2} /^SwapFree:/{sf=$2} END{if(t>0) printf \"%d|%.1f|%.1f|%.1f|%.1f|%.1f\\n\", ((t-a)*100/t+0.5), ((t-a)/1048576), (t/1048576), (a/1048576), ((st-sf)/1048576), (st/1048576); else print \"—\"}' /proc/meminfo"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var s = String(text || "").trim()
        if (s === "") { root.ramText = "—"; return }
        var p = s.split("|")
        var pct = Number(p[0])
        if (isFinite(pct)) {
          root.ramPercent = pct
          root.ramText = Math.round(pct) + "%"
        }
        if (p.length >= 6) {
          root.ramUsed = p[1]
          root.ramTotal = p[2]
          root.ramAvailable = p[3]
          root.ramSwapUsed = p[4]
          root.ramSwapTotal = p[5]
        }
      }
    }
    stderr: StdioCollector { waitForEnd: true }
  }

  Process {
    id: lanProc
    running: false
    command: ["sh", "-c", `echo "gw|$(ip route show default 2>/dev/null | awk '{print $3; exit}')"; ip -4 -o addr show scope global 2>/dev/null | awk '$2 !~ /^(lo|tun|wg|docker|br-|veth|virbr)/ {split($4,a,"/"); print $2 "|" a[1] "|" a[2]}'`]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var raw = String(text || "").trim()
        if (raw === "") { root.lanIp = "—"; return }
        var lines = raw.split(/\n/)
        var gw = ""
        var entries = []
        for (var i = 0; i < lines.length; i++) {
          var line = String(lines[i] || "").trim()
          if (line === "") continue
          if (line.indexOf("gw|") === 0) { gw = line.slice(3).trim(); continue }
          var p = line.split("|")
          if (p.length >= 2 && p[1] !== "") {
            entries.push({ iface: p[0], ip: p[1], prefix: p.length > 2 ? p[2] : "" })
          }
        }
        var chosen = null
        for (var j = 0; j < entries.length; j++) {
          if (/^192\.168\./.test(entries[j].ip)) { chosen = entries[j]; break }
        }
        if (!chosen && entries.length > 0) chosen = entries[0]
        root.lanIp = chosen ? chosen.ip : "—"
        root.lanIface = chosen ? chosen.iface : "—"
        root.lanPrefix = chosen && chosen.prefix ? "/" + chosen.prefix : ""
        root.lanGateway = gw !== "" ? gw : "—"
      }
    }
  }

  Process {
    id: wanProc
    running: false
    command: ["sh", "-c",
      "ip=$(curl -fsS --max-time 5 'http://ip-api.com/json/?fields=query' 2>/dev/null | jq -r '.query // empty' 2>/dev/null); " +
      "[ -z \"$ip\" ] && ip=$(curl -fsS --max-time 5 https://api.ipify.org 2>/dev/null); " +
      "printf '%s\\n' \"$ip\""
    ]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var raw = String(text || "").trim()
        var ip = raw
        var valid = ip !== "" && !isNaN(Number(ip.split(".")[0])) && ip.indexOf(" ") === -1
        if (!valid) ip = ""
        root.wanIp = ip !== "" ? ip : "—"
        root.wanRegion = ""
        root.wanViaVpn = false
      }
    }
    stderr: StdioCollector { waitForEnd: true }
  }

  Process {
    id: pingProc
    running: false
    command: ["ping", "-n", "-c", "1", "-W", "1", "1.1.1.1"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.recordPing(text)
    }
  }

  // ---- stereo cava visualizer (replaces ticker while media plays) ----------
  onCavaActiveChanged: {
    if (root.cavaActive) {
      cavaRestartTimer.restart()
    } else {
      cavaProcess.running = false
      root.cavaBars = []
    }
  }

  Timer {
    id: cavaRestartTimer
    interval: 180
    repeat: false
    onTriggered: if (root.cavaActive && !cavaProcess.running) cavaProcess.running = true
  }

  Process {
    id: cavaProcess
    running: false
    command: ["bash", "-c", 'exec cava -p "$1" 2>/dev/null', "cava", root.cavaConfigPath]
    stdout: SplitParser {
      onRead: function(line) {
        var t = String(line || "").trim()
        if (t === "") return
        if (t.endsWith(";")) t = t.slice(0, -1)
        var parts = t.split(";")
        if (parts.length !== root.cavaBarCount) return
        var values = []
        for (var i = 0; i < parts.length; i++)
          values.push(parseInt(parts[i], 10) || 0)
        root.cavaBars = values
      }
    }
    onExited: function() {
      if (root.cavaActive) cavaRestartTimer.restart()
    }
  }

  // Dedicated fast 60fps / unsmoothed cava stream for the right popout
  // waveform, so transients react immediately without changing the smooth
  // look of the bar visualizers.
  onCavaWaveActiveChanged: {
    if (root.cavaWaveActive) {
      cavaWaveRestartTimer.restart()
    } else {
      cavaWaveProcess.running = false
      root.cavaWaveBars = []
    }
  }

  Timer {
    id: cavaWaveRestartTimer
    interval: 100
    repeat: false
    onTriggered: if (root.cavaWaveActive && !cavaWaveProcess.running)
      cavaWaveProcess.running = true
  }

  Process {
    id: cavaWaveProcess
    running: false
    command: ["bash", "-c", 'exec cava -p "$1" 2>/dev/null', "cava", root.cavaWaveConfigPath]
    stdout: SplitParser {
      onRead: function(line) {
        var t = String(line || "").trim()
        if (t === "") return
        if (t.endsWith(";")) t = t.slice(0, -1)
        var parts = t.split(";")
        if (parts.length !== root.cavaBarCount) return
        var values = []
        for (var i = 0; i < parts.length; i++)
          values.push(parseInt(parts[i], 10) || 0)
        root.cavaWaveBars = values
      }
    }
    onExited: function() {
      if (root.cavaWaveActive) cavaWaveRestartTimer.restart()
    }
  }

  ShellIpc {
    target: "nik.bottom-bar"

    function show(): string {
      collapseTimer.stop()
      root.hoverRevealed = true
      return "ok"
    }

    function hide(): string {
      if (root.dockLocked) return "locked"
      collapseTimer.stop()
      root.panelKey = ""
      root.hoverRevealed = false
      return "ok"
    }

    function toggle(): string {
      if (root.dockLocked) return "locked"
      collapseTimer.stop()
      if (root.revealed) {
        root.panelKey = ""
        root.hoverRevealed = false
      } else {
        root.hoverRevealed = true
      }
      return root.revealed ? "shown" : "hidden"
    }
  }

  Behavior on netSparkMid {
    NumberAnimation { duration: 460; easing.type: Easing.OutCubic }
  }
  Behavior on netSparkSpan {
    NumberAnimation { duration: 460; easing.type: Easing.OutCubic }
  }
  onNetSparkMidChanged: if (spark) spark.requestPaint()
  onNetSparkSpanChanged: if (spark) spark.requestPaint()

  onPingSamplesChanged: {
    if (spark) spark.kick()
  }
  onCavaBarsChanged: {
    if (cavaCanvas.visible) cavaCanvas.requestPaint()
    if (mediaCavaCanvas.visible) mediaCavaCanvas.requestPaint()
  }

  PanelWindow {
    id: win

    anchors {
      left: true
      right: true
      bottom: true
    }
    implicitHeight: root.barHeight + root.panelOverflow
    color: "transparent"
    exclusionMode: ExclusionMode.Normal
    // Tiling/scrolling reserves the 10px strip (or 34px when locked); floating
    // reserves nothing and stays hidden unless hovered or locked open.
    exclusiveZone: root.dockLocked ? root.barHeight : (root.floatingMode ? 0 : root.stripHeight)
    WlrLayershell.namespace: "nik.bottom-bar"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    // Hidden: tiling keeps the 10px strip interactive, floating keeps only an
    // invisible bottom wake edge. Revealed: the bottom bar takes input. The
    // panel card is display-only and sits outside the input region.
    mask: Region {
      Region {
        x: 0
        y: win.height - (root.revealed ? root.barHeight : (root.floatingMode ? root.wakeHeight : root.stripHeight))
        width: win.width
        height: root.revealed ? root.barHeight : (root.floatingMode ? root.wakeHeight : root.stripHeight)
        radius: 0
      }
    }

    HoverHandler {
      id: barHover
      onHoveredChanged: {
        if (hovered) {
          collapseTimer.stop()
          if (!root.dockLocked) root.hoverRevealed = true
        } else {
          if (!root.dockLocked || root.panelKey !== "") collapseTimer.restart()
        }
      }
    }

    Rectangle {
      id: bar
      anchors {
        left: parent.left
        right: parent.right
        bottom: parent.bottom
      }
      height: root.barVisibleHeight
      color: root.bgColor
      clip: true

      Behavior on height {
        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
      }

      RowLayout {
        id: content
        anchors {
          fill: parent
          leftMargin: 14
          rightMargin: 14
        }
        spacing: 10
        readonly property real moduleWidth: Math.ceil(Math.max(
          root.workspaceVisibleWidth, tempRow.implicitWidth, batRamRow.implicitWidth,
          netRow.implicitWidth, lanRow.implicitWidth, lockRow.implicitWidth + 18))
        opacity: root.revealed ? 1 : 0
        enabled: root.revealed

        Behavior on opacity {
          NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
        }

        component Label: Text {
          anchors.verticalCenter: parent.verticalCenter
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          color: root.labelColor
          font.letterSpacing: 0.7
          textFormat: Text.PlainText
        }

        component Value: Text {
          anchors.verticalCenter: parent.verticalCenter
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          color: root.fg
          textFormat: Text.PlainText
        }

        component Rule: Rectangle {
          Layout.preferredWidth: 1
          Layout.preferredHeight: 14
          Layout.alignment: Qt.AlignVCenter
          color: Util.alpha(root.fg, 0.16)
        }

        RowLayout {
          id: leftGroup
          Layout.preferredHeight: content.height
          spacing: 10

          Item {
            id: workspaceSlot
            Layout.preferredWidth: content.moduleWidth
            Layout.preferredHeight: content.height
            clip: true

            Row {
              id: workspaceRow
              height: 24
              anchors.verticalCenter: parent.verticalCenter
              spacing: root.workspaceBarGap
              x: Math.round(parent.width / 2
                - (root.workspaceActiveIndex
                    * (root.workspaceBarWidth + root.workspaceBarGap)
                  + root.workspaceBarWidth / 2))
              Behavior on x {
                NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
              }

              Repeater {
                model: root.workspaceIds()
                delegate: Rectangle {
                  id: wsCell
                  required property int modelData
                  readonly property var workspace: root.workspaceById(modelData)
                  readonly property bool shown: root.workspaceMonitor !== null
                    && root.workspaceMonitor.activeWorkspace !== null
                    && root.workspaceMonitor.activeWorkspace.id === modelData
                  readonly property bool occupied: workspace !== null
                    && workspace.toplevels !== null
                    && workspace.toplevels.values.length > 0
                  width: root.workspaceBarWidth
                  height: 24
                  radius: 7
                  color: shown
                    ? Util.alpha(root.accent, 0.24)
                    : (wsMouse.containsMouse
                      ? Util.alpha(root.accent, 0.14)
                      : (occupied
                        ? Util.alpha(root.fg, 0.09)
                        : Util.alpha(root.fg, 0.04)))
                  Behavior on color { ColorAnimation { duration: 110 } }

                  Text {
                    id: wsText
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: String(root.workspaceSlotOf(wsCell.modelData))
                    color: wsCell.shown ? root.accent
                      : (wsCell.occupied ? root.fg : root.faint)
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: wsCell.shown
                  }

                  MouseArea {
                    id: wsMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: wsCell.shown ? Qt.ArrowCursor : Qt.PointingHandCursor
                    onClicked: if (!wsCell.shown) root.focusWorkspace(wsCell.modelData)
                  }
                }
              }
            }
          }

          Rule {}

          Item {
            id: tempSlot
            Layout.preferredWidth: content.moduleWidth
            Layout.preferredHeight: content.height
            Rectangle {
              anchors.fill: parent
              radius: 6
              color: root.panelKey === "temp"
                ? Util.alpha(root.accent, 0.16)
                : (tempArea.containsMouse ? Util.alpha(root.accent, 0.08) : "transparent")
              Behavior on color { ColorAnimation { duration: 110 } }
            }
            Row {
              id: tempRow
              height: parent.height
              anchors.horizontalCenter: parent.horizontalCenter
              spacing: 5
              Text {
                visible: root.weatherWarningActive
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: ""
                color: "#F0E020"
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
              }
              Label { text: "TEMP" }
              Value {
                text: root.weatherTemp
                color: root.tempLow ? root.urgent : root.fg
              }
            }
            MouseArea {
              id: tempArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: root.openPanel("temp")
              onExited: if (root.panelKey === "temp") root.panelKey = ""
            }
          }

          Rule {}

          Item {
            id: batRamSlot
            Layout.preferredWidth: content.moduleWidth
            Layout.preferredHeight: content.height
            Rectangle {
              anchors.fill: parent
              radius: 6
              color: (root.panelKey === "bat" || root.panelKey === "ram")
                ? Util.alpha(root.accent, 0.16)
                : ((batArea.containsMouse || ramArea.containsMouse)
                  ? Util.alpha(root.accent, 0.08) : "transparent")
              Behavior on color { ColorAnimation { duration: 110 } }
            }
            Row {
              id: batRamRow
              height: parent.height
              anchors.horizontalCenter: parent.horizontalCenter
              spacing: 4

              Item {
                id: batPart
                width: batPartRow.implicitWidth
                height: parent.height
                Row {
                  id: batPartRow
                  height: parent.height
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: 5
                  Label { text: "BAT" }
                  Value {
                    text: root.batteryText
                    color: root.batteryLow ? root.urgent : root.fg
                  }
                }
              }

              Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: "·"
                color: root.faint
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
              }

              Item {
                id: ramPart
                width: ramPartRow.implicitWidth
                height: parent.height
                Row {
                  id: ramPartRow
                  height: parent.height
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: 5
                  Label { text: "RAM" }
                  Value {
                    text: root.ramText
                    color: root.ramHigh ? root.urgent : root.fg
                  }
                }
              }
            }

            // Split the full combined slot so hovering anywhere in the left
            // half opens the battery card and anywhere in the right half the
            // memory card (rather than only the text glyphs).
            MouseArea {
              id: batArea
              anchors.left: parent.left
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              width: parent.width / 2
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: root.openPanel("bat")
              onExited: if (root.panelKey === "bat") root.panelKey = ""
            }
            MouseArea {
              id: ramArea
              anchors.right: parent.right
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              width: parent.width / 2
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: root.openPanel("ram")
              onExited: if (root.panelKey === "ram") root.panelKey = ""
            }
          }
        }
        Rule {}

        Item {
          id: tickerViewport
          Layout.fillWidth: true
          Layout.minimumWidth: 120
          Layout.preferredHeight: 18
          Layout.alignment: Qt.AlignVCenter
          clip: true

          component CavaBars: Canvas {
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onVisibleChanged: if (visible) requestPaint()

            onPaint: {
              var ctx = getContext("2d")
              ctx.clearRect(0, 0, width, height)
              if (width <= 0 || height <= 0) return
              var half = root.cavaChannelBars
              var gap = 10
              var inset = root.cavaLabelInset
              var usable = Math.max(1, width - gap - inset * 2)
              var channelW = usable / 2
              var slot = channelW / half
              var barGap = Math.min(3, Math.max(1, slot * 0.3))
              var barW = Math.max(1, slot - barGap)
              ctx.fillStyle = root.colorToCss(root.accent)
              function drawChannel(offset, x0) {
                for (var i = 0; i < half; i++) {
                  var level = Math.max(0, Math.min(100,
                    Number(root.cavaBars[offset + i] || 0)))
                  var x = x0 + i * slot + (slot - barW) / 2
                  var drawW = Math.max(1, Math.round(barW))
                  if (level <= 0) {
                    // Resting bars: a thin half-pixel floor instead of a
                    // full-height idle bar, so the baseline stays subtle.
                    ctx.fillRect(Math.round(x), height - 0.5, drawW, 0.5)
                    continue
                  }
                  var barH = Math.max(1, height * level / 100)
                  ctx.fillRect(Math.round(x), Math.round(height - barH),
                    drawW, Math.ceil(barH))
                }
              }
              drawChannel(0, inset)
              drawChannel(half, inset + channelW + gap)
            }
          }

          component CavaLabels: Item {
            Text {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              width: root.cavaLabelInset
              horizontalAlignment: Text.AlignHCenter
              textFormat: Text.PlainText
              text: "L"
              color: root.labelColor
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 0.5
            }

            Text {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              width: root.cavaLabelInset
              horizontalAlignment: Text.AlignHCenter
              textFormat: Text.PlainText
              text: "R"
              color: root.labelColor
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 0.5
            }
          }

          component MediaControlButton: Rectangle {
            id: mediaButton
            property string glyph: ""
            property bool available: true
            property bool primary: false
            signal clicked()
            width: 20
            height: 16
            radius: 4
            color: mediaArea.containsMouse && available
              ? Util.alpha(root.accent, 0.22)
              : (primary ? Util.alpha(root.accent, 0.10) : "transparent")
            border.width: primary ? 1 : 0
            border.color: Util.alpha(root.accent, 0.35)
            opacity: available ? 1 : 0.32

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: mediaButton.glyph
              color: mediaButton.available
                ? (mediaButton.primary ? root.accent : root.fg)
                : root.faint
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            MouseArea {
              id: mediaArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: mediaButton.available ? Qt.PointingHandCursor : Qt.ArrowCursor
              enabled: mediaButton.available
              onClicked: mediaButton.clicked()
            }
          }

          component HomelabTrace: RowLayout {
            id: trace
            property string label: ""
            property var samples: []
            Layout.fillWidth: true
            Layout.preferredHeight: 18
            spacing: 6
            readonly property real lastValue: {
              var list = trace.samples || []
              return list.length > 0 ? Number(list[list.length - 1]) : -1
            }
            onSamplesChanged: traceCanvas.requestPaint()

            Text {
              Layout.alignment: Qt.AlignVCenter
              textFormat: Text.PlainText
              text: trace.label
              color: root.labelColor
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 0.7
            }

            Canvas {
              id: traceCanvas
              Layout.fillWidth: true
              Layout.minimumWidth: 26
              Layout.preferredHeight: 16
              Layout.alignment: Qt.AlignVCenter
              onWidthChanged: requestPaint()
              onHeightChanged: requestPaint()
              onVisibleChanged: if (visible) requestPaint()

              onPaint: {
                var ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                var list = trace.samples || []
                if (list.length < 1 || width <= 0 || height <= 0) return
                var minV = Infinity
                var maxV = -Infinity
                for (var i = 0; i < list.length; i++) {
                  var sample = Number(list[i])
                  if (!isFinite(sample) || sample < 0) continue
                  if (sample < minV) minV = sample
                  if (sample > maxV) maxV = sample
                }
                if (!isFinite(minV) || !isFinite(maxV)) return
                var span = Math.max(20, maxV - minV)
                var mid = (minV + maxV) / 2
                var inner = height - 4
                function yFor(v) {
                  var norm = Math.max(-0.5, Math.min(0.5, (v - mid) / span))
                  return height / 2 - norm * inner
                }
                var step = width / Math.max(1, root.maxLatencySamples - 1)
                var startX = width - (list.length - 1) * step
                var online = trace.lastValue >= 0
                ctx.lineWidth = 1.4
                ctx.lineJoin = "round"
                ctx.lineCap = "round"
                ctx.strokeStyle = online ? root.colorToCss(root.accent) : root.colorToCss(root.urgent)
                ctx.beginPath()
                var started = false
                for (var j = 0; j < list.length; j++) {
                  var v = Number(list[j])
                  var x = startX + j * step
                  if (!isFinite(v) || v < 0) { started = false; continue }
                  var y = yFor(v)
                  if (!started) { ctx.moveTo(x, y); started = true }
                  else ctx.lineTo(x, y)
                }
                ctx.stroke()
                var last = Number(list[list.length - 1])
                if (last >= 0) {
                  ctx.fillStyle = root.colorToCss(root.accent)
                  ctx.beginPath()
                  ctx.arc(width, yFor(last), 1.5, 0, Math.PI * 2)
                  ctx.fill()
                }
              }
            }

            Text {
              Layout.alignment: Qt.AlignVCenter
              Layout.preferredWidth: 40
              horizontalAlignment: Text.AlignRight
              textFormat: Text.PlainText
              text: trace.lastValue >= 0 ? Math.round(trace.lastValue) + " ms" : "—"
              color: trace.lastValue >= 0 ? root.fg : root.urgent
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          // Each info group lives in its own clipped slab. Changing groups
          // rolls the old slab up out of view while the next rises from below
          // and settles, with a slight shrink/fade at the edges like a cylinder.
          Item {
            id: stocksModule
            readonly property string groupKey: "stocks"
            width: parent.width
            height: parent.height
            visible: root.centerGroupVisible(groupKey)
            opacity: root.centerGroupOpacity(groupKey)
            y: root.centerGroupOffset(groupKey)
            scale: root.centerGroupScale(groupKey)
            transformOrigin: Item.Center
            z: 1

            Row {
              id: tickerStrip
              anchors.verticalCenter: parent.verticalCenter
              x: -root.tickerOffset
              spacing: 36

              Text {
                id: tickerCopyA
                textFormat: Text.RichText
                text: root.tickerMarkup
                color: root.fg
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                wrapMode: Text.NoWrap
              }

              Text {
                visible: root.quotes.length > 0
                textFormat: Text.RichText
                text: root.tickerMarkup
                color: root.fg
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                wrapMode: Text.NoWrap
              }
            }
          }

          Timer {
            interval: 33
            repeat: true
            running: root.revealed && root.activeCenterGroup === "stocks" && root.quotes.length > 0
            onTriggered: {
              root.tickerOffset += 1.4
              var lap = tickerCopyA.implicitWidth + tickerStrip.spacing
              if (lap <= 0) { root.tickerOffset = 0; return }
              if (root.tickerOffset >= lap) root.tickerOffset -= lap
            }
          }

          Item {
            id: sysModule
            readonly property string groupKey: "sys"
            width: parent.width
            height: parent.height
            visible: root.centerGroupVisible(groupKey)
            opacity: root.centerGroupOpacity(groupKey)
            y: root.centerGroupOffset(groupKey)
            scale: root.centerGroupScale(groupKey)
            transformOrigin: Item.Center
            z: 1

            Text {
              id: sysInfoText
              anchors.fill: parent
              textFormat: Text.RichText
              text: root.sysInfoMarkup
              color: root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              horizontalAlignment: Text.AlignHCenter
              verticalAlignment: Text.AlignVCenter
              wrapMode: Text.NoWrap
            }
          }

          Item {
            id: weatherModule
            readonly property string groupKey: "weather"
            width: parent.width
            height: parent.height
            visible: root.centerGroupVisible(groupKey)
            opacity: root.centerGroupOpacity(groupKey)
            y: root.centerGroupOffset(groupKey)
            scale: root.centerGroupScale(groupKey)
            transformOrigin: Item.Center
            z: 1

            Text {
              id: weatherInfoText
              anchors.fill: parent
              textFormat: Text.RichText
              text: root.weatherInfoMarkup
              color: root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              horizontalAlignment: Text.AlignHCenter
              verticalAlignment: Text.AlignVCenter
              wrapMode: Text.NoWrap
            }
          }

          Item {
            id: mediaModule
            readonly property string groupKey: "media"
            width: parent.width
            height: parent.height
            visible: root.centerGroupVisible(groupKey)
            opacity: root.centerGroupOpacity(groupKey)
            y: root.centerGroupOffset(groupKey)
            scale: root.centerGroupScale(groupKey)
            transformOrigin: Item.Center
            z: 1

            CavaBars {
              id: mediaCavaCanvas
              anchors.fill: parent
              visible: root.mediaPlaying && mediaModule.visible
              opacity: 0.42
            }

            CavaLabels {
              anchors.fill: parent
              visible: mediaCavaCanvas.visible
            }

            Text {
              id: mediaInfoText
              anchors.left: parent.left
              anchors.right: mediaControlsRow.left
              anchors.leftMargin: root.cavaLabelInset + 4
              anchors.rightMargin: 8
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              textFormat: Text.RichText
              text: root.mediaInfoMarkup
              color: root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              horizontalAlignment: Text.AlignHCenter
              verticalAlignment: Text.AlignVCenter
              wrapMode: Text.NoWrap
              elide: Text.ElideRight
              clip: true
            }

            Row {
              id: mediaControlsRow
              anchors.right: parent.right
              anchors.rightMargin: 16
              anchors.verticalCenter: parent.verticalCenter
              spacing: 2
              z: 2

              MediaControlButton {
                glyph: "󰒮"
                available: root.mediaHasMedia && root.mediaCanPrevious
                onClicked: root.mediaControl("previous")
              }
              MediaControlButton {
                glyph: root.mediaPlaying ? "󰏤" : "󰐊"
                available: root.mediaHasMedia && root.mediaCanToggle
                primary: true
                onClicked: root.mediaControl("playPause")
              }
              MediaControlButton {
                glyph: "󰒭"
                available: root.mediaHasMedia && root.mediaCanNext
                onClicked: root.mediaControl("next")
              }
            }
          }

          Item {
            id: dustModule
            readonly property string groupKey: "dust"
            width: parent.width
            height: parent.height
            visible: root.centerGroupVisible(groupKey)
            opacity: root.centerGroupOpacity(groupKey)
            y: root.centerGroupOffset(groupKey)
            scale: root.centerGroupScale(groupKey)
            transformOrigin: Item.Center
            z: 1

            DustMotesBand {
              anchors.fill: parent
              anchors.leftMargin: 4
              anchors.rightMargin: 4
              baseColor: root.fg
              running: root.revealed && root.centerGroupVisible("dust")
            }
          }

          Item {
            id: cavaModule
            readonly property string groupKey: "cava"
            width: parent.width
            height: parent.height
            visible: root.centerGroupVisible(groupKey)
            opacity: root.centerGroupOpacity(groupKey)
            y: root.centerGroupOffset(groupKey)
            scale: root.centerGroupScale(groupKey)
            transformOrigin: Item.Center
            z: 1

            CavaBars {
              id: cavaCanvas
              anchors.fill: parent
              visible: cavaModule.visible
              opacity: 1.0
            }

            CavaLabels {
              anchors.fill: parent
            }
          }

          Item {
            id: alertModule
            anchors.fill: parent
            visible: root.alertVisible && root.activeAlert !== null
            z: 10

            Rectangle {
              id: alertFrame
              anchors.fill: parent
              radius: 5
              color: Util.alpha(root.alertRed, 0.12)
              border.width: 1
              border.color: root.alertRed
            }

            GlitchFrame {
              id: alertGlitch
              anchors.fill: parent
              enabled: root.glitchEffects
              active: alertModule.visible
              triggerKey: root.activeAlert ? root.activeAlert.id : ""

              Text {
                id: alertLabel
                anchors.fill: parent
                anchors.leftMargin: 9
                anchors.rightMargin: 9
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                textFormat: Text.PlainText
                text: root.activeAlert ? root.activeAlert.text : ""
                color: root.alertRed
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.bold: true
                font.letterSpacing: 0.8
                elide: Text.ElideRight
                maximumLineCount: 1
                wrapMode: Text.NoWrap
              }
            }

            Timer {
              id: alertGlitchTimer
              interval: 900
              repeat: true
              running: alertModule.visible && root.glitchEffects && !Style.reduceMotion
              onTriggered: {
                alertGlitch.burst(0.28 + Math.random() * 0.45)
                interval = 360 + Math.floor(Math.random() * 1800)
              }
              onRunningChanged: {
                if (running) {
                  interval = 220 + Math.floor(Math.random() * 1100)
                  restart()
                }
              }
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              acceptedButtons: Qt.LeftButton | Qt.RightButton
              cursorShape: Qt.PointingHandCursor
              onClicked: function(mouse) {
                if (mouse.button === Qt.RightButton)
                  root.clearAllAlerts()
                else
                  root.dismissActiveAlert()
              }
            }
          }

          MouseArea {
            anchors.fill: parent
            z: 0
            enabled: !root.alertVisible
            hoverEnabled: true
            cursorShape: !root.mediaPlaying && root.enabledCenterGroups.length > 0
              ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: root.manualCycleCenterGroup()
          }
        }
        Rule {}

        RowLayout {
          id: rightGroup
          Layout.preferredHeight: content.height
          spacing: 10

          Item {
            id: netSlot
            Layout.preferredWidth: content.moduleWidth
            Layout.preferredHeight: content.height
            Rectangle {
              anchors.fill: parent
              radius: 6
              color: root.panelKey === "net"
                ? Util.alpha(root.accent, 0.16)
                : (netArea.containsMouse ? Util.alpha(root.accent, 0.08) : "transparent")
              Behavior on color { ColorAnimation { duration: 110 } }
            }
            Row {
              id: netRow
              height: parent.height
              anchors.horizontalCenter: parent.horizontalCenter
              spacing: 6
              Label { text: "NET" }
              Canvas {
                id: spark
                width: 58
                height: 16
                anchors.verticalCenter: parent.verticalCenter
                property real progress: 1
                onProgressChanged: requestPaint()
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()

                function kick() {
                  progress = 0
                  sparkAnim.restart()
                  requestPaint()
                }

                NumberAnimation {
                  id: sparkAnim
                  target: spark
                  property: "progress"
                  from: 0
                  to: 1
                  duration: 460
                  easing.type: Easing.OutCubic
                }

                onPaint: {
                  var ctx = getContext("2d")
                  ctx.clearRect(0, 0, width, height)
                  var samples = root.pingSamples || []
                  if (samples.length < 1 || width <= 0 || height <= 0) return

                  var mid = root.netSparkMid
                  var span = Math.max(20, root.netSparkSpan)
                  var inner = height - 4
                  function yFor(v) {
                    var norm = Math.max(-0.5, Math.min(0.5, (v - mid) / span))
                    return height / 2 - norm * inner
                  }

                  var n = samples.length
                  var p = Math.max(0, Math.min(1, progress))
                  var step = width / Math.max(1, root.maxLatencySamples - 1)
                  function xFor(idx) {
                    if (idx === n - 1) return width + (1 - p) * step
                    return width - (n - 1 - idx) * step + (1 - p) * step
                  }

                  ctx.lineWidth = 1.5
                  ctx.lineJoin = "round"
                  ctx.lineCap = "round"
                  ctx.strokeStyle = root.netOnline ? root.accent : root.urgent

                  var runs = []
                  var run = []
                  for (var j = 0; j < n; j++) {
                    var v = Number(samples[j])
                    if (!isFinite(v) || v < 0) {
                      if (run.length) { runs.push(run); run = [] }
                      continue
                    }
                    run.push({ x: xFor(j), y: yFor(v) })
                  }
                  if (run.length) runs.push(run)

                  for (var r = 0; r < runs.length; r++) {
                    var pts = runs[r]
                    if (pts.length < 2) continue
                    ctx.beginPath()
                    ctx.moveTo(pts[0].x, pts[0].y)
                    if (pts.length === 2) {
                      ctx.lineTo(pts[1].x, pts[1].y)
                    } else {
                      for (var q = 1; q < pts.length - 1; q++) {
                        var mx = (pts[q].x + pts[q + 1].x) / 2
                        var my = (pts[q].y + pts[q + 1].y) / 2
                        ctx.quadraticCurveTo(pts[q].x, pts[q].y, mx, my)
                      }
                      ctx.lineTo(pts[pts.length - 1].x, pts[pts.length - 1].y)
                    }
                    ctx.stroke()
                  }

                  var last = Number(samples[n - 1])
                  if (last >= 0) {
                    ctx.fillStyle = root.netOnline ? root.accent : root.urgent
                    ctx.beginPath()
                    ctx.arc(xFor(n - 1), yFor(last), 1.6, 0, Math.PI * 2)
                    ctx.fill()
                  }
                }
              }
            }
            MouseArea {
              id: netArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: root.openPanel("net")
              onExited: if (root.panelKey === "net") root.panelKey = ""
            }
          }

          Rule {}

          Item {
            id: lanSlot
            Layout.preferredWidth: content.moduleWidth
            Layout.preferredHeight: content.height
            Rectangle {
              anchors.fill: parent
              radius: 6
              color: root.panelKey === "lan"
                ? Util.alpha(root.accent, 0.16)
                : (lanArea.containsMouse ? Util.alpha(root.accent, 0.08) : "transparent")
              Behavior on color { ColorAnimation { duration: 110 } }
            }
            Row {
              id: lanRow
              height: parent.height
              anchors.horizontalCenter: parent.horizontalCenter
              spacing: 5
              Label { text: "LAN" }
              Value { text: root.lanIp }
            }
            MouseArea {
              id: lanArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: root.openPanel("lan")
              onExited: if (root.panelKey === "lan") root.panelKey = ""
            }
          }

          Rule {}

          Item {
            Layout.preferredWidth: content.moduleWidth
            Layout.preferredHeight: content.height
            Rectangle {
              id: lockButton
              anchors.centerIn: parent
              width: lockRow.implicitWidth + 18
              height: 22
              radius: 6
              color: root.alertDotVisible
                ? "transparent"
                : (lockArea.containsMouse
                  ? Util.alpha(root.accent, 0.22)
                  : Util.alpha(root.fg, 0.06))
              border.width: root.alertDotVisible ? 0 : 1
              border.color: lockArea.containsMouse
                ? Util.alpha(root.accent, 0.55)
                : Util.alpha(root.fg, 0.10)

              Behavior on color { ColorAnimation { duration: 110 } }

              Row {
                id: lockRow
                anchors.centerIn: parent
                spacing: 5
                opacity: root.alertDotVisible ? 0 : 1
                enabled: !root.alertDotVisible
                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: "󰌾"
                  color: lockArea.containsMouse ? root.accent : root.fg
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                }
                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: "LOCK"
                  color: lockArea.containsMouse ? root.accent : root.fg
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.letterSpacing: 0.8
                }
              }

              Item {
                id: alertIndicator
                anchors.centerIn: parent
                width: 22
                height: 22
                visible: root.alertDotVisible
                opacity: visible ? root.alertDotPulse : 0

                Rectangle {
                  anchors.centerIn: parent
                  width: 22
                  height: 22
                  radius: 11
                  color: Util.alpha(root.alertRed, 0.62)
                  layer.enabled: alertIndicator.visible
                  layer.smooth: true
                  layer.effect: MultiEffect {
                    blurEnabled: true
                    blur: 1.0
                    blurMax: 18
                  }
                }

                Rectangle {
                  anchors.centerIn: parent
                  width: 9
                  height: 9
                  radius: 4.5
                  color: root.alertRed
                  border.width: 1
                  border.color: Util.alpha("#ffffff", 0.4)
                }
              }

              MouseArea {
                id: lockArea
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: function(mouse) {
                  if (mouse.button === Qt.RightButton) {
                    if (root.alertDotVisible) root.clearAllAlerts()
                    return
                  }
                  if (root.alertDotVisible)
                    root.reopenAlertFromDot()
                  else
                    Quickshell.execDetached(["omarchy", "system", "lock"])
                }
              }
            }
          }
        }
      }
    }

    // Mini rounded pop-out panel for TEMP / BAT / RAM / NET / LAN. Same layer
    // surface as the dock (the surface extends panelOverflow above the bar) so
    // it pops out of the selected module without resizing windows.
    Rectangle {
      id: panelCard
      visible: root.panelReveal > 0.001
      readonly property real flex: Math.min(1.08, Math.max(0, root.panelReveal))
      x: root.panelX + (root.panelWidth - width) / 2
      width: root.panelWidth * (0.88 + 0.12 * flex)
      readonly property bool infoPanel: root.panelDisplayKey === "temp"
        || root.panelDisplayKey === "bat" || root.panelDisplayKey === "ram"
        || root.panelDisplayKey === "net" || root.panelDisplayKey === "lan"
      readonly property real infoBodyHeight: batBody.implicitHeight
      readonly property real fullHeight: (infoPanel ? infoBodyHeight : panelBody.height) + 24
      height: Math.max(0, fullHeight * root.panelReveal)
      anchors.bottom: parent.bottom
      anchors.bottomMargin: root.barHeight - 1
      color: "transparent"
      clip: true

      // Rounded top corners on a rectangular-clipped background; the bottom
      // filler squares the lower corners without being clipped rounded.
      Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: Math.max(panelCard.fullHeight, panelCard.height)
        radius: 10
        color: root.bgColor
      }
      Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 10
        color: root.bgColor
      }

      component PanelTitle: Text {
        property color ink: root.labelColor
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        color: ink
        font.letterSpacing: 0.9
        textFormat: Text.PlainText
      }

      component Hero: Text {
        property int size: Style.font.display
        property color ink: root.fg
        font.family: root.fontFamily
        font.pixelSize: size
        font.bold: true
        color: ink
        textFormat: Text.PlainText
      }

      component StatRow: RowLayout {
        id: statRow
        property string label: ""
        property string value: ""
        property color valueColor: root.fg
        spacing: 8
        Layout.fillWidth: true
        Text {
          Layout.fillWidth: true
          text: statRow.label
          color: Util.alpha(root.fg, 0.72)
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 0.5
          textFormat: Text.PlainText
          elide: Text.ElideRight
        }
        Text {
          text: statRow.value
          color: statRow.valueColor
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          textFormat: Text.PlainText
        }
      }

      component Divider: Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 1
        height: 1
        color: Util.alpha(root.fg, 0.12)
      }

      GlitchFrame {
        id: panelGlitch
        x: 12
        y: 12
        width: parent.width - 24
        height: panelBody.implicitHeight
        enabled: root.glitchEffects
        active: root.panelReveal > 0.001
        triggerKey: root.panelDisplayKey

        Item {
          id: panelBody
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          readonly property bool infoPanel: root.panelDisplayKey === "temp"
            || root.panelDisplayKey === "bat" || root.panelDisplayKey === "ram"
            || root.panelDisplayKey === "net" || root.panelDisplayKey === "lan"
          implicitHeight: infoPanel ? panelCard.infoBodyHeight
            : (activeBody ? activeBody.implicitHeight : 0)
          height: implicitHeight
          opacity: Math.max(0, Math.min(1, root.panelReveal * 1.3 - 0.12))
          scale: 0.93 + 0.07 * Math.min(1.08, Math.max(0, root.panelReveal))
          transformOrigin: Item.Center
          readonly property Item activeBody: {
            switch (root.panelDisplayKey) {
            case "temp": return tempBody
            case "bat": return batBody
            case "ram": return ramBody
            case "net": return netBody
            case "lan": return lanBody
            default: return null
            }
          }

        // TEMP / weather
        ColumnLayout {
          id: tempBody
          visible: root.panelDisplayKey === "temp"
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.bottom: parent.bottom
          spacing: root.weatherWarningActive ? 2 : 5
          RowLayout {
            Layout.fillWidth: true
            spacing: 6
            PanelTitle { text: "WEATHER" }
            Item { Layout.fillWidth: true }
            PanelTitle {
              text: root.weatherPlace.toUpperCase()
              ink: Util.alpha(root.fg, 0.6)
            }
          }
          RowLayout {
            Layout.fillWidth: true
            spacing: 10
            Hero { text: root.weatherTemp }
            ColumnLayout {
              Layout.fillWidth: true
              Layout.alignment: Qt.AlignVCenter
              spacing: 1
              Text {
                Layout.fillWidth: true
                text: root.weatherCondition
                color: root.fg
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                textFormat: Text.PlainText
              }
              Text {
                Layout.fillWidth: true
                text: "H " + root.weatherHigh + "   L " + root.weatherLow
                color: Util.alpha(root.fg, 0.72)
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                textFormat: Text.PlainText
              }
            }
          }
          Rectangle {
            visible: root.weatherWarningActive
            Layout.fillWidth: true
            Layout.preferredHeight: warningColumn.implicitHeight + 14
            radius: 8
            color: Util.alpha("#F0E020", 0.10)
            border.width: 1
            border.color: Util.alpha("#F0E020", 0.30)

            ColumnLayout {
              id: warningColumn
              x: 8
              y: 7
              width: parent.width - 16
              spacing: 2
              RowLayout {
                Layout.fillWidth: true
                spacing: 5
                Text {
                  textFormat: Text.PlainText
                  text: ""
                  color: "#F0E020"
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                }
                Text {
                  Layout.fillWidth: true
                  textFormat: Text.PlainText
                  text: "WEATHER WARNING · " + root.weatherWarningLevel
                    + (root.weatherWarningCount > 1
                      ? " · " + root.weatherWarningCount + " ACTIVE" : "")
                  color: "#F0E020"
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.letterSpacing: 0.6
                  elide: Text.ElideRight
                }
              }
              Text {
                visible: root.weatherWarningHeadline !== ""
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: root.weatherWarningHeadline
                color: root.fg
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                wrapMode: Text.WordWrap
              }
            }
          }
          Item { Layout.fillHeight: true; Layout.preferredHeight: 0 }
          Divider {}
          Item { Layout.fillHeight: true; Layout.preferredHeight: 0 }
          StatRow { label: "FEELS LIKE"; value: root.weatherFeels }
          Item { Layout.fillHeight: true; Layout.preferredHeight: 0 }
          StatRow { label: "HUMIDITY"; value: root.weatherHumidity }
          Item { Layout.fillHeight: true; Layout.preferredHeight: 0 }
          StatRow { label: "WIND"; value: root.weatherWind }
          Item { Layout.fillHeight: true; Layout.preferredHeight: 0 }
          StatRow { label: "RAIN"; value: root.weatherPrecip + " · " + root.weatherPop }
        }

        // BAT
        ColumnLayout {
          id: batBody
          visible: root.panelDisplayKey === "bat"
          anchors.left: parent.left
          anchors.top: parent.top
          // Fixed to the battery card's content width so the shared dock info
          // panel height doesn't change when BAT is only being measured while
          // another panel (weather/RAM) is showing.
          width: 376
          spacing: 6
          RowLayout {
            Layout.fillWidth: true
            spacing: 6
            PanelTitle { text: "BATTERY" }
            Item { Layout.fillWidth: true }
            PanelTitle {
              text: root.batteryStateLabel.toUpperCase()
              ink: root.batteryLow ? root.urgent
                : (root.batteryCharging ? root.accent : Util.alpha(root.fg, 0.6))
            }
          }
          RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Text {
              textFormat: Text.PlainText
              text: root.batteryGlyph
              color: root.batteryCharging ? root.accent : root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.display
            }
            Hero {
              text: root.batteryText
              ink: root.batteryLow ? root.urgent : root.fg
            }
            Item { Layout.fillWidth: true }
            ColumnLayout {
              Layout.alignment: Qt.AlignVCenter
              spacing: 1
              Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignRight
                textFormat: Text.PlainText
                text: root.batteryTimeLabel
                color: Util.alpha(root.fg, 0.6)
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.letterSpacing: 0.5
              }
              Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignRight
                textFormat: Text.PlainText
                text: root.batteryTimeText
                color: root.fg
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
              }
            }
          }
          Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 5
            radius: 3
            color: Util.alpha(root.fg, 0.14)
            Rectangle {
              height: parent.height
              radius: parent.radius
              color: root.batteryCharging ? root.accent : root.fg
              width: Math.max(parent.height, parent.width * root.batteryFraction)
              Behavior on width {
                NumberAnimation { duration: 320; easing.type: Easing.OutCubic }
              }
              Behavior on color { ColorAnimation { duration: 220 } }
            }
          }
          Divider {}
          RowLayout {
            Layout.fillWidth: true
            spacing: 18
            ColumnLayout {
              Layout.fillWidth: true
              spacing: 5
              StatRow { label: "STATE"; value: root.batteryStateLabel }
              StatRow { label: "POWER"; value: root.batteryPowerText }
              StatRow { label: "ELECTRICAL"; value: root.batteryElectricalText }
              StatRow { label: "ENERGY"; value: root.batteryEnergyText }
              StatRow { label: "PROFILE"; value: root.batteryProfileText }
            }
            ColumnLayout {
              Layout.fillWidth: true
              spacing: 5
              StatRow {
                label: "HEALTH"
                value: root.batteryHealthText
                valueColor: root.batteryHealthLow ? root.urgent : root.fg
              }
              StatRow { label: "CAPACITY"; value: root.batteryCapacityText }
              StatRow { label: "CYCLES"; value: root.batteryCyclesText }
              StatRow { label: "CHEMISTRY"; value: root.batteryChemistryText }
              StatRow { label: "CHARGE LIMIT"; value: root.batteryLimitText }
              StatRow { label: "MODEL"; value: root.batteryModelLabel }
            }
          }
        }

        // RAM
        ColumnLayout {
          id: ramBody
          visible: root.panelDisplayKey === "ram"
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.bottom: parent.bottom
          spacing: 5
          PanelTitle { text: "MEMORY" }
          Hero { text: root.ramText }
          Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 4
            radius: 2
            color: Util.alpha(root.fg, 0.14)
            Rectangle {
              height: parent.height
              radius: 2
              color: root.accent
              width: parent.width * Math.max(0, Math.min(1, root.ramPercent / 100))
            }
          }
          Item { Layout.fillHeight: true; Layout.preferredHeight: 0 }
          Divider {}
          Item { Layout.fillHeight: true; Layout.preferredHeight: 0 }
          StatRow { label: "USED"; value: root.ramUsed + " / " + root.ramTotal + " GB" }
          Item { Layout.fillHeight: true; Layout.preferredHeight: 0 }
          StatRow { label: "AVAILABLE"; value: root.ramAvailable + " GB" }
          Item { Layout.fillHeight: true; Layout.preferredHeight: 0 }
          StatRow { label: "SWAP"; value: root.ramSwapUsed + " / " + root.ramSwapTotal + " GB" }
        }

        // NET
        ColumnLayout {
          id: netBody
          visible: root.panelDisplayKey === "net"
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.bottom: parent.bottom
          spacing: 5
          RowLayout {
            Layout.fillWidth: true
            spacing: 6
            PanelTitle { text: "INTERNET" }
            Item { Layout.fillWidth: true }
            PanelTitle {
              text: root.netOnline ? "ONLINE" : "OFFLINE"
              ink: root.netOnline ? root.labelColor : root.urgent
            }
          }
          Hero {
            text: root.netStats.last >= 0 ? Math.round(root.netStats.last) + " ms" : "—"
            ink: root.netOnline ? root.fg : root.urgent
          }
          Item { Layout.fillHeight: true; Layout.preferredHeight: 0 }
          Divider {}
          Item { Layout.fillHeight: true; Layout.preferredHeight: 0 }
          StatRow {
            label: "STATUS"
            value: root.netOnline ? "Online · 1.1.1.1" : "Offline"
            valueColor: root.netOnline ? root.fg : root.urgent
          }
          Item { Layout.fillHeight: true; Layout.preferredHeight: 0 }
          StatRow {
            label: "AVERAGE"
            value: root.netStats.avg >= 0 ? root.netStats.avg.toFixed(1) + " ms" : "—"
          }
          Item { Layout.fillHeight: true; Layout.preferredHeight: 0 }
          StatRow {
            label: "MIN / MAX"
            value: root.netStats.valid > 0
              ? Math.round(root.netStats.min) + " / " + Math.round(root.netStats.max) + " ms"
              : "—"
          }
          Item { Layout.fillHeight: true; Layout.preferredHeight: 0 }
          StatRow {
            label: "LOSS"
            value: root.netStats.loss.toFixed(0) + "% · "
              + root.netStats.valid + "/" + root.netStats.total
          }
        }

        // LAN
        ColumnLayout {
          id: lanBody
          visible: root.panelDisplayKey === "lan"
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.bottom: parent.bottom
          spacing: 5
          PanelTitle { text: "LAN" }
          Hero {
            text: root.lanIp
            size: Style.font.heading
          }
          Item { Layout.fillHeight: true; Layout.preferredHeight: 0 }
          Divider {}
          Item { Layout.fillHeight: true; Layout.preferredHeight: 0 }
          StatRow { label: "WAN"; value: root.wanText }
          Item { Layout.fillHeight: true; Layout.preferredHeight: 0 }
          StatRow { label: "INTERFACE"; value: root.lanIface + root.lanPrefix }
          Item { Layout.fillHeight: true; Layout.preferredHeight: 0 }
          StatRow { label: "GATEWAY"; value: root.lanGateway }
          Item { Layout.fillHeight: true; Layout.preferredHeight: 0 }
          StatRow {
            label: "STATUS"
            value: root.lanIp !== "—" ? "Connected" : "Disconnected"
          }
        }
      }
      }
    }

    // Concave fillets sealing the panel sides into the dock top. These sit
    // outside the card width and clip with the same reveal height.
    Item {
      id: panelJoin
      visible: root.panelReveal > 0.001
      x: panelCard.x - root.cornerRadius
      width: panelCard.width + root.cornerRadius * 2
      height: Math.min(root.cornerRadius + 1, panelCard.height)
      anchors.bottom: parent.bottom
      anchors.bottomMargin: root.barHeight - 1
      clip: true

      Canvas {
        id: panelJoinCanvas
        anchors.bottom: parent.bottom
        width: parent.width
        height: root.cornerRadius + 1
        property color fillColor: root.bgColor
        onFillColorChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onVisibleChanged: if (visible) requestPaint()

        onPaint: {
          var ctx = getContext("2d")
          ctx.clearRect(0, 0, width, height)
          var r = root.cornerRadius
          if (width <= 0 || r <= 0) return
          ctx.fillStyle = fillColor
          function fillet() {
            ctx.beginPath()
            ctx.moveTo(r + 1, r)
            ctx.lineTo(r + 1, 0)
            ctx.lineTo(r, 0)
            ctx.arc(0, 0, r, 0, Math.PI * 0.5, false)
            ctx.lineTo(0, r)
            ctx.closePath()
            ctx.fill()
          }
          fillet()
          ctx.save()
          ctx.translate(width, 0)
          ctx.scale(-1, 1)
          fillet()
          ctx.restore()
          // Bleed 1px into the bar to cover the fractional-pixel seam.
          ctx.fillRect(0, r, width, 1)
        }
      }
    }
  }

  // Portal sides: active only while the Dynamic Island's full-width top shelf
  // is reserved (tiled window, not fullscreen), connecting it to the bottom
  // dock. Each 3px side reserves its own exclusive zone; the wider transparent
  // surface paints the rounded inner corner fillets.
  PortalSide {
    edge: "left"
    active: root.topInset > 0
    bottomLift: root.revealed && !root.dockLocked ? root.barHeight - root.stripHeight : 0
    sideWidth: root.sideWidth
    cornerRadius: root.cornerRadius
    bgColor: root.bgColor
  }

  PortalSide {
    edge: "right"
    active: root.topInset > 0
    bottomLift: root.revealed && !root.dockLocked ? root.barHeight - root.stripHeight : 0
    sideWidth: root.sideWidth
    cornerRadius: root.cornerRadius
    bgColor: root.bgColor
  }

  // Optional left-side popout with Omarchy toggles (enabled from Settings).
  LeftPopout {
    id: leftPopout
    active: root.topInset > 0 && root.sidebarToggles
    fontFamily: root.fontFamily
  }

  // Upper-right sidebar placeholder ("1").
  RightNet {
    active: root.topInset > 0
    fontFamily: root.fontFamily
    glitchEffects: root.glitchEffects
  }

  // Media popout on the right portal bar: track info, transport controls and
  // a half-exposed spinning vinyl disc while media is playing.
  RightPopout {
    id: rightPopout
    active: root.topInset > 0
    fontFamily: root.fontFamily
    glitchEffects: root.glitchEffects
    mediaIsMusic: root.mediaIsMusic
    mediaPlaying: root.mediaPlaying
    mediaHasMedia: root.mediaHasMedia
    mediaTitle: root.mediaTitle
    mediaArtist: root.mediaArtist
    mediaIdentity: root.mediaIdentity
    mediaArtUrl: root.mediaArtUrl
    mediaPosition: root.mediaPosition
    mediaLength: root.mediaLength
    mediaCanNext: root.mediaCanNext
    mediaCanPrevious: root.mediaCanPrevious
    mediaCanToggle: root.mediaCanToggle
    cavaBars: root.cavaBars
    cavaWaveBars: root.cavaWaveBars
    onCavaPanelOpenChanged: root.rightPopoutCavaOpen =
      rightPopout.cavaPanelOpen && rightPopout.cavaExtensionSupported
    onControlRequested: function(action) { root.mediaControl(action) }
    onLaunchRequested: root.launchMediaApp()
  }

  // Timer bump + integrated details panel on the left sidebar.
  LeftTimer {
    active: root.topInset > 0
    fontFamily: root.fontFamily
    glitchEffects: root.glitchEffects
    popoutCardBottom: leftPopout.cardBottom
  }

}
