import QtQuick
import Quickshell
import Quickshell.Services.Pipewire
import qs.Commons
import qs.Commons as Commons

// Compact output-volume panel shown inside the island for the Audio chip.
Item {
  id: root

  property string fontFamily: Style.font.family
  property bool outputDropdownOpen: false

  readonly property var sink: Pipewire.defaultAudioSink
  readonly property var audio: sink && sink.audio ? sink.audio : null
  readonly property real volume: audio ? Math.max(0, Math.min(1, audio.volume)) : 0
  readonly property bool isMuted: audio ? audio.muted === true : false
  readonly property bool available: audio !== null
  readonly property string sinkLabel: {
    if (!sink) return "NO AUDIO OUTPUT"
    var label = sink.nickname || sink.description || sink.name || "OUTPUT"
    return String(label).toUpperCase()
  }
  readonly property var outputSinks: {
    var nodes = Pipewire.nodes ? Pipewire.nodes.values : []
    var list = []
    for (var i = 0; i < nodes.length; i++) {
      var node = nodes[i]
      if (!node || !node.isSink || node.isStream || !node.name) continue
      list.push(node)
    }
    list.sort(function(a, b) {
      return root.sinkLabelFor(a).localeCompare(root.sinkLabelFor(b))
    })
    return list
  }

  function sinkLabelFor(node) {
    if (!node) return "NO AUDIO OUTPUT"
    var label = node.nickname || node.description || node.name || "OUTPUT"
    return String(label).toUpperCase()
  }

  function setDefaultSink(node) {
    if (!node) return
    Pipewire.preferredDefaultAudioSink = node
    if (node.id !== undefined && node.name) {
      Quickshell.execDetached([
        "omarchy-audio-output-set-default",
        String(node.id),
        String(node.name)
      ])
    }
    root.outputDropdownOpen = false
  }

  readonly property var source: Pipewire.defaultAudioSource
  readonly property var inputAudio: source && source.audio ? source.audio : null
  readonly property real inputVolume: inputAudio ? Math.max(0, Math.min(1, inputAudio.volume)) : 0
  readonly property bool inputMuted: inputAudio ? inputAudio.muted === true : false
  readonly property bool inputAvailable: inputAudio !== null
  readonly property string sourceLabel: {
    if (!source) return "NO AUDIO INPUT"
    var label = source.nickname || source.description || source.name || "INPUT"
    return String(label).toUpperCase()
  }

  readonly property color fg: Commons.Color.popups.text
  readonly property color softInk: Util.alpha(Commons.Color.popups.text, 0.52)
  readonly property color accent: Commons.Color.accent

  implicitWidth: 688
  implicitHeight: columnsRow.implicitHeight

  function setFromX(x) {
    if (!root.audio) return
    var value = Math.max(0, Math.min(1, x / slider.width))
    root.audio.volume = value
  }

  function nudge(delta) {
    if (!root.audio) return
    root.audio.volume = Math.max(0, Math.min(1, root.volume + delta))
  }

  function setInputFromX(x) {
    if (!root.inputAudio) return
    root.inputAudio.volume = Math.max(0, Math.min(1, x / inputSlider.width))
  }

  function nudgeInput(delta) {
    if (!root.inputAudio) return
    root.inputAudio.volume = Math.max(0, Math.min(1, root.inputVolume + delta))
  }

  Row {
    id: columnsRow
    width: parent.width
    spacing: 16

    // Left: output volume
    Column {
      id: leftColumn
      width: 344
      spacing: 12

    // Headline: icon + output name + big percentage
    Item {
      width: parent.width
      height: 44

      Row {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: 10

        Rectangle {
          width: 38
          height: 38
          radius: 12
          color: Util.alpha(root.accent, 0.16)
          border.width: 1
          border.color: Util.alpha(root.accent, 0.35)
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.isMuted ? "󰝟" : (root.volume < 0.34 ? "󰕿" : (root.volume < 0.67 ? "󰖀" : "󰕾"))
            color: root.accent
            font.family: root.fontFamily
            font.pixelSize: Style.font.iconLarge
          }
        }

        Column {
          anchors.verticalCenter: parent.verticalCenter
          spacing: 2
          Text {
            textFormat: Text.PlainText
            text: "OUTPUT VOLUME"
            color: root.softInk
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 1.1
          }
          Text {
            textFormat: Text.PlainText
            text: root.sinkLabel
            color: root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            font.letterSpacing: 0.5
            elide: Text.ElideRight
            width: Math.min(implicitWidth, 196)
          }
        }
      }

      Text {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.available ? (root.isMuted ? "MUTED" : Math.round(root.volume * 100) + "%") : "—"
        color: root.isMuted ? root.softInk : root.fg
        font.family: root.fontFamily
        font.pixelSize: root.isMuted ? Style.font.subtitle : Style.font.display
        font.letterSpacing: root.isMuted ? 1.0 : -0.3
      }
    }

    // Slider
    Item {
      id: slider
      width: parent.width
      height: 26

      Rectangle {
        id: track
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: 8
        radius: 4
        color: Util.alpha(root.fg, 0.12)
      }

      Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, Math.min(slider.width, slider.width * root.volume))
        height: 8
        radius: 4
        color: root.isMuted ? Util.alpha(root.fg, 0.35) : root.accent

        Behavior on width { NumberAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic } }
      }

      Rectangle {
        id: knob
        anchors.verticalCenter: parent.verticalCenter
        x: Math.max(0, Math.min(slider.width - width, slider.width * root.volume - width / 2))
        width: 18
        height: 18
        radius: 9
        color: root.fg
        border.width: 3
        border.color: Util.alpha(root.accent, 0.95)
        scale: sliderArea.pressed ? 0.92 : (sliderArea.containsMouse ? 1.08 : 1.0)

        Behavior on scale { NumberAnimation { duration: Style.duration(130); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
      }

      MouseArea {
        id: sliderArea
        anchors.fill: parent
        anchors.topMargin: -6
        anchors.bottomMargin: -6
        hoverEnabled: true
        enabled: root.available
        cursorShape: Qt.PointingHandCursor
        preventStealing: true
        onPressed: function(mouse) { root.setFromX(mouse.x) }
        onPositionChanged: function(mouse) { if (pressed) root.setFromX(mouse.x) }
        onWheel: function(wheel) {
          root.nudge(wheel.angleDelta.y > 0 ? 0.05 : -0.05)
        }
      }
    }

    // Controls row
    Row {
      width: parent.width
      spacing: 8

      // Mute toggle
      Rectangle {
        width: (parent.width - parent.spacing) / 2
        height: 34
        radius: 10
        color: muteArea.containsMouse
          ? Util.alpha(root.fg, 0.12)
          : (root.isMuted ? Util.alpha(root.accent, 0.18) : Util.alpha(root.fg, 0.05))
        border.width: 1
        border.color: root.isMuted ? Util.alpha(root.accent, 0.55) : Util.alpha(root.fg, 0.12)

        Row {
          anchors.centerIn: parent
          spacing: 6
          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.isMuted ? "󰝟" : "󰕾"
            color: root.isMuted ? root.accent : root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
          }
          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.isMuted ? "UNMUTE" : "MUTE"
            color: root.isMuted ? root.accent : root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 1.0
          }
        }

        MouseArea {
          id: muteArea
          anchors.fill: parent
          hoverEnabled: true
          enabled: root.available
          cursorShape: Qt.PointingHandCursor
          onClicked: if (root.audio) root.audio.muted = !root.audio.muted
        }
        Behavior on color { ColorAnimation { duration: Style.duration(120) } }
      }

      // Quick volume steps
      Row {
        width: (parent.width - parent.spacing) / 2
        height: 34
        spacing: 2

        component StepButton: Rectangle {
          id: step
          property string label: ""
          signal stepped()
          width: (parent.width - parent.spacing) / 2
          height: 34
          radius: 10
          color: stepArea.containsMouse ? Util.alpha(root.fg, 0.10) : Util.alpha(root.fg, 0.04)
          border.width: 1
          border.color: Util.alpha(root.fg, 0.10)
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: step.label
            color: root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 0.8
          }
          MouseArea {
            id: stepArea
            anchors.fill: parent
            hoverEnabled: true
            enabled: root.available
            cursorShape: Qt.PointingHandCursor
            onClicked: step.stepped()
          }
        }

        StepButton { label: "− 5"; onStepped: root.nudge(-0.05) }
        StepButton { label: "+ 5"; onStepped: root.nudge(0.05) }
      }
    }

    // Output device selector
    Rectangle {
      id: outputSelector
      width: parent.width
      height: 40
      radius: 10
      color: outputSelectorArea.containsMouse
        ? Util.alpha(root.fg, 0.10)
        : Util.alpha(root.fg, 0.04)
      border.width: 1
      border.color: root.outputDropdownOpen
        ? Util.alpha(root.accent, 0.55)
        : Util.alpha(root.fg, 0.10)

      Behavior on color { ColorAnimation { duration: Style.duration(120) } }

      Text {
        id: outputSelectorLabel
        anchors.left: parent.left
        anchors.leftMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "OUTPUT"
        color: root.softInk
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 1.1
      }

      Text {
        anchors.left: outputSelectorLabel.right
        anchors.leftMargin: 10
        anchors.right: outputChevron.left
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.sinkLabel
        color: root.fg
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.letterSpacing: 0.5
        elide: Text.ElideRight
      }

      Text {
        id: outputChevron
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.outputDropdownOpen ? "▴" : "▾"
        color: root.softInk
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      MouseArea {
        id: outputSelectorArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.outputDropdownOpen = !root.outputDropdownOpen
      }
    }

    Rectangle {
      visible: root.outputDropdownOpen
      width: parent.width
      height: Math.min(168, Math.max(44, outputList.contentHeight + 8))
      radius: 10
      color: Util.alpha(root.fg, 0.06)
      border.width: 1
      border.color: Util.alpha(root.fg, 0.14)
      clip: true

      ListView {
        id: outputList
        anchors.fill: parent
        anchors.margins: 4
        spacing: 2
        clip: true
        model: root.outputSinks
        boundsBehavior: Flickable.StopAtBounds

        delegate: Rectangle {
          id: sinkRow
          required property var modelData
          readonly property bool isSelected: root.sink && sinkRow.modelData
            && String(root.sink.id) === String(sinkRow.modelData.id)
          width: outputList.width
          height: 30
          radius: 7
          color: sinkRowArea.containsMouse || isSelected
            ? Util.alpha(root.accent, 0.16)
            : "transparent"

          Text {
            anchors.left: parent.left
            anchors.leftMargin: 9
            anchors.right: parent.right
            anchors.rightMargin: 9
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.sinkLabelFor(sinkRow.modelData)
            color: sinkRow.isSelected ? root.accent : root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight
          }

          MouseArea {
            id: sinkRowArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.setDefaultSink(sinkRow.modelData)
          }
        }
      }
    }
    }

    // Right: microphone input
    Column {
      id: rightColumn
      width: parent.width - leftColumn.width - columnsRow.spacing
      spacing: 12

    // Microphone / input volume
    Column {
      width: parent.width
      spacing: 8

      Item {
        width: parent.width
        height: 46

        Rectangle {
          id: inputIconBox
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          width: 34
          height: 34
          radius: 10
          color: Util.alpha(root.accent, root.inputMuted ? 0.06 : 0.14)
          border.width: 1
          border.color: Util.alpha(root.accent, root.inputMuted ? 0.22 : 0.34)
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.inputMuted ? "󰍭" : "󰍬"
            color: root.inputMuted ? root.softInk : root.accent
            font.family: root.fontFamily
            font.pixelSize: Style.font.iconLarge
          }
        }

        Column {
          anchors.left: inputIconBox.right
          anchors.leftMargin: 10
          anchors.right: inputPercent.left
          anchors.rightMargin: 8
          anchors.verticalCenter: parent.verticalCenter
          spacing: 2
          Text {
            textFormat: Text.PlainText
            text: "INPUT VOLUME"
            color: root.softInk
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 1.1
          }
          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: root.sourceLabel
            color: root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            font.letterSpacing: 0.5
            elide: Text.ElideRight
          }
        }

        Text {
          id: inputPercent
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.inputAvailable ? (root.inputMuted ? "MUTED" : Math.round(root.inputVolume * 100) + "%") : "—"
          color: root.inputMuted ? root.softInk : root.fg
          font.family: root.fontFamily
          font.pixelSize: root.inputMuted ? Style.font.subtitle : Style.font.display
          font.letterSpacing: root.inputMuted ? 1.0 : -0.3
        }
      }

      Item {
        id: inputSlider
        width: parent.width
        height: 30
        opacity: root.inputAvailable ? 1 : 0.45

        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          width: parent.width
          height: 7
          radius: 3.5
          color: Util.alpha(root.fg, 0.12)
        }
        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          width: Math.max(0, Math.min(inputSlider.width, inputSlider.width * root.inputVolume))
          height: 7
          radius: 3.5
          color: root.inputMuted ? Util.alpha(root.fg, 0.35) : root.accent
          Behavior on width { NumberAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic } }
        }
        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          x: Math.max(0, Math.min(inputSlider.width - width, inputSlider.width * root.inputVolume - width / 2))
          width: 16
          height: 16
          radius: 8
          color: root.fg
          border.width: 3
          border.color: Util.alpha(root.accent, 0.95)
          scale: inputSliderArea.pressed ? 0.92 : (inputSliderArea.containsMouse ? 1.08 : 1.0)
          Behavior on scale { NumberAnimation { duration: Style.duration(130); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
        }

        MouseArea {
          id: inputSliderArea
          anchors.fill: parent
          anchors.topMargin: -6
          anchors.bottomMargin: -6
          hoverEnabled: true
          enabled: root.inputAvailable
          cursorShape: Qt.PointingHandCursor
          preventStealing: true
          onPressed: function(mouse) { root.setInputFromX(mouse.x) }
          onPositionChanged: function(mouse) { if (pressed) root.setInputFromX(mouse.x) }
          onWheel: function(wheel) {
            root.nudgeInput(wheel.angleDelta.y > 0 ? 0.05 : -0.05)
          }
        }
      }

      Rectangle {
        width: parent.width
        height: 40
        radius: 9
        color: inputMuteArea.containsMouse
          ? Util.alpha(root.fg, 0.12)
          : (root.inputMuted ? Util.alpha(root.accent, 0.18) : Util.alpha(root.fg, 0.05))
        border.width: 1
        border.color: root.inputMuted ? Util.alpha(root.accent, 0.55) : Util.alpha(root.fg, 0.12)

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: root.inputMuted ? "UNMUTE MIC" : "MUTE MIC"
          color: root.inputMuted ? root.accent : root.fg
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 1.0
        }

        MouseArea {
          id: inputMuteArea
          anchors.fill: parent
          hoverEnabled: true
          enabled: root.inputAvailable
          cursorShape: Qt.PointingHandCursor
          onClicked: if (root.inputAudio) root.inputAudio.muted = !root.inputAudio.muted
        }
        Behavior on color { ColorAnimation { duration: Style.duration(120) } }
      }
    }
    }
  }
}
