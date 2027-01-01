import QtQuick
import qs.Commons
import qs.Commons as Commons
import "TimerModel.js" as TimerModel

// Inline timer panel for the Dynamic Island pill. The timer engine/state lives
// in the keep-loaded `nik.timer` overlay plugin; this view drives it through
// in-process IPC (`nik.timer` snapshot/actions) and polls a fresh snapshot
// while open, so timers started here or from SUPER+ALT+T stay in sync and keep
// running (and alert) when the panel is closed.
Item {
  id: root

  property bool active: false
  property string fontFamily: Style.font.family
  property var snap: ({
    state: "idle",
    running: false,
    paused: false,
    finished: false,
    durationMs: 0,
    remainingNow: 0,
    endAt: 0,
    finishedAt: 0,
    nowMs: 0,
    alertStartMs: 0,
    label: "",
    presets: [5, 9, 15, 30, 60],
    selectedPreset: 0,
    progress: 1,
    displayTime: "05:00",
    dialCaption: "READY",
    statusLine: "Preset · 5 min",
    endTimeText: ""
  })
  property string customText: ""
  property bool customInvalid: false
  property bool available: true

  signal closeRequested()
  signal keyboardRequested(bool needed)

  readonly property color fg: Commons.Color.popups.text
  readonly property color muted: Util.alpha(Commons.Color.popups.text, 0.52)
  readonly property color faint: Util.alpha(Commons.Color.popups.text, 0.32)
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: Commons.Color.urgent

  readonly property string timerState: String(root.snap && root.snap.state ? root.snap.state : "idle")
  readonly property bool idle: timerState === "idle"
  readonly property bool running: timerState === "running"
  readonly property bool paused: timerState === "paused"
  readonly property bool finished: timerState === "finished"

  readonly property var presets: {
    var list = root.snap && Array.isArray(root.snap.presets) ? root.snap.presets : []
    return list.length > 0 ? list : [5, 9, 15, 30, 60]
  }
  readonly property int selectedPreset: {
    var v = Number(root.snap && root.snap.selectedPreset !== undefined
      ? root.snap.selectedPreset : 0)
    if (!isFinite(v)) v = 0
    return Math.max(0, Math.min(root.presets.length - 1, Math.round(v)))
  }
  readonly property int presetMinutes: {
    var v = Number(root.presets[root.selectedPreset])
    return isFinite(v) && v > 0 ? v : 5
  }
  readonly property int localCustomSeconds: TimerModel.parseInput(root.customText)
  readonly property double localPreviewMs: root.localCustomSeconds > 0
    ? root.localCustomSeconds * 1000
    : root.presetMinutes * 60000

  readonly property string displayTime: {
    if (root.finished) return "00:00"
    if (root.idle) return TimerModel.formatTime(root.localPreviewMs)
    return String(root.snap.displayTime || "00:00")
  }
  readonly property string dialCaption: root.finished ? "TIME'S UP"
    : (root.paused ? "PAUSED" : (root.running ? "REMAINING" : "READY"))
  readonly property string statusLine: {
    if (root.running) return "Running \u00b7 ends " + String(root.snap.endTimeText || "")
    if (root.paused) return "Paused \u00b7 " + TimerModel.formatTime(Number(root.snap.remainingNow || 0)) + " left"
    if (root.finished) return String(root.snap.label || "Timer") + " timer finished"
    if (root.localCustomSeconds > 0)
      return "Custom \u00b7 " + TimerModel.describeSeconds(root.localCustomSeconds)
    return "Preset \u00b7 " + TimerModel.describeSeconds(root.presetMinutes * 60)
  }
  readonly property string hintLine: {
    if (root.finished) return "DISMISS OR RUN IT AGAIN"
    if (root.running || root.paused) return "TIMER KEEPS RUNNING WHEN THIS PANEL IS CLOSED"
    return "CHOOSE A PRESET OR ENTER A CUSTOM DURATION"
  }
  readonly property real progress: {
    if (root.finished) return 0
    if (root.idle) return 1
    var dur = Number(root.snap.durationMs || 0)
    if (!(dur > 0)) return 0
    return Math.max(0, Math.min(1, Number(root.snap.remainingNow || 0) / dur))
  }
  readonly property double burstClock: {
    if (!root.finished || Style.reduceMotion) return 0
    return Math.max(0, Number(root.snap.nowMs || Date.now()) - Number(root.snap.alertStartMs || 0))
  }

  implicitWidth: 688
  implicitHeight: mainRow.implicitHeight

  function applySnapshot(data) {
    if (!data || typeof data !== "object") return
    var previousState = root.timerState
    root.snap = data
    if (String(data.state || "idle") !== "idle") {
      root.customInvalid = false
    } else if (previousState !== "idle") {
      root.customText = ""
      root.customInvalid = false
      if (customInput) customInput.text = ""
    }
  }

  function syncFromTimer() {
    var result = IpcRegistry.call("nik.timer", "snapshot", [])
    if (!result || !result.ran) {
      root.available = false
      return
    }
    root.available = true
    var data = null
    try { data = JSON.parse(String(result.output || "")) } catch (e) { data = null }
    if (data) root.applySnapshot(data)
  }

  function callTimer(method, args) {
    var result = IpcRegistry.call("nik.timer", String(method), args || [])
    if (!result || !result.ran) {
      root.available = false
      return false
    }
    root.available = true
    var data = null
    try { data = JSON.parse(String(result.output || "")) } catch (e) { data = null }
    if (data) root.applySnapshot(data)
    return !!data
  }

  function startPreset(index) {
    root.callTimer("startPreset", [String(index)])
  }

  function startCustom() {
    var raw = String(root.customText || "").trim()
    if (!(TimerModel.parseInput(raw) > 0)) {
      root.customInvalid = true
      if (customInput) customInput.forceActiveFocus()
      return
    }
    root.customInvalid = false
    if (root.callTimer("startCustom", [raw])) {
      root.customText = ""
      if (customInput) customInput.text = ""
    }
  }

  function togglePause() { root.callTimer("togglePause", []) }
  function addMinute() { root.callTimer("addMinute", []) }
  function cancelTimer() {
    if (root.callTimer("cancel", [])) {
      root.customText = ""
      root.customInvalid = false
      if (customInput) customInput.text = ""
    }
  }
  function restartTimer() { root.callTimer("restart", []) }
  function dismissTimer() {
    root.callTimer("dismiss", [])
    root.customText = ""
    root.customInvalid = false
    if (customInput) customInput.text = ""
    root.closeRequested()
  }

  function resetDraft() {
    root.customText = ""
    root.customInvalid = false
    if (customInput) customInput.text = ""
  }

  onActiveChanged: {
    root.keyboardRequested(root.active)
    if (root.active) {
      root.customInvalid = false
      root.syncFromTimer()
      pollTimer.restart()
    } else {
      root.resetDraft()
    }
  }

  Component.onCompleted: {
    if (root.active) {
      root.keyboardRequested(true)
      root.syncFromTimer()
      pollTimer.restart()
    }
  }

  Timer {
    id: pollTimer
    interval: 33
    repeat: true
    running: root.active
    triggeredOnStart: true
    onTriggered: root.syncFromTimer()
  }

  component ActionButton: Rectangle {
    id: btn

    property string text: ""
    property bool primary: false
    property bool selected: false
    signal clicked()

    implicitWidth: label.implicitWidth + 26
    implicitHeight: 34
    radius: 9
    opacity: enabled ? 1 : 0.42
    scale: area.pressed ? 0.97 : 1

    readonly property color tone: btn.primary ? root.accent : root.fg

    color: !btn.enabled ? Util.alpha(btn.tone, 0.05)
      : (btn.primary
        ? Util.alpha(btn.tone, area.containsMouse || btn.selected ? 0.22 : 0.14)
        : Util.alpha(btn.tone, area.containsMouse || btn.selected ? 0.12 : 0.05))
    border.width: 1
    border.color: !btn.enabled ? Util.alpha(btn.tone, 0.14)
      : (btn.selected ? Util.alpha(btn.tone, 0.85)
        : (area.containsMouse ? Util.alpha(btn.tone, 0.55)
          : (btn.primary ? Util.alpha(btn.tone, 0.5) : Util.alpha(btn.tone, 0.2))))

    Behavior on scale {
      NumberAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic }
    }
    Behavior on color { ColorAnimation { duration: Style.duration(120) } }

    Text {
      id: label
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: btn.text
      color: btn.tone
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: btn.primary || btn.selected
      font.letterSpacing: 0.7
    }

    MouseArea {
      id: area
      anchors.fill: parent
      hoverEnabled: true
      enabled: btn.enabled
      cursorShape: Qt.PointingHandCursor
      onClicked: btn.clicked()
    }
  }

  Row {
    id: mainRow
    width: parent.width
    spacing: 22

    // Oven glow + spiral fuse dial (same component as the nik.timer overlay).
    Item {
      width: 218
      height: 218

      BurnDial {
        anchors.fill: parent
        progress: root.progress
        running: root.running || root.finished
        paused: root.paused
        finished: root.finished
        clock: Number(root.snap.nowMs || Date.now())
        burstClock: root.burstClock
        timeText: root.displayTime
        captionText: root.dialCaption
        accentColor: root.accent
        urgentColor: root.urgent
        textColor: root.fg
      }
    }

    // Status, controls and hint.
    Column {
      width: parent.width - 218 - parent.spacing
      anchors.verticalCenter: parent.verticalCenter
      spacing: 10

      Row {
        width: parent.width
        spacing: 8

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: "\u{F13AB}"
          color: root.finished ? root.urgent : root.accent
          font.family: root.fontFamily
          font.pixelSize: Style.font.display
        }

        Text {
          anchors.verticalCenter: parent.verticalCenter
          width: Math.max(1, parent.width - parent.spacing - Style.font.display - 2)
          textFormat: Text.PlainText
          text: root.available ? root.statusLine : "TIMER PLUGIN UNAVAILABLE"
          color: root.finished ? root.urgent
            : (root.available ? root.fg : root.urgent)
          font.family: root.fontFamily
          font.pixelSize: Style.font.subtitle
          font.bold: root.running || root.paused || root.finished
          elide: Text.ElideRight
        }
      }

      Item {
        width: parent.width
        height: 104
        enabled: root.available

        // Idle: presets + custom duration.
        Column {
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          visible: root.idle
          spacing: 8

          Row {
            width: parent.width
            spacing: 6

            Repeater {
              model: root.presets

              delegate: ActionButton {
                id: presetButton
                required property int index
                required property var modelData
                width: (parent.width - parent.spacing * (root.presets.length - 1))
                  / root.presets.length
                text: String(presetButton.modelData) + "m"
                selected: root.localCustomSeconds === 0
                  && root.selectedPreset === presetButton.index
                onClicked: root.startPreset(presetButton.index)
              }
            }
          }

          Row {
            width: parent.width
            spacing: 8

            Rectangle {
              id: customBox
              width: parent.width - startButton.width - parent.spacing
              height: 34
              radius: 9
              color: Util.alpha(root.fg, customInput.activeFocus ? 0.10 : 0.055)
              border.width: 1
              border.color: customInput.activeFocus
                ? (root.customInvalid ? root.urgent : root.accent)
                : Util.alpha(root.fg, 0.12)

              TextInput {
                id: customInput
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                verticalAlignment: TextInput.AlignVCenter
                text: root.customText
                color: root.fg
                selectionColor: Util.alpha(root.accent, 0.4)
                selectedTextColor: root.fg
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                maximumLength: 12
                clip: true
                onTextEdited: {
                  var clean = text.replace(/[^0-9a-zA-Z.:\s]/g, "")
                  if (clean !== text) {
                    text = clean
                    cursorPosition = text.length
                  }
                  root.customText = clean
                  root.customInvalid = false
                }
                onAccepted: root.startCustom()
                Keys.onEscapePressed: customInput.focus = false
              }

              Text {
                anchors.left: customInput.left
                anchors.leftMargin: 1
                anchors.verticalCenter: parent.verticalCenter
                visible: root.customText === ""
                textFormat: Text.PlainText
                text: "25 MIN  ·  1:30  ·  90S"
                color: root.faint
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.letterSpacing: 0.5
              }

              Behavior on color { ColorAnimation { duration: Style.duration(120) } }
            }

            ActionButton {
              id: startButton
              width: 88
              text: "START"
              primary: true
              enabled: root.localCustomSeconds > 0
              onClicked: root.startCustom()
            }
          }

          Text {
            width: parent.width
            visible: root.customInvalid
            textFormat: Text.PlainText
            text: "USE MINUTES (25), M:SS (1:30) OR 90S"
            color: root.urgent
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }
        }

        // Running / paused controls.
        Row {
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.verticalCenter: parent.verticalCenter
          visible: root.running || root.paused
          spacing: 10

          ActionButton {
            width: 112
            text: root.paused ? "RESUME" : "PAUSE"
            primary: true
            onClicked: root.togglePause()
          }
          ActionButton {
            text: "+1 MIN"
            onClicked: root.addMinute()
          }
          ActionButton {
            text: "CANCEL"
            onClicked: root.cancelTimer()
          }
        }

        // Expired alert controls.
        Row {
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.verticalCenter: parent.verticalCenter
          visible: root.finished
          spacing: 10

          ActionButton {
            width: 112
            text: "AGAIN"
            primary: true
            onClicked: root.restartTimer()
          }
          ActionButton {
            text: "DISMISS"
            onClicked: root.dismissTimer()
          }
        }
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: root.hintLine
        color: root.faint
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 0.8
        elide: Text.ElideRight
      }
    }
  }
}
