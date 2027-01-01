import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons

// SHELL tab in the pill's Options panel: on/off toggles for every Omarchy
// shell plugin, plus the live footprint of the running shell (plugin count,
// PSS/RSS, CPU, helper daemons, plugin files) refreshed after every toggle and
// polled while the tab is visible.
Item {
  id: root

  property string fontFamily: Style.font.family
  property color fg: Commons.Color.popups.text
  property color muted: Util.alpha(Commons.Color.popups.text, 0.52)
  property color accent: Commons.Color.accent
  property bool dividersOn: true
  property bool active: false

  readonly property string footprintScript: Quickshell.env("HOME")
    + "/.config/omarchy/plugins/nik.dynamic-island/shell-footprint.py"
  readonly property string toggleScript: Quickshell.env("HOME")
    + "/.config/omarchy/plugins/nik.dynamic-island/bar-toggle.sh"
  readonly property string uninstallScript: Quickshell.env("HOME")
    + "/.config/omarchy/plugins/nik.dynamic-island/uninstall.py"

  property var plugins: []
  property bool pluginsLoading: false
  property bool pluginsQueued: false
  property string toggleError: ""
  property string togglingId: ""
  property var footprint: ({})
  property bool footprintLoading: false
  property bool footprintQueued: false
  property string footprintUpdated: ""
  property bool switchingToStock: false
  property bool uninstallArmed: false

  readonly property int enabledCount: {
    var n = 0
    for (var i = 0; i < root.plugins.length; i++)
      if (root.plugins[i] && root.plugins[i].enabled) n++
    return n
  }
  readonly property int totalCount: root.plugins.length
  readonly property var sortedPlugins: {
    var arr = root.plugins.slice()
    arr.sort(function(a, b) {
      var an = String(a && a.name || a && a.id || "").toLowerCase()
      var bn = String(b && b.name || b && b.id || "").toLowerCase()
      if (an !== bn) return an < bn ? -1 : 1
      return String(a && a.id || "") < String(b && b.id || "") ? -1 : 1
    })
    return arr
  }
  readonly property int listHeight: 296

  implicitWidth: 688
  implicitHeight: summaryCard.height + 8 + shellModeCard.height + 8
    + uninstallCard.height + 10 + listHeader.height + 6 + listHeight

  Component.onCompleted: if (root.active) root.refreshAll()

  onActiveChanged: {
    if (root.active) {
      root.refreshAll()
      pollTimer.restart()
    } else {
      pollTimer.stop()
    }
  }

  function refreshAll() {
    root.refreshPlugins()
    root.refreshFootprint()
  }

  function switchToOmarchyBar() {
    if (root.switchingToStock) return
    root.switchingToStock = true
    // Detached: resetting bar.id unloads the pill (and this panel) at once,
    // so the command must outlive this process tree.
    Quickshell.execDetached(["/bin/bash", root.toggleScript, "stock"])
    switchResetTimer.restart()
  }

  Timer {
    id: switchResetTimer
    interval: 1800
    repeat: false
    onTriggered: root.switchingToStock = false
  }

  function requestUninstall() {
    if (!root.uninstallArmed) {
      root.uninstallArmed = true
      uninstallResetTimer.restart()
      return
    }
    root.uninstallArmed = false
    uninstallResetTimer.stop()
    // Detached: the uninstaller removes this plugin tree and restarts the shell.
    Quickshell.execDetached(["/usr/bin/python3", root.uninstallScript, "--yes"])
  }

  Timer {
    id: uninstallResetTimer
    interval: 6000
    repeat: false
    onTriggered: root.uninstallArmed = false
  }

  function refreshPlugins() {
    if (pluginsProc.running) {
      root.pluginsQueued = true
      return
    }
    root.pluginsLoading = true
    pluginsProc.running = true
  }

  function refreshFootprint() {
    if (footprintProc.running) {
      root.footprintQueued = true
      return
    }
    root.footprintLoading = true
    footprintProc.running = true
  }

  function parsePlugins(raw) {
    var parsed = null
    try { parsed = JSON.parse(String(raw || "")) } catch (e) { parsed = null }
    if (!Array.isArray(parsed)) {
      root.toggleError = "Could not read the shell plugin list"
      return
    }
    var out = []
    for (var i = 0; i < parsed.length; i++) {
      var p = parsed[i]
      if (!p || typeof p !== "object") continue
      var id = String(p.id || "").trim()
      if (id === "") continue
      out.push({
        id: id,
        name: String(p.name || id),
        kinds: Array.isArray(p.kinds) ? p.kinds : [],
        enabled: p.enabled === true,
        active: p.active === true,
        canDisable: p.canDisable !== false,
        firstParty: p.firstParty === true
      })
    }
    if (out.length > 0) root.plugins = out
  }

  function parseFootprint(raw) {
    var parsed = null
    try { parsed = JSON.parse(String(raw || "")) } catch (e) { parsed = null }
    if (!parsed || parsed.ok !== true) {
      root.footprint = ({})
      return
    }
    root.footprint = parsed
    root.footprintUpdated = Qt.formatTime(new Date(), "HH:mm:ss")
  }

  function togglePlugin(plugin) {
    if (!plugin || root.togglingId !== "" || plugin.canDisable === false) return
    root.toggleError = ""
    root.togglingId = plugin.id
    toggleProc.command = ["omarchy", "plugin", plugin.enabled ? "disable" : "enable", plugin.id]
    toggleProc.running = true
  }

  function fmtMb(value) {
    var n = Number(value)
    if (!isFinite(n) || n <= 0) return "—"
    return (n >= 100 ? Math.round(n) : Math.round(n * 10) / 10) + " MiB"
  }

  function fmtCpu(value) {
    var n = Number(value)
    if (!isFinite(n) || n < 0) return "—"
    return Math.round(n) + "%"
  }

  Process {
    id: pluginsProc
    command: ["omarchy", "plugin", "list", "--json"]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.parsePlugins(text)
    }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(code) {
      root.pluginsLoading = false
      if (root.pluginsQueued) {
        root.pluginsQueued = false
        root.refreshPlugins()
      }
    }
  }

  Process {
    id: footprintProc
    command: ["python3", root.footprintScript]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.parseFootprint(text)
    }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(code) {
      root.footprintLoading = false
      if (root.footprintQueued) {
        root.footprintQueued = false
        root.refreshFootprint()
      }
    }
  }

  Process {
    id: toggleProc
    command: ["true"]
    running: false
    stdout: StdioCollector { waitForEnd: true }
    stderr: StdioCollector { id: toggleErr; waitForEnd: true }
    onExited: function(code) {
      var id = root.togglingId
      root.togglingId = ""
      if (code !== 0) {
        var lines = String(toggleErr.text || "").trim().split("\n")
        var msg = lines.length > 0 ? lines[lines.length - 1] : ""
        root.toggleError = msg !== "" ? msg : "Could not toggle " + id
        return
      }
      root.toggleError = ""
      root.refreshPlugins()
      settleTimer.restart()
      lateFootprintTimer.restart()
    }
  }

  Timer {
    id: pollTimer
    interval: 5000
    repeat: true
    running: false
    onTriggered: if (root.active) root.refreshAll()
  }

  // Let the shell finish reloading the plugin registry before measuring again.
  Timer {
    id: settleTimer
    interval: 850
    repeat: false
    onTriggered: if (root.active) root.refreshFootprint()
  }

  Timer {
    id: lateFootprintTimer
    interval: 1800
    repeat: false
    onTriggered: if (root.active) root.refreshFootprint()
  }

  component StatCell: Rectangle {
    id: cell
    property string label: ""
    property string value: ""
    property string hint: ""
    height: 58
    radius: 8
    color: Util.alpha(root.fg, 0.03)
    border.width: 1
    border.color: Util.alpha(root.fg, 0.06)

    Column {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: 9
      anchors.rightMargin: 9
      spacing: 1

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: cell.label
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 0.7
        elide: Text.ElideRight
      }
      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: cell.value
        color: root.fg
        font.family: root.fontFamily
        font.pixelSize: Style.font.title
        font.bold: true
        elide: Text.ElideRight
      }
      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: cell.hint
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }
    }
  }

  component PluginRow: Rectangle {
    id: prow
    property var plugin: ({})
    readonly property bool on: !!(plugin && plugin.enabled)
    readonly property bool interactive: !!plugin && plugin.canDisable !== false && root.togglingId === ""

    width: 320
    height: 42
    radius: 9
    color: hover.hovered
      ? Util.alpha(root.fg, 0.085)
      : (prow.on ? Util.alpha(root.accent, 0.055) : Util.alpha(root.fg, 0.03))
    border.width: 1
    border.color: hover.hovered
      ? Util.alpha(root.fg, 0.16)
      : (prow.on ? Util.alpha(root.accent, 0.20) : Util.alpha(root.fg, 0.06))
    opacity: prow.interactive ? 1 : 0.5

    Behavior on color { ColorAnimation { duration: Style.duration(120) } }

    Column {
      anchors.left: parent.left
      anchors.leftMargin: 10
      anchors.right: switchTrack.left
      anchors.rightMargin: 8
      anchors.verticalCenter: parent.verticalCenter
      spacing: 1

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: String(prow.plugin && prow.plugin.name || prow.plugin && prow.plugin.id || "")
        color: root.fg
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        elide: Text.ElideRight
      }
      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: String(prow.plugin && prow.plugin.id || "")
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }
    }

    Rectangle {
      id: switchTrack
      anchors.right: parent.right
      anchors.rightMargin: 9
      anchors.verticalCenter: parent.verticalCenter
      width: 34
      height: 18
      radius: 9
      color: prow.on ? Util.alpha(root.accent, 0.85) : Util.alpha(root.fg, 0.16)

      Behavior on color { ColorAnimation { duration: Style.duration(150) } }

      Rectangle {
        width: 14
        height: 14
        radius: 7
        anchors.verticalCenter: parent.verticalCenter
        x: prow.on ? switchTrack.width - width - 2 : 2
        color: prow.on ? Commons.Color.background : root.fg

        Behavior on x {
          NumberAnimation {
            duration: Style.duration(160)
            easing.type: Easing.Bezier
            easing.bezierCurve: Style.easeOut
          }
        }
      }
    }

    MouseArea {
      id: hover
      anchors.fill: parent
      hoverEnabled: true
      enabled: prow.interactive
      cursorShape: prow.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: root.togglePlugin(prow.plugin)
    }
  }

  Rectangle {
    id: summaryCard
    width: parent.width
    height: summaryColumn.implicitHeight + 24
    radius: 12
    color: Util.alpha(root.fg, 0.035)
    border.width: 1
    border.color: Util.alpha(root.fg, 0.08)

    Column {
      id: summaryColumn
      x: 12
      y: 12
      width: parent.width - 24
      spacing: 8

      Item {
        width: parent.width
        height: 16

        Text {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: "ACTIVE FOOTPRINT"
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 1.1
        }

        Text {
          id: refreshLabel
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: (root.pluginsLoading || root.footprintLoading)
            ? "REFRESHING…"
            : (root.footprintUpdated !== "" ? "UPDATED " + root.footprintUpdated : "REFRESH")
          color: refreshArea.containsMouse ? root.accent : root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 0.7

          MouseArea {
            id: refreshArea
            anchors.fill: parent
            anchors.margins: -4
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.refreshAll()
          }
        }
      }

      Row {
        width: parent.width
        spacing: 8

        StatCell {
          width: (parent.width - 24) / 4
          label: "PLUGINS ON"
          value: root.pluginsLoading && root.totalCount === 0
            ? "…" : String(root.enabledCount) + " / " + String(root.totalCount)
          hint: "switches below"
        }
        StatCell {
          width: (parent.width - 24) / 4
          label: "SHELL RAM"
          value: root.footprint.ok
            ? root.fmtMb(root.footprint.total_pss_mb) : "—"
          hint: root.footprint.ok
            ? "RSS " + root.fmtMb(root.footprint.total_rss_mb) : "reading…"
        }
        StatCell {
          width: (parent.width - 24) / 4
          label: "SHELL CPU"
          value: root.footprint.ok
            ? root.fmtCpu(root.footprint.cpu_percent) : "—"
          hint: "live 0.25s sample"
        }
        StatCell {
          width: (parent.width - 24) / 4
          label: "HELPERS"
          value: root.footprint.ok
            ? String(root.footprint.helper_count) : "—"
          hint: root.footprint.ok
            ? root.fmtMb(root.footprint.helper_pss_mb) + " PSS" : "reading…"
        }
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: root.toggleError !== ""
          ? root.toggleError
          : (root.footprint.ok
            ? "PLUGIN FILES " + root.fmtMb(root.footprint.plugins_disk_mb)
              + "  ·  SHELL " + root.fmtMb(root.footprint.root_pss_mb)
              + " + HELPERS " + root.fmtMb(root.footprint.helper_pss_mb)
            : "Measuring the running shell…")
        color: root.toggleError !== "" ? Commons.Color.urgent : root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
        elide: root.toggleError !== "" ? Text.ElideRight : Text.ElideNone
        maximumLineCount: 2
      }
    }
  }

  Rectangle {
    id: shellModeCard
    y: summaryCard.height + 8
    width: parent.width
    height: shellModeRow.height + 20
    radius: 12
    color: Util.alpha(root.fg, 0.035)
    border.width: 1
    border.color: Util.alpha(root.fg, 0.08)

    Row {
      id: shellModeRow
      x: 12
      y: 10
      width: parent.width - 24
      height: Math.max(shellModeText.implicitHeight, switchButton.height)
      spacing: 12

      Column {
        id: shellModeText
        width: parent.width - switchButton.width - parent.spacing
        spacing: 2

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: "SHELL ENVIRONMENT"
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 1.1
        }
        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: "MU/TH/UR PILL"
          color: root.accent
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          font.bold: true
          elide: Text.ElideRight
        }
        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: "Unloads this environment and switches the top bar to Omarchy's default bar. Click the MU/TH/UR chip there to return."
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
          maximumLineCount: 2
        }
      }

      Rectangle {
        id: switchButton
        anchors.verticalCenter: parent.verticalCenter
        width: 176
        height: 36
        radius: 9
        color: root.switchingToStock
          ? Util.alpha(root.fg, 0.06)
          : (switchArea.containsMouse ? Util.alpha(root.accent, 0.26) : Util.alpha(root.accent, 0.14))
        border.width: 1
        border.color: Util.alpha(root.accent, root.switchingToStock ? 0.25 : 0.55)
        opacity: root.switchingToStock ? 0.65 : 1

        Behavior on color { ColorAnimation { duration: Style.duration(120) } }

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: root.switchingToStock ? "SWITCHING…" : "SWITCH TO OMARCHY"
          color: root.accent
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: 0.6
        }

        MouseArea {
          id: switchArea
          anchors.fill: parent
          hoverEnabled: true
          enabled: !root.switchingToStock
          cursorShape: Qt.PointingHandCursor
          onClicked: root.switchToOmarchyBar()
        }
      }
    }
  }

  Rectangle {
    id: uninstallCard
    y: shellModeCard.y + shellModeCard.height + 8
    width: parent.width
    height: 68
    radius: 12
    color: Util.alpha(Commons.Color.urgent, 0.06)
    border.width: 1
    border.color: Util.alpha(Commons.Color.urgent, 0.22)

    Row {
      x: 12
      y: 10
      width: parent.width - 24
      height: parent.height - 20
      spacing: 12

      Column {
        width: parent.width - uninstallButton.width - parent.spacing
        anchors.verticalCenter: parent.verticalCenter
        spacing: 3

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: "UNINSTALL DYNAMIC ISLAND"
          color: Commons.Color.urgent
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          font.bold: true
          elide: Text.ElideRight
        }
        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: "Removes all bundled plugins, config, keybindings and the OpenCode skill/sounds, and restores Omarchy's stock bar. Custom files in ~/Wallpapers are kept."
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
          maximumLineCount: 2
        }
      }

      Rectangle {
        id: uninstallButton
        anchors.verticalCenter: parent.verticalCenter
        width: 190
        height: 36
        radius: 9
        color: root.uninstallArmed
          ? Util.alpha(Commons.Color.urgent, 0.28)
          : (uninstallArea.containsMouse
            ? Util.alpha(Commons.Color.urgent, 0.22)
            : Util.alpha(Commons.Color.urgent, 0.10))
        border.width: 1
        border.color: Util.alpha(Commons.Color.urgent, root.uninstallArmed ? 0.75 : 0.45)
        Behavior on color { ColorAnimation { duration: Style.duration(120) } }

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: root.uninstallArmed ? "CLICK AGAIN TO CONFIRM" : "UNINSTALL COMPLETELY"
          color: Commons.Color.urgent
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: 0.5
        }

        MouseArea {
          id: uninstallArea
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.requestUninstall()
        }
      }
    }
  }

  Item {
    id: listHeader
    y: uninstallCard.y + uninstallCard.height + 10
    width: parent.width
    height: 16

    Text {
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: "SHELL PLUGINS"
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.letterSpacing: 1.1
    }
    Text {
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: root.pluginsLoading && root.totalCount === 0
        ? "LOADING…"
        : (root.togglingId !== "" ? "APPLYING…" : root.totalCount + " INSTALLED")
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.letterSpacing: 0.7
    }
  }

  Rectangle {
    id: listFrame
    y: listHeader.y + listHeader.height + 6
    width: parent.width
    height: root.listHeight
    radius: 12
    color: Util.alpha(root.fg, 0.02)
    border.width: 1
    border.color: Util.alpha(root.fg, 0.08)
    clip: true

    GridView {
      id: grid
      anchors.fill: parent
      anchors.margins: 8
      anchors.rightMargin: 13
      clip: true
      cellWidth: Math.floor(width / 2)
      cellHeight: 47
      boundsBehavior: Flickable.StopAtBounds
      interactive: contentHeight > height
      model: root.sortedPlugins

      delegate: PluginRow {
        required property var modelData
        plugin: modelData
        width: grid.cellWidth - 7
        height: grid.cellHeight - 5
      }

      Text {
        visible: root.totalCount === 0
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: root.pluginsLoading ? "Reading plugins…" : "No shell plugins found."
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }
    }

    Rectangle {
      visible: grid.contentHeight > grid.height && grid.height > 0
      anchors.right: parent.right
      anchors.rightMargin: 4
      anchors.top: parent.top
      anchors.topMargin: 10
      width: 2
      radius: 1
      height: Math.max(12, grid.height * grid.height / Math.max(1, grid.contentHeight))
      y: grid.visibleArea.yPosition * grid.height + 10
      color: Util.alpha(root.fg, 0.22)
    }
  }
}
