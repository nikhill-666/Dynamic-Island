import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "components"
import "Model.js" as Model

ApplicationWindow {
    id: win
    width: 1440
    height: 900
    minimumWidth: 1040
    minimumHeight: 660
    visible: true
    title: qsTr("Almanac")
    color: theme.background

    Material.theme: theme.dark ? Material.Dark : Material.Light
    Material.accent: theme.accent
    Material.roundedScale: theme.radius

    readonly property color bg: theme.background
    readonly property color fg: theme.foreground
    readonly property color accentColor: theme.accent
    readonly property color ink: theme.dark ? "#e6efef" : "#101617"
    readonly property color line: Qt.rgba(fg.r, fg.g, fg.b, 0.13)
    readonly property string mono: "CaskaydiaMono Nerd Font Mono"

    // ---- View state --------------------------------------------------------
    property date today: new Date()
    readonly property string todayKey: Model.keyForDate(today)
    property int viewYear: today.getFullYear()
    property int viewMonth: today.getMonth()
    property string selectedKey: todayKey
    property var hiddenCalendars: ({})

    property bool typing: false
    property bool eventDialogOpen: false
    property bool settingsOpen: false
    readonly property bool overlayOpen: eventDialogOpen || settingsOpen

    property bool syncing: false
    property var notifiedKeys: ({})
    property string toastText: ""

    // ---- Data --------------------------------------------------------------
    readonly property var eventsData: Model.parseEventsFile(backend.eventsText)
    readonly property var eventsByDate: eventsData.eventsByDate || ({})
    readonly property var visibleByDate: {
        var out = {}
        for (var key in eventsByDate) {
            var list = []
            var source = eventsByDate[key] || []
            for (var i = 0; i < source.length; i++) {
                var evt = source[i]
                if (!evt) continue
                if (hiddenCalendars[evt.calendar] === true) continue
                list.push(evt)
            }
            if (list.length > 0) out[key] = list
        }
        return out
    }
    readonly property var configCalendars: Model.parseCalendarsConfig(backend.calendarsText)
    readonly property var writableCalendars: Model.getWritableCalendars(configCalendars)
    readonly property var settings: backend.settings

    readonly property int weekStart: Model.normalizedWeekStart(settings.weekStartDay, Qt.locale().firstDayOfWeek)
    readonly property int hourCycle: settings.clockHourCycle !== undefined
        ? Model.normalizedHourCycle(settings.clockHourCycle)
        : Model.hourCycleForClockFormat(String(settings.format || "dddd HH:mm"), 24)
    readonly property int syncMinutes: settings.syncIntervalMinutes !== undefined
        ? Number(settings.syncIntervalMinutes) : 15
    readonly property bool notifyOn: settings.notifyUpcomingEvents !== false
    readonly property string notice: String(settings.notifyMinutesBefore !== undefined ? settings.notifyMinutesBefore : "staged")
    readonly property bool meetingLinks: settings.enableMeetingLinks !== false

    readonly property var weeks: Model.monthGrid(viewYear, viewMonth, weekStart, todayKey)
    readonly property var weekdayNames: {
        var order = Model.weekdayOrder(weekStart)
        var names = []
        for (var i = 0; i < order.length; i++)
            names.push(Qt.locale().dayName(order[i], Locale.ShortFormat).toUpperCase())
        return names
    }
    readonly property string monthTitle: Qt.locale().monthName(viewMonth, Locale.LongFormat).toUpperCase()
    readonly property string monthLabel: monthTitle + " " + viewYear
    readonly property string todayLabel: Qt.locale().dayName(today.getDay(), Locale.LongFormat).toUpperCase()
        + " " + today.getDate() + " " + Qt.locale().monthName(today.getMonth(), Locale.LongFormat).toUpperCase()
        + " " + today.getFullYear()

    readonly property var agendaDays: {
        var out = []
        for (var w = 0; w < weeks.length; w++) {
            var days = weeks[w].days
            for (var d = 0; d < days.length; d++) {
                var day = days[d]
                if (!day.inMonth) continue
                out.push({
                    key: day.key,
                    label: Qt.locale().dayName(day.weekday, Locale.ShortFormat).toUpperCase() + " " + day.day,
                    day: day.day,
                    today: day.today,
                    events: visibleByDate[day.key] || []
                })
            }
        }
        return out
    }
    readonly property int monthEventCount: {
        var total = 0
        for (var i = 0; i < agendaDays.length; i++) total += agendaDays[i].events.length
        return total
    }
    readonly property var statusByName: {
        var map = {}
        var list = eventsData.calendars || []
        for (var i = 0; i < list.length; i++) map[list[i].name] = list[i]
        return map
    }

    function eventTime(evt) {
        if (!evt) return ""
        if (evt.allDay) return "ALL DAY"
        return Model.formatEventTime(evt.startTime, hourCycle) || ""
    }

    // ---- Navigation ----------------------------------------------------------
    function selectDay(key) {
        if (!key) return
        selectedKey = key
        var parts = key.split("-")
        if (parts.length === 3) {
            var y = parseInt(parts[0], 10)
            var m = parseInt(parts[1], 10) - 1
            if (y !== viewYear || m !== viewMonth) {
                viewYear = y
                viewMonth = m
            }
        }
    }

    function moveMonth(delta) {
        var target = Model.stepMonth(viewYear, viewMonth, delta)
        viewYear = target.year
        viewMonth = target.month
    }

    function moveSelection(days) {
        selectDay(Model.stepDate(selectedKey, days).dateKey)
    }

    function goToday() {
        viewYear = today.getFullYear()
        viewMonth = today.getMonth()
        selectedKey = todayKey
    }

    function monthBound(bound) {
        selectDay(Model.stepToMonthBound(selectedKey, bound).dateKey)
    }

    function selectedDateLabel() {
        var parts = selectedKey.split("-")
        if (parts.length !== 3) return selectedKey
        var dt = new Date(parseInt(parts[0], 10), parseInt(parts[1], 10) - 1, parseInt(parts[2], 10))
        var label = Qt.locale().dayName(dt.getDay(), Locale.LongFormat).toUpperCase() + " "
            + dt.getDate() + " " + Qt.locale().monthName(dt.getMonth(), Locale.LongFormat).toUpperCase()
        return selectedKey === todayKey ? "TODAY, " + label : label
    }

    function refreshToday() {
        var now = new Date()
        if (Model.keyForDate(now) !== todayKey)
            today = now
    }

    // ---- Dialogs -------------------------------------------------------------
    function openNew(key, parsed) {
        eventDialog.openFor(key || selectedKey || todayKey, null)
        eventDialog.meetingLinksEnabled = meetingLinks
        if (parsed) {
            if (parsed.title) eventDialog.title = parsed.title
            if (parsed.date) eventDialog.date = parsed.date
            if (parsed.start) {
                eventDialog.allDay = false
                eventDialog.startTime = parsed.start
                eventDialog.endTime = parsed.end || Model.calculateEndTime(parsed.start, 60)
            }
        }
        eventDialogOpen = true
    }

    function openEvent(evt) {
        if (!evt) return
        eventDialog.openFor(String(evt.startIso || "").slice(0, 10) || selectedKey, evt)
        eventDialog.meetingLinksEnabled = meetingLinks
        eventDialogOpen = true
    }

    function openSettings() {
        settingsOpen = true
    }

    function closeOverlays() {
        if (eventDialogOpen) {
            eventDialog.close()
            eventDialogOpen = false
        }
        if (settingsOpen)
            settingsOpen = false
        typing = false
    }

    function quickAdd(text) {
        var parsed = Model.parseQuickAdd(text, selectedKey || todayKey)
        openNew(parsed.date || selectedKey || todayKey, parsed)
    }

    function toggleCalendar(name) {
        var next = {}
        for (var key in hiddenCalendars) next[key] = hiddenCalendars[key]
        next[name] = hiddenCalendars[name] !== true
        hiddenCalendars = next
    }

    // ---- Sync ---------------------------------------------------------------
    function syncCalendars(force) {
        if (syncing) return
        if (!backend.scriptFound) {
            showToast("Calendar backend not found")
            return
        }
        syncing = true
        backend.call("sync", "")
    }

    function showToast(text) {
        toastText = text
        toastTimer.restart()
    }

    // ---- Reminders ------------------------------------------------------------
    function checkReminders() {
        if (!notifyOn) return
        var list = Model.upcomingEvents(eventsByDate, todayKey, 2)
        var due = Model.dueNotifications(list, Date.now(), notice, notifiedKeys)
        var summary = Model.reminderSummary(due)
        if (!summary) return
        var next = {}
        for (var key in notifiedKeys) next[key] = notifiedKeys[key]
        for (var i = 0; i < due.length; i++) next[due[i].key] = true
        notifiedKeys = next
        backend.call("notify", JSON.stringify(summary))
    }

    // ---- Markdown export ------------------------------------------------------
    function monthMarkdown() {
        var lines = ["### " + monthLabel, ""]
        var any = false
        for (var i = 0; i < agendaDays.length; i++) {
            var day = agendaDays[i]
            if (day.events.length === 0) continue
            any = true
            lines.push("**" + day.label + "**")
            for (var j = 0; j < day.events.length; j++) {
                var evt = day.events[j]
                var line = "- [ ] " + eventTime(evt) + " · " + (evt.title || "Untitled")
                if (evt.meetingProvider && evt.meetingUrl)
                    line += " ([" + evt.meetingProvider + "](" + evt.meetingUrl + "))"
                else if (evt.location)
                    line += " (" + evt.location + ")"
                lines.push(line)
            }
            lines.push("")
        }
        if (!any) return ""
        return lines.join("\n")
    }

    function copyMonth() {
        var text = monthMarkdown()
        if (text.length === 0) {
            showToast("Nothing to copy this month")
            return
        }
        backend.copyToClipboard(text)
        showToast("Month copied as Markdown")
    }

    // ---- Timers ---------------------------------------------------------------
    Timer {
        interval: 60000
        running: true
        repeat: true
        onTriggered: win.refreshToday()
    }

    Timer {
        interval: Math.max(60000, win.syncMinutes * 60000)
        running: win.syncMinutes > 0
        repeat: true
        onTriggered: win.syncCalendars(true)
    }

    Timer {
        interval: 30000
        running: win.notifyOn
        repeat: true
        triggeredOnStart: true
        onTriggered: win.checkReminders()
    }

    Timer {
        id: toastTimer
        interval: 2200
        onTriggered: win.toastText = ""
    }

    Component.onCompleted: Qt.callLater(function() { win.syncCalendars(true) })

    Connections {
        target: backend
        function onSyncFinished(ok) {
            win.syncing = false
            if (!ok) win.showToast("Sync failed — see the bar panel for details")
        }
    }

    // ---- Keyboard -------------------------------------------------------------
    Shortcut { sequence: "n"; enabled: !win.overlayOpen && !win.typing; onActivated: win.openNew() }
    Shortcut { sequence: "s"; enabled: !win.overlayOpen && !win.typing; onActivated: win.openSettings() }
    Shortcut { sequence: "r"; enabled: !win.overlayOpen && !win.typing; onActivated: win.syncCalendars(true) }
    Shortcut { sequence: "t"; enabled: !win.overlayOpen && !win.typing; onActivated: win.goToday() }
    Shortcut { sequence: "y"; enabled: !win.overlayOpen && !win.typing; onActivated: win.copyMonth() }
    Shortcut { sequence: "Left"; enabled: !win.overlayOpen && !win.typing; onActivated: win.moveSelection(-1) }
    Shortcut { sequence: "Right"; enabled: !win.overlayOpen && !win.typing; onActivated: win.moveSelection(1) }
    Shortcut { sequence: "Up"; enabled: !win.overlayOpen && !win.typing; onActivated: win.moveSelection(-7) }
    Shortcut { sequence: "Down"; enabled: !win.overlayOpen && !win.typing; onActivated: win.moveSelection(7) }
    Shortcut { sequence: "PageUp"; enabled: !win.overlayOpen && !win.typing; onActivated: win.moveMonth(-1) }
    Shortcut { sequence: "PageDown"; enabled: !win.overlayOpen && !win.typing; onActivated: win.moveMonth(1) }
    Shortcut { sequence: "Home"; enabled: !win.overlayOpen && !win.typing; onActivated: win.monthBound("start") }
    Shortcut { sequence: "End"; enabled: !win.overlayOpen && !win.typing; onActivated: win.monthBound("end") }
    Shortcut { sequence: "Escape"; enabled: win.overlayOpen; onActivated: win.closeOverlays() }
    Shortcut { sequence: "1"; enabled: win.settingsOpen; onActivated: settingsDialog.tab = 0 }
    Shortcut { sequence: "2"; enabled: win.settingsOpen; onActivated: settingsDialog.tab = 1 }

    // ---- Chrome ---------------------------------------------------------------
    Item {
        anchors.fill: parent
        anchors.margins: 16

        Column {
            id: page
            anchors.fill: parent
            spacing: 12

            // Header
            Item {
                width: parent.width
                height: 44

                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 12

                    Rectangle {
                        width: 9
                        height: 9
                        radius: 2
                        color: theme.accent
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        text: "ALMANAC"
                        color: win.ink
                        font.family: win.mono
                        font.pixelSize: 19
                        font.letterSpacing: 5.0
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Rectangle {
                        width: 1
                        height: 16
                        color: win.line
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        text: win.todayLabel
                        color: win.fg
                        opacity: 0.42
                        font.family: win.mono
                        font.pixelSize: 9
                        font.letterSpacing: 1.5
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        text: "v" + appVersion
                        color: win.fg
                        opacity: 0.26
                        font.family: win.mono
                        font.pixelSize: 8
                        font.letterSpacing: 1.1
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 14

                    Text {
                        visible: backend.lastError.length > 0
                        text: "󰀦  " + backend.lastError
                        color: "#e06c75"
                        opacity: 0.85
                        elide: Text.ElideRight
                        width: Math.min(360, implicitWidth)
                        font.family: win.mono
                        font.pixelSize: 9
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        text: "N NEW   S SETTINGS   R SYNC   ←↑↓→ MOVE"
                        color: win.fg
                        opacity: 0.3
                        font.family: win.mono
                        font.pixelSize: 8
                        font.letterSpacing: 1.0
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Row {
                        spacing: 5
                        anchors.verticalCenter: parent.verticalCenter

                        Rectangle {
                            width: 5
                            height: 5
                            radius: 3
                            color: win.syncing ? theme.accent : Qt.rgba(win.fg.r, win.fg.g, win.fg.b, 0.25)
                            anchors.verticalCenter: parent.verticalCenter

                            SequentialAnimation on opacity {
                                running: win.syncing
                                loops: Animation.Infinite
                                NumberAnimation { to: 0.25; duration: 500 }
                                NumberAnimation { to: 1.0; duration: 500 }
                            }
                        }

                        Text {
                            text: win.syncing ? "SYNCING" : ("SYNCED " + (win.eventsData.lastSyncedFormatted || "NEVER"))
                            color: win.fg
                            opacity: 0.38
                            font.family: win.mono
                            font.pixelSize: 8
                            font.letterSpacing: 1.0
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }
            }

            // Month + agenda
            Item {
                width: parent.width
                height: parent.height - 56
                readonly property real gap: 14
                readonly property real leftWidth: (width - gap) * 0.7

                FxPanel {
                    id: calendarPanel
                    x: 0
                    y: 0
                    width: parent.leftWidth
                    height: parent.height
                    padding: 18

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 10

                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 40

                            Row {
                                anchors.left: parent.left
                                anchors.bottom: parent.bottom
                                spacing: 10

                                Text {
                                    text: win.monthTitle
                                    color: win.ink
                                    font.family: win.mono
                                    font.pixelSize: 24
                                    font.letterSpacing: 2.0
                                    anchors.bottom: parent.bottom
                                }

                                Text {
                                    text: win.viewYear
                                    color: win.fg
                                    opacity: 0.4
                                    font.family: win.mono
                                    font.pixelSize: 13
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 4
                                }
                            }

                            Row {
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                spacing: 5

                                FxButton {
                                    label: "Today"
                                    compact: true
                                    onClicked: win.goToday()
                                }

                                FxIconButton {
                                    icon: "󰅁"
                                    tip: "Previous month (PageUp)"
                                    cellSize: 28
                                    glyphSize: 12
                                    onClicked: win.moveMonth(-1)
                                }

                                FxIconButton {
                                    icon: "󰅂"
                                    tip: "Next month (PageDown)"
                                    cellSize: 28
                                    glyphSize: 12
                                    onClicked: win.moveMonth(1)
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 1
                            color: win.line
                        }

                        MonthGrid {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            weeks: win.weeks
                            weekdayNames: win.weekdayNames
                            eventsByDate: win.visibleByDate
                            todayKey: win.todayKey
                            selectedKey: win.selectedKey
                            timeText: win.eventTime
                            onDayClicked: function(key) { win.selectDay(key) }
                            onEventClicked: function(evt) { win.openEvent(evt) }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 1
                            color: win.line
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 20

                            Text {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                text: win.selectedDateLabel()
                                color: win.fg
                                opacity: 0.55
                                font.family: win.mono
                                font.pixelSize: 9
                                font.letterSpacing: 1.2
                            }

                            Text {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                text: (win.visibleByDate[win.selectedKey] ? win.visibleByDate[win.selectedKey].length : 0)
                                    + " ON THIS DAY   ·   N TO ADD"
                                color: win.fg
                                opacity: 0.28
                                font.family: win.mono
                                font.pixelSize: 8
                                font.letterSpacing: 0.8
                            }
                        }
                    }
                }

                FxPanel {
                    x: parent.leftWidth + parent.gap
                    y: 0
                    width: parent.width - parent.leftWidth - parent.gap
                    height: parent.height
                    padding: 18

                    AgendaRail {
                        anchors.fill: parent
                        days: win.agendaDays
                        calendars: win.eventsData.calendars || []
                        hiddenCalendars: win.hiddenCalendars
                        todayKey: win.todayKey
                        selectedKey: win.selectedKey
                        monthLabel: win.monthLabel
                        lastSynced: win.eventsData.lastSyncedFormatted || ""
                        syncing: win.syncing
                        eventCount: win.monthEventCount
                        timeText: win.eventTime
                        onAddRequested: win.openNew()
                        onSyncRequested: win.syncCalendars(true)
                        onSettingsRequested: win.openSettings()
                        onExportRequested: win.copyMonth()
                        onEventClicked: function(evt) { win.openEvent(evt) }
                        onCalendarToggled: function(name) { win.toggleCalendar(name) }
                        onQuickAdd: function(text) { win.quickAdd(text) }
                    }
                }
            }
        }
    }

    // ---- Overlays -------------------------------------------------------------
    EventDialog {
        id: eventDialog
        open: win.eventDialogOpen
        writableCalendars: win.writableCalendars
        dateKey: win.selectedKey
        property bool meetingLinksEnabled: true
        onClosed: { win.eventDialogOpen = false; win.typing = false }
    }

    SettingsDialog {
        id: settingsDialog
        open: win.settingsOpen
        settings: win.settings
        calendars: win.configCalendars
        statusByName: win.statusByName
        onClosed: { win.settingsOpen = false; win.typing = false }
        onSaveSetting: function(key, value) {
            if (key === "clockHourCycle") {
                // The bar derives its clock from the format strings, not from
                // the cycle alone; write all three so both views change.
                var cycle = Model.normalizedHourCycle(value)
                backend.saveSettings({
                    clockHourCycle: cycle,
                    format: Model.clockFormatForHourCycle(String(win.settings.format || "dddd HH:mm"), cycle),
                    verticalFormat: Model.clockFormatForHourCycle(String(win.settings.verticalFormat || "HH\n—\nmm"), cycle)
                })
            } else {
                backend.saveSetting(key, value)
            }
        }
        onSaveCalendars: function(list) {
            backend.call("save-config", JSON.stringify(list))
            win.showToast("Calendar settings saved")
        }
        onSyncRequested: win.syncCalendars(true)
        onSetupRequested: function(provider) { backend.openSetup(provider) }
    }

    // ---- Toast ----------------------------------------------------------------
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 26
        visible: win.toastText.length > 0
        width: toastLabel.implicitWidth + 30
        height: 34
        radius: Math.min(4, theme.radius)
        color: Qt.rgba(win.bg.r + (1 - win.bg.r) * 0.12,
                       win.bg.g + (1 - win.bg.g) * 0.12,
                       win.bg.b + (1 - win.bg.b) * 0.12, 0.97)
        border.width: 1
        border.color: Qt.rgba(win.accentColor.r, win.accentColor.g, win.accentColor.b, 0.6)
        opacity: visible ? 1 : 0

        Text {
            id: toastLabel
            anchors.centerIn: parent
            text: win.toastText
            color: win.ink
            font.family: win.mono
            font.pixelSize: 10
            font.letterSpacing: 0.8
        }
    }
}
