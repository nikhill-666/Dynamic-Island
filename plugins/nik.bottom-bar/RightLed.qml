import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons

// Right sidebar panel: live upload/download throughput on segmented LED meters.
Item {
  id: root

  property bool active: false
  property string fontFamily: Style.font.family
  property color fg: Commons.Color.popups.text
  property color accent: Commons.Color.accent
  property color warning: Commons.Color.warning
  property color urgent: Commons.Color.urgent
  property color muted: Util.alpha(Commons.Color.popups.text, 0.52)

  width: 244
  height: 276

  property real rxRate: 0
  property real txRate: 0
  property real shownRx: 0
  property real shownTx: 0
  property real peakRx: 0
  property real peakTx: 0
  property double lastRx: -1
  property double lastTx: -1
  property double lastSampleMs: 0
  property string iface: ""

  readonly property real scaleMax: Math.max(64 * 1024,
    Math.max(root.peakRx, root.peakTx) * 1.12)
  readonly property real rxPct: Math.min(100, root.shownRx / root.scaleMax * 100)
  readonly property real txPct: Math.min(100, root.shownTx / root.scaleMax * 100)
  readonly property real rxPeakPct: Math.min(100, root.peakRx / root.scaleMax * 100)
  readonly property real txPeakPct: Math.min(100, root.peakTx / root.scaleMax * 100)

  function rateText(bytes) {
    var v = Math.max(0, Number(bytes) || 0)
    if (v >= 1073741824) return (v / 1073741824).toFixed(1) + " GB/s"
    if (v >= 1048576) return (v / 1048576).toFixed(1) + " MB/s"
    if (v >= 1024) return (v / 1024).toFixed(1) + " KB/s"
    return Math.round(v) + " B/s"
  }

  function parseNet(raw) {
    var lines = String(raw || "").split("\n")
    var rx = 0
    var tx = 0
    var activeIfaces = []
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i]
      var colon = line.indexOf(":")
      if (colon < 0) continue
      var name = line.slice(0, colon).trim()
      if (!name || name === "lo") continue
      if (/^(docker|veth|virbr|br-|tun|tap|wg)/.test(name)) continue
      var fields = line.slice(colon + 1).trim().split(/\s+/)
      if (fields.length < 9) continue
      var r = Number(fields[0])
      var t = Number(fields[8])
      if (!isFinite(r) || !isFinite(t)) continue
      rx += r
      tx += t
      activeIfaces.push(name)
    }
    var now = Date.now()
    if (root.lastSampleMs > 0 && root.lastRx >= 0 && root.lastTx >= 0) {
      var dt = Math.max(0.1, (now - root.lastSampleMs) / 1000)
      root.rxRate = Math.max(0, (rx - root.lastRx) / dt)
      root.txRate = Math.max(0, (tx - root.lastTx) / dt)
      root.peakRx = Math.max(root.rxRate, root.peakRx * 0.92)
      root.peakTx = Math.max(root.txRate, root.peakTx * 0.92)
    } else {
      root.rxRate = 0
      root.txRate = 0
    }
    root.lastRx = rx
    root.lastTx = tx
    root.lastSampleMs = now
    root.iface = activeIfaces.length > 0 ? activeIfaces[0] : "none"
  }

  function poll() {
    if (!netProc.running) netProc.running = true
  }

  onActiveChanged: {
    if (root.active) {
      root.lastRx = -1
      root.lastTx = -1
      root.lastSampleMs = 0
      root.shownRx = 0
      root.shownTx = 0
      root.peakRx = 0
      root.peakTx = 0
      Qt.callLater(root.poll)
      pollTimer.restart()
      smoothTimer.restart()
    } else {
      pollTimer.stop()
      smoothTimer.stop()
    }
  }

  Component.onCompleted: if (root.active) { root.poll(); pollTimer.restart(); smoothTimer.restart() }

  Process {
    id: netProc
    running: false
    command: ["cat", "/proc/net/dev"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.parseNet(text)
    }
    stderr: StdioCollector { waitForEnd: true }
  }

  Timer {
    id: pollTimer
    interval: 1000
    repeat: true
    running: false
    onTriggered: root.poll()
  }

  Timer {
    id: smoothTimer
    interval: 60
    repeat: true
    running: false
    onTriggered: {
      root.shownRx += (root.rxRate - root.shownRx) * 0.18
      root.shownTx += (root.txRate - root.shownTx) * 0.18
      if (root.shownRx < 1) root.shownRx = 0
      if (root.shownTx < 1) root.shownTx = 0
    }
  }

  component MeterRow: Column {
    id: row
    property string label: ""
    property string value: ""
    property real pct: 0
    property real peakPct: 0
    width: parent ? parent.width : 244
    spacing: 4

    Item {
      width: parent.width
      height: 14
      Text {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: row.label
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
        font.letterSpacing: 1.0
      }
      Text {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: row.value
        color: root.accent
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
      }
    }

    RightLedMeter {
      width: parent.width
      height: 16
      value: row.pct
      peakValue: row.peakPct
      goodColor: root.accent
      fairColor: root.warning
      poorColor: root.urgent
      textPrimary: root.fg
      textMeta: root.muted
    }
  }

  Column {
    anchors.fill: parent
    spacing: 10

    Row {
      id: headerRow
      width: parent.width
      spacing: 6
      Rectangle {
        width: 6
        height: 6
        radius: 3
        anchors.verticalCenter: parent.verticalCenter
        color: root.active ? root.accent : root.muted
      }
      Text {
        id: headerTitle
        textFormat: Text.PlainText
        text: "NETWORK · LIVE"
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
        font.letterSpacing: 1.1
      }
      Item {
        width: Math.max(0, headerRow.width - 6 - headerTitle.implicitWidth
          - headerIface.implicitWidth - 3 * headerRow.spacing)
        height: 1
      }
      Text {
        id: headerIface
        textFormat: Text.PlainText
        text: root.iface
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
        width: Math.min(implicitWidth, 70)
        horizontalAlignment: Text.AlignRight
      }
    }

    Rectangle {
      width: parent.width
      height: 1
      color: Util.alpha(root.fg, 0.10)
    }

    MeterRow {
      label: "DOWNLOAD"
      value: root.rateText(root.shownRx)
      pct: root.rxPct
      peakPct: root.rxPeakPct
    }

    MeterRow {
      label: "UPLOAD"
      value: root.rateText(root.shownTx)
      pct: root.txPct
      peakPct: root.txPeakPct
    }

    Item { width: 1; height: 2 }

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: "Auto-range scale · " + root.rateText(root.scaleMax)
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.letterSpacing: 0.4
    }
    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: "Peak ↓ " + root.rateText(root.peakRx)
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }
    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: "Peak ↑ " + root.rateText(root.peakTx)
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }

    Item { width: 1; height: 6 }

    Text {
      width: parent.width
      textFormat: Text.PlainText
      wrapMode: Text.WordWrap
      text: "Live transfer rate from /proc/net/dev, excluding loopback and virtual interfaces."
      color: Util.alpha(root.fg, 0.34)
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }
  }
}
