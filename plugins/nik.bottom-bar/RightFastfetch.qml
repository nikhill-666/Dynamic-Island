import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons

// Upper/lower right sidebar panel: animated teletype fastfetch readout.
Item {
  id: root

  property bool active: false
  property string fontFamily: Style.font.family
  property color fg: Commons.Color.popups.text
  property color accent: Commons.Color.accent
  property color muted: Util.alpha(Commons.Color.popups.text, 0.52)

  width: 244
  height: 276

  property string fullText: ""
  property int typedChars: 0
  property bool cursorOn: true
  property double lastFetch: 0
  property string lastError: ""

  readonly property string shownText: root.fullText.substring(0, root.typedChars)
  readonly property bool complete: root.fullText.length > 0
    && root.typedChars >= root.fullText.length

  function trim(value, size) {
    var s = String(value === undefined || value === null ? "" : value)
      .replace(/\s+/g, " ").trim()
    return s.length > size ? s.slice(0, size - 1) + "…" : s
  }

  function gib(bytes) {
    var n = Number(bytes)
    if (!isFinite(n) || n < 0) return "0.0"
    return (n / 1073741824).toFixed(1)
  }

  function uptimeText(seconds) {
    var s = Math.max(0, Math.floor(Number(seconds) || 0))
    var d = Math.floor(s / 86400)
    var h = Math.floor((s % 86400) / 3600)
    var m = Math.floor((s % 3600) / 60)
    if (d > 0) return d + "d " + h + "h " + m + "m"
    if (h > 0) return h + "h " + m + "m"
    return m + "m"
  }

  function buildText(raw) {
    var data = null
    try { data = JSON.parse(String(raw || "[]")) } catch (e) { data = null }
    if (!Array.isArray(data) || data.length === 0) return root.fallback("invalid fastfetch response")
    var byType = ({})
    for (var i = 0; i < data.length; i++) {
      if (data[i] && data[i].type) byType[data[i].type] = data[i].result
    }
    var title = byType.Title || {}
    var os = byType.OS || {}
    var host = byType.Host || {}
    var kernel = byType.Kernel || {}
    var uptime = byType.Uptime || {}
    var packages = byType.Packages || {}
    var shell = byType.Shell || {}
    var wm = byType.WM || {}
    var cpu = byType.CPU || {}
    var memory = byType.Memory || {}
    var disks = Array.isArray(byType.Disk) ? byType.Disk : []
    var disk = disks.length > 0 ? disks[0] : null
    var localip = Array.isArray(byType.LocalIp) && byType.LocalIp.length > 0
      ? byType.LocalIp[0] : null

    var lines = []
    lines.push("MU/TH/UR // SYSTEM PROFILE")
    lines.push("---------------------------")
    lines.push("  " + root.trim(String(title.userName || "user") + "@"
      + String(title.hostName || "localhost"), 28))
    lines.push("OS " + root.trim(String(os.prettyName || os.name || "Linux") + " "
      + String(os.versionID || ""), 29))
    lines.push("KERNEL " + root.trim(String(kernel.release || kernel.name || "Linux"), 25))
    lines.push("UPTIME " + root.trim(root.uptimeText(uptime.uptime), 25))
    lines.push("WM " + root.trim(String(wm.prettyName || "Hyprland") + " "
      + String(wm.version || ""), 27))
    lines.push("HOST " + root.trim(String(host.family || host.name || "unknown"), 25))
    lines.push("CPU " + root.trim(String(cpu.cpu || "unknown"), 26))
    var memTotal = Number(memory.total) || 0
    var memUsed = Number(memory.used) || 0
    lines.push("MEM " + root.gib(memUsed) + " / " + root.gib(memTotal) + " GiB ("
      + (memTotal > 0 ? Math.round(memUsed / memTotal * 100) : 0) + "%)")
    if (disk && disk.bytes) {
      var dTotal = Number(disk.bytes.total) || 0
      var dFree = Number(disk.bytes.free) || 0
      lines.push("DISK " + root.gib(Math.max(0, dTotal - dFree)) + " / "
        + root.gib(dTotal) + " GiB")
    }
    if (localip) {
      lines.push("LAN " + root.trim(String(localip.ipv4 || "—")
        + (localip.name ? " (" + localip.name + ")" : ""), 25))
    }
    lines.push("PKGS " + String(packages.all || 0) + " · SH "
      + root.trim(String(shell.prettyName || shell.exePath || "sh").split("/").pop(), 12))
    return lines.join("\n")
  }

  function fallback(reason) {
    return [
      "MU/TH/UR // SYSTEM PROFILE",
      "---------------------------",
      "FASTFETCH UNAVAILABLE",
      String(reason || ""),
      "",
      "Install fastfetch and reopen."
    ].join("\n")
  }

  function startTyping() {
    if (root.fullText === "") return
    root.typedChars = 0
    cursorTimer.restart()
    typeTimer.restart()
  }

  function refresh() {
    if (fetchProc.running) return
    fetchProc.running = true
  }

  onActiveChanged: {
    if (root.active) {
      if (root.fullText === "") root.refresh()
      else root.startTyping()
      if (root.lastFetch === 0 || Date.now() - root.lastFetch > 30000) root.refresh()
      typeTimer.restart()
      cursorTimer.restart()
    } else {
      typeTimer.stop()
      cursorTimer.stop()
      holdTimer.stop()
    }
  }

  Component.onCompleted: if (root.active) root.refresh()

  Process {
    id: fetchProc
    running: false
    command: ["fastfetch", "--format", "json", "--config", "none", "--logo", "none",
      "--structure", "title:os:host:kernel:uptime:packages:shell:wm:cpu:memory:disk:localip"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.lastError = ""
        root.fullText = root.buildText(text)
        root.lastFetch = Date.now()
        if (root.active) root.startTyping()
      }
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var msg = String(text || "").trim().split("\n").pop()
        if (msg.length > 0) root.lastError = msg.slice(0, 80)
      }
    }
    onExited: function(code) {
      if (code !== 0 && root.fullText === "") {
        root.fullText = root.fallback(root.lastError || ("fastfetch exited " + code))
        root.lastFetch = Date.now()
      }
    }
  }

  Timer {
    id: typeTimer
    interval: 16
    repeat: true
    running: false
    onTriggered: {
      if (root.typedChars < root.fullText.length) {
        root.typedChars = Math.min(root.fullText.length, root.typedChars + 2)
      } else {
        typeTimer.stop()
        if (root.active) holdTimer.restart()
      }
    }
  }

  Timer {
    id: cursorTimer
    interval: 520
    repeat: true
    running: false
    onTriggered: root.cursorOn = !root.cursorOn
  }

  Timer {
    id: holdTimer
    interval: 5200
    repeat: false
    onTriggered: {
      if (!root.active) return
      if (root.lastFetch === 0 || Date.now() - root.lastFetch > 45000) root.refresh()
      else root.startTyping()
    }
  }

  Column {
    anchors.fill: parent
    spacing: 8

    Row {
      width: parent.width
      spacing: 6

      Rectangle {
        width: 6
        height: 6
        radius: 3
        anchors.verticalCenter: parent.verticalCenter
        color: root.active ? root.accent : root.muted
      }
      Text {
        textFormat: Text.PlainText
        text: "FASTFETCH · LIVE"
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
        font.letterSpacing: 1.1
      }
    }

    Rectangle {
      width: parent.width
      height: 1
      color: Util.alpha(root.fg, 0.10)
    }

    Item {
      width: parent.width
      height: parent.height - 36

      Text {
        anchors.fill: parent
        textFormat: Text.PlainText
        text: root.shownText + (root.cursorOn || !root.complete ? "▌" : "")
        color: root.fg
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        lineHeight: 1.22
        wrapMode: Text.NoWrap
        clip: true
        verticalAlignment: Text.AlignTop
      }

      Rectangle {
        visible: root.complete
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 1
        color: Util.alpha(root.fg, 0.06)
      }
    }
  }
}
