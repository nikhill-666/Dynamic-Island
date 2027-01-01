import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// A keyboard-summoned colour picker for the bar's text. The 16 entries are the
// active theme's ANSI palette, read from the staged colors.toml, so they follow
// every theme switch. Picking one writes `[bar] text` to the machine-level
// ~/.config/omarchy/shell.toml, which the shell watches and layers over the
// theme's shell.toml. "Theme default" removes that key again.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool opened: false

  readonly property string home: Quickshell.env("HOME")
  readonly property string colorsPath: home + "/.local/state/omarchy/current/theme/colors.toml"
  readonly property string userShellPath: home + "/.config/omarchy/shell.toml"

  property string colorsRaw: ""
  property string userShellRaw: ""
  property string overrideColor: ""

  readonly property var palette: buildPalette()
  readonly property string selectedHex: overrideColor ? overrideColor.toLowerCase() : ""
  readonly property color previewColor: overrideColor !== "" ? overrideColor : Commons.Color.bar.text

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function open(payloadJson) {
    colorsFile.reload()
    userShellFile.reload()
    root.opened = true
    Qt.callLater(function() { keys.forceActiveFocus() })
  }

  function close() {
    root.opened = false
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open("")
  }

  // ---- palette -----------------------------------------------------------
  // Map the named colors.toml roles onto the terminal's 16 ANSI slots, the
  // same mapping omarchy-theme-set emits to alacritty.toml.
  function buildPalette() {
    var map = {}
    var lines = String(root.colorsRaw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var match = lines[i].match(/^\s*([A-Za-z0-9_-]+)\s*=\s*["']?(#[0-9A-Fa-f]{6})/)
      if (match) map[match[1]] = match[2].toLowerCase()
    }

    var slots = [
      ["background", "colour.black"],
      ["red", "colour.red"],
      ["green", "colour.green"],
      ["yellow", "colour.yellow"],
      ["blue", "colour.blue"],
      ["magenta", "colour.magenta"],
      ["cyan", "colour.cyan"],
      ["foreground", "colour.white"],
      ["muted", "colour.brightBlack"],
      ["bright_red", "colour.brightRed"],
      ["bright_green", "colour.brightGreen"],
      ["bright_yellow", "colour.brightYellow"],
      ["bright_blue", "colour.brightBlue"],
      ["bright_magenta", "colour.brightMagenta"],
      ["bright_cyan", "colour.brightCyan"],
      ["bright_foreground", "colour.brightWhite"]
    ]

    var out = []
    for (var j = 0; j < slots.length; j++) {
      var key = slots[j][0]
      if (map[key]) out.push({ name: slots[j][1], hex: map[key] })
    }

    // Older themes may only carry color0..color15.
    if (out.length === 0) {
      for (var k = 0; k < 16; k++) {
        if (map["color" + k]) out.push({ name: "Colour " + k, hex: map["color" + k] })
      }
    }
    return out
  }

  // ---- shell.toml --------------------------------------------------------
  function readBarText(raw) {
    var lines = String(raw || "").split("\n")
    var section = ""
    for (var i = 0; i < lines.length; i++) {
      var header = lines[i].match(/^\s*\[([^\]]+)\]\s*(?:#.*)?$/)
      if (header) { section = header[1].trim(); continue }
      if (section !== "bar") continue
      var kv = lines[i].match(/^\s*text\s*=\s*["']?(#[0-9A-Fa-f]{6})/)
      if (kv) return kv[1].toLowerCase()
    }
    return ""
  }

  function withBarText(raw, hex) {
    var lines = String(raw || "").replace(/\s+$/, "").split("\n")
    if (lines.length === 1 && lines[0] === "") lines = []
    var section = ""
    var barHeader = -1
    var keyLine = -1
    for (var i = 0; i < lines.length; i++) {
      var header = lines[i].match(/^\s*\[([^\]]+)\]\s*(?:#.*)?$/)
      if (header) {
        section = header[1].trim()
        if (section === "bar" && barHeader < 0) barHeader = i
        continue
      }
      if (section === "bar" && /^\s*text\s*=/.test(lines[i])) { keyLine = i; break }
    }

    var entry = 'text = "' + hex + '"'
    if (keyLine >= 0) lines[keyLine] = entry
    else if (barHeader >= 0) lines.splice(barHeader + 1, 0, entry)
    else {
      if (lines.length > 0) lines.push("")
      lines.push("[bar]", entry)
    }
    return lines.join("\n") + "\n"
  }

  function withoutBarText(raw) {
    var lines = String(raw || "").split("\n")
    var section = ""
    var out = []
    var barHeader = -1
    var barHasKey = false
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i]
      var header = line.match(/^\s*\[([^\]]+)\]\s*(?:#.*)?$/)
      if (header) {
        // Drop a [bar] table that is left with no keys of its own.
        if (barHeader >= 0 && !barHasKey) out.splice(barHeader, 1)
        section = header[1].trim()
        barHeader = -1
        barHasKey = false
        if (section === "bar") barHeader = out.length
        out.push(line)
        continue
      }
      if (section === "bar") {
        if (/^\s*text\s*=/.test(line)) continue
        var trimmed = line.trim()
        if (trimmed !== "" && trimmed.charAt(0) !== "#") barHasKey = true
      }
      out.push(line)
    }
    if (barHeader >= 0 && !barHasKey) out.splice(barHeader, 1)
    return out.join("\n").replace(/\s+$/, "") + "\n"
  }

  function applyColor(hex) {
    var value = String(hex || "").toLowerCase()
    if (!/^#[0-9a-f]{6}$/.test(value)) return "error"
    var source = userShellFile.text() || root.userShellRaw
    userShellFile.setText(root.withBarText(source, value))
    root.overrideColor = value
    return "ok"
  }

  function resetColor() {
    var source = userShellFile.text() || root.userShellRaw
    if (source !== "") userShellFile.setText(root.withoutBarText(source))
    root.overrideColor = ""
    return "ok"
  }

  IpcHandler {
    target: "nik.bar-colors"

    function show(): void { root.open("") }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function pick(hex: string): string { return root.applyColor(hex) }
    function reset(): string { return root.resetColor() }
    function status(): string {
      return JSON.stringify({
        opened: root.opened,
        override: root.overrideColor,
        colors: root.palette.length
      })
    }
  }

  FileView {
    id: colorsFile
    path: root.colorsPath
    watchChanges: true
    printErrors: false
    onLoaded: root.colorsRaw = text()
    onFileChanged: reload()
    onLoadFailed: root.colorsRaw = ""
  }

  FileView {
    id: userShellFile
    path: root.userShellPath
    watchChanges: true
    printErrors: false
    onLoaded: {
      root.userShellRaw = text()
      root.overrideColor = root.readBarText(text())
    }
    onFileChanged: reload()
    onLoadFailed: {
      root.userShellRaw = ""
      root.overrideColor = ""
    }
  }

  // ---- UI ---------------------------------------------------------------
  PanelWindow {
    id: window
    visible: root.opened
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "nik-bar-colors"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    // No screen-wide scrim: the picker floats over the desktop, and a click
    // outside it still closes it.
    MouseArea {
      anchors.fill: parent
      onClicked: root.close()
    }

    FocusScope {
      id: keys
      anchors.fill: parent
      focus: root.opened
      Keys.onEscapePressed: root.close()

      Rectangle {
        id: card
        anchors.centerIn: parent
        width: Math.min(parent.width - Style.space(48), Style.space(620))
        implicitHeight: content.implicitHeight + Style.space(36)
        radius: Style.space(12)
        color: Commons.Color.popups.background
        border.width: 1
        border.color: Commons.Color.popups.border

        // Swallow clicks on the card so the scrim's close handler does not fire.
        MouseArea { anchors.fill: parent }

        Column {
          id: content
          anchors {
            top: parent.top
            left: parent.left
            right: parent.right
            margins: Style.space(18)
          }
          spacing: Style.space(12)

          Column {
            width: parent.width
            spacing: Style.space(2)
            Text {
              textFormat: Text.PlainText
              text: strings.t("title")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.title
              font.bold: true
            }
            Text {
              textFormat: Text.PlainText
              text: strings.t("subtitle")
              color: Commons.Util.alpha(Commons.Color.popups.text, 0.65)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
          }

          Rectangle {
            width: parent.width
            height: Style.space(40)
            radius: Style.space(7)
            color: Commons.Color.background
            border.width: 1
            border.color: Commons.Util.alpha(Commons.Color.foreground, 0.14)

            Row {
              anchors.centerIn: parent
              spacing: Style.space(12)
              Text {
                textFormat: Text.PlainText
                text: strings.t("preview.text")
                color: root.previewColor
                font.family: Style.font.family
                font.pixelSize: Style.font.body
                font.bold: true
              }
              Text {
                textFormat: Text.PlainText
                text: strings.t("preview.meta")
                color: root.previewColor
                font.family: Style.font.family
                font.pixelSize: Style.font.body
              }
            }
          }

          Text {
            width: parent.width
            visible: root.palette.length === 0
            textFormat: Text.PlainText
            text: strings.t("empty")
            color: Commons.Util.alpha(Commons.Color.popups.text, 0.65)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }

          Grid {
            id: grid
            width: parent.width
            visible: root.palette.length > 0
            columns: 4
            spacing: Style.space(8)

            Repeater {
              model: root.palette
              delegate: Rectangle {
                id: swatch
                required property var modelData

                readonly property bool chosen: root.selectedHex === swatch.modelData.hex

                width: (grid.width - grid.spacing * (grid.columns - 1)) / grid.columns
                height: Style.space(46)
                radius: Style.space(7)
                color: mouse.containsMouse ? Commons.Util.alpha(Commons.Color.foreground, 0.07) : "transparent"
                border.width: swatch.chosen ? 1 : 0
                border.color: Commons.Color.accent

                MouseArea {
                  id: mouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.applyColor(swatch.modelData.hex)
                }

                Row {
                  anchors.fill: parent
                  anchors.margins: Style.space(6)
                  spacing: Style.space(7)

                  Rectangle {
                    width: Style.space(24)
                    height: width
                    radius: Style.space(5)
                    anchors.verticalCenter: parent.verticalCenter
                    color: swatch.modelData.hex
                    border.width: 1
                    border.color: Commons.Util.alpha(Commons.Color.background, 0.35)
                  }

                  Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 0
                    Text {
                      width: Math.max(Style.space(20), swatch.width - Style.space(46))
                      textFormat: Text.PlainText
                      text: strings.t(swatch.modelData.name)
                      color: Commons.Color.popups.text
                      font.family: Style.font.family
                      font.pixelSize: Style.font.bodySmall
                      elide: Text.ElideRight
                    }
                    Text {
                      textFormat: Text.PlainText
                      text: swatch.modelData.hex
                      color: Commons.Util.alpha(Commons.Color.popups.text, 0.55)
                      font.family: Style.font.family
                      font.pixelSize: Style.font.caption
                    }
                  }
                }
              }
            }
          }

          Row {
            id: footer
            width: parent.width
            spacing: Style.space(8)

            Text {
              width: footer.width - resetText.implicitWidth - footer.spacing
              textFormat: Text.PlainText
              text: strings.t("footer")
              color: Commons.Util.alpha(Commons.Color.popups.text, 0.55)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }

            Text {
              id: resetText
              textFormat: Text.PlainText
              text: strings.t("reset")
              color: resetMouse.containsMouse ? Commons.Color.accent : Commons.Util.alpha(Commons.Color.popups.text, 0.8)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.underline: resetMouse.containsMouse
              opacity: root.overrideColor !== "" ? 1 : 0.45

              MouseArea {
                id: resetMouse
                anchors.fill: parent
                anchors.margins: -Style.space(4)
                hoverEnabled: true
                enabled: root.overrideColor !== ""
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: root.resetColor()
              }
            }
          }
        }
      }
    }
  }
}
