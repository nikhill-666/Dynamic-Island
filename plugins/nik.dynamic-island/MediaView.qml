import QtQuick
import QtQuick.Effects
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Inline media panel: album art, now-playing metadata, seekable progress and
// transport controls, backed live by the island's MediaController (MPRIS).
Item {
  id: root

  property bool active: false
  property var controller: null
  property string fontFamily: Style.font.family
  property bool showDividers: true
  property bool pinned: false
  property bool glitchEffects: true
  property bool glitchOn: true
  property int tick: 0
  signal pinToggled()

  readonly property var player: controller ? controller.activePlayer : null
  readonly property bool hasMedia: controller ? controller.hasMedia : false
  readonly property bool isPlaying: controller ? controller.isPlaying : false
  readonly property bool isMusic: controller ? controller.isMusic === true : false
  readonly property string title: controller ? String(controller.title || "") : ""
  readonly property string artist: controller ? String(controller.artist || "") : ""
  readonly property string album: controller ? String(controller.album || "") : ""
  readonly property string artUrl: controller ? String(controller.artUrl || "") : ""
  readonly property string identity: {
    if (!controller) return ""
    var id = String(controller.identity || "").trim()
    return id === "" ? "MEDIA" : id.toUpperCase()
  }
  readonly property string statusText: isPlaying ? "PLAYING" : "PAUSED"
  readonly property real lengthValue: {
    if (!controller) return 0
    var len = Number(controller.length)
    return isFinite(len) && len > 0 ? len : 0
  }
  readonly property real positionValue: {
    var _ = tick
    if (!controller) return 0
    var pos = Number(controller.position)
    if (!isFinite(pos) || pos < 0) return 0
    return lengthValue > 0 ? Math.min(pos, lengthValue) : pos
  }
  readonly property real progress: lengthValue > 0
    ? Math.max(0, Math.min(1, positionValue / lengthValue)) : 0
  readonly property var sourcePlayers: controller && Array.isArray(controller.sourcePlayers)
    ? controller.sourcePlayers : []
  readonly property int cavaBandCount: 32
  readonly property var cavaBars: controller && Array.isArray(controller.cavaBars)
    ? controller.cavaBars : []

  readonly property color fg: Commons.Color.popups.text
  readonly property color muted: Util.alpha(Commons.Color.popups.text, 0.52)
  readonly property color faint: Util.alpha(Commons.Color.popups.text, 0.28)
  readonly property color accent: Commons.Color.accent
  readonly property color artFallbackTop: Util.alpha(Commons.Color.accent, 0.28)
  readonly property color artFallbackBottom: Util.alpha(Commons.Color.popups.text, 0.06)

  readonly property bool vinylShouldShow: root.active && root.isPlaying && root.isMusic
  readonly property real vinylProgress: Math.max(0, Math.min(1, root.vinylReveal))
  readonly property int vinylSize: 128
  readonly property int vinylExpose: 84
  property bool vinylOpen: false
  property real vinylReveal: 0
  property real spinAngle: 0

  implicitWidth: 688
  implicitHeight: hasMedia ? contentColumn.implicitHeight : emptyColumn.implicitHeight

  onActiveChanged: {
    if (active) root.tick++
    root.syncVinyl()
  }
  onVinylShouldShowChanged: root.syncVinyl()
  Component.onCompleted: root.syncVinyl()

  Timer {
    interval: 500
    repeat: true
    running: root.active && root.isPlaying
    onTriggered: root.tick++
  }

  function formatTime(seconds) {
    var n = Number(seconds)
    if (!isFinite(n) || n < 0) return "0:00"
    var total = Math.floor(n)
    var m = Math.floor(total / 60)
    var s = total % 60
    return m + ":" + (s < 10 ? "0" : "") + s
  }

  function rgbaString(color, alpha) {
    return "rgba(" + Math.round(color.r * 255) + "," + Math.round(color.g * 255)
      + "," + Math.round(color.b * 255) + "," + alpha + ")"
  }

  function syncVinyl() {
    var shouldOpen = root.vinylShouldShow
    if (shouldOpen === root.vinylOpen) return
    root.vinylOpen = shouldOpen
    vinylAnim.stop()
    vinylAnim.from = root.vinylReveal
    vinylAnim.to = shouldOpen ? 1 : 0
    if (shouldOpen) {
      vinylAnim.duration = 360
      vinylAnim.easing.type = Easing.OutBack
      vinylAnim.easing.overshoot = 1.7
    } else {
      vinylAnim.duration = 300
      vinylAnim.easing.type = Easing.InBack
      vinylAnim.easing.overshoot = 1.6
    }
    vinylAnim.start()
  }

  function seekFromX(x) {
    if (!root.controller || !root.controller.canSeek || root.lengthValue <= 0) return
    var frac = Math.max(0, Math.min(1, x / progressTrack.width))
    root.controller.seekTo(frac * root.lengthValue)
    root.tick++
  }

  NumberAnimation {
    id: vinylAnim
    target: root
    property: "vinylReveal"
    duration: 360
    easing.type: Easing.OutBack
    easing.overshoot: 1.7
  }

  // 16ms tick keeps the vinyl rotation smooth (about 8s per revolution).
  Timer {
    interval: 16
    repeat: true
    running: root.active && root.isPlaying && root.isMusic && root.vinylReveal > 0.001
    onTriggered: root.spinAngle = (root.spinAngle + 0.72) % 360
  }

  Connections {
    target: root.controller
    ignoreUnknownSignals: true
    function onActivePlayerChanged() { root.tick++ }
    function onIsPlayingChanged() { root.tick++ }
  }

  // Pin toggle: keeps the expanded pill and media panel open on mouse out.
  Rectangle {
    id: pinButton
    anchors.top: parent.top
    anchors.right: parent.right
    z: 5
    width: 30
    height: 30
    radius: 9
    color: root.pinned
      ? Util.alpha(root.accent, 0.16)
      : (pinArea.containsMouse ? Util.alpha(root.fg, 0.10) : Util.alpha(root.fg, 0.04))
    border.width: 1
    border.color: root.pinned
      ? Util.alpha(root.accent, 0.45)
      : (pinArea.containsMouse ? Util.alpha(root.fg, 0.22) : Util.alpha(root.fg, 0.08))
    scale: pinArea.pressed ? 0.92 : (pinArea.containsMouse ? 1.05 : 1.0)

    Behavior on color { ColorAnimation { duration: Style.duration(120) } }
    Behavior on border.color { ColorAnimation { duration: Style.duration(120) } }
    Behavior on scale {
      NumberAnimation { duration: Style.duration(130); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: "󰐃"
      color: root.pinned
        ? root.accent
        : (pinArea.containsMouse ? root.fg : root.muted)
      font.family: root.fontFamily
      font.pixelSize: Style.font.title
    }

    MouseArea {
      id: pinArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.pinToggled()
    }
  }

  // Glitch toggle: sustained RGB ghosting/jitter on the playing media panel.
  Rectangle {
    id: glitchButton
    anchors.top: parent.top
    anchors.right: pinButton.left
    anchors.rightMargin: 6
    z: 5
    visible: root.glitchEffects
    width: 30
    height: 30
    radius: 9
    color: root.glitchOn
      ? Util.alpha(root.accent, root.isPlaying ? 0.16 : 0.10)
      : (glitchArea.containsMouse ? Util.alpha(root.fg, 0.10) : Util.alpha(root.fg, 0.04))
    border.width: 1
    border.color: root.glitchOn
      ? Util.alpha(root.accent, root.isPlaying ? 0.55 : 0.32)
      : (glitchArea.containsMouse ? Util.alpha(root.fg, 0.22) : Util.alpha(root.fg, 0.08))
    scale: glitchArea.pressed ? 0.92 : (glitchArea.containsMouse ? 1.05 : 1.0)

    Behavior on color { ColorAnimation { duration: Style.duration(120) } }
    Behavior on border.color { ColorAnimation { duration: Style.duration(120) } }
    Behavior on scale {
      NumberAnimation { duration: Style.duration(130); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: "\u{F0E7}"
      color: root.glitchOn
        ? root.accent
        : (glitchArea.containsMouse ? root.fg : root.muted)
      font.family: root.fontFamily
      font.pixelSize: Style.font.title
    }

    MouseArea {
      id: glitchArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.glitchOn = !root.glitchOn
    }
  }

  component TransportButton: Item {
    id: btn
    property string glyph: ""
    property bool primary: false
    property bool available: true
    signal clicked()

    width: primary ? 54 : 42
    height: primary ? 54 : 42
    opacity: available ? 1.0 : 0.42

    readonly property bool hover: btnArea.containsMouse

    Item {
      id: glow
      anchors.centerIn: parent
      width: parent.width + 26
      height: parent.height + 26
      visible: btn.primary && btn.available && root.isPlaying
      opacity: visible ? 1 : 0
      layer.enabled: visible
      layer.smooth: true
      layer.effect: MultiEffect {
        blurEnabled: true
        blur: 0.9
        blurMax: 24
      }
      Rectangle {
        anchors.fill: parent
        anchors.margins: 13
        radius: height / 2
        color: Util.alpha(root.accent, 0.42)
      }
      Behavior on opacity { NumberAnimation { duration: Style.duration(180) } }
    }

    Rectangle {
      id: face
      anchors.fill: parent
      radius: width / 2
      color: btn.primary
        ? (btn.available ? root.accent : Util.alpha(root.fg, 0.14))
        : (btn.hover
          ? Util.alpha(root.fg, 0.13)
          : Util.alpha(root.fg, 0.05))
      border.width: btn.primary ? 0 : 1
      border.color: btn.hover
        ? Util.alpha(root.fg, 0.22)
        : Util.alpha(root.fg, 0.10)
      scale: btnArea.pressed ? 0.94 : (btn.hover && btn.available ? 1.05 : 1.0)

      Behavior on scale {
        NumberAnimation { duration: Style.duration(130); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
      }
      Behavior on color { ColorAnimation { duration: Style.duration(120) } }

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: btn.glyph
        color: btn.primary ? Commons.Color.background : root.fg
        font.family: root.fontFamily
        font.pixelSize: btn.primary ? Style.font.iconLarge : Style.font.title
      }
    }

    MouseArea {
      id: btnArea
      anchors.fill: parent
      hoverEnabled: true
      enabled: btn.available
      cursorShape: btn.available ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: btn.clicked()
    }
  }

  // Playing panels get a continuous RGB-split ghosting/jitter pass under the
  // global glitch setting, controlled by the panel's glitch toggle.
  GlitchFrame {
    id: panelGlitch
    anchors.fill: parent
    enabled: root.glitchEffects
    active: root.active
    continuous: root.isPlaying && root.glitchOn
    continuousEnergy: 0.52

  // ---- empty state -------------------------------------------------------
  Column {
    id: emptyColumn
    visible: !root.hasMedia
    width: parent.width
    spacing: 10

    Item {
      width: parent.width
      height: 92
      Rectangle {
        anchors.centerIn: parent
        width: 76
        height: 76
        radius: 22
        color: Util.alpha(root.fg, 0.05)
        border.width: 1
        border.color: Util.alpha(root.fg, 0.10)
        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: "󰝚"
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.display
        }
      }
    }

    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      textFormat: Text.PlainText
      text: "NOTHING PLAYING"
      color: root.fg
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.letterSpacing: 1.2
    }

    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      textFormat: Text.PlainText
      text: "Start music or video to control it here."
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }
  }

  // ---- now playing -------------------------------------------------------
  Column {
    id: contentColumn
    visible: root.hasMedia
    width: parent.width
    spacing: 14

    Row {
      width: parent.width
      spacing: 14

      // Album art sleeve, with a spinning vinyl record sliding out of its
      // right edge while music is playing.
      Item {
        id: artStage
        width: artFrame.width + root.vinylExpose * root.vinylProgress
        height: artFrame.height

        Item {
          id: vinylDisc
          x: artStage.width - width
          y: Math.round((artStage.height - height) / 2)
          width: root.vinylSize
          height: root.vinylSize
          z: 0
          visible: root.vinylReveal > 0.001
          opacity: Math.max(0, Math.min(1, root.vinylReveal * 1.5))
          scale: Math.max(0, root.vinylReveal)
          rotation: root.spinAngle
          transformOrigin: Item.Center

          Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: "#070707"
          }

          Canvas {
            id: vinylGrooves
            anchors.fill: parent
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
              var ctx = getContext("2d")
              var w = width
              var h = height
              ctx.clearRect(0, 0, w, h)
              var cx = w / 2
              var cy = h / 2
              var r = Math.min(w, h) / 2 - 1.5
              if (r <= 0) return
              for (var i = 0; i < 9; i++) {
                var rr = r * (0.38 + i * 0.072)
                ctx.beginPath()
                ctx.arc(cx, cy, rr, 0, Math.PI * 2)
                ctx.lineWidth = i % 2 === 0 ? 1.0 : 0.7
                ctx.strokeStyle = root.rgbaString(root.fg, 0.10 - i * 0.006)
                ctx.stroke()
              }
              ctx.beginPath()
              ctx.arc(cx, cy, r * 0.97, 0, Math.PI * 2)
              ctx.lineWidth = 1
              ctx.strokeStyle = root.rgbaString(root.accent, 0.20)
              ctx.stroke()
            }
          }

          Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: "transparent"
            border.width: 1
            border.color: Util.alpha(root.fg, 0.20)
          }

          // Small highlight speck so the spin reads even on dark album labels.
          Rectangle {
            x: parent.width * 0.16
            y: parent.height * 0.25
            width: 4
            height: 4
            radius: 2
            color: Util.alpha(root.fg, 0.42)
          }

          // Album art centre label.
          Rectangle {
            id: vinylLabel
            anchors.centerIn: parent
            width: Math.round(parent.width * 0.52)
            height: width
            radius: width / 2
            clip: true
            color: "transparent"
            border.width: 1
            border.color: Util.alpha(root.accent, 0.45)

            Item {
              id: vinylLabelContent
              anchors.fill: parent
              anchors.margins: 1
              layer.enabled: true
              layer.smooth: true
              layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: vinylLabelMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1.0
              }

              Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                  GradientStop { position: 0.0; color: Util.alpha(root.accent, 0.34) }
                  GradientStop { position: 1.0; color: Util.alpha(root.fg, 0.06) }
                }
              }

              Text {
                anchors.centerIn: parent
                visible: vinylArtImage.status !== Image.Ready
                textFormat: Text.PlainText
                text: "󰝚"
                color: Util.alpha(root.fg, 0.72)
                font.family: root.fontFamily
                font.pixelSize: Style.font.title
              }

              SizedImage {
                id: vinylArtImage
                anchors.fill: parent
                crop: true
                cache: false
                asynchronous: true
                url: root.active && root.artUrl !== "" ? root.artUrl : ""
                visible: status === Image.Ready
              }
            }

            Rectangle {
              id: vinylLabelMask
              anchors.fill: parent
              visible: false
              layer.enabled: true
              radius: width / 2
              color: "black"
            }
          }
        }

        Rectangle {
          id: artFrame
          x: 0
          y: 0
          width: 132
          height: 132
          radius: 16
          clip: true
          color: "#000000"
          z: 1

          Rectangle {
            anchors.fill: parent
            radius: parent.radius
            gradient: Gradient {
              GradientStop { position: 0.0; color: root.artFallbackTop }
              GradientStop { position: 1.0; color: root.artFallbackBottom }
            }
          }

          Text {
            anchors.centerIn: parent
            visible: artImage.status !== Image.Ready
            textFormat: Text.PlainText
            text: "󰝚"
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.displayLarge
          }

          SizedImage {
            id: artImage
            anchors.fill: parent
            crop: true
            cache: false
            asynchronous: true
            url: root.active && root.artUrl !== "" ? root.artUrl : ""
            visible: status === Image.Ready
          }
        }
      }

      // Track metadata
      Column {
        width: parent.width - artStage.width - 14
        anchors.verticalCenter: parent.verticalCenter
        spacing: 5

        Row {
          width: parent.width
          spacing: 6

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.identity
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 1.0
            elide: Text.ElideRight
            width: Math.min(implicitWidth, parent.width - statusPill.width - 6)
          }

          Rectangle {
            id: statusPill
            anchors.verticalCenter: parent.verticalCenter
            width: statusText.implicitWidth + 12
            height: 17
            radius: 8
            color: root.isPlaying
              ? Util.alpha(root.accent, 0.18)
              : Util.alpha(root.fg, 0.07)
            border.width: 1
            border.color: root.isPlaying
              ? Util.alpha(root.accent, 0.45)
              : Util.alpha(root.fg, 0.12)
            Text {
              id: statusText
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: root.statusText
              color: root.isPlaying ? root.accent : root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 0.7
            }
          }
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: root.title !== "" ? root.title : "Untitled"
          color: root.fg
          font.family: root.fontFamily
          font.pixelSize: Style.font.subtitle
          font.bold: true
          wrapMode: Text.WordWrap
          maximumLineCount: 2
          elide: Text.ElideRight
          lineHeight: 1.05
        }

        Text {
          width: parent.width
          visible: text !== ""
          textFormat: Text.PlainText
          text: root.artist
          color: Util.alpha(root.fg, 0.78)
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          elide: Text.ElideRight
        }

        Text {
          width: parent.width
          visible: text !== ""
          textFormat: Text.PlainText
          text: root.album
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }
    }

    // 32-band cava visualizer, sitting above the progress bar. Faded so it
    // reads as ambient detail behind the transport controls.
    Item {
      id: cavaStrip
      width: parent.width
      height: 36
      opacity: root.isPlaying ? 0.36 : 0.16

      readonly property real gap: 4
      readonly property real barWidth: (width - gap * (root.cavaBandCount - 1)) / root.cavaBandCount

      Repeater {
        model: root.cavaBandCount

        Rectangle {
          required property int index
          readonly property real level: Math.max(0, Math.min(100,
            Number(root.cavaBars[index] || 0)))
          x: index * (cavaStrip.barWidth + cavaStrip.gap)
          anchors.bottom: parent.bottom
          width: cavaStrip.barWidth
          height: Math.max(2, Math.round(cavaStrip.height * level / 100))
          radius: 2
          color: root.isPlaying ? root.accent : root.muted
          Behavior on height {
            NumberAnimation { duration: 70; easing.type: Easing.OutQuad }
          }
        }
      }
    }

    // Progress
    Column {
      width: parent.width
      spacing: 6

      Item {
        id: progressTrack
        width: parent.width
        height: 20

        Rectangle {
          id: progressBar
          anchors.verticalCenter: parent.verticalCenter
          width: parent.width
          height: 6
          radius: 3
          color: Util.alpha(root.fg, 0.13)

          Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: Math.max(0, parent.width * root.progress)
            radius: parent.radius
            color: root.isPlaying ? root.accent : Util.alpha(root.fg, 0.45)
            Behavior on width { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
          }

          Rectangle {
            visible: root.controller && root.controller.canSeek && root.lengthValue > 0
            anchors.verticalCenter: parent.verticalCenter
            x: Math.max(0, Math.min(progressBar.width - width, progressBar.width * root.progress - width / 2))
            width: 12
            height: 12
            radius: 6
            color: root.fg
            border.width: 2
            border.color: root.accent
            scale: seekArea.pressed ? 0.88 : (seekArea.containsMouse ? 1.12 : 1.0)
            Behavior on scale { NumberAnimation { duration: Style.duration(110) } }
          }
        }

        MouseArea {
          id: seekArea
          anchors.fill: parent
          hoverEnabled: true
          enabled: !!root.controller && root.controller.canSeek && root.lengthValue > 0
          preventStealing: true
          cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
          onPressed: function(mouse) { root.seekFromX(mouse.x) }
          onPositionChanged: function(mouse) { if (pressed) root.seekFromX(mouse.x) }
        }
      }

      Item {
        width: parent.width
        height: 16
        Text {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.formatTime(root.positionValue)
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }
        Text {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.lengthValue > 0 ? root.formatTime(root.lengthValue) : "—"
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }
      }
    }

    // Transport controls
    Row {
      anchors.horizontalCenter: parent.horizontalCenter
      spacing: 14
      LayoutMirroring.enabled: false
      LayoutMirroring.childrenInherit: true

      TransportButton {
        glyph: "󰒮"
        available: !!root.controller && root.controller.canGoPrevious
        onClicked: if (root.controller) root.controller.previous()
      }

      TransportButton {
        glyph: root.isPlaying ? "󰏤" : "󰐊"
        primary: true
        available: !!root.controller && root.controller.canTogglePlaying
        onClicked: if (root.controller) root.controller.playPause()
      }

      TransportButton {
        glyph: "󰒭"
        available: !!root.controller && root.controller.canGoNext
        onClicked: if (root.controller) root.controller.next()
      }
    }

    // Sources
    Rectangle {
      visible: root.sourcePlayers.length > 1 && root.showDividers
      width: parent.width
      height: 1
      color: Util.alpha(root.fg, 0.10)
    }

    Column {
      visible: root.sourcePlayers.length > 1
      width: parent.width
      spacing: 6

      Text {
        textFormat: Text.PlainText
        text: "SOURCE"
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 1.1
      }

      Repeater {
        model: root.sourcePlayers

        Rectangle {
          id: sourceRow
          required property var modelData
          readonly property var sourcePlayer: modelData
          readonly property bool selected: root.controller && root.player
            && root.controller.playerKey(root.player) === root.controller.playerKey(sourcePlayer)
          readonly property string sourceTitle: sourcePlayer
            ? (sourcePlayer.trackTitle || sourcePlayer.identity || sourcePlayer.desktopEntry || "MEDIA")
            : "MEDIA"
          readonly property string sourceDetail: sourcePlayer && sourcePlayer.trackArtist
            ? sourcePlayer.trackArtist : ""

          width: parent.width
          height: sourceInner.implicitHeight + 14
          radius: 10
          color: selected
            ? Util.alpha(root.accent, 0.16)
            : (sourceArea.containsMouse ? Util.alpha(root.fg, 0.08) : Util.alpha(root.fg, 0.04))
          border.width: 1
          border.color: selected
            ? Util.alpha(root.accent, 0.45)
            : Util.alpha(root.fg, 0.08)

          Behavior on color { ColorAnimation { duration: Style.duration(120) } }

          Row {
            id: sourceInner
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: sourceRow.sourcePlayer && sourceRow.sourcePlayer.isPlaying ? "󰏤" : "󰐊"
              color: root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              width: 18
              horizontalAlignment: Text.AlignHCenter
            }

            Column {
              width: parent.width - 26
              anchors.verticalCenter: parent.verticalCenter
              spacing: 1
              Text {
                textFormat: Text.PlainText
                text: sourceRow.sourceTitle
                color: root.fg
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.bold: sourceRow.selected
                elide: Text.ElideRight
                width: parent.width
              }
              Text {
                visible: text !== ""
                textFormat: Text.PlainText
                text: sourceRow.sourceDetail
                color: root.muted
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
                width: parent.width
              }
            }
          }

          MouseArea {
            id: sourceArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: if (root.controller)
              root.controller.selectPlayer(root.controller.playerKey(sourceRow.sourcePlayer))
          }
        }
      }
    }
  }
  }
}
