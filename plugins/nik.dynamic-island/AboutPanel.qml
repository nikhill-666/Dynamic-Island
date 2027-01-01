import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import "weyland"

// Centered ALIEN-style terminal "about" panel opened from the pill's
// MU/TH/UR INTERFACE 801 title. It glitches into view, then teletypes a
// fastfetch-style system profile with phosphor bloom, scanlines and text
// glitch ticks.
PanelWindow {
  id: root

  property bool active: false
  property string version: ""
  property string fontFamily: Style.font.family
  // Match the teletext ident: the fastfetch profile uses the island font.
  readonly property string fastfetchFontFamily: fontFamily
  property bool soundEnabled: false
  property bool glitchEnabled: true
  property bool wasOpen: false
  signal closeRequested()

  readonly property color phosphor: Commons.Color.accent
  readonly property color fg: Commons.Color.popups.text
  readonly property color urgent: Commons.Color.urgent
  readonly property color warning: Commons.Color.warning
  readonly property color muted: Util.alpha(Commons.Color.popups.text, 0.50)
  readonly property color faint: Util.alpha(Commons.Color.popups.text, 0.28)

  property real intro: 0
  property real glitchEnergy: 0
  property real panelJitterX: 0
  property real panelFlicker: 1
  property int glitchTick: 0

  // Intro sequence: scrolling boot log -> glitch -> MU/TH/UR starting up
  // -> glitch -> fastfetch profile. Each phase is driven by its own timer.
  property string phase: "boot"   // boot | bootOut | starting | startOut | fastfetch
  property string bootText: [
    "WEYLAND-YUTANI CORP // MU/TH/UR 6000 BOOT ROM v8.01",
    "(C) 2122 WEYLAND-YUTANI CORP. ALL RIGHTS RESERVED.",
    "[0000.000] POST: CPU0 ................... OK",
    "[0000.014] POST: MEMORY 65536K ............ OK",
    "[0000.031] BUS: WY-801 HANDSHAKE ........... OK",
    "[0000.052] mount /dev/sda1 -> / ............ OK",
    "[0000.078] mount /dev/sdb1 -> /mnt/nostromo . OK",
    "[0000.091] load module: cryo_monitor.ko .... OK",
    "[0000.114] load module: xenomorph_ctl.ko ... OK",
    "[0000.140] load module: colony_link.ko ..... OK",
    "[0000.166] init: udevd .................... OK",
    "[0000.193] init: netlink uplink ........... OK",
    "[0000.219] fsck: /var/log/mother .......... OK",
    "[0000.247] net: 10.0.0.801 ................ LINK UP",
    "[0000.279] uplink: LV-426 / SECURE CHANNEL . OK",
    "[0000.301] auth: user root ................ OK",
    "[0000.328] checking thermal sensors ....... OK",
    "[0000.352] checking hypersleep pods ....... OK",
    "[0000.377] checking ship telemetry ........ OK",
    "[0000.401] decrypting MU/TH/UR core ....... OK",
    "[0000.429] loading /etc/muthur/interface.conf OK",
    "[0000.455] loading /etc/muthur/directive.801  OK",
    "[0000.481] mount /dev/emergency -> /proc .. OK",
    "[0000.506] warning: special order 937 .... CLASSIFIED",
    "[0000.532] warning: science division ..... ACTIVE",
    "[0000.559] init: ttyS0 ................... READY",
    "[0000.583] init: teletype relay .......... READY",
    "[0000.611] init: MU/TH/UR 6000 ........... READY",
    "[0000.637] starting system services .......",
    "[0000.662] loading interface 801 ..........",
    "[0000.688] opening channel ................",
    "[0000.711] handshake ......................",
    "[0000.734] link established."
  ].join("\n")
  property int bootTyped: 0
  property int corruptTick: 0

  property bool rawReady: false
  property string fullText: ""
  property int typedChars: 0
  property bool typing: false
  property bool introComplete: false
  property bool cursorOn: true

  property bool textGlitching: false
  property real textGlitchMain: 0
  property real textGlitchRed: 0
  property real textGlitchGreen: 0

  readonly property string loadingText: "MU/TH/UR // RETRIEVING SYSTEM PROFILE..."
  readonly property string startupText: "MU/TH/UR starting up...\nSPECIAL ORDER 937"
  readonly property int viewportLines: 19
  readonly property bool bootPhase: root.phase === "boot" || root.phase === "bootOut"
  readonly property bool messagePhase: root.phase === "starting" || root.phase === "startOut"
  readonly property bool fastfetchPhase: root.phase === "fastfetch"
  readonly property bool glitchActive: root.glitchEnabled && !Style.reduceMotion
  readonly property real bootGhostRedX: root.bootPhase && root.glitchActive ? 1.4 : 0
  readonly property real bootGhostGreenX: root.bootPhase && root.glitchActive ? -1.2 : 0
  readonly property string bodyFontFamily: root.bootPhase ? "monospace" : root.fastfetchFontFamily
  readonly property int bodyFontSize: root.messagePhase ? Style.font.display : Style.font.body
  readonly property int bodyHAlign: root.messagePhase ? Text.AlignHCenter : Text.AlignLeft
  readonly property int bodyVAlign: root.messagePhase ? Text.AlignVCenter : Text.AlignTop
  readonly property real bodyLineHeight: root.messagePhase ? 1.0 : 1.08

  readonly property string bootPrefix: root.bootText.substring(0,
    Math.min(root.bootTyped, root.bootText.length))
  readonly property string bootViewportText: {
    var lines = root.bootPrefix.split("\n")
    if (lines.length > root.viewportLines)
      lines = lines.slice(lines.length - root.viewportLines)
    return lines.join("\n")
  }
  readonly property string shownPrefix: root.fullText.substring(0,
    Math.min(root.typedChars, root.fullText.length))
  readonly property string visibleBodyText: {
    var _tick = root.corruptTick
    if (root.phase === "boot")
      return root.bootViewportText + ((root.typing || root.cursorOn) ? "█" : " ")
    if (root.phase === "bootOut")
      return root.glitchActive
        ? root.corrupted(root.bootViewportText, 0.22 + 0.14 * root.glitchEnergy)
        : root.bootViewportText
    if (root.phase === "starting")
      return root.startupText
    if (root.phase === "startOut")
      return root.glitchActive
        ? root.corrupted(root.startupText, 0.28 + 0.14 * root.glitchEnergy)
        : root.startupText
    if (!root.rawReady) return root.loadingText + (root.cursorOn ? "█" : " ")
    return root.shownPrefix + ((root.typing || root.cursorOn) ? "█" : " ")
  }
  readonly property int bodyLines: {
    if (root.phase === "fastfetch" && root.rawReady)
      return Math.max(root.viewportLines, root.fullText.split("\n").length)
    return root.viewportLines
  }
  readonly property int panelWidth: Math.min(Math.max(520, root.width - 72), 820)
  readonly property int panelHeight: Math.min(root.height - 64,
    Math.max(320, 118 + root.bodyLines * 15))

  anchors { top: true; bottom: true; left: true; right: true }
  color: "transparent"
  visible: root.active
  exclusionMode: ExclusionMode.Ignore
  exclusiveZone: 0
  WlrLayershell.namespace: "nik.dynamic-island.about"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: root.active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

  function rgbaString(color, alpha) {
    return "rgba(" + Math.round(color.r * 255) + "," + Math.round(color.g * 255)
      + "," + Math.round(color.b * 255) + "," + alpha + ")"
  }

  function soundPath(name) {
    return decodeURIComponent(Qt.resolvedUrl("sounds/" + name).toString()
      .replace(/^file:\/\//, ""))
  }

  function playPath(path, volume) {
    if (!root.soundEnabled || path === "") return
    Quickshell.execDetached(["pw-play", "--volume", String(volume),
      "--media-role=event", path])
  }

  function playSound(name, volume) {
    root.playPath(root.soundPath(name), volume)
  }

  function padRight(text, width) {
    var s = String(text || "")
    while (s.length < width) s += " "
    return s
  }

  function corrupted(text, strength) {
    var s = String(text || "")
    var glyphs = "#%&@$!?<>/=+*"
    var out = ""
    for (var i = 0; i < s.length; i++) {
      var ch = s.charAt(i)
      if (ch === "\n" || ch === " " || Math.random() >= strength)
        out += ch
      else
        out += glyphs.charAt(Math.floor(Math.random() * glyphs.length))
    }
    return out
  }

  function formatUptime(ms) {
    var sec = Math.max(0, Math.floor((Number(ms) || 0) / 1000))
    var days = Math.floor(sec / 86400)
    var hours = Math.floor((sec % 86400) / 3600)
    var mins = Math.floor((sec % 3600) / 60)
    var parts = []
    if (days > 0) parts.push(days + (days === 1 ? " day" : " days"))
    if (hours > 0) parts.push(hours + (hours === 1 ? " hour" : " hours"))
    if (mins > 0 || parts.length === 0) parts.push(mins + (mins === 1 ? " min" : " mins"))
    return parts.join(", ")
  }

  function gib(bytes) {
    var n = Number(bytes)
    if (!isFinite(n) || n < 0) return "0.00"
    return (n / 1073741824).toFixed(2)
  }

  function buildTerminalText(data) {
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
    var display = Array.isArray(byType.Display) && byType.Display.length > 0
      ? byType.Display[0] : null
    var wm = byType.WM || {}
    var cpu = byType.CPU || {}
    var gpu = Array.isArray(byType.GPU) && byType.GPU.length > 0
      ? byType.GPU[0] : null
    var memory = byType.Memory || {}
    var disks = Array.isArray(byType.Disk) ? byType.Disk : []
    var disk = disks.length > 0 ? disks[0] : null
    var localip = Array.isArray(byType.LocalIp) && byType.LocalIp.length > 0
      ? byType.LocalIp[0] : null
    var battery = Array.isArray(byType.Battery) && byType.Battery.length > 0
      ? byType.Battery[0] : null
    var versionInfo = byType.Version || {}

    var info = []
    info.push(String(title.userName || "user") + "@" + String(title.hostName || "localhost"))
    info.push("----------------------------------------")
    info.push("OS      : " + String(os.prettyName || os.name || "Linux")
      + " " + String(os.versionID || os.buildID || "")
      + " " + String(kernel.architecture || "x86_64"))
    info.push("HOST    : " + String(host.family || host.name || "unknown")
      + (host.name && host.family ? " (" + host.name + ")" : ""))
    info.push("KERNEL  : " + String(kernel.name || "Linux") + " " + String(kernel.release || ""))
    info.push("UPTIME  : " + root.formatUptime(uptime.uptime))
    info.push("PACKAGES: " + String(packages.all || 0)
      + (packages.pacman !== undefined ? " (pacman " + packages.pacman + ")" : ""))
    var shellPath = String(title.userShell || shell.exePath || shell.prettyName || "sh")
    var shellName = shellPath.split("/").pop() || "sh"
    var shellLine = shellName
    if (String(shell.prettyName || "").toLowerCase() === shellName.toLowerCase()
        && String(shell.version || "") !== "") shellLine += " " + String(shell.version)
    info.push("SHELL   : " + shellLine)
    if (display && display.output) {
      info.push("DISPLAY : " + display.output.width + "x" + display.output.height
        + " @ " + Math.round(Number(display.output.refreshRate) || 60) + "Hz"
        + (display.type ? " [" + display.type + "]" : ""))
    } else {
      info.push("DISPLAY : —")
    }
    info.push("WM      : " + String(wm.prettyName || "Hyprland")
      + " " + String(wm.version || "")
      + (wm.protocolName ? " (" + wm.protocolName + ")" : ""))
    info.push("CPU     : " + String(cpu.cpu || "unknown"))
    if (cpu.cores)
      info.push("CORES   : " + cpu.cores.physical + " physical / " + cpu.cores.logical + " logical")
    if (gpu) {
      info.push("GPU     : " + String(gpu.vendor || "") + " " + String(gpu.name || gpu.driver || ""))
    }
    var memTotal = Number(memory.total) || 0
    var memUsed = Number(memory.used) || 0
    info.push("MEMORY  : " + root.gib(memUsed) + " GiB / " + root.gib(memTotal) + " GiB ("
      + (memTotal > 0 ? Math.round(memUsed / memTotal * 100) : 0) + "%)")
    if (disk && disk.bytes) {
      var dTotal = Number(disk.bytes.total) || 0
      var dFree = Number(disk.bytes.free) || 0
      var dUsed = Math.max(0, dTotal - dFree)
      info.push("DISK    : " + root.gib(dUsed) + " GiB / " + root.gib(dTotal) + " GiB ("
        + (dTotal > 0 ? Math.round(dUsed / dTotal * 100) : 0) + "%) "
        + String(disk.filesystem || ""))
    }
    if (localip) {
      info.push("LOCAL IP: " + String(localip.ipv4 || "—")
        + (localip.name ? " (" + localip.name + ")" : ""))
    }
    if (battery) {
      var status = Array.isArray(battery.status) ? battery.status.join(", ") : ""
      info.push("BATTERY : " + Math.round(Number(battery.capacity) || 0) + "%"
        + (status ? " [" + status + "]" : ""))
    }
    info.push("VERSION : MU/TH/UR INTERFACE 801 " + root.version
      + (versionInfo.version ? " · fastfetch " + versionInfo.version : ""))

    var logo = [
      "                   -`",
      "                  .o+`",
      "                 `ooo/",
      "                `+oooo:",
      "               `+oooooo:",
      "               -+oooooo+:",
      "             `/:-:++oooo+:",
      "            `/++++/+++++++:",
      "           `/++++++++++++++:",
      "          `/+++ooooooooooooo/`",
      "         ./ooosssso++osssssso+`",
      "        .oossssso-````/ossssss+`",
      "       -osssssso.      :ssssssso.",
      "      :osssssss/        osssso+++.",
      "     /ossssssss/        +ssssooo/-",
      "   `/ossssso+/:-        -:/+osssso+-",
      "  `+sso+:-`                 `.-/+oso:",
      " `++:.                           `-/+",
      " .`                                 `/`"
    ]
    var rows = Math.max(logo.length, info.length)
    var lines = []
    for (var r = 0; r < rows; r++) {
      var left = root.padRight(logo[r] || "", 38)
      lines.push(left + "  " + (info[r] || ""))
    }
    return lines.join("\n")
  }

  function fallbackText(reason) {
    return [
      "MU/TH/UR // SYSTEM PROFILE UNAVAILABLE",
      "----------------------------------------",
      "REASON  : " + String(reason || "fastfetch failed"),
      "VERSION : MU/TH/UR INTERFACE 801 " + root.version,
      "",
      "CHECK FASTFETCH ON THIS HOST AND RETRY."
    ].join("\n")
  }

  function handleFastfetch(raw) {
    if (!root.active) return
    var data = null
    try { data = JSON.parse(String(raw || "[]")) } catch (e) { data = null }
    if (!Array.isArray(data) || data.length === 0) {
      root.fullText = root.fallbackText("invalid fastfetch response")
      root.rawReady = true
      root.maybeStartTyping()
      return
    }
    root.fullText = root.buildTerminalText(data)
    root.rawReady = true
    root.maybeStartTyping()
  }

  function maybeStartTyping() {
    if (!root.active || !root.introComplete) return
    if (root.phase === "boot") {
      root.bootTyped = 0
      root.typing = true
      root.cursorOn = true
      root.startTypeSound(0.36)
      typeTimer.restart()
      return
    }
    if (root.phase !== "fastfetch" || !root.rawReady) return
    root.typedChars = 0
    root.typing = true
    root.cursorOn = true
    root.startTypeSound(0.50)
    typeTimer.restart()
  }

  function startTypeSound(volume) {
    if (!root.soundEnabled) return
    typeSound.running = false
    typeSound.soundVolume = volume
    Qt.callLater(function() { if (root.active) typeSound.running = true })
  }

  function settleGlitch() {
    glitchDecay.stop()
    root.glitchEnergy = 0
    root.panelJitterX = 0
    root.panelFlicker = 1
    root.textGlitching = false
    root.textGlitchMain = 0
    root.textGlitchRed = 0
    root.textGlitchGreen = 0
    textGlitchHold.stop()
  }

  function beginGlitchOut(nextPhase) {
    if (!root.active) return
    root.phase = nextPhase
    root.typing = false
    typeTimer.stop()
    if (!root.glitchActive) {
      transitionTimer.interval = 70
      transitionTimer.restart()
      return
    }
    root.corruptTick = 0
    root.glitchEnergy = 1
    glitchDecay.restart()
    root.triggerTextGlitch()
    root.playSound("avp-glitch.wav", 0.55)
    corruptTimer.restart()
    transitionTimer.interval = nextPhase === "bootOut" ? 300 : 260
    transitionTimer.restart()
  }

  function finishGlitchOut() {
    if (!root.active) return
    corruptTimer.stop()
    root.settleGlitch()
    if (root.phase === "bootOut") {
      root.phase = "starting"
      wakeSound.running = false
      wakeSound.running = true
      messageHoldTimer.restart()
    } else if (root.phase === "startOut") {
      root.phase = "fastfetch"
      root.typedChars = 0
      root.typing = false
      root.cursorOn = true
      root.corruptTick++
      root.maybeStartTyping()
    }
  }

  function triggerTextGlitch() {
    if (!root.active || !root.glitchActive) return
    root.textGlitching = true
    root.textGlitchMain = (Math.random() * 2 - 1) * 1.4
    root.textGlitchRed = 1.4 + Math.random() * 1.8
    root.textGlitchGreen = -(1.0 + Math.random() * 1.5)
    textGlitchHold.interval = 40 + Math.floor(Math.random() * 55)
    textGlitchHold.restart()
  }

  function startMotherBed() {
    if (!root.soundEnabled) return
    motherBed.running = true
  }

  function stopMotherBed() {
    motherBed.running = false
  }

  function startIntro() {
    root.playSound("avp-boot.wav", 0.55)
    root.startMotherBed()
    root.intro = 0
    root.glitchEnergy = root.glitchActive ? 1 : 0
    root.panelFlicker = 1
    root.panelJitterX = 0
    root.glitchTick = 0
    root.phase = "boot"
    root.bootTyped = 0
    root.corruptTick = 0
    root.rawReady = false
    root.fullText = ""
    root.typedChars = 0
    root.typing = false
    root.introComplete = false
    root.cursorOn = true
    root.textGlitching = false
    root.textGlitchMain = 0
    root.textGlitchRed = 0
    root.textGlitchGreen = 0
    bootDoneTimer.stop()
    messageHoldTimer.stop()
    transitionTimer.stop()
    corruptTimer.stop()
    textGlitchHold.stop()
    introAnim.restart()
    if (root.glitchActive) glitchDecay.restart()
    else glitchDecay.stop()
    introDoneTimer.restart()
    cursorTimer.restart()
    textGlitchTimer.restart()
    if (!fastfetchProc.running) fastfetchProc.running = true
    Qt.callLater(function() { if (root.active) keyCatcher.forceActiveFocus() })
  }

  function stopAll() {
    root.stopMotherBed()
    wakeSound.running = false
    typeSound.running = false
    introAnim.stop()
    glitchDecay.stop()
    introDoneTimer.stop()
    bootDoneTimer.stop()
    messageHoldTimer.stop()
    transitionTimer.stop()
    corruptTimer.stop()
    cursorTimer.stop()
    typeTimer.stop()
    textGlitchTimer.stop()
    textGlitchHold.stop()
    root.typing = false
    root.glitchEnergy = 0
    root.panelJitterX = 0
    root.panelFlicker = 1
    root.textGlitching = false
    root.textGlitchMain = 0
    root.textGlitchRed = 0
    root.textGlitchGreen = 0
  }

  onActiveChanged: {
    if (root.active) {
      root.wasOpen = true
      root.startIntro()
    } else {
      if (root.wasOpen) {
        root.stopAll()
        root.playSound("mother6.wav", 0.55)
      } else {
        root.stopAll()
      }
      root.wasOpen = false
    }
  }

  onGlitchEnergyChanged: {
    if (root.glitchEnergy <= 0.01) {
      root.panelJitterX = 0
      root.panelFlicker = 1
    }
  }

  NumberAnimation {
    id: introAnim
    target: root
    property: "intro"
    from: 0
    to: 1
    duration: 460
    easing.type: Easing.OutCubic
  }

  NumberAnimation {
    id: glitchDecay
    target: root
    property: "glitchEnergy"
    from: 1
    to: 0
    duration: 760
    easing.type: Easing.InCubic
  }

  Timer {
    id: introDoneTimer
    interval: 600
    repeat: false
    onTriggered: {
      root.introComplete = true
      root.maybeStartTyping()
    }
  }

  Timer {
    id: introGlitchTimer
    interval: 28
    repeat: true
    running: root.active && root.glitchEnergy > 0.01
    onTriggered: {
      root.panelJitterX = (Math.random() * 2 - 1) * 10 * root.glitchEnergy
      root.glitchTick++
      root.panelFlicker = (root.glitchEnergy > 0.22 && Math.random() < 0.28) ? 0.35 : 1
    }
  }

  Timer {
    id: cursorTimer
    interval: 500
    repeat: true
    onTriggered: if (!root.typing) root.cursorOn = !root.cursorOn
  }

  Timer {
    id: typeTimer
    interval: 12
    repeat: true
    onTriggered: {
      if (!root.active) return
      if (root.phase === "boot") {
        if (root.bootTyped >= root.bootText.length) {
          root.typing = false
          typeTimer.stop()
          bootDoneTimer.restart()
          return
        }
        root.bootTyped = Math.min(root.bootText.length, root.bootTyped + 9)
        if (root.bootTyped >= root.bootText.length) {
          root.typing = false
          typeTimer.stop()
          bootDoneTimer.restart()
        }
        return
      }
      if (root.phase !== "fastfetch" || !root.rawReady) return
      if (root.typedChars >= root.fullText.length) {
        root.typedChars = root.fullText.length
        root.typing = false
        typeTimer.stop()
        root.playSound("avp-complete.wav", 0.42)
        root.triggerTextGlitch()
        return
      }
      root.typedChars = Math.min(root.fullText.length, root.typedChars + 7)
    }
  }

  Timer {
    id: bootDoneTimer
    interval: 180
    repeat: false
    onTriggered: root.beginGlitchOut("bootOut")
  }

  Timer {
    id: messageHoldTimer
    interval: 3200
    repeat: false
    onTriggered: root.beginGlitchOut("startOut")
  }

  Timer {
    id: transitionTimer
    repeat: false
    onTriggered: root.finishGlitchOut()
  }

  Timer {
    id: corruptTimer
    interval: 45
    repeat: true
    onTriggered: {
      root.corruptTick++
      root.triggerTextGlitch()
    }
  }

  Timer {
    id: textGlitchTimer
    interval: 950
    repeat: true
    onTriggered: {
      if (root.active && Math.random() < 0.7) root.triggerTextGlitch()
    }
  }

  Timer {
    id: textGlitchHold
    repeat: false
    onTriggered: {
      root.textGlitching = false
      root.textGlitchMain = 0
      root.textGlitchRed = 0
      root.textGlitchGreen = 0
    }
  }

  Process {
    id: wakeSound
    running: false
    command: ["pw-play", "--volume", "0.62", "--media-role=event",
      root.soundPath("mother4.wav")]
  }

  Process {
    id: typeSound
    running: false
    property real soundVolume: 0.36
    command: ["pw-play", "--volume", String(soundVolume), "--media-role=event",
      root.soundPath("avp-teletype.wav")]
  }

  // Long-form Mother mainframe ambience running under the whole intro; stopped
  // when the panel closes or the clip ends.
  Process {
    id: motherBed
    running: false
    command: ["pw-play", "--volume", "0.30", "--media-role=event",
      root.soundPath("mother.wav")]
  }

  Process {
    id: fastfetchProc
    running: false
    command: ["fastfetch", "--format", "json", "--config", "none",
      "--logo", "none", "--structure",
      "title:os:host:kernel:uptime:packages:shell:display:wm:cpu:gpu:memory:disk:localip:battery:version"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.handleFastfetch(text)
    }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(code) {
      if (code !== 0 && root.active && !root.rawReady) {
        root.fullText = root.fallbackText("fastfetch exited " + code)
        root.rawReady = true
        root.maybeStartTyping()
      }
    }
  }

  // Modal scrim: click outside the panel to close.
  Rectangle {
    anchors.fill: parent
    color: Qt.rgba(0, 0, 0, 0.62)
    opacity: Math.min(1, root.intro * 1.5) * 0.62 / 0.62
    MouseArea {
      anchors.fill: parent
      onClicked: root.closeRequested()
    }
  }

  Item {
    id: keyCatcher
    anchors.fill: parent
    focus: true
    Keys.onEscapePressed: root.closeRequested()
  }

  Rectangle {
    id: panel
    anchors.centerIn: parent
    width: root.panelWidth
    height: root.panelHeight
    radius: 10
    color: "#000000"
    border.width: 1
    border.color: Util.alpha(root.phosphor, 0.38)
    opacity: Math.min(1, root.intro * 3.2) * root.panelFlicker
    scale: 0.92 + 0.08 * Math.min(1.1, Math.max(0, root.intro))
    transform: Translate { x: root.panelJitterX }
    clip: true

    // Swallow clicks inside the panel so only the scrim dismisses.
    MouseArea {
      anchors.fill: parent
      onClicked: {}
    }

    // Subtle phosphor edge bloom behind the frame.
    Rectangle {
      anchors.fill: parent
      anchors.margins: 1
      radius: parent.radius - 1
      color: "transparent"
      border.width: 2
      border.color: Util.alpha(root.phosphor, 0.32)
      opacity: 0.55
      z: -1
      layer.enabled: true
      layer.smooth: true
      layer.effect: MultiEffect {
        blurEnabled: true
        blur: 1.0
        blurMax: 18
      }
    }

    // Header bar
    Item {
      id: header
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      height: 40

      Text {
        anchors.left: parent.left
        anchors.leftMargin: 18
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "MU/TH/UR // INTERFACE 801"
        color: root.phosphor
        font.family: "monospace"
        font.pixelSize: Style.font.bodySmall
        font.bold: true
        font.letterSpacing: 1.1
        renderType: Text.NativeRendering
        layer.enabled: true
        layer.smooth: true
        layer.effect: MultiEffect {
          blurEnabled: true
          blur: 0.65
          blurMax: 10
        }
      }

      Text {
        anchors.right: closeButton.left
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "BUILD " + root.version
        color: root.muted
        font.family: "monospace"
        font.pixelSize: Style.font.caption
        font.letterSpacing: 0.6
      }

      Rectangle {
        id: closeButton
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        width: 22
        height: 22
        radius: 5
        color: closeArea.containsMouse
          ? Util.alpha(root.urgent, 0.20) : Util.alpha(root.fg, 0.05)
        border.width: 1
        border.color: closeArea.containsMouse
          ? Util.alpha(root.urgent, 0.65) : Util.alpha(root.fg, 0.18)

        Behavior on color { ColorAnimation { duration: Style.duration(100) } }

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: "✕"
          color: closeArea.containsMouse ? root.urgent : root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }

        MouseArea {
          id: closeArea
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.closeRequested()
        }
      }

      Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 1
        color: Util.alpha(root.phosphor, 0.22)
      }
    }

    // Terminal body: blurred phosphor bloom + RGB glitch ghosts + crisp text.
    Item {
      id: bodyArea
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: header.bottom
      anchors.bottom: footer.top
      anchors.leftMargin: 18
      anchors.rightMargin: 18
      anchors.topMargin: 12
      anchors.bottomMargin: 8
      clip: true

      // Startup/boot phase: theme-tinted glitching Weyland-Yutani backdrop
      // fills the open right-hand side of the boot log; hidden once the
      // MU/TH/UR starting-up / fastfetch phases begin.
      WeylandBadge {
        id: startupWeylandBadge
        anchors.right: parent.right
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        width: 290
        height: Math.round(width * 192 / 380)
        opacity: root.bootPhase ? 0.52 : 0.0
        visible: opacity > 0.001
        active: root.active && root.bootPhase && root.glitchEnabled
        glitchEnabled: root.glitchEnabled
        Behavior on opacity { NumberAnimation { duration: 140 } }
      }

      // Wide phosphor halo behind the fastfetch text so the whole profile
      // reads as a lit CRT phosphor surface, not just crisp text glyphs.
      Text {
        id: bodyHalo
        anchors.fill: parent
        textFormat: Text.PlainText
        text: root.visibleBodyText
        color: root.phosphor
        opacity: root.fastfetchPhase ? (root.textGlitching ? 0.85 : 0.62) : 0
        font.family: root.bodyFontFamily
        font.pixelSize: root.bodyFontSize
        lineHeight: root.bodyLineHeight
        horizontalAlignment: root.bodyHAlign
        verticalAlignment: root.bodyVAlign
        wrapMode: Text.NoWrap
        layer.enabled: root.active && root.fastfetchPhase
        layer.smooth: true
        layer.effect: MultiEffect {
          blurEnabled: true
          blur: 1.0
          blurMax: 28
          saturation: 0.4
        }
        Behavior on opacity { NumberAnimation { duration: 120 } }
      }

      Text {
        id: bodyGlow
        anchors.fill: parent
        textFormat: Text.PlainText
        text: root.visibleBodyText
        color: root.phosphor
        opacity: root.textGlitching
          ? 1.0 : (root.fastfetchPhase ? 0.95 : 0.55)
        font.family: root.bodyFontFamily
        font.pixelSize: root.bodyFontSize
        lineHeight: root.bodyLineHeight
        horizontalAlignment: root.bodyHAlign
        verticalAlignment: root.bodyVAlign
        wrapMode: Text.NoWrap
        layer.enabled: root.active
        layer.smooth: true
        layer.effect: MultiEffect {
          blurEnabled: true
          blur: root.fastfetchPhase ? 1.0 : 0.85
          blurMax: root.fastfetchPhase ? 18 : 14
          saturation: 0.35
        }
        Behavior on opacity { NumberAnimation { duration: 45 } }
      }

      Text {
        anchors.fill: parent
        textFormat: Text.PlainText
        text: root.visibleBodyText
        color: root.urgent
        opacity: root.textGlitching ? 0.42 : (root.bootPhase && root.glitchActive ? 0.38 : 0)
        font.family: root.bodyFontFamily
        font.pixelSize: root.bodyFontSize
        lineHeight: root.bodyLineHeight
        horizontalAlignment: root.bodyHAlign
        verticalAlignment: root.bodyVAlign
        wrapMode: Text.NoWrap
        renderType: Text.NativeRendering
        transform: Translate {
          x: root.textGlitching ? root.textGlitchRed : root.bootGhostRedX
        }
        Behavior on opacity { NumberAnimation { duration: 40 } }
      }

      Text {
        anchors.fill: parent
        textFormat: Text.PlainText
        text: root.visibleBodyText
        color: root.warning
        opacity: root.textGlitching ? 0.32 : (root.bootPhase && root.glitchActive ? 0.28 : 0)
        font.family: root.bodyFontFamily
        font.pixelSize: root.bodyFontSize
        lineHeight: root.bodyLineHeight
        horizontalAlignment: root.bodyHAlign
        verticalAlignment: root.bodyVAlign
        wrapMode: Text.NoWrap
        renderType: Text.NativeRendering
        transform: Translate {
          x: root.textGlitching ? root.textGlitchGreen : root.bootGhostGreenX
        }
        Behavior on opacity { NumberAnimation { duration: 40 } }
      }

      Text {
        id: bodyText
        anchors.fill: parent
        textFormat: Text.PlainText
        text: root.visibleBodyText
        color: root.phosphor
        opacity: root.textGlitching ? 0.80 : 1
        font.family: root.bodyFontFamily
        font.pixelSize: root.bodyFontSize
        lineHeight: root.bodyLineHeight
        horizontalAlignment: root.bodyHAlign
        verticalAlignment: root.bodyVAlign
        wrapMode: Text.NoWrap
        renderType: Text.NativeRendering
        transform: Translate { x: root.textGlitchMain }
        Behavior on opacity { NumberAnimation { duration: 35 } }
      }
    }

    // Footer
    Item {
      id: footer
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      height: 24

      Text {
        anchors.left: parent.left
        anchors.leftMargin: 18
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "WEYLAND-YUTANI CORP // CLASSIFIED // 180924609"
        color: root.faint
        font.family: "monospace"
        font.pixelSize: Style.font.caption
        font.letterSpacing: 0.7
      }

      Text {
        anchors.right: parent.right
        anchors.rightMargin: 18
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "ESC / CLICK OUTSIDE TO CLOSE"
        color: root.muted
        font.family: "monospace"
        font.pixelSize: Style.font.caption
        font.letterSpacing: 0.5
      }
    }

    // CRT scanlines.
    Canvas {
      id: scanlines
      anchors.fill: parent
      z: 10
      opacity: 0.5
      onWidthChanged: requestPaint()
      onHeightChanged: requestPaint()
      onPaint: {
        var ctx = getContext("2d")
        var w = width
        var h = height
        ctx.clearRect(0, 0, w, h)
        ctx.fillStyle = "rgba(0,0,0,0.26)"
        for (var y = 0; y < h; y += 3) ctx.fillRect(0, y, w, 1)
      }
    }

    // Slow scan sweep.
    Rectangle {
      width: parent.width
      height: 2
      color: Util.alpha(root.phosphor, 0.08)
      z: 11
      y: -4
      NumberAnimation on y {
        from: -4
        to: panel.height + 4
        duration: 4200
        loops: Animation.Infinite
        running: root.active
      }
    }

    // Horizontal glitch bands during the entrance.
    Canvas {
      id: glitchBars
      anchors.fill: parent
      z: 12
      visible: root.glitchEnergy > 0.01
      property int tick: root.glitchTick
      onTickChanged: requestPaint()
      onVisibleChanged: if (visible) requestPaint()
      onPaint: {
        var ctx = getContext("2d")
        var w = width
        var h = height
        ctx.clearRect(0, 0, w, h)
        var e = root.glitchEnergy
        if (e <= 0.01) return
        for (var i = 0; i < 8; i++) {
          var y = Math.floor(Math.random() * h)
          var bh = 1 + Math.floor(Math.random() * 4)
          var bw = w * (0.25 + Math.random() * 0.75)
          var bx = (Math.random() * 2 - 1) * 16 * e
          ctx.fillStyle = root.rgbaString(i % 3 === 0 ? root.urgent : root.phosphor,
            0.08 + 0.30 * e * Math.random())
          ctx.fillRect(bx, y, bw, bh)
        }
      }
    }
  }
}
