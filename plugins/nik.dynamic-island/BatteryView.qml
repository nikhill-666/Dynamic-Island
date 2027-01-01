import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons
import "BatteryModel.js" as BModel
import "batteryinsights" as Insights
import "batteryinsights/Model.js" as IModel

// Inline battery panel shown from the battery chip. Reads the same data as
// nik.power (omarchy-battery-status, power profiles, UPower, and the
// battery-insights logs) and includes the hero, stats, power-profile controls,
// battery history/usage charts and health trend.
Item {
  id: root

  property bool active: false
  property string fontFamily: Style.font.family

  property var batteryInfo: ({})
  property var profiles: []
  property string activeProfile: ""
  property bool actionBusy: false
  property string lastError: ""
  property int phraseIndex: 0

  // Electrical details + power-draw history from the kernel battery uevent.
  property var batterySys: ({
    powerW: -1, voltageV: -1, currentA: -1,
    energyNowWh: -1, energyFullWh: -1, energyDesignWh: -1,
    technology: "", model: "", manufacturer: ""
  })
  property var powerSamples: []
  property double powerNowMs: Date.now()

  // Battery history / health insights, read from the logs written by
  // nik.power's battery-insights service.
  readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME")
    || (Quickshell.env("HOME") + "/.local/state")) + "/battery-insights"
  readonly property string insightsHelper: decodeURIComponent(
    Qt.resolvedUrl("batteryinsights/bin/battery-insights").toString().replace(/^file:\/\//, ""))
  readonly property var rangeOptions: [
    { value: "24h", label: "24H" },
    { value: "7d", label: "7D" },
    { value: "30d", label: "30D" }
  ]
  property string range: "24h"
  property var samples: []
  property var healthRows: []
  property var insightsInfo: ({})
  property var report: null
  property var health: null
  readonly property int powerIntervalMs: 2000
  readonly property int powerSlotCount: 61
  readonly property int powerCapacity: 64
  readonly property real powerAxisMax: Math.max(10, maxPowerSample() * 1.25)
  readonly property string batteryModelLabel: {
    var m = String(root.batterySys.model || "").trim()
    var who = String(root.batterySys.manufacturer || "").trim()
    if (m === "" && who === "") return "—"
    return who !== "" && m !== "" ? who + " " + m : (m !== "" ? m : who)
  }

  readonly property color fg: Commons.Color.popups.text
  readonly property color muted: Util.alpha(Commons.Color.popups.text, 0.52)
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: Commons.Color.urgent
  readonly property color chargeColor: accent

  readonly property var chargingPhrases: [
    "Pumping power", "Injecting electrons", "Pouring juice",
    "Amassing watts", "Hoarding joules", "Sucking volts",
    "Topping reserves", "Soaking amps", "Inhaling kilowatts"
  ]
  readonly property var onBatteryPhrases: [
    "Slurping power", "Spending joules", "Draining watts",
    "Burning electrons", "Sipping juice", "Spending coulombs",
    "Bleeding amps", "Guzzling volts", "Munching reserves"
  ]

  function upowerStates() {
    return {
      Charging: UPowerDeviceState.Charging,
      Discharging: UPowerDeviceState.Discharging,
      FullyCharged: UPowerDeviceState.FullyCharged,
      PendingCharge: UPowerDeviceState.PendingCharge
    }
  }

  readonly property var device: UPower.displayDevice
  readonly property bool batteryPresent: !!(device && device.isPresent)

  readonly property bool discharging: {
    return !!(device && device.isPresent && UPower.onBattery)
  }
  readonly property bool chargeThresholdActive: {
    return BModel.chargeThresholdActive(device, discharging, upowerStates())
  }
  readonly property bool fullyCharged: {
    return !!(device && device.isPresent && device.state === UPowerDeviceState.FullyCharged && !chargeThresholdActive)
  }
  readonly property real batteryFraction: {
    if (device && device.isPresent) return BModel.batteryFraction(device)
    var pct = parseInt(String(batteryInfo.percentage || "").replace("%", ""), 10)
    return isFinite(pct) ? Math.max(0, Math.min(1, pct / 100)) : 0
  }
  readonly property bool batteryFull: fullyCharged || (!discharging && batteryFraction >= 1)
  readonly property bool batteryFlowIdle: batteryFull || chargeThresholdActive
  readonly property bool charging: {
    if (device && device.isPresent) return !discharging && !batteryFlowIdle
    return String(batteryInfo.state || "").toLowerCase() === "charging"
  }
  readonly property bool rotatingPhrases: activePhrases.length > 0
  readonly property var activePhrases: {
    if (fullyCharged) return []
    if (charging) return chargingPhrases
    if (discharging) return onBatteryPhrases
    return []
  }
  readonly property string modeText: {
    if (fullyCharged) return "Fully charged"
    if (chargeThresholdActive) return "Threshold"
    if (discharging) return "On battery"
    if (charging) return "Charging"
    return BModel.modeLabel(device, discharging, upowerStates())
  }
  readonly property string heroStatusText: {
    if (rotatingPhrases) return activePhrases[phraseIndex % activePhrases.length]
    return modeText
  }
  readonly property string statusLabel: chargeThresholdActive ? "Battery state"
    : (discharging ? "Discharging" : (batteryFull ? "Battery state" : "Charging"))
  readonly property string statusValue: chargeThresholdActive ? "Holding"
    : (batteryFull ? "-" : (batteryInfo.rate || ""))
  readonly property string timeLabel: chargeThresholdActive ? "Charge limit"
    : (discharging ? "Time left" : "Time to full")
  readonly property string timeValue: chargeThresholdActive
    ? limitValue
    : (batteryFlowIdle ? "-" : (batteryInfo.time || "—"))
  readonly property string limitValue: {
    if (String(batteryInfo.limit_supported || "") !== "1") return "—"
    var end = String(batteryInfo.limit_end || "")
    var state = String(batteryInfo.limit_state || "").toLowerCase()
    var mode = String(batteryInfo.limit_mode || "")
    var text = end !== "" ? end + "%" : "—"
    if (mode !== "") text += " · " + mode.toUpperCase()
    if (state !== "") text += " · " + state.toUpperCase()
    return text
  }

  implicitWidth: 688
  implicitHeight: columnsRow.implicitHeight + 16 + insightsSection.implicitHeight

  onActiveChanged: {
    if (active) {
      root.resetPowerSamples()
      root.refresh()
      root.reloadInsights()
      refreshTimer.restart()
      phraseTimer.restart()
      powerTimer.restart()
    } else {
      refreshTimer.stop()
      phraseTimer.stop()
      powerTimer.stop()
      root.samples = []
      root.healthRows = []
      root.report = null
      root.health = null
    }
  }
  Component.onCompleted: {
    if (active) {
      root.resetPowerSamples()
      refresh()
      root.reloadInsights()
      refreshTimer.restart()
      phraseTimer.restart()
      powerTimer.restart()
    }
  }

  function reloadInsights() {
    samplesFile.reload()
    healthFile.reload()
    if (!insightsInfoProc.running) insightsInfoProc.running = true
  }

  function rebuildInsights() {
    var now = Math.floor(Date.now() / 1000)
    root.report = IModel.buildReport(root.samples, root.range, now)
    root.health = IModel.healthReport(root.insightsInfo, root.healthRows, now)
  }

  function setRange(value) {
    if (!IModel.RANGES[value] || value === root.range) return
    root.range = value
    root.rebuildInsights()
  }

  function maxPowerSample() {
    var peak = 0
    for (var i = 0; i < powerSamples.length; i++) {
      if (powerSamples[i].v > peak) peak = powerSamples[i].v
    }
    return peak
  }

  function resetPowerSamples() {
    powerSamples = []
    powerNowMs = Date.now()
    powerTimer.restart()
  }

  function refresh() {
    if (!batteryProc.running) batteryProc.running = true
    if (!profilesProc.running) profilesProc.running = true
  }

  function refreshPower() {
    if (root.active && !powerProc.running) powerProc.running = true
  }

  function updatePowerSys(raw) {
    if (!root.active) return
    var parsed = BModel.parsePowerSupplySys(raw)
    if (!parsed) return
    root.batterySys = parsed
    if (parsed.powerW >= 0) {
      var now = Date.now()
      var list = root.powerSamples.slice()
      list.push({ t: now, v: Math.max(0, parsed.powerW) })
      while (list.length > root.powerCapacity) list.shift()
      root.powerSamples = list
      root.powerNowMs = now
    }
  }

  function updateBattery(raw) {
    var parsed = BModel.parseKeyValue(raw)
    if (Object.keys(parsed).length === 0) return
    batteryInfo = parsed
    lastError = ""
  }

  function updateProfiles(raw) {
    var parsed = BModel.parseProfiles(raw, 0)
    if (parsed.profiles.length === 0) return
    profiles = parsed.profiles
    activeProfile = parsed.activeProfile
  }

  function setProfile(profile) {
    if (!profile || actionProc.running) return
    actionBusy = true
    lastError = ""
    actionProc.command = ["omarchy-powerprofiles-set", root.discharging ? "battery" : "ac", String(profile)]
    actionProc.running = true
  }

  Timer {
    id: refreshTimer
    interval: 5000
    repeat: true
    running: false
    onTriggered: root.refresh()
  }

  Timer {
    id: phraseTimer
    interval: 2800
    repeat: true
    running: false
    onTriggered: root.phraseIndex = (root.phraseIndex + 1) % 1000
  }

  Timer {
    id: powerTimer
    interval: root.powerIntervalMs
    repeat: true
    running: false
    triggeredOnStart: true
    onTriggered: root.refreshPower()
  }

  Timer {
    id: powerTick
    interval: 250
    repeat: true
    running: root.active
    onTriggered: root.powerNowMs = Date.now()
  }

  Process {
    id: batteryProc
    command: ["omarchy-battery-status", "--shell"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.updateBattery(text)
    }
    stderr: StdioCollector { waitForEnd: true }
  }

  Process {
    id: powerProc
    command: ["sh", "-c",
      "for d in /sys/class/power_supply/BAT*; do " +
      "[ -r \"$d/uevent\" ] || continue; cat \"$d/uevent\"; break; done"
    ]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.updatePowerSys(text)
    }
    stderr: StdioCollector { waitForEnd: true }
  }

  Process {
    id: profilesProc
    command: ["omarchy-powerprofiles-list", "--active-state"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.updateProfiles(text)
    }
    stderr: StdioCollector { waitForEnd: true }
  }

  FileView {
    id: samplesFile
    path: root.active ? root.stateDir + "/samples.csv" : ""
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
    onLoaded: {
      root.samples = IModel.parseSamples(text())
      root.rebuildInsights()
    }
    onLoadFailed: {
      root.samples = []
      root.rebuildInsights()
    }
  }

  FileView {
    id: healthFile
    path: root.active ? root.stateDir + "/health.csv" : ""
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
    onLoaded: {
      root.healthRows = IModel.parseHealth(text())
      root.rebuildInsights()
    }
    onLoadFailed: {
      root.healthRows = []
      root.rebuildInsights()
    }
  }

  Process {
    id: insightsInfoProc
    command: ["bash", root.insightsHelper, "info"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.insightsInfo = IModel.parseInfo(text)
        root.rebuildInsights()
      }
    }
    stderr: StdioCollector { waitForEnd: true }
  }

  Timer {
    interval: 60000
    repeat: true
    running: root.active
    onTriggered: root.rebuildInsights()
  }

  Process {
    id: actionProc
    stdout: StdioCollector { waitForEnd: true }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var msg = String(text || "").trim().split("\n").pop()
        if (msg.length > 0) root.lastError = msg
      }
    }
    onExited: function(code) {
      root.actionBusy = false
      if (code !== 0 && root.lastError === "") root.lastError = "could not set power profile"
      root.refresh()
    }
  }

  component InfoPair: Item {
    property string label: ""
    property string value: ""
    width: parent ? parent.width : 0
    height: Math.max(lbl.implicitHeight, val.implicitHeight)
    Text {
      id: lbl
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: parent.label
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.letterSpacing: 0.3
    }
    Text {
      id: val
      anchors.right: parent.right
      anchors.left: lbl.right
      anchors.leftMargin: 8
      anchors.verticalCenter: parent.verticalCenter
      horizontalAlignment: Text.AlignRight
      elide: Text.ElideRight
      textFormat: Text.PlainText
      text: parent.value
      color: root.fg
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }
  }

  component ProfileButton: Item {
    id: pillWrap
    property string profileName: ""
    property string glyph: ""
    readonly property bool selected: root.activeProfile === profileName
    property bool hovered: false
    width: (parent.width - parent.spacing * 2) / 3
    height: 48

    // Soft blurred accent halo behind the active profile pill.
    Item {
      anchors.centerIn: pill
      width: pill.width + 30
      height: pill.height + 24
      visible: pillWrap.selected
      opacity: pillWrap.selected ? 1 : 0
      layer.enabled: visible
      layer.smooth: true
      layer.effect: MultiEffect {
        blurEnabled: true
        blur: 0.85
        blurMax: 32
      }
      Rectangle {
        anchors.fill: parent
        anchors.margins: 8
        radius: height / 2
        color: Util.alpha(root.accent, 0.36)
      }
      Behavior on opacity { NumberAnimation { duration: Style.duration(200) } }
    }

    Rectangle {
      id: pill
      anchors.fill: parent
      radius: 12
      color: pillWrap.selected
        ? Util.alpha(root.accent, 0.22)
        : (pillWrap.hovered ? Util.alpha(root.fg, 0.10) : Util.alpha(root.fg, 0.045))
      border.width: 1
      border.color: pillWrap.selected
        ? Util.alpha(root.accent, 0.65)
        : Util.alpha(root.fg, 0.10)

      Behavior on color { ColorAnimation { duration: Style.duration(140) } }

      Column {
        anchors.centerIn: parent
        spacing: 1
        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: pillWrap.glyph
          color: pillWrap.selected ? root.accent : root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.title
        }
        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: pillWrap.profileName.charAt(0).toUpperCase() + pillWrap.profileName.slice(1)
          color: pillWrap.selected ? root.fg : root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: pillWrap.selected
        }
      }

      MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        enabled: !root.actionBusy
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onEntered: pillWrap.hovered = true
        onExited: pillWrap.hovered = false
        onClicked: root.setProfile(pillWrap.profileName)
      }
    }
  }

  Row {
    id: columnsRow
    width: parent.width
    spacing: 16

    // Left: charge state and live power draw
    Column {
      id: leftColumn
      width: 344
      spacing: 12

    // Hero
    Item {
      width: parent.width
      height: 74

      Text {
        id: heroIcon
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: BModel.batteryIcon(root.device, root.discharging, root.upowerStates())
        color: root.charging ? root.chargeColor : root.fg
        font.family: root.fontFamily
        font.pixelSize: Style.font.displayLarge
        Behavior on color { ColorAnimation { duration: Style.duration(200) } }
      }

      Column {
        anchors.left: heroIcon.right
        anchors.leftMargin: 12
        anchors.right: heroPercent.left
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2
        Text {
          textFormat: Text.PlainText
          text: "BATTERY"
          color: root.fg
          font.family: root.fontFamily
          font.pixelSize: Style.font.title
          font.bold: true
          font.letterSpacing: 0.5
        }
        Text {
          textFormat: Text.PlainText
          text: root.heroStatusText.toUpperCase()
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: 1.1
          elide: Text.ElideRight
          width: parent.width
        }
      }

      Text {
        id: heroPercent
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.batteryInfo.percentage || (root.device && root.device.isPresent ? Math.round(root.batteryFraction * 100) + "%" : "—")
        color: root.fg
        font.family: root.fontFamily
        font.pixelSize: Style.font.displayLarge
        font.bold: true
      }
    }

    // Charge bar
    Item {
      width: parent.width
      height: 8

      Rectangle {
        id: barTrack
        anchors.fill: parent
        radius: height / 2
        color: Util.alpha(root.fg, 0.12)
      }

      Rectangle {
        id: barFill
        anchors.left: barTrack.left
        anchors.verticalCenter: barTrack.verticalCenter
        height: barTrack.height
        radius: barTrack.radius
        color: root.charging ? root.chargeColor : root.fg
        width: Math.max(barTrack.height, barTrack.width * root.batteryFraction)
        Behavior on width { NumberAnimation { duration: Style.duration(320); easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: Style.duration(220) } }

        SequentialAnimation on opacity {
          running: root.charging && !root.fullyCharged && root.active
          loops: Animation.Infinite
          alwaysRunToEnd: true
          NumberAnimation { from: 1.0; to: 0.55; duration: 950; easing.type: Easing.InOutSine }
          NumberAnimation { from: 0.55; to: 1.0; duration: 950; easing.type: Easing.InOutSine }
        }
      }
    }

    // Live power draw trace + electrical details
    Rectangle {
      visible: root.batterySys.powerW >= 0
      width: parent.width
      height: powerInner.implicitHeight + 20
      radius: 12
      color: Util.alpha(root.fg, 0.035)
      border.width: 1
      border.color: Util.alpha(root.fg, 0.08)

      Column {
        id: powerInner
        x: 10
        y: 10
        width: parent.width - 20
        spacing: 5

        Item {
          width: parent.width
          height: 18

          Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "POWER DRAW"
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 1.0
          }
          Text {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.batterySys.powerW >= 0 ? root.batterySys.powerW.toFixed(1) + " W" : "—"
            color: root.charging ? root.accent : root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }
        }

        CpuSparkline {
          width: parent.width
          height: 64
          samples: root.powerSamples
          intervalMs: root.powerIntervalMs
          slotCount: root.powerSlotCount
          capacity: root.powerCapacity
          headValue: -1
          nowMs: root.powerNowMs
          axisMax: root.powerAxisMax
          traceColor: root.charging ? root.accent : root.fg
          guideColor: root.muted
          showGuides: false
          showStems: true
          lineWidth: 1.5
          dotRadius: 2.0
          haloRadius: 4.5
        }

        Item {
          width: parent.width
          height: 13

          Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: {
              var parts = []
              if (root.batterySys.voltageV > 0) parts.push(root.batterySys.voltageV.toFixed(2) + " V")
              if (root.batterySys.currentA >= 0) parts.push(root.batterySys.currentA.toFixed(2) + " A")
              return parts.join(" · ")
            }
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
          Text {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.batterySys.energyNowWh >= 0 && root.batterySys.energyFullWh >= 0
              ? root.batterySys.energyNowWh.toFixed(1) + " / "
                + root.batterySys.energyFullWh.toFixed(1) + " Wh"
              : ""
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }
      }
    }

    Text {
      visible: root.lastError !== ""
      width: parent.width
      textFormat: Text.PlainText
      text: root.lastError
      color: root.urgent
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
    }
    }

    // Right: battery details and power profiles
    Column {
      id: rightColumn
      width: parent.width - leftColumn.width - columnsRow.spacing
      spacing: 12

    // Battery details
    Column {
      visible: Object.keys(root.batteryInfo).length > 0
      width: parent.width
      spacing: 6

      Text {
        textFormat: Text.PlainText
        text: "BATTERY DETAILS"
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 1.1
      }

      InfoPair { label: "Battery size"; value: root.batteryInfo.size || "—" }
      InfoPair { label: "Charge cycles"; value: root.batteryInfo.cycles || "—" }
      InfoPair { label: "Health"; value: root.batteryInfo.health || "—" }
      InfoPair { label: "Chemistry"; value: root.batterySys.technology || "—" }
      InfoPair { label: root.timeLabel; value: root.timeValue }
      InfoPair { label: root.statusLabel; value: root.statusValue }
      InfoPair { label: "Charge limit"; value: root.limitValue }
      InfoPair { label: "Model"; value: root.batteryModelLabel }
    }

    Rectangle {
      width: parent.width
      height: 1
      color: Util.alpha(root.fg, 0.10)
    }

    // Power profile picker
    Column {
      width: parent.width
      spacing: 8

      Text {
        textFormat: Text.PlainText
        text: "POWER PROFILE"
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 1.1
      }

      Row {
        width: parent.width
        spacing: 6
        Repeater {
          model: root.profiles.length > 0 ? root.profiles : ["power-saver", "balanced", "performance"]
          delegate: ProfileButton {
            required property var modelData
            profileName: String(modelData)
            glyph: BModel.profileIcon(String(modelData))
          }
        }
      }
    }
    }
  }

  // Battery history / health insights from the nik.power battery-insights logs.
  Column {
    id: insightsSection
    y: columnsRow.height + 16
    width: parent.width
    spacing: 10

    Rectangle {
      width: parent.width
      height: 1
      color: Util.alpha(root.fg, 0.10)
    }

    RowLayout {
      width: parent.width
      spacing: 6
      Text {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignVCenter
        textFormat: Text.PlainText
        text: "BATTERY HISTORY"
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 1.1
      }
      Repeater {
        model: root.rangeOptions
        delegate: Rectangle {
          id: rangeChip
          required property var modelData
          readonly property bool selected: root.range === modelData.value
          Layout.preferredWidth: 42
          Layout.preferredHeight: 22
          radius: 6
          color: selected
            ? Util.alpha(root.accent, 0.24)
            : (rangeChipMouse.containsMouse
              ? Util.alpha(root.fg, 0.10) : Util.alpha(root.fg, 0.045))
          border.width: 1
          border.color: selected
            ? Util.alpha(root.accent, 0.55) : Util.alpha(root.fg, 0.10)
          Behavior on color { ColorAnimation { duration: 120 } }

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: rangeChip.modelData.label
            color: rangeChip.selected ? root.accent : root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: rangeChip.selected
            font.letterSpacing: 0.5
          }
          MouseArea {
            id: rangeChipMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.setRange(rangeChip.modelData.value)
          }
        }
      }
    }

    RowLayout {
      width: parent.width
      spacing: 8
      Text {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignVCenter
        textFormat: Text.PlainText
        text: "BATTERY LEVEL"
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 1.0
      }
      Text {
        textFormat: Text.PlainText
        text: levelChart.readout
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideLeft
        Layout.maximumWidth: parent.width * 0.72
      }
    }
    Insights.LevelChart {
      id: levelChart
      width: parent.width
      height: 78
      report: root.report
      foreground: root.fg
      accent: root.chargeColor
      fontFamily: root.fontFamily
    }

    RowLayout {
      width: parent.width
      spacing: 8
      Text {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignVCenter
        textFormat: Text.PlainText
        text: root.report && root.report.unit === "hour" ? "USAGE PER HOUR" : "USAGE PER DAY"
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 1.0
      }
      Text {
        textFormat: Text.PlainText
        text: usageChart.readout
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideLeft
        Layout.maximumWidth: parent.width * 0.72
      }
    }
    Insights.UsageChart {
      id: usageChart
      width: parent.width
      height: 52
      report: root.report
      foreground: root.fg
      fontFamily: root.fontFamily
    }
    Text {
      visible: !!root.report && !root.report.hasData
      width: parent.width
      wrapMode: Text.WordWrap
      text: "No readings in this range yet. The log fills in once a minute."
      textFormat: Text.PlainText
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }

    Row {
      width: parent.width
      spacing: 16
      Column {
        width: (parent.width - parent.spacing) / 2
        spacing: 4
        InfoPair {
          label: "On battery"
          value: root.report ? IModel.formatDuration(root.report.totals.batterySec) : "—"
        }
        InfoPair {
          label: "Used"
          value: root.report
            ? Math.round(root.report.totals.awake + root.report.totals.sleep) + "% · "
              + (root.report.totals.awakeWh + root.report.totals.sleepWh).toFixed(1) + " Wh"
            : "—"
        }
        InfoPair {
          label: "Avg drain"
          value: root.report && root.report.drainW !== null
            ? root.report.drainW.toFixed(1) + " W · " + root.report.drainPctH.toFixed(1) + "%/h"
            : "—"
        }
      }
      Column {
        width: (parent.width - parent.spacing) / 2
        spacing: 4
        InfoPair {
          label: "Full charge lasts"
          value: root.report && root.report.runtimeH !== null
            ? "~" + IModel.formatHours(root.report.runtimeH) : "—"
        }
        InfoPair {
          label: "Sleep drain"
          value: root.report && root.report.sleepPctH !== null
            ? root.report.sleepPctH.toFixed(2) + "%/h" : "—"
        }
        InfoPair {
          label: "Last charged"
          value: {
            var c = root.report ? root.report.lastCharge : null
            if (!c) return "—"
            if (c.charging) return "Charging now"
            return Math.round(c.p) + "% · " + IModel.formatWhen(c.t, root.report.now)
          }
        }
      }
    }

    Rectangle {
      width: parent.width
      height: 1
      color: Util.alpha(root.fg, 0.10)
    }

    RowLayout {
      width: parent.width
      spacing: 8
      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: "BATTERY HEALTH"
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 1.1
      }
      Text {
        textFormat: Text.PlainText
        text: root.health ? root.health.condition : ""
        color: root.health && root.health.capacity < IModel.HEALTH_SERVICE_THRESHOLD
          ? root.urgent : root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }
    }

    Item {
      visible: !!root.health
      width: parent.width
      height: 30
      Text {
        id: capacityValue
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.health ? IModel.formatPercent(root.health.capacity, 1) : ""
        color: root.health && root.health.capacity < IModel.HEALTH_SERVICE_THRESHOLD
          ? root.urgent : root.fg
        font.family: root.fontFamily
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }
      Column {
        anchors.left: capacityValue.right
        anchors.leftMargin: 10
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 1
        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: "Maximum capacity"
          color: root.fg
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }
        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: root.health
            ? root.health.fullWh.toFixed(1) + " of " + root.health.designWh.toFixed(1)
              + " Wh design · " + IModel.formatPercent(root.health.loss, 1) + " lost"
            : ""
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }
    }

    Insights.HealthChart {
      visible: !!root.health
      width: parent.width
      height: 62
      health: root.health
      nowSec: root.report ? root.report.now : Date.now() / 1000
      foreground: root.fg
      accent: root.accent
      warning: root.urgent
      fontFamily: root.fontFamily
    }

    Row {
      visible: !!root.health
      width: parent.width
      spacing: 16
      Column {
        width: (parent.width - parent.spacing) / 2
        spacing: 4
        InfoPair {
          label: "Cycle count"
          value: root.health && root.health.cycles > 0 ? String(root.health.cycles) : "—"
        }
        InfoPair {
          label: "Battery age"
          value: root.health ? IModel.formatYears(root.health.ageYears) : "—"
        }
        InfoPair {
          label: "Loss per 100 cycles"
          value: root.health ? IModel.formatPercent(root.health.per100Cycles, 1) : "—"
        }
      }
      Column {
        width: (parent.width - parent.spacing) / 2
        spacing: 4
        InfoPair {
          label: "Loss per year"
          value: root.health ? IModel.formatPercent(root.health.perYear, 1) : "—"
        }
        InfoPair {
          label: "Measured trend"
          value: {
            var h = root.health
            if (!h) return "—"
            if (h.trend) return "−" + h.trend.perYear.toFixed(1) + "%/yr"
            return "tracking " + Math.min(h.trackedDays, IModel.TREND_MIN_DAYS)
              + "/" + IModel.TREND_MIN_DAYS + " d"
          }
        }
        InfoPair {
          label: "Reaches 80%"
          value: {
            var h = root.health
            if (!h) return "—"
            if (h.capacity < IModel.HEALTH_SERVICE_THRESHOLD) return "already below"
            return h.yearsTo80 !== null ? "in ~" + IModel.formatYears(h.yearsTo80) : "—"
          }
        }
      }
    }
  }
}
