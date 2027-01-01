import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Timer — a keyboard-summoned countdown panel.
//
// Presets start in one click (or with Enter after choosing with the arrows);
// a custom duration can be typed as minutes, m:ss or h:mm:ss. While a timer
// runs the BurnDial coil shortens toward the centre, shedding sparks, and
// closing the panel leaves the timer running inside the shell. Expiry rings a
// chime and posts a critical notification; opening the panel then shows the
// burst alert with Again / Dismiss.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool opened: false

  readonly property string moduleName: "nik.timer"
  readonly property var presets: [5, 9, 15, 30, 60]

  // ---- timer state ---------------------------------------------------------
  property string timerState: "idle" // idle | running | paused | finished
  property double durationMs: 5 * 60 * 1000
  property double remainingMs: 5 * 60 * 1000
  property double endAt: 0
  property double finishedAt: 0
  property double nowMs: Date.now()
  property double alertStartMs: 0
  property string timerLabel: "5 min"
  property bool alerted: false

  // ---- setup controls ------------------------------------------------------
  property int selectedPreset: 0
  property string customText: ""
  property bool customInvalid: false

  // ---- persistence ---------------------------------------------------------
  readonly property string stateDir:
    (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state"))
    + "/nik.timer"
  readonly property string statePath: root.stateDir + "/state.json"
  property bool stateLoaded: false
  property bool pendingSave: false

  // Alarm: Defender's "enemy appear" LFSR sweep, bundled with the plugin so it
  // does not depend on the original Downloads copy.
  readonly property string alarmSound: decodeURIComponent(
    Qt.resolvedUrl("assets/defender_15_APPEAR.wav").toString().replace(/^file:\/\//, ""))

  readonly property var clockLocale: Qt.locale(Commons.I18n.formatLocale)

  readonly property bool running: timerState === "running"
  readonly property bool paused: timerState === "paused"
  readonly property bool finished: timerState === "finished"

  readonly property double remainingNow:
    root.running ? Math.max(0, root.endAt - root.nowMs)
                 : (root.paused ? root.remainingMs : 0)
  readonly property int customSeconds: Model.parseInput(root.customText)
  readonly property bool customHasText: root.customText.trim().length > 0
  readonly property double previewMs:
    root.customSeconds > 0
      ? root.customSeconds * 1000
      : root.presets[Math.max(0, root.selectedPreset)] * 60000

  readonly property real progress: {
    if (root.finished) return 0
    if (root.timerState === "idle") return 1
    if (root.durationMs <= 0) return 0
    return Util.clamp(root.remainingNow / root.durationMs, 0, 1)
  }

  readonly property string displayTime: {
    if (root.finished) return "00:00"
    if (root.timerState === "idle") return Model.formatTime(root.previewMs)
    return Model.formatTime(root.remainingNow)
  }
  readonly property string dialCaption:
    root.finished ? "TIME'S UP"
    : (root.paused ? "PAUSED" : (root.running ? "REMAINING" : "READY"))

  readonly property string endTimeText: root.endAt > 0
    ? new Date(root.endAt).toLocaleTimeString(root.clockLocale, "HH:mm")
    : ""
  readonly property string statusLine: {
    if (root.running) return "Running \u00b7 ends " + root.endTimeText
    if (root.paused) return "Paused \u00b7 " + Model.formatTime(root.remainingMs) + " left"
    if (root.finished) return root.timerLabel + " timer finished"
    if (root.customSeconds > 0) return "Custom \u00b7 " + Model.describeSeconds(root.customSeconds)
    return "Preset \u00b7 " + Model.describeSeconds(root.presets[Math.max(0, root.selectedPreset)] * 60)
  }
  readonly property string hintLine: {
    if (root.finished) return "Enter runs it again \u00b7 Esc dismisses"
    if (root.running || root.paused)
      return "Space " + (root.paused ? "resumes" : "pauses")
        + " \u00b7 + adds a minute \u00b7 Esc hides, timer keeps running"
    return "\u2190/\u2192 choose \u00b7 Enter start \u00b7 Tab or type digits for custom"
  }

  // ---- theme + geometry ----------------------------------------------------
  readonly property color background: Commons.Color.popups.background
  readonly property color foreground: Commons.Color.popups.text
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: Commons.Color.urgent
  readonly property color muted: Util.alpha(root.foreground, 0.55)
  readonly property color hairline: Util.alpha(root.foreground, 0.1)
  readonly property int cardWidth: Math.min(Style.space(560), overlay.width - Style.gapsOut * 2)
  readonly property int dialSize: Math.min(Style.space(300),
    Math.max(Style.space(208), overlay.height - Style.space(330)))

  Component.onCompleted: {
    // The state file lives under a directory of our own; make sure it exists
    // so the first write succeeds without a shell wrapper.
    Quickshell.execDetached(["mkdir", "-p", root.stateDir])
  }

  // ---- shell contract ------------------------------------------------------
  function open(payloadJson) {
    var now = Date.now()
    root.nowMs = now
    if (root.timerState === "running" && now >= root.endAt) root.finishTimer()
    if (root.timerState === "finished") root.alertStartMs = now
    root.opened = true
    root.customInvalid = false
    Qt.callLater(function() {
      if (keyCatcher) keyCatcher.forceActiveFocus()
    })
  }

  function close() {
    root.opened = false
  }

  function requestClose() {
    if (root.timerState === "finished") root.resetIdle()
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide(root.moduleName)
    else
      root.opened = false
  }

  function toggle() {
    if (root.opened) root.requestClose()
    else root.open("{}")
  }

  // ---- timer actions -------------------------------------------------------
  function focusKeys() {
    if (!root.opened) return
    if (keyCatcher) keyCatcher.forceActiveFocus()
    Qt.callLater(function() {
      if (root.opened && keyCatcher) keyCatcher.forceActiveFocus()
    })
  }

  function setCustomText(value) {
    root.customText = String(value || "")
    root.customInvalid = false
    if (customField && customField.text !== root.customText)
      customField.text = root.customText
  }

  function resetIdle() {
    root.timerState = "idle"
    root.endAt = 0
    root.finishedAt = 0
    root.remainingMs = 0
    root.alerted = false
    root.alertStartMs = 0
    root.nowMs = Date.now()
    root.setCustomText("")
    if (customField) customField.focus = false
    root.saveState()
  }

  function startTimer(seconds, label) {
    var total = Math.round(Number(seconds) || 0)
    if (total <= 0) return
    total = Math.min(Model.MAX_SECONDS, total)
    var ms = total * 1000
    root.nowMs = Date.now()
    root.durationMs = ms
    root.remainingMs = ms
    root.endAt = root.nowMs + ms
    root.finishedAt = 0
    root.alertStartMs = 0
    root.alerted = false
    root.timerLabel = label || Model.describeSeconds(total)
    root.timerState = "running"
    root.customInvalid = false
    root.setCustomText("")
    // A hidden TextField can keep activeFocus and swallow shortcuts, so drop
    // its focus explicitly before handing the keyboard back to the panel.
    if (customField) customField.focus = false
    root.saveState()
    root.focusKeys()
  }

  function startPreset(index) {
    var i = Math.max(0, Math.min(root.presets.length - 1, index))
    root.selectedPreset = i
    root.startTimer(root.presets[i] * 60, root.presets[i] + " min")
  }

  function startCustom() {
    var sec = root.customSeconds
    if (!(sec > 0)) {
      root.customInvalid = true
      if (root.opened && customField) customField.forceActiveFocus()
      return
    }
    root.startTimer(sec, Model.describeSeconds(sec))
  }

  function stepPreset(delta) {
    root.setCustomText("")
    var count = root.presets.length
    root.selectedPreset = ((root.selectedPreset + delta) % count + count) % count
  }

  function togglePause() {
    if (root.timerState === "running") {
      var now = Date.now()
      root.nowMs = now
      var left = Math.max(0, root.endAt - now)
      if (left <= 0) { root.finishTimer(); return }
      root.remainingMs = left
      root.endAt = 0
      root.timerState = "paused"
      root.saveState()
    } else if (root.timerState === "paused") {
      root.nowMs = Date.now()
      root.endAt = root.nowMs + root.remainingMs
      root.timerState = "running"
      root.saveState()
    }
  }

  function addMinute() {
    if (root.timerState === "running") {
      root.nowMs = Date.now()
      root.endAt += 60000
      root.durationMs += 60000
      root.timerLabel = Model.describeSeconds(Math.round(root.durationMs / 1000))
      root.saveState()
    } else if (root.timerState === "paused") {
      root.durationMs += 60000
      root.remainingMs += 60000
      root.timerLabel = Model.describeSeconds(Math.round(root.durationMs / 1000))
      root.saveState()
    }
  }

  function cancelTimer() {
    root.resetIdle()
    root.focusKeys()
  }

  function restartTimer() {
    if (root.durationMs <= 0) return
    root.startTimer(Math.round(root.durationMs / 1000), root.timerLabel)
  }

  function finishTimer() {
    if (root.timerState === "finished") return
    var now = Date.now()
    root.nowMs = now
    root.remainingMs = 0
    root.finishedAt = now
    root.alertStartMs = now
    root.timerState = "finished"
    root.alerted = false
    root.saveState()
    root.fireAlert()
  }

  function fireAlert() {
    if (root.alerted) return
    root.alerted = true
    root.saveState()
    Util.execArgv([
      "omarchy-notification-send",
      "-u", "critical",
      "--app-name", "Timer",
      "-g", "\u{F13AB}",
      "Time's up",
      root.timerLabel + " timer finished"
    ])
    Util.execArgv(["canberra-gtk-play", "-f", root.alarmSound, "-l", "3"])
  }

  function tick() {
    var now = Date.now()
    root.nowMs = now
    if (root.timerState === "running" && now >= root.endAt) root.finishTimer()
  }

  // Fresh snapshot for the Dynamic Island inline timer panel (and CLI/IPC).
  // Re-reads the clock and finishes an overdue timer before reporting state.
  function snapshotJson() {
    var now = Date.now()
    if (root.timerState === "running" && now >= root.endAt) root.finishTimer()
    root.nowMs = now
    return JSON.stringify({
      version: 1,
      state: root.timerState,
      running: root.running,
      paused: root.paused,
      finished: root.finished,
      durationMs: root.durationMs,
      remainingMs: root.remainingNow,
      remainingNow: root.remainingNow,
      endAt: root.endAt,
      finishedAt: root.finishedAt,
      nowMs: root.nowMs,
      alertStartMs: root.alertStartMs,
      label: root.timerLabel,
      presets: root.presets,
      selectedPreset: root.selectedPreset,
      customText: root.customText,
      customInvalid: root.customInvalid,
      customSeconds: root.customSeconds,
      previewMs: root.previewMs,
      progress: root.progress,
      displayTime: root.displayTime,
      dialCaption: root.dialCaption,
      statusLine: root.statusLine,
      hintLine: root.hintLine,
      endTimeText: root.endTimeText,
      alerted: root.alerted
    })
  }

  // ---- state file ----------------------------------------------------------
  function serializeState() {
    return JSON.stringify({
      version: 1,
      state: root.timerState,
      durationMs: root.durationMs,
      remainingMs: root.timerState === "paused" ? root.remainingMs : 0,
      endAt: root.timerState === "running" ? root.endAt : 0,
      finishedAt: root.finishedAt,
      label: root.timerLabel,
      alerted: root.alerted
    }) + "\n"
  }

  function saveState() {
    if (!root.stateLoaded) {
      root.pendingSave = true
      return
    }
    try { stateFile.setText(root.serializeState()) } catch (e) {}
  }

  function restoreState(raw) {
    var data
    try { data = JSON.parse(String(raw || "")) } catch (e) { return }
    if (!data || typeof data !== "object" || Array.isArray(data)) return

    var state = String(data.state || "idle")
    if (state !== "running" && state !== "paused" && state !== "finished") return

    var now = Date.now()
    var maxMs = Model.MAX_SECONDS * 1000
    var dur = Number(data.durationMs)
    var rem = Number(data.remainingMs)
    var endAt = Number(data.endAt)
    var finAt = Number(data.finishedAt)
    if (!isFinite(dur) || dur <= 0) return
    dur = Math.max(1000, Math.min(maxMs, dur))
    var label = typeof data.label === "string" && data.label.trim() !== ""
      ? data.label.slice(0, 80)
      : Model.describeSeconds(Math.round(dur / 1000))

    if (state === "running") {
      if (!isFinite(endAt) || endAt <= 0) return
      var left = endAt - now
      if (left > 0) {
        root.durationMs = Math.min(maxMs, Math.max(dur, left))
        root.remainingMs = left
        root.endAt = endAt
        root.finishedAt = 0
        root.timerLabel = label
        root.alerted = false
        root.timerState = "running"
        root.nowMs = now
      } else {
        var finishedAt = isFinite(finAt) && finAt > 0 ? finAt : endAt
        if (now - finishedAt > 10 * 60 * 1000) {
          root.resetIdle()
          return
        }
        root.durationMs = dur
        root.remainingMs = 0
        root.endAt = endAt
        root.finishedAt = finishedAt
        root.timerLabel = label
        root.alerted = data.alerted === true
        root.alertStartMs = now
        root.timerState = "finished"
        root.nowMs = now
        if (!root.alerted) root.fireAlert()
      }
    } else if (state === "paused") {
      if (!isFinite(rem) || rem <= 0) return
      root.durationMs = Math.max(dur, Math.min(maxMs, rem))
      root.remainingMs = Math.max(1, Math.min(root.durationMs, rem))
      root.endAt = 0
      root.finishedAt = 0
      root.timerLabel = label
      root.alerted = false
      root.timerState = "paused"
      root.nowMs = now
    } else if (state === "finished") {
      if (!isFinite(finAt) || finAt <= 0 || now - finAt > 10 * 60 * 1000) return
      root.durationMs = dur
      root.remainingMs = 0
      root.endAt = 0
      root.finishedAt = finAt
      root.timerLabel = label
      root.alerted = data.alerted === true
      root.alertStartMs = now
      root.timerState = "finished"
      root.nowMs = now
      if (!root.alerted) root.fireAlert()
    }
  }

  FileView {
    id: stateFile
    path: root.statePath
    atomicWrites: true
    printErrors: false
    onLoaded: {
      if (root.stateLoaded) return
      root.stateLoaded = true
      root.restoreState(text())
      if (root.pendingSave) {
        root.pendingSave = false
        root.saveState()
      }
    }
    onLoadFailed: {
      if (root.stateLoaded) return
      root.stateLoaded = true
      if (root.pendingSave) {
        root.pendingSave = false
        root.saveState()
      }
    }
  }

  // Animation-rate ticks while the panel is open; a slow watch while hidden so
  // the timer still expires and alerts when the panel is closed.
  Timer {
    id: displayTimer
    interval: Style.reduceMotion ? 250 : 33
    repeat: true
    running: root.opened
      && (root.timerState === "running" || root.timerState === "finished")
    onTriggered: root.tick()
  }

  Timer {
    id: backgroundTimer
    interval: 250
    repeat: true
    running: root.timerState === "running" && !root.opened
    onTriggered: root.tick()
  }

  // In-process IPC for the Dynamic Island inline Timer panel (and inspection
  // from `omarchy-shell nik.timer snapshot`). Every action returns a fresh
  // snapshot so the caller can update immediately, without waiting for a poll.
  ShellIpc {
    target: "nik.timer"

    function snapshot(): string {
      return root.snapshotJson()
    }

    function setCustomText(text: string): string {
      root.setCustomText(String(text || ""))
      return root.snapshotJson()
    }

    function startPreset(index: string): string {
      var i = Number(index)
      root.startPreset(isFinite(i) ? Math.round(i) : 0)
      return root.snapshotJson()
    }

    function startCustom(text: string): string {
      root.setCustomText(String(text || ""))
      root.startCustom()
      return root.snapshotJson()
    }

    function stepPreset(delta: string): string {
      var d = Number(delta)
      root.stepPreset(isFinite(d) ? Math.round(d) : 1)
      return root.snapshotJson()
    }

    function togglePause(): string {
      root.togglePause()
      return root.snapshotJson()
    }

    function addMinute(): string {
      root.addMinute()
      return root.snapshotJson()
    }

    function cancel(): string {
      root.cancelTimer()
      return root.snapshotJson()
    }

    function restart(): string {
      root.restartTimer()
      return root.snapshotJson()
    }

    function reset(): string {
      root.resetIdle()
      return root.snapshotJson()
    }

    function dismiss(): string {
      root.resetIdle()
      if (root.opened) root.requestClose()
      return root.snapshotJson()
    }
  }

  OverlayWindow {
    id: overlay
    shown: root.opened
    WlrLayershell.namespace: "nik-timer"

    onShownChanged: if (shown) Qt.callLater(function() {
      if (keyCatcher) keyCatcher.forceActiveFocus()
    })

    Rectangle {
      anchors.fill: parent
      color: Commons.Color.menu.scrim
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.requestClose()
    }

    Rectangle {
      id: card
      anchors.centerIn: parent
      width: root.cardWidth
      height: Math.min(overlay.height - Style.gapsOut * 2,
        contentColumn.implicitHeight + Style.space(40))
      radius: Style.cornerRadius
      color: root.background
      opacity: root.opened ? 1 : 0
      scale: root.opened ? 1 : 0.975

      Behavior on opacity {
        NumberAnimation { duration: Style.duration(170); easing.type: Easing.OutCubic }
      }
      Behavior on scale {
        NumberAnimation {
          duration: Style.duration(200)
          easing.type: Easing.Bezier
          easing.bezierCurve: Style.easeOut
        }
      }

      // Swallow clicks on the card so the scrim's close handler does not fire.
      MouseArea { anchors.fill: parent }

      FocusScope {
        id: keyCatcher
        anchors.fill: parent
        focus: root.opened
        Keys.priority: Keys.BeforeItem

        Keys.onPressed: function(event) {
          if (event.key === Qt.Key_Escape) {
            root.requestClose()
            event.accepted = true
            return
          }

          if (root.timerState === "idle") {
            // While the text field is focused it owns typing and Return; Tab
            // and Esc still belong to the panel.
            if (customField.activeFocus) {
              if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                customField.focus = false
                keyCatcher.forceActiveFocus()
                event.accepted = true
              }
              return
            }
            if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return

            if (event.key === Qt.Key_Left || event.key === Qt.Key_Up) {
              root.stepPreset(-1)
              event.accepted = true
              return
            }
            if (event.key === Qt.Key_Right || event.key === Qt.Key_Down) {
              root.stepPreset(1)
              event.accepted = true
              return
            }
            if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
              customField.forceActiveFocus()
              event.accepted = true
              return
            }
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter
                || event.key === Qt.Key_Space) {
              if (root.customHasText && root.customSeconds <= 0) root.startCustom()
              else if (root.customSeconds > 0) root.startCustom()
              else root.startPreset(root.selectedPreset)
              event.accepted = true
              return
            }
            if (event.text && event.text.length === 1 && /[0-9:]/.test(event.text)) {
              if (root.customText.length < 8) {
                root.setCustomText(root.customText + event.text)
                customField.forceActiveFocus()
                customField.cursorPosition = customField.text.length
              }
              event.accepted = true
              return
            }
            return
          }

          if (root.timerState === "running" || root.timerState === "paused") {
            if (event.key === Qt.Key_Space) {
              root.togglePause()
              event.accepted = true
              return
            }
            if (event.text === "+" || event.text === "=" || event.key === Qt.Key_Plus) {
              root.addMinute()
              event.accepted = true
              return
            }
            if (event.text === "c" || event.text === "C"
                || event.key === Qt.Key_Delete || event.key === Qt.Key_Backspace) {
              root.cancelTimer()
              event.accepted = true
              return
            }
            return
          }

          if (root.timerState === "finished") {
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter
                || event.key === Qt.Key_Space) {
              root.restartTimer()
              event.accepted = true
              return
            }
            if (event.text === "d" || event.text === "D") {
              root.resetIdle()
              root.requestClose()
              event.accepted = true
              return
            }
          }
        }

        Column {
          id: contentColumn
          anchors.top: parent.top
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.topMargin: Style.space(20)
          anchors.leftMargin: Style.space(20)
          anchors.rightMargin: Style.space(20)
          spacing: Style.space(12)

          // ---- header ------------------------------------------------------
          RowLayout {
            width: parent.width
            spacing: Style.space(10)

            Text {
              textFormat: Text.PlainText
              text: "\u{F13AB}"
              color: root.finished ? root.urgent : root.accent
              font.family: Style.font.family
              font.pixelSize: Math.round(Style.font.displayLarge * 0.92)
              Layout.alignment: Qt.AlignVCenter
            }

            Column {
              Layout.fillWidth: true
              spacing: 1

              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: "Timer"
                color: root.foreground
                font.family: Style.font.family
                font.pixelSize: Style.font.title
                font.bold: true
              }
              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: root.statusLine
                color: root.finished ? root.urgent : root.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
              }
            }

            Rectangle {
              Layout.alignment: Qt.AlignVCenter
              implicitWidth: escLabel.implicitWidth + Style.space(14)
              implicitHeight: Style.space(24)
              radius: height / 2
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
                onClicked: root.requestClose()
              }
            }
          }

          // ---- burning fuse dial -------------------------------------------
          Item {
            width: parent.width
            height: root.dialSize

            BurnDial {
              id: dial
              anchors.centerIn: parent
              width: root.dialSize
              height: root.dialSize
              progress: root.progress
              running: root.running || root.finished
              paused: root.paused
              finished: root.finished
              clock: root.nowMs
              burstClock: root.finished && !Style.reduceMotion
                ? Math.max(0, root.nowMs - root.alertStartMs) : 0
              timeText: root.displayTime
              captionText: root.dialCaption
              accentColor: root.accent
              urgentColor: root.urgent
              textColor: root.foreground
            }
          }

          // ---- controls ----------------------------------------------------
          Item {
            width: parent.width
            height: Style.space(104)

            // Setup: presets + custom entry.
            Column {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              visible: root.timerState === "idle"
              spacing: Style.space(8)

              RowLayout {
                width: parent.width
                spacing: Style.space(6)

                Repeater {
                  model: root.presets

                  TimerButton {
                    required property int index
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: Style.space(36)
                    text: modelData + "m"
                    active: root.customSeconds === 0 && root.selectedPreset === index
                    onClicked: root.startPreset(index)
                  }
                }
              }

              RowLayout {
                width: parent.width
                spacing: Style.space(8)

                TextField {
                  id: customField
                  Layout.fillWidth: true
                  Layout.preferredHeight: Style.space(36)
                  placeholderText: "Custom: minutes (25) or m:ss (1:30)"
                  maximumLength: 12
                  horizontalAlignment: TextInput.AlignHCenter
                  foreground: root.foreground
                  accent: root.customInvalid ? root.urgent : root.accent
                  font.pixelSize: Style.font.bodySmall
                  validator: RegularExpressionValidator { regularExpression: /^[0-9a-zA-Z.:\s]*$/ }
                  onTextEdited: {
                    root.customText = text
                    root.customInvalid = false
                  }
                  onAccepted: root.startCustom()
                }

                TimerButton {
                  Layout.alignment: Qt.AlignVCenter
                  Layout.preferredWidth: Math.max(Style.space(82), implicitWidth)
                  Layout.preferredHeight: Style.space(36)
                  text: "Start"
                  primary: true
                  enabled: root.customSeconds > 0
                  onClicked: root.startCustom()
                }
              }

              Text {
                width: parent.width
                textFormat: Text.PlainText
                visible: root.customInvalid
                text: "Use minutes (25), m:ss (1:30) or 90s"
                color: root.urgent
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                horizontalAlignment: Text.AlignHCenter
              }
            }

            // Running / paused controls.
            RowLayout {
              anchors.horizontalCenter: parent.horizontalCenter
              anchors.verticalCenter: parent.verticalCenter
              visible: root.timerState === "running" || root.timerState === "paused"
              spacing: Style.space(10)

              TimerButton {
                Layout.preferredWidth: Math.max(Style.space(112), implicitWidth)
                Layout.preferredHeight: Style.space(38)
                text: root.paused ? "Resume" : "Pause"
                primary: true
                onClicked: root.togglePause()
              }
              TimerButton {
                Layout.preferredHeight: Style.space(38)
                text: "+1 min"
                onClicked: root.addMinute()
              }
              TimerButton {
                Layout.preferredHeight: Style.space(38)
                text: "Cancel"
                onClicked: root.cancelTimer()
              }
            }

            // Expired controls.
            RowLayout {
              anchors.horizontalCenter: parent.horizontalCenter
              anchors.verticalCenter: parent.verticalCenter
              visible: root.timerState === "finished"
              spacing: Style.space(10)

              TimerButton {
                Layout.preferredWidth: Math.max(Style.space(112), implicitWidth)
                Layout.preferredHeight: Style.space(38)
                text: "Again"
                primary: true
                onClicked: root.restartTimer()
              }
              TimerButton {
                Layout.preferredHeight: Style.space(38)
                text: "Dismiss"
                onClicked: {
                  root.resetIdle()
                  root.requestClose()
                }
              }
            }
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: root.hintLine
            color: Util.alpha(root.foreground, 0.42)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
          }
        }
      }
    }
  }
}
