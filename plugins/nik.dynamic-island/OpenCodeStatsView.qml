import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import "OpenCodeModel.js" as OpenCodeModel

// OpenCode / free Big Pickle stats panel for the expanded pill.
// Adapted from the OpenCode Go stats panel for the free tier: no OpenCode Go
// subscription, API key or peak-pricing windows. All data comes from the local
// `opencode stats --json` command via opencode-ctl.py.
Item {
  id: root

  property bool active: false
  property string fontFamily: Style.font.family
  property bool showDividers: true

  property var info: ({})
  property var statusInfo: ({})
  property bool loaded: false
  property bool alertVisible: true
  property string pendingModel: ""
  property string lastError: ""

  signal alertDismissed()
  signal statusUpdated(var data)

  readonly property string home: Quickshell.env("HOME")
  readonly property string ctlScript: root.home
    + "/.config/omarchy/plugins/nik.dynamic-island/opencode-ctl.py"
  readonly property var st: OpenCodeModel.status(root.statusInfo)
  readonly property var week: root.info.week ? root.info.week : ({})
  readonly property var today: root.info.today ? root.info.today : ({})
  readonly property var freeModels: root.info.freeModels ? root.info.freeModels : []
  readonly property var activity: OpenCodeModel.activity(root.week)
  readonly property var models: OpenCodeModel.models(root.week)
  readonly property var issues: root.statusInfo.issues ? root.statusInfo.issues : []
  readonly property bool hasIssues: root.issues.length > 0
  readonly property bool hasError: root.lastError !== ""
  readonly property string configModel: root.info.configModel
    ? String(root.info.configModel) : ""

  readonly property color fg: Commons.Color.popups.text
  readonly property color muted: Util.alpha(Commons.Color.popups.text, 0.52)
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: Commons.Color.urgent
  readonly property color warning: Commons.Color.warning

  function stateColor(tone) {
    if (tone === "ok") return root.accent
    if (tone === "warn") return root.warning
    if (tone === "bad") return root.urgent
    return root.muted
  }

  function refresh() {
    if (!root.active) return
    if (!statsProc.running) statsProc.running = true
  }

  function recheck() {
    if (!ctlProc.running) runCtl(["check"])
  }

  function runCtl(args) {
    if (ctlProc.running) return
    ctlProc.command = ["python3", root.ctlScript] + args
    ctlProc.running = true
  }

  function applyFix() {
    runCtl(["fix"])
  }

  function dismissAlert() {
    root.alertVisible = false
    root.alertDismissed()
    if (!ctlProc.running) {
      ctlProc.command = ["python3", root.ctlScript, "ack"]
      ctlProc.running = true
    }
  }

  function setModel(target) {
    if (root.pendingModel !== "" || !target) return
    root.pendingModel = target
    root.lastError = ""
    runCtl(["set-model", target])
  }

  function launchOpenCode() {
    Quickshell.execDetached(["omarchy-launch-terminal", "--", "opencode"])
  }

  function statusBanner() {
    if (root.lastError !== "") return root.lastError
    if (!root.hasIssues) return ""
    var lines = []
    for (var i = 0; i < root.issues.length; i++) {
      lines.push(root.issues[i].title + " — " + root.issues[i].fix)
    }
    return lines.join("\n")
  }

  function updatedText() {
    var ms = Number(root.info.updatedAt || 0)
    if (ms <= 0) return "—"
    return "Updated " + OpenCodeModel.updatedClock(ms)
  }

  function deltaText() {
    var t = OpenCodeModel.totalTokens(root.today)
    return OpenCodeModel.fmtTokens(t) + " today"
  }

  onActiveChanged: {
    if (active) {
      root.refresh()
      refreshTimer.restart()
    } else {
      refreshTimer.stop()
    }
  }

  Component.onCompleted: {
    if (active) {
      root.refresh()
      refreshTimer.restart()
    }
  }

  Timer {
    id: refreshTimer
    interval: 45000
    repeat: true
    running: false
    onTriggered: root.refresh()
  }

  Process {
    id: statsProc
    command: ["python3", root.ctlScript, "stats"]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.info = OpenCodeModel.parse(text)
        root.loaded = true
      }
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var msg = String(text || "").trim().split("\n").pop()
        if (msg.length > 0) root.lastError = msg.slice(0, 240)
      }
    }
  }

  Process {
    id: ctlProc
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var data = OpenCodeModel.parse(text)
        if (data && Array.isArray(data.issues)) {
          root.statusInfo = data
          root.statusUpdated(data)
        }
      }
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var msg = String(text || "").trim().split("\n").pop()
        if (msg.length > 0) root.lastError = msg.slice(0, 240)
      }
    }
    onExited: function(code) {
      root.pendingModel = ""
      if (code !== 0 && root.lastError === "") root.lastError = "OpenCode helper failed"
      root.refresh()
    }
  }

  component InfoRow: Item {
    id: row
    property string label: ""
    property string value: ""
    property color valueColor: root.fg
    width: parent ? parent.width : 0
    height: 14

    Text {
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: row.label
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.letterSpacing: 0.4
    }
    Text {
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      width: Math.min(implicitWidth, parent.width - 118)
      horizontalAlignment: Text.AlignRight
      textFormat: Text.PlainText
      text: row.value
      color: row.valueColor
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      elide: Text.ElideLeft
    }
  }

  implicitWidth: 688
  implicitHeight: columnsRow.implicitHeight

  Row {
    id: columnsRow
    width: parent.width
    spacing: 16

    // Left: hero, free model / default model controls, today's numbers.
    Column {
      id: leftColumn
      width: 344
      spacing: 10

      Rectangle {
        width: parent.width
        height: heroInner.implicitHeight + 20
        radius: 12
        color: Util.alpha(root.fg, 0.035)
        border.width: 1
        border.color: Util.alpha(root.fg, 0.08)

        Column {
          id: heroInner
          x: 10
          y: 10
          width: parent.width - 20
          spacing: 6

          Item {
            width: parent.width
            height: 40

            Rectangle {
              id: ocIconBox
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              width: 40
              height: 40
              radius: 12
              color: Util.alpha(root.stateColor(root.st.tone), 0.16)
              border.width: 1
              border.color: Util.alpha(root.stateColor(root.st.tone), 0.40)
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "OC"
                color: root.stateColor(root.st.tone)
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.bold: true
                font.letterSpacing: 0.5
              }
            }

            Column {
              anchors.left: ocIconBox.right
              anchors.leftMargin: 10
              anchors.right: heroRight.left
              anchors.rightMargin: 10
              anchors.verticalCenter: parent.verticalCenter
              spacing: 2
              Text {
                textFormat: Text.PlainText
                text: "OPENCODE · BIG PICKLE"
                color: root.fg
                font.family: root.fontFamily
                font.pixelSize: Style.font.subtitle
                font.bold: true
                font.letterSpacing: 0.5
                elide: Text.ElideRight
                width: parent.width
              }
              Text {
                textFormat: Text.PlainText
                text: root.st.label + (root.info.version ? " · " + root.info.version : "")
                color: root.stateColor(root.st.tone)
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.letterSpacing: 0.9
              }
            }

            Column {
              id: heroRight
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: 2
              Text {
                anchors.right: parent.right
                textFormat: Text.PlainText
                text: root.deltaText()
                color: root.accent
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.bold: true
              }
              Text {
                anchors.right: parent.right
                textFormat: Text.PlainText
                text: root.updatedText()
                color: root.muted
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }
            }
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: "Free models run locally through OpenCode v2 — no account, API key or subscription required."
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
            lineHeight: 1.15
          }
        }
      }

      // Default model + free model quick switch + launch button
      Rectangle {
        width: parent.width
        height: modelInner.implicitHeight + 20
        radius: 12
        color: Util.alpha(root.fg, 0.035)
        border.width: 1
        border.color: Util.alpha(root.fg, 0.08)

        Column {
          id: modelInner
          x: 10
          y: 10
          width: parent.width - 20
          spacing: 7

          Item {
            width: parent.width
            height: 14
            Text {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "DEFAULT MODEL"
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 1.0
            }
            Text {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: root.pendingModel !== "" ? "switching…"
                : OpenCodeModel.configLabel(root.configModel)
              color: root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              elide: Text.ElideLeft
              width: Math.min(implicitWidth, parent.width - 130)
            }
          }

          Row {
            width: parent.width
            spacing: 6

            Repeater {
              id: modelButtons
              model: root.freeModels.slice(0, 3)
              delegate: Rectangle {
                id: modelButton
                required property string modelData
                readonly property bool selected: root.configModel === modelButton.modelData
                width: (parent.width - 12 - parent.spacing * 2) / 3
                height: 28
                radius: 9
                color: selected
                  ? Util.alpha(root.accent, 0.18)
                  : (modelArea.containsMouse ? Util.alpha(root.fg, 0.10) : Util.alpha(root.fg, 0.04))
                border.width: 1
                border.color: selected
                  ? Util.alpha(root.accent, 0.55)
                  : Util.alpha(root.fg, 0.10)
                Behavior on color { ColorAnimation { duration: Style.duration(120) } }

                Text {
                  anchors.centerIn: parent
                  width: parent.width - 8
                  horizontalAlignment: Text.AlignHCenter
                  textFormat: Text.PlainText
                  text: OpenCodeModel.modelLabel(modelButton.modelData)
                  color: modelButton.selected ? root.accent : root.fg
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: modelButton.selected
                  elide: Text.ElideRight
                }
                MouseArea {
                  id: modelArea
                  anchors.fill: parent
                  hoverEnabled: true
                  enabled: root.pendingModel === ""
                  cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                  onClicked: root.setModel(modelButton.modelData)
                }
              }
            }
          }

          Rectangle {
            width: parent.width
            height: 32
            radius: 9
            color: launchArea.containsMouse
              ? Util.alpha(root.accent, 0.24) : Util.alpha(root.accent, 0.14)
            border.width: 1
            border.color: Util.alpha(root.accent, 0.45)
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "LAUNCH OPENCODE  (BIG PICKLE · FREE)"
              color: root.accent
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              font.letterSpacing: 0.8
            }
            MouseArea {
              id: launchArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.launchOpenCode()
            }
          }
        }
      }

      // Today's snapshot
      Rectangle {
        width: parent.width
        height: todayInner.implicitHeight + 20
        radius: 12
        color: Util.alpha(root.fg, 0.035)
        border.width: 1
        border.color: Util.alpha(root.fg, 0.08)

        Column {
          id: todayInner
          x: 10
          y: 10
          width: parent.width - 20
          spacing: 6

          Item {
            width: parent.width
            height: 14
            Text {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "TODAY"
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 1.0
            }
            Text {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: OpenCodeModel.fmtCost(root.today.cost)
              color: root.accent
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
            }
          }

          InfoRow {
            label: "TOKENS"
            value: OpenCodeModel.fmtTokens(OpenCodeModel.totalTokens(root.today))
          }
          InfoRow {
            label: "PROMPTS · STEPS"
            value: OpenCodeModel.fmtNumber(root.today.prompts)
              + " · " + OpenCodeModel.fmtNumber(root.today.steps)
          }
          InfoRow {
            label: "SESSIONS"
            value: OpenCodeModel.fmtNumber(root.today.sessions)
          }
          InfoRow {
            label: "CACHE HIT"
            value: OpenCodeModel.cacheHitRate(root.today) + "%"
          }
          InfoRow {
            label: "TOOL CALLS"
            value: root.today.tools && root.today.tools.totals
              ? OpenCodeModel.fmtNumber(root.today.tools.totals.calls)
              : "—"
          }
        }
      }
    }

    // Right: 7-day activity chart, model breakdown, setup alert / facts.
    Column {
      id: rightColumn
      width: root.width - leftColumn.width - columnsRow.spacing
      spacing: 10

      Rectangle {
        width: parent.width
        height: activityInner.implicitHeight + 20
        radius: 12
        color: Util.alpha(root.fg, 0.035)
        border.width: 1
        border.color: Util.alpha(root.fg, 0.08)

        Column {
          id: activityInner
          x: 10
          y: 10
          width: parent.width - 20
          spacing: 8

          Item {
            width: parent.width
            height: 14
            Text {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "7-DAY ACTIVITY"
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 1.0
            }
            Text {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: OpenCodeModel.fmtTokens(OpenCodeModel.totalTokens(root.week)) + " · 7d"
              color: root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
            }
          }

          Item {
            visible: root.activity.length > 0
            width: parent.width
            height: activityChart.implicitHeight

            Row {
              id: activityChart
              anchors.horizontalCenter: parent.horizontalCenter
              spacing: 4

              Repeater {
                model: root.activity
                delegate: Column {
                  id: dayColumn
                  required property var modelData
                  readonly property int steps: Number(modelData.steps) || 0
                  width: (activityInner.width - 4 * (OpenCodeModel.activity(root.week).length - 1))
                    / Math.max(1, OpenCodeModel.activity(root.week).length)
                  spacing: 3

                  Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    textFormat: Text.PlainText
                    text: dayColumn.steps > 0 ? OpenCodeModel.fmtNumber(dayColumn.steps) : ""
                    color: root.muted
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }

                  Item {
                    width: parent.width
                    height: 80
                    Rectangle {
                      anchors.bottom: parent.bottom
                      anchors.horizontalCenter: parent.horizontalCenter
                      width: Math.min(parent.width * 0.55, 16)
                      height: OpenCodeModel.activityPeak(root.activity) > 0
                        ? Math.max(2, parent.height
                          * (dayColumn.steps / OpenCodeModel.activityPeak(root.activity)))
                        : 2
                      radius: 3
                      color: dayColumn.steps > 0 ? root.accent : Util.alpha(root.accent, 0.25)
                    }
                  }

                  Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    textFormat: Text.PlainText
                    text: OpenCodeModel.dayLabel(modelData.date)
                    color: root.muted
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }
              }
            }
          }

          Text {
            visible: root.activity.length === 0
            width: parent.width
            textFormat: Text.PlainText
            text: "No OpenCode activity recorded yet. Launch it with the button on the left."
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }

          Rectangle {
            visible: root.activity.length > 0
            width: parent.width
            height: 1
            color: Util.alpha(root.fg, 0.08)
          }

          Item {
            visible: root.activity.length > 0
            width: parent.width
            height: 13
            Text {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "ACTIVE DAYS " + OpenCodeModel.fmtNumber(root.week.activeDays)
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 0.4
            }
            Text {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "STREAK " + OpenCodeModel.fmtNumber(root.week.streak) + "d · "
                + OpenCodeModel.fmtNumber(root.week.steps) + " steps"
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 0.4
            }
          }
        }
      }

      // Model breakdown
      Rectangle {
        width: parent.width
        height: modelsInner.implicitHeight + 20
        radius: 12
        color: Util.alpha(root.fg, 0.035)
        border.width: 1
        border.color: Util.alpha(root.fg, 0.08)

        Column {
          id: modelsInner
          x: 10
          y: 10
          width: parent.width - 20
          spacing: 7

          Item {
            width: parent.width
            height: 14
            Text {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "MODELS · 7D"
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 1.0
            }
            Text {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: OpenCodeModel.fmtNumber(root.week.prompts) + " prompts"
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          Repeater {
            model: root.models
            delegate: Column {
              id: modelRow
              required property var modelData
              readonly property string mid: OpenCodeModel.modelId(modelRow.modelData)
              readonly property int toks: OpenCodeModel.modelTokens(modelRow.modelData)
              width: modelsInner.width
              spacing: 3

              Item {
                width: parent.width
                height: 14
                Text {
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: OpenCodeModel.modelLabel(modelRow.mid)
                    + (OpenCodeModel.isFreeModel(modelRow.mid) ? " (free)" : "")
                  color: root.fg
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                  width: Math.min(implicitWidth, parent.width - 100)
                }
                Text {
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: OpenCodeModel.fmtTokens(modelRow.toks)
                  color: root.muted
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }
              }

              Item {
                width: parent.width
                height: 4
                Rectangle {
                  anchors.fill: parent
                  radius: 2
                  color: Util.alpha(root.fg, 0.12)
                  Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: Math.max(2, Math.round(parent.width
                      * (modelRow.toks / Math.max(1, OpenCodeModel.stepsPeak(root.models) > 0
                        ? OpenCodeModel.modelTokens(root.models[0]) : 1))))
                    radius: parent.radius
                    color: OpenCodeModel.isFreeModel(modelRow.mid)
                      ? root.accent : Util.alpha(root.accent, 0.45)
                    Behavior on width { NumberAnimation { duration: Style.duration(220) } }
                  }
                }
              }
            }
          }

          Text {
            visible: root.models.length === 0
            width: parent.width
            textFormat: Text.PlainText
            text: "No model usage recorded in the last 7 days."
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }
      }

      // Setup alert / status banner
      Rectangle {
        visible: root.alertVisible && (root.hasIssues || root.hasError)
        width: parent.width
        height: alertInner.implicitHeight + 20
        radius: 12
        color: Util.alpha(root.warning, 0.10)
        border.width: 1
        border.color: Util.alpha(root.warning, 0.40)

        Column {
          id: alertInner
          x: 10
          y: 10
          width: parent.width - 20
          spacing: 8

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: "OPENCODE SETUP NEEDED"
            color: root.warning
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
            font.letterSpacing: 1.0
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: root.statusBanner()
            color: root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
            lineHeight: 1.2
          }

          Row {
            width: parent.width
            spacing: 6

            Rectangle {
              visible: root.hasIssues
              width: Math.min(110, (parent.width - 12) / 3)
              height: 28
              radius: 8
              color: Util.alpha(root.accent, 0.18)
              border.width: 1
              border.color: Util.alpha(root.accent, 0.50)
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "FIX MODEL DEFAULT"
                color: root.accent
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }
              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.applyFix()
              }
            }

            Rectangle {
              width: Math.min(110, (parent.width - 12) / 3)
              height: 28
              radius: 8
              color: Util.alpha(root.fg, 0.06)
              border.width: 1
              border.color: Util.alpha(root.fg, 0.16)
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "RE-CHECK"
                color: root.fg
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }
              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.recheck()
              }
            }

            Rectangle {
              width: Math.min(110, (parent.width - 12) / 3)
              height: 28
              radius: 8
              color: Util.alpha(root.fg, 0.04)
              border.width: 1
              border.color: Util.alpha(root.fg, 0.12)
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "DISMISS"
                color: root.muted
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }
              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.dismissAlert()
              }
            }
          }
        }
      }

      // Facts
      Rectangle {
        visible: !root.hasIssues && !root.hasError
        width: parent.width
        height: factsInner.implicitHeight + 20
        radius: 12
        color: Util.alpha(root.fg, 0.035)
        border.width: 1
        border.color: Util.alpha(root.fg, 0.08)

        Column {
          id: factsInner
          x: 10
          y: 10
          width: parent.width - 20
          spacing: 6

          Item {
            width: parent.width
            height: 14
            Text {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "FREE TIER"
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 1.0
            }
            Text {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: root.st.label
              color: root.stateColor(root.st.tone)
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
            }
          }

          InfoRow {
            label: "FREE MODELS"
            value: OpenCodeModel.fmtNumber(root.freeModels.length) + " available"
          }
          InfoRow {
            label: "SUBSCRIPTION"
            value: "Not required"
            valueColor: root.accent
          }
          InfoRow {
            label: "CONFIG"
            value: "~/.config/opencode/opencode.json"
          }
          InfoRow {
            label: "SKILL"
            value: "~/.config/opencode/skills/dynamic-island"
          }
          InfoRow {
            label: "STATS COMMAND"
            value: "opencode stats --json --days 7 --full"
          }
        }
      }
    }
  }
}
