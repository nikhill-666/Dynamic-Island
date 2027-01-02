import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../Model.js" as Model

// One dialog for creating, editing and reading events. Every write goes
// through the same fetch-events.py commands the bar panel uses, so a change
// made here lands in the same calendar with the same rules.
Item {
    id: root
    anchors.fill: parent
    visible: open
    z: 100

    property bool open: false
    property var event: null
    property string dateKey: ""
    property var writableCalendars: []
    property var pendingCalendars: []
    property bool meetingLinksEnabled: true

    signal closed()

    readonly property string mono: "CaskaydiaMono Nerd Font Mono"
    readonly property color fgColor: theme.foreground
    readonly property color ink: theme.dark ? "#e6efef" : "#101617"
    readonly property bool editing: event !== null
    readonly property bool readOnly: editing && event.editable === false
    readonly property bool canDelete: !editing || event.writable !== false

    property string title: ""
    property string calendar: "Local Calendar"
    property string date: ""
    property string startTime: "09:00"
    property string endTime: "10:00"
    property bool allDay: false
    property string location: ""
    property string description: ""
    property bool submitting: false
    property string errorMessage: ""
    property bool deleteArmed: false
    property int pendingId: -1

    function reset() {
        title = ""
        calendar = (writableCalendars.length > 0 ? writableCalendars[0].name : "Local Calendar")
        date = dateKey
        startTime = "09:00"
        endTime = "10:00"
        allDay = false
        location = ""
        description = ""
        submitting = false
        errorMessage = ""
        deleteArmed = false
        pendingId = -1
    }

    function openFor(key, evt) {
        event = evt || null
        dateKey = key || ""
        reset()
        if (evt) {
            title = evt.title || ""
            calendar = evt.calendar || calendar
            date = String(evt.startIso || "").slice(0, 10) || key
            allDay = Boolean(evt.allDay)
            startTime = evt.allDay ? "09:00" : (evt.startTime || "09:00")
            endTime = evt.allDay ? "10:00" : (evt.endTime || "10:00")
            location = evt.location || ""
            description = evt.description || ""
        }
        open = true
        Qt.callLater(function() {
            titleField.text = title
            dateField.text = date
            startField.text = startTime
            endField.text = endTime
            locationField.text = location
            descriptionField.text = description
            titleField.input.forceActiveFocus()
        })
    }

    function close() {
        open = false
        event = null
        submitting = false
        deleteArmed = false
        closed()
    }

    function applyQuickAdd() {
        var parsed = Model.parseQuickAdd(title, root.dateKey || "")
        if (!parsed) return
        if (parsed.title) title = parsed.title
        if (parsed.date) date = parsed.date
        if (parsed.start) {
            allDay = false
            startTime = parsed.start
            endTime = parsed.end || Model.calculateEndTime(parsed.start, 60)
        }
        // The fields were last written by hand or by openFor(), which breaks
        // their bindings; push the parsed values back into them explicitly.
        titleField.text = title
        dateField.text = date
        startField.text = startTime
        endField.text = endTime
    }

    function save() {
        if (submitting || readOnly) return
        if (title.trim().length === 0) {
            errorMessage = "Please enter an event title"
            return
        }
        var parsedDate = Model.parseDateInput(date)
        if (!parsedDate) {
            errorMessage = "Enter the date as YYYY-MM-DD"
            return
        }
        date = parsedDate

        var start = ""
        var end = ""
        if (!allDay) {
            start = Model.parseTimeInput(startTime)
            end = Model.parseTimeInput(endTime)
            if (!start || !end) {
                errorMessage = "Enter times like 14:30 or 2:30pm"
                return
            }
            if (end <= start) {
                errorMessage = "The end time must be after the start time"
                return
            }
            startTime = start
            endTime = end
        }

        var payload = {
            title: title.trim(),
            calendar: calendar || "Local Calendar",
            start: allDay ? parsedDate : (parsedDate + "T" + start + ":00"),
            end: allDay ? parsedDate : (parsedDate + "T" + end + ":00"),
            allDay: allDay,
            location: location.trim(),
            description: description.trim()
        }
        if (editing) {
            payload.id = event.id
            payload.calendar = event.calendar
            payload.calendarId = event.calendarId || ""
            payload.calendarType = event.calendarType || "local"
        }

        submitting = true
        errorMessage = ""
        pendingId = backend.call(editing ? "update-event" : "create-event", JSON.stringify(payload))
    }

    function requestDelete() {
        if (!canDelete || submitting) return
        if (!deleteArmed) {
            deleteArmed = true
            return
        }
        deleteArmed = false
        submitting = true
        pendingId = backend.call("delete-event", JSON.stringify({
            id: event.id,
            calendar: event.calendar || "Local Calendar",
            calendarId: event.calendarId || "",
            calendarType: event.calendarType || "local"
        }))
    }

    Connections {
        target: backend
        function onResponse(id, resultJson) {
            if (id !== root.pendingId) return
            root.pendingId = -1
            var result = {}
            try { result = JSON.parse(resultJson) } catch (e) { result = {} }
            if (result.status === "success") {
                root.submitting = false
                root.close()
            } else {
                root.submitting = false
                root.errorMessage = result.message || "Could not save the event"
            }
        }
    }

    Shortcut {
        sequence: "Ctrl+Return"
        context: Qt.WindowShortcut
        enabled: root.open && !root.readOnly
        onActivated: root.save()
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, theme.dark ? 0.55 : 0.35)

        MouseArea {
            anchors.fill: parent
            onClicked: if (!root.submitting) root.close()
        }
    }

    FxPanel {
        id: dialogPanel
        anchors.centerIn: parent
        width: Math.min(640, parent.width - 80)
        height: Math.min(parent.height - 80, contentColumn.implicitHeight + 44)
        padding: 22

        ColumnLayout {
            id: contentColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            spacing: 11

            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 28

                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    Rectangle {
                        width: 6
                        height: 6
                        radius: 3
                        color: root.readOnly ? root.fgColor : theme.accent
                        opacity: root.readOnly ? 0.4 : 1
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        text: root.readOnly ? "EVENT" : (root.editing ? "EDIT EVENT" : "NEW EVENT")
                        color: root.ink
                        font.family: root.mono
                        font.pixelSize: 12
                        font.letterSpacing: 2.0
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        visible: root.editing && root.event && root.event.calendar
                        text: "· " + (root.event ? root.event.calendar : "")
                        color: root.fgColor
                        opacity: 0.4
                        font.family: root.mono
                        font.pixelSize: 9
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                FxIconButton {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "󰅖"
                    tip: "Close (Esc)"
                    cellSize: 28
                    glyphSize: 12
                    onClicked: root.close()
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: Qt.rgba(root.fgColor.r, root.fgColor.g, root.fgColor.b, 0.14)
            }

            FxField {
                id: titleField
                Layout.fillWidth: true
                placeholder: root.editing ? "Event title" : "Event title — or type “Lunch tomorrow 1pm” and press Enter"
                textPixelSize: 13
                text: root.title
                readOnly: root.readOnly
                onTextEdited: function(value) { root.title = value }
                onAccepted: {
                    if (!root.editing && !root.readOnly) {
                        root.applyQuickAdd()
                        title = root.title
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                FxField {
                    id: dateField
                    Layout.preferredWidth: 150
                    placeholder: "YYYY-MM-DD"
                    textPixelSize: 11
                    text: root.date
                    readOnly: root.readOnly
                    onTextEdited: function(value) { root.date = value }
                }

                Item { Layout.fillWidth: true }

                Text {
                    text: "ALL DAY"
                    color: root.fgColor
                    opacity: 0.6
                    font.family: root.mono
                    font.pixelSize: 9
                    font.letterSpacing: 1.2
                }

                FxToggle {
                    checked: root.allDay
                    interactive: !root.readOnly
                    onToggled: root.allDay = !root.allDay
                }

                FxField {
                    id: startField
                    Layout.preferredWidth: 90
                    placeholder: "Start"
                    textPixelSize: 11
                    text: root.startTime
                    readOnly: root.readOnly
                    opacity: root.allDay ? 0.35 : 1
                    enabled: !root.allDay
                    onTextEdited: function(value) { root.startTime = value }
                }

                Text {
                    text: "—"
                    color: root.fgColor
                    opacity: root.allDay ? 0.2 : 0.4
                    font.family: root.mono
                    font.pixelSize: 11
                }

                FxField {
                    id: endField
                    Layout.preferredWidth: 90
                    placeholder: "End"
                    textPixelSize: 11
                    text: root.endTime
                    readOnly: root.readOnly
                    opacity: root.allDay ? 0.35 : 1
                    enabled: !root.allDay
                    onTextEdited: function(value) { root.endTime = value }
                }
            }

            Text {
                Layout.fillWidth: true
                visible: !root.readOnly
                text: "CALENDAR"
                color: root.fgColor
                opacity: 0.4
                font.family: root.mono
                font.pixelSize: 8
                font.letterSpacing: 1.6
            }

            Flow {
                Layout.fillWidth: true
                spacing: 5
                visible: !root.readOnly

                Repeater {
                    model: root.writableCalendars

                    delegate: FxChip {
                        label: modelData.name
                        showDot: true
                        dotColor: modelData.color || theme.accent
                        selected: root.calendar === modelData.name
                        onClicked: root.calendar = modelData.name
                    }
                }

                Text {
                    visible: root.writableCalendars.length === 0
                    text: "No writable calendar configured — add one in Settings."
                    color: root.fgColor
                    opacity: 0.5
                    font.family: root.mono
                    font.pixelSize: 10
                }
            }

            FxField {
                id: locationField
                Layout.fillWidth: true
                placeholder: "Location"
                textPixelSize: 11
                text: root.location
                readOnly: root.readOnly
                onTextEdited: function(value) { root.location = value }
            }

            FxTextArea {
                id: descriptionField
                Layout.fillWidth: true
                placeholder: "Description"
                textPixelSize: 11
                text: root.description
                readOnly: root.readOnly
                onTextEdited: function(value) { root.description = value }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                visible: root.meetingLinksEnabled && root.editing && root.event && root.event.meetingUrl

                FxButton {
                    label: "󰍃  Join " + (root.event ? (root.event.meetingProvider || "meeting") : "meeting")
                    compact: true
                    onClicked: backend.openUrl(root.event.meetingUrl)
                }
            }

            Text {
                Layout.fillWidth: true
                visible: root.readOnly
                text: "This event is read-only in the app: it is recurring or lives on a read-only calendar. Edit it in the calendar's own client."
                color: root.fgColor
                opacity: 0.55
                wrapMode: Text.WordWrap
                font.family: root.mono
                font.pixelSize: 10
            }

            Text {
                Layout.fillWidth: true
                visible: root.errorMessage.length > 0
                text: root.errorMessage
                color: "#e06c75"
                wrapMode: Text.WordWrap
                font.family: root.mono
                font.pixelSize: 10
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: Qt.rgba(root.fgColor.r, root.fgColor.g, root.fgColor.b, 0.14)
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                FxButton {
                    visible: root.editing && root.canDelete
                    label: root.deleteArmed ? "CONFIRM DELETE" : "󰆴  Delete"
                    danger: true
                    compact: true
                    onClicked: root.requestDelete()
                }

                Item { Layout.fillWidth: true }

                FxButton {
                    label: "Cancel"
                    compact: true
                    onClicked: root.close()
                }

                FxButton {
                    visible: !root.readOnly
                    label: root.submitting ? "Saving…" : (root.editing ? "Save changes" : "Create event")
                    primary: true
                    compact: true
                    enabled: !root.submitting
                    onClicked: root.save()
                }
            }
        }
    }
}
