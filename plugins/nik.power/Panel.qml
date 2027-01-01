import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.Commons
import qs.Ui
// PowerModel.js is the built-in power model (battery icon, profile picker,
// charge-threshold logic). Model.js is the Battery Insights model that the
// chart components import by that name; the panel uses both.
import "PowerModel.js" as PowerModel
import "Model.js" as Model

Panel {
  id: root
  moduleName: "nik.power"
  ipcTarget: "nik.power"
  // manageIpc: false so this panel can own the single IpcHandler the target
  // permits — needed for the togglePercentage method below.
  manageIpc: false
  property var batteryInfo: ({})
  property var systemInfo: ({})
  property var profiles: []
  property string activeProfile: ""
  property int profileIndex: 0
  property bool cursorActive: false
  readonly property bool showPercentage: setting("showPercentage", false) === true
  // With the percentage shown the button paints a text block wider than an
  // icon, so the open-panel mark takes the painted width instead of the
  // icon-sized fraction of the slot the fallback assumes.
  readonly property real openPanelIndicatorWidth: showPercentage && batteryPresent && !button.vertical ? button.glyphPaintedWidth : 0
  readonly property bool batteryPresent: {
    var device = UPower.displayDevice
    return !!(device && device.isPresent)
  }
  // Desktops have no system battery (UPower's display device is absent), but
  // the Power chip should still have a visible icon in the bar. Use the AC
  // plug glyph the battery widgets use for a battery-less machine.
  readonly property string noBatteryIcon: "󰚥"

  // ---------- Battery Insights state (forked from aabulkhairov.battery-insights)
  // The logger Service.qml appends a reading a minute to samples.csv and a
  // row a day to health.csv; these feed the history/health charts below.
  readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/battery-insights"
  readonly property string helper: decodeURIComponent(Qt.resolvedUrl("bin/battery-insights").toString().replace(/^file:\/\//, ""))
  readonly property var rangeOptions: [
    { value: "24h", label: "24 hours" },
    { value: "7d", label: "7 days" },
    { value: "30d", label: "30 days" }
  ]
  property string range: "24h"
  property var samples: []
  property var healthRows: []
  property var info: ({})
  property var report: null
  property var health: null
  // Charging draws in the theme's green, as macOS draws it, falling back to
  // the accent for themes without one.
  property color chargeColor: Color.accent

  function upowerStates() {
    return {
      Charging: UPowerDeviceState.Charging,
      Discharging: UPowerDeviceState.Discharging,
      FullyCharged: UPowerDeviceState.FullyCharged,
      PendingCharge: UPowerDeviceState.PendingCharge
    }
  }

  function selectProfileByDelta(delta) {
    profileIndex = PowerModel.selectProfileIndex(profileIndex, delta, profiles)
  }

  function activateSelectedProfile() {
    if (profileIndex < 0 || profileIndex >= profiles.length) return
    setProfile(profiles[profileIndex])
  }

  function batteryIcon() {
    var device = UPower.displayDevice
    if (!device || !device.isPresent) return root.noBatteryIcon
    return PowerModel.batteryIcon(device, root.discharging, upowerStates())
  }

  function modeLabel() {
    var device = UPower.displayDevice
    return PowerModel.modeLabel(device, root.discharging, upowerStates())
  }

  function profileIcon(name) {
    return PowerModel.profileIcon(name)
  }

  readonly property bool fullyCharged: {
    var device = UPower.displayDevice
    return device && device.isPresent && device.state === UPowerDeviceState.FullyCharged && !root.chargeThresholdActive
  }
  readonly property bool discharging: {
    var device = UPower.displayDevice
    return !!(device && device.isPresent && UPower.onBattery)
  }
  readonly property bool chargeThresholdActive: {
    var device = UPower.displayDevice
    return PowerModel.chargeThresholdActive(device, root.discharging, upowerStates())
  }
  readonly property bool batteryFull: fullyCharged || (!root.discharging && batteryFraction >= 1)
  readonly property bool batteryFlowIdle: batteryFull || chargeThresholdActive

  // 0..1 charge level, used by the visual progress bar.
  readonly property real batteryFraction: {
    var d = UPower.displayDevice
    return PowerModel.batteryFraction(d)
  }

  readonly property bool charging: {
    var d = UPower.displayDevice
    return d && d.isPresent && !UPower.onBattery && !root.batteryFlowIdle
  }

  readonly property color batteryFillColor: {
    return root.bar ? root.bar.foreground : Color.foreground
  }

  // Cute agent-flavored phrases shown in the hero status line, rotated on a
  // timer so the panel feels alive when current is flowing (either direction).
  readonly property var chargingPhrases: [
    "Pumping power",
    "Injecting electrons",
    "Pouring juice",
    "Amassing watts",
    "Hoarding joules",
    "Sucking volts",
    "Topping reserves",
    "Soaking amps",
    "Inhaling kilowatts"
  ]
  readonly property var onBatteryPhrases: [
    "Slurping power",
    "Spending joules",
    "Draining watts",
    "Burning electrons",
    "Sipping juice",
    "Spending coulombs",
    "Bleeding amps",
    "Guzzling volts",
    "Munching reserves"
  ]
  property int phraseIndex: 0

  // Whichever list is "active" given the current power state.
  readonly property var activePhrases: {
    if (fullyCharged) return []
    if (charging) return chargingPhrases
    if (discharging) return onBatteryPhrases
    return []
  }
  readonly property bool rotatingPhrases: activePhrases.length > 0

  readonly property string heroStatusText: {
    if (fullyCharged) return "Fully charged"
    if (rotatingPhrases) return activePhrases[phraseIndex % activePhrases.length]
    return modeLabel()
  }

  // Power side of the panel: battery, profiles and system stats. Left exactly
  // as the built-in's refresh() so the hero, stats and profile picker keep
  // working; the insights side has its own reload below.
  function refresh() {
    if (!batteryPresent) return

    if (!batteryProc.running) batteryProc.running = true
    if (!profilesProc.running) profilesProc.running = true
    if (!systemProc.running) systemProc.running = true
  }

  // ---------- Battery Insights plumbing (from aabulkhairov.battery-insights)
  // The service owns sampling; this side only reads the log files, so a manual
  // reload is enough. Kept out of refresh() on purpose: the built-in 5 s power
  // poll would otherwise reparse a month of CSV five times faster than needed.
  function service() {
    return bar && bar.shell && typeof bar.shell.serviceFor === "function" ? bar.shell.serviceFor(moduleName) : null
  }

  function reloadInsights() {
    samplesFile.reload()
    healthFile.reload()
    if (!infoProc.running) infoProc.running = true
  }

  function rebuild() {
    var now = Math.floor(Date.now() / 1000)
    report = Model.buildReport(samples, range, now)
    health = Model.healthReport(info, healthRows, now)
  }

  function setRange(value) {
    if (value === range) return
    range = value
    rebuild()
  }

  function stepRange(delta) {
    var i = 0
    for (var k = 0; k < rangeOptions.length; k++) if (rangeOptions[k].value === range) i = k
    setRange(rangeOptions[(i + delta + rangeOptions.length) % rangeOptions.length].value)
  }

  function updateKeyValue(raw, targetName) {
    var next = PowerModel.parseKeyValue(raw)
    // Keep last known good data if a refresh briefly returns nothing — happens
    // around AC plug/unplug events. Avoids the section collapsing mid-transition.
    if (Object.keys(next).length === 0) return
    if (targetName === "battery") batteryInfo = next
    else systemInfo = next
  }

  function updateProfiles(raw) {
    var parsed = PowerModel.parseProfiles(raw, profileIndex)
    // Same guard as battery: preserve the last known profile list across
    // transient empty payloads so the buttons don't blink out.
    if (parsed.profiles.length === 0) return
    profiles = parsed.profiles
    activeProfile = parsed.activeProfile
    profileIndex = parsed.profileIndex
    if (opened && !cursorActive) {
      var idx = profiles.indexOf(activeProfile)
      if (idx >= 0) profileIndex = idx
    }
  }

  function setProfile(profile) {
    if (!profile || actionProc.running) return
    actionProc.command = ["omarchy-powerprofiles-set", root.discharging ? "battery" : "ac", profile]
    actionProc.running = true
  }

  function togglePercentage() {
    root.settings = Object.assign({}, root.settings, { showPercentage: !root.showPercentage })
    if (root.bar && root.bar.shell) root.bar.shell.updateEntryInline(root.moduleName, root.settings)
  }

  IpcHandler {
    target: "nik.power"

    function open() { root.open() }
    function close() { root.close() }
    function show() { root.open() }
    function hide() { root.close() }
    function toggle() { root.toggle() }
    function togglePercentage() { root.togglePercentage() }
    // Added from Battery Insights: omarchy-shell nik.power range 7d. The
    // explicit `value: string` matters: an untyped argument crosses IPC as a
    // QVariant, which IpcHandler refuses to parse. The reference writes
    // `: void` here too, but qmllint exits 255 (no output) on that return
    // annotation inside IpcHandler, so it is left off — the argument type is
    // what the IPC checker needs.
    function range(value: string) {
      if (Model.RANGES[value]) root.setRange(value)
      root.open()
    }
  }

  onOpenedChanged: {
    if (opened) {
      if (!batteryPresent) {
        close()
        return
      }

      refresh()
      reloadInsights()
      var idx = profiles.indexOf(activeProfile)
      profileIndex = idx >= 0 ? idx : 0
      cursorActive = false
    } else {
      // A month of minute readings is a few MB once parsed; only hold it
      // while the panel is up.
      samples = []
      healthRows = []
    }
  }

  onBatteryPresentChanged: if (!batteryPresent) close()

  visible: true
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Process {
    id: batteryProc
    command: ["omarchy-battery-status", "--shell"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.updateKeyValue(text, "battery") }
  }

  Process {
    id: profilesProc
    command: ["omarchy-powerprofiles-list", "--active-state"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.updateProfiles(text) }
  }

  Process {
    id: systemProc
    command: ["omarchy-system-stats"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.updateKeyValue(text, "system") }
  }

  Process {
    id: actionProc
    onExited: root.refresh()
  }

  Timer { interval: 5000; running: root.opened; repeat: true; onTriggered: root.refresh() }

  // ---------- Battery Insights data sources (only read while open) ----------
  // samples.csv is the per-minute log, health.csv one row a day; both are
  // watched so a sample appended by Service.qml repaints the charts live.
  FileView {
    id: samplesFile
    path: root.opened ? root.stateDir + "/samples.csv" : ""
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
    onLoaded: { root.samples = Model.parseSamples(text()); root.rebuild() }
    onLoadFailed: { root.samples = []; root.rebuild() }
  }

  FileView {
    id: healthFile
    path: root.opened ? root.stateDir + "/health.csv" : ""
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
    onLoaded: { root.healthRows = Model.parseHealth(text()); root.rebuild() }
    onLoadFailed: { root.healthRows = []; root.rebuild() }
  }

  // Theme green for charging, falling back to the accent.
  FileView {
    id: colorsFile
    path: Color.currentThemePath + "/colors.toml"
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
    onLoaded: {
      var m = /^\s*(?:green|color2)\s*=\s*"(#[0-9a-fA-F]{6,8})"/m.exec(text())
      root.chargeColor = m ? m[1] : Color.accent
    }
  }

  Process {
    id: infoProc
    command: ["bash", root.helper, "info"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: { root.info = Model.parseInfo(text); root.rebuild() }
    }
  }

  // Keep "now" moving while the panel stays open, so "Today"/drain windows
  // stay honest without re-reading the logs.
  Timer {
    interval: 60000
    running: root.opened
    repeat: true
    onTriggered: root.rebuild()
  }

  // Rotate the status phrase while the panel is open and we're in a
  // rotating state (charging or on battery). The text swap is wrapped in a
  // fade so the changeover reads as one organism rather than a hard cut.
  Timer {
    id: phraseTimer
    interval: 2800
    running: root.opened && root.rotatingPhrases
    repeat: true
    triggeredOnStart: false
    onTriggered: phraseSwap.restart()
  }

  SequentialAnimation {
    id: phraseSwap
    PropertyAnimation {
      target: heroStatus; property: "opacity"
      to: 0.0; duration: 180; easing.type: Easing.OutQuad
    }
    ScriptAction {
      script: {
        var n = root.activePhrases.length
        if (n > 0) root.phraseIndex = (root.phraseIndex + 1) % n
      }
    }
    PropertyAnimation {
      target: heroStatus; property: "opacity"
      to: 1.0; duration: 260; easing.type: Easing.InQuad
    }
  }

  // If we leave a rotating state mid-swap, halt the animation and snap back
  // to full opacity so "FULLY CHARGED" is legible immediately rather than
  // appearing dimmed.
  Connections {
    target: root
    function onRotatingPhrasesChanged() {
      if (!root.rotatingPhrases) {
        phraseSwap.stop()
        heroStatus.opacity = 1.0
      }
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.showPercentage && root.batteryPresent && !vertical
      ? Math.round(root.batteryFraction * 100) + "% " + root.batteryIcon()
      : root.batteryIcon()
    slotSize: Style.bar.iconSlot * (root.showPercentage && root.batteryPresent && !vertical ? 2 : 1)
    tooltipText: ""
    onPressed: function(b) {
      if (!root.batteryPresent) return
      if (b === Qt.RightButton) root.togglePercentage()
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened && root.batteryPresent
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(460))
    contentHeight: panel.fittedContentHeight(column.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      // Built-in power-profile cursor: unchanged. h/l/j/k and the arrow keys
      // still drive the profile picker exactly as the stock panel did.
      onMoveRequested: function(dx, dy) {
        if (!root.cursorActive) { root.cursorActive = true; return }
        if (dx !== 0) root.selectProfileByDelta(dx)
        else if (dy !== 0) root.selectProfileByDelta(dy)
      }
      onActivateRequested: if (root.cursorActive) root.activateSelectedProfile()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      // Range switching rides the keys the profile cursor does not use: the
      // digits, as in the Battery Insights reference. (The reference also
      // bound h/l to range and j/k to scroll, but PanelKeyCatcher hands those
      // to the profile picker here, so they are deliberately left alone.)
      onTextKey: function(t) {
        if (t === "1") root.setRange("24h")
        else if (t === "2") root.setRange("7d")
        else if (t === "3") root.setRange("30d")
        else if (t === "r") { root.refresh(); root.reloadInsights() }
      }

      // The added charts can make the panel taller than the card; a Flickable
      // lets the wheel/trackpad reach them. The keyboard still drives the
      // profile cursor (PanelKeyCatcher grabs keys with Keys.BeforeItem).
      Flickable {
        id: scroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

      Column {
        id: column
        width: scroll.width
        spacing: Style.space(14)

        // ---------- Hero: battery icon · title/status · percentage ----------
        Item {
          width: parent.width
          implicitHeight: Math.max(heroIcon.implicitHeight, heroLabels.implicitHeight, heroPercent.implicitHeight)

          Text {
            id: heroIcon
            textFormat: Text.PlainText
            text: root.batteryIcon()
            color: root.bar.foreground
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.display
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter

            Behavior on color { ColorAnimation { duration: 200 } }
          }

          Column {
            id: heroLabels
            anchors.left: heroIcon.right
            anchors.leftMargin: Style.space(14)
            anchors.right: heroPercent.left
            anchors.rightMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)

            Text {
              text: "Battery"
              color: root.bar.foreground
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.title
              font.bold: true
              elide: Text.ElideRight
              width: parent.width
            }

            Text {
              id: heroStatus
              textFormat: Text.PlainText
              text: root.heroStatusText.toUpperCase()
              color: Qt.darker(root.bar.foreground, 1.4)
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              font.letterSpacing: 1.2
              elide: Text.ElideRight
              width: parent.width
            }
          }

          Text {
            id: heroPercent
            textFormat: Text.PlainText
            text: root.batteryInfo.percentage || "—"
            color: root.bar.foreground
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.displayLarge
            font.bold: true
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter

            Behavior on color { ColorAnimation { duration: 200 } }
          }
        }

        // ---------- Battery progress bar ----------
        Item {
          width: parent.width
          implicitHeight: Style.space(8)

          Rectangle {
            id: barTrack
            anchors.fill: parent
            radius: height / 2
            color: Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.12)
          }

          Rectangle {
            id: barFill
            anchors.left: barTrack.left
            anchors.verticalCenter: barTrack.verticalCenter
            height: barTrack.height
            radius: barTrack.radius
            color: root.batteryFillColor
            width: Math.max(barTrack.height, barTrack.width * root.batteryFraction)

            Behavior on width { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: 220 } }

            // Subtle pulse while charging — visible signal that energy is flowing in.
            SequentialAnimation on opacity {
              running: root.charging && !root.fullyCharged && root.opened
              loops: Animation.Infinite
              alwaysRunToEnd: true
              NumberAnimation { from: 1.0; to: 0.55; duration: 950; easing.type: Easing.InOutSine }
              NumberAnimation { from: 0.55; to: 1.0; duration: 950; easing.type: Easing.InOutSine }
            }
          }
        }

        // ---------- Stats ----------
        // Visibility is intentionally only gated by "we've ever loaded data" so
        // the section never collapses mid-transition. fullyCharged is *not* part
        // of the condition: UPower briefly reports FullyCharged on plug-in when
        // the battery sits above the charge-control start threshold, and we
        // refuse to flicker the whole panel for that ~1s window.
        Row {
          visible: root.batteryInfo.percentage !== undefined
          width: parent.width
          spacing: Style.space(20)

          Column {
            width: (parent.width - parent.spacing) / 2
            spacing: Style.spacing.labelGap
            InfoPair { label: "Battery size"; value: root.batteryInfo.size || "" }
            InfoPair { label: "Charge cycles"; value: root.batteryInfo.cycles || "—" }
          }

          Column {
            width: (parent.width - parent.spacing) / 2
            spacing: Style.spacing.labelGap
            InfoPair {
              label: root.chargeThresholdActive ? "Charge limit" : (root.discharging ? "Time left" : "Time to full")
              value: root.chargeThresholdActive ? (root.batteryInfo.threshold || "-") : (root.batteryFlowIdle ? "-" : (root.batteryInfo.time || "—"))
            }
            InfoPair {
              label: root.chargeThresholdActive ? "Battery state" : (root.discharging ? "Discharging" : "Charging")
              value: root.chargeThresholdActive ? "Holding" : (root.batteryFull ? "-" : (root.batteryInfo.rate || ""))
            }
          }
        }

        // ---------- Power profile picker ----------
        PanelSeparator {
          foreground: root.bar.foreground
        }

        Column {
          width: parent.width
          spacing: Style.space(10)

          PanelSectionHeader {
            text: "POWER PROFILE"
            foreground: root.bar.foreground
            fontFamily: root.bar.fontFamily
          }

          Row {
            id: profileRow
            width: parent.width
            spacing: Style.space(6)

            readonly property real cellWidth: root.profiles.length > 0
              ? (width - spacing * (root.profiles.length - 1)) / root.profiles.length
              : 0

            Repeater {
              model: root.profiles
              Button {
                required property var modelData
                required property int index
                width: profileRow.cellWidth
                iconText: root.profileIcon(String(modelData))
                iconSize: Style.font.title
                text: String(modelData).charAt(0).toUpperCase() + String(modelData).slice(1)
                fontSize: Style.font.bodySmall
                foreground: root.bar.foreground
                fontFamily: root.bar.fontFamily
                horizontalPadding: Style.spacing.controlPaddingX
                verticalPadding: Style.spacing.controlPaddingY + Style.space(2)
                bordered: true
                active: root.activeProfile === modelData
                hasCursor: root.cursorActive && root.profileIndex === index
                onClicked: root.setProfile(modelData)
                onHovered: function(h) {
                  if (h) {
                    root.cursorActive = true
                    root.profileIndex = index
                  }
                }
              }
            }
          }
        }

        // ---------- Battery history (added from Battery Insights) ----------
        // Range switcher plus the level, usage and health charts. Mouse-first
        // (the range chips are clickable); the digits above switch ranges too.
        PanelSeparator {
          foreground: root.bar.foreground
        }

        ButtonGroup {
          width: parent.width
          options: root.rangeOptions
          value: root.range
          focusable: false
          foreground: root.bar.foreground
          fontFamily: root.bar.fontFamily
          fontSize: Style.font.bodySmall
          onChanged: function(value) { root.setRange(value) }
        }

        // ---------- Battery level ----------
        SectionRow {
          title: "BATTERY LEVEL"
          detail: levelChart.readout
        }

        LevelChart {
          id: levelChart
          width: parent.width
          height: Style.space(112)
          report: root.report
          foreground: root.bar.foreground
          accent: root.chargeColor
          fontFamily: root.bar.fontFamily
        }

        // ---------- Usage ----------
        SectionRow {
          title: root.report && root.report.unit === "hour" ? "USAGE PER HOUR" : "USAGE PER DAY"
          detail: usageChart.readout
          legend: usageChart.readout === ""
        }

        UsageChart {
          id: usageChart
          width: parent.width
          height: Style.space(76)
          report: root.report
          foreground: root.bar.foreground
          fontFamily: root.bar.fontFamily
        }

        Text {
          visible: !!root.report && !root.report.hasData
          width: parent.width
          wrapMode: Text.WordWrap
          text: "No readings in this range yet. The log fills in once a minute while the widget is in your bar."
          textFormat: Text.PlainText
          color: root.bar.foreground
          opacity: 0.6
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.bodySmall
        }

        // ---------- Range stats ----------
        Grid {
          visible: !!root.report
          width: parent.width
          columns: 2
          columnSpacing: Style.space(20)
          rowSpacing: Style.spacing.labelGap
          readonly property real cellWidth: (width - columnSpacing) / 2

          Stat {
            width: parent.cellWidth
            label: "On battery"
            value: root.report ? Model.formatDuration(root.report.totals.batterySec) : "—"
          }
          Stat {
            width: parent.cellWidth
            label: "Used"
            value: root.report ? Math.round(root.report.totals.awake + root.report.totals.sleep) + "% · "
              + (root.report.totals.awakeWh + root.report.totals.sleepWh).toFixed(1) + " Wh" : "—"
          }
          Stat {
            width: parent.cellWidth
            label: "Avg drain"
            value: root.report && root.report.drainW !== null
              ? root.report.drainW.toFixed(1) + " W · " + root.report.drainPctH.toFixed(1) + "%/h" : "—"
          }
          Stat {
            width: parent.cellWidth
            label: "Full charge lasts"
            value: root.report && root.report.runtimeH !== null ? "~" + Model.formatHours(root.report.runtimeH) : "—"
          }
          Stat {
            width: parent.cellWidth
            label: "Sleep drain"
            value: root.report && root.report.sleepPctH !== null ? root.report.sleepPctH.toFixed(2) + "%/h" : "—"
          }
          Stat {
            width: parent.cellWidth
            label: "Last charged"
            value: {
              var c = root.report ? root.report.lastCharge : null
              if (!c) return "—"
              if (c.charging) return "Charging now"
              return Math.round(c.p) + "% · " + Model.formatWhen(c.t, root.report.now)
            }
          }
        }

        PanelSeparator {
          foreground: root.bar.foreground
        }

        // ---------- Battery health ----------
        SectionRow {
          title: "BATTERY HEALTH"
          detail: root.health ? root.health.condition : ""
          detailColor: root.health && root.health.capacity < Model.HEALTH_SERVICE_THRESHOLD ? Color.urgent : root.bar.foreground
        }

        Item {
          visible: !!root.health
          width: parent.width
          implicitHeight: Math.max(capacityValue.implicitHeight, capacityLabels.implicitHeight)

          Text {
            id: capacityValue
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: root.health ? Model.formatPercent(root.health.capacity, 1) : ""
            textFormat: Text.PlainText
            color: root.bar.foreground
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.display
            font.bold: true
          }

          Column {
            id: capacityLabels
            anchors.left: capacityValue.right
            anchors.leftMargin: Style.space(12)
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(1)

            Text {
              text: "Maximum capacity"
              textFormat: Text.PlainText
              color: root.bar.foreground
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.bodySmall
            }
            Text {
              text: root.health ? root.health.fullWh.toFixed(1) + " of " + root.health.designWh.toFixed(1)
                + " Wh design · " + Model.formatPercent(root.health.loss, 1) + " lost" : ""
              textFormat: Text.PlainText
              color: root.bar.foreground
              opacity: 0.6
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
              width: parent.width
            }
          }
        }

        HealthChart {
          visible: !!root.health
          width: parent.width
          height: Style.space(84)
          health: root.health
          nowSec: root.report ? root.report.now : Date.now() / 1000
          foreground: root.bar.foreground
          accent: Color.accent
          warning: Color.urgent
          fontFamily: root.bar.fontFamily
        }

        Grid {
          visible: !!root.health
          width: parent.width
          columns: 2
          columnSpacing: Style.space(20)
          rowSpacing: Style.spacing.labelGap
          readonly property real cellWidth: (width - columnSpacing) / 2

          Stat {
            width: parent.cellWidth
            label: "Cycle count"
            value: root.health && root.health.cycles > 0 ? String(root.health.cycles) : "—"
          }
          Stat {
            width: parent.cellWidth
            label: "Battery age"
            value: root.health ? Model.formatYears(root.health.ageYears) : "—"
          }
          Stat {
            width: parent.cellWidth
            label: "Loss per 100 cycles"
            value: root.health ? Model.formatPercent(root.health.per100Cycles, 1) : "—"
          }
          Stat {
            width: parent.cellWidth
            label: "Loss per year"
            value: root.health ? Model.formatPercent(root.health.perYear, 1) : "—"
          }
          Stat {
            width: parent.cellWidth
            label: "Measured trend"
            value: {
              var h = root.health
              if (!h) return "—"
              if (h.trend) return "−" + h.trend.perYear.toFixed(1) + "%/yr"
              return "tracking " + Math.min(h.trackedDays, Model.TREND_MIN_DAYS) + "/" + Model.TREND_MIN_DAYS + " d"
            }
          }
          Stat {
            width: parent.cellWidth
            label: "Reaches 80%"
            value: {
              var h = root.health
              if (!h) return "—"
              if (h.capacity < Model.HEALTH_SERVICE_THRESHOLD) return "already below"
              return h.yearsTo80 !== null ? "in ~" + Model.formatYears(h.yearsTo80) : "—"
            }
          }
        }

      }
      }
    }
  }

  // Section title with a right-aligned detail: a chart's hover readout, or
  // the usage legend when nothing is hovered. Ported from Battery Insights.
  component SectionRow: Item {
    property string title: ""
    property string detail: ""
    property bool legend: false
    property color detailColor: root.bar.foreground

    width: parent.width
    implicitHeight: header.implicitHeight

    PanelSectionHeader {
      id: header
      text: parent.title
      foreground: root.bar.foreground
      fontFamily: root.bar.fontFamily
    }

    Text {
      visible: !parent.legend && parent.detail !== ""
      anchors.right: parent.right
      anchors.baseline: header.baseline
      width: Math.min(implicitWidth, parent.width - header.implicitWidth - Style.space(12))
      horizontalAlignment: Text.AlignRight
      elide: Text.ElideLeft
      text: parent.detail
      textFormat: Text.PlainText
      color: parent.detailColor
      opacity: 0.8
      font.family: root.bar.fontFamily
      font.pixelSize: Style.font.caption
    }

    Row {
      visible: parent.legend
      anchors.right: parent.right
      anchors.verticalCenter: header.verticalCenter
      spacing: Style.space(10)

      LegendKey { label: "Awake"; swatchOpacity: 0.9 }
      LegendKey { label: "Asleep"; swatchOpacity: 0.3 }
    }
  }

  component LegendKey: Row {
    property string label: ""
    property real swatchOpacity: 1
    spacing: Style.space(4)

    Rectangle {
      width: Style.space(8)
      height: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      color: root.bar.foreground
      opacity: parent.swatchOpacity
    }
    Text {
      text: parent.label
      textFormat: Text.PlainText
      color: root.bar.foreground
      opacity: 0.6
      font.family: root.bar.fontFamily
      font.pixelSize: Style.font.caption
    }
  }

  component Stat: Item {
    property string label: ""
    property string value: ""
    implicitHeight: Math.max(statLabel.implicitHeight, statValue.implicitHeight)

    Text {
      id: statLabel
      anchors.left: parent.left
      text: parent.label
      textFormat: Text.PlainText
      color: root.bar.foreground
      opacity: 0.6
      font.family: root.bar.fontFamily
      font.pixelSize: Style.font.bodySmall
    }
    Text {
      id: statValue
      anchors.right: parent.right
      anchors.left: statLabel.right
      anchors.leftMargin: Style.space(8)
      horizontalAlignment: Text.AlignRight
      elide: Text.ElideRight
      text: parent.value
      textFormat: Text.PlainText
      color: root.bar.foreground
      font.family: root.bar.fontFamily
      font.pixelSize: Style.font.bodySmall
    }
  }

  component InfoPair: Row {
    property string label: ""
    property string value: ""

    width: parent.width
    spacing: Style.space(8)

    InfoLabel { text: label }
    Item { width: Math.max(0, parent.width - parent.children[0].implicitWidth - parent.children[2].implicitWidth - parent.spacing * 2); height: 1 }
    InfoValue { text: value }
  }

  component InfoLabel: Text {
    textFormat: Text.PlainText
    color: root.bar.foreground
    opacity: 0.6
    font.family: root.bar.fontFamily
    font.pixelSize: Style.font.bodySmall
  }

  component InfoValue: Text {
    textFormat: Text.PlainText
    color: root.bar.foreground
    font.family: root.bar.fontFamily
    font.pixelSize: Style.font.bodySmall
  }
}
