import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import "ScreenModel.js" as ScreenModel

// Options panel opened from the cog in the expanded pill.
Item {
  id: root

  property bool borderOn: true
  property bool shadowOn: true
  property bool dividersOn: true
  property bool mediaOn: true
  property bool clockSecondsOn: false
  property bool tilingAutoHideOn: false
  property bool bottomDockLockedOn: false
  property bool dockStocksOn: true
  property bool dockSysOn: true
  property bool dockMediaOn: true
  property bool dockWeatherOn: true
  property bool dockDustOn: true
  property bool dockCavaOn: true
  property bool dockAutoCycleOn: false
  property bool sidebarTogglesOn: false
  property bool glitchEffectsOn: true
  property bool vpnWarningOn: true
  property string rightUpperPanel: "fastfetch"
  property string rightLowerPanel: "led"
  property string activeTab: "pill"
  property string fontFamily: Style.font.family
  property string selectedFont: ""
  property bool teletypeEnabledOn: true
  property bool teletypeNotificationsOn: true
  property bool teletypeGreetingsOn: true
  property bool teletypeWeatherOn: true
  property bool teletypePowerOn: true
  property bool teletypeMediaOn: true
  property bool teletypeTorrentsOn: true
  property bool teletypeSoundOn: false
  property int teletypeFontSize: 16
  property real teletypeShadowStrength: 0.92
  property string pluginVersion: ""
  property var saveOption: null
  signal checkOpenCodeRequested()

  readonly property string versionLabel: root.pluginVersion !== ""
    ? "DYNAMIC ISLAND  ·  v" + root.pluginVersion : ""

  property var fonts: []
  property bool fontsLoading: false
  property bool fontDropdownOpen: false

  readonly property color fg: Commons.Color.popups.text
  readonly property color muted: Util.alpha(Commons.Color.popups.text, 0.52)
  readonly property color accent: Commons.Color.accent
  readonly property var fontChoices: {
    var out = [""]
    for (var i = 0; i < fonts.length; i++) out.push(fonts[i])
    return out
  }

  // ---- Omarchy screen settings (text size + focused display scale) --------
  readonly property var textSizeStops: [9, 10, 11, 12, 14, 16, 20]
  property int previewTextPx: -1
  property int pendingTextPx: -1
  readonly property int displayedTextPx: previewTextPx > 0 ? previewTextPx : Style.font.baseSize

  readonly property var scalePresets: ["1", "1.25", "1.6", "2", "3", "4"]
  property var displayInfo: null
  property var availableScales: []
  property string previewScale: ""
  property string pendingScale: ""
  property string scaleError: ""

  implicitWidth: 688
  implicitHeight: tabRow.height + 14 + contentArea.height
    + (root.versionLabel !== "" ? 32 : 0)

  Component.onCompleted: {
    if (fonts.length === 0) loadFonts()
    refreshScreen()
  }

  function nearestTextStop(px) {
    var best = 0
    var bestDist = 1e9
    for (var i = 0; i < textSizeStops.length; i++) {
      var d = Math.abs(textSizeStops[i] - Number(px))
      if (d < bestDist) { bestDist = d; best = i }
    }
    return best
  }

  function currentTextIndex() {
    return nearestTextStop(displayedTextPx)
  }

  function adjustTextSize(delta) {
    var idx = Math.max(0, Math.min(textSizeStops.length - 1, currentTextIndex() + delta))
    if (idx === currentTextIndex() && previewTextPx < 0) return
    setTextSize(textSizeStops[idx])
  }

  function setTextSize(px) {
    previewTextPx = Number(px)
    if (textScaleProc.running) {
      pendingTextPx = Number(px)
      return
    }
    textScaleProc.command = ["omarchy-display-text-size", String(px)]
    textScaleProc.running = true
  }

  function refreshScreen() {
    if (!screenProc.running) screenProc.running = true
  }

  function parseMonitors(raw) {
    var list = null
    try { list = JSON.parse(String(raw || "")) } catch (e) { list = null }
    if (!Array.isArray(list)) return
    var chosen = null
    var fallback = null
    for (var i = 0; i < list.length; i++) {
      var m = list[i]
      if (!m || m.disabled === true) continue
      if (!fallback) fallback = m
      if (m.focused === true) { chosen = m; break }
    }
    if (!chosen) chosen = fallback
    if (!chosen) {
      root.displayInfo = null
      root.availableScales = []
      return
    }
    root.displayInfo = {
      name: String(chosen.name || ""),
      width: Number(chosen.width) || 0,
      height: Number(chosen.height) || 0,
      scale: Number(chosen.scale) || 1
    }
    root.availableScales = ScreenModel.availableScales(root.scalePresets,
      root.displayInfo.width, root.displayInfo.height)
  }

  function scaleLabel(scaleValue) {
    var w = root.displayInfo ? root.displayInfo.width : 0
    var h = root.displayInfo ? root.displayInfo.height : 0
    var clean = ScreenModel.cleanScale(scaleValue, w, h)
    return (clean !== "" ? clean : ScreenModel.normalizeScale(scaleValue)) + "x"
  }

  function scaleMatches(scaleValue) {
    if (!root.displayInfo) return false
    var wanted = ScreenModel.cleanScale(scaleValue, root.displayInfo.width, root.displayInfo.height)
    return wanted !== "" && wanted === ScreenModel.normalizeScale(root.displayInfo.scale)
  }

  function scaleIsActive(scaleValue) {
    if (root.previewScale !== "") return String(scaleValue) === root.previewScale
    return scaleMatches(scaleValue)
  }

  function currentScaleLabel() {
    if (root.previewScale !== "") return root.scaleLabel(root.previewScale)
    if (!root.displayInfo) return ""
    return ScreenModel.normalizeScale(root.displayInfo.scale) + "x"
  }

  function setScale(scaleValue) {
    if (!root.displayInfo || root.displayInfo.name === "") return
    root.scaleError = ""
    root.previewScale = String(scaleValue)
    if (scaleProc.running) {
      root.pendingScale = String(scaleValue)
      return
    }
    scaleProc.command = ["omarchy-hyprland-monitor-scaling", "--monitor",
      root.displayInfo.name, String(scaleValue)]
    scaleProc.running = true
  }

  Process {
    id: textScaleProc
    command: ["true"]
    running: false
    stdout: StdioCollector { waitForEnd: true }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(code) {
      if (code !== 0 && root.pendingTextPx < 0) root.previewTextPx = -1
    }
    onRunningChanged: {
      if (running) return
      if (root.pendingTextPx >= 0) {
        var next = root.pendingTextPx
        root.pendingTextPx = -1
        root.setTextSize(next)
      } else if (root.previewTextPx >= 0 && Style.font.baseSize === root.previewTextPx) {
        root.previewTextPx = -1
      }
    }
  }

  Connections {
    target: Style
    function onFontBaseSizeChanged() {
      if (root.previewTextPx >= 0 && Style.font.baseSize === root.previewTextPx)
        root.previewTextPx = -1
    }
  }

  Process {
    id: screenProc
    command: ["hyprctl", "monitors", "-j"]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.parseMonitors(text)
    }
    stderr: StdioCollector { waitForEnd: true }
  }

  Process {
    id: scaleProc
    command: ["true"]
    running: false
    stdout: StdioCollector { waitForEnd: true }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var msg = String(text || "").trim().split("\n").pop()
        if (msg.length > 0) root.scaleError = msg
      }
    }
    onExited: function(code) {
      if (code !== 0 && root.scaleError === "") root.scaleError = "could not change display scale"
      if (code === 0) root.scaleError = ""
      if (root.pendingScale !== "") {
        var next = root.pendingScale
        root.pendingScale = ""
        root.setScale(next)
        return
      }
      scaleRefreshTimer.restart()
      clearScalePreviewTimer.restart()
    }
  }

  Timer {
    id: scaleRefreshTimer
    interval: 450
    repeat: false
    onTriggered: root.refreshScreen()
  }

  Timer {
    id: clearScalePreviewTimer
    interval: 1000
    repeat: false
    onTriggered: root.previewScale = ""
  }

  function loadFonts() {
    if (fontsProc.running) return
    fontsLoading = true
    fontsProc.running = true
  }

  function applyOption(key, value) {
    if (typeof saveOption === "function") saveOption(String(key), value)
  }

  function applyFont(value) {
    applyOption("fontFamily", String(value || ""))
  }

  Timer {
    id: teletypeStyleSaveTimer
    interval: 180
    repeat: false
    onTriggered: {
      root.applyOption("teletypeFontSize", root.teletypeFontSize)
      root.applyOption("teletypeShadowStrength", root.teletypeShadowStrength)
    }
  }

  Process {
    id: fontsProc
    command: ["sh", "-c", "fc-list : family | cut -d, -f1 | sed 's/[[:space:]]*$//' | sort -u"]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var lines = String(text || "").split("\n")
        var seen = {}
        var out = []
        for (var i = 0; i < lines.length; i++) {
          var name = lines[i].replace(/^\s+|\s+$/g, "")
          if (name === "" || seen[name]) continue
          seen[name] = true
          out.push(name)
        }
        root.fonts = out
        root.fontsLoading = false
      }
    }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(code) { root.fontsLoading = false }
  }

  component ToggleRow: Rectangle {
    id: row
    property string label: ""
    property string glyph: ""
    property bool value: false
    signal toggled()
    width: parent.width
    height: 44
    radius: 10
    color: rowArea.containsMouse ? Util.alpha(root.fg, 0.08) : Util.alpha(root.fg, 0.04)
    border.width: 1
    border.color: rowArea.containsMouse ? Util.alpha(root.fg, 0.16) : Util.alpha(root.fg, 0.08)

    Behavior on color { ColorAnimation { duration: Style.duration(120) } }

    Text {
      id: rowGlyph
      visible: row.glyph !== ""
      anchors.left: parent.left
      anchors.leftMargin: 12
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: row.glyph
      color: row.value ? root.accent : root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
    }

    Text {
      anchors.left: rowGlyph.visible ? rowGlyph.right : parent.left
      anchors.leftMargin: rowGlyph.visible ? 8 : 12
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: row.label
      color: root.fg
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      font.letterSpacing: 0.5
    }

    Item {
      id: switchGlow
      anchors.centerIn: switchTrack
      width: switchTrack.width + 26
      height: switchTrack.height + 22
      visible: row.value
      opacity: row.value ? 1 : 0
      layer.enabled: visible
      layer.smooth: true
      layer.effect: MultiEffect {
        blurEnabled: true
        blur: 0.85
        blurMax: 28
      }
      Rectangle {
        anchors.fill: parent
        anchors.margins: 7
        radius: height / 2
        color: Util.alpha(root.accent, 0.36)
      }
      Behavior on opacity { NumberAnimation { duration: Style.duration(180) } }
    }

    Rectangle {
      id: switchTrack
      anchors.right: parent.right
      anchors.rightMargin: 10
      anchors.verticalCenter: parent.verticalCenter
      width: 40
      height: 22
      radius: 11
      color: row.value ? Util.alpha(root.accent, 0.85) : Util.alpha(root.fg, 0.16)

      Behavior on color { ColorAnimation { duration: Style.duration(150) } }

      Rectangle {
        width: 16
        height: 16
        radius: 8
        anchors.verticalCenter: parent.verticalCenter
        x: row.value ? switchTrack.width - width - 3 : 3
        color: row.value ? Commons.Color.background : root.fg

        Behavior on x {
          NumberAnimation { duration: Style.duration(160); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
        }
      }
    }

    MouseArea {
      id: rowArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: row.toggled()
    }
  }

  component ChoiceRow: Column {
    id: row
    property string label: ""
    property string value: ""
    signal chosen(string value)
    width: parent ? parent.width : 688
    spacing: 8

    Text {
      textFormat: Text.PlainText
      text: row.label
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.letterSpacing: 1.1
    }

    Row {
      width: parent.width
      spacing: 8

      Repeater {
        model: [
          { value: "disabled", label: "DISABLED" },
          { value: "fastfetch", label: "FASTFETCH" },
          { value: "led", label: "LED METERS" },
          { value: "git", label: "GIT STATUS" }
        ]
        delegate: Rectangle {
          id: choiceButton
          required property var modelData
          readonly property bool selected: row.value === choiceButton.modelData.value
          width: (parent.width - 3 * parent.spacing) / 4
          height: 34
          radius: 9
          color: choiceButton.selected
            ? Util.alpha(root.accent, 0.18)
            : (choiceArea.containsMouse ? Util.alpha(root.fg, 0.10) : Util.alpha(root.fg, 0.04))
          border.width: 1
          border.color: choiceButton.selected
            ? Util.alpha(root.accent, 0.55)
            : Util.alpha(root.fg, 0.10)
          Behavior on color { ColorAnimation { duration: Style.duration(120) } }

          Text {
            anchors.centerIn: parent
            width: parent.width - 8
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: choiceButton.modelData.label
            color: choiceButton.selected ? root.accent : root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: choiceButton.selected
            font.letterSpacing: 0.6
            elide: Text.ElideRight
          }

          MouseArea {
            id: choiceArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: row.chosen(String(choiceButton.modelData.value))
          }
        }
      }
    }
  }

  component SliderSetting: Rectangle {
    id: setting
    property string label: ""
    property string valueText: ""
    property real from: 0
    property real to: 1
    property real stepSize: 1
    property real value: 0
    signal moved(real value)
    width: parent ? parent.width : 688
    height: settingColumn.implicitHeight + 20
    radius: 10
    color: Util.alpha(root.fg, 0.04)
    border.width: 1
    border.color: Util.alpha(root.fg, 0.08)

    Column {
      id: settingColumn
      x: 12
      y: 10
      width: parent.width - 24
      spacing: 8

      Item {
        width: parent.width
        height: 22

        Text {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: setting.label
          color: root.fg
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          font.letterSpacing: 0.5
        }

        Text {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: setting.valueText
          color: root.accent
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          font.bold: true
        }
      }

      Slider {
        id: settingSlider
        width: parent.width
        height: 28
        from: setting.from
        to: setting.to
        stepSize: setting.stepSize
        value: setting.value
        onMoved: setting.moved(value)
        background: Rectangle {
          x: settingSlider.leftPadding
          y: settingSlider.topPadding + settingSlider.availableHeight / 2 - height / 2
          width: settingSlider.availableWidth
          height: 4
          radius: 2
          color: Util.alpha(root.fg, 0.14)
          Rectangle {
            width: settingSlider.visualPosition * parent.width
            height: parent.height
            radius: 2
            color: Util.alpha(root.accent, 0.80)
          }
        }
        handle: Rectangle {
          x: settingSlider.leftPadding + settingSlider.visualPosition
            * (settingSlider.availableWidth - width)
          y: settingSlider.topPadding + settingSlider.availableHeight / 2 - height / 2
          width: 16
          height: 16
          radius: 8
          color: root.accent
        }
      }
    }
  }

  component TabButton: Rectangle {
    id: tab
    property string label: ""
    property bool selected: false
    signal clicked()
    width: (parent.width - parent.spacing * 4) / 5
    height: 36
    radius: 10
    color: selected
      ? Util.alpha(root.accent, 0.18)
      : (tabArea.containsMouse ? Util.alpha(root.fg, 0.08) : Util.alpha(root.fg, 0.04))
    border.width: 1
    border.color: selected ? Util.alpha(root.accent, 0.55) : Util.alpha(root.fg, 0.10)

    Behavior on color { ColorAnimation { duration: Style.duration(120) } }

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: tab.label
      color: tab.selected ? root.accent : root.fg
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      font.bold: tab.selected
      font.letterSpacing: 1.0
    }

    MouseArea {
      id: tabArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: tab.clicked()
    }
  }

  Row {
    id: tabRow
    y: 0
    width: parent.width
    height: 36
    spacing: 8

    TabButton {
      label: "PILL"
      selected: root.activeTab === "pill"
      onClicked: root.activeTab = "pill"
    }
    TabButton {
      label: "DOCK"
      selected: root.activeTab === "dock"
      onClicked: root.activeTab = "dock"
    }
    TabButton {
      label: "SIDEBAR"
      selected: root.activeTab === "sidebar"
      onClicked: root.activeTab = "sidebar"
    }
    TabButton {
      label: "TELETYPE"
      selected: root.activeTab === "teletype"
      onClicked: root.activeTab = "teletype"
    }
    TabButton {
      label: "SHELL"
      selected: root.activeTab === "shell"
      onClicked: root.activeTab = "shell"
    }
  }

  Item {
    id: contentArea
    y: tabRow.height + 14
    width: parent.width
    height: root.activeTab === "shell" ? shellPluginsView.implicitHeight
      : root.activeTab === "dock" ? dockRow.implicitHeight
      : root.activeTab === "sidebar" ? sidebarRow.implicitHeight
      : root.activeTab === "teletype" ? teletypeRow.implicitHeight
      : columnsRow.implicitHeight

  Column {
    id: sidebarRow
    visible: root.activeTab === "sidebar"
    width: parent.width
    spacing: 10

    Text {
      textFormat: Text.PlainText
      text: "RIGHT SIDEBAR"
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.letterSpacing: 1.1
    }

    Text {
      width: parent.width
      textFormat: Text.PlainText
      wrapMode: Text.WordWrap
      text: "Choose what the upper and lower right-edge popouts show, or disable either. Hover the right edge to reveal; click the pin to keep one open."
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }

    ChoiceRow {
      label: "UPPER POPOUT"
      value: root.rightUpperPanel
      onChosen: function(value) { root.applyOption("rightUpper", value) }
    }

    ChoiceRow {
      label: "LOWER POPOUT"
      value: root.rightLowerPanel
      onChosen: function(value) { root.applyOption("rightLower", value) }
    }

    Rectangle {
      width: parent.width
      height: 1
      color: Util.alpha(root.fg, 0.10)
      visible: root.dividersOn
    }

    Text {
      textFormat: Text.PlainText
      text: "WHAT EACH OPTION SHOWS"
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.letterSpacing: 1.1
    }

    Text {
      width: parent.width
      textFormat: Text.PlainText
      wrapMode: Text.WordWrap
      text: "DISABLED · no hit strip or popout on that third of the right edge."
      color: Util.alpha(root.fg, 0.72)
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }
    Text {
      width: parent.width
      textFormat: Text.PlainText
      wrapMode: Text.WordWrap
      text: "FASTFETCH · animated teletype system profile refreshed while open."
      color: Util.alpha(root.fg, 0.72)
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }
    Text {
      width: parent.width
      textFormat: Text.PlainText
      wrapMode: Text.WordWrap
      text: "LED METERS · segmented upload/download meters with peak hold and auto-ranging scale."
      color: Util.alpha(root.fg, 0.72)
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }
    Text {
      width: parent.width
      textFormat: Text.PlainText
      wrapMode: Text.WordWrap
      text: "GIT STATUS · Dynamic-Island repo branch/cleanliness/ahead-behind with PULL + DEPLOY (git fetch + merge --ff-only then scripts/deploy.sh --local). Auto-detects ~/Dynamic-Island or ~/Work/dynamic-island; set gitRepo in dynamic-island.json to override."
      color: Util.alpha(root.fg, 0.72)
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }
  }

  ShellPluginsView {
    id: shellPluginsView
    visible: root.activeTab === "shell"
    active: visible
    width: parent.width
    fontFamily: root.fontFamily
    fg: root.fg
    muted: root.muted
    accent: root.accent
    dividersOn: root.dividersOn
  }

  Row {
    id: columnsRow
    visible: root.activeTab === "pill"
    width: parent.width
    spacing: 16

    // Left: pill toggles and font
    Column {
      id: leftColumn
      width: 344
      spacing: 8

    Text {
      textFormat: Text.PlainText
      text: "PILL"
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.letterSpacing: 1.1
    }

    ToggleRow {
      label: "PILL BORDER"
      value: root.borderOn
      onToggled: root.applyOption("border", !root.borderOn)
    }

    ToggleRow {
      label: "DROP SHADOW"
      value: root.shadowOn
      onToggled: root.applyOption("shadow", !root.shadowOn)
    }

    ToggleRow {
      label: "SECTION DIVIDERS"
      value: root.dividersOn
      onToggled: root.applyOption("dividers", !root.dividersOn)
    }

    ToggleRow {
      label: "SIDEBAR TOGGLES"
      value: root.sidebarTogglesOn
      onToggled: root.applyOption("sidebarToggles", !root.sidebarTogglesOn)
    }

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: "Shows the toggle rail on the left side bar and hides the expanded status strip; active toggles stay beside the clock when minimized."
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      wrapMode: Text.WordWrap
    }

    ToggleRow {
      label: "FLASHING VPN WARNING"
      value: root.vpnWarningOn
      onToggled: root.applyOption("vpnWarning", !root.vpnWarningOn)
    }

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: "Pulses a red VPN glyph in the collapsed pill while the VPN is disconnected. Turn off to hide that warning; the expanded status strip keeps the VPN toggle."
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      wrapMode: Text.WordWrap
    }

    Rectangle {
      width: parent.width
      height: 1
      color: Util.alpha(root.fg, 0.10)
      visible: root.dividersOn
    }

    Text {
      textFormat: Text.PlainText
      text: "FONT"
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.letterSpacing: 1.1
    }

    Rectangle {
      id: fontButton
      width: parent.width
      height: 48
      radius: 10
      color: fontButtonArea.containsMouse ? Util.alpha(root.fg, 0.10) : Util.alpha(root.fg, 0.04)
      border.width: 1
      border.color: root.fontDropdownOpen ? Util.alpha(root.accent, 0.55) : Util.alpha(root.fg, 0.10)

      Behavior on color { ColorAnimation { duration: Style.duration(120) } }

      Text {
        anchors.left: parent.left
        anchors.leftMargin: 12
        anchors.right: chevron.left
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.selectedFont !== "" ? root.selectedFont : "Theme default (" + root.fontFamily + ")"
        color: root.fg
        font.family: root.selectedFont !== "" ? root.selectedFont : root.fontFamily
        font.pixelSize: Style.font.bodySmall
        elide: Text.ElideRight
      }

      Text {
        id: chevron
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.fontDropdownOpen ? "▴" : "▾"
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      MouseArea {
        id: fontButtonArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
          root.fontDropdownOpen = !root.fontDropdownOpen
          if (root.fontDropdownOpen) root.loadFonts()
        }
      }
    }

    Rectangle {
      visible: root.fontDropdownOpen
      width: parent.width
      height: Math.min(210, Math.max(46, fontList.contentHeight + 8))
      radius: 10
      color: Util.alpha(root.fg, 0.06)
      border.width: 1
      border.color: Util.alpha(root.fg, 0.14)
      clip: true

      ListView {
        id: fontList
        anchors.fill: parent
        anchors.margins: 4
        spacing: 2
        clip: true
        model: root.fontChoices
        boundsBehavior: Flickable.StopAtBounds

        delegate: Rectangle {
          id: fontRow
          required property var modelData
          readonly property bool isThemeDefault: modelData === ""
          readonly property bool isSelected: isThemeDefault
            ? root.selectedFont === ""
            : String(modelData) === root.selectedFont
          width: fontList.width
          height: 30
          radius: 7
          color: fontRowArea.containsMouse || isSelected
            ? Util.alpha(root.accent, 0.16)
            : "transparent"

          Text {
            anchors.left: parent.left
            anchors.leftMargin: 9
            anchors.right: parent.right
            anchors.rightMargin: 9
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: fontRow.isThemeDefault ? "Theme default" : String(fontRow.modelData)
            color: fontRow.isSelected ? root.accent : root.fg
            font.family: fontRow.isThemeDefault ? root.fontFamily : String(fontRow.modelData)
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight
          }

          MouseArea {
            id: fontRowArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              root.applyFont(fontRow.isThemeDefault ? "" : String(fontRow.modelData))
              root.fontDropdownOpen = false
            }
          }
        }
      }
    }

    Text {
      visible: root.fontsLoading && root.fonts.length === 0
      textFormat: Text.PlainText
      text: "LOADING FONTS…"
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.letterSpacing: 0.8
    }

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: "Used across the pill and inline panels."
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      wrapMode: Text.WordWrap
    }
    }

    // Right: screen text size and display scale
    Column {
      id: rightColumn
      width: parent.width - leftColumn.width - columnsRow.spacing
      spacing: 8

    Text {
      textFormat: Text.PlainText
      text: "PILL · WIDGETS"
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.letterSpacing: 1.1
    }

    ToggleRow {
      label: "MEDIA WIDGET"
      value: root.mediaOn
      onToggled: root.applyOption("media", !root.mediaOn)
    }

    ToggleRow {
      label: "CLOCK SECONDS"
      value: root.clockSecondsOn
      onToggled: root.applyOption("clockSeconds", !root.clockSecondsOn)
    }

    ToggleRow {
      label: "TILING AUTO-HIDE"
      value: root.tilingAutoHideOn
      onToggled: root.applyOption("tilingAutoHide", !root.tilingAutoHideOn)
    }

    Rectangle {
      width: parent.width
      height: 44
      radius: 10
      color: ocRowArea.containsMouse ? Util.alpha(root.accent, 0.16) : Util.alpha(root.fg, 0.04)
      border.width: 1
      border.color: ocRowArea.containsMouse
        ? Util.alpha(root.accent, 0.40) : Util.alpha(root.fg, 0.08)
      Behavior on color { ColorAnimation { duration: Style.duration(120) } }

      Text {
        anchors.left: parent.left
        anchors.leftMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "RE-CHECK OPENCODE SETUP"
        color: root.fg
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.letterSpacing: 0.5
      }
      Text {
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "OC"
        color: root.accent
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
      }
      MouseArea {
        id: ocRowArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.checkOpenCodeRequested()
      }
    }

    Rectangle {
      width: parent.width
      height: 1
      color: Util.alpha(root.fg, 0.10)
      visible: root.dividersOn
    }

    Text {
      textFormat: Text.PlainText
      text: "SCREEN"
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.letterSpacing: 1.1
    }

    // Omarchy text size (shell, GTK and terminals together).
    Rectangle {
      width: parent.width
      height: 56
      radius: 10
      color: Util.alpha(root.fg, 0.04)
      border.width: 1
      border.color: Util.alpha(root.fg, 0.08)

      Text {
        anchors.left: parent.left
        anchors.leftMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "TEXT SIZE"
        color: root.fg
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.letterSpacing: 0.5
      }

      Row {
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4

        Rectangle {
          width: 28
          height: 28
          radius: 8
          color: textDownArea.containsMouse
            ? Util.alpha(root.fg, 0.14)
            : Util.alpha(root.fg, 0.05)
          border.width: 1
          border.color: Util.alpha(root.fg, 0.10)
          opacity: root.currentTextIndex() > 0 ? 1.0 : 0.38

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "−"
            color: root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.title
          }

          MouseArea {
            id: textDownArea
            anchors.fill: parent
            hoverEnabled: true
            enabled: root.currentTextIndex() > 0
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: root.adjustTextSize(-1)
          }
        }

        Text {
          width: 46
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          horizontalAlignment: Text.AlignHCenter
          text: root.displayedTextPx + "px"
          color: root.fg
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          font.bold: true
        }

        Rectangle {
          width: 28
          height: 28
          radius: 8
          color: textUpArea.containsMouse
            ? Util.alpha(root.fg, 0.14)
            : Util.alpha(root.fg, 0.05)
          border.width: 1
          border.color: Util.alpha(root.fg, 0.10)
          opacity: root.currentTextIndex() < root.textSizeStops.length - 1 ? 1.0 : 0.38

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "+"
            color: root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.title
          }

          MouseArea {
            id: textUpArea
            anchors.fill: parent
            hoverEnabled: true
            enabled: root.currentTextIndex() < root.textSizeStops.length - 1
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: root.adjustTextSize(1)
          }
        }
      }
    }

    // Focused display scale presets.
    Rectangle {
      width: parent.width
      height: scaleColumn.implicitHeight + 20
      radius: 10
      color: Util.alpha(root.fg, 0.04)
      border.width: 1
      border.color: Util.alpha(root.fg, 0.08)

      Column {
        id: scaleColumn
        x: 12
        y: 10
        width: parent.width - 24
        spacing: 8

        Item {
          width: parent.width
          height: 22

          Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "SCALE"
            color: root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            font.letterSpacing: 0.5
          }

          Text {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.displayInfo
              ? root.currentScaleLabel()
                + (root.displayInfo.name !== "" ? " · " + root.displayInfo.name : "")
              : "…"
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }

        Text {
          visible: !root.displayInfo
          textFormat: Text.PlainText
          text: "READING DISPLAY…"
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 0.8
        }

        Grid {
          id: scaleGrid
          visible: !!root.displayInfo && root.availableScales.length > 0
          width: parent.width
          columns: Math.max(1, root.availableScales.length)
          spacing: 4

          readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

          Repeater {
            model: root.availableScales

            Rectangle {
              id: scalePill
              required property string modelData
              readonly property bool isActive: root.scaleIsActive(modelData)
              readonly property bool hot: scaleArea.containsMouse

              width: scaleGrid.cellWidth
              height: 44
              radius: 10
              color: isActive
                ? Util.alpha(root.accent, 0.20)
                : (hot ? Util.alpha(root.fg, 0.10) : Util.alpha(root.fg, 0.04))
              border.width: 1
              border.color: isActive
                ? Util.alpha(root.accent, 0.55)
                : (hot ? Util.alpha(root.fg, 0.18) : Util.alpha(root.fg, 0.09))

              Behavior on color { ColorAnimation { duration: Style.duration(120) } }

              Item {
                anchors.centerIn: parent
                width: parent.width + 14
                height: parent.height + 12
                visible: scalePill.isActive
                opacity: scalePill.isActive ? 1 : 0
                layer.enabled: visible
                layer.smooth: true
                layer.effect: MultiEffect {
                  blurEnabled: true
                  blur: 0.85
                  blurMax: 20
                }
                Rectangle {
                  anchors.fill: parent
                  anchors.margins: 7
                  radius: 10
                  color: Util.alpha(root.accent, 0.30)
                }
                Behavior on opacity { NumberAnimation { duration: Style.duration(180) } }
              }

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: root.scaleLabel(scalePill.modelData)
                color: scalePill.isActive ? root.accent : root.fg
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.weight: scalePill.isActive ? Font.DemiBold : Font.Normal
                elide: Text.ElideRight
                width: parent.width - 6
                horizontalAlignment: Text.AlignHCenter
              }

              MouseArea {
                id: scaleArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.setScale(scalePill.modelData)
              }
            }
          }
        }

        Text {
          visible: root.scaleError !== ""
          width: parent.width
          textFormat: Text.PlainText
          text: root.scaleError
          color: Commons.Color.urgent
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }
    }

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: "Applies to the focused display."
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      wrapMode: Text.WordWrap
    }
    }
  }

  // TELETYPE tab: ticker on/off, event categories, font/shadow and typing sound.
  Row {
    id: teletypeRow
    visible: root.activeTab === "teletype"
    width: parent.width
    spacing: 16

    Column {
      id: teletypeLeftColumn
      width: 344
      spacing: 8

      Text {
        textFormat: Text.PlainText
        text: "TELETYPE"
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 1.1
      }

      ToggleRow {
        label: "TELETYPE TICKER"
        value: root.teletypeEnabledOn
        onToggled: root.applyOption("teletypeEnabled", !root.teletypeEnabledOn)
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: "Bottom-left MU/TH/UR ticker for unread notifications, greetings and ambient system events."
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }

      Rectangle {
        width: parent.width
        height: 1
        color: Util.alpha(root.fg, 0.10)
        visible: root.dividersOn
      }

      Text {
        textFormat: Text.PlainText
        text: "NOTIFIES ABOUT"
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 1.1
      }

      ToggleRow {
        label: "DESKTOP NOTIFICATIONS"
        value: root.teletypeNotificationsOn
        onToggled: root.applyOption("teletypeNotifications", !root.teletypeNotificationsOn)
      }

      ToggleRow {
        label: "GREETINGS"
        value: root.teletypeGreetingsOn
        onToggled: root.applyOption("teletypeGreetings", !root.teletypeGreetingsOn)
      }

      ToggleRow {
        label: "WEATHER & SOLAR"
        value: root.teletypeWeatherOn
        onToggled: root.applyOption("teletypeWeather", !root.teletypeWeatherOn)
      }

      ToggleRow {
        label: "POWER"
        value: root.teletypePowerOn
        onToggled: root.applyOption("teletypePower", !root.teletypePowerOn)
      }

      ToggleRow {
        label: "MEDIA"
        value: root.teletypeMediaOn
        onToggled: root.applyOption("teletypeMedia", !root.teletypeMediaOn)
      }

      ToggleRow {
        label: "TORRENTS"
        value: root.teletypeTorrentsOn
        onToggled: root.applyOption("teletypeTorrents", !root.teletypeTorrentsOn)
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: "Greetings cover logon, resume and screensaver dismissal. Weather covers weather changes plus sunrise/sunset. Torrents reports added and finished downloads from the Arr Stack Downloads queue."
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }
    }

    Column {
      id: teletypeRightColumn
      width: parent.width - teletypeLeftColumn.width - teletypeRow.spacing
      spacing: 8

      Text {
        textFormat: Text.PlainText
        text: "APPEARANCE & SOUND"
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 1.1
      }

      SliderSetting {
        label: "FONT SIZE"
        valueText: root.teletypeFontSize + " px"
        from: 10
        to: 28
        stepSize: 1
        value: root.teletypeFontSize
        onMoved: function(value) {
          root.teletypeFontSize = Math.round(value)
          teletypeStyleSaveTimer.restart()
        }
      }

      SliderSetting {
        label: "SHADOW STRENGTH"
        valueText: Math.round(root.teletypeShadowStrength * 100) + "%"
        from: 0
        to: 1
        stepSize: 0.05
        value: root.teletypeShadowStrength
        onMoved: function(value) {
          root.teletypeShadowStrength = Math.round(value * 100) / 100
          teletypeStyleSaveTimer.restart()
        }
      }

      ToggleRow {
        label: "TELETYPE SOUND"
        value: root.teletypeSoundOn
        onToggled: root.applyOption("teletypeSound", !root.teletypeSoundOn)
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: "Plays the MU/TH/UR avp-teletype.wav loop while the ticker types, matching the About panel sound palette."
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }

      Rectangle {
        width: parent.width
        height: teletypeQuickGuide.implicitHeight + 20
        radius: 10
        color: Util.alpha(root.fg, 0.035)
        border.width: 1
        border.color: Util.alpha(root.fg, 0.08)

        Column {
          id: teletypeQuickGuide
          x: 12
          y: 10
          width: parent.width - 24
          spacing: 5

          Text {
            textFormat: Text.PlainText
            text: "TICKER TYPES"
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 0.9
          }
          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: "NOTIFICATIONS · newest unread desktop notification"
            color: Util.alpha(root.fg, 0.72)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }
          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: "AMBIENT · greeting logon/wake lines, weather updates, sunrise/sunset, power changes, media start/track change and torrent added/finished events"
            color: Util.alpha(root.fg, 0.72)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }
        }
      }
    }
  }

  // Dock tab: lock toggle + center module info group switches.
  Row {
    id: dockRow
    visible: root.activeTab === "dock"
    width: parent.width
    spacing: 16

    Column {
      id: dockLeftColumn
      width: 344
      spacing: 8

      Text {
        textFormat: Text.PlainText
        text: "DOCK"
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 1.1
      }

      ToggleRow {
        label: "LOCK BOTTOM DOCK"
        value: root.bottomDockLockedOn
        onToggled: root.applyOption("bottomDockLocked", !root.bottomDockLockedOn)
      }

      ToggleRow {
        label: "GLITCH EFFECTS"
        value: root.glitchEffectsOn
        onToggled: root.applyOption("glitchEffects", !root.glitchEffectsOn)
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: "RGB ghosting and brief glitch/corruption bursts on dock popup panels, media popouts and the About screen; sustained glitch while music plays on the media panel."
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }

      Rectangle {
        width: parent.width
        height: 1
        color: Util.alpha(root.fg, 0.10)
        visible: root.dividersOn
      }

      Text {
        textFormat: Text.PlainText
        text: "CENTER MODULE"
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 1.1
      }

      ToggleRow {
        glyph: "\u{F044C}"
        label: "AUTO-CYCLE MODULES · 30S"
        value: root.dockAutoCycleOn
        onToggled: root.applyOption("dockAutoCycle", !root.dockAutoCycleOn)
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: "Click anywhere in the centre module to cycle through the enabled info groups, or let it cycle automatically every 30 seconds."
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }

      Rectangle {
        width: parent.width
        height: groupGuide.implicitHeight + 20
        radius: 10
        color: Util.alpha(root.fg, 0.035)
        border.width: 1
        border.color: Util.alpha(root.fg, 0.08)

        Column {
          id: groupGuide
          x: 12
          y: 10
          width: parent.width - 24
          spacing: 5

          Text {
            textFormat: Text.PlainText
            text: "WHAT EACH GROUP SHOWS"
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 0.9
          }
          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: "STOCKS · scrolling market ticker"
            color: Util.alpha(root.fg, 0.72)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }
          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: "SYS INFO · uptime, RAM usage and battery level"
            color: Util.alpha(root.fg, 0.72)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }
          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: "MEDIA INFO · current track and position over cava frequencies"
            color: Util.alpha(root.fg, 0.72)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }
          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: "WEATHER INFO · conditions, sunrise, sunset, daylight hours and pressure"
            color: Util.alpha(root.fg, 0.72)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }
          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: "HOMELAB · ping traces for Solaris, Arrstack and Artemis"
            color: Util.alpha(root.fg, 0.72)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }
          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: "DUST MOTES · drifting specks in a narrow band"
            color: Util.alpha(root.fg, 0.72)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }
          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: "CAVA · stereo frequency bars (flattened when no media plays)"
            color: Util.alpha(root.fg, 0.72)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }
        }
      }
    }

    Column {
      id: dockRightColumn
      width: parent.width - dockLeftColumn.width - dockRow.spacing
      spacing: 8

      Text {
        textFormat: Text.PlainText
        text: "INFO GROUPS"
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 1.1
      }

      ToggleRow {
        label: "STOCKS"
        value: root.dockStocksOn
        onToggled: root.applyOption("dockStocks", !root.dockStocksOn)
      }

      ToggleRow {
        label: "SYS INFO"
        value: root.dockSysOn
        onToggled: root.applyOption("dockSys", !root.dockSysOn)
      }

      ToggleRow {
        label: "MEDIA INFO"
        value: root.dockMediaOn
        onToggled: root.applyOption("dockMedia", !root.dockMediaOn)
      }

      ToggleRow {
        label: "WEATHER INFO"
        value: root.dockWeatherOn
        onToggled: root.applyOption("dockWeather", !root.dockWeatherOn)
      }

      ToggleRow {
        label: "DUST MOTES"
        value: root.dockDustOn
        onToggled: root.applyOption("dockDust", !root.dockDustOn)
      }

      ToggleRow {
        label: "CAVA"
        value: root.dockCavaOn
        onToggled: root.applyOption("dockCava", !root.dockCavaOn)
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: "Groups that are off are skipped when cycling. Media Info overlays the current track on cava while music plays; Dust Motes shows drifting specks in a narrow band; Cava shows the frequencies alone."
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }
    }
  }
  }

  // Version footer, pinned bottom-left of the settings pane.
  Text {
    id: versionFooter
    anchors.left: parent.left
    anchors.top: contentArea.bottom
    anchors.topMargin: 12
    visible: root.versionLabel !== ""
    textFormat: Text.PlainText
    text: root.versionLabel
    color: root.muted
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
    font.letterSpacing: 0.8
  }
}
