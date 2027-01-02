import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../Model.js" as Model

// Everything the bar's popup keeps in settings, arranged for a large window:
// clock and week preferences, sync cadence, reminders, and the calendar list
// itself. Writes go to the same shell.json entry the bar reads, and calendar
// changes go through the same save-config command, so the two views cannot
// drift apart.
Item {
    id: root
    anchors.fill: parent
    visible: open
    z: 110

    property bool open: false
    property var settings: ({})
    property var calendars: []
    property var statusByName: ({})

    signal closed()
    signal saveSetting(string key, var value)
    signal saveCalendars(var list)
    signal syncRequested()
    signal setupRequested(string provider)

    readonly property string mono: "CaskaydiaMono Nerd Font Mono"
    readonly property color fgColor: theme.foreground
    readonly property color ink: theme.dark ? "#e6efef" : "#101617"
    readonly property color accentColor: theme.accent

    property int tab: 0
    property var working: []
    property string deleteArmed: ""

    readonly property int weekStart: Model.normalizedWeekStart(settings.weekStartDay, Qt.locale().firstDayOfWeek)
    readonly property int hourCycle: settings.clockHourCycle !== undefined
        ? Model.normalizedHourCycle(settings.clockHourCycle) : 24
    readonly property int syncMinutes: settings.syncIntervalMinutes !== undefined
        ? Number(settings.syncIntervalMinutes) : 15
    readonly property bool notifyOn: settings.notifyUpcomingEvents !== false
    readonly property string notice: String(settings.notifyMinutesBefore !== undefined ? settings.notifyMinutesBefore : "staged")
    readonly property bool meetingLinks: settings.enableMeetingLinks !== false

    onOpenChanged: {
        if (open) {
            tab = 0
            working = JSON.parse(JSON.stringify(calendars))
            deleteArmed = ""
        }
    }

    onCalendarsChanged: {
        if (open && deleteArmed === "")
            working = JSON.parse(JSON.stringify(calendars))
    }

    function updateEntry(index, patch) {
        var list = JSON.parse(JSON.stringify(working))
        if (index < 0 || index >= list.length) return
        for (var key in patch) list[index][key] = patch[key]
        working = list
        root.saveCalendars(list)
    }

    function removeEntry(index) {
        var list = JSON.parse(JSON.stringify(working))
        if (index < 0 || index >= list.length) return
        list.splice(index, 1)
        working = list
        root.saveCalendars(list)
    }

    function typeLabel(entry) {
        var type = String(entry.type || "").toLowerCase()
        if (type === "local") return "LOCAL"
        if (type === "jmap" || entry.jmapToken) return "JMAP"
        if (entry.googleCalendarId || (entry.calendarId && !entry.url)) return "GOOGLE"
        if (entry.caldavUrl && entry.username && entry.password) return "CALDAV"
        if (String(entry.url || "").length > 0) return "ICS"
        return "—"
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, theme.dark ? 0.55 : 0.35)

        MouseArea {
            anchors.fill: parent
            onClicked: root.closed()
        }
    }

    FxPanel {
        anchors.centerIn: parent
        width: Math.min(820, parent.width - 80)
        height: Math.min(parent.height - 80, 640)
        padding: 0

        RowLayout {
            anchors.fill: parent
            spacing: 0

            // ---- Tab column -------------------------------------------------
            Rectangle {
                Layout.preferredWidth: 190
                Layout.fillHeight: true
                color: Qt.rgba(root.fgColor.r, root.fgColor.g, root.fgColor.b, 0.028)

                Rectangle {
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: 1
                    color: Qt.rgba(root.fgColor.r, root.fgColor.g, root.fgColor.b, 0.12)
                }

                Column {
                    anchors.fill: parent
                    anchors.margins: 20
                    spacing: 26

                    Column {
                        spacing: 4

                        Text {
                            text: "SETTINGS"
                            color: root.ink
                            font.family: root.mono
                            font.pixelSize: 13
                            font.letterSpacing: 2.4
                        }

                        Text {
                            text: "Almanac"
                            color: root.fgColor
                            opacity: 0.36
                            font.family: root.mono
                            font.pixelSize: 9
                        }
                    }

                    Column {
                        width: parent.width
                        spacing: 2

                        Repeater {
                            model: ["GENERAL", "CALENDARS"]

                            delegate: Item {
                                width: parent.width
                                height: 34

                                Rectangle {
                                    anchors.fill: parent
                                    radius: Math.min(3, theme.radius)
                                    color: root.tab === index
                                        ? Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.15)
                                        : (tabHover.hovered ? Qt.rgba(root.fgColor.r, root.fgColor.g, root.fgColor.b, 0.06) : "transparent")
                                }

                                Rectangle {
                                    visible: root.tab === index
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 2
                                    height: 14
                                    color: theme.accent
                                }

                                Text {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData
                                    color: root.tab === index ? theme.accent : root.fgColor
                                    opacity: root.tab === index ? 1 : 0.55
                                    font.family: root.mono
                                    font.pixelSize: 9
                                    font.letterSpacing: 1.6
                                }

                                HoverHandler {
                                    id: tabHover
                                    cursorShape: Qt.PointingHandCursor
                                }

                                TapHandler {
                                    onTapped: root.tab = index
                                }
                            }
                        }
                    }

                    Item { width: 1; height: 1 }

                    Text {
                        width: parent.width
                        text: "v" + appVersion + "\nChronica data, desktop view."
                        color: root.fgColor
                        opacity: 0.3
                        wrapMode: Text.WordWrap
                        font.family: root.mono
                        font.pixelSize: 8
                        lineHeight: 1.5
                    }
                }
            }

            // ---- Content ----------------------------------------------------
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 22
                    spacing: 0

                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 30

                        Text {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.tab === 0 ? "GENERAL" : "CALENDARS"
                            color: root.ink
                            font.family: root.mono
                            font.pixelSize: 12
                            font.letterSpacing: 2.2
                        }

                        FxIconButton {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "󰅖"
                            tip: "Close (Esc)"
                            cellSize: 28
                            glyphSize: 12
                            onClicked: root.closed()
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 1
                        color: Qt.rgba(root.fgColor.r, root.fgColor.g, root.fgColor.b, 0.13)
                    }

                    // ---- General --------------------------------------------
                    Flickable {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.topMargin: 16
                        visible: root.tab === 0
                        clip: true
                        contentWidth: width
                        contentHeight: generalColumn.height
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: FxScrollBar {}

                        Column {
                            id: generalColumn
                            width: parent.width - 8
                            spacing: 20

                            Column {
                                width: parent.width
                                spacing: 7

                                Text {
                                    text: "WEEK STARTS ON"
                                    color: root.fgColor
                                    opacity: 0.42
                                    font.family: root.mono
                                    font.pixelSize: 8
                                    font.letterSpacing: 1.5
                                }

                                FxSegment {
                                    width: 240
                                    options: [{ label: "Monday", value: 1 }, { label: "Sunday", value: 0 }]
                                    value: root.weekStart
                                    onSelected: function(v) { root.saveSetting("weekStartDay", Model.weekStartSettingName(v)) }
                                }
                            }

                            Column {
                                width: parent.width
                                spacing: 7

                                Text {
                                    text: "TIME FORMAT"
                                    color: root.fgColor
                                    opacity: 0.42
                                    font.family: root.mono
                                    font.pixelSize: 8
                                    font.letterSpacing: 1.5
                                }

                                FxSegment {
                                    width: 240
                                    options: [{ label: "24-hour", value: 24 }, { label: "12-hour", value: 12 }]
                                    value: root.hourCycle
                                    onSelected: function(v) { root.saveSetting("clockHourCycle", v) }
                                }
                            }

                            Column {
                                width: parent.width
                                spacing: 7

                                Text {
                                    text: "SYNC"
                                    color: root.fgColor
                                    opacity: 0.42
                                    font.family: root.mono
                                    font.pixelSize: 8
                                    font.letterSpacing: 1.5
                                }

                                FxSegment {
                                    width: 360
                                    options: [
                                        { label: "Manual", value: 0 },
                                        { label: "5 min", value: 5 },
                                        { label: "15 min", value: 15 },
                                        { label: "30 min", value: 30 },
                                        { label: "60 min", value: 60 }
                                    ]
                                    value: root.syncMinutes
                                    onSelected: function(v) { root.saveSetting("syncIntervalMinutes", v) }
                                }

                                Text {
                                    text: "The bar and this app share the setting; a manual sync is always available."
                                    color: root.fgColor
                                    opacity: 0.32
                                    font.family: root.mono
                                    font.pixelSize: 9
                                    wrapMode: Text.WordWrap
                                    width: parent.width
                                }
                            }

                            Rectangle {
                                width: parent.width
                                height: 1
                                color: Qt.rgba(root.fgColor.r, root.fgColor.g, root.fgColor.b, 0.1)
                            }

                            Row {
                                width: parent.width
                                spacing: 12

                                Column {
                                    width: parent.width - 70
                                    spacing: 5

                                    Text {
                                        text: "REMINDERS"
                                        color: root.fgColor
                                        opacity: 0.42
                                        font.family: root.mono
                                        font.pixelSize: 8
                                        font.letterSpacing: 1.5
                                    }

                                    Text {
                                        text: "Desktop notifications while the app is open. Reminder text never names the event."
                                        color: root.fgColor
                                        opacity: 0.32
                                        font.family: root.mono
                                        font.pixelSize: 9
                                        wrapMode: Text.WordWrap
                                        width: parent.width
                                    }
                                }

                                FxToggle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    checked: root.notifyOn
                                    onToggled: root.saveSetting("notifyUpcomingEvents", !root.notifyOn)
                                }
                            }

                            FxSegment {
                                width: 360
                                visible: root.notifyOn
                                options: [
                                    { label: "Staged", value: "staged" },
                                    { label: "5 min", value: "5" },
                                    { label: "10 min", value: "10" },
                                    { label: "15 min", value: "15" },
                                    { label: "30 min", value: "30" }
                                ]
                                value: root.notice
                                onSelected: function(v) { root.saveSetting("notifyMinutesBefore", v) }
                            }

                            Row {
                                width: parent.width
                                spacing: 12

                                Column {
                                    width: parent.width - 70
                                    spacing: 5

                                    Text {
                                        text: "MEETING LINKS"
                                        color: root.fgColor
                                        opacity: 0.42
                                        font.family: root.mono
                                        font.pixelSize: 8
                                        font.letterSpacing: 1.5
                                    }

                                    Text {
                                        text: "Show a join button for Google Meet, Zoom, Teams, Webex and Jitsi links."
                                        color: root.fgColor
                                        opacity: 0.32
                                        font.family: root.mono
                                        font.pixelSize: 9
                                        wrapMode: Text.WordWrap
                                        width: parent.width
                                    }
                                }

                                FxToggle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    checked: root.meetingLinks
                                    onToggled: root.saveSetting("enableMeetingLinks", !root.meetingLinks)
                                }
                            }

                            Item { width: 1; height: 8 }
                        }
                    }

                    // ---- Calendars ------------------------------------------
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.topMargin: 16
                        visible: root.tab === 1
                        spacing: 10

                        Flickable {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            contentWidth: width
                            contentHeight: calendarColumn.height
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: FxScrollBar {}

                            Column {
                                id: calendarColumn
                                width: parent.width - 8
                                spacing: 1

                                Text {
                                    visible: root.working.length === 0
                                    width: parent.width
                                    topPadding: 20
                                    text: "No calendars configured yet. Add one below — iCloud, Google, Fastmail, CalDAV, an .ics feed or a local calendar."
                                    color: root.fgColor
                                    opacity: 0.45
                                    wrapMode: Text.WordWrap
                                    font.family: root.mono
                                    font.pixelSize: 10
                                }

                                Repeater {
                                    model: root.working

                                    delegate: Item {
                                        id: calendarRow
                                        width: parent.width
                                        height: 46

                                        readonly property var entry: modelData
                                        readonly property var status: root.statusByName[modelData.name] || null
                                        property bool renaming: false

                                        Rectangle {
                                            anchors.fill: parent
                                            color: calHover.hovered
                                                ? Qt.rgba(root.fgColor.r, root.fgColor.g, root.fgColor.b, 0.04)
                                                : "transparent"
                                        }

                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 8
                                            height: 8
                                            radius: 4
                                            color: modelData.color || theme.accent
                                        }

                                        Column {
                                            anchors.left: parent.left
                                            anchors.leftMargin: 18
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: parent.width - 220
                                            spacing: 2
                                            visible: !calendarRow.renaming

                                            Text {
                                                width: parent.width
                                                text: modelData.name || "Unnamed"
                                                color: root.ink
                                                font.family: root.mono
                                                font.pixelSize: 11
                                                elide: Text.ElideRight
                                            }

                                            Text {
                                                text: root.typeLabel(modelData)
                                                    + (calendarRow.status ? " · " + String(calendarRow.status.status || "").toUpperCase() : "")
                                                color: calendarRow.status && calendarRow.status.status === "error" ? "#e06c75" : root.fgColor
                                                opacity: calendarRow.status && calendarRow.status.status === "error" ? 0.9 : 0.34
                                                font.family: root.mono
                                                font.pixelSize: 8
                                                font.letterSpacing: 1.0
                                            }
                                        }

                                        FxField {
                                            anchors.left: parent.left
                                            anchors.leftMargin: 14
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: parent.width - 220
                                            visible: calendarRow.renaming
                                            text: modelData.name
                                            textPixelSize: 11
                                            onAccepted: {
                                                calendarRow.renaming = false
                                                if (text.trim().length > 0 && text !== modelData.name)
                                                    root.updateEntry(index, { name: text.trim() })
                                            }
                                        }

                                        Row {
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 4

                                            FxIconButton {
                                                icon: "󰏫"
                                                tip: "Rename"
                                                cellSize: 28
                                                glyphSize: 11
                                                onClicked: calendarRow.renaming = !calendarRow.renaming
                                            }

                                            FxIconButton {
                                                icon: "󰓹"
                                                tip: "Cycle colour"
                                                cellSize: 28
                                                glyphSize: 11
                                                onClicked: root.updateEntry(index, { color: Model.cycleCalendarColor(modelData.color) })
                                            }

                                            FxToggle {
                                                anchors.verticalCenter: parent.verticalCenter
                                                checked: modelData.enabled !== false
                                                onToggled: root.updateEntry(index, { enabled: modelData.enabled === false })
                                            }

                                            FxIconButton {
                                                icon: root.deleteArmed === modelData.name ? "󰆴" : "󰅖"
                                                tip: root.deleteArmed === modelData.name ? "Click again to remove" : "Remove calendar"
                                                danger: true
                                                cellSize: 28
                                                glyphSize: 11
                                                onClicked: {
                                                    if (root.deleteArmed === modelData.name) {
                                                        root.deleteArmed = ""
                                                        root.removeEntry(index)
                                                    } else {
                                                        root.deleteArmed = modelData.name
                                                    }
                                                }
                                            }
                                        }

                                        HoverHandler {
                                            id: calHover
                                        }

                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            height: 1
                                            color: Qt.rgba(root.fgColor.r, root.fgColor.g, root.fgColor.b, 0.07)
                                        }
                                    }
                                }

                                Item { width: 1; height: 14 }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 1
                            color: Qt.rgba(root.fgColor.r, root.fgColor.g, root.fgColor.b, 0.12)
                        }

                        Text {
                            Layout.fillWidth: true
                            text: "ADD A CALENDAR — opens the same setup the bar uses, in a floating terminal. New accounts go to the keyring."
                            color: root.fgColor
                            opacity: 0.36
                            wrapMode: Text.WordWrap
                            font.family: root.mono
                            font.pixelSize: 8
                            font.letterSpacing: 0.8
                        }

                        Flow {
                            Layout.fillWidth: true
                            spacing: 5

                            Repeater {
                                model: [
                                    { label: "Apple iCloud", value: "icloud" },
                                    { label: "Google", value: "google" },
                                    { label: "Fastmail", value: "jmap" },
                                    { label: "CalDAV", value: "caldav" },
                                    { label: ".ics feed", value: "ics" },
                                    { label: "Local", value: "local" }
                                ]

                                delegate: FxButton {
                                    label: modelData.label
                                    compact: true
                                    onClicked: root.setupRequested(modelData.value)
                                }
                            }

                            FxButton {
                                label: "Sync now"
                                compact: true
                                primary: true
                                onClicked: root.syncRequested()
                            }
                        }
                    }
                }
            }
        }
    }
}
