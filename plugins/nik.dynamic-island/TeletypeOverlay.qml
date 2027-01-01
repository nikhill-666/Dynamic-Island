import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons
import "WeatherModel.js" as WModel

// Small transparent bottom-left terminal ticker:
// - prints the newest unread live notification in MU/TH/UR teletype style
// - invisible when there are no unread notifications and no active greeting
// - greets on logon/shell start, system resume (logind PrepareForSleep false)
//   and screensaver dismissal (omarchy idle cycle cancelled by activity)
PanelWindow {
  id: root

  property var liveRows: []
  property bool locked: false
  property bool enabled: true

  // Ambient system-event inputs (from the island's media controller; battery
  // and weather are owned locally).
  property bool mediaPlaying: false
  property bool mediaHasMedia: false
  property string mediaTitle: ""
  property string mediaArtist: ""
  property string mediaIdentity: ""

  readonly property string home: Quickshell.env("HOME")
  readonly property string weatherJsonPath: home + "/.local/state/omarchy/settings/weather.json"
  property var weatherLocation: null
  property var weatherSnapshot: null
  property bool _weatherBaselineReady: false
  property string _skyDate: ""
  property int _sunriseMin: -1
  property int _sunsetMin: -1
  property bool _sunriseDone: false
  property bool _sunsetDone: false
  property bool _mediaWasPlaying: false
  property string _mediaLastKey: ""
  property string _lastBatteryMode: ""

  readonly property var batteryDevice: UPower.displayDevice
  readonly property bool batteryPresent: !!(batteryDevice && batteryDevice.isPresent)
  readonly property string batteryMode: {
    if (!root.batteryPresent) return "none"
    var st = root.batteryDevice.state
    if (st === UPowerDeviceState.Charging) return "charging"
    if (UPower.onBattery === true || st === UPowerDeviceState.Discharging) return "discharging"
    return "idle"
  }
  readonly property int batteryPercent: {
    if (!root.batteryPresent) return -1
    var v = Number(root.batteryDevice.percentage)
    return isFinite(v) ? Math.round(v * 100) : -1
  }
  readonly property string mediaKey: [String(root.mediaIdentity || ""),
    String(root.mediaTitle || ""), String(root.mediaArtist || "")].join("|")

  readonly property string muthurFont: Style.font.family
  readonly property color accent: Commons.Color.accent
  readonly property color warning: Commons.Color.warning
  readonly property color urgent: Commons.Color.urgent

  property string fullText: ""
  property int typedChars: 0
  property bool typing: false
  property bool showing: false
  property bool greetingActive: false
  property bool messageUrgent: false
  property bool cursorOn: true
  property string pendingGreeting: ""
  property var greetingQueue: []
  property string _rowSig: ""
  property bool _screensaverArmed: false

  property real glitchOffset: 0
  property real ghostRedX: 0
  property real ghostGreenX: 0
  property real glitchFlicker: 1
  readonly property bool glitching: Math.abs(root.ghostRedX) > 0.01
    || Math.abs(root.ghostGreenX) > 0.01 || Math.abs(root.glitchOffset) > 0.01
  readonly property color textColor: root.messageUrgent ? root.urgent : root.accent

  readonly property string visibleText: {
    var s = root.fullText.substring(0, Math.min(root.typedChars, root.fullText.length))
    return s + ((root.typing || root.cursorOn) ? "█" : " ")
  }

  readonly property var targetScreen: {
    var mon = Hyprland.focusedMonitor
    var screens = Quickshell.screens
    if (mon) {
      for (var i = 0; i < screens.length; i++)
        if (screens[i].name === mon.name) return screens[i]
    }
    return screens.length > 0 ? screens[0] : null
  }

  screen: root.targetScreen
  visible: root.enabled
  color: "transparent"
  implicitWidth: 860
  implicitHeight: 34
  anchors.left: true
  anchors.bottom: true
  margins.left: 34
  margins.bottom: 54
  exclusionMode: ExclusionMode.Ignore
  exclusiveZone: 0
  focusable: false
  WlrLayershell.namespace: "nik.dynamic-island.teletype"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  mask: Region {}

  function formatRow(row) {
    if (!row) return ""
    var app = String(row.app || row.source || "").trim()
    var summary = String(row.summary || "").trim()
    var body = String(row.body || "").trim()
    var text = summary
    if (body !== "" && body !== summary) text = text !== "" ? text + " — " + body : body
    if (text === "") text = row.redacted === true ? "REDACTED TRANSMISSION" : "INCOMING TRANSMISSION"
    var line = "MU/TH/UR // "
    if (app !== "") line += app.toUpperCase() + " :: "
    line += text
    return line.replace(/\s+/g, " ").trim()
  }

  function greetingFor(kind) {
    if (kind === "wake")
      return "MU/TH/UR 6000 // WAKE CYCLE COMPLETE. ALL SYSTEMS NOMINAL."
    if (kind === "screensaver")
      return "MU/TH/UR 6000 // WELCOME BACK, OPERATOR. INTERFACE 801 READY."
    return "MU/TH/UR 6000 // WELCOME BACK, OPERATOR. INTERFACE 801 ONLINE."
  }

  function announceGreeting(kind) {
    if (!root.enabled) return
    var text = root.greetingFor(String(kind || "logon"))
    if (root.locked) {
      root.pendingGreeting = text
      return
    }
    if (root.greetingActive) {
      root.greetingQueue = root.greetingQueue.concat([text])
      return
    }
    root.startGreeting(text)
  }

  function startEventMessage(text, urgent) {
    root.greetingActive = true
    root.messageUrgent = urgent === true
    root.fullText = String(text || "")
    root.typedChars = 0
    root.typing = root.fullText.length > 0
    root.showing = true
    root.cursorOn = true
    root.clearGlitch()
    greetingHoldTimer.stop()
    if (root.typing) typeTimer.restart()
    else {
      root.typing = false
      greetingHoldTimer.restart()
    }
  }

  function startGreeting(text) {
    root.startEventMessage(text, false)
  }

  function announceAmbient(text) {
    if (!root.enabled || !text) return
    if (root.locked) return
    var line = String(text)
    if (root.greetingActive) {
      if (root.greetingQueue.length < 4) {
        root.greetingQueue = root.greetingQueue.concat([line])
      }
      return
    }
    root.startEventMessage(line, false)
  }

  function startNotification(row) {
    root.greetingActive = false
    root.messageUrgent = Number(row && row.urgency || 0) >= 2
    root.fullText = root.formatRow(row)
    root.typedChars = 0
    root.typing = root.fullText.length > 0
    root.showing = true
    root.cursorOn = true
    root.clearGlitch()
    greetingHoldTimer.stop()
    if (root.typing) typeTimer.restart()
    else root.finishTyping()
  }

  function finishTyping() {
    typeTimer.stop()
    root.typing = false
    root.cursorOn = true
    if (root.greetingActive) greetingHoldTimer.restart()
  }

  function finishGreetingHold() {
    if (!root.greetingActive) return
    root.greetingActive = false
    if (root.greetingQueue.length > 0) {
      var next = root.greetingQueue[0]
      root.greetingQueue = root.greetingQueue.slice(1)
      root.startGreeting(next)
      return
    }
    root.hideMessage()
    root.syncNotifications(true)
  }

  function hideMessage() {
    typeTimer.stop()
    greetingHoldTimer.stop()
    root.typing = false
    root.greetingActive = false
    root.showing = false
    root.fullText = ""
    root.typedChars = 0
    root.cursorOn = true
    root.clearGlitch()
  }

  function syncNotifications(force) {
    if (root.locked) return
    var rows = Array.isArray(root.liveRows) ? root.liveRows : []
    if (rows.length === 0) {
      root._rowSig = ""
      if (!root.greetingActive) root.hideMessage()
      return
    }
    var row = rows[0]
    var sig = [String(row.key || ""), String(row.summary || ""), String(row.body || ""),
      String(row.urgency || 0), String(row.ts || 0)].join("|")
    if (root.greetingActive) return
    if (!force && sig === root._rowSig) return
    root._rowSig = sig
    root.startNotification(row)
  }

  function clearGlitch() {
    root.glitchOffset = 0
    root.ghostRedX = 0
    root.ghostGreenX = 0
    root.glitchFlicker = 1
  }

  function stateJson() {
    return JSON.stringify({ showing: root.showing, greeting: root.greetingActive,
      typing: root.typing, text: root.fullText, locked: root.locked,
      battery: root.batteryMode, weather: root.weatherSnapshot,
      mediaKey: root.mediaKey })
  }

  function pad2(n) {
    return n < 10 ? "0" + n : String(n)
  }

  function todayKey() {
    var d = new Date()
    return d.getFullYear() + "-" + pad2(d.getMonth() + 1) + "-" + pad2(d.getDate())
  }

  function minutesNow() {
    var d = new Date()
    return d.getHours() * 60 + d.getMinutes()
  }

  function toMinutes(hhmm) {
    var m = String(hhmm || "").match(/^(\d{1,2}):(\d{2})$/)
    if (!m) return -1
    var h = Number(m[1])
    var mm = Number(m[2])
    if (!isFinite(h) || !isFinite(mm) || h < 0 || h > 23 || mm < 0 || mm > 59) return -1
    return h * 60 + mm
  }

  function formatMinutes(mins) {
    if (mins < 0) return ""
    return pad2(Math.floor(mins / 60)) + ":" + pad2(mins % 60)
  }

  function evaluateBattery() {
    var mode = root.batteryMode
    if (root._lastBatteryMode === "") {
      root._lastBatteryMode = mode
      return
    }
    if (mode === root._lastBatteryMode) return
    root._lastBatteryMode = mode
    if (!root.enabled || root.locked) return
    var pct = root.batteryPercent >= 0 ? " — " + root.batteryPercent + "%" : ""
    if (mode === "charging")
      root.announceAmbient("POWER // CHARGING STARTED" + pct)
    else if (mode === "discharging")
      root.announceAmbient("POWER // ON BATTERY — DISCHARGING" + pct)
  }

  function mediaText() {
    var title = String(root.mediaTitle || "").trim()
    var artist = String(root.mediaArtist || "").trim()
    var ident = String(root.mediaIdentity || "").trim()
    var parts = []
    if (title !== "" && artist !== "") parts.push(title + " — " + artist)
    else if (title !== "") parts.push(title)
    else if (artist !== "") parts.push(artist)
    if (ident !== "") parts.push("[" + ident + "]")
    return parts.join(" ").replace(/\s+/g, " ").trim()
  }

  function evaluateMedia() {
    var playing = root.mediaPlaying === true && root.mediaHasMedia === true
    if (!playing) {
      root._mediaWasPlaying = false
      return
    }
    var key = root.mediaKey
    var wasPlaying = root._mediaWasPlaying
    var keyChanged = key !== root._mediaLastKey
    if (wasPlaying && !keyChanged) return
    root._mediaWasPlaying = true
    root._mediaLastKey = key
    if (root.locked) return
    var desc = root.mediaText()
    if (desc === "") return
    if (!wasPlaying)
      root.announceAmbient("MEDIA // PLAYING — " + desc)
    else if (keyChanged)
      root.announceAmbient("MEDIA // CHANGED — " + desc)
  }

  function fetchWeather() {
    if (weatherProc.running) return
    var loc = root.weatherLocation
    if (!loc || loc.latitude === null || loc.longitude === null) return
    var url = WModel.forecastUrl(loc.latitude, loc.longitude)
    if (!url) return
    weatherProc.command = WModel.cappedCurl(url, 10, WModel.MAX_FORECAST_BYTES)
    weatherProc.running = true
  }

  function applySkyTimes(parsed) {
    if (!parsed) return
    var sr = root.toMinutes(parsed.sunrise)
    var ss = root.toMinutes(parsed.sunset)
    if (sr >= 0) root._sunriseMin = sr
    if (ss >= 0) root._sunsetMin = ss
    var dayKey = parsed.days && parsed.days.length && parsed.days[0].date
      ? String(parsed.days[0].date) : root.todayKey()
    if (dayKey !== root._skyDate) {
      root._skyDate = dayKey
      root._sunriseDone = false
      root._sunsetDone = false
      var now = root.minutesNow()
      if (root._sunriseMin >= 0 && now >= root._sunriseMin) root._sunriseDone = true
      if (root._sunsetMin >= 0 && now >= root._sunsetMin) root._sunsetDone = true
    }
  }

  function handleWeatherForecast(raw) {
    var parsed = WModel.parseForecast(raw)
    if (!parsed || !parsed.current) {
      weatherRetryTimer.restart()
      return
    }
    root.applySkyTimes(parsed)
    var cur = parsed.current
    var temp = cur.temperature
    var cond = String(cur.condition || "").trim()
    var code = cur.code
    if (root._weatherBaselineReady) {
      var prev = root.weatherSnapshot || {}
      var tempChanged = temp !== null && prev.temp !== undefined && prev.temp !== null
        && Number(temp) !== Number(prev.temp)
      var condChanged = (prev.cond !== undefined && String(prev.cond) !== cond)
        || (prev.code !== undefined && prev.code !== null && code !== null
          && prev.code !== undefined && prev.code !== code)
      if (tempChanged || condChanged) root.announceWeatherChange(prev, cur)
    }
    root.weatherSnapshot = { temp: temp, cond: cond, code: code }
    root._weatherBaselineReady = true
  }

  function announceWeatherChange(prev, cur) {
    var loc = root.weatherLocation && root.weatherLocation.name
      ? String(root.weatherLocation.name).toUpperCase() : "LOCAL"
    var oldTemp = prev.temp
    var newTemp = cur.temperature
    var oldCond = String(prev.cond || "").toUpperCase()
    var newCond = String(cur.condition || "").toUpperCase()
    var text = "WEATHER UPDATE // " + loc + ": "
    var tempChanged = oldTemp !== null && oldTemp !== undefined
      && newTemp !== null && Number(oldTemp) !== Number(newTemp)
    var condChanged = oldCond !== newCond
    if (tempChanged && condChanged)
      text += oldTemp + "°C " + oldCond + " → " + newTemp + "°C " + newCond
    else if (tempChanged)
      text += oldTemp + "°C → " + newTemp + "°C (" + newCond + ")"
    else
      text += oldCond + " → " + newCond + " (" + newTemp + "°C)"
    root.announceAmbient(text)
  }

  function checkSky() {
    if (!root._weatherBaselineReady || root._skyDate === "") {
      if (!weatherProc.running && root.weatherLocation) root.fetchWeather()
      return
    }
    var today = root.todayKey()
    if (today !== root._skyDate) {
      if (!weatherProc.running) root.fetchWeather()
      return
    }
    var now = root.minutesNow()
    var loc = root.weatherLocation && root.weatherLocation.name
      ? String(root.weatherLocation.name).toUpperCase() : "LOCAL"
    if (root._sunriseMin >= 0 && !root._sunriseDone && now >= root._sunriseMin) {
      root._sunriseDone = true
      if (now - root._sunriseMin <= 15)
        root.announceAmbient("SOLAR EVENT // SUNRISE — " + loc + " " + root.formatMinutes(root._sunriseMin))
    }
    if (root._sunsetMin >= 0 && !root._sunsetDone && now >= root._sunsetMin) {
      root._sunsetDone = true
      if (now - root._sunsetMin <= 15)
        root.announceAmbient("SOLAR EVENT // SUNSET — " + loc + " " + root.formatMinutes(root._sunsetMin))
    }
  }

  function onWakeLine(line) {
    var s = String(line || "")
    if (s.indexOf("boolean false") !== -1) root.announceGreeting("wake")
  }

  function onShellLogLine(line) {
    var s = String(line || "")
    if (s.indexOf("process-start: screensaver ") !== -1) {
      root._screensaverArmed = true
      return
    }
    if (s.indexOf("idle-cycle-cancel:") !== -1) {
      var armed = root._screensaverArmed
      root._screensaverArmed = false
      if (armed && (s.indexOf("idle-cycle-cancel: activity") !== -1
          || s.indexOf("idle-cycle-cancel: screensaver-dismissed") !== -1))
        root.announceGreeting("screensaver")
    }
  }

  onLockedChanged: {
    if (root.locked) {
      root.pendingGreeting = ""
      root.greetingQueue = []
      root.hideMessage()
      root._rowSig = ""
      root._screensaverArmed = false
    } else if (root.pendingGreeting !== "") {
      var text = root.pendingGreeting
      root.pendingGreeting = ""
      root.startGreeting(text)
    } else {
      root.syncNotifications(true)
    }
  }

  onLiveRowsChanged: root.syncNotifications(false)
  onBatteryModeChanged: root.evaluateBattery()
  onMediaPlayingChanged: root.evaluateMedia()
  onMediaHasMediaChanged: root.evaluateMedia()
  onMediaTitleChanged: root.evaluateMedia()
  onMediaArtistChanged: root.evaluateMedia()
  onMediaIdentityChanged: root.evaluateMedia()

  Component.onCompleted: {
    root._lastBatteryMode = root.batteryMode
    root._mediaWasPlaying = root.mediaPlaying === true && root.mediaHasMedia === true
    root._mediaLastKey = root.mediaKey
    if (weatherConfigFile.path !== "") weatherConfigFile.reload()
    weatherPollTimer.restart()
    startupGreetingTimer.restart()
  }

  FileView {
    id: weatherConfigFile
    path: root.weatherJsonPath
    printErrors: false
    onLoaded: {
      root.weatherLocation = WModel.parseWeatherJson(text())
      if (root.weatherLocation) root.fetchWeather()
    }
    onLoadFailed: root.weatherLocation = null
  }

  Process {
    id: weatherProc
    running: false
    command: ["true"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.handleWeatherForecast(text)
    }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(code) {
      if (code !== 0) weatherRetryTimer.restart()
    }
  }

  Timer {
    id: weatherPollTimer
    interval: 600000
    repeat: true
    running: false
    onTriggered: if (root.enabled) root.fetchWeather()
  }

  Timer {
    id: weatherRetryTimer
    interval: 60000
    repeat: false
    onTriggered: if (root.enabled) root.fetchWeather()
  }

  Timer {
    id: skyCheckTimer
    interval: 30000
    repeat: true
    running: root.enabled
    onTriggered: root.checkSky()
  }

  Timer {
    id: startupGreetingTimer
    interval: 1600
    repeat: false
    onTriggered: root.announceGreeting("logon")
  }

  Timer {
    id: typeTimer
    interval: 24
    repeat: true
    running: false
    onTriggered: {
      if (root.typedChars >= root.fullText.length) {
        root.finishTyping()
        return
      }
      root.typedChars = Math.min(root.fullText.length, root.typedChars + 1)
      if (root.typedChars >= root.fullText.length) root.finishTyping()
    }
  }

  Timer {
    id: greetingHoldTimer
    interval: 3200
    repeat: false
    running: false
    onTriggered: root.finishGreetingHold()
  }

  Timer {
    id: cursorTimer
    interval: 480
    repeat: true
    running: root.showing && !root.typing
    onTriggered: root.cursorOn = !root.cursorOn
  }

  Timer {
    id: glitchTimer
    interval: 48
    repeat: true
    running: root.showing && !Style.reduceMotion
    onTriggered: {
      if (Math.random() < (root.typing ? 0.16 : 0.055)) {
        root.glitchOffset = (Math.random() * 2 - 1) * 1.5
        root.ghostRedX = 1.3 + Math.random() * 2.0
        root.ghostGreenX = -(1.1 + Math.random() * 1.5)
        root.glitchFlicker = Math.random() < 0.28 ? 0.78 : 1.0
      } else {
        root.clearGlitch()
      }
    }
  }

  // System resume signal from logind.
  Process {
    id: sleepMonitor
    command: ["dbus-monitor", "--system",
      "type='signal',sender='org.freedesktop.login1',interface='org.freedesktop.login1.Manager',member='PrepareForSleep'"]
    running: root.enabled
    stdout: SplitParser {
      onRead: data => root.onWakeLine(data)
    }
    onExited: sleepRestartTimer.restart()
  }

  Timer {
    id: sleepRestartTimer
    interval: 2500
    repeat: false
    onTriggered: if (root.enabled && !sleepMonitor.running) sleepMonitor.running = true
  }

  // Idle service screensaver lifecycle logs from the running shell.
  Process {
    id: idleLogMonitor
    command: ["env", "SYSTEMD_COLORS=0", "journalctl", "--user", "-f", "-n", "0", "-o", "cat", "-t", "omarchy-shell"]
    running: root.enabled
    stdout: SplitParser {
      onRead: data => root.onShellLogLine(data)
    }
    onExited: idleLogRestartTimer.restart()
  }

  Timer {
    id: idleLogRestartTimer
    interval: 2500
    repeat: false
    onTriggered: if (root.enabled && !idleLogMonitor.running) idleLogMonitor.running = true
  }

  Item {
    id: content
    anchors.fill: parent
    opacity: root.showing ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 140 } }

    Text {
      id: bodyHalo
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: root.visibleText
      color: root.textColor
      opacity: 0.62
      font.family: root.muthurFont
      font.pixelSize: Style.font.heading
      font.letterSpacing: 0.7
      wrapMode: Text.NoWrap
      elide: Text.ElideRight
      maximumLineCount: 1
      layer.enabled: root.showing
      layer.smooth: true
      layer.effect: MultiEffect {
        blurEnabled: true
        blur: 0.9
        blurMax: 20
        saturation: 0.35
      }
    }

    Text {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: root.visibleText
      color: root.urgent
      opacity: root.glitching ? 0.42 : 0
      font.family: root.muthurFont
      font.pixelSize: Style.font.heading
      font.letterSpacing: 0.7
      wrapMode: Text.NoWrap
      elide: Text.ElideRight
      maximumLineCount: 1
      renderType: Text.NativeRendering
      transform: Translate { x: root.ghostRedX }
      Behavior on opacity { NumberAnimation { duration: 35 } }
    }

    Text {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: root.visibleText
      color: root.warning
      opacity: root.glitching ? 0.32 : 0
      font.family: root.muthurFont
      font.pixelSize: Style.font.heading
      font.letterSpacing: 0.7
      wrapMode: Text.NoWrap
      elide: Text.ElideRight
      maximumLineCount: 1
      renderType: Text.NativeRendering
      transform: Translate { x: root.ghostGreenX }
      Behavior on opacity { NumberAnimation { duration: 35 } }
    }

    Text {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: root.visibleText
      color: root.textColor
      opacity: root.glitchFlicker
      font.family: root.muthurFont
      font.pixelSize: Style.font.heading
      font.letterSpacing: 0.7
      wrapMode: Text.NoWrap
      elide: Text.ElideRight
      maximumLineCount: 1
      renderType: Text.NativeRendering
      transform: Translate { x: root.glitchOffset }
      Behavior on opacity { NumberAnimation { duration: 30 } }
    }
  }
}
