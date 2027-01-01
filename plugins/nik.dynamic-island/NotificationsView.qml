import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons

// Inline notifications panel for the pill: Do Not Disturb, active count and
// dismiss-all, and the recent notification history read from the notification
// service over its in-process IPC surface.
Item {
  id: root

  property bool active: false
  property string fontFamily: Style.font.family
  property var liveRows: []
  property bool dnd: false
  property int historyRevision: 0

  property var historyRows: []
  property double nowMs: Date.now()

  readonly property color fg: Commons.Color.popups.text
  readonly property color muted: Util.alpha(Commons.Color.popups.text, 0.52)
  readonly property color faint: Util.alpha(Commons.Color.popups.text, 0.32)
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: Commons.Color.urgent

  implicitWidth: 688
  implicitHeight: mainColumn.implicitHeight

  function refreshHistory() {
    var result = IpcRegistry.call("notifications", "pillHistory", [])
    if (result && result.ran && result.output) {
      try {
        var parsed = JSON.parse(String(result.output))
        root.historyRows = Array.isArray(parsed) ? parsed : []
      } catch (e) {
        root.historyRows = []
      }
    } else {
      root.historyRows = []
    }
  }

  function toggleDnd() {
    IpcRegistry.call("notifications", "toggleDnd", [])
  }

  function dismissAll() {
    IpcRegistry.call("notifications", "dismissAll", [])
  }

  function clearAllHistory() {
    IpcRegistry.call("notifications", "clearHistory", [])
  }

  function summaryText(entry) {
    if (!entry) return ""
    return entry.redacted ? Commons.I18n.t("notifications.redactedSummary", "Verification notification")
                          : String(entry.summary || "")
  }

  function bodyText(entry) {
    if (!entry) return ""
    return entry.redacted ? Commons.I18n.t("notifications.redactedBody", "[redacted]")
                          : String(entry.body || "")
  }

  function appText(entry) {
    if (!entry) return ""
    var app = String(entry.app || entry.source || "").trim()
    if (app === "" || app === "notify-send") return "Notification"
    if (app === "omarchy-action") return "Omarchy"
    return app
  }

  function reasonText(reason) {
    var value = String(reason || "").toLowerCase()
    if (value === "expired") return "expired"
    if (value === "dismissed") return "dismissed"
    if (value === "activated") return "activated"
    if (value === "closed") return "closed"
    if (value === "silenced") return "silenced"
    return value
  }

  function formatWhen(seconds) {
    var t = Number(seconds || 0)
    if (!(t > 0)) return ""
    var date = new Date(t * 1000)
    var now = new Date(root.nowMs)
    if (date.toDateString() === now.toDateString())
      return Qt.formatDateTime(date, "HH:mm")
    return Qt.formatDateTime(date, "d MMM HH:mm")
  }

  onActiveChanged: {
    if (active) {
      root.nowMs = Date.now()
      root.refreshHistory()
    }
  }
  onHistoryRevisionChanged: if (active) root.refreshHistory()
  Component.onCompleted: if (active) root.refreshHistory()

  Timer {
    interval: 60000
    repeat: true
    running: root.active
    onTriggered: root.nowMs = Date.now()
  }

  Column {
    id: mainColumn
    width: parent.width
    spacing: 12

    // Top row: DND toggle, active notifications, dismiss-all / history count.
    Item {
      width: parent.width
      height: 34

      Rectangle {
        id: dndButton
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: 196
        height: 32
        radius: 10
        color: dndArea.containsMouse
          ? Util.alpha(root.fg, 0.12)
          : (root.dnd ? Util.alpha(root.accent, 0.18) : Util.alpha(root.fg, 0.05))
        border.width: 1
        border.color: root.dnd ? Util.alpha(root.accent, 0.55) : Util.alpha(root.fg, 0.12)

        Row {
          anchors.centerIn: parent
          spacing: 7
          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.dnd ? "󰂛" : "󰂚"
            color: root.dnd ? root.accent : root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.title
          }
          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "DO NOT DISTURB"
            color: root.dnd ? root.accent : root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 1.0
          }
          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.dnd ? "ON" : "OFF"
            color: root.dnd ? root.accent : root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
          }
        }

        MouseArea {
          id: dndArea
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.toggleDnd()
        }
        Behavior on color { ColorAnimation { duration: Style.duration(120) } }
      }

      Row {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 10

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.liveRows.length > 0
            ? root.liveRows.length + " ACTIVE"
            : root.historyRows.length + " IN HISTORY"
          color: root.liveRows.length > 0 ? root.accent : root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 0.9
        }

        Rectangle {
          visible: root.liveRows.length > 0
          width: visible ? dismissAllRow.implicitWidth + 22 : 0
          height: 30
          radius: 9
          color: dismissAllArea.containsMouse
            ? Util.alpha(root.urgent, 0.22) : Util.alpha(root.fg, 0.06)
          border.width: 1
          border.color: Util.alpha(root.fg, 0.12)

          Row {
            id: dismissAllRow
            anchors.centerIn: parent
            spacing: 5
            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "✕"
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "DISMISS ALL"
              color: root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 0.9
            }
          }

          MouseArea {
            id: dismissAllArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.dismissAll()
          }
          Behavior on color { ColorAnimation { duration: Style.duration(120) } }
        }

        Rectangle {
          visible: root.historyRows.length > 0
          width: visible ? clearAllRow.implicitWidth + 22 : 0
          height: 30
          radius: 9
          color: clearAllArea.containsMouse
            ? Util.alpha(root.urgent, 0.22) : Util.alpha(root.fg, 0.06)
          border.width: 1
          border.color: Util.alpha(root.fg, 0.12)

          Row {
            id: clearAllRow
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
            id: clearAllArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.clearAllHistory()
          }
          Behavior on color { ColorAnimation { duration: Style.duration(120) } }
        }
      }
    }

    // History list.
    Text {
      textFormat: Text.PlainText
      text: "HISTORY"
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.letterSpacing: 1.1
    }

    Item {
      visible: root.historyRows.length > 0
      width: parent.width
      implicitHeight: Math.min(historyColumn.implicitHeight, 344)
      height: implicitHeight

      Flickable {
        id: historyFlick
        anchors.fill: parent
        anchors.rightMargin: 8
        contentWidth: width
        contentHeight: historyColumn.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
          id: historyColumn
          width: historyFlick.width
          spacing: 6

          Repeater {
            model: root.historyRows
            delegate: Rectangle {
              id: historyRow
              required property var modelData
              width: historyColumn.width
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
                  color: historyRow.modelData.urgency === 2
                    ? Util.alpha(root.urgent, 0.18) : Util.alpha(root.accent, 0.14)
                  visible: String(historyRow.modelData.glyph || "") === ""
                  Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: root.appText(historyRow.modelData).substring(0, 1).toUpperCase()
                    color: root.fg
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    font.bold: true
                  }
                }

                Text {
                  anchors.centerIn: parent
                  visible: String(historyRow.modelData.glyph || "") !== ""
                  textFormat: Text.PlainText
                  text: String(historyRow.modelData.glyph || "")
                  color: historyRow.modelData.urgency === 2 ? root.urgent : root.accent
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.iconLarge
                }
              }

              Column {
                anchors.left: parent.left
                anchors.leftMargin: 54
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                Row {
                  width: parent.width
                  spacing: 8

                  Text {
                    width: Math.max(1, parent.width - whenText.implicitWidth - parent.spacing)
                    textFormat: Text.PlainText
                    text: root.summaryText(historyRow.modelData)
                    color: root.fg
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    font.bold: true
                    elide: Text.ElideRight
                  }

                  Text {
                    id: whenText
                    textFormat: Text.PlainText
                    text: root.formatWhen(historyRow.modelData.closed_ts || historyRow.modelData.ts)
                    color: root.faint
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }

                Text {
                  width: parent.width
                  visible: text !== ""
                  textFormat: Text.PlainText
                  text: root.bodyText(historyRow.modelData)
                  color: root.muted
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  elide: Text.ElideRight
                }

                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  text: root.appText(historyRow.modelData)
                    + (root.reasonText(historyRow.modelData.closed_reason) !== ""
                        ? "  ·  " + root.reasonText(historyRow.modelData.closed_reason) : "")
                  color: root.faint
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                }
              }
            }
          }
        }
      }

      Rectangle {
        visible: historyFlick.contentHeight > historyFlick.height && historyFlick.height > 0
        anchors.right: parent.right
        width: 2
        radius: 1
        height: Math.max(12, historyFlick.height * historyFlick.height / Math.max(1, historyFlick.contentHeight))
        y: historyFlick.visibleArea.yPosition * historyFlick.height
        color: Util.alpha(root.fg, 0.22)
      }

      WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: function(event) {
          var maxY = Math.max(0, historyFlick.contentHeight - historyFlick.height)
          historyFlick.contentY = Math.max(0, Math.min(maxY, historyFlick.contentY - event.angleDelta.y / 2))
        }
      }
    }

    Text {
      visible: root.historyRows.length === 0
      width: parent.width
      textFormat: Text.PlainText
      text: "No recent notifications."
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
    }
  }
}
