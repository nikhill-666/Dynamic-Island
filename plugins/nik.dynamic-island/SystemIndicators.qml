import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

// Live Omarchy indicator states for the pill: stay awake, do not disturb,
// night light and screen recording. Uses the same state files/commands as the
// stock bar indicators, polled only while the expanded pill is visible.
Item {
  id: root

  property bool active: true
  property bool stayAwake: false
  property bool dnd: false
  property bool nightLight: false
  property bool recording: false
  property bool vpn: false
  property bool vpnConnected: false
  property bool vpnBusy: false
  property string vpnState: "Unknown"
  property string vpnName: ""

  readonly property string home: Quickshell.env("HOME")
  readonly property string stayAwakePath: home + "/.local/state/omarchy/indicators/stay-awake"
  readonly property string stayAwakeDir: home + "/.local/state/omarchy/indicators"
  readonly property string quietPath: home + "/.local/state/omarchy/notifications/quiet.json"

  visible: false
  width: 0
  height: 0

  function refresh() {
    if (!stayAwakeProc.running) stayAwakeProc.running = true
    if (!nightProc.running) nightProc.running = true
    if (!recProc.running) recProc.running = true
    if (!vpnProc.running) vpnProc.running = true
    quietFile.reload()
  }

  function updateVpnState(raw) {
    // WireGuard / VPN state from NetworkManager.
    var active = false
    var firstName = ""
    var activeName = ""
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var p = lines[i].split(":")
      if (p.length >= 3 && /vpn|wireguard/i.test(String(p[1] || ""))) {
        if (firstName === "") firstName = String(p[0])
        if (String(p[2]) === "yes") {
          active = true
          activeName = String(p[0])
        }
      }
    }
    root.vpnName = active ? activeName : firstName
    root.vpnState = active ? "Connected" : "Disconnected"
    root.vpnConnected = active
    root.vpn = active
  }

  function parseQuiet(raw) {
    var on = false
    try {
      var data = JSON.parse(String(raw || ""))
      on = !!(data && data.dnd === true)
    } catch (e) {
      on = false
    }
    root.dnd = on
  }

  function parseNight(raw) {
    var m = /[0-9]+/.exec(String(raw || ""))
    var temp = m ? Number(m[0]) : null
    root.nightLight = temp !== null && temp < 6000
  }

  function toggleKey(key) {
    if (key === "stayAwake") {
      Quickshell.execDetached(["omarchy-shell", "idle", "toggle"])
    } else if (key === "dnd") {
      // Prefer the in-shell IPC registry so the toggle does not depend on the
      // omarchy-shell CLI/PATH being available; fall back to the CLI.
      var res = IpcRegistry.call("notifications", "toggleDnd", [])
      if (res && res.ran) {
        root.dnd = String(res.output || "").trim() === "on"
      } else {
        Quickshell.execDetached(["omarchy-shell", "notifications", "toggleDnd"])
      }
    } else if (key === "nightLight") {
      Quickshell.execDetached(["omarchy-shell", "nightlight", "toggle"])
    } else if (key === "recording") {
      if (root.recording) {
        Quickshell.execDetached(["omarchy-capture-screenrecording", "--stop-recording"])
      } else {
        Quickshell.execDetached(["omarchy-menu", "toggle", "trigger.capture.screenrecord"])
      }
    } else if (key === "vpn" && root.vpnName !== "") {
      Quickshell.execDetached(["nmcli", "connection", root.vpnConnected ? "down" : "up", root.vpnName])
    }
    refreshSoonTimer.restart()
  }

  onActiveChanged: {
    if (active) {
      refresh()
      pollTimer.restart()
    } else {
      pollTimer.stop()
    }
  }

  Component.onCompleted: {
    if (active) {
      refresh()
      pollTimer.restart()
    }
  }

  Timer {
    id: pollTimer
    interval: 1500
    repeat: true
    running: false
    onTriggered: root.refresh()
  }

  Timer {
    id: refreshSoonTimer
    interval: 450
    repeat: false
    onTriggered: root.refresh()
  }

  // Stay awake is a state file; watch the state directory like omarchy.idle.
  FileView {
    id: stayAwakeDirWatcher
    path: root.stayAwakeDir
    watchChanges: true
    printErrors: false
    onFileChanged: if (!stayAwakeProc.running) stayAwakeProc.running = true
  }

  Process {
    id: stayAwakeProc
    running: false
    command: ["test", "-e", root.stayAwakePath]
    onExited: function(code) { root.stayAwake = code === 0 }
  }

  // DND is persisted in quiet.json.
  FileView {
    id: quietFile
    path: root.quietPath
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: root.parseQuiet(text())
    onLoadFailed: function() { root.dnd = false }
    onFileChanged: reload()
  }

  // Night light has no state file; read the hyprsunset temperature.
  Process {
    id: nightProc
    running: false
    command: ["hyprctl", "hyprsunset", "temperature"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.parseNight(text)
    }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(code) { if (code !== 0) root.nightLight = false }
  }

  // Screen recording is identified by the recorder process itself, matching
  // omarchy-capture-screenrecording --status without running the full script.
  Process {
    id: recProc
    running: false
    command: ["omarchy-capture-screenrecording-process"]
    stdout: StdioCollector { waitForEnd: true }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(code) { root.recording = code === 0 }
  }

  // WireGuard / VPN state from NetworkManager, polled only while visible.
  Process {
    id: vpnProc
    running: false
    command: ["nmcli", "-t", "-f", "NAME,TYPE,ACTIVE", "connection", "show"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.updateVpnState(text)
    }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(code) { if (code !== 0) root.updateVpnState("") }
  }
}
