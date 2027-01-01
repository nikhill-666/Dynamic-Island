import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons

// Upper/lower right sidebar panel: animated teletype fastfetch readout with
// scanlines, moving scan beam, corner brackets, periodic RGB glitches and
// memory/disk LED gauges.
Item {
  id: root

  property bool active: false
  property bool glitchEffects: true
  property string fontFamily: Style.font.family
  property color fg: Commons.Color.popups.text
  property color accent: Commons.Color.accent
  property color warning: Commons.Color.warning
  property color urgent: Commons.Color.urgent
  property color muted: Util.alpha(Commons.Color.popups.text, 0.52)

  width: 244
  height: 276

  property string fullText: ""
  property int typedChars: 0
  property bool cursorOn: true
  property double lastFetch: 0
  property string lastError: ""
  property real memPct: 0
  property real diskPct: 0
  property string memLabel: "—"
  property string diskLabel: "—"
  property int glitchTrigger: 0
  property real crtFlicker: 1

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

    var memTotal = Number(memory.total) || 0
    var memUsed = Number(memory.used) || 0
    root.memPct = memTotal > 0 ? Math.round(memUsed / memTotal * 100) : 0
    root.memLabel = root.gib(memUsed) + " / " + root.gib(memTotal) + " GiB"
    if (disk && disk.bytes) {
      var dTotal = Number(disk.bytes.total) || 0
      var dFree = Number(disk.bytes.free) || 0
      var dUsed = Math.max(0, dTotal - dFree)
      root.diskPct = dTotal > 0 ? Math.round(dUsed / dTotal * 100) : 0
      root.diskLabel = root.gib(dUsed) + " / " + root.gib(dTotal) + " GiB"
    } else {
      root.diskPct = 0
      root.diskLabel = "—"
    }

    var lines = []
    lines.push(" MU/TH/UR // SYSTEM PROFILE")
    lines.push(" ---------------------------")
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
    lines.push("MEM " + root.memLabel + " (" + root.memPct + "%)")
    lines.push("DISK " + root.diskLabel + " (" + root.diskPct + "%)")
    if (localip) {
      lines.push("LAN " + root.trim(String(localip.ipv4 || "—")
        + (localip.name ? " (" + localip.name + ")" : ""), 25))
    }
    lines.push("PKGS " + String(packages.all || 0) + " · SH "
      + root.trim(String(shell.prettyName || shell.exePath || "sh").split("/").pop(), 12))
    return lines.slice(0, 13).join("\n")
  }

  function fallback(reason) {
    root.memPct = 0
    root.diskPct = 0
    root.memLabel = "—"
    root.diskLabel = "—"
    return [
      " MU/TH/UR // SYSTEM PROFILE",
      " ---------------------------",
      " FASTFETCH UNAVAILABLE",
      " " + String(reason || ""),
      "",
      " Install fastfetch and reopen."
    ].join("\n")
  }

  function startTyping() {
    if (root.fullText === "") return
    root.typedChars = 0
    cursorTimer.restart()
    typeTimer.restart()
    if (glitchTimer.running) glitchTimer.restart()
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
      glitchTimer.restart()
      flickerTimer.restart()
      scanAnim.restart()
    } else {
      typeTimer.stop()
      cursorTimer.stop()
      holdTimer.stop()
      glitchTimer.stop()
      flickerTimer.stop()
      scanAnim.stop()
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
        root.glitchTrigger++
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

  Timer {
    id: glitchTimer
    interval: 1450
    repeat: true
    running: false
    onTriggered: {
      if (!root.active) return
      if (root.glitchEffects && Math.random() < (root.complete ? 0.6 : 0.9))
        innerGlitch.burst(root.complete ? 0.32 : 0.5)
    }
  }

  Timer {
    id: flickerTimer
    interval: 90
    repeat: true
    running: false
    onTriggered: {
      // Occasional subtle CRT brightness dip while the panel is open.
      root.crtFlicker = Math.random() < 0.16 ? 0.86 + Math.random() * 0.1 : 1
    }
  }

  SequentialAnimation {
    id: scanAnim
    loops: Animation.Infinite
    running: false
    NumberAnimation { target: scanBeam; property: "y"; from: 0; to: 180; duration: 2600; easing.type: Easing.InOutSine }
    NumberAnimation { target: scanBeam; property: "opacity"; from: 0.16; to: 0.05; duration: 900 }
    NumberAnimation { target: scanBeam; property: "opacity"; from: 0.05; to: 0.16; duration: 900 }
  }

  Column {
    anchors.fill: parent
    spacing: 6

    Row {
      id: headerRow
      width: parent.width
      height: 16
      spacing: 6

      Rectangle {
        width: 6
        height: 6
        radius: 3
        anchors.verticalCenter: parent.verticalCenter
        color: root.active ? root.accent : root.muted
        SequentialAnimation on opacity {
          running: root.active
          loops: Animation.Infinite
          NumberAnimation { from: 1; to: 0.25; duration: 720; easing.type: Easing.InOutQuad }
          NumberAnimation { from: 0.25; to: 1; duration: 720; easing.type: Easing.InOutQuad }
        }
      }
      Text {
        id: headerTitle
        textFormat: Text.PlainText
        text: "FASTFETCH // SYSTEM TELEMETRY"
        color: root.accent
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
        font.letterSpacing: 1.0
        elide: Text.ElideRight
        width: Math.min(implicitWidth, 172)
        anchors.verticalCenter: parent.verticalCenter
      }
      Text {
        textFormat: Text.PlainText
        text: "9600"
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    Rectangle {
      width: parent.width
      height: 1
      color: Util.alpha(root.fg, 0.12)
    }

    Item {
      id: bodyArea
      width: parent.width
      height: 180

      GlitchFrame {
        id: innerGlitch
        anchors.fill: parent
        enabled: root.glitchEffects
        active: root.active
        triggerKey: root.glitchTrigger
        ghostRed: "#ff3b5c"
        ghostGreen: "#38ffd0"

        Text {
          id: bodyText
          anchors.fill: parent
          textFormat: Text.PlainText
          text: root.shownText + ((root.cursorOn || !root.complete) ? "▌" : "")
          color: root.fg
          opacity: root.crtFlicker
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          lineHeight: 1.20
          wrapMode: Text.NoWrap
          clip: true
          verticalAlignment: Text.AlignTop
        }
      }

      // CRT scanlines.
      Canvas {
        id: scanlines
        anchors.fill: parent
        z: 2
        opacity: 0.22
        onPaint: {
          var ctx = getContext("2d")
          ctx.clearRect(0, 0, width, height)
          ctx.fillStyle = "rgba(255,255,255,0.045)"
          for (var y = 1; y < height; y += 3)
            ctx.fillRect(0, y, width, 1)
        }
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
      }

      Rectangle {
        id: scanBeam
        x: 0
        y: 0
        width: parent.width
        height: 2
        z: 3
        color: root.accent
        opacity: 0.16
      }

      // Corner brackets.
      Canvas {
        anchors.fill: parent
        z: 4
        opacity: root.active ? 0.65 : 0.25
        onPaint: {
          var ctx = getContext("2d")
          var L = 9
          ctx.clearRect(0, 0, width, height)
          ctx.strokeStyle = root.accent
          ctx.lineWidth = 1
          ctx.beginPath()
          // top-left
          ctx.moveTo(0.5, L); ctx.lineTo(0.5, 0.5); ctx.lineTo(L, 0.5)
          // top-right
          ctx.moveTo(width - L, 0.5); ctx.lineTo(width - 0.5, 0.5); ctx.lineTo(width - 0.5, L)
          // bottom-left
          ctx.moveTo(0.5, height - L); ctx.lineTo(0.5, height - 0.5); ctx.lineTo(L, height - 0.5)
          // bottom-right
          ctx.moveTo(width - L, height - 0.5); ctx.lineTo(width - 0.5, height - 0.5); ctx.lineTo(width - 0.5, height - L)
          ctx.stroke()
        }
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
      }
    }

    component GaugeRow: Column {
      id: gauge
      property string label: ""
      property string value: ""
      property real pct: 0
      width: parent ? parent.width : 244
      spacing: 2

      Item {
        width: parent.width
        height: 12
        Text {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: gauge.label
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: 0.9
        }
        Text {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: gauge.value
          color: gauge.pct >= 85 ? root.urgent : (gauge.pct >= 65 ? root.warning : root.accent)
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
        }
      }

      RightLedMeter {
        width: parent.width
        height: 8
        value: gauge.pct
        peakValue: gauge.pct
        goodColor: root.accent
        fairColor: root.warning
        poorColor: root.urgent
        textPrimary: root.fg
        textMeta: root.muted
      }
    }

    GaugeRow {
      label: "MEMORY"
      value: root.memLabel + "  " + root.memPct + "%"
      pct: root.memPct
    }

    GaugeRow {
      label: "DISK"
      value: root.diskLabel + "  " + root.diskPct + "%"
      pct: root.diskPct
    }
  }
}
