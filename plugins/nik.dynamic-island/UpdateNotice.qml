import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// Centered MU/TH/UR upgrade notice: shown when the background poll sees the
// local Dynamic-Island repo is behind origin/main. Teletype reveal with
// RGB-split ghosting, scanlines and periodic glitch bursts.
PanelWindow {
  id: root

  property bool active: false
  property var info: ({})
  property string version: ""
  property string fontFamily: Style.font.family
  property bool soundEnabled: true

  signal closed()

  readonly property color phosphor: Commons.Color.accent
  readonly property color fg: Commons.Color.popups.text
  readonly property color urgent: Commons.Color.urgent
  readonly property color warning: Commons.Color.warning
  readonly property color muted: Util.alpha(Commons.Color.popups.text, 0.52)
  readonly property color ghostRed: "#ff3b5c"
  readonly property color ghostGreen: "#38ffd0"
  readonly property string home: Quickshell.env("HOME")
  readonly property string ctlScript: root.home
    + "/.config/omarchy/plugins/nik.dynamic-island/update-ctl.py"
  readonly property string soundsDir: root.home
    + "/.config/omarchy/plugins/nik.dynamic-island/sounds"

  readonly property int behind: Number(root.info && root.info.behind) || 0
  readonly property string remoteSha: String(root.info && root.info.remoteSha || "")
  readonly property string repo: String(root.info && root.info.repo || "")
  readonly property string branch: String(root.info && root.info.branch || "main")
  readonly property var commits: root.info && Array.isArray(root.info.commits)
    ? root.info.commits.slice(-5) : []

  readonly property string titleText: "MU/TH/UR // UPGRADE AVAILABLE"
  property string titleShown: titleText
  property string bodyText: ""
  property int typedChars: 0
  property bool cursorOn: true
  property bool updating: false
  property bool updateDone: false
  property string errorText: ""

  property real intro: 0
  property real glitchEnergy: 0
  property real panelJitterX: 0
  property real titleRedX: 0
  property real titleGreenX: 0
  property real panelFlicker: 1
  property bool wasOpen: false

  readonly property string shownBody: root.bodyText.substring(0, root.typedChars)
  readonly property bool typedDone: root.bodyText.length > 0
    && root.typedChars >= root.bodyText.length

  anchors { top: true; bottom: true; left: true; right: true }
  color: "transparent"
  visible: root.active
  exclusionMode: ExclusionMode.Ignore
  exclusiveZone: 0
  WlrLayershell.namespace: "nik.dynamic-island.update-notice"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: root.active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

  readonly property int panelWidth: Math.min(Math.max(560, root.width - 96), 660)
  readonly property int panelHeight: Math.min(root.height - 72, 384)

  function soundPath(name) {
    return decodeURIComponent(Qt.resolvedUrl("sounds/" + name).toString()
      .replace(/^file:\/\//, ""))
  }

  function playSound(proc, name, volume) {
    if (!root.soundEnabled) return
    var path = root.soundPath(name)
    if (path === "") return
    proc.command = ["pw-play", "--volume", String(volume), "--media-role=event", path]
    proc.running = false
    proc.running = true
  }

  function buildBody() {
    var lines = []
    var latest = root.info && root.info.latest ? root.info.latest : {}
    lines.push("INCOMING TRANSMISSION // DEEP SPACE RELAY 801")
    lines.push("LOCAL ARCHIVE : " + root.repo)
    lines.push("CHANNEL       : " + root.branch + "  ·  "
      + root.behind + " COMMIT" + (root.behind === 1 ? "" : "S") + " BEHIND ORIGIN")
    if (latest && latest.hash) {
      lines.push("LATEST        : " + String(latest.hash) + "  " + String(latest.subject || ""))
      lines.push("AUTHOR        : " + String(latest.author || "") + "  ·  " + String(latest.age || ""))
    }
    if (root.commits.length > 0) {
      lines.push("")
      lines.push("INCOMING PATCHES")
      for (var i = 0; i < root.commits.length; i++) {
        var c = root.commits[i]
        lines.push("  " + String(c.hash || "") + "  " + String(c.subject || ""))
      }
    }
    lines.push("")
    lines.push("> MU/TH/UR HAS AN UPGRADE. RETRIEVE IT TO DEPLOY THE LATEST BUILD.")
    return lines.join("\n")
  }

  function corruptTitle() {
    var src = root.titleText
    var glyphs = "#%&@$!?<>/=+*"
    var out = ""
    var strength = Math.max(0, Math.min(0.6, root.glitchEnergy * 0.55))
    for (var i = 0; i < src.length; i++) {
      var ch = src.charAt(i)
      if (ch === " " || Math.random() >= strength) out += ch
      else out += glyphs.charAt(Math.floor(Math.random() * glyphs.length))
    }
    root.titleShown = out
  }

  function restoreTitle() {
    root.titleShown = root.titleText
    root.panelJitterX = 0
    root.titleRedX = 0
    root.titleGreenX = 0
  }

  function burst(strength) {
    if (!root.active) return
    var s = strength === undefined ? 1 : Number(strength)
    if (!isFinite(s)) s = 1
    root.glitchEnergy = Math.max(0.15, Math.min(1, s))
    glitchDecay.stop()
    glitchDecay.from = root.glitchEnergy
    glitchDecay.to = 0
    glitchDecay.duration = 280 + Math.round(360 * root.glitchEnergy)
    glitchDecay.restart()
    glitchStepTimer.restart()
  }

  function startIntro() {
    root.titleShown = root.titleText
    root.bodyText = root.buildBody()
    root.typedChars = 0
    root.cursorOn = true
    root.updating = false
    root.updateDone = false
    root.errorText = ""
    root.intro = 0
    root.glitchEnergy = 0
    root.panelFlicker = 1
    root.restoreTitle()
    introAnim.restart()
    root.burst(1)
    root.playSound(glitchSound, "avp-glitch.wav", 0.42)
    typeTimer.restart()
    typeSoundDelay.restart()
    cursorTimer.restart()
    burstTimer.restart()
    scrollTimer.restart()
  }

  function stopAll() {
    introAnim.stop()
    glitchDecay.stop()
    glitchStepTimer.stop()
    typeTimer.stop()
    cursorTimer.stop()
    burstTimer.stop()
    typeSoundDelay.stop()
    typeSound.running = false
    scrollTimer.stop()
    statusTimer.stop()
    root.restoreTitle()
    root.panelFlicker = 1
  }

  function later() {
    if (!root.active) return
    if (root.remoteSha !== "")
      Quickshell.execDetached(["python3", root.ctlScript, "dismiss", root.remoteSha])
    root.closed()
  }

  function startUpdate() {
    if (root.updating || root.updateDone) return
    root.updating = true
    root.errorText = ""
    root.burst(0.8)
    updateProc.command = ["python3", root.ctlScript, "update", root.repo]
    updateProc.running = true
    statusTimer.restart()
  }

  function applyStatus(raw) {
    var data = null
    try { data = JSON.parse(String(raw || "{}")) } catch (e) { data = null }
    if (!data || typeof data !== "object") return
    if (data.updating === true) {
      root.updating = true
      return
    }
    if (data.finished && data.updateOk === false && root.updating) {
      root.updating = false
      root.errorText = String(data.updateMessage || "Upgrade failed")
        + (data.logTail ? " — " + String(data.logTail) : "")
      root.burst(0.7)
      statusTimer.stop()
    } else if (data.finished && data.updateOk === true) {
      root.updating = false
      root.updateDone = true
      root.burst(0.5)
      statusTimer.stop()
    }
  }

  onActiveChanged: {
    if (root.active) {
      root.wasOpen = true
      root.startIntro()
    } else {
      if (root.wasOpen) {
        root.stopAll()
        root.playSound(closeSound, "mother6.wav", 0.40)
      } else {
        root.stopAll()
      }
      root.wasOpen = false
    }
  }

  onInfoChanged: if (root.active) root.startIntro()

  NumberAnimation {
    id: introAnim
    target: root
    property: "intro"
    from: 0
    to: 1
    duration: 420
    easing.type: Easing.OutCubic
  }

  NumberAnimation {
    id: glitchDecay
    target: root
    property: "glitchEnergy"
    duration: 560
    easing.type: Easing.InQuad
  }

  Timer {
    id: glitchStepTimer
    interval: 32
    repeat: true
    running: false
    onTriggered: {
      var e = root.glitchEnergy
      if (e <= 0.01) {
        glitchStepTimer.stop()
        root.restoreTitle()
        root.panelFlicker = 1
        return
      }
      root.panelJitterX = (Math.random() * 2 - 1) * 4.5 * e
      root.titleRedX = (1.2 + Math.random() * 3.8) * e
      root.titleGreenX = -(1.0 + Math.random() * 3.0) * e
      root.panelFlicker = Math.random() < 0.22 * e ? 1 - 0.30 * e : 1
      root.corruptTitle()
      glitchCanvas.requestPaint()
    }
  }

  Timer {
    id: burstTimer
    interval: 1650
    repeat: true
    running: false
    onTriggered: {
      if (root.active && !root.updateDone) root.burst(root.typedDone ? 0.42 : 0.62)
    }
  }

  Timer {
    id: typeTimer
    interval: 18
    repeat: true
    running: false
    onTriggered: {
      if (root.typedChars < root.bodyText.length) {
        root.typedChars = Math.min(root.bodyText.length, root.typedChars + 2)
      } else {
        typeTimer.stop()
        typeSound.running = false
        root.burst(0.45)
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
    id: typeSoundDelay
    interval: 180
    repeat: false
    running: false
    onTriggered: if (root.active && root.soundEnabled && !root.typedDone)
      root.playSound(typeSound, "avp-teletype.wav", 0.24)
  }

  Timer {
    id: statusTimer
    interval: 1200
    repeat: true
    running: false
    onTriggered: if (!statusProc.running) {
      statusProc.command = ["python3", root.ctlScript, "status"]
      statusProc.running = true
    }
  }

  Timer {
    id: scrollTimer
    interval: 70
    repeat: true
    running: false
    onTriggered: {
      if (bodyFlicker.contentHeight > bodyFlicker.height)
        bodyFlicker.contentY = Math.max(0, bodyFlicker.contentHeight - bodyFlicker.height)
    }
  }

  Process {
    id: updateProc
    running: false
    stdout: StdioCollector { waitForEnd: true }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(code) {
      if (code !== 0 && root.updating) {
        root.updating = false
        root.errorText = "Could not start the upgrade helper."
        statusTimer.stop()
      }
    }
  }

  Process {
    id: statusProc
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyStatus(text)
    }
    stderr: StdioCollector { waitForEnd: true }
  }

  Process {
    id: glitchSound
    running: false
    command: []
    stderr: StdioCollector { waitForEnd: true }
  }
  Process {
    id: typeSound
    running: false
    command: []
    stderr: StdioCollector { waitForEnd: true }
  }
  Process {
    id: closeSound
    running: false
    command: []
    stderr: StdioCollector { waitForEnd: true }
  }

  // Dim scrim: click outside to snooze until the next remote commit.
  Rectangle {
    anchors.fill: parent
    color: Qt.rgba(0, 0, 0, 0.62)
    opacity: Math.min(1, root.intro * 1.4)

    MouseArea {
      anchors.fill: parent
      onClicked: root.later()
    }
  }

  Item {
    id: keyCatcher
    anchors.fill: parent
    focus: true
    Keys.onEscapePressed: root.later()
  }

  Rectangle {
    id: panel
    anchors.centerIn: parent
    width: root.panelWidth
    height: root.panelHeight
    radius: 12
    color: "#000000"
    border.width: 1
    border.color: Util.alpha(root.phosphor, 0.42)
    opacity: Math.min(1, root.intro * 3.2) * root.panelFlicker
    scale: 0.92 + 0.08 * Math.min(1.1, Math.max(0, root.intro))
    transform: Translate { x: root.panelJitterX }
    clip: true

    MouseArea { anchors.fill: parent; onClicked: {} }

    // CRT scanlines.
    Canvas {
      anchors.fill: parent
      opacity: 0.26
      onPaint: {
        var ctx = getContext("2d")
        ctx.clearRect(0, 0, width, height)
        ctx.fillStyle = "rgba(255,255,255,0.045)"
        for (var y = 1; y < height; y += 3) ctx.fillRect(0, y, width, 1)
      }
      onWidthChanged: requestPaint()
      onHeightChanged: requestPaint()
    }

    // Soft outer glow + corner brackets.
    Canvas {
      id: glitchCanvas
      anchors.fill: parent
      z: 30
      onPaint: {
        var ctx = getContext("2d")
        ctx.clearRect(0, 0, width, height)
        // Corner brackets.
        var L = 14
        ctx.strokeStyle = Util.alpha(root.phosphor, 0.72)
        ctx.lineWidth = 1.2
        ctx.beginPath()
        ctx.moveTo(1, L); ctx.lineTo(1, 1); ctx.lineTo(L, 1)
        ctx.moveTo(width - L, 1); ctx.lineTo(width - 1, 1); ctx.lineTo(width - 1, L)
        ctx.moveTo(1, height - L); ctx.lineTo(1, height - 1); ctx.lineTo(L, height - 1)
        ctx.moveTo(width - L, height - 1); ctx.lineTo(width - 1, height - 1); ctx.lineTo(width - 1, height - L)
        ctx.stroke()
        if (root.glitchEnergy <= 0.02) return
        var e = root.glitchEnergy
        for (var i = 0; i < 7; i++) {
          var y = Math.floor(Math.random() * height)
          var bh = 1 + Math.floor(Math.random() * 3)
          var bw = width * (0.20 + Math.random() * 0.78)
          var bx = (Math.random() * 2 - 1) * 18 * e
          var col = i % 3 === 0 ? root.ghostRed
            : (i % 3 === 1 ? root.ghostGreen : root.phosphor)
          ctx.fillStyle = "rgba(" + Math.round(col.r * 255) + ","
            + Math.round(col.g * 255) + "," + Math.round(col.b * 255) + ","
            + (0.05 + 0.26 * e * Math.random()) + ")"
          ctx.fillRect(bx, y, bw, bh)
        }
      }
      onWidthChanged: requestPaint()
      onHeightChanged: requestPaint()
    }

    Column {
      anchors.fill: parent
      anchors.margins: 20
      spacing: 10

      Row {
        width: parent.width
        height: 16
        spacing: 7

        Rectangle {
          width: 6
          height: 6
          radius: 3
          anchors.verticalCenter: parent.verticalCenter
          color: root.updating ? root.phosphor : root.warning
          SequentialAnimation on opacity {
            running: root.active
            loops: Animation.Infinite
            NumberAnimation { from: 1; to: 0.25; duration: 700; easing.type: Easing.InOutQuad }
            NumberAnimation { from: 0.25; to: 1; duration: 700; easing.type: Easing.InOutQuad }
          }
        }
        Text {
          textFormat: Text.PlainText
          text: "DEEP SPACE RELAY 801 // INCOMING SIGNAL"
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 1.2
          anchors.verticalCenter: parent.verticalCenter
        }
        Item { width: 1; height: 1 }
        Text {
          textFormat: Text.PlainText
          text: root.version !== "" ? "DI v" + root.version : "MU/TH/UR"
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          anchors.verticalCenter: parent.verticalCenter
        }
      }

      Item {
        width: parent.width
        height: 38

        Text {
          id: titleGhostRed
          anchors.left: parent.left
          anchors.leftMargin: root.titleRedX
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.titleShown
          color: root.ghostRed
          opacity: 0.55
          font.family: root.fontFamily
          font.pixelSize: Style.font.title
          font.bold: true
          font.letterSpacing: 1.4
          wrapMode: Text.NoWrap
          elide: Text.ElideRight
          width: parent.width - 10
        }
        Text {
          id: titleGhostGreen
          anchors.left: parent.left
          anchors.leftMargin: root.titleGreenX
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.titleShown
          color: root.ghostGreen
          opacity: 0.42
          font.family: root.fontFamily
          font.pixelSize: Style.font.title
          font.bold: true
          font.letterSpacing: 1.4
          wrapMode: Text.NoWrap
          elide: Text.ElideRight
          width: parent.width - 10
        }
        Text {
          id: titleMain
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.titleShown
          color: root.phosphor
          font.family: root.fontFamily
          font.pixelSize: Style.font.title
          font.bold: true
          font.letterSpacing: 1.4
          wrapMode: Text.NoWrap
          elide: Text.ElideRight
          width: parent.width - 10
        }
      }

      Rectangle {
        width: parent.width
        height: 1
        color: Util.alpha(root.phosphor, 0.25)
      }

      Item {
        width: parent.width
        height: parent.height - 16 - 38 - 1 - actionRow.height - 3 * parent.spacing - 4
        clip: true

        Flickable {
          id: bodyFlicker
          anchors.fill: parent
          contentWidth: width
          contentHeight: bodyTextItem.implicitHeight
          interactive: contentHeight > height
          boundsBehavior: Flickable.StopAtBounds
          clip: true

          Text {
            id: bodyTextItem
            width: bodyFlicker.width - 8
            textFormat: Text.PlainText
            text: root.shownBody + ((root.cursorOn || !root.typedDone) ? "▌" : "")
            color: root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            lineHeight: 1.28
            wrapMode: Text.WrapAnywhere
          }
        }

        // CRT sweep line.
        Rectangle {
          anchors.left: parent.left
          anchors.right: parent.right
          height: 2
          color: root.phosphor
          opacity: 0.12
          y: 0
          SequentialAnimation on y {
            running: root.active
            loops: Animation.Infinite
            NumberAnimation { from: 0; to: Math.max(1, bodyFlicker.height); duration: 2400; easing.type: Easing.InOutSine }
          }
        }
      }

      Row {
        id: actionRow
        width: parent.width
        height: 40
        spacing: 10

        Column {
          width: parent.width - laterButton.width - updateButton.width - 2 * parent.spacing
          anchors.verticalCenter: parent.verticalCenter
          spacing: 2

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: root.updateDone
              ? "UPGRADE DEPLOYED — SHELL RESTARTING…"
              : (root.updating
                ? "UPLINK ACTIVE — PULLING AND DEPLOYING…"
                : (root.errorText !== "" ? root.errorText : "MU/TH/UR AWAITS YOUR AUTHORIZATION."))
            color: root.errorText !== "" ? root.urgent
              : (root.updateDone || root.updating ? root.phosphor : root.muted)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: root.updating || root.updateDone || root.errorText !== ""
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
          }
          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: "Esc / click outside = remind me after the next remote update"
            color: Util.alpha(root.fg, 0.34)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }
        }

        Rectangle {
          id: laterButton
          anchors.verticalCenter: parent.verticalCenter
          width: 104
          height: 36
          radius: 9
          color: laterArea.containsMouse
            ? Util.alpha(root.fg, 0.12) : Util.alpha(root.fg, 0.04)
          border.width: 1
          border.color: Util.alpha(root.fg, 0.18)
          opacity: root.updating || root.updateDone ? 0.4 : 1

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "LATER"
            color: root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
            font.letterSpacing: 0.8
          }
          MouseArea {
            id: laterArea
            anchors.fill: parent
            hoverEnabled: true
            enabled: !root.updating && !root.updateDone
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: root.later()
          }
        }

        Rectangle {
          id: updateButton
          anchors.verticalCenter: parent.verticalCenter
          width: 166
          height: 36
          radius: 9
          color: root.updating || root.updateDone
            ? Util.alpha(root.phosphor, 0.10)
            : (updateArea.containsMouse
              ? Util.alpha(root.phosphor, 0.32) : Util.alpha(root.phosphor, 0.18))
          border.width: 1
          border.color: Util.alpha(root.phosphor, root.updating ? 0.35 : 0.60)
          opacity: root.updating || root.updateDone ? 0.7 : 1

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.updateDone ? "UPGRADE DEPLOYED"
              : (root.updating ? "DEPLOYING…" : "UPDATE NOW")
            color: root.phosphor
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
            font.letterSpacing: 0.9
          }
          MouseArea {
            id: updateArea
            anchors.fill: parent
            hoverEnabled: true
            enabled: !root.updating && !root.updateDone
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: root.startUpdate()
          }
        }
      }
    }
  }
}
