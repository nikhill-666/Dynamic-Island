import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons

// Inline reminders panel for the dynamic island pill: lists pending Omarchy
// desktop reminders with live countdowns, cancels individual/all reminders,
// and sets new ones without opening the stock overlay or keybind.
Item {
  id: root

  property bool active: false
  property string fontFamily: Style.font.family
  property var reminders: []
  property double nowMs: Date.now()

  signal refreshRequested()
  signal keyboardRequested(bool needed)

  readonly property string home: Quickshell.env("HOME")
  readonly property string helperScript: home + "/.config/omarchy/plugins/nik.dynamic-island/reminder-ctl.sh"
  readonly property color fg: Commons.Color.popups.text
  readonly property color muted: Util.alpha(Commons.Color.popups.text, 0.52)
  readonly property color faint: Util.alpha(Commons.Color.popups.text, 0.32)
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: Commons.Color.urgent
  readonly property var presetMinutes: [5, 10, 15, 30, 60, 120]
  readonly property int reminderCount: reminders ? reminders.length : 0

  property string minutesText: ""
  property string messageText: ""
  property string errorText: ""

  implicitWidth: 688
  implicitHeight: mainColumn.implicitHeight

  function remainingSeconds(item) {
    var at = Number(item && item.at ? item.at : 0)
    if (!(at > 0)) return 0
    return Math.max(0, Math.round(at - root.nowMs / 1000))
  }

  function formatRemaining(seconds) {
    var s = Math.max(0, Math.floor(Number(seconds || 0)))
    var h = Math.floor(s / 3600)
    var m = Math.floor((s % 3600) / 60)
    var sec = s % 60
    if (h > 0) return h + "h " + (m < 10 ? "0" : "") + m + "m"
    if (m > 0) return m + "m " + (sec < 10 ? "0" : "") + sec + "s"
    return sec + "s"
  }

  function labelFor(item) {
    var label = String(item && item.label ? item.label : "").trim()
    return label !== "" ? label : "Reminder"
  }

  function minutesFor(item) {
    var mins = Number(item && item.minutes ? item.minutes : 0)
    return isFinite(mins) && mins > 0 ? Math.round(mins) : 0
  }

  function atTimeFor(item) {
    return String(item && item.atTime ? item.atTime : "").trim()
  }

  function waitText(item) {
    var seconds = remainingSeconds(item)
    return seconds <= 0 ? "DUE" : formatRemaining(seconds)
  }

  function resetFields() {
    root.minutesText = ""
    root.messageText = ""
    root.errorText = ""
    if (minutesInput) minutesInput.text = ""
    if (messageInput) messageInput.text = ""
  }

  function refreshSoon() {
    refreshTimer.restart()
  }

  function focusComposer() {
    if (!root.active) return
    Qt.callLater(function() {
      if (root.active && minutesInput) minutesInput.forceActiveFocus()
    })
  }

  function choosePreset(minutes) {
    var text = String(minutes)
    root.minutesText = text
    root.errorText = ""
    if (minutesInput) minutesInput.text = text
    Qt.callLater(function() {
      if (root.active && messageInput) messageInput.forceActiveFocus()
    })
  }

  function setReminder() {
    var raw = String(root.minutesText || "").replace(/\s+/g, "")
    if (!/^[0-9]+$/.test(raw)) {
      root.errorText = "Enter the delay in minutes (for example 15)."
      return
    }
    var minutes = Number(raw)
    if (!isFinite(minutes) || minutes < 1 || minutes > 525600) {
      root.errorText = "Enter a whole number of minutes from 1 to 525600."
      return
    }
    var message = String(root.messageText || "").trim()
    var args = [root.helperScript, "add", String(Math.round(minutes))]
    if (message !== "") args.push(message)
    root.resetFields()
    Quickshell.execDetached(args)
    root.refreshSoon()
    root.focusComposer()
  }

  function clearAll() {
    if (root.reminderCount <= 0) return
    root.errorText = ""
    Quickshell.execDetached([root.helperScript, "clear"])
    root.refreshSoon()
  }

  function cancelReminder(unit) {
    if (String(unit || "") === "") return
    root.errorText = ""
    Quickshell.execDetached([root.helperScript, "cancel", String(unit)])
    root.refreshSoon()
  }

  onActiveChanged: {
    root.keyboardRequested(root.active)
    if (root.active) {
      root.errorText = ""
      root.refreshSoon()
      root.focusComposer()
    } else {
      root.resetFields()
    }
  }

  Component.onCompleted: {
    if (root.active) {
      root.keyboardRequested(true)
      root.refreshSoon()
      root.focusComposer()
    }
  }

  Timer {
    id: refreshTimer
    interval: 240
    repeat: false
    onTriggered: root.refreshRequested()
  }

  Column {
    id: mainColumn
    width: parent.width
    spacing: 10

    // Summary + clear all.
    Item {
      width: parent.width
      height: 30

      Row {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: 7

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: "󰢌"
          color: root.reminderCount > 0 ? root.accent : root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.title
        }

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.reminderCount === 0
            ? "NO REMINDERS SET"
            : (root.reminderCount === 1 ? "1 ACTIVE REMINDER" : root.reminderCount + " ACTIVE REMINDERS")
          color: root.reminderCount > 0 ? root.accent : root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 1.0
        }
      }

      Rectangle {
        visible: root.reminderCount > 0
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: visible ? clearRow.implicitWidth + 22 : 0
        height: 30
        radius: 9
        color: clearArea.containsMouse ? Util.alpha(root.urgent, 0.22) : Util.alpha(root.fg, 0.06)
        border.width: 1
        border.color: Util.alpha(root.fg, 0.12)

        Row {
          id: clearRow
          anchors.centerIn: parent
          spacing: 5

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "󰆴"
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "CLEAR ALL"
            color: root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 0.9
          }
        }

        MouseArea {
          id: clearArea
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.clearAll()
        }

        Behavior on color { ColorAnimation { duration: Style.duration(120) } }
      }
    }

    // Pending reminders (scrollable if the list gets long).
    Item {
      visible: root.reminderCount > 0
      width: parent.width
      implicitHeight: Math.min(reminderColumn.implicitHeight, 252)
      height: implicitHeight

      Flickable {
        id: reminderFlick
        anchors.fill: parent
        anchors.rightMargin: 8
        contentWidth: width
        contentHeight: reminderColumn.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
          id: reminderColumn
          width: reminderFlick.width
          spacing: 6

          Repeater {
            model: root.reminders
            delegate: Rectangle {
              id: reminderRow
              required property var modelData
              width: reminderColumn.width
              height: 54
              radius: 10
              color: Util.alpha(root.fg, 0.045)
              border.width: 1
              border.color: Util.alpha(root.fg, 0.06)

              Item {
                x: 12
                anchors.verticalCenter: parent.verticalCenter
                width: 30
                height: 30

                Rectangle {
                  anchors.fill: parent
                  radius: 8
                  color: Util.alpha(root.accent, 0.16)
                }

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: "󰢌"
                  color: root.accent
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.iconLarge
                }
              }

              Column {
                anchors.left: parent.left
                anchors.leftMargin: 54
                anchors.right: waitLabel.left
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  text: root.labelFor(reminderRow.modelData)
                  color: root.fg
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.subtitle
                  font.bold: true
                  elide: Text.ElideRight
                }

                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  text: {
                    var parts = []
                    var mins = root.minutesFor(reminderRow.modelData)
                    var at = root.atTimeFor(reminderRow.modelData)
                    if (mins > 0) parts.push("SET FOR " + mins + " MIN")
                    if (at !== "") parts.push("AT " + at)
                    return parts.join("  ·  ")
                  }
                  color: root.muted
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.letterSpacing: 0.7
                  elide: Text.ElideRight
                }
              }

              Text {
                id: waitLabel
                anchors.right: cancelButton.left
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: root.waitText(reminderRow.modelData)
                color: root.remainingSeconds(reminderRow.modelData) <= 0 ? root.urgent : root.accent
                font.family: root.fontFamily
                font.pixelSize: Style.font.title
                font.bold: true
              }

              Rectangle {
                id: cancelButton
                anchors.right: parent.right
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                width: 26
                height: 26
                radius: 8
                color: cancelArea.containsMouse ? Util.alpha(root.urgent, 0.22) : Util.alpha(root.fg, 0.05)
                border.width: 1
                border.color: cancelArea.containsMouse ? Util.alpha(root.urgent, 0.5) : Util.alpha(root.fg, 0.08)

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: "✕"
                  color: cancelArea.containsMouse ? root.urgent : root.muted
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }

                MouseArea {
                  id: cancelArea
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.cancelReminder(reminderRow.modelData.unit)
                }

                Behavior on color { ColorAnimation { duration: Style.duration(120) } }
              }
            }
          }
        }
      }

      Rectangle {
        visible: reminderFlick.contentHeight > reminderFlick.height && reminderFlick.height > 0
        anchors.right: parent.right
        width: 2
        radius: 1
        height: Math.max(12, reminderFlick.height * reminderFlick.height / Math.max(1, reminderFlick.contentHeight))
        y: reminderFlick.visibleArea.yPosition * reminderFlick.height
        color: Util.alpha(root.fg, 0.22)
      }

      WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: function(event) {
          var maxY = Math.max(0, reminderFlick.contentHeight - reminderFlick.height)
          reminderFlick.contentY = Math.max(0, Math.min(maxY, reminderFlick.contentY - event.angleDelta.y / 2))
        }
      }
    }

    // Empty state.
    Rectangle {
      visible: root.reminderCount === 0
      width: parent.width
      height: 44
      radius: 10
      color: Util.alpha(root.fg, 0.03)
      border.width: 1
      border.color: Util.alpha(root.fg, 0.06)

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: "No reminders set. Add one below."
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }
    }

    Rectangle {
      width: parent.width
      height: 1
      color: Util.alpha(root.fg, 0.10)
    }

    // New reminder composer.
    Column {
      width: parent.width
      spacing: 8

      Row {
        width: parent.width
        spacing: 6

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: "NEW REMINDER"
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 1.1
        }

        Repeater {
          model: root.presetMinutes
          delegate: Rectangle {
            id: presetButton
            required property int modelData
            readonly property bool selected: String(root.minutesText).trim() === String(modelData)
            anchors.verticalCenter: parent.verticalCenter
            width: presetLabel.implicitWidth + 16
            height: 24
            radius: 8
            color: selected
              ? Util.alpha(root.accent, 0.20)
              : (presetArea.containsMouse ? Util.alpha(root.fg, 0.12) : Util.alpha(root.fg, 0.05))
            border.width: 1
            border.color: selected ? Util.alpha(root.accent, 0.55) : Util.alpha(root.fg, 0.10)

            Text {
              id: presetLabel
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: presetButton.modelData >= 60
                ? (presetButton.modelData / 60) + "H"
                : presetButton.modelData + "M"
              color: presetButton.selected ? root.accent : root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: presetButton.selected
            }

            MouseArea {
              id: presetArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.choosePreset(presetButton.modelData)
            }

            Behavior on color { ColorAnimation { duration: Style.duration(120) } }
          }
        }
      }

      Row {
        width: parent.width
        spacing: 8

        Rectangle {
          id: minutesBox
          width: 94
          height: 32
          radius: 9
          color: Util.alpha(root.fg, minutesInput.activeFocus ? 0.10 : 0.055)
          border.width: 1
          border.color: minutesInput.activeFocus ? root.accent : Util.alpha(root.fg, 0.12)

          TextInput {
            id: minutesInput
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            verticalAlignment: TextInput.AlignVCenter
            text: root.minutesText
            color: root.fg
            selectionColor: Util.alpha(root.accent, 0.4)
            selectedTextColor: root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            maximumLength: 6
            inputMethodHints: Qt.ImhDigitsOnly
            clip: true
            onTextEdited: {
              root.minutesText = text
              root.errorText = ""
            }
            onAccepted: messageInput.forceActiveFocus()
            Keys.onEscapePressed: {
              minutesInput.focus = false
              minutesInput.text = ""
              root.minutesText = ""
              root.errorText = ""
            }
          }

          Text {
            anchors.left: minutesInput.left
            anchors.leftMargin: 1
            anchors.verticalCenter: parent.verticalCenter
            visible: root.minutesText === ""
            textFormat: Text.PlainText
            text: "MINUTES"
            color: root.faint
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 0.6
          }

          Behavior on color { ColorAnimation { duration: Style.duration(120) } }
        }

        Rectangle {
          id: messageBox
          width: parent.width - minutesBox.width - setButton.width - parent.spacing * 2
          height: 32
          radius: 9
          color: Util.alpha(root.fg, messageInput.activeFocus ? 0.10 : 0.055)
          border.width: 1
          border.color: messageInput.activeFocus ? root.accent : Util.alpha(root.fg, 0.12)

          TextInput {
            id: messageInput
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            verticalAlignment: TextInput.AlignVCenter
            text: root.messageText
            color: root.fg
            selectionColor: Util.alpha(root.accent, 0.4)
            selectedTextColor: root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            clip: true
            onTextEdited: {
              root.messageText = text
              root.errorText = ""
            }
            onAccepted: root.setReminder()
            Keys.onEscapePressed: {
              messageInput.focus = false
            }
          }

          Text {
            anchors.left: messageInput.left
            anchors.leftMargin: 1
            anchors.verticalCenter: parent.verticalCenter
            visible: root.messageText === ""
            textFormat: Text.PlainText
            text: "MESSAGE (OPTIONAL)"
            color: root.faint
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 0.6
          }

          Behavior on color { ColorAnimation { duration: Style.duration(120) } }
        }

        Rectangle {
          id: setButton
          width: setRow.implicitWidth + 22
          height: 32
          radius: 9
          color: setArea.containsMouse
            ? Util.alpha(root.accent, 0.28)
            : Util.alpha(root.accent, 0.16)
          border.width: 1
          border.color: Util.alpha(root.accent, setArea.containsMouse ? 0.8 : 0.55)

          Row {
            id: setRow
            anchors.centerIn: parent
            spacing: 5

            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "󰢌"
              color: root.accent
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "SET REMINDER"
              color: root.accent
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              font.letterSpacing: 0.8
            }
          }

          MouseArea {
            id: setArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.setReminder()
          }

          Behavior on color { ColorAnimation { duration: Style.duration(120) } }
        }
      }

      Text {
        visible: root.errorText !== ""
        width: parent.width
        textFormat: Text.PlainText
        text: root.errorText
        color: root.urgent
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }
    }
  }
}
