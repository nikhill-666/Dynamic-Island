import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "radar/ui"
import "radar/lib/RadarModel.js" as RadarModel
import "radar/lib/Basemap.js" as Basemap
import "radar/lib/Frames.js" as Frames
import "radar/lib/Settings.js" as Settings
import "radar/lib/TileMath.js" as TileMath
import "radar/lib/Alerts.js" as Alerts

// Compact rain-radar map embedded in the weather panel. Reuses the weather
// radar plugin's map, basemap and timeline components; it fetches the
// RainViewer manifest itself and loads tiles directly, while sharing the
// widget's inline settings and the Omarchy weather location.
Item {
  id: root

  property bool active: false
  property var bar: null
  property string fontFamily: Style.font.family
  property var settings: ({})
  property string settingsWidgetId: "eduardodallecort.weather-radar"
  property var latitude: NaN
  property var longitude: NaN
  property string locationName: ""

  readonly property string home: Quickshell.env("HOME")
  readonly property string basemapPath: home + "/.config/omarchy/plugins/nik.dynamic-island/radar/data/basemap.bin"

  readonly property color fg: Commons.Color.popups.text
  readonly property color muted: Util.alpha(Commons.Color.popups.text, 0.52)
  readonly property color accent: Commons.Color.accent

  readonly property bool hasLocation: isFinite(Number(latitude)) && isFinite(Number(longitude))

  readonly property int colorSchemeId: Settings.colorSchemeId(settings)
  readonly property bool smoothTiles: Settings.smoothTiles(settings)
  readonly property bool showSnow: Settings.showSnow(settings)
  readonly property int mapHeight: 194
  readonly property int radarSourceZoom: Math.min(zoom, RadarModel.MAX_RADAR_ZOOM)
  readonly property string attribution: "RainViewer · Natural Earth"

  property var manifest: null
  readonly property var frames: manifest ? manifest.frames : []
  readonly property string tileHost: manifest ? manifest.host : ""
  property int frameIndex: 0
  property bool playing: false
  property real frameA: 0
  property real frameB: 0
  property bool frontIsA: true
  property int frameEpoch: 0
  property bool loadingManifest: false
  property bool failed: false
  property double lastManifestFetch: 0

  property int zoom: Settings.defaultZoom(settings)
  property real centerLat: 0
  property real centerLon: 0
  property bool panned: false

  // ---- storm / rain alerts (weather-radar plugin settings) ----------------
  property bool alertsEnabled: false
  property int alertRadiusKm: 100
  property string alertThreshold: "Heavy"
  readonly property var radiusPresets: Settings.radiusPresets(alertRadiusKm)
  readonly property var thresholdOptions: Alerts.THRESHOLD_OPTIONS
  readonly property int alertLeadMinutes: Alerts.leadMinutesFor(alertRadiusKm)
  readonly property int forecastSlots: Alerts.forecastSlotsFor(alertLeadMinutes)

  property bool alertChecking: false
  property double alertLastCheck: 0
  property double alertLastAnswer: 0
  property int alertFailures: 0
  property int outlookLevel: 0
  property int outlookLeadMinutes: 0
  property string outlookAtClock: ""
  property real outlookPrecipitation: 0
  property real outlookCape: 0
  property real outlookGust: 0
  property string alertLocationKey: ""

  readonly property string outlookLabel: Alerts.levelName(outlookLevel)
  readonly property string alertStatusText: Alerts.alertStatus({
    alertsEnabled: alertsEnabled,
    locationState: hasLocation ? "ready" : "unset",
    checking: alertChecking,
    everAnswered: alertLastAnswer > 0,
    failing: alertFailures > 0,
    hasReading: alertLastCheck > 0,
    outlookLevel: outlookLevel,
    outlookLabel: outlookLabel,
    outlookAtClock: outlookAtClock
  })

  property var basemap: null
  property var basemapDecoder: null

  readonly property var currentFrame: {
    var i = Frames.clampIndex(frames, frameIndex)
    return i < 0 ? null : frames[i]
  }
  readonly property string frameLabel: currentFrame ? RadarModel.formatFrameTime(currentFrame.time) : "--:--"
  readonly property bool isLatestFrame: Frames.isLatest(frames, frameIndex)

  implicitWidth: 288
  implicitHeight: radarColumn.implicitHeight

  onActiveChanged: {
    if (active) {
      ensureBasemap()
      if (!manifest || Date.now() - lastManifestFetch > 600000) fetchManifest()
      if (alertsEnabled && hasLocation) syncAlertLocation()
    } else {
      playing = false
      if (alertForecastProc.running) {
        alertForecastProc.cancelled = true
        alertForecastProc.running = false
      }
      alertChecking = false
    }
  }

  onLatitudeChanged: {
    if (!panned && hasLocation) recenter()
    if (active) Qt.callLater(syncAlertLocation)
  }
  onLongitudeChanged: {
    if (!panned && hasLocation) recenter()
    if (active) Qt.callLater(syncAlertLocation)
  }
  Component.onCompleted: {
    syncFromSettings()
    if (active) {
      ensureBasemap()
      fetchManifest()
      syncAlertLocation()
    }
  }

  function recenter() {
    panned = false
    if (!hasLocation) return
    centerLat = Number(latitude)
    centerLon = Number(longitude)
  }

  function ensureBasemap() {
    if (!basemap && !basemapDecoder && basemapFile.path !== "") basemapFile.reload()
  }

  function fetchManifest() {
    if (manifestProc.running) return
    loadingManifest = true
    manifestProc.command = RadarModel.manifestCommand()
    manifestProc.running = true
  }

  function applyManifest(parsed) {
    failed = false
    loadingManifest = false
    lastManifestFetch = Date.now()
    manifest = parsed
    frameEpoch++
    var list = parsed.frames
    if (!list || list.length === 0) return
    playing = false
    frameIndex = list.length - 1
    frameA = list[frameIndex].time
    frameB = 0
    frontIsA = true
    if (hasLocation && !panned) recenter()
  }

  function setFrame(index) {
    if (index < 0 || index >= frames.length) return
    var time = frames[index].time
    frameIndex = index
    if (time === frameA || time === frameB) {
      if (time === frameA && !frontIsA && !mapView.swapPending) frontIsA = true
      else if (time === frameB && frontIsA && !mapView.swapPending) frontIsA = false
      return
    }
    if (mapView.swapPending) {
      if (frontIsA) frameA = time
      else frameB = time
      return
    }
    if (frontIsA) frameB = time
    else frameA = time
    frontIsA = !frontIsA
  }

  function tileUrlForTime(time, z, x, y) {
    if (!tileHost) return ""
    var index = Frames.indexOfTime(frames, time)
    if (index < 0) return ""
    var frame = frames[index]
    return RadarModel.tileUrl(tileHost, frame.path, 256, z, x, y,
      colorSchemeId, smoothTiles, showSnow)
  }
  function radarTileUrlA(z, x, y) { return tileUrlForTime(frameA, z, x, y) }
  function radarTileUrlB(z, x, y) { return tileUrlForTime(frameB, z, x, y) }

  // ---- manifest fetch ----------------------------------------------------
  Process {
    id: manifestProc
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parsed = RadarModel.parseManifest(text)
        if (parsed) root.applyManifest(parsed)
        else {
          root.loadingManifest = false
          root.failed = true
        }
      }
    }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(code) {
      if (code !== 0 && root.loadingManifest) {
        root.loadingManifest = false
        root.failed = true
      }
    }
  }

  Timer {
    id: manifestTimer
    interval: 600000
    repeat: true
    running: root.active
    onTriggered: root.fetchManifest()
  }

  // ---- basemap decode ----------------------------------------------------
  FileView {
    id: basemapFile
    path: root.basemapPath
    watchChanges: false
    printErrors: false
    onLoaded: {
      root.basemapDecoder = Basemap.beginDecode(basemapFile.data())
      if (root.basemapDecoder === null) root.basemap = null
    }
    onLoadFailed: function(error) { root.basemap = null }
  }

  Timer {
    id: basemapStepper
    interval: 1
    repeat: true
    running: root.basemapDecoder !== null
    onTriggered: {
      var decoder = root.basemapDecoder
      var before = decoder.order.length
      var finished = decoder.step(Basemap.DECODE_STEP_MS)
      if (finished) {
        if (decoder.result !== null) root.basemap = decoder.result
        root.basemapDecoder = null
      } else if (decoder.order.length !== before) {
        root.basemap = decoder.partial()
      }
    }
  }

  // ---- playback ----------------------------------------------------------
  Timer {
    id: playbackTimer
    interval: root.isLatestFrame ? 1400 : 550
    repeat: true
    running: root.playing && root.active && root.frames.length > 1
    onTriggered: {
      if (mapView.swapPending) return
      root.setFrame(Frames.nextIndex(root.frames, root.frameIndex))
    }
  }

  // ---- storm alert settings + forecast check ----------------------------
  function syncFromSettings() {
    alertsEnabled = Settings.alertsEnabled(settings)
    alertRadiusKm = Settings.alertRadiusKm(settings)
    alertThreshold = Settings.alertThreshold(settings)
  }

  function persistRadarSetting(key, value, jsonValue) {
    var args = ["omarchy-bar", "set", String(settingsWidgetId || "eduardodallecort.weather-radar"), key, String(value)]
    if (jsonValue) args.push("--json")
    Quickshell.execDetached(args)
  }

  function setAlertsEnabled(enabled) {
    alertsEnabled = !!enabled
    persistRadarSetting("alertsEnabled", enabled ? "true" : "false", true)
    if (alertsEnabled) {
      alertFailures = 0
      alertLastCheck = 0
      Qt.callLater(syncAlertLocation)
    } else {
      resetAlertState()
    }
  }

  function setAlertRadius(km) {
    var n = parseInt(String(km), 10)
    if (!isFinite(n) || n === alertRadiusKm) return
    alertRadiusKm = n
    persistRadarSetting("alertRadiusKm", n, true)
    alertFailures = 0
    alertLastCheck = 0
    if (active && alertsEnabled && hasLocation) Qt.callLater(checkAlertNow)
  }

  function setAlertThreshold(name) {
    var value = String(name || "")
    if (value === alertThreshold) return
    alertThreshold = value
    persistRadarSetting("alertMinIntensity", value, false)
  }

  function resetAlertState() {
    if (alertForecastProc.running) {
      alertForecastProc.cancelled = true
      alertForecastProc.running = false
    }
    alertChecking = false
    alertFailures = 0
    alertLastCheck = 0
    alertLastAnswer = 0
    alertLocationKey = ""
    outlookLevel = 0
    outlookLeadMinutes = 0
    outlookAtClock = ""
    outlookPrecipitation = 0
    outlookCape = 0
    outlookGust = 0
  }

  function syncAlertLocation() {
    if (!active || !alertsEnabled || !hasLocation || alertChecking) return
    var lat = Number(latitude)
    var lon = Number(longitude)
    if (!isFinite(lat) || !isFinite(lon)) return
    var key = lat.toFixed(5) + "," + lon.toFixed(5)
    if (key !== alertLocationKey) {
      alertLocationKey = key
      alertLastCheck = 0
      alertFailures = 0
      outlookLevel = 0
      outlookAtClock = ""
    }
    if (alertLastCheck <= 0 || Date.now() - alertLastAnswer >= 600000 || alertFailures > 0)
      checkAlertNow()
  }

  function checkAlertNow() {
    if (!active || !alertsEnabled || !hasLocation || alertChecking) return
    var lat = Number(latitude)
    var lon = Number(longitude)
    if (!isFinite(lat) || !isFinite(lon)) return
    var points = RadarModel.samplePoints(lat, lon)
    if (points.length === 0) return
    alertChecking = true
    alertForecastProc.answered = false
    alertForecastProc.cancelled = false
    alertForecastProc.command = RadarModel.forecastCommand(
      points, forecastSlots, Math.max(2, Math.ceil(alertLeadMinutes / 60)) + 1)
    alertForecastProc.running = true
  }

  function applyAlertForecastResponse(exitCode, raw) {
    alertChecking = false
    alertLastAnswer = Date.now()
    if (exitCode !== 0) {
      alertFailures++
      return
    }
    var text = String(raw || "").trim()
    if (text === "") {
      alertFailures++
      return
    }
    var data = null
    try { data = JSON.parse(text) } catch (e) { data = null }
    if (data === null) {
      alertFailures++
      return
    }
    var outlook = Alerts.summarizeForecast(data, forecastSlots)
    if (!outlook) {
      alertFailures++
      return
    }
    alertFailures = 0
    alertLastCheck = Date.now()
    outlookLevel = outlook.level
    outlookLeadMinutes = outlook.leadMinutes
    outlookAtClock = outlook.clock
    outlookPrecipitation = outlook.precipitation
    outlookCape = outlook.cape
    outlookGust = outlook.gust
  }

  Process {
    id: alertForecastProc
    property bool answered: false
    property bool cancelled: false
    command: ["true"]
    running: false
    stdout: StdioCollector { id: alertForecastOut; waitForEnd: true }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(exitCode) {
      answered = true
      if (cancelled) {
        cancelled = false
        root.alertChecking = false
        return
      }
      root.applyAlertForecastResponse(exitCode, alertForecastOut.text)
    }
    onRunningChanged: {
      if (running || answered) return
      if (cancelled) {
        cancelled = false
        root.alertChecking = false
        return
      }
      root.applyAlertForecastResponse(-1, "")
    }
  }

  Timer {
    id: alertTimer
    interval: 600000
    repeat: true
    running: root.active && root.alertsEnabled && root.hasLocation
    onTriggered: root.checkAlertNow()
  }

  onSettingsChanged: {
    root.syncFromSettings()
    if (root.active) root.syncAlertLocation()
  }
  onAlertsEnabledChanged: {
    if (!root.active) return
    if (root.alertsEnabled) Qt.callLater(root.syncAlertLocation)
    else root.resetAlertState()
  }

  Column {
    id: radarColumn
    width: parent.width
    spacing: 8

    Item {
      width: parent.width
      height: 18

      Text {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "RAIN RADAR"
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 1.1
      }

      Text {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.locationName !== "" ? root.locationName.toUpperCase() : ""
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 0.8
        elide: Text.ElideRight
        width: Math.max(0, parent.width - 110)
        horizontalAlignment: Text.AlignRight
      }
    }

    RadarMap {
      id: mapView
      width: parent.width
      height: root.mapHeight
      bar: root.bar
      basemap: root.basemap
      centerLatitude: root.centerLat
      centerLongitude: root.centerLon
      zoom: root.zoom
      radarSourceZoom: root.radarSourceZoom
      radarTileUrlA: root.radarTileUrlA
      radarTileUrlB: root.radarTileUrlB
      frameA: root.frameA
      frameB: root.frameB
      frameEpoch: root.frameEpoch
      frontIsA: root.frontIsA
      colorSchemeId: root.colorSchemeId
      smoothTiles: root.smoothTiles
      hasLocation: root.hasLocation
      homeLatitude: root.hasLocation ? Number(root.latitude) : 0
      homeLongitude: root.hasLocation ? Number(root.longitude) : 0
      alertsEnabled: root.alertsEnabled
      alertRadiusKm: root.alertRadiusKm
      loading: root.frames.length === 0 && !root.failed
      radarUnavailable: root.failed
      notice: ""
      attribution: root.attribution

      onDragged: function(latitude, longitude) {
        root.centerLat = TileMath.constrainLatitude(latitude, root.zoom, root.mapHeight)
        root.centerLon = TileMath.wrapLongitude(longitude)
        root.panned = true
      }
      onRecenterRequested: root.recenter()
      onZoomRequested: function(zoom, latitude, longitude) {
        root.zoom = zoom
        var wrapped = TileMath.wrapLongitude(longitude)
        var constrained = TileMath.constrainLatitude(latitude, zoom, root.mapHeight)
        if (!TileMath.samePosition(constrained, wrapped, root.centerLat, root.centerLon)) {
          root.centerLat = constrained
          root.centerLon = wrapped
          root.panned = true
        }
      }
    }

    Timeline {
      width: parent.width
      bar: root.bar
      frames: root.frames
      frameIndex: root.frameIndex
      playing: root.playing
      frameLabel: root.frameLabel
      isLatestFrame: root.isLatestFrame
      onPlayToggled: root.playing = !root.playing
      onFrameRequested: function(index) {
        root.playing = false
        root.setFrame(index)
      }
    }

    Rectangle {
      width: parent.width
      height: 1
      color: Util.alpha(root.fg, 0.10)
    }

    // ---- Rain / storm alerts -------------------------------------------
    Item {
      width: parent.width
      height: Math.max(alertHeading.implicitHeight, alertSwitch.implicitHeight)

      Column {
        id: alertHeading
        anchors.left: parent.left
        anchors.right: alertSwitch.left
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2

        Text {
          textFormat: Text.PlainText
          text: "STORM ALERTS"
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 1.1
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: root.alertStatusText
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }

      ToggleSwitch {
        id: alertSwitch
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        trackHeight: 20
        checked: root.alertsEnabled
        busy: root.alertChecking
        foreground: root.fg
        onToggled: root.setAlertsEnabled(!root.alertsEnabled)
      }
    }

    Column {
      visible: root.alertsEnabled
      width: parent.width
      spacing: 8

      // Radius -> lead time
      Column {
        width: parent.width
        spacing: 4

        Item {
          width: parent.width
          height: 16
          Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "ALERT RADIUS"
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 0.9
          }
          Text {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "about " + Alerts.humanizeLead(root.alertLeadMinutes) + " of warning"
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }

        Row {
          id: radiusRow
          width: parent.width
          spacing: 4
          readonly property real cellWidth: root.radiusPresets.length > 0
            ? (width - spacing * (root.radiusPresets.length - 1)) / root.radiusPresets.length : 0

          Repeater {
            model: root.radiusPresets
            delegate: Rectangle {
              required property string modelData
              readonly property bool on: parseInt(modelData, 10) === root.alertRadiusKm
              width: radiusRow.cellWidth
              height: 26
              radius: 7
              color: on
                ? Util.alpha(root.accent, 0.20)
                : (radiusArea.containsMouse ? Util.alpha(root.fg, 0.10) : Util.alpha(root.fg, 0.04))
              border.width: 1
              border.color: on
                ? Util.alpha(root.accent, 0.55)
                : Util.alpha(root.fg, 0.10)
              Behavior on color { ColorAnimation { duration: Style.duration(120) } }

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: modelData + " km"
                color: on ? root.accent : root.fg
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: on
              }

              MouseArea {
                id: radiusArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.setAlertRadius(modelData)
              }
            }
          }
        }
      }

      // Threshold
      Column {
        width: parent.width
        spacing: 4

        Item {
          width: parent.width
          height: 16
          Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "NOTIFY ME ABOUT"
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 0.9
          }
          Text {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, parent.width - 120)
            horizontalAlignment: Text.AlignRight
            textFormat: Text.PlainText
            text: Alerts.thresholdCaption(root.alertThreshold)
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }
        }

        Row {
          id: thresholdRow
          width: parent.width
          spacing: 4
          readonly property real cellWidth: root.thresholdOptions.length > 0
            ? (width - spacing * (root.thresholdOptions.length - 1)) / root.thresholdOptions.length : 0

          Repeater {
            model: root.thresholdOptions
            delegate: Rectangle {
              required property string modelData
              readonly property bool on: String(modelData) === root.alertThreshold
              width: thresholdRow.cellWidth
              height: 26
              radius: 7
              color: on
                ? Util.alpha(root.accent, 0.20)
                : (thresholdArea.containsMouse ? Util.alpha(root.fg, 0.10) : Util.alpha(root.fg, 0.04))
              border.width: 1
              border.color: on
                ? Util.alpha(root.accent, 0.55)
                : Util.alpha(root.fg, 0.10)
              Behavior on color { ColorAnimation { duration: Style.duration(120) } }

              Text {
                anchors.centerIn: parent
                width: parent.width - 4
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                text: String(modelData)
                color: on ? root.accent : root.fg
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: on
                elide: Text.ElideRight
              }

              MouseArea {
                id: thresholdArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.setAlertThreshold(modelData)
              }
            }
          }
        }
      }
    }
  }
}
