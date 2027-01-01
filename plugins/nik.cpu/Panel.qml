import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "Model.js" as Model

// Detail panel for CPU usage: one large average trace with a compact trace for
// every logical core beneath it.
//
// This is also the only sampler. BarWidget.qml reads its band and percentage
// from here, so there is exactly one place that decides what "14% busy" means.
// Sampling continues while the panel is closed (unless configured otherwise),
// which keeps the history warm and means opening the panel shows a full trace
// immediately.
//
// /proc/stat exposes cumulative counters, not percentages. Every read is kept
// until the next one, and the difference between them is the usage over that
// interval. One `cat` per interval is the entire cost while the panel is shut;
// with it open, the canvases repaint at 30fps but nothing extra is sampled.
Panel {
  id: root
  moduleName: "nik.cpu"
  ipcTarget: "nik.cpu"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  // ---- pinned -------------------------------------------------------------
  // Pinned keeps the panel on screen while clicks go to other applications.
  // KeyboardPanel normally covers the whole screen with a dismissal overlay;
  // while pinned its layer-shell input region is narrowed to the card, so
  // everything outside the card is click-through. The panel stops being
  // pinned whenever it closes, and opening another shell popout still takes
  // the slot (one bar popout at a time).
  property bool pinned: false

  // ---- settings ------------------------------------------------------------
  readonly property int intervalSeconds: clampInt(setting("intervalSeconds", 1), 1, 10, 1)
  readonly property int spanSeconds: clampInt(setting("spanSeconds", 60), 10, 600, 60)
  readonly property real goodPercent: clampReal(setting("goodPercent", 50), 1, 100, 50)
  readonly property real fairPercent: clampReal(setting("fairPercent", 80), 1, 100, 80)
  // RAM pressure has a different shape from CPU: half-full is ordinary, and
  // the interesting range is the last quarter. Keep its thresholds separate.
  readonly property real ramGoodPercent: clampReal(setting("ramGoodPercent", 70), 1, 100, 70)
  readonly property real ramFairPercent: clampReal(setting("ramFairPercent", 90), 1, 100, 90)
  // Fan animation stages are RPM bands, not fractions: the firmware's curve is
  // what it is, and the glyph should show the speed the fan is actually doing.
  readonly property real fanSlowRpm: clampReal(setting("fanSlowRpm", 3500), 100, 20000, 3500)
  readonly property real fanFastRpm: clampReal(setting("fanFastRpm", 6000), 200, 20000, 6000)
  // Temperature bands. Package, NVMe and Wi-Fi share one scale: 70°C is
  // ordinary under load, 85°C is worth noticing on any of them.
  readonly property real tempGoodC: clampReal(setting("tempGoodC", 75), 0, 150, 75)
  readonly property real tempFairC: clampReal(setting("tempFairC", 90), 0, 150, 90)
  readonly property bool showCores: String(setting("showCores", "true")) !== "false"
  readonly property bool pollWhenClosed: String(setting("pollWhenClosed", "true")) !== "false"

  // Thresholds must be ordered or the fair range is empty. Applying the order
  // here means a mistyped pair degrades to "the higher number is red" rather
  // than turning every reading green or red.
  readonly property real bandGood: Math.min(goodPercent, fairPercent)
  readonly property real bandFair: Math.max(goodPercent, fairPercent)
  readonly property real ramBandGood: Math.min(ramGoodPercent, ramFairPercent)
  readonly property real ramBandFair: Math.max(ramGoodPercent, ramFairPercent)
  readonly property real fanBandSlow: Math.min(fanSlowRpm, fanFastRpm)
  readonly property real fanBandFast: Math.max(fanSlowRpm, fanFastRpm)
  readonly property real tempBandGood: Math.min(tempGoodC, tempFairC)
  readonly property real tempBandFair: Math.max(tempGoodC, tempFairC)

  function clampInt(value, min, max, fallback) {
    var n = parseInt(String(value), 10)
    if (!isFinite(n)) return fallback
    return Math.max(min, Math.min(max, n))
  }

  function clampReal(value, min, max, fallback) {
    var n = parseFloat(String(value))
    if (!isFinite(n)) return fallback
    return Math.max(min, Math.min(max, n))
  }

  // ---- power profiles ------------------------------------------------------
  // The same two helpers the first-party power panel uses, so switching here
  // writes the AC/battery-specific profile that the rest of the desktop reads.
  function profileIcon(name) {
    if (name === "power-saver") return "\u{F032A}"
    if (name === "balanced") return "\u{F029A}"
    if (name === "performance") return "\u{F04C5}"
    return "\u{F0D9}"
  }

  function profileLabel(name) {
    if (name === "power-saver") return "Power saver"
    if (name === "balanced") return "Balanced"
    if (name === "performance") return "Performance"
    return String(name)
  }

  function updateProfiles(raw) {
    var lines = String(raw || "").trim().split("\n")
    var list = []
    var active = ""

    for (var i = 0; i < lines.length; i++) {
      var parts = lines[i].split("\t")
      var name = String(parts[0] || "").trim()
      if (name.length === 0) continue
      list.push(name)
      if (String(parts[1] || "").trim() === "1") active = name
    }

    if (list.length === 0) return
    profiles = list
    if (active.length > 0) activeProfile = active
    else if (list.indexOf(activeProfile) < 0) activeProfile = list[0]
  }

  function setProfile(name) {
    if (name.length === 0 || profileBusy) return
    pendingProfile = name
    profileBusy = true
    profileError = ""
    profileProc.command = ["omarchy-powerprofiles-set", "autodetect", name]
    profileProc.running = true
  }

  // ---- eco mode (voice services) ------------------------------------------
  // Stops/starts Superwhisper + ttsd + tts watchers to reclaim RAM/CPU.
  // "ECO on" means the services are stopped.
  property bool ecoMode: false
  property bool ecoBusy: false
  property string ecoError: ""

  readonly property var ecoUnits: [
    "tts-battery-watch", "tts-lock-auth", "tts-net-watch",
    "tts-reminder-watch", "tts-weather-watch", "ttsd", "superwhisper"
  ]

  function refreshEco() {
    if (ecoStatusProc.running) return
    ecoStatusProc.command = ["systemctl", "--user", "is-active"].concat(root.ecoUnits)
    ecoStatusProc.running = true
  }

  function applyEco(enable) {
    if (ecoBusy) return
    ecoBusy = true
    ecoError = ""
    var action = enable ? "stop" : "start"
    // stop watchers+ttsd+superwhisper; start in dependency-friendly order
    var units = enable
      ? ["tts-battery-watch", "tts-lock-auth", "tts-net-watch", "tts-reminder-watch", "tts-weather-watch", "ttsd", "superwhisper"]
      : ["superwhisper", "ttsd", "tts-battery-watch", "tts-lock-auth", "tts-net-watch", "tts-reminder-watch", "tts-weather-watch"]
    ecoApplyProc.command = ["systemctl", "--user", action].concat(units)
    ecoApplyProc.running = true
  }

  // ---- palette -------------------------------------------------------------
  // Same theme sources as the ping panel: green / yellow / red from the active
  // colors.toml, so the load bands match the rest of the desktop.
  // Nominal load uses the live theme accent rather than a fixed green; fair and
  // poor keep the theme's yellow/red so the warning meaning survives a theme
  // switch. Color.accent changes with the theme, so no file read is needed here.
  readonly property color goodColor: Color.accent
  property color fairColor: "#e0a844"
  property color poorColor: "#a86b80"
  // The theme's own red, so alarms match the rest of the desktop.
  readonly property color alarmColor: Color.urgent

  // Reading colors.toml is needed for the green/yellow/red load bands, which
  // the Color singleton does not expose. watchChanges alone does NOT survive a
  // theme switch: Omarchy repoints ~/.local/state/omarchy/current, the old
  // inode is never modified, and the widget kept the previous theme's palette
  // until the shell restarted. Color.foreground does change on every theme
  // swap, so re-read the file whenever it does.
  FileView {
    id: themeFile
    path: Color.currentThemePath + "/colors.toml"
    watchChanges: true
    printErrors: false
    onLoaded: root.applyPalette(text())
    onLoadFailed: root.applyPalette("")
    onFileChanged: reload()
  }

  Connections {
    target: Color
    function onForegroundChanged() { themeFile.reload() }
    function onCurrentThemePathChanged() { themeFile.reload() }
  }

  function applyPalette(raw) {
    var map = {}
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var match = lines[i].match(/^\s*([A-Za-z0-9_-]+)\s*=\s*"(#[0-9A-Fa-f]{6})/)
      if (match) map[match[1]] = match[2]
    }
    fairColor = map.yellow || fairColor
    poorColor = map.red || poorColor
  }

  readonly property color foreground: bar ? bar.foreground : Color.foreground
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property color textPrimary: root.foreground
  readonly property color textSecondary: Qt.darker(root.foreground, 1.15)
  readonly property color textLabel: Qt.darker(root.foreground, 1.7)
  readonly property color textMeta: Qt.darker(root.foreground, 2.6)

  function forBand(name) {
    if (name === "poor") return root.poorColor
    if (name === "fair") return root.fairColor
    // Neutral before the first reading: "not measured yet" must not claim the
    // machine is idle and healthy.
    if (name === "unknown") return root.textMeta
    return root.goodColor
  }

  // ---- sampling geometry ---------------------------------------------------
  readonly property int intervalMs: Math.max(250, Math.round(intervalSeconds * 1000))
  readonly property int slotCount: Math.max(2, Math.round(spanSeconds * 1000 / intervalMs) + 1)
  readonly property int capacity: slotCount + 3
  readonly property bool sampling: pollWhenClosed || root.opened

  // ---- history -------------------------------------------------------------
  property var samples: []      // average { t, v }, oldest first
  property var coreSeries: []   // [{ name, samples, headFrom, headTo, headStartMs }]
  property var memory: ({
    totalBytes: 0,
    availableBytes: 0,
    usedBytes: 0,
    usedPct: -1,
    swapTotalBytes: 0,
    swapUsedBytes: 0,
    swapPct: -1
  })
  property var prevCounters: null
  property bool measuring: true
  property int realSamples: 0
  property string lastError: ""
  property real lastReadMs: 0

  // ---- fans ----------------------------------------------------------------
  property string fanDir: ""
  property real fan1Rpm: 0
  property real fan2Rpm: 0
  property bool fan1Available: false
  property bool fan2Available: false
  readonly property int fanCount: (fan1Available ? 1 : 0) + (fan2Available ? 1 : 0)

  // ---- thermals ------------------------------------------------------------
  property string cpuTempDir: ""
  property string nvmeTempDir: ""
  property string wifiTempDir: ""
  property real cpuTempC: -1
  property real nvmeTempC: -1
  property real wifiTempC: -1
  property bool cpuTempAvailable: false
  property bool nvmeTempAvailable: false
  property bool wifiTempAvailable: false
  readonly property int thermalCount: (cpuTempAvailable ? 1 : 0)
    + (nvmeTempAvailable ? 1 : 0) + (wifiTempAvailable ? 1 : 0)

  // ---- power profiles ------------------------------------------------------
  property var profiles: []
  property string activeProfile: ""
  property bool profileBusy: false
  property string pendingProfile: ""
  property string profileError: ""

  // Leading-edge animation for the average trace. Each core keeps its own
  // triplet inside its series object, because each may update in a different
  // frame if a CPU is hot-plugged.
  property real headFrom: 0
  property real headTo: 0
  property real headStartMs: 0
  property real animNow: Date.now()

  readonly property real lastPct: samples.length > 0 ? samples[samples.length - 1].v : -1
  readonly property string bandNow: samples.length === 0
    ? "unknown"
    : Model.band(lastPct, bandGood, bandFair)
  readonly property color bandColor: forBand(bandNow)
  readonly property var windowStats: Model.stats(samples)

  readonly property string memoryBand: memory.usedPct >= 0
    ? Model.band(memory.usedPct, ramBandGood, ramBandFair)
    : "unknown"
  readonly property color memoryColor: forBand(memoryBand)
  readonly property bool hasMemory: memory.totalBytes > 0
  readonly property bool hasSwapInUse: memory.swapUsedBytes > 0

  readonly property real headNow: {
    if (samples.length === 0) return -1
    if (!root.opened) return lastPct
    return Model.easedHead(root.headFrom, root.headTo, root.headStartMs, root.animNow, root.intervalMs)
  }

  // Core tiles wrap: two columns for a small package, three for a typical
  // desktop, four once the panel would otherwise run off the screen.
  readonly property int coreColumns: coreSeries.length <= 4 ? 2
    : coreSeries.length <= 12 ? 3 : 4

  // ---- reading -------------------------------------------------------------
  function reloadSensors() {
    if (fanDir.length > 0) {
      fan1File.reload()
      fan2File.reload()
    }
    if (cpuTempDir.length > 0) cpuTempFile.reload()
    if (nvmeTempDir.length > 0) nvmeTempFile.reload()
    if (wifiTempDir.length > 0) wifiTempFile.reload()
  }

  function tempCelsius(raw) {
    var n = parseFloat(String(raw || "").trim())
    if (!isFinite(n) || n <= 0 || n > 200000) return -1
    return n / 1000
  }

  function sampleNow() {
    if (!root.sampling || statProc.running) return
    statProc.running = true
    reloadSensors()
  }

  function refresh() {
    if (!root.sampling) return
    sampleTimer.restart()
    sampleNow()
  }

  function startSampling() {
    if (!root.sampling) return
    // Returning from a paused panel after several intervals: the counters are
    // stale, so the first delta would describe the entire pause as one point.
    // Start a fresh window instead of pretending that pause was a sample.
    if (lastReadMs > 0 && Date.now() - lastReadMs > intervalMs * 2) reset()
    if (samples.length === 0) {
      sampleNow()
      primeTimer.restart()
    }
  }

  function reset() {
    samples = []
    coreSeries = []
    prevCounters = null
    measuring = true
    realSamples = 0
    lastError = ""
    lastReadMs = 0
    headFrom = 0
    headTo = 0
    headStartMs = 0
    animNow = Date.now()
  }

  function pushAverage(value, nowMs) {
    if (samples.length === 0) {
      // No seeding. A CPU's first reading is one instant, not a description
      // of the minute before it, and padding the window with it would draw a
      // flat plateau that never happened. The trace grows in from the left
      // until a full window has been sampled.
      samples = [{ t: nowMs, v: value }]
      headFrom = value
      headTo = value
      headStartMs = nowMs
      return
    }

    headFrom = Model.easedHead(headFrom, headTo, headStartMs, nowMs, intervalMs)
    headTo = value
    headStartMs = nowMs

    var next = samples.slice()
    next.push({ t: nowMs, v: value })
    if (next.length > capacity) next.shift()
    samples = next
  }

  function pushCores(cores, nowMs) {
    var before = {}
    for (var i = 0; i < coreSeries.length; i++) before[coreSeries[i].name] = coreSeries[i]

    var next = []
    for (var c = 0; c < cores.length; c++) {
      var core = cores[c]
      var name = Model.coreLabel(core.name)
      var previous = before[name]

      // A counter that went backwards (suspend/resume, hot-plug) has no
      // reading this tick. Keep the old trace rather than drawing a fake 0%.
      if (!(core.value >= 0)) {
        if (previous) next.push(previous)
        continue
      }

      var list
      var from
      var to = core.value
      var start

      if (!previous) {
        // Same reason as the average: one sample is one point, not a window.
        list = [{ t: nowMs, v: core.value }]
        from = core.value
        start = nowMs
      } else {
        list = previous.samples.slice()
        list.push({ t: nowMs, v: core.value })
        if (list.length > capacity) list.shift()
        from = Model.easedHead(previous.headFrom, previous.headTo, previous.headStartMs, nowMs, intervalMs)
        start = nowMs
      }

      next.push({ name: name, samples: list, headFrom: from, headTo: to, headStartMs: start })
    }

    coreSeries = next
  }

  function ingest(text) {
    var current = Model.parseStat(text)
    if (current.length === 0) {
      lastError = "unreadable /proc/stat"
      return
    }

    lastError = ""
    lastReadMs = Date.now()

    // Memory is an instantaneous reading, not a delta, so it is ready on the
    // very first read — before there is any CPU baseline to subtract from.
    var mem = Model.parseMeminfo(text)
    if (mem) memory = mem

    // The first counter read is only a baseline: the counters are cumulative,
    // so there is nothing to subtract from yet.
    if (!prevCounters) {
      prevCounters = current
      measuring = true
      return
    }

    var deltas = Model.usageDeltas(prevCounters, current)
    prevCounters = current

    var average = -1
    var cores = []
    for (var i = 0; i < deltas.length; i++) {
      if (deltas[i].name === "cpu") average = deltas[i].value
      else cores.push(deltas[i])
    }

    // No usable average means every counter moved backwards. Leave the last
    // trace on screen rather than resetting it without being asked.
    if (!(average >= 0)) return

    var now = Date.now()
    pushAverage(average, now)
    pushCores(cores, now)
    realSamples++
    measuring = false
  }

  // ---- lifecycle -----------------------------------------------------------
  Component.onCompleted: {
    // Fan discovery is independent of the CPU baseline and only needs to run
    // once per shell start: hwmon numbering is stable for the session.
    sensorDiscover.running = true
    profilesProc.running = true
    root.refreshEco()
    startSampling()
  }

  onOpenedChanged: {
    if (root.opened) {
      animNow = Date.now()
      startSampling()
      // Profiles can be changed from the power panel or a keybind while this
      // one is closed; re-read them on open so the active button is honest.
      if (!profilesProc.running) profilesProc.running = true
      root.refreshEco()
    } else {
      // A pin is a property of this viewing session, not a persistent mode:
      // once the popout is out of its slot, reopening starts unpinned.
      root.pinned = false
    }
  }

  onSamplingChanged: {
    if (sampling) startSampling()
    else {
      sampleTimer.stop()
      primeTimer.stop()
    }
  }

  onIntervalSecondsChanged: reset()
  onSpanSecondsChanged: reset()

  // ---- process -------------------------------------------------------------
  Process {
    id: statProc
    // argv, never a shell string: /proc/stat and /proc/meminfo need no
    // interpolation, and one `cat` for both is a single process per sample.
    command: ["cat", "/proc/stat", "/proc/meminfo"]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.ingest(text)
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var msg = String(text || "").trim().split("\n").pop()
        if (msg.length > 0) root.lastError = msg
      }
    }
    onExited: function(code) {
      if (code !== 0 && root.lastError === "") root.lastError = "could not read /proc/stat"
      // An open panel that has never sampled must not sit on "measuring…":
      // a failed read is an error, not a slow first sample.
      if (code !== 0) root.measuring = false
    }
  }

  // ---- fans and thermals ---------------------------------------------------
  // hwmon numbering changes between boots, so find the devices once by name.
  // The fan device is the first real fan input; `acpi_fan` is skipped because
  // on this ThinkPad it exists and reports a placeholder 0 RPM, while the
  // actual fans are under the thinkpad node. Temperatures come from coretemp
  // (package), nvme (composite) and iwlwifi (radio).
  Process {
    id: sensorDiscover
    command: ["sh", "-c",
      "fan=\"\"; for d in /sys/class/hwmon/hwmon*; do n=$(cat \"$d/name\" 2>/dev/null); case \"$n\" in coretemp) echo \"CPU $d\" ;; nvme) echo \"NVME $d\" ;; iwlwifi*) echo \"WIFI $d\" ;; esac; if [ -z \"$fan\" ] && [ -r \"$d/fan1_input\" ] && [ \"$n\" != acpi_fan ]; then echo \"FAN $d\"; fan=\"$d\"; fi; done"]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var lines = String(text || "").trim().split("\n")
        for (var i = 0; i < lines.length; i++) {
          var parts = lines[i].trim().split(/\s+/)
          if (parts.length < 2) continue
          if (parts[0] === "FAN") root.fanDir = parts[1]
          else if (parts[0] === "CPU") root.cpuTempDir = parts[1]
          else if (parts[0] === "NVME") root.nvmeTempDir = parts[1]
          else if (parts[0] === "WIFI") root.wifiTempDir = parts[1]
        }
        root.reloadSensors()
      }
    }
  }

  // ---- power profiles ------------------------------------------------------
  // `omarchy-powerprofiles-set` is the same writer the power panel uses, so a
  // click here changes both the live profile and the remembered AC/battery
  // preference. The list format is "name<TAB>active" (1 = active).
  Process {
    id: profilesProc
    command: ["omarchy-powerprofiles-list", "--active-state"]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.updateProfiles(text)
    }
  }

  Process {
    id: profileProc
    running: false
    stdout: StdioCollector { waitForEnd: true }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var msg = String(text || "").trim().split("\n").pop()
        if (msg.length > 0) root.profileError = msg
      }
    }
    onExited: function(code) {
      root.profileBusy = false
      if (code === 0) {
        root.activeProfile = root.pendingProfile
        profilesProc.running = true
      } else if (root.profileError === "") {
        root.profileError = "could not set power profile"
      }
      root.pendingProfile = ""
    }
  }

  // ---- eco mode processes --------------------------------------------------
  // is-active exits 3 for inactive units but still prints their states; we
  // treat "all inactive" as ECO on. A non-zero exit is therefore normal here.
  Process {
    id: ecoStatusProc
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var lines = String(text || "").trim().split("\n")
        var anyActive = false
        for (var i = 0; i < lines.length; i++) {
          if (String(lines[i]).trim() === "active") { anyActive = true; break }
        }
        root.ecoMode = !anyActive
      }
    }
    stderr: StdioCollector { waitForEnd: true }
  }

  Process {
    id: ecoApplyProc
    running: false
    stdout: StdioCollector { waitForEnd: true }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var msg = String(text || "").trim().split("\n").pop()
        if (msg.length > 0) root.ecoError = msg
      }
    }
    onExited: function(code) {
      root.ecoBusy = false
      if (code !== 0 && root.ecoError === "") {
        root.ecoError = "could not toggle voice services"
      }
      root.refreshEco()
    }
  }

  // FileView rather than another `cat`: fan files are tiny sysfs reads, and
  // reload() gives one read per sample without spawning a process.
  FileView {
    id: fan1File
    path: root.fanDir.length > 0 ? root.fanDir + "/fan1_input" : ""
    watchChanges: false
    printErrors: false
    onLoaded: {
      var n = parseInt(String(text()).trim(), 10)
      if (isFinite(n) && n >= 0) {
        root.fan1Rpm = n
        root.fan1Available = true
      }
    }
    onLoadFailed: root.fan1Available = false
  }

  FileView {
    id: fan2File
    path: root.fanDir.length > 0 ? root.fanDir + "/fan2_input" : ""
    watchChanges: false
    printErrors: false
    onLoaded: {
      var n = parseInt(String(text()).trim(), 10)
      if (isFinite(n) && n >= 0) {
        root.fan2Rpm = n
        root.fan2Available = true
      }
    }
    onLoadFailed: root.fan2Available = false
  }

  FileView {
    id: cpuTempFile
    path: root.cpuTempDir.length > 0 ? root.cpuTempDir + "/temp1_input" : ""
    watchChanges: false
    printErrors: false
    onLoaded: {
      var c = root.tempCelsius(text())
      if (c >= 0) {
        root.cpuTempC = c
        root.cpuTempAvailable = true
      } else {
        root.cpuTempAvailable = false
      }
    }
    onLoadFailed: root.cpuTempAvailable = false
  }

  FileView {
    id: nvmeTempFile
    path: root.nvmeTempDir.length > 0 ? root.nvmeTempDir + "/temp1_input" : ""
    watchChanges: false
    printErrors: false
    onLoaded: {
      var c = root.tempCelsius(text())
      if (c >= 0) {
        root.nvmeTempC = c
        root.nvmeTempAvailable = true
      } else {
        root.nvmeTempAvailable = false
      }
    }
    onLoadFailed: root.nvmeTempAvailable = false
  }

  FileView {
    id: wifiTempFile
    path: root.wifiTempDir.length > 0 ? root.wifiTempDir + "/temp1_input" : ""
    watchChanges: false
    printErrors: false
    onLoaded: {
      var c = root.tempCelsius(text())
      if (c >= 0) {
        root.wifiTempC = c
        root.wifiTempAvailable = true
      } else {
        root.wifiTempAvailable = false
      }
    }
    onLoadFailed: root.wifiTempAvailable = false
  }

  Timer {
    id: sampleTimer
    interval: root.intervalMs
    repeat: true
    running: root.sampling
    triggeredOnStart: false
    onTriggered: root.sampleNow()
  }

  // The baseline read and the first measurement would otherwise be a whole
  // interval apart, leaving a freshly opened panel blank for two seconds.
  Timer {
    id: primeTimer
    interval: 320
    repeat: false
    onTriggered: root.sampleNow()
  }

  Timer {
    id: anim
    interval: 33
    repeat: true
    running: root.opened
    onTriggered: root.animNow = Date.now()
  }

  // ---- content -------------------------------------------------------------
  readonly property int contentWidthNormal: 500

  // Faint rounded cards around the CPU and RAM readouts. The border is theme
  // meta colour at low alpha, so it separates the sections without becoming a
  // second visual weight beside the traces.
  readonly property int sectionPadding: Style.spacing.md
  readonly property int sectionRadius: Style.space(6)
  readonly property color sectionBorder: Util.alpha(root.textMeta, 0.45)

  KeyboardPanel {
    id: popup
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: content
    contentWidth: popup.fittedContentWidth(Style.space(root.contentWidthNormal))
    contentHeight: popup.fittedContentHeight(content.implicitHeight)

    // While pinned, keep only the card in the layer surface's input region.
    // Clicks elsewhere then reach the applications behind the overlay instead
    // of being caught by KeyboardPanel's dismissal area. Unpinned, this is
    // the full-screen region KeyboardPanel uses by default.
    mask: Region {
      x: root.pinned ? Math.round(popup.cardTarget.x) : 0
      y: root.pinned ? Math.round(popup.cardTarget.y) : 0
      width: root.pinned ? Math.round(popup.cardTarget.width) : popup.screenW
      height: root.pinned ? Math.round(popup.cardTarget.height) : popup.screenH
    }

    Column {
      id: content
      width: parent.width
      spacing: Style.spacing.lg
      focus: true
      Keys.onEscapePressed: root.close()

      // Header
      Item {
        width: parent.width
        height: Style.space(22)

        Row {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(8)

          Text {
            anchors.verticalCenter: parent.verticalCenter
            // nf-md-cpu / memory chip, U+F035B
            text: "\u{F035B}"
            textFormat: Text.PlainText
            color: root.bandColor
            font.family: root.fontFamily
            font.pixelSize: Style.font.icon
          }
          Text {
            anchors.verticalCenter: parent.verticalCenter
            text: "CPU"
            textFormat: Text.PlainText
            color: root.textLabel
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 1.5
          }
          Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.coreSeries.length > 0
              ? "· " + root.coreSeries.length + " cores · " + root.spanSeconds + "s window"
              : "· reading /proc/stat"
            textFormat: Text.PlainText
            color: root.textMeta
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }

        Row {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.spacing.sm

          PanelActionButton {
            // nf-md-pin / pin-off, U+F0403 / U+F0404
            iconText: root.pinned ? "\u{F0404}" : "\u{F0403}"
            tooltipText: root.pinned ? "Unpin panel" : "Pin panel open"
            foreground: root.pinned ? Color.accent : root.textSecondary
            bordered: true
            onClicked: root.pinned = !root.pinned
          }

          PanelActionButton {
            iconText: "󰅋"
            tooltipText: "Sample now"
            foreground: root.textSecondary
            bordered: true
            onClicked: root.refresh()
          }
        }
      }

      // Average and memory: the CPU trace takes three quarters of the width,
      // the RAM monitor the remaining quarter.
      Row {
        id: mainRow
        width: parent.width
        spacing: Style.spacing.lg

        Rectangle {
          id: cpuCard
          width: (mainRow.width - mainRow.spacing) * 0.75
          height: cpuColumn.implicitHeight + root.sectionPadding * 2
          color: "transparent"
          radius: root.sectionRadius
          border.width: 1
          border.color: root.sectionBorder

          Column {
            id: cpuColumn
            width: parent.width - root.sectionPadding * 2
            spacing: Style.spacing.sm
            x: root.sectionPadding
            y: root.sectionPadding

            // Average: the main display.
            Item {
              width: parent.width
              height: Style.font.displayLarge + Style.spacing.xxs

              Column {
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                spacing: 0

                Text {
                  text: "AVERAGE"
                  textFormat: Text.PlainText
                  color: root.textLabel
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.letterSpacing: 1
                }
                Text {
                  text: root.measuring && root.samples.length === 0 ? "measuring…" : "across all cores"
                  textFormat: Text.PlainText
                  color: root.textMeta
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }
              }

              Text {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                text: Model.fmtPct(root.headNow)
                textFormat: Text.PlainText
                color: root.bandColor
                font.family: root.fontFamily
                font.pixelSize: Style.font.displayLarge
                font.bold: true
              }
            }

            Sparkline {
              width: parent.width
              height: Style.space(64)
              samples: root.samples
              intervalMs: root.intervalMs
              slotCount: root.slotCount
              capacity: root.capacity
              headValue: root.headNow
              nowMs: root.animNow
              traceColor: root.bandColor
              guideColor: root.textMeta
              goodValue: root.bandGood
              fairValue: root.bandFair
              goodColor: root.goodColor
              fairColor: root.fairColor
              showGuides: true
              showStems: true
            }

            // Window stats, describing exactly the span drawn above.
            Item {
              width: parent.width
              height: Style.font.caption + 2

              Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - Style.space(110)
                text: root.lastError.length > 0
                  ? root.lastError
                  : root.measuring && root.samples.length === 0
                    ? "sampling /proc/stat…"
                    : root.realSamples < 3
                      ? "warming up…"
                      : "min " + Model.fmtPct(root.windowStats.min)
                        + " · avg " + Model.fmtPct(root.windowStats.avg)
                        + " · max " + Model.fmtPct(root.windowStats.max)
                textFormat: Text.PlainText
                color: root.lastError.length > 0 ? root.alarmColor : root.textMeta
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
              }

              Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: root.samples.length > 0 ? "1 sample / " + root.intervalSeconds + "s" : ""
                textFormat: Text.PlainText
                color: root.textMeta
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }
            }
          }
        }

        // RAM is a level, not a waveform: a gauge answers "how much headroom
        // is left" at a glance, where a trace would mostly show the same line
        // drifting. It echoes the bar chip's vertical fill.
        Rectangle {
          id: ramCard
          width: (mainRow.width - mainRow.spacing) * 0.25
          height: cpuCard.height
          color: "transparent"
          radius: root.sectionRadius
          border.width: 1
          border.color: root.sectionBorder

          Item {
            id: ramGauge
            anchors.left: parent.left
            anchors.leftMargin: root.sectionPadding
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.topMargin: root.sectionPadding
            anchors.bottomMargin: root.sectionPadding
            width: Style.space(8)

            Rectangle {
              anchors.fill: parent
              radius: width / 2
              color: Util.alpha(root.memoryColor, 0.22)
            }

            Rectangle {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              height: root.memory.usedPct >= 0
                ? Math.max(3, parent.height * Math.max(0, Math.min(100, root.memory.usedPct)) / 100)
                : 0
              radius: width / 2
              color: root.memoryColor

              Behavior on height {
                NumberAnimation {
                  duration: Style.duration(300)
                  easing.type: Easing.OutCubic
                }
              }
            }
          }

          Column {
            id: ramColumn
            anchors.left: ramGauge.right
            anchors.leftMargin: Style.spacing.sm
            anchors.right: parent.right
            anchors.rightMargin: root.sectionPadding
            anchors.top: parent.top
            anchors.topMargin: root.sectionPadding
            spacing: Style.spacing.xxs

            // Same height as the CPU's average row, and the percentage is
            // bottom-aligned inside it, so the two large readings sit on one
            // baseline across the cards.
            Item {
              width: parent.width
              height: Style.font.displayLarge + Style.spacing.xxs

              Text {
                id: ramLabel
                anchors.right: ramValue.left
                anchors.rightMargin: Style.spacing.xs
                anchors.baseline: ramValue.baseline
                text: "RAM"
                textFormat: Text.PlainText
                color: root.textLabel
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.letterSpacing: 1
              }

              Text {
                id: ramValue
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                text: Model.fmtPct(root.memory.usedPct)
                textFormat: Text.PlainText
                color: root.memoryColor
                font.family: root.fontFamily
                font.pixelSize: Style.font.displayLarge
                font.bold: true
              }
            }

            Text {
              width: parent.width
              horizontalAlignment: Text.AlignRight
              text: root.hasMemory
                ? Model.fmtBytes(root.memory.usedBytes) + " / " + Model.fmtBytes(root.memory.totalBytes)
                : "—"
              textFormat: Text.PlainText
              color: root.textMeta
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }

            Text {
              width: parent.width
              horizontalAlignment: Text.AlignRight
              visible: root.hasSwapInUse
              text: root.hasSwapInUse ? "swap " + Model.fmtBytes(root.memory.swapUsedBytes) : ""
              textFormat: Text.PlainText
              color: root.textMeta
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }

          // ECO toggle: stops Superwhisper + ttsd to reclaim RAM/CPU.
          // Shaped like the power-profile pills; illuminated when active, faded when off.
          Item {
            id: ecoPillWrap
            anchors.right: parent.right
            anchors.rightMargin: root.sectionPadding
            anchors.left: ramColumn.left
            anchors.bottom: parent.bottom
            anchors.bottomMargin: root.sectionPadding
            implicitHeight: ecoPill.implicitHeight + Style.space(8)
            height: implicitHeight

            // Fog halo: an oversized accent surface blurred behind the pill,
            // so the light spills softly into the card instead of drawing a
            // second border around it. Sized beyond the button so the blur
            // has room to fall off inside the card.
            Item {
              id: ecoGlow
              anchors.centerIn: ecoPill
              width: ecoPill.width + Style.space(64)
              height: ecoPill.height + Style.space(40)
              opacity: root.ecoMode ? 1.0 : 0.0
              visible: opacity > 0
              layer.enabled: visible
              layer.smooth: true
              layer.effect: MultiEffect {
                blurEnabled: true
                blur: 0.85
                blurMax: 48
              }

              Rectangle {
                anchors.fill: parent
                anchors.margins: Style.space(6)
                radius: height / 2
                color: Util.alpha(Color.accent, 0.34)
              }

              Behavior on opacity { NumberAnimation { duration: Style.duration(220) } }
            }

            Button {
              id: ecoPill
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              text: root.ecoBusy ? "ECO…" : "ECO"
              fontSize: Style.font.bodySmall
              // Keep the label at theme foreground so it stays legible on the
              // selected fill; the accent reads through the fill/glow, not the
              // glyph colour (accent-on-accent was washing the text out).
              foreground: root.textPrimary
              accent: Color.accent
              fontFamily: root.fontFamily
              horizontalPadding: Style.spacing.controlPaddingX + Style.space(10)
              verticalPadding: Style.spacing.controlPaddingY + Style.space(2)
              bordered: true
              selected: root.ecoMode
              enabled: !root.ecoBusy
              opacity: root.ecoBusy ? 0.75 : (root.ecoMode ? 1.0 : 0.62)
              onClicked: root.applyEco(!root.ecoMode)

              Behavior on opacity { NumberAnimation { duration: Style.duration(140) } }
            }
          }
        }
      }

      // Cooling row: the fan card sits under the CPU card and the thermal
      // card under the RAM card, so both rows share the same 75 / 25 split.
      Row {
        id: coolingRow
        width: parent.width
        spacing: Style.spacing.lg
        visible: root.fanCount > 0 || root.thermalCount > 0

        readonly property real cardHeight: Math.max(fanColumn.implicitHeight, thermalColumn.implicitHeight)
          + root.sectionPadding * 2

        Rectangle {
          id: fanCard
          width: (coolingRow.width - coolingRow.spacing) * 0.75
          height: coolingRow.cardHeight
          visible: root.fanCount > 0
          color: "transparent"
          radius: root.sectionRadius
          border.width: 1
          border.color: root.sectionBorder

          Column {
            id: fanColumn
            x: root.sectionPadding
            y: root.sectionPadding
            width: parent.width - root.sectionPadding * 2
            spacing: Style.spacing.xs

            Text {
              text: "FANS"
              textFormat: Text.PlainText
              color: root.textLabel
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 1
            }

            Row {
              id: fanRow
              width: parent.width
              spacing: Style.spacing.lg

              FanReadout {
                width: (fanRow.width - fanRow.spacing * Math.max(0, root.fanCount - 1)) / Math.max(1, root.fanCount)
                visible: root.fan1Available
                label: "FAN 1"
                rpm: root.fan1Rpm
                slowRpm: root.fanBandSlow
                fastRpm: root.fanBandFast
                active: root.opened
                nowMs: root.animNow
                fontFamily: root.fontFamily
                textPrimary: root.textPrimary
                textSecondary: root.textSecondary
                textMeta: root.textMeta
              }

              FanReadout {
                width: (fanRow.width - fanRow.spacing * Math.max(0, root.fanCount - 1)) / Math.max(1, root.fanCount)
                visible: root.fan2Available
                label: "FAN 2"
                rpm: root.fan2Rpm
                slowRpm: root.fanBandSlow
                fastRpm: root.fanBandFast
                active: root.opened
                nowMs: root.animNow
                fontFamily: root.fontFamily
                textPrimary: root.textPrimary
                textSecondary: root.textSecondary
                textMeta: root.textMeta
              }
            }
          }
        }

        Rectangle {
          id: thermalCard
          width: (coolingRow.width - coolingRow.spacing) * 0.25
          height: coolingRow.cardHeight
          visible: root.thermalCount > 0
          color: "transparent"
          radius: root.sectionRadius
          border.width: 1
          border.color: root.sectionBorder

          Column {
            id: thermalColumn
            x: root.sectionPadding
            y: root.sectionPadding
            width: parent.width - root.sectionPadding * 2
            spacing: Style.spacing.xxs

            Text {
              text: "THERMALS"
              textFormat: Text.PlainText
              color: root.textLabel
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 1
            }

            ThermalReadout {
              width: parent.width
              visible: root.cpuTempAvailable
              label: "CPU"
              celsius: root.cpuTempC
              goodC: root.tempBandGood
              fairC: root.tempBandFair
              fontFamily: root.fontFamily
              textPrimary: root.textPrimary
              textMeta: root.textMeta
              goodColor: root.goodColor
              fairColor: root.fairColor
              poorColor: root.poorColor
            }

            ThermalReadout {
              width: parent.width
              visible: root.nvmeTempAvailable
              label: "NVME"
              celsius: root.nvmeTempC
              goodC: root.tempBandGood
              fairC: root.tempBandFair
              fontFamily: root.fontFamily
              textPrimary: root.textPrimary
              textMeta: root.textMeta
              goodColor: root.goodColor
              fairColor: root.fairColor
              poorColor: root.poorColor
            }

            ThermalReadout {
              width: parent.width
              visible: root.wifiTempAvailable
              label: "WI-FI"
              celsius: root.wifiTempC
              goodC: root.tempBandGood
              fairC: root.tempBandFair
              fontFamily: root.fontFamily
              textPrimary: root.textPrimary
              textMeta: root.textMeta
              goodColor: root.goodColor
              fairColor: root.fairColor
              poorColor: root.poorColor
            }
          }
        }
      }

      // Per-core traces.
      Item {
        width: parent.width
        height: Style.font.caption + 2
        visible: root.showCores && root.coreSeries.length > 0

        Text {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          text: "CORES"
          textFormat: Text.PlainText
          color: root.textLabel
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 1
        }

        Text {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          text: "same " + root.spanSeconds + "s window"
          textFormat: Text.PlainText
          color: root.textMeta
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }
      }

      Flow {
        id: coreFlow
        width: parent.width
        spacing: Style.spacing.lg
        visible: root.showCores && root.coreSeries.length > 0

        Repeater {
          // Model by count, not by the array: replacing the array every
          // interval would make the Repeater destroy and rebuild every tile
          // once a second. A stable count lets each delegate keep its identity
          // and simply receive the next series object.
          model: root.coreSeries.length

          CoreTile {
            required property int index
            width: (coreFlow.width - Style.spacing.lg * (root.coreColumns - 1)) / root.coreColumns
            coreName: root.coreSeries[index] ? root.coreSeries[index].name : ""
            seriesData: root.coreSeries[index] ? root.coreSeries[index] : null
            intervalMs: root.intervalMs
            slotCount: root.slotCount
            capacity: root.capacity
            goodValue: root.bandGood
            fairValue: root.bandFair
            animated: root.opened
            nowMs: root.animNow
            fontFamily: root.fontFamily
            textPrimary: root.textPrimary
            textMeta: root.textMeta
            guideColor: root.textMeta
            goodColor: root.goodColor
            fairColor: root.fairColor
            poorColor: root.poorColor
          }
        }
      }

      // Power profiles + ECO mode: their own card at the bottom.
      Rectangle {
        width: parent.width
        height: profileColumn.implicitHeight + root.sectionPadding * 2
        visible: root.profiles.length > 0
        color: "transparent"
        radius: root.sectionRadius
        border.width: 1
        border.color: root.sectionBorder

        Column {
          id: profileColumn
          x: root.sectionPadding
          y: root.sectionPadding
          width: parent.width - root.sectionPadding * 2
          spacing: Style.spacing.sm

          Text {
            text: "POWER PROFILE"
            textFormat: Text.PlainText
            color: root.textLabel
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 1
          }

          Row {
            id: profileRow
            width: parent.width
            spacing: Style.spacing.sm

            readonly property real cellWidth: root.profiles.length > 0
              ? (width - spacing * (root.profiles.length - 1)) / root.profiles.length
              : 0

            Repeater {
              model: root.profiles

              Item {
                id: profilePillWrap
                required property var modelData
                required property int index
                width: profileRow.cellWidth
                implicitHeight: profilePill.implicitHeight + Style.space(8)
                height: implicitHeight

                readonly property bool isActive: root.activeProfile === String(modelData)

                Item {
                  id: profileGlow
                  anchors.centerIn: profilePill
                  width: profilePill.width + Style.space(64)
                  height: profilePill.height + Style.space(40)
                  opacity: profilePillWrap.isActive ? 1.0 : 0.0
                  visible: opacity > 0
                  layer.enabled: visible
                  layer.smooth: true
                  layer.effect: MultiEffect {
                    blurEnabled: true
                    blur: 0.85
                    blurMax: 48
                  }

                  Rectangle {
                    anchors.fill: parent
                    anchors.margins: Style.space(6)
                    radius: height / 2
                    color: Util.alpha(Color.accent, 0.34)
                  }

                  Behavior on opacity { NumberAnimation { duration: Style.duration(220) } }
                }

                Button {
                  id: profilePill
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  iconText: root.profileIcon(String(modelData))
                  iconSize: Style.font.body
                  text: root.profileLabel(String(modelData))
                  fontSize: Style.font.bodySmall
                  foreground: root.textPrimary
                  fontFamily: root.fontFamily
                  horizontalPadding: Style.spacing.controlPaddingX
                  verticalPadding: Style.spacing.controlPaddingY + Style.space(2)
                  bordered: true
                  active: profilePillWrap.isActive
                  enabled: !root.profileBusy
                  onClicked: root.setProfile(String(modelData))
                }
              }
            }
          }

          Text {
            width: parent.width
            visible: root.profileError.length > 0
            text: root.profileError
            textFormat: Text.PlainText
            color: root.alarmColor
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }
        }
      }

      // Footer
      Item {
        width: parent.width
        height: Style.font.caption + 2

        Text {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          width: parent.width - Style.space(120)
          text: root.lastError.length > 0
            ? root.lastError
            : "sampling " + root.intervalSeconds + "s · middle-click the bar gauge to sample now"
          textFormat: Text.PlainText
          color: root.lastError.length > 0 ? root.alarmColor : root.textMeta
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }

        Text {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          text: root.coreSeries.length > 0 ? root.coreSeries.length + " logical cores" : ""
          textFormat: Text.PlainText
          color: root.textMeta
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }
      }
    }
  }
}
