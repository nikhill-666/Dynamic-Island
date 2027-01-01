import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import "WeatherModel.js" as WModel
import "arch"
import "weyland"

// Inline weather panel for the island. It reads the same widget settings and
// Open-Meteo forecast as the omaweather bar chip (Model.js and ForecastChart
// are shared from that plugin), falling back to Omarchy's weather.json.
Item {
  id: root

  property bool active: false
  // Live width of the island surface (may be wider than this view when the
  // chip row needs more room), so the arch can centre on the panel's actual
  // right-hand space rather than just the radar column.
  property real surfaceWidth: 0
  property var settings: ({})
  property var bar: null
  property var radarSettings: ({})
  property string radarWidgetId: "eduardodallecort.weather-radar"
  property var alertsSettings: ({})
  property string fontFamily: Style.font.family
  property bool showDividers: true
  property real viewLat: NaN
  property real viewLon: NaN

  readonly property string home: Quickshell.env("HOME")
  readonly property string weatherJsonPath: home + "/.local/state/omarchy/settings/weather.json"
  readonly property string locationName: WModel.clampLocation(String(settings.location || ""))
  readonly property var locationLatitude: settings.latitude === undefined ? null : settings.latitude
  readonly property var locationLongitude: settings.longitude === undefined ? null : settings.longitude
  readonly property int refreshMinutes: {
    var n = parseInt(settings.refreshMinutes, 10)
    return isFinite(n) ? Math.max(1, Math.min(120, n)) : 15
  }

  readonly property color fg: Commons.Color.popups.text
  readonly property color muted: Util.alpha(Commons.Color.popups.text, 0.52)
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: Commons.Color.urgent
  readonly property string emojiFont: "Noto Color Emoji"

  property var defaultLocation: null
  property bool weatherFileResolved: false
  property var forecast: null
  property bool fetching: false
  property bool failed: false
  property int retries: 0
  property double lastFetchMs: 0
  property real resolvedLatitude: NaN
  property real resolvedLongitude: NaN

  // Severe weather warnings from the Met Office (nik.weather-alerts).
  readonly property int alertsRefreshMinutes: {
    var n = parseInt(alertsSettings ? alertsSettings.refreshMinutes : 5, 10)
    return isFinite(n) ? Math.max(1, Math.min(60, n)) : 5
  }
  property bool alertsOk: false
  property string alertsError: ""
  property string alertsFeedUpdated: ""
  property int alertsCount: 0
  property string alertsMaxLevel: "YELLOW"
  property var warnings: []
  property bool alertsLoading: false
  property double lastAlertsFetch: 0
  readonly property bool alertsHasWarnings: alertsOk && alertsCount > 0

  readonly property var current: forecast && forecast.current ? forecast.current : null
  readonly property var today: forecast && forecast.days && forecast.days.length > 0 ? forecast.days[0] : null
  readonly property string displayLocation: {
    if (locationName !== "") return locationName
    if (defaultLocation && defaultLocation.name) return defaultLocation.name
    return ""
  }

  readonly property real archSize: 200
  readonly property real weylandBadgeSize: 220
  readonly property real weylandBadgeOpacity: 0.28
  readonly property real logoPad: 14

  implicitWidth: 384 + 16 + 288
  implicitHeight: Math.max(leftColumn.implicitHeight,
    radarSection.implicitHeight
      + Math.max(archLogo.implicitHeight, weylandBadge.implicitHeight)
      + logoPad * 2)

  // Where this view's right edge sits in its own coordinates: the surface is
  // wider than the weather content when the chip row is the wider of the two,
  // and panelLoader centres the content inside it, leaving an equal overhang
  // on both sides. Measure the right one from the surface's right edge.
  readonly property real panelRightEdge: {
    if (!(surfaceWidth > 0)) return implicitWidth
    var panelW = implicitWidth + 32
    var loadedX = Math.round((surfaceWidth - panelW) / 2) + 16
    return surfaceWidth - loadedX
  }
  // Centre of the open right-hand area: from the vertical divider to the
  // panel's right edge.
  readonly property real weylandCentreX: (384 + 8 + panelRightEdge) / 2

  onActiveChanged: {
    if (active) {
      refreshTimer.restart()
      if (!forecast || Date.now() - lastFetchMs > refreshMinutes * 60000) refresh()
    } else {
      refreshTimer.stop()
    }
  }
  Component.onCompleted: {
    weatherFile.reload()
    if (active) {
      refreshTimer.restart()
      refresh()
    }
  }

  function refresh() {
    if (fetching) return
    retries = 0
    failed = false
    startForecast()
  }

  function startForecast() {
    var lat = WModel.parseCoordinate(root.locationLatitude)
    var lon = WModel.parseCoordinate(root.locationLongitude)
    if (lat !== null && lon !== null) {
      fetchForecast(lat, lon)
      return
    }
    if (isFinite(root.resolvedLatitude) && isFinite(root.resolvedLongitude)) {
      fetchForecast(root.resolvedLatitude, root.resolvedLongitude)
      return
    }
    if (root.defaultLocation) {
      fetchForecast(root.defaultLocation.latitude, root.defaultLocation.longitude)
      return
    }
    if (root.locationName !== "") {
      geocodeProc.command = WModel.cappedCurl(WModel.geocodeUrl(root.locationName, String(Qt.locale().name || "en")), 5, 16384)
      geocodeProc.running = true
      root.fetching = true
      return
    }
    if (!root.weatherFileResolved) return
    fetchForecast(-26.22861, -52.67056)
  }

  function fetchForecast(latitude, longitude) {
    if (isFinite(Number(latitude)) && isFinite(Number(longitude))) {
      root.viewLat = Number(latitude)
      root.viewLon = Number(longitude)
    }
    var url = WModel.forecastUrl(latitude, longitude)
    if (!url) {
      fetching = false
      failed = true
      return
    }
    fetching = true
    failed = false
    if (forecastProc.running) {
      forecastProc.running = false
      Qt.callLater(function() { forecastProc.command = WModel.cappedCurl(url, 10, WModel.MAX_FORECAST_BYTES); forecastProc.running = true })
    } else {
      forecastProc.command = WModel.cappedCurl(url, 10, WModel.MAX_FORECAST_BYTES)
      forecastProc.running = true
    }
  }

  function scheduleRetry() {
    fetching = false
    if (retries < 2) {
      retries++
      retryTimer.restart()
    } else {
      failed = true
    }
  }

  function timeRange(evt) {
    if (!evt) return ""
    if (evt.allDay) return "ALL DAY"
    var start = formatClockTime(evt.startTime || "")
    var end = formatClockTime(evt.endTime || "")
    return end !== "" ? start + " – " + end : start
  }

  function formatClockTime(value) {
    var text = String(value || "")
    var m = /^(\d{1,2}):(\d{2})$/.exec(text)
    if (!m) return text
    var h = parseInt(m[1], 10)
    if (h < 0 || h > 23) return text
    return String(h % 12 || 12) + ":" + m[2] + (h < 12 ? " AM" : " PM")
  }

  function alertLevelOrder(level) {
    switch (String(level).toUpperCase()) {
      case "RED": return 3
      case "AMBER": return 2
      case "YELLOW": return 1
      default: return 0
    }
  }

  function alertLevelColor(level) {
    switch (alertLevelOrder(level)) {
      case 3: return Commons.Color.urgent
      case 2: return Commons.Color.warning
      case 1: return Commons.Color.accent
      default: return muted
    }
  }

  function warningHeadline(w) {
    return String(w && w.headline || "").trim()
  }

  function warningTypes(w) {
    var t = (w && w.weatherType) || []
    return (t.join(", ") || "severe weather").toLowerCase()
  }

  function warningRegions(w) {
    var r = (w && w.regions) || []
    if (r.length > 3) return r.slice(0, 3).join(", ") + " +" + (r.length - 3) + " more"
    return r.join(", ")
  }

  function pad2(n) {
    return n < 10 ? "0" + n : String(n)
  }

  function formatWarningFromTo(from, to) {
    var d = new Date(String(from))
    if (isNaN(d.getTime())) d = new Date(String(from).replace(" ", "T") + "Z")
    if (isNaN(d.getTime())) return ""
    var dims = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    var months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    function fmt(date) {
      return dims[date.getDay()] + " " + date.getDate() + " " + months[date.getMonth()]
        + " " + pad2(date.getHours()) + ":" + pad2(date.getMinutes())
    }
    var t = fmt(d)
    var e = new Date(String(to))
    if (!isNaN(e.getTime()) && e.getTime() > d.getTime()) {
      if (e.getDate() === d.getDate() && e.getMonth() === d.getMonth()) {
        t += " → " + pad2(e.getHours()) + ":" + pad2(e.getMinutes())
      } else {
        t += " → " + fmt(e)
      }
    }
    return t
  }

  FileView {
    id: weatherFile
    path: root.weatherJsonPath
    watchChanges: true
    printErrors: false
    onLoaded: {
      var parsed = WModel.parseWeatherJson(text())
      root.defaultLocation = parsed
      root.weatherFileResolved = true
      if (root.active && !root.forecast && !root.fetching) root.refresh()
    }
    onLoadFailed: function(error) {
      root.defaultLocation = null
      root.weatherFileResolved = true
      if (root.active && !root.forecast && !root.fetching) root.refresh()
    }
    onFileChanged: reload()
  }


  Timer {
    id: refreshTimer
    interval: root.refreshMinutes * 60 * 1000
    repeat: true
    running: false
    onTriggered: if (root.active) root.refresh()
  }

  Timer {
    id: retryTimer
    interval: 2500
    repeat: false
    onTriggered: root.startForecast()
  }

  Process {
    id: geocodeProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var results = WModel.parseGeocodingResults(text)
        if (!results.length) {
          root.fetching = false
          root.failed = true
          return
        }
        root.resolvedLatitude = results[0].latitude
        root.resolvedLongitude = results[0].longitude
        root.fetchForecast(results[0].latitude, results[0].longitude)
      }
    }
    onExited: function(code) { if (code !== 0 && root.fetching) { root.fetching = false; root.failed = true } }
  }

  Process {
    id: forecastProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (!WModel.withinByteCap(text, WModel.MAX_FORECAST_BYTES)) {
          root.scheduleRetry()
          return
        }
        var parsed = WModel.parseForecast(text)
        if (!parsed) {
          root.scheduleRetry()
          return
        }
        root.forecast = parsed
        root.fetching = false
        root.failed = false
        root.retries = 0
        root.lastFetchMs = Date.now()
      }
    }
    onExited: function(code) {
      if (code !== 0 && root.fetching) root.scheduleRetry()
    }
  }



  component StatChip: Rectangle {
    id: stat
    property string label: ""
    property string value: ""
    width: (parent.width - parent.spacing * 2) / 3
    height: 42
    radius: 10
    color: Util.alpha(root.fg, 0.045)
    border.width: 1
    border.color: Util.alpha(root.fg, 0.08)
    Column {
      anchors.centerIn: parent
      spacing: 1
      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        textFormat: Text.PlainText
        text: stat.label
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 0.9
      }
      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        textFormat: Text.PlainText
        text: stat.value
        color: root.fg
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.letterSpacing: 0.3
      }
    }
  }

  component DayTile: Rectangle {
    id: dayTile
    property var day: null
    property int dayIndex: 0
    width: (parent.width - parent.spacing * 2) / 3
    height: 86
    radius: 12
    color: Util.alpha(root.fg, 0.045)
    border.width: 1
    border.color: Util.alpha(root.fg, 0.08)
    Column {
      anchors.fill: parent
      anchors.margins: 9
      spacing: 3
      Item {
        width: parent.width
        height: 16
        Text {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: dayTile.dayIndex === 0 ? "TODAY" : String(dayTile.day ? dayTile.day.label : "")
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 1.0
        }
        Text {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: dayTile.day ? dayTile.day.emoji : ""
          font.family: root.emojiFont
          font.pixelSize: Style.font.body
        }
      }
      Row {
        spacing: 5
        Text {
          textFormat: Text.PlainText
          text: dayTile.day && dayTile.day.max !== null ? dayTile.day.max + "°" : "—"
          color: root.fg
          font.family: root.fontFamily
          font.pixelSize: Style.font.title
        }
        Text {
          anchors.baseline: parent.children[0].baseline
          textFormat: Text.PlainText
          text: dayTile.day && dayTile.day.min !== null ? dayTile.day.min + "°" : ""
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
        }
      }
      Text {
        textFormat: Text.PlainText
        text: dayTile.day && dayTile.day.precip !== null ? "☂ " + dayTile.day.precip + "%" : ""
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 0.4
      }
    }
  }

  Column {
    id: leftColumn
    x: 0
    y: 0
    width: 384
    spacing: 12

    // Loading / error state
    Item {
      visible: !root.forecast
      width: parent.width
      height: 110
      Column {
        anchors.centerIn: parent
        spacing: 6
        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: root.failed ? "COULDN'T REACH OPEN-METEO" : "FETCHING FORECAST…"
          color: root.failed ? root.urgent : root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 1.0
        }
        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          visible: root.failed
          textFormat: Text.PlainText
          text: "TAP TO RETRY"
          color: root.fg
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 0.8
        }
      }
      MouseArea {
        anchors.fill: parent
        enabled: root.failed
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.refresh()
      }
    }

    // Current conditions hero
    Item {
      visible: root.forecast !== null
      width: parent.width
      height: 66
      Row {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: 10
        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.current ? root.current.emoji : ""
          font.family: root.emojiFont
          font.pixelSize: Style.font.displayLarge
        }
        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.current && root.current.temperature !== null ? root.current.temperature + "°" : "—"
          color: root.fg
          font.family: root.fontFamily
          font.pixelSize: Style.font.displayLarge
          font.letterSpacing: -0.5
        }
        Column {
          anchors.verticalCenter: parent.verticalCenter
          spacing: 2
          Text {
            textFormat: Text.PlainText
            text: root.current ? String(root.current.condition).toUpperCase() : ""
            color: root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            font.letterSpacing: 0.6
          }
          Text {
            textFormat: Text.PlainText
            text: root.displayLocation !== "" ? root.displayLocation.toUpperCase() : ""
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 1.0
          }
        }
      }
      Column {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2
        Text {
          anchors.right: parent.right
          textFormat: Text.PlainText
          text: root.today ? "H " + (root.today.max !== null ? root.today.max + "°" : "—") + "  L " + (root.today.min !== null ? root.today.min + "°" : "—") : ""
          color: root.fg
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          font.letterSpacing: 0.4
        }
        Text {
          anchors.right: parent.right
          textFormat: Text.PlainText
          text: root.current && root.current.apparent !== null ? "FEELS " + root.current.apparent + "°" : ""
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 0.7
        }
      }
    }

    // Hourly / 3-day forecast curve
    Rectangle {
      visible: root.forecast !== null
      width: parent.width
      height: 150
      radius: 12
      color: Util.alpha(root.fg, 0.035)
      border.width: 1
      border.color: Util.alpha(root.fg, 0.08)
      clip: true

      WeatherChart {
        anchors.fill: parent
        anchors.margins: 6
        visible: root.forecast !== null
        hours: root.forecast ? root.forecast.hours : []
        days: root.forecast ? root.forecast.days : []
        foreground: root.fg
        accent: root.accent
        nowColor: Commons.Color.warning
        fontFamily: root.fontFamily
        currentTime: root.current ? root.current.time : ""
      }
    }

    // Stats
    Row {
      visible: root.forecast !== null
      width: parent.width
      spacing: 8
      StatChip {
        label: "HUMIDITY"
        value: root.current && root.current.humidity !== null ? root.current.humidity + "%" : "—"
      }
      StatChip {
        label: "WIND"
        value: root.current && root.current.wind !== null ? root.current.wind + " km/h" : "—"
      }
      StatChip {
        label: "SUN"
        value: root.forecast && root.forecast.sunrise ? "↑" + root.forecast.sunrise + " ↓" + root.forecast.sunset : "—"
      }
    }

    // 3-day strip
    Row {
      visible: root.forecast !== null
      width: parent.width
      spacing: 8
      Repeater {
        model: root.forecast ? root.forecast.days : []
        delegate: DayTile {
          required property var modelData
          required property int index
          day: modelData
          dayIndex: index
        }
      }
    }

    // Severe weather warnings (Met Office NSWWS / nik.weather-alerts)
    Rectangle {
      width: parent.width
      height: 1
      visible: root.showDividers
      color: Util.alpha(root.fg, 0.10)
    }

    Item {
      width: parent.width
      height: 18

      Row {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: 6
        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.alertsHasWarnings ? "󰼸" : "󰖉"
          color: root.alertsHasWarnings ? root.alertLevelColor(root.alertsMaxLevel) : root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
        }
        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: "WEATHER ALERTS"
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 1.1
        }
      }

      Text {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.alertsLoading && root.lastAlertsFetch === 0
          ? "UPDATING…"
          : (!root.alertsOk && root.alertsError !== "" ? "UNAVAILABLE"
          : (root.alertsHasWarnings
            ? root.alertsMaxLevel + " · " + root.alertsCount
            : "CLEAR"))
        color: root.alertsHasWarnings
          ? root.alertLevelColor(root.alertsMaxLevel)
          : root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 0.8
        font.bold: root.alertsHasWarnings
      }
    }

    Text {
      visible: !root.alertsOk && root.alertsError !== ""
      width: parent.width
      textFormat: Text.PlainText
      text: "Weather alerts unavailable: " + root.alertsError
      color: root.urgent
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      wrapMode: Text.WordWrap
    }

    Text {
      visible: root.lastAlertsFetch === 0 && root.alertsLoading
      width: parent.width
      textFormat: Text.PlainText
      text: "CHECKING MET OFFICE WARNINGS…"
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.letterSpacing: 0.8
    }

    Row {
      visible: root.alertsOk && !root.alertsHasWarnings && root.lastAlertsFetch > 0
      width: parent.width
      spacing: 6
      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "󰄬"
        color: root.accent
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }
      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "No active Met Office weather warnings."
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }
    }

    // Active warnings: scrollable cards capped so the panel stays on screen.
    Item {
      visible: root.alertsHasWarnings
      width: parent.width
      implicitHeight: Math.min(warningCards.implicitHeight, 220)
      height: implicitHeight

      Flickable {
        id: warningFlick
        anchors.fill: parent
        anchors.rightMargin: 6
        contentWidth: width
        contentHeight: warningCards.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
          id: warningCards
          width: warningFlick.width
          spacing: 8

          Repeater {
            model: root.warnings
            delegate: Column {
              required property var modelData
              width: warningCards.width
              spacing: 4

              Row {
                width: parent.width
                spacing: 7

                Rectangle {
                  anchors.verticalCenter: parent.verticalCenter
                  width: 58
                  height: 16
                  radius: 4
                  color: root.alertLevelColor(modelData.level)
                  Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: String(modelData.level || "YELLOW")
                    color: Commons.Color.background
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }
                }

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  width: parent.width - 65
                  textFormat: Text.PlainText
                  text: root.warningTypes(modelData)
                  color: root.muted
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                }
              }

              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: root.warningHeadline(modelData)
                color: root.fg
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.bold: true
                wrapMode: Text.WordWrap
              }

              Text {
                visible: root.warningRegions(modelData) !== ""
                width: parent.width
                textFormat: Text.PlainText
                text: "Affects: " + root.warningRegions(modelData)
                color: root.muted
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                wrapMode: Text.WordWrap
              }

              Text {
                visible: root.formatWarningFromTo(modelData.from, modelData.to) !== ""
                width: parent.width
                textFormat: Text.PlainText
                text: "Valid: " + root.formatWarningFromTo(modelData.from, modelData.to)
                color: root.muted
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                wrapMode: Text.WordWrap
              }

              Column {
                visible: (modelData.whatToExpect || []).length > 0
                width: parent.width
                spacing: 1
                Repeater {
                  model: (modelData.whatToExpect || []).slice(0, 5)
                  delegate: Text {
                    required property var modelData
                    width: parent.width
                    textFormat: Text.PlainText
                    text: "• " + String(modelData).substring(0, 150)
                    color: root.muted
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    wrapMode: Text.WordWrap
                  }
                }
              }

              Rectangle {
                width: parent.width
                height: 1
                color: Util.alpha(root.fg, 0.09)
              }
            }
          }
        }
      }

      Rectangle {
        visible: warningFlick.contentHeight > warningFlick.height && warningFlick.height > 0
        anchors.right: parent.right
        width: 2
        radius: 1
        height: Math.max(12, warningFlick.height * warningFlick.height / Math.max(1, warningFlick.contentHeight))
        y: warningFlick.visibleArea.yPosition * warningFlick.height
        color: Util.alpha(root.fg, 0.20)
      }
    }

    // Impact x likelihood risk matrix (ticks active warnings)
    Column {
      visible: root.alertsOk && root.alertsHasWarnings
      width: parent.width
      spacing: 4

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: "Weight of the warning — impact × likelihood (ticked = active warning)"
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }

      Item {
        width: parent.width
        implicitHeight: alertMatrix.implicitHeight
        height: implicitHeight

        RiskMatrix {
          id: alertMatrix
          anchors.left: parent.left
          warnings: root.warnings
          foreground: root.fg
          fontFamily: root.fontFamily
        }

        Column {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: 5

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: "RISK"
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
          }

          Repeater {
            model: 4
            delegate: Row {
              required property int index
              width: 64
              spacing: 4
              anchors.horizontalCenter: parent.horizontalCenter
              Rectangle {
                width: 8
                height: 8
                radius: 2
                anchors.verticalCenter: parent.verticalCenter
                color: index === 0 ? Util.alpha(root.fg, 0.12) : alertMatrix.grid[0][index]
              }
              Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: ["None", "Low", "Medium", "High"][index]
                color: root.muted
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }
            }
          }
        }
      }
    }

    Text {
      visible: root.alertsFeedUpdated !== ""
      width: parent.width
      textFormat: Text.PlainText
      text: "Met Office NSWWS · feed updated " + root.alertsFeedUpdated
      color: Util.alpha(root.fg, 0.28)
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
    }
  }

  Rectangle {
    x: 384 + 8
    y: 0
    width: 1
    height: root.implicitHeight
    visible: root.showDividers
    color: Util.alpha(root.fg, 0.10)
  }

  // Right column: radar at the top, a faint static Weyland-Yutani badge
  // backdrop with the spinning Arch wireframe layered over it.
  Item {
    id: rightColumn
    x: 384 + 16
    y: 0
    width: 288
    height: root.implicitHeight

    RadarView {
      id: radarSection
      x: 0
      y: 0
      width: parent.width
      active: root.active
      bar: root.bar
      settings: root.radarSettings
      settingsWidgetId: root.radarWidgetId
      latitude: root.viewLat
      longitude: root.viewLon
      locationName: root.displayLocation
      fontFamily: root.fontFamily
    }

    Item {
      id: weylandSlot
      anchors.top: radarSection.bottom
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom

      WeylandBadge {
        id: weylandBadge
        anchors.verticalCenter: parent.verticalCenter
        x: root.weylandCentreX - rightColumn.x - width / 2
        width: root.weylandBadgeSize
        height: Math.round(width * 192 / 380)
        opacity: root.weylandBadgeOpacity
        active: root.active
      }

      ArchLogo {
        id: archLogo
        anchors.verticalCenter: parent.verticalCenter
        x: root.weylandCentreX - rightColumn.x - width / 2
        width: root.archSize
        height: Math.round(width * 740 / 760)
        active: root.active
      }
    }
  }
}
