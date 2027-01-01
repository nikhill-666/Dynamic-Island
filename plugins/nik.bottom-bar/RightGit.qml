import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons

// Right sidebar panel: git status of the Dynamic-Island repo + pull & deploy.
Item {
  id: root

  property bool active: false
  property string gitRepo: ""
  property string fontFamily: Style.font.family
  property color fg: Commons.Color.popups.text
  property color accent: Commons.Color.accent
  property color warning: Commons.Color.warning
  property color urgent: Commons.Color.urgent
  property color muted: Util.alpha(Commons.Color.popups.text, 0.52)

  width: 244
  height: 276

  readonly property string scriptPath: decodeURIComponent(
    Qt.resolvedUrl("right-git.py").toString().replace(/^file:\/\//, ""))

  property bool loaded: false
  property bool ok: false
  property string errorText: ""
  property string repoPath: ""
  property string repoName: ""
  property string branch: ""
  property bool dirty: false
  property int changed: 0
  property var files: []
  property int ahead: 0
  property int behind: 0
  property bool pollFast: false
  property string hash: ""
  property string subject: ""
  property string age: ""
  property var update: ({})
  property bool startingUpdate: false

  signal statusUpdated(int behind, int ahead, bool ok, bool dirty)

  readonly property bool updating: root.startingUpdate || root.update.running === true
  readonly property bool cleanUpToDate: root.ok && root.loaded && !root.dirty
    && root.ahead === 0 && root.behind === 0 && !root.updating
  readonly property color okColor: "#3fb950"
  readonly property string syncText: {
    if (root.ahead === 0 && root.behind === 0) return "Up to date"
    var bits = []
    if (root.behind > 0) bits.push(root.behind + " behind")
    if (root.ahead > 0) bits.push(root.ahead + " ahead")
    return bits.join(" · ")
  }

  function applyStatus(raw) {
    var data = null
    try { data = JSON.parse(String(raw || "{}")) } catch (e) { data = null }
    if (!data || typeof data !== "object") {
      root.ok = false
      root.errorText = "Invalid status response"
      root.loaded = true
      root.statusUpdated(0, 0, false, false)
      return
    }
    root.update = data.update && typeof data.update === "object" ? data.update : ({})
    if (!data.ok) {
      root.ok = false
      root.errorText = String(data.error || "No git repo")
      root.loaded = true
      root.statusUpdated(0, 0, false, false)
      return
    }
    root.ok = true
    root.errorText = ""
    root.repoPath = String(data.repo || "")
    root.repoName = String(data.name || "")
    root.branch = String(data.branch || "")
    root.dirty = data.dirty === true
    root.changed = Number(data.changed) || 0
    root.files = Array.isArray(data.files) ? data.files : []
    root.ahead = Number(data.ahead) || 0
    root.behind = Number(data.behind) || 0
    root.hash = String(data.hash || "")
    root.subject = String(data.subject || "")
    root.age = String(data.age || "")
    root.loaded = true
    root.statusUpdated(root.behind, root.ahead, true, root.dirty)
    if (!root.update.running) root.startingUpdate = false
  }

  function refresh() {
    if (statusProc.running) return
    statusProc.command = ["python3", root.scriptPath, "status", root.gitRepo]
    statusProc.running = true
  }

  function runUpdate() {
    if (updateProc.running || root.updating) return
    root.startingUpdate = true
    updateProc.command = ["python3", root.scriptPath, "update", root.gitRepo]
    updateProc.running = true
  }

  onActiveChanged: {
    if (root.active) root.refresh()
  }

  onPollFastChanged: {
    if (root.active && root.pollFast) root.refresh()
  }

  onGitRepoChanged: {
    if (root.active) root.refresh()
  }

  Component.onCompleted: if (root.active) root.refresh()

  Process {
    id: statusProc
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyStatus(text)
    }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(code) {
      if (code !== 0 && !root.loaded) {
        root.ok = false
        root.errorText = "Status helper failed"
        root.loaded = true
      }
    }
  }

  Process {
    id: updateProc
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var data = null
        try { data = JSON.parse(String(text || "{}")) } catch (e) { data = null }
        if (data && data.ok === false) {
          root.startingUpdate = false
          root.errorText = String(data.error || "Update failed")
        }
      }
    }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(code) {
      if (code !== 0) root.startingUpdate = false
      root.refresh()
    }
  }

  Timer {
    interval: root.pollFast ? 1400 : 15000
    repeat: true
    running: root.active
    onTriggered: root.refresh()
  }

  Column {
    anchors.fill: parent
    spacing: 6

    Row {
      width: parent.width
      spacing: 6
      Rectangle {
        width: 6
        height: 6
        radius: 3
        anchors.verticalCenter: parent.verticalCenter
        color: root.ok ? (root.dirty ? root.warning : root.accent) : root.urgent
      }
      Text {
        textFormat: Text.PlainText
        text: "DYNAMIC ISLAND · GIT"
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

    Text {
      visible: !root.loaded
      textFormat: Text.PlainText
      text: "Checking git status…"
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }

    Column {
      visible: root.loaded && !root.ok
      width: parent.width
      spacing: 6
      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: "NO REPO FOUND"
        color: root.urgent
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
        font.letterSpacing: 1.0
      }
      Text {
        width: parent.width
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        text: root.errorText
        color: root.fg
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }
      Text {
        width: parent.width
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        text: "Clone Dynamic-Island to ~/Dynamic-Island or ~/Work/dynamic-island, or set gitRepo in ~/.config/omarchy/dynamic-island.json."
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }
    }

    Column {
      visible: root.loaded && root.ok
      width: parent.width
      spacing: 5

      Item {
        width: parent.width
        height: 14
        Text {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          width: parent.width - 92
          textFormat: Text.PlainText
          text: root.repoName + " · " + root.branch
          color: root.fg
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
          elide: Text.ElideRight
        }
        Rectangle {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          width: badgeText.implicitWidth + 10
          height: 15
          radius: 4
          color: Util.alpha(root.dirty ? root.warning : root.accent, 0.14)
          border.width: 1
          border.color: Util.alpha(root.dirty ? root.warning : root.accent, 0.40)
          Text {
            id: badgeText
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.dirty ? "DIRTY · " + root.changed : "CLEAN"
            color: root.dirty ? root.warning : root.accent
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
            font.letterSpacing: 0.5
          }
        }
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: root.syncText + "  ·  " + root.repoPath
        color: root.behind > 0 ? root.accent : root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: root.age !== "" ? root.age + " ago · " + root.hash + " " + root.subject
          : root.subject
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }

      Rectangle {
        width: parent.width
        height: 1
        color: Util.alpha(root.fg, 0.07)
      }

      Text {
        width: parent.width
        visible: root.files.length === 0
        textFormat: Text.PlainText
        text: "Working tree clean"
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }

      Repeater {
        model: root.files.slice(0, 4)
        delegate: Text {
          required property string modelData
          width: parent.width
          textFormat: Text.PlainText
          text: modelData
          color: root.fg
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
          opacity: 0.78
        }
      }

      Item { width: 1; height: 1 }

      Text {
        width: parent.width
        visible: root.updating || (root.update.message && String(root.update.message) !== "")
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        text: root.updating
          ? "Updating… pulling + deploying"
          : String(root.update.message || "")
            + (root.update.ok === false && root.update.logTail ? " — " + root.update.logTail : "")
        color: root.updating
          ? root.accent
          : (root.update.ok === false ? root.urgent : root.accent)
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }

      Rectangle {
        width: parent.width
        height: 30
        radius: 8
        color: root.cleanUpToDate
          ? Util.alpha(root.okColor, 0.20)
          : (updateArea.containsMouse && !root.updating
            ? Util.alpha(root.accent, 0.26) : Util.alpha(root.accent, 0.14))
        border.width: 1
        border.color: root.cleanUpToDate
          ? Util.alpha(root.okColor, 0.60)
          : Util.alpha(root.accent, root.updating ? 0.25 : 0.45)
        opacity: root.updating ? 0.65 : 1
        Behavior on color { ColorAnimation { duration: Style.duration(120) } }

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: root.updating ? "UPDATING…" : (root.cleanUpToDate ? "OK" : "PULL + DEPLOY")
          color: root.cleanUpToDate ? root.okColor : root.accent
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: 0.9
        }

        MouseArea {
          id: updateArea
          anchors.fill: parent
          hoverEnabled: true
          enabled: !root.updating && !root.cleanUpToDate
          cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
          onClicked: root.runUpdate()
        }
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: "git fetch + merge --ff-only · scripts/deploy.sh --local"
        color: Util.alpha(root.fg, 0.34)
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }
    }
  }
}
