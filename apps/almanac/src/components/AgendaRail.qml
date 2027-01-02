import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// The right rail: the month's appointments in date order, the controls that
// change them, and the per-calendar filters used to narrow the list.
Item {
    id: root

    property var days: []
    property var calendars: []
    property var hiddenCalendars: ({})
    property string todayKey: ""
    property string selectedKey: ""
    property string monthLabel: ""
    property string lastSynced: ""
    property bool syncing: false
    property int eventCount: 0
    property var timeText: null

    signal addRequested()
    signal syncRequested()
    signal settingsRequested()
    signal exportRequested()
    signal eventClicked(var evt)
    signal calendarToggled(string name)
    signal quickAdd(string text)

    readonly property string mono: "CaskaydiaMono Nerd Font Mono"
    readonly property color fgColor: theme.foreground
    readonly property color lineColor: Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.12)
    readonly property color ink: theme.dark ? "#e6efef" : "#101617"

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // ---- Header ---------------------------------------------------------
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 30

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                Rectangle {
                    width: 6
                    height: 6
                    radius: 3
                    color: theme.accent
                    anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                    text: "AGENDA"
                    color: root.fgColor
                    font.family: root.mono
                    font.pixelSize: 11
                    font.letterSpacing: 2.2
                    anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                    text: root.monthLabel
                    color: root.fgColor
                    opacity: 0.42
                    font.family: root.mono
                    font.pixelSize: 9
                    font.letterSpacing: 1.2
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: root.eventCount + (root.eventCount === 1 ? " EVENT" : " EVENTS")
                color: root.fgColor
                opacity: 0.4
                font.family: root.mono
                font.pixelSize: 8
                font.letterSpacing: 1.0
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            color: root.lineColor
        }

        // ---- Quick add ------------------------------------------------------
        FxField {
            id: quickAddField
            Layout.fillWidth: true
            placeholder: "Quick add — “Lunch tomorrow 1pm”"
            textPixelSize: 11
            onAccepted: {
                if (text.trim().length > 0) {
                    root.quickAdd(text)
                    text = ""
                }
            }
        }

        // ---- Actions --------------------------------------------------------
        Row {
            Layout.fillWidth: true
            spacing: 6

            FxButton {
                width: parent.width - 80
                label: "󰐕  New event"
                primary: true
                compact: true
                onClicked: root.addRequested()
            }

            FxIconButton {
                width: 34
                icon: root.syncing ? "󰑓" : "󰑐"
                tip: root.syncing ? "Syncing…" : ("Sync calendars (" + (root.lastSynced || "never") + ")")
                enabled: !root.syncing
                onClicked: root.syncRequested()
            }

            FxIconButton {
                icon: "󰒓"
                tip: "Settings (s)"
                onClicked: root.settingsRequested()
            }
        }

        // ---- Calendar filters ----------------------------------------------
        Flow {
            Layout.fillWidth: true
            spacing: 5

            FxChip {
                label: "All"
                selected: Object.keys(root.hiddenCalendars).every(function(k) { return !root.hiddenCalendars[k] })
                onClicked: {
                    var cleared = {}
                    for (var i = 0; i < root.calendars.length; i++)
                        cleared[root.calendars[i].name] = false
                    root.hiddenCalendars = cleared
                }
            }

            Repeater {
                model: root.calendars

                delegate: FxChip {
                    label: modelData.name
                    showDot: true
                    dotColor: modelData.color || theme.accent
                    selected: root.hiddenCalendars[modelData.name] !== true
                    onClicked: root.calendarToggled(modelData.name)
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            color: root.lineColor
        }

        // ---- Month agenda ---------------------------------------------------
        Flickable {
            id: agendaScroll
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: agendaColumn.height
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.VerticalFlick

            ScrollBar.vertical: FxScrollBar {}

            Column {
                id: agendaColumn
                width: agendaScroll.width - 6
                spacing: 2

                Text {
                    visible: root.eventCount === 0
                    width: parent.width
                    topPadding: 28
                    text: "Nothing scheduled in " + (root.monthLabel.length > 0 ? root.monthLabel : "this month") + "."
                    color: root.fgColor
                    opacity: 0.4
                    font.family: root.mono
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                    horizontalAlignment: Text.AlignHCenter
                }

                Repeater {
                    model: root.days

                    delegate: Column {
                        width: parent.width
                        spacing: 1
                        visible: modelData.events.length > 0

                        Item {
                            width: parent.width
                            height: 30

                            Text {
                                anchors.left: parent.left
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 4
                                text: root.dayLabel(modelData)
                                color: modelData.key === root.selectedKey
                                    ? theme.accent
                                    : (modelData.key === root.todayKey ? theme.accent : root.fgColor)
                                opacity: modelData.key === root.selectedKey || modelData.key === root.todayKey ? 1 : 0.45
                                font.family: root.mono
                                font.pixelSize: 9
                                font.letterSpacing: 1.4
                            }

                            Rectangle {
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 6
                                width: 14
                                height: 1
                                color: root.lineColor
                            }
                        }

                        Repeater {
                            model: modelData.events

                            delegate: Item {
                                id: eventRow
                                width: parent.width
                                height: 42

                                Rectangle {
                                    anchors.fill: parent
                                    radius: Math.min(3, theme.radius)
                                    color: rowHover.hovered
                                        ? Qt.rgba(root.fgColor.r, root.fgColor.g, root.fgColor.b, 0.055)
                                        : "transparent"
                                    Behavior on color { ColorAnimation { duration: 90 } }
                                }

                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    width: 2
                                    radius: 1
                                    color: modelData.color || theme.accent
                                }

                                Column {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 10
                                    anchors.right: parent.right
                                    anchors.rightMargin: 6
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 1

                                    Text {
                                        width: parent.width
                                        text: (root.timeText ? root.timeText(modelData) + "  ·  " : "") + (modelData.title || "Untitled")
                                        color: root.ink
                                        font.family: root.mono
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                        maximumLineCount: 1
                                        wrapMode: Text.NoWrap
                                    }

                                    Text {
                                        width: parent.width
                                        visible: text.length > 0
                                        text: {
                                            var place = String(modelData.location || "").replace(/\s*\n\s*/g, " · ").trim()
                                            if (modelData.meetingProvider && place.length > 0)
                                                return modelData.meetingProvider + " · " + place
                                            if (modelData.meetingProvider) return modelData.meetingProvider
                                            return place
                                        }
                                        color: root.fgColor
                                        opacity: 0.42
                                        font.family: root.mono
                                        font.pixelSize: 8
                                        elide: Text.ElideRight
                                        maximumLineCount: 1
                                        wrapMode: Text.NoWrap
                                    }
                                }

                                Text {
                                    anchors.right: parent.right
                                    anchors.rightMargin: 4
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: modelData.recurring
                                    text: "󰑒"
                                    color: root.fgColor
                                    opacity: 0.28
                                    font.family: root.mono
                                    font.pixelSize: 10
                                }

                                HoverHandler {
                                    id: rowHover
                                    cursorShape: Qt.PointingHandCursor
                                }

                                TapHandler {
                                    onTapped: root.eventClicked(modelData)
                                }
                            }
                        }
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            color: root.lineColor
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
                Layout.fillWidth: true
                text: root.syncing
                    ? "SYNCING…"
                    : ("SYNCED " + (root.lastSynced || "NEVER"))
                color: root.fgColor
                opacity: 0.34
                font.family: root.mono
                font.pixelSize: 8
                font.letterSpacing: 1.0
            }

            FxButton {
                label: "󰆏  Copy month"
                compact: true
                onClicked: root.exportRequested()
            }
        }
    }

    function dayLabel(day) {
        var text = day.label || ""
        if (day.key === root.todayKey) return "TODAY · " + text
        return text
    }
}
