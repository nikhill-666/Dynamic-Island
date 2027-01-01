import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import qs.Commons
import qs.Commons as Commons
import "NetworkModel.js" as NModel

// Inline network panel: current connection, Wi-Fi network list with connect /
// disconnect / passphrase prompt, and saved NetworkManager VPN + WireGuard
// profile toggles. Mirrors the behaviour of the nik.network plugin.
Item {
  id: root

  property bool active: false
  property var latencySettings: ({})
  property string fontFamily: Style.font.family

  signal keyboardRequested(bool needed)

  readonly property color fg: Commons.Color.popups.text
  readonly property color muted: Util.alpha(Commons.Color.popups.text, 0.52)
  readonly property color textMeta: Util.alpha(Commons.Color.popups.text, 0.32)
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: Commons.Color.urgent
  readonly property color goodColor: Commons.Color.accent
  readonly property color fairColor: Commons.Color.warning
  readonly property color poorColor: Commons.Color.urgent

  readonly property bool networkManagerAvailable: Networking.backend === NetworkBackendType.NetworkManager
  readonly property var devices: Networking.devices ? Networking.devices.values : []
  readonly property var wiredDevice: findDevice(DeviceType.Wired)
  readonly property var wifiDevice: findDevice(DeviceType.Wifi)
  readonly property var wifiNetworkObjects: wifiDevice && wifiDevice.networks ? wifiDevice.networks.values : []
  readonly property var connectedWifi: findConnectedWifiNetwork()
  readonly property bool wifiStationAvailable: !!wifiDevice
  readonly property bool wifiEnabled: Networking.wifiEnabled === true
  readonly property string kind: {
    if (wiredDevice && wiredDevice.connected) return "ethernet"
    if (connectedWifi) return "wifi"
    return "disconnected"
  }
  readonly property int signalStrength: connectedWifi
    ? Math.round((connectedWifi.signalStrength || 0) * 100)
    : -1
  readonly property string connectionIcon: NModel.connectionIcon(kind, signalStrength)

  property var wifiNetworks: []
  property bool scanning: false
  readonly property real wifiListContentHeight: {
    var n = wifiNetworks.length
    if (n <= 0) return 0
    var h = n * 44 + Math.max(0, n - 1) * 4
    if (passwordSsid !== "") h += 78
    return h
  }
  property var vpnProfiles: []
  property string vpnBusyName: ""
  property string vpnError: ""
  property var info: ({})

  // Live throughput, latency and link details derived from the status poll.
  property var trafficState: null
  property real rxRate: 0
  property real txRate: 0
  property var rxSamples: []
  property var txSamples: []
  property real trafficNowMs: Date.now()
  property string lastTrafficIface: ""
  property var dnsServers: []
  readonly property int trafficIntervalSec: 2
  readonly property int trafficSpanSec: 120
  readonly property int trafficSlotCount: Math.max(2,
    Math.round(trafficSpanSec * 1000 / (trafficIntervalSec * 1000)) + 1)
  readonly property int trafficCapacity: trafficSlotCount + 3
  readonly property real rxAxisMax: Math.max(1024, maxSampleRate(rxSamples) * 1.25)
  readonly property real txAxisMax: Math.max(1024, maxSampleRate(txSamples) * 1.25)
  readonly property var connectionDetails: {
    var out = []
    var v = info || {}
    if (v.gateway) out.push({ label: "GATEWAY", value: String(v.gateway) })
    if (v.prefix) out.push({ label: "SUBNET", value: "/" + String(v.prefix) })
    if (v.signal_dbm) out.push({ label: "SIGNAL", value: String(v.signal_dbm) + " dBm" })
    if (v.freq) out.push({ label: "BAND", value: NModel.formatHeaderFreq(v.freq).toUpperCase() })
    if (v.bitrate) out.push({ label: "WI-FI LINK", value: String(v.bitrate) })
    if (v.speed) {
      var link = NModel.formatHeaderSpeed(v.speed)
      if (link !== "") out.push({ label: "LINK", value: link.toUpperCase() })
    }
    if (v.duplex) out.push({ label: "DUPLEX", value: String(v.duplex).toUpperCase() })
    return out
  }

  // ---- network latency probe (internet only; add your own targets as needed) ----------
  function lsetting(name, fallback) {
    var v = latencySettings ? latencySettings[name] : undefined
    return v === undefined || v === null ? fallback : v
  }
  function lnum(name, fallback, min, max) {
    var n = parseFloat(String(lsetting(name, fallback)))
    if (!isFinite(n)) n = fallback
    return Math.max(min, Math.min(max, n))
  }
  function clampInt(value, min, max, fallback) {
    var n = parseInt(String(value), 10)
    if (!isFinite(n)) return fallback
    return Math.max(min, Math.min(max, n))
  }

  readonly property string latNameInternet: String(lsetting("internetName", "Internet"))
  readonly property string latHostInternet: String(lsetting("internetHost", "1.1.1.1"))
  readonly property real latGoodInternet: lnum("goodMsInternet", 30, 0.05, 10000)
  readonly property real latFairInternet: lnum("fairMsInternet", 100, 0.05, 10000)
  readonly property int latIntervalSec: clampInt(lsetting("intervalSeconds", 2), 1, 30, 2)
  readonly property int latSpanSec: clampInt(lsetting("spanSeconds", 120), 10, 600, 120)
  readonly property int latIntervalMs: latIntervalSec * 1000
  readonly property int latSlotCount: Math.max(2, Math.round(latSpanSec * 1000 / latIntervalMs) + 1)
  readonly property int latCapacity: latSlotCount + 3

  property var latSamplesInternet: []
  property int latRevInternet: 0

  function parsePingRtt(raw) {
    var text = String(raw || "")
    var m = /time[=<]\s*([0-9.]+)\s*ms/.exec(text)
    if (!m) return -1
    if (text.indexOf("time<") !== -1) return 0.5
    var v = parseFloat(m[1])
    return isFinite(v) && v >= 0 ? v : -1
  }

  function appendLatency(which, raw) {
    var rtt = parsePingRtt(raw)
    var arr = Array.isArray(latSamplesInternet) ? latSamplesInternet.slice() : []
    var now = Date.now()
    var ok = rtt >= 0
    if (arr.length === 0) {
      var seed = ok ? rtt : 0
      for (var k = latCapacity - 1; k >= 1; k--) arr.push({ t: now - k * latIntervalMs, v: seed })
    }
    arr.push({ t: now, v: ok ? rtt : -1 })
    while (arr.length > latCapacity) arr.shift()
    latSamplesInternet = arr
    latRevInternet++
  }

  function startPing(proc, host) {
    if (host === "" || proc.running) return
    proc.command = ["ping", "-n", "-c", "1", "-W", "1", host]
    proc.running = true
  }

  function pollLatency() {
    if (!root.active) return
    startPing(pingInternet, root.latHostInternet)
  }

  function maxSampleRate(samples) {
    var peak = 0
    var list = samples || []
    for (var i = 0; i < list.length; i++) {
      if (list[i].v > peak) peak = list[i].v
    }
    return peak
  }

  function resetTraffic() {
    trafficState = null
    trafficNowMs = Date.now()
    rxRate = 0
    txRate = 0
    rxSamples = []
    txSamples = []
    lastTrafficIface = ""
  }

  function resetLatency() {
    latSamplesInternet = []
    latRevInternet++
  }


  property string actionKind: ""
  property string actionSsid: ""
  property string failureSsid: ""
  property string failureReason: ""
  property string passwordSsid: ""
  property string passwordText: ""
  readonly property bool busy: actionKind !== ""

  readonly property var connectionFailReasons: ({
    NoSecrets: ConnectionFailReason.NoSecrets,
    WifiAuthTimeout: ConnectionFailReason.WifiAuthTimeout,
    WifiNetworkLost: ConnectionFailReason.WifiNetworkLost,
    WifiClientDisconnected: ConnectionFailReason.WifiClientDisconnected,
    WifiClientFailed: ConnectionFailReason.WifiClientFailed
  })

  implicitWidth: 688
  implicitHeight: columnsRow.implicitHeight

  Component.onCompleted: {
    if (active) {
      root.resetTraffic()
      root.resetLatency()
      root.refresh()
      setupTimers()
      root.pollLatency()
      latencyTimer.restart()
    }
  }
  onActiveChanged: {
    if (active) {
      root.resetTraffic()
      root.resetLatency()
      root.refresh()
      setupTimers()
      root.emitKeyboard(false)
      root.pollLatency()
      latencyTimer.restart()
    } else {
      root.resetTraffic()
      latencyTimer.stop()
      detailsPoll.stop()
      vpnPoll.stop()
      scanDone.stop()
      root.setScanner(false)
      root.cancelPasswordPrompt()
      root.actionKind = ""
      root.actionSsid = ""
      root.failureSsid = ""
      root.failureReason = ""
    }
  }
  onWifiDeviceChanged: {
    root.setScanner(root.active)
    root.syncWifiNetworks()
  }
  onWifiNetworkObjectsChanged: root.syncWifiNetworks()
  onPasswordSsidChanged: {
    root.emitKeyboard(root.passwordSsid !== "")
  }
  Component.onDestruction: root.setScanner(false)

  function emitKeyboard(needed) {
    root.keyboardRequested(needed)
  }

  function setupTimers() {
    if (!root.active) return
    root.setScanner(true)
    if (!detailsPoll.running) detailsPoll.restart()
    if (!vpnPoll.running) vpnPoll.restart()
    root.scanning = true
    scanDone.restart()
  }

  property var scannerDevice: null
  function setScanner(enabled) {
    var next = enabled ? wifiDevice : null
    if (scannerDevice && scannerDevice !== next) scannerDevice.scannerEnabled = false
    scannerDevice = next
    if (scannerDevice) scannerDevice.scannerEnabled = enabled
  }

  function findDevice(type) {
    var list = devices || []
    var fallback = null
    for (var i = 0; i < list.length; i++) {
      var device = list[i]
      if (!device || device.type !== type) continue
      if (device.connected) return device
      if (!fallback) fallback = device
    }
    return fallback
  }

  function findConnectedWifiNetwork() {
    var nets = wifiNetworkObjects || []
    for (var i = 0; i < nets.length; i++) {
      if (nets[i] && nets[i].connected) return nets[i]
    }
    return null
  }

  function networkForSsid(ssid) {
    var nets = wifiNetworkObjects || []
    for (var i = 0; i < nets.length; i++) {
      if (nets[i] && nets[i].name === ssid) return nets[i]
    }
    return null
  }

  function isProtected(security) {
    return NModel.isProtected(security, WifiSecurityType.Open)
  }

  function syncWifiNetworks() {
    var nets = []
    var list = wifiNetworkObjects || []
    for (var i = 0; i < list.length; i++) {
      var network = list[i]
      if (!network) continue
      root.checkActionCompletion(network)
      var row = NModel.wifiRow(network)
      if (row) nets.push(row)
    }
    root.wifiNetworks = NModel.sortWifiRows(nets)
    root.scanning = false
  }

  function refresh() {
    if (!root.active) return
    if (!detailsProc.running) detailsProc.running = true
    if (!dnsProc.running) dnsProc.running = true
    root.refreshVpns()
    if (wifiDevice) {
      root.setScanner(true)
      root.scanning = true
      scanDone.restart()
    }
    root.syncWifiNetworks()
  }

  function updateDns(raw) {
    var out = []
    var lines = String(raw || "").split(/\r?\n/)
    for (var i = 0; i < lines.length && out.length < 4; i++) {
      var value = lines[i].trim()
      if (value !== "") out.push(value)
    }
    root.dnsServers = out
  }

  function updateDetails(raw) {
    var next = NModel.parseKeyValue(raw)
    root.info = next
    var iface = next.iface ? String(next.iface) : ""
    if (root.lastTrafficIface !== iface) {
      root.lastTrafficIface = iface
      root.rxSamples = []
      root.txSamples = []
      root.trafficState = null
      root.rxRate = 0
      root.txRate = 0
    }
    var now = Date.now()
    var hadTraffic = root.trafficState !== null
    var traffic = NModel.throughputState(root.trafficState, {
      iface: iface,
      rx_bytes: next.rx_bytes || "0",
      tx_bytes: next.tx_bytes || "0"
    }, now)
    root.trafficState = traffic
    root.rxRate = traffic.downloadRate
    root.txRate = traffic.uploadRate
    root.trafficNowMs = now
    if (hadTraffic) {
      var rxList = root.rxSamples.slice()
      var txList = root.txSamples.slice()
      rxList.push({ t: now, v: traffic.downloadRate })
      txList.push({ t: now, v: traffic.uploadRate })
      while (rxList.length > root.trafficCapacity) rxList.shift()
      while (txList.length > root.trafficCapacity) txList.shift()
      root.rxSamples = rxList
      root.txSamples = txList
    }
  }

  // ---- Wi-Fi actions -----------------------------------------------------
  function runNetworkAction(kind, network, callback) {
    if (root.actionKind !== "" || !network) return
    var ssid = network.name || ""
    root.actionSsid = ssid
    root.actionKind = kind
    root.failureSsid = ""
    root.failureReason = ""
    callback(network)
    actionTimeout.restart()
  }

  function clearNetworkAction() {
    actionTimeout.stop()
    if (root.actionKind === "connect") root.passwordSsid = ""
    root.failureSsid = ""
    root.failureReason = ""
    root.actionSsid = ""
    root.actionKind = ""
    root.refresh()
  }

  function failNetworkAction(network, reason) {
    if (!network || root.actionKind === "" || root.actionSsid !== (network.name || "")) return
    actionTimeout.stop()
    root.failureSsid = root.actionSsid
    root.failureReason = NModel.networkFailureReason(reason, root.connectionFailReasons)
    root.actionSsid = ""
    root.actionKind = ""
    root.refresh()
  }

  function shouldReprompt(reason, protectedNet) {
    return NModel.shouldRepromptPassphrase(reason, protectedNet, root.connectionFailReasons)
  }

  function checkActionCompletion(network) {
    if (!network || root.actionKind === "" || root.actionSsid !== (network.name || "")) return
    if (root.actionKind === "connect" && network.connected) root.clearNetworkAction()
    else if (root.actionKind === "disconnect" && !network.connected && !network.stateChanging) root.clearNetworkAction()
  }

  function connectKnown(ssid) {
    root.runNetworkAction("connect", root.networkForSsid(ssid), function(network) { network.connect() })
  }

  function connectWithPassphrase(ssid, passphrase) {
    if (!passphrase || passphrase.length === 0) return
    root.runNetworkAction("connect", root.networkForSsid(ssid), function(network) { network.connectWithPsk(passphrase) })
  }

  function disconnect(network) {
    root.runNetworkAction("disconnect", network || root.connectedWifi, function(net) { net.disconnect() })
  }

  function disconnectRow(ssid) {
    var network = root.networkForSsid(ssid)
    if (network) root.disconnect(network)
  }

  function openPasswordPrompt(ssid) {
    if (root.passwordSsid !== ssid) root.passwordText = ""
    root.passwordSsid = ssid
  }

  function cancelPasswordPrompt() {
    root.passwordSsid = ""
    root.passwordText = ""
  }

  function submitPassword() {
    if (root.passwordSsid === "" || root.passwordText.length === 0 || root.busy) return
    var ssid = root.passwordSsid
    root.connectWithPassphrase(ssid, root.passwordText)
  }

  function toggleWifi() {
    if (!root.networkManagerAvailable) return
    Networking.wifiEnabled = !Networking.wifiEnabled
    Qt.callLater(function() { root.refresh() })
  }

  // ---- VPN / WireGuard ---------------------------------------------------
  function refreshVpns() {
    if (vpnProc.running) return
    vpnProc.running = true
  }

  function updateVpns(raw) {
    root.vpnProfiles = NModel.parseVpnProfiles(raw)
  }

  function toggleVpn(index) {
    if (root.vpnBusyName !== "" || index < 0 || index >= root.vpnProfiles.length) return
    var profile = root.vpnProfiles[index]
    if (!profile || profile.name === "") return
    root.vpnError = ""
    root.vpnBusyName = profile.name
    vpnActionProc.command = ["nmcli", "connection", profile.active ? "down" : "up", profile.name]
    vpnActionProc.running = true
    vpnTimeout.restart()
  }

  // ---- processes / timers ------------------------------------------------
  Process {
    id: detailsProc
    command: ["omarchy-network-status", "--verbose"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.updateDetails(text)
    }
    stderr: StdioCollector { waitForEnd: true }
  }

  // Upstream DNS servers in the order systemd-resolved (or resolv.conf) uses
  // them. The systemd stub address itself is never a configured upstream.
  Process {
    id: dnsProc
    command: ["sh", "-c",
      "if [ -r /run/systemd/resolve/resolv.conf ]; then f=/run/systemd/resolve/resolv.conf; else f=/etc/resolv.conf; fi; " +
      "awk '/^nameserver[[:space:]]/{print $2}' \"$f\" 2>/dev/null | grep -v '^127[.]0[.]0[.]53$' | head -n 4"
    ]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.updateDns(text)
    }
    stderr: StdioCollector { waitForEnd: true }
  }

  Timer {
    id: detailsPoll
    interval: 2000
    repeat: true
    running: false
    onTriggered: {
      if (!root.active) return
      if (!detailsProc.running) detailsProc.running = true
      if (!dnsProc.running) dnsProc.running = true
    }
  }

  Timer {
    id: trafficTick
    interval: 250
    repeat: true
    running: root.active
    onTriggered: root.trafficNowMs = Date.now()
  }

  Timer {
    id: latencyTimer
    interval: root.latIntervalMs
    repeat: true
    running: false
    triggeredOnStart: false
    onTriggered: root.pollLatency()
  }

  Process {
    id: pingInternet
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.appendLatency("internet", text)
    }
  }

  Timer {
    id: scanDone
    interval: 1600
    repeat: false
    onTriggered: root.syncWifiNetworks()
  }

  Timer {
    id: actionTimeout
    interval: 30000
    repeat: false
    onTriggered: {
      if (!root.actionKind) return
      root.failureSsid = root.actionSsid
      root.failureReason = root.actionKind === "connect" ? "Timed out connecting" : "Timed out disconnecting"
      root.actionSsid = ""
      root.actionKind = ""
      root.refresh()
    }
  }

  Process {
    id: vpnProc
    command: ["nmcli", "-t", "-f", "NAME,TYPE,ACTIVE", "connection", "show"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.updateVpns(text)
    }
    stderr: StdioCollector { waitForEnd: true }
  }

  Process {
    id: vpnActionProc
    stdout: StdioCollector { waitForEnd: true }
    stderr: StdioCollector {
      id: vpnActionStderr
      waitForEnd: true
    }
    onExited: function(exitCode) {
      vpnTimeout.stop()
      if (exitCode !== 0) {
        var message = String(vpnActionStderr.text || "").trim()
        root.vpnError = message !== "" ? message.slice(0, 200) : "Could not change VPN"
      }
      root.vpnBusyName = ""
      root.refreshVpns()
      root.refresh()
    }
  }

  Timer {
    id: vpnTimeout
    interval: 30000
    repeat: false
    onTriggered: {
      if (root.vpnBusyName === "") return
      root.vpnError = "VPN change timed out"
      root.vpnBusyName = ""
      root.refreshVpns()
    }
  }

  Timer {
    id: vpnPoll
    interval: 3000
    repeat: true
    running: false
    onTriggered: if (root.active) root.refreshVpns()
  }



  // ---- components --------------------------------------------------------
  component WifiRow: Rectangle {
    id: row
    required property var net
    property int index: 0

    readonly property bool isConnected: !!(net && net.connected)
    readonly property bool isKnown: !!(net && net.known)
    readonly property bool isProtected: net ? root.isProtected(net.security) : false
    readonly property bool isBusy: root.actionKind !== "" && root.actionSsid === (net ? net.ssid : "")
    readonly property bool isFailed: root.failureReason !== "" && root.failureSsid === (net ? net.ssid : "")
    readonly property bool isPasswordOpen: root.passwordSsid !== "" && root.passwordSsid === (net ? net.ssid : "")
    onIsPasswordOpenChanged: if (isPasswordOpen) Qt.callLater(function() { passwordField.forceActiveFocus() })
    readonly property string statusText: {
      if (!net) return ""
      if (isPasswordOpen) return ""
      if (isBusy) return root.actionKind === "connect" ? "Connecting…" : "Disconnecting…"
      if (isFailed) return root.failureReason || "Failed"
      if (isConnected) return "Connected"
      if (isKnown) return "Saved"
      return ""
    }
    readonly property color statusColor: {
      if (isFailed) return root.urgent
      if (isBusy || isConnected) return root.fg
      return root.muted
    }
    property bool hovered: false

    width: parent ? parent.width : 0
    height: 44 + (isPasswordOpen ? 78 : 0)
    radius: 10
    color: isConnected
      ? Util.alpha(root.accent, 0.14)
      : (hovered ? Util.alpha(root.fg, 0.08) : Util.alpha(root.fg, 0.035))
    border.width: 1
    border.color: isConnected
      ? Util.alpha(root.accent, 0.50)
      : Util.alpha(root.fg, 0.08)

    Behavior on color { ColorAnimation { duration: Style.duration(120) } }

    Connections {
      target: row.net ? root.networkForSsid(row.net.ssid) : null
      function onConnectionFailed(reason) {
        var ours = root.actionKind === "connect" && root.actionSsid === (row.net.ssid || "")
        root.failNetworkAction(root.networkForSsid(row.net.ssid), reason)
        if (ours && root.shouldReprompt(reason, row.isProtected)) root.openPasswordPrompt(row.net.ssid)
      }
      function onConnectedChanged() {
        if (row.net) root.checkActionCompletion(root.networkForSsid(row.net.ssid))
      }
      function onKnownChanged() {
        if (row.net) root.checkActionCompletion(root.networkForSsid(row.net.ssid))
      }
      function onStateChangingChanged() {
        if (row.net) root.checkActionCompletion(root.networkForSsid(row.net.ssid))
      }
    }

    Item {
      id: body
      width: parent.width
      height: 44

      MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        enabled: !root.busy
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onEntered: row.hovered = true
        onExited: row.hovered = false
        onClicked: {
          if (!row.net) return
          if (row.isConnected) {
            root.disconnectRow(row.net.ssid)
            return
          }
          if (row.isProtected && !row.isKnown) {
            root.openPasswordPrompt(row.net.ssid)
            return
          }
          root.connectKnown(row.net.ssid)
        }
      }

      Text {
        id: wifiIcon
        anchors.left: parent.left
        anchors.leftMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: row.net ? NModel.wifiIconFor(row.net.signal) : ""
        color: row.isConnected ? root.accent : (row.isFailed ? root.urgent : root.fg)
        font.family: root.fontFamily
        font.pixelSize: Style.font.title
      }

      Column {
        anchors.left: wifiIcon.right
        anchors.leftMargin: 10
        anchors.right: status.left
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        spacing: 1

        Row {
          spacing: 5
          Text {
            textFormat: Text.PlainText
            text: row.net ? (row.net.ssid || "Hidden network") : ""
            color: row.isFailed ? root.urgent : root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            font.bold: row.isConnected
            elide: Text.ElideRight
            width: Math.min(implicitWidth, 210)
          }
          Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: row.isProtected
            textFormat: Text.PlainText
            text: "󰌾"
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }

        Text {
          textFormat: Text.PlainText
          text: row.net ? Math.round(row.net.signal) + "%" : ""
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }
      }

      Text {
        id: status
        anchors.right: parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: row.statusText
        color: row.statusColor
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: row.isConnected || row.isBusy
      }
    }

    // Passphrase prompt
    Item {
      visible: row.isPasswordOpen
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      height: 78

      Rectangle {
        anchors.fill: parent
        anchors.margins: 8
        anchors.topMargin: 0
        radius: 9
        color: Util.alpha(root.fg, 0.05)
        border.width: 1
        border.color: Util.alpha(root.fg, 0.12)

        TextInput {
          id: passwordField
          x: 10
          y: 8
          width: parent.width - 100
          height: 26
          text: root.passwordText
          echoMode: TextInput.Password
          color: root.fg
          selectionColor: Util.alpha(root.accent, 0.4)
          selectedTextColor: root.fg
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          clip: true
          onTextEdited: root.passwordText = text
          onAccepted: root.submitPassword()
          Keys.onEscapePressed: root.cancelPasswordPrompt()
        }

        Rectangle {
          anchors.left: passwordField.left
          anchors.right: parent.right
          anchors.rightMargin: 90
          anchors.top: passwordField.bottom
          height: 1
          color: passwordField.activeFocus ? root.accent : Util.alpha(root.fg, 0.2)
        }

        Text {
          anchors.left: passwordField.left
          anchors.top: passwordField.bottom
          anchors.topMargin: 3
          visible: root.passwordText.length === 0
          textFormat: Text.PlainText
          text: "PASSWORD"
          color: Util.alpha(root.fg, 0.3)
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 0.7
        }

        Rectangle {
          anchors.right: parent.right
          anchors.rightMargin: 8
          anchors.top: parent.top
          anchors.topMargin: 8
          width: 74
          height: 26
          radius: 8
          color: root.passwordText.length > 0 && !root.busy
            ? Util.alpha(root.accent, 0.25)
            : Util.alpha(root.fg, 0.05)
          border.width: 1
          border.color: root.passwordText.length > 0 && !root.busy
            ? Util.alpha(root.accent, 0.55)
            : Util.alpha(root.fg, 0.10)
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.busy ? "…" : "CONNECT"
            color: root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 0.6
          }
          MouseArea {
            anchors.fill: parent
            enabled: root.passwordText.length > 0 && !root.busy
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: root.submitPassword()
          }
        }

        Rectangle {
          anchors.right: parent.right
          anchors.rightMargin: 8
          anchors.top: parent.top
          anchors.topMargin: 40
          width: 50
          height: 22
          radius: 7
          color: cancelArea.containsMouse ? Util.alpha(root.fg, 0.12) : "transparent"
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "CANCEL"
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 0.5
          }
          MouseArea {
            id: cancelArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.cancelPasswordPrompt()
          }
        }
      }

      Component.onCompleted: if (root.passwordSsid === (row.net ? row.net.ssid : "")) Qt.callLater(function() { passwordField.forceActiveFocus() })
    }
  }

  component VpnRow: Rectangle {
    id: vrow
    required property var profile
    property int index: 0

    readonly property bool isActive: !!(profile && profile.active)
    readonly property bool isBusy: !!profile && root.vpnBusyName === profile.name
    property bool hovered: false

    width: parent ? parent.width : 0
    height: 44
    radius: 10
    color: isActive
      ? Util.alpha(root.accent, 0.16)
      : (hovered ? Util.alpha(root.fg, 0.08) : Util.alpha(root.fg, 0.035))
    border.width: 1
    border.color: isActive
      ? Util.alpha(root.accent, 0.55)
      : Util.alpha(root.fg, 0.08)

    Behavior on color { ColorAnimation { duration: Style.duration(120) } }

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      enabled: root.vpnBusyName === ""
      cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
      onEntered: vrow.hovered = true
      onExited: vrow.hovered = false
      onClicked: root.toggleVpn(vrow.index)
    }

    Text {
      id: vpnIcon
      anchors.left: parent.left
      anchors.leftMargin: 10
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: "󰇧"
      color: vrow.isActive ? root.accent : root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.title
    }

    Column {
      anchors.left: vpnIcon.right
      anchors.leftMargin: 10
      anchors.right: vpnState.left
      anchors.rightMargin: 8
      anchors.verticalCenter: parent.verticalCenter
      spacing: 1
      Text {
        textFormat: Text.PlainText
        text: vrow.profile ? String(vrow.profile.name) : ""
        color: root.fg
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.bold: vrow.isActive
        elide: Text.ElideRight
        width: parent.width
      }
      Text {
        textFormat: Text.PlainText
        text: vrow.profile ? NModel.vpnTypeLabel(vrow.profile.type).toUpperCase() : ""
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 0.6
      }
    }

    Text {
      id: vpnState
      anchors.right: parent.right
      anchors.rightMargin: 10
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: vrow.isBusy
        ? (vrow.isActive ? "DISCONNECTING…" : "CONNECTING…")
        : (vrow.isActive ? "CONNECTED" : "OFF")
      color: vrow.isActive ? root.accent : root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: vrow.isActive || vrow.isBusy
      font.letterSpacing: 0.5
    }
  }



  Row {
    id: columnsRow
    width: parent.width
    spacing: 16

    // Left: connection, live traffic, VPN
    Column {
      id: leftColumn
      width: 344
      spacing: 10

    // Current connection hero
    Item {
      width: parent.width
      height: 54

      Rectangle {
        id: heroIconBox
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: 40
        height: 40
        radius: 12
        color: root.kind === "disconnected"
          ? Util.alpha(root.fg, 0.06)
          : Util.alpha(root.accent, 0.16)
        border.width: 1
        border.color: root.kind === "disconnected"
          ? Util.alpha(root.fg, 0.12)
          : Util.alpha(root.accent, 0.40)
        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: root.connectionIcon
          color: root.kind === "disconnected" ? root.muted : root.accent
          font.family: root.fontFamily
          font.pixelSize: Style.font.title
        }
      }

      Column {
        anchors.left: heroIconBox.right
        anchors.leftMargin: 10
        anchors.right: heroRight.left
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2
        Text {
          textFormat: Text.PlainText
          text: root.kind === "wifi"
            ? (root.connectedWifi ? String(root.connectedWifi.name || "Hidden") : "Wi-Fi")
            : (root.kind === "ethernet" ? "Ethernet" : "Not connected")
          color: root.fg
          font.family: root.fontFamily
          font.pixelSize: Style.font.subtitle
          font.bold: true
          elide: Text.ElideRight
          width: parent.width
        }
        Text {
          textFormat: Text.PlainText
          text: {
            if (root.kind === "wifi") return "WI-FI · " + Math.max(0, root.signalStrength) + "%"
            if (root.kind === "ethernet") return "WIRED"
            return root.wifiEnabled ? "WI-FI ON" : "WI-FI OFF"
          }
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 0.8
        }
      }

      Column {
        id: heroRight
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2
        Text {
          anchors.right: parent.right
          textFormat: Text.PlainText
          text: root.info.ip ? String(root.info.ip) : ""
          color: root.fg
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }
        Text {
          anchors.right: parent.right
          textFormat: Text.PlainText
          text: root.info.iface ? String(root.info.iface) : ""
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }
      }
    }

    // Live traffic
    Rectangle {
      width: parent.width
      height: trafficInner.implicitHeight + 20
      radius: 12
      color: Util.alpha(root.fg, 0.035)
      border.width: 1
      border.color: Util.alpha(root.fg, 0.08)

      Column {
        id: trafficInner
        x: 10
        y: 10
        width: parent.width - 20
        spacing: 8

        Item {
          width: parent.width
          height: 14

          Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "LIVE TRAFFIC"
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 1.0
          }
          Text {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.info.iface ? String(root.info.iface) : ""
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }

        Row {
          width: parent.width
          spacing: 12

          Item {
            width: (parent.width - parent.spacing) / 2
            height: 58

            Column {
              anchors.fill: parent
              spacing: 2

              Text {
                textFormat: Text.PlainText
                text: "↓ " + NModel.formatRate(root.rxRate)
                color: root.accent
                font.family: root.fontFamily
                font.pixelSize: Style.font.subtitle
                font.bold: true
              }
              Text {
                textFormat: Text.PlainText
                text: "DOWNLOAD"
                color: root.muted
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.letterSpacing: 0.9
              }
              CpuSparkline {
                width: parent.width
                height: 22
                samples: root.rxSamples
                intervalMs: root.trafficIntervalSec * 1000
                slotCount: root.trafficSlotCount
                capacity: root.trafficCapacity
                headValue: root.rxRate
                nowMs: root.trafficNowMs
                axisMax: root.rxAxisMax
                traceColor: root.accent
                guideColor: root.muted
                showGuides: false
                showStems: false
                lineWidth: 1.3
                dotRadius: 1.8
                haloRadius: 4
              }
            }
          }

          Item {
            width: (parent.width - parent.spacing) / 2
            height: 58

            Column {
              anchors.fill: parent
              spacing: 2

              Text {
                textFormat: Text.PlainText
                text: "↑ " + NModel.formatRate(root.txRate)
                color: Commons.Color.warning
                font.family: root.fontFamily
                font.pixelSize: Style.font.subtitle
                font.bold: true
              }
              Text {
                textFormat: Text.PlainText
                text: "UPLOAD"
                color: root.muted
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.letterSpacing: 0.9
              }
              CpuSparkline {
                width: parent.width
                height: 22
                samples: root.txSamples
                intervalMs: root.trafficIntervalSec * 1000
                slotCount: root.trafficSlotCount
                capacity: root.trafficCapacity
                headValue: root.txRate
                nowMs: root.trafficNowMs
                axisMax: root.txAxisMax
                traceColor: Commons.Color.warning
                guideColor: root.muted
                showGuides: false
                showStems: false
                lineWidth: 1.3
                dotRadius: 1.8
                haloRadius: 4
              }
            }
          }
        }

      }
    }

    // VPN / WireGuard profiles (via NetworkManager)
    Column {
      visible: root.vpnProfiles.length > 0 || root.vpnError !== ""
      width: parent.width
      spacing: 6

      Text {
        textFormat: Text.PlainText
        text: "VPN · WIREGUARD"
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 1.1
      }

      Text {
        visible: root.vpnError !== ""
        width: parent.width
        textFormat: Text.PlainText
        text: root.vpnError
        color: root.urgent
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }

      Repeater {
        model: root.vpnProfiles
        delegate: Item {
          id: vpnDelegate
          required property var modelData
          required property int index
          width: leftColumn.width
          height: 44
          VpnRow {
            id: vpnRowItem
            width: parent.width
            profile: vpnDelegate.modelData
            index: vpnDelegate.index
          }
        }
      }

      Text {
        visible: root.vpnError !== ""
        width: parent.width
        textFormat: Text.PlainText
        text: root.vpnError
        color: root.urgent
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }
    }

    // Link + DNS details
    Rectangle {
      visible: root.connectionDetails.length > 0 || root.dnsServers.length > 0
        || root.info.rx_bytes !== undefined || root.info.tx_bytes !== undefined
      width: parent.width
      height: detailsInner.implicitHeight + 20
      radius: 12
      color: Util.alpha(root.fg, 0.035)
      border.width: 1
      border.color: Util.alpha(root.fg, 0.08)

      Column {
        id: detailsInner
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
            text: "CONNECTION DETAILS"
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 1.0
          }
          Text {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.info.type ? String(root.info.type).toUpperCase() : ""
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }

        Grid {
          visible: root.connectionDetails.length > 0
          width: parent.width
          columns: 2
          columnSpacing: 16
          rowSpacing: 4

          Repeater {
            model: root.connectionDetails
            delegate: Item {
              id: detailCell
              required property var modelData
              width: (parent.width - parent.columnSpacing) / 2
              height: 14

              Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: String(detailCell.modelData.label || "")
                color: root.muted
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.letterSpacing: 0.4
              }
              Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: String(detailCell.modelData.value || "")
                color: root.fg
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                elide: Text.ElideLeft
              }
            }
          }
        }

        Rectangle {
          visible: root.dnsServers.length > 0 && root.connectionDetails.length > 0
          width: parent.width
          height: 1
          color: Util.alpha(root.fg, 0.08)
        }

        Column {
          visible: root.dnsServers.length > 0
          width: parent.width
          spacing: 4

          Item {
            width: parent.width
            height: 14

            Text {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "PRIMARY DNS"
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 0.4
            }
            Text {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: root.dnsServers.length > 0 ? String(root.dnsServers[0]) : "—"
              color: root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideLeft
            }
          }

          Item {
            width: parent.width
            height: 14

            Text {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "SECONDARY DNS"
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 0.4
            }
            Text {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: root.dnsServers.length > 1 ? String(root.dnsServers[1]) : "—"
              color: root.dnsServers.length > 1 ? root.fg : root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideLeft
            }
          }
        }

        Rectangle {
          visible: root.info.rx_bytes !== undefined || root.info.tx_bytes !== undefined
          width: parent.width
          height: 1
          color: Util.alpha(root.fg, 0.08)
        }

        Column {
          visible: root.info.rx_bytes !== undefined || root.info.tx_bytes !== undefined
          width: parent.width
          spacing: 4

          Item {
            width: parent.width
            height: 14

            Text {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "DATA RECEIVED"
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 0.4
            }
            Text {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: root.info.rx_bytes !== undefined ? NModel.formatBytes(Number(root.info.rx_bytes)) : "—"
              color: root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideLeft
            }
          }

          Item {
            width: parent.width
            height: 14

            Text {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "DATA SENT"
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 0.4
            }
            Text {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: root.info.tx_bytes !== undefined ? NModel.formatBytes(Number(root.info.tx_bytes)) : "—"
              color: root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideLeft
            }
          }
        }
      }
    }

    }

    // Right: Wi-Fi networks, network latency
    Column {
      id: rightColumn
      width: parent.width - leftColumn.width - columnsRow.spacing
      spacing: 10

    // Wi-Fi networks
    Column {
      visible: root.wifiStationAvailable
      width: parent.width
      spacing: 6

      Item {
        width: parent.width
        height: 22

        Text {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.scanning ? "WI-FI NETWORKS · SCANNING…" : "WI-FI NETWORKS"
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 1.1
        }

        Rectangle {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          width: wifiToggleText.implicitWidth + 18
          height: 22
          radius: 8
          color: wifiToggleArea.containsMouse ? Util.alpha(root.fg, 0.12) : Util.alpha(root.fg, 0.05)
          border.width: 1
          border.color: root.wifiEnabled ? Util.alpha(root.accent, 0.45) : Util.alpha(root.fg, 0.12)
          Text {
            id: wifiToggleText
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.wifiEnabled ? "WIFI ON" : "WIFI OFF"
            color: root.wifiEnabled ? root.accent : root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 0.6
          }
          MouseArea {
            id: wifiToggleArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.toggleWifi()
          }
        }
      }

      ListView {
        id: networkList
        visible: root.wifiNetworks.length > 0
        width: parent.width
        height: Math.min(root.wifiListContentHeight, 194)
        spacing: 4
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        model: root.wifiNetworks

        delegate: Item {
          id: wifiDelegate
          required property var modelData
          required property int index
          width: ListView.view.width
          height: wifiRowItem.height
          WifiRow {
            id: wifiRowItem
            width: parent.width
            net: wifiDelegate.modelData
            index: wifiDelegate.index
          }
        }
      }

      Text {
        visible: root.wifiNetworks.length === 0
        textFormat: Text.PlainText
        text: root.wifiEnabled ? "No Wi-Fi networks found" : "Wi-Fi is turned off"
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }
    }

    // Network latency probes
    Rectangle {
      width: parent.width
      height: latencyInner.implicitHeight + 20
      radius: 12
      color: Util.alpha(root.fg, 0.035)
      border.width: 1
      border.color: Util.alpha(root.fg, 0.08)

      Column {
        id: latencyInner
        x: 10
        y: 10
        width: parent.width - 20
        spacing: 2

        Text {
          textFormat: Text.PlainText
          text: "NETWORK LATENCY"
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 1.1
        }

        LatencyRow {
          width: parent.width
          height: 40
          name: root.latNameInternet
          host: root.latHostInternet
          glyph: "󰖟"
          goodMs: root.latGoodInternet
          fairMs: root.latFairInternet
          intervalSec: root.latIntervalSec
          spanSeconds: root.latSpanSec
          animated: root.active
          samples: root.latSamplesInternet
          revision: root.latRevInternet
          fontFamily: root.fontFamily
          textPrimary: root.fg
          textMeta: root.textMeta
          goodColor: root.goodColor
          fairColor: root.fairColor
          poorColor: root.poorColor
          downColor: root.urgent
        }
      }
    }

    Text {
      visible: root.failureReason !== "" && root.failureSsid === ""
      width: parent.width
      textFormat: Text.PlainText
      text: root.failureReason
      color: root.urgent
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }
    }
  }
}
