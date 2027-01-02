import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons

// Inline palette chooser for the Dynamic Island expanded pill. It asks Aether
// for the palette each extraction mode derives from the active wallpaper and
// renders real swatches. Choosing one regenerates the Omarchy theme from that
// wallpaper in the chosen mode, so the pill, panels, dock, terminals and every
// other themed element recolour immediately.
Item {
  id: root

  property bool active: false
  property string fontFamily: Style.font.family

  signal closeRequested()
  signal keyboardRequested(bool needed)

  readonly property string home: Quickshell.env("HOME")
  readonly property string helperScript:
    home + "/.config/omarchy/plugins/nik.dynamic-island/palette-ctl.py"
  readonly property string wallpaperLink:
    home + "/.local/state/omarchy/current/background"
  readonly property string resultPath:
    home + "/.local/state/omarchy/nik.dynamic-island/palette-result.json"

  readonly property color fg: Commons.Color.popups.text
  readonly property color muted: Util.alpha(Commons.Color.popups.text, 0.52)
  readonly property color faint: Util.alpha(Commons.Color.popups.text, 0.32)
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: Commons.Color.urgent

  readonly property var options: [
    { mode: "normal", name: "EXTRACTED", caption: "Wallpaper" },
    { mode: "robin", name: "ROBIN", caption: "Lime + coral" },
    { mode: "exhaust", name: "EXHAUST", caption: "Earth tones" },
    { mode: "buffalo", name: "BUFFALO", caption: "Red + mustard" },
    { mode: "hunter", name: "HUNTER", caption: "Forest + saffron" },
    { mode: "complementary", name: "COMPLEMENTARY", caption: "Opposite hues" },
    { mode: "split-complementary", name: "SPLIT", caption: "Softer hues" },
    { mode: "duotone", name: "DUOTONE", caption: "Two hues" },
    { mode: "colorful", name: "VIBRANT", caption: "High chroma" },
    { mode: "bright", name: "BRIGHT", caption: "Light + vivid" },
    { mode: "pastel", name: "PASTEL", caption: "Soft + airy" },
    { mode: "muted", name: "SUBTLE", caption: "Low chroma" }
  ]

  property string wallpaperPath: ""
  property string wallpaperName: ""
  property var palettes: ({})
  property string activeMode: "normal"
  property string applyingMode: ""
  property double applyStartedMs: 0
  property string errorText: ""
  property bool loading: false

  readonly property bool ready: root.wallpaperPath !== "" && !root.loading
    && root.palettes && Object.keys(root.palettes).length > 0

  implicitWidth: 688
  implicitHeight: mainColumn.implicitHeight

  function modeOption(mode) {
    for (var i = 0; i < root.options.length; i++) {
      if (root.options[i].mode === mode) return root.options[i]
    }
    return { mode: mode, name: String(mode || "").toUpperCase(), caption: "" }
  }

  function swatchesFor(mode) {
    var list = root.palettes && Array.isArray(root.palettes[mode])
      ? root.palettes[mode] : []
    if (list.length < 8) return []
    return [list[0], list[1], list[2], list[3], list[4], list[5], list[6], list[7]]
  }

  function refresh() {
    if (!root.active) return
    root.loading = true
    root.errorText = ""
    root.wallpaperPath = ""
    if (previewProc.running) {
      previewProc.running = false
    }
    previewOutput = ""
    previewStderr = ""
    previewProc.command = ["python3", root.helperScript, "preview", root.wallpaperLink]
    previewProc.running = true
  }

  function handlePreview(raw) {
    if (!root.active) return
    var data = null
    try { data = JSON.parse(String(raw || "")) } catch (e) { data = null }
    if (!data || data.ok !== true) {
      root.palettes = ({})
      root.loading = false
      root.errorText = data && data.error
        ? String(data.error)
        : "Could not read the wallpaper palette."
      return
    }
    root.wallpaperPath = String(data.wallpaper || "")
    root.wallpaperName = String(data.wallpaperName || "")
    root.palettes = data.modes && typeof data.modes === "object" ? data.modes : ({})
    var active = String(data.active || "")
    if (active === "") active = String(data.saved || "")
    if (active === "") active = "normal"
    root.activeMode = active
    root.applyingMode = ""
    root.loading = false
    root.errorText = ""
  }

  function applyMode(mode) {
    if (!root.active || root.applyingMode !== "" || !root.ready) return
    root.errorText = ""
    root.applyingMode = mode
    root.applyStartedMs = Date.now()
    applyTimeout.restart()
    Quickshell.execDetached([
      "python3", root.helperScript, "apply", root.wallpaperPath, mode
    ])
    resultPoll.restart()
  }

  function handleApplyResult(raw) {
    if (root.applyingMode === "") return
    var data = null
    try { data = JSON.parse(String(raw || "")) } catch (e) { data = null }
    if (!data || typeof data !== "object") return
    var updatedMs = Number(data.updated || 0) * 1000
    if (updatedMs > 0 && updatedMs < root.applyStartedMs - 1500) return
    var resultMode = String(data.mode || "")
    if (resultMode !== "" && resultMode !== root.applyingMode) return
    resultPoll.stop()
    applyTimeout.stop()
    if (data.ok === true) {
      root.activeMode = root.applyingMode
      root.applyingMode = ""
      root.errorText = ""
    } else {
      root.errorText = String(data.error || "Could not apply this palette.")
      root.applyingMode = ""
    }
  }

  onActiveChanged: {
    if (root.active) {
      root.refresh()
    } else {
      root.loading = false
      root.errorText = ""
      root.applyingMode = ""
      resultPoll.stop()
      applyTimeout.stop()
    }
  }

  Component.onCompleted: {
    if (root.active) root.refresh()
  }

  property string previewOutput: ""
  property string previewStderr: ""

  Process {
    id: previewProc
    running: false
    stdout: StdioCollector {
      id: previewStdout
      waitForEnd: true
      onStreamFinished: root.previewOutput = text
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.previewStderr = text
    }
    onExited: function(code) {
      if (code === 0) {
        root.handlePreview(root.previewOutput)
      } else if (root.active) {
        root.loading = false
        if (root.errorText === "") {
          var message = String(root.previewStderr || "").trim().split("\n").pop()
          root.errorText = message !== "" ? message : "Could not read the wallpaper palette."
        }
      }
    }
  }

  Timer {
    id: resultPoll
    interval: 150
    repeat: true
    running: false
    onTriggered: resultFile.reload()
  }

  Timer {
    id: applyTimeout
    interval: 45000
    repeat: false
    onTriggered: {
      if (root.applyingMode === "") return
      resultPoll.stop()
      root.errorText = "Timed out applying the palette."
      root.applyingMode = ""
    }
  }

  FileView {
    id: resultFile
    path: root.resultPath
    watchChanges: false
    printErrors: false
    onLoaded: root.handleApplyResult(text())
    onLoadFailed: function(error) {}
  }

  Column {
    id: mainColumn
    width: parent.width
    spacing: 10

    // Current wallpaper + live status.
    Item {
      width: parent.width
      height: 22

      Row {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: 7

        Image {
          anchors.verticalCenter: parent.verticalCenter
          width: 15
          height: 15
          source: Qt.resolvedUrl("palette-icon.svg")
          sourceSize.width: 30
          sourceSize.height: 30
          fillMode: Image.PreserveAspectFit
          smooth: true
          mipmap: true
        }

        Text {
          anchors.verticalCenter: parent.verticalCenter
          width: Math.min(implicitWidth, 360)
          textFormat: Text.PlainText
          text: root.wallpaperName !== ""
            ? "WALLPAPER · " + root.wallpaperName.toUpperCase()
            : "CURRENT WALLPAPER"
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 0.9
          elide: Text.ElideMiddle
        }
      }

      Text {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, 260)
        textFormat: Text.PlainText
        horizontalAlignment: Text.AlignRight
        text: {
          if (root.applyingMode !== "") {
            return "APPLYING " + root.modeOption(root.applyingMode).name + "…"
          }
          if (root.loading) return "READING PALETTE…"
          return "LIVE · ALL ELEMENTS"
        }
        color: root.applyingMode !== "" ? root.accent : root.faint
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 0.9
        elide: Text.ElideRight
      }
    }

    // Palette cards: 6 x 2 grid (extract modes + the fixed screenshot palettes).
    Grid {
      id: paletteGrid
      width: parent.width
      columns: 6
      spacing: 8

      Repeater {
        model: root.options
        delegate: Rectangle {
          id: card
          required property var modelData
          readonly property string mode: String(modelData.mode || "")
          readonly property bool selected: root.activeMode === mode && root.applyingMode === ""
          readonly property bool applying: root.applyingMode === mode
          readonly property bool busy: root.applyingMode !== "" || root.loading
          readonly property var swatches: root.swatchesFor(mode)
          readonly property bool disabled: busy && !applying
          width: Math.round((paletteGrid.width - paletteGrid.spacing * (paletteGrid.columns - 1))
            / paletteGrid.columns)
          height: 92
          radius: 12
          color: selected
            ? Util.alpha(root.accent, 0.14)
            : (hover.containsMouse && !busy
              ? Util.alpha(root.fg, 0.09)
              : Util.alpha(root.fg, 0.045))
          border.width: selected || applying ? 1.5 : 1
          border.color: selected || applying
            ? Util.alpha(root.accent, 0.72)
            : (hover.containsMouse && !busy
              ? Util.alpha(root.fg, 0.22)
              : Util.alpha(root.fg, 0.09))
          opacity: disabled ? 0.5 : 1
          scale: hover.containsMouse && !busy ? 1.012 : 1

          Behavior on color { ColorAnimation { duration: Style.duration(120) } }
          Behavior on border.color { ColorAnimation { duration: Style.duration(120) } }
          Behavior on opacity { NumberAnimation { duration: Style.duration(140) } }
          Behavior on scale { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }

          Rectangle {
            id: swatchStrip
            x: 12
            y: 11
            width: parent.width - 24
            height: 30
            radius: 7
            clip: true
            color: Util.alpha(root.fg, 0.08)
            border.width: 1
            border.color: Util.alpha(root.fg, 0.14)

            Row {
              anchors.fill: parent

              Repeater {
                model: 8
                delegate: Rectangle {
                  required property int index
                  width: swatchStrip.width / 8
                  height: swatchStrip.height
                  color: card.swatches.length > index
                    ? card.swatches[index]
                    : Util.alpha(root.fg, 0.10)
                  opacity: card.swatches.length > index ? 1 : 0.6
                  Behavior on color { ColorAnimation { duration: Style.duration(180) } }
                }
              }
            }
          }

          // Selection / applying badge over the swatch strip.
          Rectangle {
            visible: card.selected || card.applying
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.rightMargin: 7
            anchors.topMargin: 6
            width: 18
            height: 18
            radius: 9
            color: "#000000"
            border.width: 1
            border.color: Util.alpha(root.accent, 0.85)

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: card.applying ? "…" : "󰄬"
              color: root.accent
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
            }
          }

          Text {
            x: 10
            y: 51
            width: parent.width - 20
            textFormat: Text.PlainText
            text: card.modelData.name
            color: card.selected || card.applying ? root.accent : root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 0.7
            font.bold: true
            elide: Text.ElideRight
          }

          Text {
            x: 10
            y: 68
            width: parent.width - 20
            textFormat: Text.PlainText
            text: card.applying ? "Applying…" : String(card.modelData.caption || "")
            color: card.applying ? root.accent : root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight
          }

          MouseArea {
            id: hover
            anchors.fill: parent
            hoverEnabled: true
            enabled: !card.busy && root.ready
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: root.applyMode(card.mode)
          }
        }
      }
    }

    // Error / hint footer.
    Rectangle {
      visible: root.errorText !== ""
      width: parent.width
      height: visible ? errorText.implicitHeight + 16 : 0
      radius: 9
      color: Util.alpha(root.urgent, 0.12)
      border.width: 1
      border.color: Util.alpha(root.urgent, 0.38)

      Text {
        id: errorText
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        textFormat: Text.PlainText
        text: root.errorText
        color: root.urgent
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.Wrap
      }
    }

    Text {
      width: parent.width
      visible: root.errorText === "" && !root.loading
      textFormat: Text.PlainText
      text: "CHOOSE A COLOUR SCHEME · APPLIES IMMEDIATELY TO EVERY THEMED ELEMENT"
      color: root.faint
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.letterSpacing: 0.8
      elide: Text.ElideRight
    }
  }
}
