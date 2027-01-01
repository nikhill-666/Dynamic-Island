import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Available updates — a read-only look at what an upgrade would install.
//
// The window is an overlay rather than a Hyprland toplevel: it is summoned by
// a key, dismissed with Esc, and never needs to be placed or resized by hand.
// Nothing here upgrades anything; the panel runs the check script, renders
// the result, and closes.
Item {
  id: root

  // Host injection (panel kind).
  property var shell: null
  property var manifest: null

  readonly property string moduleName: "nik.updates"

  property bool opened: false
  property bool checking: false
  property bool loaded: false
  property bool lockHeld: false
  property string updateState: "idle"
  property real updateStartedAt: 0
  property real updateFinishedAt: 0
  property int updateCode: 0
  property string updateMessage: ""
  property string authMode: "unknown"
  // Password prompt state. sudo's askpass helper publishes a token; the panel
  // shows a field and answers over the FIFO named after that token.
  property string passwordToken: ""
  property string passwordAnswered: ""
  property bool passwordPrompt: false
  property bool passwordSubmitted: false
  property string pendingPassword: ""
  property string passwordError: ""
  // The fingerprint card below mirrors what the Omarchy polkit agent shows
  // while a print is read. It does not change how authorization happens:
  // sudo's PAM stack still owns the reader. It exists so the wait has a face
  // and an Esc that cancels, instead of only a notification and a status line.
  property bool fingerprintFailed: false
  property real fingerprintShake: 0
  property string error: ""
  property var repo: []
  property var aur: []
  property real checkedAt: 0

  readonly property int total: repo.length + aur.length
  readonly property bool busy: checking && !loaded

  readonly property bool statusActive: updateState === "started"
    || updateState === "in_progress" || lockHeld
  readonly property bool updateRunning: statusActive
  // Fingerprint when the reader, the print and PAM are all in place; password
  // otherwise — the runner accepts either, this only picks the wording.
  readonly property bool passwordAuth: authMode === "password"

  readonly property string stateDir:
    (Quickshell.env("XDG_STATE_HOME")
      || (Quickshell.env("HOME") + "/.local/state"))
    + "/nik.updates"
  readonly property string statusPath: stateDir + "/status.json"
  readonly property string passwordRequestPath: stateDir + "/askpass.request"
  readonly property string answerFifo:
    stateDir + "/askpass." + passwordToken + ".fifo"

  readonly property string script: decodeURIComponent(
    Qt.resolvedUrl("bin/updates").toString().replace(/^file:\/\//, ""))
  readonly property string updateScript: decodeURIComponent(
    Qt.resolvedUrl("bin/update-run").toString().replace(/^file:\/\//, ""))
  readonly property string updateRunningScript: decodeURIComponent(
    Qt.resolvedUrl("bin/update-running").toString().replace(/^file:\/\//, ""))
  readonly property string cancelScript: decodeURIComponent(
    Qt.resolvedUrl("bin/cancel-update").toString().replace(/^file:\/\//, ""))
  readonly property string authModeScript: decodeURIComponent(
    Qt.resolvedUrl("bin/auth-mode").toString().replace(/^file:\/\//, ""))
  readonly property string answerScript: decodeURIComponent(
    Qt.resolvedUrl("bin/askpass-answer").toString().replace(/^file:\/\//, ""))
  readonly property string requestScript: decodeURIComponent(
    Qt.resolvedUrl("bin/askpass-request").toString().replace(/^file:\/\//, ""))

  // Same square as the polkit dialog: one glyph in a card, no field.
  readonly property bool fingerprintPrompt:
    authMode === "fingerprint" && updateState === "started"
  readonly property bool fingerprintCard:
    fingerprintPrompt || (authMode === "fingerprint" && fingerprintFailed)
  readonly property int fingerprintField: Math.max(Style.space(42),
    Style.spacing.controlHeight)
  readonly property int fingerprintSize: fingerprintField
    + Style.spacing.panelPadding * 2

  readonly property int cardWidth: Math.min(Style.space(760),
    overlay.width - Style.gapsOut * 2)
  readonly property int cardMaxHeight: overlay.height - Style.gapsOut * 2
  readonly property int listMaxHeight: Math.max(Style.space(120),
    Math.min(Style.space(430), cardMaxHeight - Style.space(240)))

  readonly property color background: Commons.Color.menu.background
  readonly property color foreground: Commons.Color.menu.text
  readonly property color accent: Commons.Color.accent
  readonly property color muted: Util.alpha(Commons.Color.menu.text, 0.5)
  readonly property color urgent: Commons.Color.urgent
  readonly property color hairline: Util.alpha(Commons.Color.menu.text, 0.1)
  readonly property color scrim: Commons.Color.menu.scrim

  readonly property string headline: {
    if (root.busy) return "Checking for updates…"
    if (root.statusActive) return "Updating"
    if (root.error && !root.loaded) return "Update check failed"
    if (!root.loaded) return "Available updates"
    if (root.updateState === "error" && root.total === 0) return "Update did not finish"
    if (root.error && root.total === 0) return "Update check failed"
    if (root.total === 0) return "Everything is up to date"
    return root.total + (root.total === 1
      ? " update is waiting"
      : " updates are waiting")
  }

  readonly property string checkedLine: {
    if (!root.loaded) return root.checking ? "Reading package databases" : ""
    var bits = []
    if (root.checkedAt > 0)
      bits.push("Checked " + Qt.formatTime(new Date(root.checkedAt * 1000), "HH:mm"))
    if (root.checking) bits.push("refreshing")
    return bits.join(" · ")
  }

  readonly property string statusLabel: {
    if (root.updateState === "started" && root.passwordSubmitted)
      return "Update started · checking password"
    if (root.updateState === "started")
      return "Update started · waiting for "
        + (root.passwordAuth ? "password" : "fingerprint")
    if (root.updateState === "in_progress") return "Update in progress"
    if (root.updateState === "completed") return "Update completed"
    if (root.updateState === "error")
      return "Update error" + (root.updateCode ? " · exit " + root.updateCode : "")
    if (root.lockHeld) return "Update in progress"
    return ""
  }

  readonly property string statusIcon: {
    if (root.statusActive) return "◐"
    if (root.updateState === "completed") return "✓"
    if (root.updateState === "error") return "!"
    return ""
  }

  readonly property color statusColor:
    root.updateState === "error" ? root.urgent : root.accent

  readonly property string statusTime: {
    var stamp = root.updateFinishedAt > 0 ? root.updateFinishedAt : root.updateStartedAt
    return stamp > 0 ? Qt.formatTime(new Date(stamp * 1000), "HH:mm") : ""
  }

  onFingerprintPromptChanged: if (fingerprintPrompt) Qt.callLater(function() {
    if (keyCatcher) keyCatcher.forceActiveFocus()
  })
  onFingerprintFailedChanged: if (fingerprintFailed) fingerprintShakeAnim.restart()

  // One flat model for the ListView: section headings and package rows share
  // the same list so a long update list scrolls as one surface.
  readonly property var displayRows: {
    var rows = []
    if (repo.length > 0) {
      rows.push({ header: "Repository · " + repo.length })
      for (var i = 0; i < repo.length; i++)
        rows.push({ name: repo[i].name, from: repo[i].from,
                    to: repo[i].to, aur: false })
    }
    if (aur.length > 0) {
      rows.push({ header: "AUR · " + aur.length })
      for (var j = 0; j < aur.length; j++)
        rows.push({ name: aur[j].name, from: aur[j].from,
                    to: aur[j].to, aur: true })
    }
    return rows
  }

  function open() {
    opened = true
    if (!loaded || checkedAt <= 0 || Date.now() / 1000 - checkedAt > 60) refresh()
    if (!lockProbe.running) lockProbe.running = true
    if (!authProbe.running) authProbe.running = true
    Qt.callLater(function() {
      if (keyCatcher) keyCatcher.forceActiveFocus()
    })
  }

  function close() {
    if (root.passwordPrompt) root.cancelPassword()
    opened = false
  }

  function dismiss() {
    root.requestClose()
  }

  // Esc and the scrim report through the shell, so its openPanelIds map stays
  // in step and the next SUPER+U opens the panel again instead of hiding it.
  function requestClose() {
    // Esc while authorization is still pending (fingerprint or password) means
    // "stop", not "hide": nothing has changed yet, and hiding would leave sudo
    // waiting for a prompt the user just declined.
    if (root.updateState === "started") {
      root.cancelUpdate()
      return
    }
    if (shell && typeof shell.hide === "function") shell.hide(moduleName)
    else close()
  }

  function cancelUpdate() {
    if (root.cancelProc.running) return
    root.passwordPrompt = false
    root.passwordSubmitted = false
    root.pendingPassword = ""
    root.passwordToken = ""
    root.passwordAnswered = ""
    root.cancelProc.running = true
  }

  function focusKeyCatcher() {
    Qt.callLater(function() {
      if (keyCatcher) keyCatcher.forceActiveFocus()
    })
  }

  function showPassword(token) {
    if (token === "" || token === root.passwordAnswered) return
    // A second request right after an answer means sudo rejected that password.
    if (root.passwordAnswered !== "") root.passwordError = "Password not accepted"
    root.passwordToken = token
    root.passwordPrompt = true
    root.passwordSubmitted = false
    Qt.callLater(function() {
      if (passwordField) passwordField.forceActiveFocus()
    })
  }

  function submitPassword() {
    if (!root.passwordPrompt || root.passwordSubmitted) return
    var password = passwordField.text
    if (password === "") return
    var token = root.passwordToken
    passwordField.text = ""
    root.pendingPassword = password
    root.passwordAnswered = token
    root.passwordPrompt = false
    root.passwordSubmitted = true
    root.passwordError = ""
    passwordAnswer.command = [
      root.answerScript, root.stateDir + "/askpass." + token + ".fifo"]
    passwordAnswer.running = true
    root.focusKeyCatcher()
  }

  function cancelPassword() {
    if (!root.passwordPrompt) return
    var token = root.passwordToken
    root.passwordAnswered = token
    root.passwordPrompt = false
    root.passwordSubmitted = false
    root.passwordToken = ""
    passwordCancel.command = [
      root.answerScript, "--cancel", root.stateDir + "/askpass." + token + ".fifo"]
    passwordCancel.running = true
  }

  function toggle() {
    if (opened) requestClose()
    else open()
  }

  function refresh() {
    if (checker.running) return
    checking = true
    error = ""
    checker.running = true
  }

  // Hand the update to a detached runner: the standard Omarchy update gives
  // itself a PTY, asks for the fingerprint or (through the panel) a password,
  // and restarts the shell halfway through, so it must not be a child of this
  // panel. The panel stays open either way: fingerprint mode shows progress,
  // password mode additionally grows the password field when sudo asks.
  function startUpdate() {
    if (root.total === 0 || root.updateRunning) return
    root.lockHeld = true
    root.fingerprintFailed = false
    root.passwordAnswered = ""
    root.passwordError = ""
    root.passwordPrompt = false
    root.passwordSubmitted = false
    root.passwordToken = ""
    if (!authProbe.running) authProbe.running = true
    Util.execArgv(["setsid", root.updateScript])
  }

  function applyStatus(raw) {
    var data
    try {
      data = JSON.parse(String(raw || ""))
    } catch (e) {
      return
    }
    if (!data || typeof data !== "object") return

    var state = String(data.state || "idle")
    if (["idle", "started", "in_progress", "completed", "error"].indexOf(state) < 0)
      state = "idle"

    var previous = root.updateState
    var code = Number(data.code) || 0
    root.updateState = state
    root.updateStartedAt = Number(data.started) || 0
    root.updateFinishedAt = Number(data.finished) || 0
    root.updateCode = code
    root.updateMessage = String(data.message || "")

    // Once authorization has an answer, no prompt can still be valid.
    if (state !== "started") {
      root.passwordPrompt = false
      root.passwordSubmitted = false
      root.pendingPassword = ""
      root.passwordToken = ""
      root.passwordAnswered = ""
    }

    // A fresh run starts answering from scratch; a retry keeps its token so
    // the rejected password is recognized as such.
    if (state === "started" && previous !== "started") {
      root.passwordAnswered = ""
      root.passwordError = ""
    }

    // The runner writes one of these as it exits, so its lock is already gone
    // (or about to be). Clearing it here keeps "Updating" from lingering until
    // the next five-second probe.
    if (state === "completed" || state === "error") root.lockHeld = false

    // A rejected or cancelled print lands as exit 2. Flash the card red for a
    // moment, exactly as the polkit dialog does, before returning to the list.
    if (state === "error" && code === 2 && previous !== "error"
        && root.authMode === "fingerprint") {
      root.fingerprintFailed = true
      fingerprintFailTimer.restart()
    }

    // A completed update means the list on screen is stale; check again.
    if (state === "completed" && previous !== "completed" && root.opened)
      Qt.callLater(root.refresh)
  }

  function isUpdate(item) {
    return item && typeof item.name === "string"
      && typeof item.from === "string" && typeof item.to === "string"
  }

  function apply(raw) {
    var data
    try {
      data = JSON.parse(String(raw || ""))
    } catch (e) {
      data = null
    }
    if (!data || typeof data !== "object") {
      error = "The update check returned an unreadable result"
      checking = false
      return
    }
    repo = Array.isArray(data.repo) ? data.repo.filter(isUpdate) : []
    aur = Array.isArray(data.aur) ? data.aur.filter(isUpdate) : []
    checkedAt = Number(data.checked) || 0
    var errors = Array.isArray(data.errors)
      ? data.errors.filter(function(e) { return typeof e === "string" && e !== "" })
      : []
    error = errors.join(" · ")
    loaded = true
    checking = false
  }

  Process {
    id: checker
    command: [root.script]
    running: false

    stdout: StdioCollector {
      id: stdout
      waitForEnd: true
      onStreamFinished: root.apply(text)
    }

    stderr: StdioCollector {
      id: stderr
      waitForEnd: true
    }

    onExited: function(exitCode) {
      root.checking = false
      if (!root.loaded && !root.error) {
        var detail = String(stderr.text || "").trim()
        root.error = detail || "Update check exited with code " + exitCode
      }
    }
  }

  Process {
    id: lockProbe
    command: [root.updateRunningScript]
    running: false

    onExited: function(exitCode) {
      var held = exitCode === 0
      root.lockHeld = held
      // A runner killed by a reboot or a crash leaves "in progress" behind.
      // Only trust it while the update lock is actually held; give a freshly
      // started run a grace period to acquire that lock.
      if (!held
          && (root.updateState === "started" || root.updateState === "in_progress")
          && root.updateStartedAt > 0
          && Date.now() / 1000 - root.updateStartedAt > 30) {
        root.updateState = "error"
        root.updateCode = root.updateCode || 1
        root.updateMessage = "Update stopped"
      }
    }
  }

  Process {
    id: cancelProc
    command: [root.cancelScript]
    running: false
  }

  Process {
    id: authProbe
    command: [root.authModeScript]
    running: false

    stdout: StdioCollector {
      id: authStdout
      waitForEnd: true
    }

    onExited: function(exitCode) {
      var mode = String(authStdout.text || "").trim()
      root.authMode = mode === "fingerprint" ? "fingerprint" : "password"
    }
  }

  // sudo's askpass helper publishes a token while it waits. Poll only during
  // the authorization window, and ignore the token just answered: a re-prompt
  // (a wrong password) comes with a new one.
  Process {
    id: passwordProbe
    command: [root.requestScript]
    running: false

    stdout: StdioCollector {
      id: passwordProbeOut
      waitForEnd: true
    }

    onExited: function(exitCode) {
      if (exitCode !== 0) return
      var token = String(passwordProbeOut.text || "").trim().split("\n")[0]
      if (!/^[A-Za-z0-9._-]+$/.test(token)) return
      root.showPassword(token)
    }
  }

  Timer {
    id: passwordPoll
    // Fast while authorization is pending; a slow watch afterwards in case a
    // long update outlives sudo's timestamp and needs the password again.
    interval: root.updateState === "started" ? 350 : 3000
    repeat: true
    // Fingerprint runs never reach askpass-gui, so they do not poll.
    running: root.opened
      && (root.updateState === "started" || root.updateState === "in_progress")
      && root.authMode !== "fingerprint"
      && !root.passwordPrompt
    onTriggered: if (!passwordProbe.running) passwordProbe.running = true
  }

  // The password only ever travels over stdin to the helper, which writes it
  // to sudo's private FIFO. Nothing secret is an argument or stays on disk.
  Process {
    id: passwordAnswer
    command: [root.answerScript, root.answerFifo]
    running: false
    stdinEnabled: true

    onStarted: {
      if (root.pendingPassword === "") {
        passwordAnswer.running = false
        return
      }
      passwordAnswer.write(root.pendingPassword + "\n")
      root.pendingPassword = ""
    }

    onExited: function(exitCode) {
      // Success leaves the "checking" label up: sudo either accepts (status
      // moves on) or asks again with a new token, which reopens the field.
      if (exitCode === 0) return
      root.passwordError = "That password request expired"
      root.passwordSubmitted = false
      root.focusKeyCatcher()
    }
  }

  Process {
    id: passwordCancel
    command: [root.answerScript, "--cancel", root.answerFifo]
    running: false
  }

  Timer {
    id: fingerprintFailTimer
    interval: 1800
    repeat: false
    onTriggered: root.fingerprintFailed = false
  }

  SequentialAnimation {
    id: fingerprintShakeAnim
    NumberAnimation { target: root; property: "fingerprintShake"; to: -8; duration: Style.duration(35); easing.type: Easing.OutQuad }
    NumberAnimation { target: root; property: "fingerprintShake"; to: 8; duration: Style.duration(50); easing.type: Easing.InOutQuad }
    NumberAnimation { target: root; property: "fingerprintShake"; to: 0; duration: Style.duration(55); easing.type: Easing.OutQuad }
  }

  FileView {
    id: statusFile
    path: root.statusPath
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: root.applyStatus(text())
    onFileChanged: reload()
  }

  Timer {
    interval: 5000
    running: root.opened
    repeat: true
    onTriggered: if (!lockProbe.running) lockProbe.running = true
  }

  OverlayWindow {
    id: overlay
    shown: root.opened
    WlrLayershell.namespace: "nik.updates"

    onShownChanged: if (shown) Qt.callLater(function() {
      if (keyCatcher) keyCatcher.forceActiveFocus()
    })

    Rectangle {
      anchors.fill: parent
      color: root.fingerprintCard ? Commons.Color.polkit.scrim : root.scrim
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.dismiss()
    }

    BorderSurface {
      id: card
      visible: !root.fingerprintCard
      anchors.centerIn: parent
      width: root.cardWidth
      height: Math.min(root.cardMaxHeight,
        layout.implicitHeight + card.contentTopInset + card.contentBottomInset)
      radius: Style.cornerRadius
      color: root.background
      borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.menu.border,
        Math.max(1, Style.space(2)))
      padding: Style.spacing.panelPadding

      // A click inside the card must not fall through to the scrim.
      MouseArea { anchors.fill: parent; onClicked: {} }

      Column {
        id: layout
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: card.contentTopInset
        anchors.leftMargin: card.contentLeftInset
        anchors.rightMargin: card.contentRightInset
        spacing: Style.spacing.md

        RowLayout {
          width: parent.width
          spacing: Style.spacing.lg

          ColumnLayout {
            Layout.fillWidth: true
            spacing: Style.space(3)

            PanelSectionHeader {
              text: "Available updates"
              foreground: root.muted
            }

            Text {
              textFormat: Text.PlainText
              Layout.fillWidth: true
              text: root.headline
              color: root.error && !root.loaded ? root.urgent : root.foreground
              font.family: Style.font.family
              font.pixelSize: Style.font.heading
              font.weight: Font.DemiBold
              wrapMode: Text.WordWrap
            }

            Text {
              textFormat: Text.PlainText
              Layout.fillWidth: true
              visible: text !== ""
              text: root.checkedLine
              color: root.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
          }

          BorderSurface {
            Layout.alignment: Qt.AlignTop
            Layout.preferredWidth: modeLabel.implicitWidth + Style.space(16)
            Layout.preferredHeight: Style.space(22)
            radius: Style.cornerRadius
            color: Util.alpha(root.accent, 0.1)
            borderSpec: Border.flat(Util.alpha(root.accent, 0.35),
              Math.max(1, Style.space(1)))

            Text {
              id: modeLabel
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "FULL UPDATE"
              color: root.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
              font.letterSpacing: 0.6
            }
          }

          Rectangle {
            Layout.alignment: Qt.AlignTop
            Layout.preferredWidth: escLabel.implicitWidth + Style.space(14)
            Layout.preferredHeight: Style.space(22)
            radius: Style.cornerRadius
            color: "transparent"
            border.width: Math.max(1, Style.space(1))
            border.color: root.hairline

            Text {
              id: escLabel
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "Esc"
              color: root.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.dismiss()
            }
          }
        }

        // Update progress: Started, In Progress, Completed or Error. The bar
        // slides while the update is live and settles to a full accent/urgent
        // line once it has an answer.
        ColumnLayout {
          width: parent.width
          visible: root.updateState !== "idle" || root.lockHeld
          spacing: Style.space(6)

          RowLayout {
            width: parent.width
            spacing: Style.space(8)

            Text {
              textFormat: Text.PlainText
              text: root.statusIcon
              color: root.statusColor
              font.family: Style.font.family
              font.pixelSize: Style.font.body

              RotationAnimator on rotation {
                running: root.statusActive
                loops: Animation.Infinite
                from: 0
                to: 360
                duration: 900
              }
            }

            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: root.statusLabel
              color: root.statusColor
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: root.updateState === "error"
              wrapMode: Text.WordWrap
            }

            Text {
              textFormat: Text.PlainText
              text: root.statusTime
              color: root.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
          }

          // Why a run failed, not just its exit code — "Fingerprint not
          // accepted" or "Password not accepted" is actionable where "exit 1"
          // is not.
          Text {
            Layout.fillWidth: true
            visible: root.updateState === "error" && root.updateMessage !== ""
            textFormat: Text.PlainText
            text: root.updateMessage
            color: root.urgent
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }

          // sudo is waiting on this field, so it is the authorization prompt:
          // the same focused-field treatment the shell's polkit dialog uses.
          ColumnLayout {
            Layout.fillWidth: true
            spacing: Style.space(4)
            visible: root.passwordPrompt || root.passwordSubmitted
              || root.passwordError !== ""

            RowLayout {
              Layout.fillWidth: true
              visible: root.passwordPrompt || root.passwordSubmitted
              spacing: Style.space(10)

              Text {
                textFormat: Text.PlainText
                text: "\uf023"
                color: root.accent
                font.family: Style.font.family
                font.pixelSize: Style.font.body
              }

              TextField {
                id: passwordField
                Layout.fillWidth: true
                visible: root.passwordPrompt
                password: true
                placeholderText: "Password"
                onAccepted: root.submitPassword()

                Keys.onPressed: function(event) {
                  if (event.key === Qt.Key_Escape) {
                    root.dismiss()
                    event.accepted = true
                  }
                }
              }

              Text {
                Layout.fillWidth: true
                visible: !root.passwordPrompt
                textFormat: Text.PlainText
                text: "Checking password…"
                color: root.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
              }
            }

            Text {
              Layout.fillWidth: true
              visible: root.passwordPrompt
              textFormat: Text.PlainText
              text: "Enter to authorize · Esc to cancel"
              color: root.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }

            Text {
              Layout.fillWidth: true
              visible: root.passwordError !== ""
              textFormat: Text.PlainText
              text: root.passwordError
              color: root.urgent
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }
          }

          Rectangle {
            id: progressTrack
            Layout.fillWidth: true
            Layout.preferredHeight: Math.max(2, Style.space(2))
            height: Math.max(2, Style.space(2))
            radius: height / 2
            color: Util.alpha(root.foreground, 0.08)
            clip: true

            Rectangle {
              visible: root.updateState === "completed" || root.updateState === "error"
              width: parent.width
              height: parent.height
              radius: parent.radius
              color: root.updateState === "error" ? root.urgent : root.accent
            }

            Rectangle {
              id: progressBar
              visible: root.statusActive
              width: Math.max(progressTrack.width * 0.28, Style.space(48))
              height: progressTrack.height
              radius: progressTrack.radius
              color: root.accent

              NumberAnimation on x {
                running: root.statusActive
                loops: Animation.Infinite
                from: -progressBar.width
                to: progressTrack.width
                duration: Math.max(1, Style.duration(1100))
                easing.type: Easing.InOutSine
              }
            }
          }
        }

        Rectangle {
          width: parent.width
          height: Math.max(1, Style.space(1))
          color: root.hairline
        }

        // Initial check: the databases take a moment.
        Row {
          visible: root.busy
          width: parent.width
          height: Style.space(64)
          x: Style.space(10)
          spacing: Style.space(10)

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "⟳"
            color: root.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.heading

            RotationAnimator on rotation {
              running: root.busy
              loops: Animation.Infinite
              from: 0
              to: 360
              duration: 900
            }
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "Checking Arch repositories and AUR…"
            color: root.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }
        }

        // Nothing to show, and the check actually completed.
        Column {
          visible: root.loaded && root.total === 0 && !root.checking && !root.statusActive
          width: parent.width
          spacing: Style.space(4)

          Item { width: 1; height: Style.space(14) }

          Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: root.error ? "!" : "✓"
            color: root.error ? root.urgent : root.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.display
          }

          Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: root.error ? "The check did not finish cleanly"
                             : "No package updates are waiting"
            color: root.foreground
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
          }

          Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: root.error ? root.error : "Press R to check again"
            color: root.error ? root.urgent : root.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }

          Item { width: 1; height: Style.space(14) }
        }

        ListView {
          id: listView
          visible: root.total > 0
          width: parent.width
          height: Math.min(contentHeight, root.listMaxHeight)
          model: root.displayRows
          clip: true
          spacing: Style.space(2)
          boundsBehavior: Flickable.StopAtBounds

          delegate: Item {
            id: rowDelegate
            required property var modelData
            width: listView.width
            height: rowDelegate.modelData.header !== undefined
              ? headerText.implicitHeight
              : Style.space(38)

            PanelSectionHeader {
              id: headerText
              visible: rowDelegate.modelData.header !== undefined
              width: parent.width
              leftPadding: Style.space(10)
              topPadding: Style.space(8)
              bottomPadding: Style.space(4)
              text: rowDelegate.modelData.header || ""
              foreground: root.muted
            }

            UpdateRow {
              visible: rowDelegate.modelData.header === undefined
              anchors.fill: parent
              entry: rowDelegate.modelData
            }
          }
        }

        // Partial results plus a failed source still deserve an explanation,
        // without hiding the packages that did answer.
        Text {
          visible: root.error !== "" && root.total > 0
          width: parent.width
          leftPadding: Style.space(10)
          rightPadding: Style.space(10)
          topPadding: Style.space(8)
          bottomPadding: Style.space(4)
          textFormat: Text.PlainText
          text: root.error
          color: root.urgent
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
        }
        Rectangle {
          width: parent.width
          height: Math.max(1, Style.space(1))
          color: root.hairline
        }

        RowLayout {
          width: parent.width
          spacing: Style.spacing.lg

          BorderSurface {
            id: updateButton
            visible: root.total > 0 && !root.updateRunning
            Layout.preferredWidth: updateLabel.implicitWidth + Style.space(22)
            Layout.preferredHeight: Style.space(32)
            radius: Style.cornerRadius
            color: updateMouse.containsMouse
              ? Util.alpha(root.accent, 0.22)
              : Util.alpha(root.accent, 0.12)
            borderSpec: Border.flat(Util.alpha(root.accent, 0.55),
              Math.max(1, Style.space(1)))

            Text {
              id: updateLabel
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "Update all (" + root.total + ")"
              color: root.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: true
            }

            MouseArea {
              id: updateMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.startUpdate()
            }
          }

          Item { Layout.fillWidth: true }

          Text {
            textFormat: Text.PlainText
            text: "R refresh"
            color: root.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }

          Text {
            textFormat: Text.PlainText
            text: "·"
            color: root.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }

          Text {
            textFormat: Text.PlainText
            text: "Esc close"
            color: root.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }
        }

        Text {
          width: parent.width
          visible: root.total > 0 && !root.updateRunning
          textFormat: Text.PlainText
          text: "Runs the standard Omarchy update · " + (root.authMode === "password"
            ? "password in this panel"
            : root.authMode === "fingerprint"
              ? "fingerprint · no terminal"
              : "fingerprint or password")
          color: root.muted
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
        }
      }
    }

    // The authorization face of the polkit agent, in this panel's window: one
    // square holding just the sensor glyph, the reason above it, Esc to stop.
    // The reading itself still belongs to sudo's PAM stack.
    Column {
      visible: root.fingerprintCard
      anchors.centerIn: parent
      width: Math.min(Style.space(360), overlay.width - Style.gapsOut * 2)
      spacing: Style.spacing.md

      Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: "Authorize the update"
        color: root.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.subtitle
        font.weight: Font.DemiBold
      }

      Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        visible: text !== ""
        textFormat: Text.PlainText
        text: root.total > 0
          ? root.total + (root.total === 1 ? " package is ready" : " packages are ready")
          : ""
        color: root.muted
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }

      BorderSurface {
        anchors.horizontalCenter: parent.horizontalCenter
        width: root.fingerprintSize
        height: root.fingerprintSize
        radius: Style.cornerRadius
        color: Commons.Color.polkit.background
        borderSpec: Border.surfaceSpec("polkit",
          root.fingerprintFailed ? "border-error" : "border",
          root.fingerprintFailed ? root.urgent : Commons.Color.polkit.border,
          Math.max(1, Style.space(2)), "border-alpha")

        OpticalGlyph {
          anchors.centerIn: parent
          anchors.horizontalCenterOffset: root.fingerprintShake
          width: Math.round(root.fingerprintField * 0.7)
          height: width
          text: "\udb80\ude37"
          fontFamily: Style.font.menuFamily
          fontSize: Math.round(root.fingerprintField * 0.7)
          color: root.fingerprintFailed
            ? root.urgent
            : Commons.Color.polkit.accent
        }
      }

      Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: root.fingerprintFailed
          ? (root.updateMessage !== "" ? root.updateMessage : "Fingerprint not accepted")
          : "Touch the fingerprint sensor"
        color: root.fingerprintFailed ? root.urgent : root.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }

      Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        visible: !root.fingerprintFailed
        textFormat: Text.PlainText
        text: "Esc cancels · nothing has changed yet"
        color: root.muted
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }
    }

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      blocked: passwordField.activeFocus
      onCloseRequested: root.dismiss()
      onMoveRequested: function(dx, dy) {
        if (root.fingerprintCard) return
        var step = Style.space(44)
        listView.contentY = Math.max(0, Math.min(
          Math.max(0, listView.contentHeight - listView.height),
          listView.contentY + dy * step))
      }
      onTextKey: function(text, modifiers) {
        if (root.fingerprintCard) return
        if (text === "r" || text === "R") root.refresh()
      }
    }
  }
}
