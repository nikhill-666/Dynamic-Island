import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Services.Pipewire
import qs.Commons
import qs.Commons as Commons
import "BluetoothModel.js" as Model

// Inline Bluetooth panel for the island, backed by Quickshell.Bluetooth and
// the same omarchy-bluetooth helper as the stock omarchy.bluetooth widget.
Item {
  id: root

  property bool active: false
  property string fontFamily: Style.font.family

  property var pendingActions: ({})
  property var expandedDiscoveryGroups: ({})
  property bool owesDiscoveryStop: false
  property var pendingAudioOutputDevice: null
  property int pendingAudioOutputAttempts: 0

  readonly property var adapter: Bluetooth.defaultAdapter
  readonly property var devices: Bluetooth.devices ? Bluetooth.devices.values : []
  readonly property var pipewireNodes: Pipewire.nodes ? Pipewire.nodes.values : []

  readonly property var deviceGroups: Model.deviceLists(devices)
  readonly property var connectedDevices: deviceGroups.connected || []
  readonly property var knownDevices: deviceGroups.known || []
  readonly property var discoveredDevices: deviceGroups.discovered || []
  readonly property var discoveredRows: Model.discoveryRows(discoveredDevices, expandedDiscoveryGroups, "")

  readonly property var connectedRows: {
    var rows = []
    for (var i = 0; i < connectedDevices.length; i++)
      rows.push(Model.deviceRow(connectedDevices[i]))
    return rows
  }
  readonly property var knownRows: {
    var rows = []
    for (var i = 0; i < knownDevices.length; i++)
      rows.push(Model.deviceRow(knownDevices[i]))
    return rows
  }

  readonly property string icon: {
    if (!adapter) return "󰂲"
    if (!adapter.enabled) return "󰂲"
    if (connectedDevices.length > 0) return "󰂱"
    return "󰂯"
  }
  readonly property string statusText: {
    if (!adapter) return "NO ADAPTER"
    if (!adapter.enabled) return "TURNED OFF"
    if (connectedDevices.length > 0)
      return "ON · " + connectedDevices.length + " CONNECTED"
    return adapter.discovering ? "ON · SCANNING" : "ON"
  }
  readonly property bool hasAnyRow: connectedRows.length > 0 || knownRows.length > 0
    || (!!adapter && adapter.enabled && adapter.discovering && discoveredRows.length > 0)

  readonly property color fg: Commons.Color.popups.text
  readonly property color muted: Util.alpha(Commons.Color.popups.text, 0.52)
  readonly property color faint: Util.alpha(Commons.Color.popups.text, 0.32)
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: Commons.Color.urgent

  implicitWidth: 688
  implicitHeight: mainColumn.implicitHeight

  function deviceLabel(device) { return Model.deviceLabel(device) }
  function isUuidLike(value) { return Model.isUuidLike(value) }
  function isAddressLike(value) { return Model.isAddressLike(value) }
  function hasHumanName(device) { return Model.hasHumanName(device) }
  function cloneMap(map) { return Model.cloneMap(map) }
  function pendingAction(address) { return Model.pendingAction(pendingActions, address) }

  function setPendingAction(address, action) {
    if (!address) return
    pendingActions = Model.withPendingAction(pendingActions, address, action)
    if (action) pendingTimeout.restart()
  }

  function deviceFor(row) {
    if (!row || row.groupKey || !row.address) return null
    var address = String(row.address).toLowerCase()
    for (var i = 0; i < devices.length; i++) {
      var d = devices[i]
      if (d && String(d.address || "").toLowerCase() === address) return d
    }
    return null
  }

  function deviceCommand(action, address) {
    return ["omarchy-bluetooth", action, "--", address]
  }

  function runDeviceAction(device, action, pending) {
    if (!device || !device.address) return
    setPendingAction(device.address, pending)
    Quickshell.execDetached(deviceCommand(action, device.address))
  }

  function connectDevice(device) {
    if (!device || device.connected) return
    if (device.paired || device.bonded || device.trusted) runDeviceAction(device, "connect", "connecting")
    else runDeviceAction(device, "pair", "connecting")
  }

  function disconnectDevice(device) {
    if (!device || !device.address || !device.connected) return
    setPendingAction(device.address, "disconnecting")
    if (device.disconnect) device.disconnect()
    Quickshell.execDetached(deviceCommand("disconnect", device.address))
  }

  function forgetDevice(device) {
    if (!device || !device.address) return
    runDeviceAction(device, "forget", "forgetting")
  }

  function toggleBluetooth() {
    if (!adapter) return
    Quickshell.execDetached(["omarchy-bluetooth", adapter.enabled ? "off" : "on"])
  }

  function toggleDiscoveryGroup(row) {
    var expanded = Model.cloneMap(expandedDiscoveryGroups)
    if (row.expanded) delete expanded[row.groupKey]
    else expanded[row.groupKey] = true
    expandedDiscoveryGroups = expanded
  }

  function syncPendingActions() {
    var next = cloneMap(pendingActions)
    var changed = false
    for (var address in next) {
      var action = next[address]
      var found = null
      for (var i = 0; i < devices.length; i++) {
        var d = devices[i]
        if (d && String(d.address || "").toLowerCase() === address.toLowerCase()) {
          found = d
          break
        }
      }
      var finishedConnecting = action === "connecting" && found && found.connected
      if (finishedConnecting
          || (action === "disconnecting" && found && !found.connected)
          || (action === "forgetting" && (!found || (!found.paired && !found.bonded && !found.trusted)))) {
        if (finishedConnecting && found) scheduleAudioOutputSwitch(found)
        delete next[address]
        changed = true
      }
    }
    if (changed) pendingActions = next
  }

  // ---- Bluetooth audio output switching (same as stock panel) ------------
  function audioSinks() {
    var sinks = []
    for (var i = 0; i < pipewireNodes.length; i++) {
      var node = pipewireNodes[i]
      if (node && node.isSink && !node.isStream) sinks.push(node)
    }
    return sinks
  }
  function bluetoothAudioSink(device) {
    var sinks = audioSinks()
    for (var i = 0; i < sinks.length; i++) {
      if (Model.bluetoothSinkMatchesDevice(sinks[i], device)) return sinks[i]
    }
    return null
  }
  function setDefaultAudioSink(sink) {
    if (!sink) return
    Pipewire.preferredDefaultAudioSink = sink
    if (sink.id !== undefined && sink.name) {
      Quickshell.execDetached([
        "omarchy-audio-output-set-default",
        String(sink.id),
        String(sink.name)
      ])
    }
  }
  function scheduleAudioOutputSwitch(device) {
    pendingAudioOutputDevice = {
      address: device && device.address ? device.address : "",
      name: device && device.name ? device.name : "",
      deviceName: device && device.deviceName ? device.deviceName : ""
    }
    pendingAudioOutputAttempts = 0
    audioSwitchTimer.restart()
  }
  function switchPendingAudioOutput() {
    if (!pendingAudioOutputDevice) return
    var sink = bluetoothAudioSink(pendingAudioOutputDevice)
    if (sink) {
      setDefaultAudioSink(sink)
      pendingAudioOutputDevice = null
      audioSwitchTimer.stop()
      return
    }
    pendingAudioOutputAttempts += 1
    if (pendingAudioOutputAttempts >= 8) {
      pendingAudioOutputDevice = null
      return
    }
    audioSwitchTimer.restart()
  }

  // ---- discovery lifecycle ----------------------------------------------
  onActiveChanged: {
    if (active) {
      if (adapter !== null && adapter.discovering) owesDiscoveryStop = true
      expandedDiscoveryGroups = ({})
      if (adapter !== null && adapter.enabled && !adapter.discovering) {
        owesDiscoveryStop = true
        adapter.discovering = true
      }
    }
  }

  Connections {
    target: root.adapter
    function onDiscoveringChanged() {
      if (root.adapter && !root.adapter.discovering) root.owesDiscoveryStop = false
    }
  }

  Component.onDestruction: {
    if (root.owesDiscoveryStop && root.adapter !== null && root.adapter.discovering)
      root.adapter.discovering = false
  }

  Timer {
    id: discoveryRetry
    interval: 1000
    repeat: true
    triggeredOnStart: true
    running: root.active && root.adapter !== null && root.adapter.enabled && !root.adapter.discovering
    onTriggered: {
      root.owesDiscoveryStop = true
      root.adapter.discovering = true
    }
  }

  Timer {
    id: discoveryStop
    interval: 1000
    repeat: true
    property int attempts: 0
    running: !root.active && root.owesDiscoveryStop
      && root.adapter !== null && root.adapter.discovering === true
    onRunningChanged: if (running) attempts = 0
    onTriggered: {
      attempts += 1
      if (attempts > 3) { root.owesDiscoveryStop = false; return }
      root.adapter.discovering = false
    }
  }

  Timer {
    id: pendingTimeout
    interval: 20000
    repeat: false
    onTriggered: root.pendingActions = ({})
  }

  Timer {
    id: audioSwitchTimer
    interval: 500
    repeat: false
    onTriggered: root.switchPendingAudioOutput()
  }

  Connections {
    target: root
    function onDevicesChanged() { root.syncPendingActions() }
  }

  // ---- UI ----------------------------------------------------------------
  component PanelText: Text {
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
    color: root.fg
    textFormat: Text.PlainText
    elide: Text.ElideRight
  }

  component SectionHeader: Text {
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
    font.letterSpacing: 1.0
    color: root.muted
    textFormat: Text.PlainText
  }

  component DeviceRow: Rectangle {
    id: row
    property var dev: null
    property string sectionName: ""
    property bool isDiscovered: false

    readonly property bool isGroup: !!(dev && dev.groupKey)
    readonly property bool isConnected: !!(dev && dev.connected)
    readonly property bool suspicious: false
    readonly property string action: root.pendingAction(dev && !isGroup ? dev.address : "")
    readonly property int devState: dev && dev.state !== undefined ? dev.state : -1
    readonly property bool forgetAvailable: !isGroup && !isDiscovered
      && (sectionName === "known" || sectionName === "connected")
    readonly property string rowName: {
      if (!dev) return "Device"
      if (isGroup) return String(dev.name || "Device") + " (" + Number(dev.groupCount || 0) + ")"
      return root.deviceLabel(dev) || "Device"
    }
    readonly property string status: {
      if (!dev || isGroup) return ""
      if (dev.showAddress && action === "" && devState !== 3 && !dev.pairing) return dev.address
      if (action === "forgetting") return "Forgetting…"
      if (action === "disconnecting" || devState === 2) return "Disconnecting…"
      if (isConnected) {
        if (dev.batteryAvailable) return Math.round(Number(dev.battery) * 100) + "% battery"
        return sectionName === "connected" ? "Connected" : "Connected"
      }
      if (action === "connecting" || devState === 3 || dev.pairing === true)
        return isDiscovered ? "Pairing…" : "Connecting…"
      if (dev.showAddress) return dev.address
      return ""
    }
    readonly property color ink: isConnected ? root.fg
      : (action !== "" || devState === 3 || (dev && dev.pairing) ? root.fg : root.muted)

    width: parent.width
    height: rowContent.implicitHeight + 18
    radius: 10
    color: rowMouse.containsMouse ? Util.alpha(root.fg, 0.08) : Util.alpha(root.fg, 0.035)
    border.width: 1
    border.color: rowMouse.containsMouse ? Util.alpha(root.fg, 0.16) : Util.alpha(root.fg, 0.08)

    Behavior on color { ColorAnimation { duration: Style.duration(120) } }

    MouseArea {
      id: rowMouse
      anchors.fill: parent
      anchors.rightMargin: forgetButton.visible ? forgetButton.width + 14 : 0
      hoverEnabled: true
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      cursorShape: Qt.PointingHandCursor
      onClicked: function(mouse) {
        if (!row.dev) return
        if (row.isGroup) {
          if (mouse.button === Qt.LeftButton) root.toggleDiscoveryGroup(row.dev)
          return
        }
        var device = root.deviceFor(row.dev)
        if (!device) return
        if (row.action !== "") return
        if (mouse.button === Qt.RightButton) {
          if (row.isConnected) root.disconnectDevice(device)
          else if (!row.isDiscovered) root.forgetDevice(device)
          return
        }
        if (row.isConnected) root.disconnectDevice(device)
        else root.connectDevice(device)
      }
    }

    Item {
      id: rowContent
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.leftMargin: 10
      anchors.rightMargin: forgetButton.visible ? forgetButton.width + 14 : 10
      anchors.verticalCenter: parent.verticalCenter
      implicitHeight: Math.max(deviceIcon.implicitHeight, info.implicitHeight)

      Text {
        id: deviceIcon
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: row.isGroup ? (row.dev.expanded ? "⌄" : "›")
          : (row.isConnected ? "󰂱" : "󰂯")
        color: row.isConnected ? root.accent : root.faint
        font.family: root.fontFamily
        font.pixelSize: Style.font.title
      }

      Column {
        id: info
        anchors.left: deviceIcon.right
        anchors.leftMargin: 10
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: row.rowName
          color: row.ink
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          font.bold: row.isConnected
          elide: Text.ElideRight
        }

        Text {
          width: parent.width
          visible: row.status !== ""
          textFormat: Text.PlainText
          text: row.status
          color: row.isConnected ? root.accent : root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }
    }

    Rectangle {
      id: forgetButton
      visible: row.forgetAvailable
      anchors.right: parent.right
      anchors.rightMargin: 10
      anchors.verticalCenter: parent.verticalCenter
      width: 28
      height: 28
      radius: 8
      color: forgetMouse.containsMouse
        ? Util.alpha(root.urgent, 0.18)
        : Util.alpha(root.fg, 0.04)
      border.width: 1
      border.color: forgetMouse.containsMouse
        ? Util.alpha(root.urgent, 0.45)
        : Util.alpha(root.fg, 0.10)

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: row.action === "forgetting" ? "…" : "󰅙"
        color: forgetMouse.containsMouse ? root.urgent : root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.title
      }

      MouseArea {
        id: forgetMouse
        anchors.fill: parent
        hoverEnabled: true
        enabled: row.action === ""
        cursorShape: Qt.PointingHandCursor
        onClicked: {
          var device = root.deviceFor(row.dev)
          if (device) root.forgetDevice(device)
        }
      }
    }
  }

  Column {
    id: mainColumn
    width: parent.width
    spacing: 10

    // Header
    Item {
      width: parent.width
      height: 46

      Row {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: 10

        Rectangle {
          width: 38
          height: 38
          radius: 12
          color: root.adapter && root.adapter.enabled
            ? Util.alpha(root.accent, 0.16)
            : Util.alpha(root.fg, 0.04)
          border.width: 1
          border.color: root.adapter && root.adapter.enabled
            ? Util.alpha(root.accent, 0.35)
            : Util.alpha(root.fg, 0.08)

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.icon
            color: root.adapter && root.adapter.enabled ? root.accent : root.faint
            font.family: root.fontFamily
            font.pixelSize: Style.font.iconLarge
          }
        }

        Column {
          anchors.verticalCenter: parent.verticalCenter
          spacing: 2

          Text {
            textFormat: Text.PlainText
            text: "BLUETOOTH"
            color: root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 1.1
          }

          Text {
            textFormat: Text.PlainText
            text: root.statusText
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 0.6
          }
        }
      }

      // Power switch
      Rectangle {
        id: powerSwitch
        visible: !!root.adapter
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: 40
        height: 22
        radius: 11
        color: root.adapter && root.adapter.enabled
          ? Util.alpha(root.accent, 0.85)
          : Util.alpha(root.fg, 0.16)
        Behavior on color { ColorAnimation { duration: Style.duration(150) } }

        Item {
          anchors.centerIn: parent
          width: parent.width + 26
          height: parent.height + 22
          visible: root.adapter && root.adapter.enabled
          opacity: visible ? 1 : 0
          layer.enabled: visible
          layer.smooth: true
          layer.effect: MultiEffect {
            blurEnabled: true
            blur: 0.85
            blurMax: 24
          }
          Rectangle {
            anchors.fill: parent
            anchors.margins: 7
            radius: height / 2
            color: Util.alpha(root.accent, 0.32)
          }
          Behavior on opacity { NumberAnimation { duration: Style.duration(180) } }
        }

        Rectangle {
          width: 16
          height: 16
          radius: 8
          anchors.verticalCenter: parent.verticalCenter
          x: root.adapter && root.adapter.enabled ? powerSwitch.width - width - 3 : 3
          color: root.adapter && root.adapter.enabled ? Commons.Color.background : root.fg
          Behavior on x {
            NumberAnimation { duration: Style.duration(160); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
          }
        }

        MouseArea {
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.toggleBluetooth()
        }
      }
    }

    Rectangle {
      width: parent.width
      height: 1
      color: Util.alpha(root.fg, 0.10)
    }

    // Connected devices
    Column {
      visible: root.connectedRows.length > 0
      width: parent.width
      spacing: 6

      SectionHeader { text: "CONNECTED" }

      Repeater {
        model: root.connectedRows
        delegate: DeviceRow {
          required property var modelData
          width: parent.width
          dev: modelData
          sectionName: "connected"
          isDiscovered: false
        }
      }
    }

    // Paired + available devices, scrollable and capped.
    Item {
      visible: root.knownRows.length > 0
        || (!!root.adapter && root.adapter.enabled && root.adapter.discovering && root.discoveredRows.length > 0)
      width: parent.width
      implicitHeight: Math.min(scrollColumn.implicitHeight, 420)
      height: implicitHeight

      Flickable {
        id: scrollFlick
        anchors.fill: parent
        anchors.rightMargin: 6
        contentWidth: width
        contentHeight: scrollColumn.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
          id: scrollColumn
          width: scrollFlick.width
          spacing: 6

          SectionHeader {
            visible: root.knownRows.length > 0
            text: "PAIRED"
          }

          Repeater {
            model: root.knownRows
            delegate: DeviceRow {
              required property var modelData
              width: parent.width
              dev: modelData
              sectionName: "known"
              isDiscovered: false
            }
          }

          SectionHeader {
            visible: root.knownRows.length > 0 && root.adapter !== null
              && root.adapter.enabled && root.adapter.discovering && root.discoveredRows.length > 0
            text: "AVAILABLE"
          }

          Repeater {
            model: (root.adapter !== null && root.adapter.enabled && root.adapter.discovering)
              ? root.discoveredRows : []
            delegate: DeviceRow {
              required property var modelData
              width: parent.width
              dev: modelData
              sectionName: "discovered"
              isDiscovered: true
            }
          }
        }
      }

      Rectangle {
        visible: scrollFlick.contentHeight > scrollFlick.height && scrollFlick.height > 0
        anchors.right: parent.right
        width: 2
        radius: 1
        height: Math.max(12, scrollFlick.height * scrollFlick.height / Math.max(1, scrollFlick.contentHeight))
        y: scrollFlick.visibleArea.yPosition * scrollFlick.height
        color: Util.alpha(root.fg, 0.20)
      }
    }

    Text {
      visible: !root.hasAnyRow
      width: parent.width
      textFormat: Text.PlainText
      text: !root.adapter ? "No Bluetooth adapter."
        : !root.adapter.enabled ? "Turn Bluetooth on to scan for devices."
        : root.adapter.discovering ? "Scanning for devices…"
        : "No paired or available devices."
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      wrapMode: Text.WordWrap
    }
  }
}
