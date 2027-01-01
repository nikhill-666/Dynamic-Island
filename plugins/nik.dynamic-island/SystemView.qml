import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "CpuModel.js" as Cpu

// Compact live system monitor shown inside the island for the CPU chip.
// It shares nik.cpu's Model.js and Sparkline.qml, including the smoothly
// scrolling animated trace, RAM gauge and ECO toggle behaviour.
Item {
  id: root

  property bool active: false
  property var settings: ({})
  property string fontFamily: Style.font.family
  property bool showDividers: true

  function setting(name, fallback) {
    var v = settings ? settings[name] : undefined
    return v === undefined || v === null ? fallback : v
  }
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

  readonly property int intervalSeconds: clampInt(setting("intervalSeconds", 1), 1, 10, 1)
  readonly property int spanSeconds: clampInt(setting("spanSeconds", 60), 10, 600, 60)
  readonly property real goodPercent: clampReal(setting("goodPercent", 50), 1, 100, 50)
  readonly property real fairPercent: clampReal(setting("fairPercent", 80), 1, 100, 80)
  readonly property real ramGoodPercent: clampReal(setting("ramGoodPercent", 70), 1, 100, 70)
  readonly property real ramFairPercent: clampReal(setting("ramFairPercent", 90), 1, 100, 90)
  readonly property real fanSlowRpm: clampReal(setting("fanSlowRpm", 3500), 100, 20000, 3500)
  readonly property real fanFastRpm: clampReal(setting("fanFastRpm", 6000), 200, 20000, 6000)
  readonly property real bandGood: Math.min(goodPercent, fairPercent)
  readonly property real bandFair: Math.max(goodPercent, fairPercent)
  readonly property real ramBandGood: Math.min(ramGoodPercent, ramFairPercent)
  readonly property real ramBandFair: Math.max(ramGoodPercent, ramFairPercent)
  readonly property real fanBandSlow: Math.min(fanSlowRpm, fanFastRpm)
  readonly property real fanBandFast: Math.max(fanSlowRpm, fanFastRpm)

  readonly property color fg: Commons.Color.popups.text
  readonly property color muted: Util.alpha(Commons.Color.popups.text, 0.52)
  readonly property color textSecondary: Util.alpha(Commons.Color.popups.text, 0.72)
  readonly property color textMeta: Util.alpha(Commons.Color.popups.text, 0.32)
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: Commons.Color.urgent
  readonly property color goodColor: Commons.Color.accent
  readonly property color fairColor: Commons.Color.warning
  readonly property color poorColor: Commons.Color.urgent

  function forBand(name) {
    if (name === "poor") return root.poorColor
    if (name === "fair") return root.fairColor
    if (name === "unknown") return root.textMeta
    return root.goodColor
  }

  // ---- sampling geometry -------------------------------------------------
  readonly property int intervalMs: Math.max(250, Math.round(intervalSeconds * 1000))
  readonly property int slotCount: Math.max(2, Math.round(spanSeconds * 1000 / intervalMs) + 1)
  readonly property int capacity: slotCount + 3

  // ---- history -----------------------------------------------------------
  property var samples: []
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
  property real load1: 0
  property real load5: 0
  property real load15: 0
  property var cores: []
  property var sysStats: ({ tempC: -1, fanRpm: -1, freqGhz: -1, uptimeSec: -1 })

  property real headFrom: 0
  property real headTo: 0
  property real headStartMs: 0
  property real animNow: Date.now()

  // ---- fan icon animation (same three-stage spin as nik.cpu FanReadout) ----
  readonly property real fanRpm: sysStats.fanRpm >= 0 ? sysStats.fanRpm : 0
  readonly property int fanStage: fanRpm <= 0 ? 0
    : fanRpm < fanBandSlow ? 1
      : fanRpm < fanBandFast ? 2 : 3
  readonly property real fanTargetPeriodMs: fanStage === 1 ? 2200
    : fanStage === 2 ? 900
      : fanStage === 3 ? 380 : 2200
  property real fanSpinPeriodMs: fanTargetPeriodMs
  property real fanAngle: 0
  property real fanLastTickMs: 0

  Behavior on fanSpinPeriodMs {
    NumberAnimation {
      duration: Style.duration(500)
      easing.type: Easing.OutCubic
    }
  }

  onAnimNowChanged: advanceFan(animNow)
  onSysStatsChanged: if (root.fanRpm <= 0) root.fanAngle = 0

  function advanceFan(now) {
    if (!root.active) {
      fanLastTickMs = now
      return
    }
    if (fanLastTickMs <= 0) {
      fanLastTickMs = now
      return
    }
    var dt = now - fanLastTickMs
    fanLastTickMs = now
    if (!(dt > 0) || dt > 250) dt = 33
    if (fanStage <= 0) {
      fanAngle = 0
      return
    }
    fanAngle = (fanAngle + 360 * dt / fanSpinPeriodMs) % 360
  }

  readonly property real lastPct: samples.length > 0 ? samples[samples.length - 1].v : -1
  readonly property string bandNow: samples.length === 0
    ? "unknown"
    : Cpu.band(lastPct, bandGood, bandFair)
  readonly property color bandColor: forBand(bandNow)
  readonly property var windowStats: Cpu.stats(samples)

  readonly property string memoryBand: memory.usedPct >= 0
    ? Cpu.band(memory.usedPct, ramBandGood, ramBandFair)
    : "unknown"
  readonly property color memoryColor: forBand(memoryBand)
  readonly property bool hasSwapInUse: memory.swapUsedBytes > 0

  readonly property real headNow: {
    if (samples.length === 0) return -1
    if (!root.active) return lastPct
    return Cpu.easedHead(root.headFrom, root.headTo, root.headStartMs, root.animNow, root.intervalMs)
  }
  // Displayed CPU percentage follows the same eased head as the trace so the
  // big number glides between readings instead of jumping once per sample.
  readonly property real shownPct: {
    if (samples.length === 0) return -1
    var v = root.active ? root.headNow : root.lastPct
    return Math.max(0, Math.min(100, v))
  }
  readonly property string shownBand: samples.length === 0
    ? "unknown"
    : Cpu.band(root.shownPct, bandGood, bandFair)
  readonly property color shownBandColor: forBand(root.shownBand)

  // ---- eco mode (same voice services as nik.cpu) -------------------------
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
    var units = enable
      ? ["tts-battery-watch", "tts-lock-auth", "tts-net-watch", "tts-reminder-watch", "tts-weather-watch", "ttsd", "superwhisper"]
      : ["superwhisper", "ttsd", "tts-battery-watch", "tts-lock-auth", "tts-net-watch", "tts-reminder-watch", "tts-weather-watch"]
    ecoApplyProc.command = ["systemctl", "--user", action].concat(units)
    ecoApplyProc.running = true
  }

  // ---- reading -----------------------------------------------------------
  function sampleNow() {
    if (!root.active) return
    if (!statProc.running) statProc.running = true
    if (!sysProc.running) sysProc.running = true
  }

  function updateSysStats(raw) {
    if (!root.active) return
    var next = { tempC: -1, fanRpm: -1, freqGhz: -1, uptimeSec: -1 }
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var parts = lines[i].trim().split(/\s+/)
      if (parts.length < 2) continue
      var value = parseFloat(parts[1])
      if (!isFinite(value)) continue
      if (parts[0] === "temp") {
        var c = value / 1000
        if (c > -50 && c < 150) next.tempC = c
      } else if (parts[0] === "fan") {
        if (value >= 0 && value < 100000) next.fanRpm = value
      } else if (parts[0] === "freq") {
        var ghz = value / 1000000
        if (ghz > 0 && ghz < 20) next.freqGhz = ghz
      } else if (parts[0] === "uptime") {
        if (value >= 0) next.uptimeSec = value
      }
    }
    root.sysStats = next
  }

  function formatUptime(raw) {
    var s = Math.max(0, Number(raw) || 0)
    var days = Math.floor(s / 86400)
    var hours = Math.floor((s % 86400) / 3600)
    var mins = Math.floor((s % 3600) / 60)
    if (days > 0) return days + "d " + hours + "h"
    if (hours > 0) return hours + "h " + mins + "m"
    return mins + "m"
  }

  function resetSysStats() {
    sysStats = { tempC: -1, fanRpm: -1, freqGhz: -1, uptimeSec: -1 }
  }

  function startSampling() {
    if (!root.active) return
    if (samples.length === 0) {
      sampleNow()
      primeTimer.restart()
    }
    sampleTimer.restart()
  }

  function reset() {
    samples = []
    prevCounters = null
    measuring = true
    realSamples = 0
    lastError = ""
    cores = []
    resetSysStats()
    load1 = 0
    load5 = 0
    load15 = 0
    headFrom = 0
    headTo = 0
    headStartMs = 0
    animNow = Date.now()
  }

  function pushAverage(value, nowMs) {
    if (samples.length === 0) {
      samples = [{ t: nowMs, v: value }]
      headFrom = value
      headTo = value
      headStartMs = nowMs
      return
    }
    headFrom = Cpu.easedHead(headFrom, headTo, headStartMs, nowMs, intervalMs)
    headTo = value
    headStartMs = nowMs
    var next = samples.slice()
    next.push({ t: nowMs, v: value })
    if (next.length > capacity) next = next.slice(next.length - capacity)
    samples = next
  }

  function ingest(text) {
    var current = Cpu.parseStat(text)
    if (current.length === 0) {
      lastError = "unreadable /proc/stat"
      return
    }
    lastError = ""

    var mem = Cpu.parseMeminfo(text)
    if (mem) memory = mem

    var lines = String(text || "").split("\n")
    for (var l = 0; l < lines.length; l++) {
      var m = /^\s*([0-9]+\.[0-9]+)\s/.exec(lines[l])
      if (m) {
        var loadParts = lines[l].trim().split(/\s+/)
        var l1 = parseFloat(loadParts[0])
        var l5 = parseFloat(loadParts[1])
        var l15 = parseFloat(loadParts[2])
        if (isFinite(l1)) root.load1 = l1
        if (isFinite(l5)) root.load5 = l5
        if (isFinite(l15)) root.load15 = l15
        break
      }
    }

    if (!prevCounters) {
      prevCounters = current
      measuring = true
      return
    }

    var deltas = Cpu.usageDeltas(prevCounters, current)
    prevCounters = current

    var average = -1
    var coreValues = []
    for (var i = 0; i < deltas.length; i++) {
      if (deltas[i].name === "cpu") {
        average = deltas[i].value
      } else if (/^cpu[0-9]+$/.test(deltas[i].name)) {
        coreValues.push(deltas[i].value >= 0 ? deltas[i].value : 0)
      }
    }
    if (!(average >= 0)) return

    root.cores = coreValues
    var now = Date.now()
    pushAverage(average, now)
    realSamples++
    measuring = false
  }

  onActiveChanged: {
    if (active) {
      reset()
      animNow = Date.now()
      startSampling()
      refreshEco()
    } else {
      sampleTimer.stop()
      primeTimer.stop()
      anim.stop()
      fanAngle = 0
      fanLastTickMs = 0
    }
  }

  Component.onCompleted: {
    if (active) {
      animNow = Date.now()
      startSampling()
      refreshEco()
    }
  }

  Timer {
    id: sampleTimer
    interval: root.intervalMs
    repeat: true
    running: false
    triggeredOnStart: false
    onTriggered: root.sampleNow()
  }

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
    running: root.active
    onTriggered: root.animNow = Date.now()
  }

  Process {
    id: statProc
    command: ["cat", "/proc/stat", "/proc/meminfo", "/proc/loadavg"]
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
      if (code !== 0) root.measuring = false
    }
  }

  // CPU package temperature, fan speed, average clock and uptime straight from
  // sysfs/procfs. Missing sensors simply print nothing and stay "—".
  Process {
    id: sysProc
    command: ["sh", "-c",
      "for d in /sys/class/hwmon/hwmon*; do n=$(cat \"$d/name\" 2>/dev/null) || continue; " +
      "case \"$n\" in coretemp|k10temp|zenpower|cpu_thermal|cpu-thermal) " +
      "t=$(cat \"$d/temp1_input\" 2>/dev/null) && { echo \"temp $t\"; break; };; esac; done; " +
      "for d in /sys/class/hwmon/hwmon*; do n=$(cat \"$d/name\" 2>/dev/null) || continue; " +
      "case \"$n\" in thinkpad|asus|dell_smm|hp|nct6775|it87|applesmc) " +
      "f=$(cat \"$d/fan1_input\" 2>/dev/null) && { echo \"fan $f\"; break; };; esac; done; " +
      "sum=0; count=0; " +
      "for f in /sys/devices/system/cpu/cpu[0-9]*/cpufreq/scaling_cur_freq; do " +
      "[ -r \"$f\" ] || continue; v=$(cat \"$f\" 2>/dev/null) || continue; " +
      "sum=$((sum + v)); count=$((count + 1)); [ \"$count\" -ge 64 ] && break; done; " +
      "if [ \"$count\" -eq 0 ]; then for f in /sys/devices/system/cpu/cpu[0-9]*/cpufreq/cpuinfo_cur_freq; do " +
      "[ -r \"$f\" ] || continue; v=$(cat \"$f\" 2>/dev/null) || continue; " +
      "sum=$((sum + v)); count=$((count + 1)); [ \"$count\" -ge 64 ] && break; done; fi; " +
      "[ \"$count\" -gt 0 ] && echo \"freq $((sum / count))\"; " +
      "u=$(cut -d' ' -f1 /proc/uptime 2>/dev/null); [ -n \"$u\" ] && echo \"uptime $u\""
    ]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.updateSysStats(text)
    }
    stderr: StdioCollector { waitForEnd: true }
  }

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
      if (code !== 0 && root.ecoError === "") root.ecoError = "could not toggle voice services"
      root.refreshEco()
    }
  }

  implicitWidth: 688
  implicitHeight: columnsRow.implicitHeight

  component StatTile: Rectangle {
    id: tile
    property string label: ""
    property string value: "—"
    property color valueColor: root.fg
    property real tileWidth: 146
    property string glyph: ""
    property color glyphColor: root.textSecondary
    property real glyphRotation: 0
    width: tileWidth
    height: 64
    radius: 12
    color: Util.alpha(root.fg, 0.035)
    border.width: 1
    border.color: Util.alpha(root.fg, 0.08)

    Item {
      x: 10
      y: 0
      width: parent.width - 18
      height: parent.height

      Item {
        id: tileIcon
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: Style.font.iconLarge + Style.spacing.xs
        height: width

        OpticalGlyph {
          anchors.centerIn: parent
          width: parent.width
          height: parent.height
          visible: tile.glyph !== ""
          text: tile.glyph
          fontFamily: root.fontFamily
          fontSize: Style.font.iconLarge
          paintedSize: Style.font.iconLarge
          color: tile.glyphColor
          rotation: tile.glyphRotation
          transformOrigin: Item.Center
        }
      }

      Column {
        anchors.left: tileIcon.right
        anchors.leftMargin: 8
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 3

        Text {
          textFormat: Text.PlainText
          text: tile.label
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 1.0
        }
        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: tile.value
          color: tile.valueColor
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          font.bold: true
          elide: Text.ElideRight
        }
      }
    }
  }

  Row {
    id: columnsRow
    width: parent.width
    spacing: 16

    // Left: CPU, RAM, cores
    Column {
      id: leftColumn
      width: 372
      spacing: 10

    // Headline
    Item {
      width: parent.width
      height: 40

      Row {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        spacing: 4
        Text {
          textFormat: Text.PlainText
          text: root.samples.length === 0 ? "—" : String(Math.round(root.shownPct))
          color: root.fg
          font.family: root.fontFamily
          font.pixelSize: Style.font.displayLarge
          font.letterSpacing: -0.5
        }
        Text {
          anchors.baseline: parent.children[0].baseline
          textFormat: Text.PlainText
          text: "%"
          color: root.shownBandColor
          font.family: root.fontFamily
          font.pixelSize: Style.font.title
          Behavior on color { ColorAnimation { duration: Style.duration(220) } }
        }
      }

      Column {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        spacing: 2
        Text {
          anchors.right: parent.right
          textFormat: Text.PlainText
          text: "CPU LOAD"
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 1.1
        }
        Text {
          anchors.right: parent.right
          textFormat: Text.PlainText
          text: "LOAD " + root.load1.toFixed(2) + " · " + root.load5.toFixed(2) + " · " + root.load15.toFixed(2)
          color: root.fg
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 0.6
        }
      }
    }

    // CPU trace card (animated, scrolling sparkline)
    Rectangle {
      width: parent.width
      height: 102
      radius: 12
      color: Util.alpha(root.fg, 0.035)
      border.width: 1
      border.color: Util.alpha(root.fg, 0.08)
      clip: true

      Column {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 4

        CpuSparkline {
          width: parent.width
          height: 64
          samples: root.samples
          intervalMs: root.intervalMs
          slotCount: root.slotCount
          capacity: root.capacity
          headValue: root.headNow
          nowMs: root.animNow
          traceColor: root.bandColor
          guideColor: root.muted
          goodValue: root.bandGood
          fairValue: root.bandFair
          goodColor: root.goodColor
          fairColor: root.fairColor
          showGuides: true
          showStems: true
        }

        Item {
          width: parent.width
          height: 14

          Text {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.rightMargin: 70
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.lastError.length > 0
              ? root.lastError
              : root.measuring && root.samples.length === 0
                ? "sampling /proc/stat…"
                : root.realSamples < 2
                  ? "warming up…"
                  : "min " + Cpu.fmtPct(root.windowStats.min)
                    + " · avg " + Cpu.fmtPct(root.windowStats.avg)
                    + " · max " + Cpu.fmtPct(root.windowStats.max)
            color: root.lastError.length > 0 ? root.urgent : root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }

          Text {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.samples.length > 0 ? "1 sample / " + root.intervalSeconds + "s" : ""
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }
      }
    }

    // RAM card + ECO toggle (glow sits outside the Row so toggling ECO never
    // changes the row layout)
    Item {
      width: parent.width
      height: 76

      Item {
        id: ecoGlow
        x: ecoCard.x + ecoCard.width / 2 - width / 2
        y: ecoCard.y + ecoCard.height / 2 - height / 2
        width: ecoCard.width + 34
        height: ecoCard.height + 26
        visible: root.ecoMode
        opacity: root.ecoMode ? 1 : 0
        layer.enabled: visible
        layer.smooth: true
        layer.effect: MultiEffect {
          blurEnabled: true
          blur: 0.85
          blurMax: 32
        }
        Rectangle {
          anchors.fill: parent
          anchors.margins: 9
          radius: 16
          color: Util.alpha(root.accent, 0.34)
        }
        Behavior on opacity { NumberAnimation { duration: Style.duration(200) } }
      }

      Row {
        id: ecoRow
        anchors.fill: parent
        spacing: 8

    Rectangle {
      id: ramCard
      width: parent.width - ecoCard.width - parent.spacing
      height: parent.height
      radius: 12
      color: Util.alpha(root.fg, 0.035)
      border.width: 1
      border.color: Util.alpha(root.fg, 0.08)

      Item {
        anchors.fill: parent
        anchors.margins: 10

        Item {
          width: parent.width
          height: 18
          Text {
            anchors.left: parent.left
            anchors.baseline: parent.bottom
            textFormat: Text.PlainText
            text: "RAM"
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 1.0
          }
          Text {
            anchors.right: parent.right
            anchors.baseline: parent.bottom
            textFormat: Text.PlainText
            text: Cpu.fmtPct(root.memory.usedPct)
            color: root.memoryColor
            font.family: root.fontFamily
            font.pixelSize: Style.font.title
            font.bold: true
          }
        }

        Rectangle {
          anchors.top: parent.top
          anchors.topMargin: 24
          width: parent.width
          height: 5
          radius: 2.5
          color: Util.alpha(root.fg, 0.12)
          Rectangle {
            width: parent.width * Math.max(0, Math.min(1, root.memory.usedPct / 100))
            height: parent.height
            radius: parent.radius
            color: root.memoryColor
            Behavior on width { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
          }
        }

        Text {
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.topMargin: 35
          textFormat: Text.PlainText
          text: root.memory.totalBytes > 0
            ? Cpu.fmtBytes(root.memory.usedBytes) + " / " + Cpu.fmtBytes(root.memory.totalBytes)
            : "reading memory…"
          color: root.fg
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }

        Text {
          anchors.left: parent.left
          anchors.top: parent.top
          anchors.topMargin: 49
          textFormat: Text.PlainText
          text: root.hasSwapInUse ? "swap " + Cpu.fmtBytes(root.memory.swapUsedBytes) : ""
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }
      }
    }

    Rectangle {
      id: ecoCard
      width: 108
      height: parent.height
      radius: 12
      color: root.ecoMode ? Util.alpha(root.accent, 0.20) : Util.alpha(root.fg, 0.045)
      border.width: 1
      border.color: root.ecoMode ? Util.alpha(root.accent, 0.65) : Util.alpha(root.fg, 0.12)
      opacity: root.ecoBusy ? 0.7 : (root.ecoMode ? 1.0 : 0.85)

      Behavior on color { ColorAnimation { duration: Style.duration(160) } }
      Behavior on opacity { NumberAnimation { duration: Style.duration(140) } }

      Column {
        anchors.centerIn: parent
        spacing: 2
        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: root.ecoBusy ? "ECO…" : "ECO"
          color: root.ecoMode ? root.fg : root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.title
          font.bold: true
          font.letterSpacing: 1.0
        }
        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: root.ecoMode ? "PAUSED" : "FREE RAM"
          color: root.ecoMode ? root.accent : root.textMeta
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 0.7
        }
      }

      MouseArea {
        anchors.fill: parent
        enabled: !root.ecoBusy
        hoverEnabled: true
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.applyEco(!root.ecoMode)
      }
    }
      }
    }

    Text {
      visible: root.ecoError !== ""
      width: parent.width
      textFormat: Text.PlainText
      text: root.ecoError
      color: root.urgent
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
    }

    }

    // Right: sensors, per-core usage
    Column {
      id: rightColumn
      width: parent.width - leftColumn.width - columnsRow.spacing
      spacing: 10

      Grid {
        id: sensorGrid
        width: parent.width
        columns: 2
        columnSpacing: 8
        rowSpacing: 8

        StatTile {
          tileWidth: (sensorGrid.width - sensorGrid.columnSpacing) / 2
          label: "TEMP"
          glyph: "\u{F050F}"
          value: root.sysStats.tempC >= 0 ? Math.round(root.sysStats.tempC) + "°C" : "—"
          valueColor: root.sysStats.tempC >= 85 ? root.urgent
            : (root.sysStats.tempC >= 70 ? root.fairColor : root.goodColor)
        }
        StatTile {
          tileWidth: (sensorGrid.width - sensorGrid.columnSpacing) / 2
          label: "FAN"
          glyph: "\u{F0210}"
          glyphRotation: root.fanAngle
          value: root.sysStats.fanRpm >= 0 ? Math.round(root.sysStats.fanRpm) + " RPM" : "—"
        }
        StatTile {
          tileWidth: (sensorGrid.width - sensorGrid.columnSpacing) / 2
          label: "CLOCK"
          glyph: "\u{F04C5}"
          value: root.sysStats.freqGhz >= 0 ? root.sysStats.freqGhz.toFixed(2) + " GHz" : "—"
        }
        StatTile {
          tileWidth: (sensorGrid.width - sensorGrid.columnSpacing) / 2
          label: "UPTIME"
          glyph: "\u{F051B}"
          value: root.sysStats.uptimeSec >= 0 ? root.formatUptime(root.sysStats.uptimeSec) : "—"
        }
      }

      Rectangle {
        width: parent.width
        height: 1
        visible: root.showDividers
        color: Util.alpha(root.fg, 0.10)
      }

      // Per-core usage (from the same /proc/stat deltas as the average trace)
      Rectangle {
        width: parent.width
        height: coresInner.implicitHeight + 20
        radius: 12
        color: Util.alpha(root.fg, 0.035)
        border.width: 1
        border.color: Util.alpha(root.fg, 0.08)

        Column {
          id: coresInner
          x: 10
          y: 10
          width: parent.width - 20
          spacing: 6

          Item {
            width: parent.width
            height: 14

            Text {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "CORES"
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 1.0
            }
            Text {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: root.cores.length > 0 ? root.cores.length + " LOGICAL" : ""
              color: root.textMeta
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 0.7
            }
          }

          Grid {
            id: coresGrid
            visible: root.cores.length > 0
            width: parent.width
            columns: 2
            columnSpacing: 16
            rowSpacing: 4

            Repeater {
              model: root.cores
              delegate: Item {
                id: coreCell
                required property var modelData
                required property int index
                readonly property real coreValue: Math.max(0, Math.min(100, Number(modelData) || 0))
                readonly property color coreColor: root.forBand(Cpu.band(coreValue, root.bandGood, root.bandFair))
                width: (coresGrid.width - coresGrid.columnSpacing) / 2
                height: 14

                Text {
                  id: coreLabel
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: "C" + coreCell.index
                  color: root.muted
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.letterSpacing: 0.3
                }
                Text {
                  id: corePct
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: Math.round(coreCell.coreValue) + "%"
                  color: coreCell.coreValue >= root.bandFair ? root.urgent : root.fg
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }
                Rectangle {
                  anchors.left: coreLabel.right
                  anchors.leftMargin: 6
                  anchors.right: corePct.left
                  anchors.rightMargin: 6
                  anchors.verticalCenter: parent.verticalCenter
                  height: 4
                  radius: 2
                  color: Util.alpha(root.fg, 0.12)

                  Rectangle {
                    width: parent.width * (coreCell.coreValue / 100)
                    height: parent.height
                    radius: parent.radius
                    color: coreCell.coreColor
                    Behavior on width { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
                  }
                }
              }
            }
          }

          Text {
            visible: root.cores.length === 0
            textFormat: Text.PlainText
            text: "waiting for per-core samples…"
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }
      }
    }
  }
}
