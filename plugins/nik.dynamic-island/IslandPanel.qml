import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import "."

// Bar-option entry point. The shell loads this only while
// `bar.id` selects `nik.dynamic-island`; switching to the stock bar unloads
// this component and loads `omarchy.bar` instead, so only one bar runs.
//   omarchy bar use nik.dynamic-island
//   omarchy bar reset
Item {
  id: root

  property var shell: null
  property var manifest: null
  property var barWidgetRegistry: null
  property var pluginRegistry: null
  property var barConfig: ({})
  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property bool opened: true

  // Minimal bar-option surface used by the shell and bar-related plugins.
  readonly property bool barHidden: !root.opened
  readonly property bool vertical: false
  readonly property string position: "top"
  readonly property string fontFamily: Style.font ? Style.font.family : ""
  readonly property int barSize: Style.bar ? Style.bar.sizeHorizontal : 0
  readonly property var screenBarSizes: ({})
  property var activePopout: null
  property bool updateNoticeActive: false
  property bool updateCheckRunning: false
  property var updateNoticeInfo: ({})

  readonly property string home: Quickshell.env("HOME")
  readonly property string configPath: home + "/.config/omarchy/dynamic-island.json"
  readonly property string updateCtlPath: home
    + "/.config/omarchy/plugins/nik.dynamic-island/update-ctl.py"

  readonly property var defaultConfig: ({
    version: 1,
    clockWidget: "nik.calendar",
    topOffset: 14,
    chips: [
      "io.github.gedankenn.omaweather",
      "nik.cpu",
      "nik.power",
      "nik.network",
      "omarchy.bluetooth",
      "omarchy.audio"
    ],
    inline: {
      "io.github.gedankenn.omaweather": "weather",
      "nik.cpu": "system",
      "nik.power": "battery",
      "nik.network": "network",
      "omarchy.media": "media",
      "omarchy.bluetooth": "bluetooth",
      "omarchy.audio": "audio"
    },
    indicators: ["nik.agent"],
    border: false,
    shadow: true,
    dividers: true,
    media: true,
    clockSeconds: false,
    tilingAutoHide: false,
    bottomDockLocked: false,
    dockStocks: false,
    dockSys: true,
    dockMedia: false,
    dockWeather: true,
    dockDust: true,
    dockCava: true,
    dockAutoCycle: false,
    sidebarToggles: true,
    glitchEffects: true,
    vpnWarning: true,
    rightUpper: "fastfetch",
    rightLower: "led",
    gitRepo: "",
    opencodeFirstRunCheck: true,
    fontFamily: "",
    teletypeEnabled: true,
    teletypeNotifications: true,
    teletypeGreetings: true,
    teletypeWeather: true,
    teletypePower: true,
    teletypeMedia: true,
    teletypeTorrents: true,
    teletypeSound: false,
    teletypeFontSize: 16,
    teletypeShadowStrength: 0.92,
  })

  property var config: defaultConfig

  // Flatten each bar layout section into id -> settings so chips inherit the
  // same widget settings they have on the stock bar (format, thresholds, ...).
  readonly property var layoutEntries: {
    var out = {}
    var barCfg = root.barConfig && Util.isPlainObject(root.barConfig) && Object.keys(root.barConfig).length > 0
      ? root.barConfig
      : (root.shell && root.shell.barConfig ? root.shell.barConfig : ({}))
    var layout = barCfg && barCfg.layout ? barCfg.layout : ({})
    var sections = ["left", "centerBegin", "center", "centerEnd", "right", "tray"]
    for (var s = 0; s < sections.length; s++) {
      var list = layout[sections[s]]
      if (!Array.isArray(list)) continue
      for (var i = 0; i < list.length; i++) {
        var entry = list[i]
        var id = ""
        if (typeof entry === "string") id = entry
        else if (entry && typeof entry === "object" && entry.id !== undefined) id = String(entry.id)
        if (!id) continue
        var settings = {}
        if (entry && typeof entry === "object") {
          for (var key in entry) if (key !== "id") settings[key] = entry[key]
        }
        out[Util.canonicalWidgetId(id)] = settings
      }
    }
    return out
  }

  Component.onCompleted: configFile.reload()

  // Bar-widget panel APIs used by shell shortcuts and other bar-aware plugins.
  function summonBarWidget(pluginId) {
    return island.summonBarWidget(String(pluginId || ""))
  }
  function hideBarWidget(pluginId) {
    return island.hideBarWidget(String(pluginId || ""))
  }
  function isBarWidgetOpen(pluginId) {
    return island.isBarWidgetOpen(String(pluginId || ""))
  }
  function run(command) {
    island.runCommand(String(command || ""))
  }

  function normalizeTeletypeFontSize(value) {
    var n = Number(value)
    if (!isFinite(n)) return 16
    return Math.round(Math.max(10, Math.min(28, n)))
  }

  function normalizeTeletypeShadowStrength(value) {
    var n = Number(value)
    if (!isFinite(n)) return 0.92
    return Math.round(Math.max(0, Math.min(1, n)) * 100) / 100
  }

  function setOption(key, value) {
    if (key === "teletypeFontSize") value = root.normalizeTeletypeFontSize(value)
    if (key === "teletypeShadowStrength") value = root.normalizeTeletypeShadowStrength(value)
    var next = {}
    for (var k in root.config) next[k] = root.config[k]
    next[key] = value
    root.config = next
    var payload = {
      version: 1,
      clockWidget: next.clockWidget,
      topOffset: next.topOffset,
      chips: next.chips,
      inline: next.inline,
      indicators: next.indicators,
      border: next.border !== false,
      shadow: next.shadow !== false,
      dividers: next.dividers !== false,
      media: next.media !== false,
      clockSeconds: next.clockSeconds === true,
      tilingAutoHide: next.tilingAutoHide === true,
      bottomDockLocked: next.bottomDockLocked === true,
      dockStocks: next.dockStocks !== false,
      dockSys: next.dockSys !== false,
      dockMedia: next.dockMedia !== false,
      dockWeather: next.dockWeather !== false,
      dockDust: next.dockDust !== false,
      dockCava: next.dockCava !== false,
      dockAutoCycle: next.dockAutoCycle === true,
      sidebarToggles: next.sidebarToggles !== false,
      glitchEffects: next.glitchEffects !== false,
      vpnWarning: next.vpnWarning !== false,
      rightUpper: next.rightUpper || "fastfetch",
      rightLower: next.rightLower || "led",
      gitRepo: next.gitRepo || "",
      opencodeFirstRunCheck: next.opencodeFirstRunCheck !== false,
      fontFamily: next.fontFamily || "",
      teletypeEnabled: next.teletypeEnabled !== false,
      teletypeNotifications: next.teletypeNotifications !== false,
      teletypeGreetings: next.teletypeGreetings !== false,
      teletypeWeather: next.teletypeWeather !== false,
      teletypePower: next.teletypePower !== false,
      teletypeMedia: next.teletypeMedia !== false,
      teletypeTorrents: next.teletypeTorrents !== false,
      teletypeSound: next.teletypeSound === true,
      teletypeFontSize: root.normalizeTeletypeFontSize(next.teletypeFontSize),
      teletypeShadowStrength: root.normalizeTeletypeShadowStrength(next.teletypeShadowStrength)
    }
    configFile.setText(JSON.stringify(payload, null, 2) + "\n")
  }

  FileView {
    id: configFile
    path: root.configPath
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: root.loadConfig(text())
    onLoadFailed: function(error) { root.config = root.defaultConfig }
    onFileChanged: reload()
  }

  function loadConfig(raw) {
    var parsed = null
    try { parsed = JSON.parse(String(raw || "")) } catch (e) { parsed = null }
    if (!Util.isPlainObject(parsed)) {
      root.config = root.defaultConfig
      return
    }
    var chips = []
    if (Array.isArray(parsed.chips)) {
      for (var i = 0; i < parsed.chips.length; i++) {
        var chipId = String(parsed.chips[i] || "").trim()
        if (chipId && chips.indexOf(chipId) === -1) chips.push(chipId)
      }
    } else {
      chips = root.defaultConfig.chips.slice()
    }
    var inline = {}
    for (var k in root.defaultConfig.inline) inline[k] = root.defaultConfig.inline[k]
    if (Util.isPlainObject(parsed.inline)) {
      for (var key in parsed.inline) {
        var value = String(parsed.inline[key] || "").trim()
        if (key && value) inline[Util.canonicalWidgetId(String(key))] = value
      }
    }
    var indicators = []
    if (Array.isArray(parsed.indicators)) {
      for (var j = 0; j < parsed.indicators.length; j++) {
        var indId = String(parsed.indicators[j] || "").trim()
        if (indId && indicators.indexOf(indId) === -1) indicators.push(indId)
      }
    } else {
      indicators = root.defaultConfig.indicators.slice()
    }
    var offset = Number(parsed.topOffset)
    if (!isFinite(offset) || offset < 0 || offset > 48) offset = root.defaultConfig.topOffset
    var rightChoices = ["disabled", "fastfetch", "led", "git"]
    var rightUpper = String(parsed.rightUpper || root.defaultConfig.rightUpper)
    if (rightChoices.indexOf(rightUpper) < 0) rightUpper = root.defaultConfig.rightUpper
    var rightLower = String(parsed.rightLower || root.defaultConfig.rightLower)
    if (rightChoices.indexOf(rightLower) < 0) rightLower = root.defaultConfig.rightLower
    root.config = {
      version: 1,
      clockWidget: String(parsed.clockWidget || root.defaultConfig.clockWidget),
      topOffset: Math.round(offset),
      chips: chips,
      inline: inline,
      indicators: indicators,
      border: parsed.border !== false,
      shadow: parsed.shadow !== false,
      dividers: parsed.dividers !== false,
      media: parsed.media !== false,
      clockSeconds: parsed.clockSeconds === true,
      tilingAutoHide: parsed.tilingAutoHide === true,
      bottomDockLocked: parsed.bottomDockLocked === true,
      dockStocks: parsed.dockStocks !== false,
      dockSys: parsed.dockSys !== false,
      dockMedia: parsed.dockMedia !== false,
      dockWeather: parsed.dockWeather !== false,
      dockDust: parsed.dockDust !== false,
      dockCava: parsed.dockCava !== false,
      dockAutoCycle: parsed.dockAutoCycle === true,
      sidebarToggles: parsed.sidebarToggles !== false,
      glitchEffects: parsed.glitchEffects !== false,
      vpnWarning: parsed.vpnWarning !== false,
      rightUpper: rightUpper,
      rightLower: rightLower,
      gitRepo: parsed.gitRepo === undefined || parsed.gitRepo === null ? "" : String(parsed.gitRepo),
      opencodeFirstRunCheck: parsed.opencodeFirstRunCheck !== false,
      fontFamily: parsed.fontFamily === undefined || parsed.fontFamily === null ? "" : String(parsed.fontFamily),
      teletypeEnabled: parsed.teletypeEnabled !== false,
      teletypeNotifications: parsed.teletypeNotifications !== false,
      teletypeGreetings: parsed.teletypeGreetings !== false,
      teletypeWeather: parsed.teletypeWeather !== false,
      teletypePower: parsed.teletypePower !== false,
      teletypeMedia: parsed.teletypeMedia !== false,
      teletypeTorrents: parsed.teletypeTorrents !== false,
      teletypeSound: parsed.teletypeSound === true,
      teletypeFontSize: root.normalizeTeletypeFontSize(parsed.teletypeFontSize === undefined ? 16 : parsed.teletypeFontSize),
      teletypeShadowStrength: root.normalizeTeletypeShadowStrength(parsed.teletypeShadowStrength === undefined ? 0.92 : parsed.teletypeShadowStrength)
    }
  }

  function open(payloadJson) {
    root.opened = true
  }

  function checkForUpdate() {
    if (root.updateCheckRunning || root.updateNoticeActive) return
    root.updateCheckRunning = true
    updatePollProc.command = ["python3", root.updateCtlPath, "check"]
    updatePollProc.running = false
    updatePollProc.running = true
  }

  function handleUpdateCheck(raw) {
    root.updateCheckRunning = false
    if (root.updateNoticeActive) return
    var data = null
    try { data = JSON.parse(String(raw || "{}")) } catch (e) { data = null }
    if (!data || typeof data !== "object") return
    if (data.ok === true && data.updateAvailable === true && data.shouldNotify === true) {
      root.updateNoticeInfo = data
      root.updateNoticeActive = true
    }
  }

  Process {
    id: updatePollProc
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.handleUpdateCheck(text)
    }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(code) {
      root.updateCheckRunning = false
      if (code !== 0) root.updateNoticeActive = false
    }
  }

  Timer {
    interval: 10000
    repeat: false
    running: true
    onTriggered: {
      root.checkForUpdate()
      updatePollTimer.restart()
    }
  }

  Timer {
    id: updatePollTimer
    interval: 900000
    repeat: true
    running: false
    onTriggered: root.checkForUpdate()
  }

  function close() {
    root.opened = false
  }

  function toggle() {
    root.opened = !root.opened
  }

  // Handy extras over `omarchy-shell shell toggle nik.dynamic-island`:
  //   omarchy-shell nik.dynamic-island panel audio
  //   omarchy-shell nik.dynamic-island calendar
  ShellIpc {
    target: "nik.dynamic-island"

    function panel(key: string): void {
      root.opened = true
      island.openInline(String(key || ""))
    }

    function calendar(): void {
      root.opened = true
      island.openCalendar()
    }

    function reminders(): void {
      root.opened = true
      island.openInline("reminders")
    }

    function timer(): void {
      root.opened = true
      island.openInline("timer")
    }

    function osd(icon: string, value: string): string {
      island.showOsd(icon, value)
      return "ok"
    }

    function chips(): void {
      root.opened = true
      island.backToChips()
    }

    function show(): void { root.opened = true }
    function hide(): void { root.opened = false }
    function toggle(): void { root.opened = !root.opened }
    function about(): void { island.openAbout() }
  }

  IslandWindow {
    id: island
    opened: root.opened
    islandConfig: root.config
    layoutEntries: root.layoutEntries
    registry: root.barWidgetRegistry
    shellFacade: root.shell
    pluginVersion: root.manifest && root.manifest.version ? String(root.manifest.version) : ""
    saveOption: function(key, value) { root.setOption(String(key), value) }
  }

  AboutPanel {
    id: aboutPanel
    active: island.aboutActive
    version: island.pluginVersion
    fontFamily: root.fontFamily
    glitchEnabled: root.config.glitchEffects !== false
    onCloseRequested: island.closeAbout()
  }

  UpdateNotice {
    id: updateNotice
    active: root.updateNoticeActive
    info: root.updateNoticeInfo
    version: root.manifest && root.manifest.version ? String(root.manifest.version) : ""
    fontFamily: root.fontFamily
    onClosed: root.updateNoticeActive = false
  }

  TeletypeOverlay {
    id: teletypeOverlay
    liveRows: island.notifyLive
    locked: !!(root.shell && root.shell.sessionLocked)
    enabled: root.config.teletypeEnabled !== false
    notifyNotifications: root.config.teletypeNotifications !== false
    notifyGreetings: root.config.teletypeGreetings !== false
    notifyWeather: root.config.teletypeWeather !== false
    notifyPower: root.config.teletypePower !== false
    notifyMedia: root.config.teletypeMedia !== false
    notifyTorrents: root.config.teletypeTorrents !== false
    fontSize: root.config.teletypeFontSize !== undefined ? Number(root.config.teletypeFontSize) : 16
    shadowStrength: root.config.teletypeShadowStrength !== undefined ? Number(root.config.teletypeShadowStrength) : 0.92
    soundEnabled: root.config.teletypeSound === true
    mediaPlaying: island.mediaIsPlaying
    mediaHasMedia: island.mediaHasMedia
    mediaTitle: island.mediaTrackTitle
    mediaArtist: island.mediaTrackArtist
    mediaIdentity: island.mediaTrackIdentity
  }

  ShellIpc {
    target: "nik.dynamic-island.teletype"
    function greet(kind: string): string {
      teletypeOverlay.announceGreeting(String(kind || "logon"))
      return "ok"
    }
    function state(): string {
      return teletypeOverlay.stateJson()
    }
    function ambient(text: string): string {
      teletypeOverlay.announceAmbient(String(text || ""))
      return "ok"
    }
  }
}
