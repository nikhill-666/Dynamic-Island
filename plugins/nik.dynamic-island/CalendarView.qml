import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons

// Inline calendar shown inside the island when the clock is selected. The
// month grid marks days that have events and the agenda column reads the
// event cache synced by the existing calendar plugin (Google + Apple/CalDAV).
Item {
  id: root

  property int weekStart: 1
  property bool hour12: false
  property string fontFamily: Style.font.family
  property bool showDividers: true
  property int viewYear: todayDate.getFullYear()
  property int viewMonth: todayDate.getMonth()
  property date todayDate: new Date()
  property string selectedKey: dateKey(todayDate)
  property var eventsData: ({ eventsByDate: ({}), calendars: [], lastSyncedFormatted: "" })

  readonly property string home: Quickshell.env("HOME")
  readonly property string eventsPath: home + "/.local/state/omarchy/calendar-events.json"

  signal closeRequested()

  function openAlmanac() {
    root.closeRequested()
    Quickshell.execDetached(["almanac"])
  }

  readonly property color fg: Commons.Color.popups.text
  readonly property color muted: Util.alpha(Commons.Color.popups.text, 0.52)
  readonly property color faint: Util.alpha(Commons.Color.popups.text, 0.26)
  readonly property color accent: Commons.Color.accent
  readonly property var locale: Qt.locale(Commons.I18n.formatLocale)

  readonly property int cellHeight: 38
  readonly property int leftWidth: 326
  readonly property int agendaWidth: 344
  readonly property var cells: buildCells(viewYear, viewMonth)
  readonly property var selectedDate: parseKey(selectedKey)
  readonly property string todayKey: dateKey(todayDate)
  readonly property var dayEvents: sortedEvents(eventsByDate()[selectedKey] || [])
  readonly property var upcoming: buildUpcoming(7, 6)
  readonly property int feedCount: eventsData && Array.isArray(eventsData.calendars) ? eventsData.calendars.length : 0

  implicitWidth: leftWidth + 18 + agendaWidth
  implicitHeight: Math.max(leftColumn.implicitHeight, 324)

  function pad2(value) {
    var n = Number(value)
    return (n < 10 ? "0" : "") + n
  }

  function dateKey(date) {
    return date.getFullYear() + "-" + pad2(date.getMonth() + 1) + "-" + pad2(date.getDate())
  }

  function parseKey(key) {
    var parts = String(key || "").split("-")
    if (parts.length !== 3) return new Date()
    return new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]))
  }

  function stepKey(key, days) {
    var d = parseKey(key)
    d.setDate(d.getDate() + days)
    return dateKey(d)
  }

  function isoWeek(year, month, day) {
    var date = new Date(Date.UTC(year, month, day))
    var weekday = date.getUTCDay() || 7
    date.setUTCDate(date.getUTCDate() + 4 - weekday)
    var yearStart = new Date(Date.UTC(date.getUTCFullYear(), 0, 1))
    return Math.ceil(((date.getTime() - yearStart.getTime()) / 86400000 + 1) / 7)
  }

  function ordinalDay(day) {
    var n = Number(day)
    var lastTwo = n % 100
    if (lastTwo >= 11 && lastTwo <= 13) return n + "th"
    switch (n % 10) {
      case 1: return n + "st"
      case 2: return n + "nd"
      case 3: return n + "rd"
      default: return n + "th"
    }
  }

  function eventsByDate() {
    return root.eventsData && root.eventsData.eventsByDate ? root.eventsData.eventsByDate : ({})
  }

  function buildCells(year, month) {
    var first = new Date(year, month, 1)
    var offset = (first.getDay() - root.weekStart + 7) % 7
    var daysInMonth = new Date(year, month + 1, 0).getDate()
    var count = Math.ceil((offset + daysInMonth) / 7) * 7
    var todayKey = dateKey(root.todayDate)
    var map = root.eventsByDate()
    var out = []
    for (var i = 0; i < count; i++) {
      var date = new Date(year, month, 1 - offset + i)
      var key = dateKey(date)
      out.push({
        day: date.getDate(),
        key: key,
        inMonth: date.getMonth() === month,
        today: key === todayKey,
        weekend: date.getDay() === 0 || date.getDay() === 6,
        year: date.getFullYear(),
        month: date.getMonth(),
        events: map[key] || []
      })
    }
    return out
  }

  function sortedEvents(list) {
    var out = Array.isArray(list) ? list.slice() : []
    out.sort(function(a, b) {
      var aAll = a && a.allDay ? 0 : 1
      var bAll = b && b.allDay ? 0 : 1
      if (aAll !== bAll) return aAll - bAll
      return String((a && a.startTime) || "").localeCompare(String((b && b.startTime) || ""))
    })
    return out
  }

  function buildUpcoming(days, limit) {
    var out = []
    var map = root.eventsByDate()
    var start = root.todayKey
    for (var i = 0; i < days && out.length < limit; i++) {
      var key = stepKey(start, i)
      if (key === root.selectedKey && root.dayEvents.length > 0) continue
      var list = sortedEvents(map[key] || [])
      for (var j = 0; j < list.length && out.length < limit; j++) {
        var evt = Object.assign({}, list[j])
        evt.dayKey = key
        out.push(evt)
      }
    }
    return out
  }

  function loadEvents(raw) {
    try {
      var data = JSON.parse(String(raw || "{}"))
      if (!data || typeof data !== "object") return
      root.eventsData = {
        eventsByDate: data.eventsByDate && typeof data.eventsByDate === "object" ? data.eventsByDate : ({}),
        calendars: Array.isArray(data.calendars) ? data.calendars : [],
        lastSyncedFormatted: String(data.lastSyncedFormatted || "")
      }
    } catch (e) {
      // keep the last good copy while a sync rewrites the file
    }
  }

  function eventColor(evt) {
    if (!evt) return root.accent
    if (evt.color) return evt.color
    var cals = root.eventsData && Array.isArray(root.eventsData.calendars) ? root.eventsData.calendars : []
    for (var i = 0; i < cals.length; i++) {
      if (cals[i] && cals[i].name === evt.calendar && cals[i].color) return cals[i].color
    }
    return root.accent
  }

  function formatClockTime(value) {
    var text = String(value || "")
    if (!root.hour12) return text
    var m = /^(\d{1,2}):(\d{2})$/.exec(text)
    if (!m) return text
    var h = parseInt(m[1], 10)
    if (h < 0 || h > 23) return text
    return String(h % 12 || 12) + ":" + m[2] + (h < 12 ? " AM" : " PM")
  }

  function timeRange(evt) {
    if (!evt) return ""
    if (evt.allDay) return "ALL DAY"
    var start = formatClockTime(evt.startTime || "")
    var end = formatClockTime(evt.endTime || "")
    return end !== "" ? start + " – " + end : start
  }

  function detailText(evt) {
    if (!evt) return ""
    var text = String(evt.description || "").replace(/\s+/g, " ").trim()
    if (text.length > 180) text = text.slice(0, 177) + "…"
    return text
  }

  function dayLabel(key) {
    var d = parseKey(key)
    var wd = String(locale.dayName(d.getDay(), Locale.ShortFormat)).replace(/\.$/, "")
    var mo = String(locale.monthName(d.getMonth(), Locale.ShortFormat)).replace(/\.$/, "")
    return (wd + " " + d.getDate() + " " + mo).toUpperCase()
  }

  function monthTitle() {
    return String(locale.monthName(viewMonth, Locale.LongFormat)).toUpperCase() + " " + viewYear
  }

  function weekdayName(index) {
    return String(locale.dayName((root.weekStart + index) % 7, Locale.ShortFormat)).replace(/\.$/, "").toUpperCase()
  }

  function selectedLabel() {
    var d = selectedDate
    var weekday = String(locale.dayName(d.getDay(), Locale.LongFormat))
    var month = String(locale.monthName(d.getMonth(), Locale.LongFormat))
    return (weekday + ", " + d.getDate() + " " + month + " " + d.getFullYear()).toUpperCase()
  }

  function selectCell(cell) {
    selectedKey = cell.key
    if (!cell.inMonth) {
      viewYear = cell.year
      viewMonth = cell.month
    }
  }

  function stepMonth(delta) {
    var d = new Date(viewYear, viewMonth + delta, 1)
    viewYear = d.getFullYear()
    viewMonth = d.getMonth()
  }

  function goToday() {
    var now = new Date()
    todayDate = now
    viewYear = now.getFullYear()
    viewMonth = now.getMonth()
    selectedKey = dateKey(now)
  }

  Component.onCompleted: eventsFile.reload()

  FileView {
    id: eventsFile
    path: root.eventsPath
    watchChanges: true
    printErrors: false
    onLoaded: root.loadEvents(text())
    onLoadFailed: function(error) {}
    onFileChanged: reload()
  }

  component NavButton: Rectangle {
    id: button
    property string glyph: ""
    signal activated()
    width: 26
    height: 26
    radius: 8
    color: buttonArea.containsMouse ? Util.alpha(root.fg, 0.10) : "transparent"
    border.width: 1
    border.color: buttonArea.containsMouse ? Util.alpha(root.fg, 0.18) : "transparent"
    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: button.glyph
      color: root.fg
      font.family: root.fontFamily
      font.pixelSize: Style.font.subtitle
    }
    MouseArea {
      id: buttonArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: button.activated()
    }
    Behavior on color { ColorAnimation { duration: Style.duration(120) } }
  }

  component EventCard: Rectangle {
    id: card
    property var event: null
    property bool showDay: false

    width: parent ? parent.width : 0
    height: cardInner.implicitHeight + 14
    radius: 10
    color: Util.alpha(root.fg, 0.045)
    border.width: 1
    border.color: Util.alpha(root.fg, 0.08)

    Rectangle {
      anchors.left: parent.left
      anchors.leftMargin: 6
      anchors.top: parent.top
      anchors.topMargin: 7
      anchors.bottom: parent.bottom
      anchors.bottomMargin: 7
      width: 3
      radius: 1.5
      color: root.eventColor(card.event)
    }

    Column {
      id: cardInner
      anchors.left: parent.left
      anchors.leftMargin: 16
      anchors.right: parent.right
      anchors.rightMargin: 10
      anchors.top: parent.top
      anchors.topMargin: 7
      spacing: 3

      Row {
        width: parent.width
        spacing: 5

        Text {
          id: dayTag
          visible: card.showDay && card.event && card.event.dayKey
          textFormat: Text.PlainText
          text: visible ? root.dayLabel(card.event.dayKey) : ""
          color: root.accent
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: 0.5
        }

        Text {
          id: timeTag
          textFormat: Text.PlainText
          text: root.timeRange(card.event)
          color: root.fg
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: 0.5
        }

        Text {
          textFormat: Text.PlainText
          text: card.event && card.event.calendar ? "· " + String(card.event.calendar).toUpperCase() : ""
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 0.5
          elide: Text.ElideRight
          width: Math.max(0, parent.width - dayTag.visibleWidth - timeTag.implicitWidth - parent.spacing * 2)
        }

        property real visibleWidth: dayTag.visible ? dayTag.implicitWidth : 0
      }

      Text {
        textFormat: Text.PlainText
        width: parent.width
        text: card.event ? String(card.event.title || "") : ""
        color: root.fg
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.bold: true
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
      }

      Text {
        visible: card.event && card.event.location && String(card.event.location).length > 0
        textFormat: Text.PlainText
        width: parent.width
        text: visible ? "󰍎 " + String(card.event.location) : ""
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }

      Text {
        visible: root.detailText(card.event) !== ""
        textFormat: Text.PlainText
        width: parent.width
        text: root.detailText(card.event)
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
      }
    }
  }

  // ---- Left: month grid --------------------------------------------------
  Column {
    id: leftColumn
    x: 0
    y: 0
    width: root.leftWidth
    spacing: 8

    Item {
      width: parent.width
      height: 28

      Text {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.monthTitle()
        color: root.fg
        font.family: root.fontFamily
        font.pixelSize: Style.font.title
        font.letterSpacing: 0.6
      }

      Row {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4

        Rectangle {
          width: todayText.implicitWidth + 16
          height: 26
          radius: 8
          color: todayArea.containsMouse ? Util.alpha(root.fg, 0.10) : "transparent"
          border.width: 1
          border.color: todayArea.containsMouse ? Util.alpha(root.fg, 0.18) : "transparent"
          Text {
            id: todayText
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "TODAY"
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 0.8
          }
          MouseArea {
            id: todayArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.goToday()
          }
        }
        NavButton { glyph: "‹"; onActivated: root.stepMonth(-1) }
        NavButton { glyph: "›"; onActivated: root.stepMonth(1) }
      }
    }

    Row {
      width: parent.width
      height: 18
      Repeater {
        model: 7
        delegate: Text {
          required property int index
          width: parent.width / 7
          horizontalAlignment: Text.AlignHCenter
          verticalAlignment: Text.AlignVCenter
          textFormat: Text.PlainText
          text: root.weekdayName(index)
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 0.5
        }
      }
    }

    Grid {
      id: grid
      width: parent.width
      columns: 7
      rowSpacing: 2

      Repeater {
        model: root.cells
        delegate: Rectangle {
          id: cell
          required property var modelData
          width: grid.width / 7
          height: root.cellHeight
          radius: 9
          color: cellArea.containsMouse
            ? Util.alpha(root.fg, 0.09)
            : (modelData.today
              ? Util.alpha(root.accent, 0.16)
              : (modelData.key === root.selectedKey ? Util.alpha(root.accent, 0.08) : "transparent"))
          border.width: modelData.key === root.selectedKey ? 1 : 0
          border.color: Util.alpha(root.accent, 0.70)

          Behavior on color { ColorAnimation { duration: Style.duration(110) } }

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 4
            textFormat: Text.PlainText
            text: cell.modelData.day
            opacity: cell.modelData.inMonth ? 1.0 : 0.30
            color: cell.modelData.today
              ? root.accent
              : (cell.modelData.weekend ? root.muted : root.fg)
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            font.bold: cell.modelData.today || cell.modelData.key === root.selectedKey
          }

          Row {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 5
            spacing: 2
            visible: cell.modelData.events.length > 0
            Repeater {
              model: cell.modelData.events.slice(0, 4)
              delegate: Rectangle {
                required property var modelData
                width: 4
                height: 4
                radius: 2
                color: root.eventColor(modelData)
              }
            }
          }

          MouseArea {
            id: cellArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.selectCell(cell.modelData)
          }
        }
      }
    }

    Rectangle {
      width: parent.width
      height: 1
      color: Util.alpha(root.fg, 0.10)
      visible: root.showDividers
    }

    Item {
      width: parent.width
      height: 20
      Text {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.selectedLabel()
        color: root.fg
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 0.6
      }
      Text {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "W" + root.isoWeek(root.selectedDate.getFullYear(), root.selectedDate.getMonth(), root.selectedDate.getDate())
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 0.8
      }
    }
  }

  // ---- Right: agenda from synced Google / Apple feeds --------------------
  Item {
    id: agendaPane
    x: root.leftWidth + 18
    y: 0
    width: root.agendaWidth
    height: root.implicitHeight

    Flickable {
      id: agendaFlick
      anchors.fill: parent
      contentWidth: width
      contentHeight: agendaColumn.implicitHeight
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      interactive: contentHeight > height

      Column {
        id: agendaColumn
        width: agendaFlick.width
        spacing: 8

        Item {
          width: parent.width
          height: 22
          Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "AGENDA"
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 1.2
          }
          Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: {
                var parts = []
                if (root.feedCount > 0) parts.push(root.feedCount + " FEEDS")
                var sync = root.eventsData && root.eventsData.lastSyncedFormatted ? String(root.eventsData.lastSyncedFormatted) : ""
                if (sync !== "") parts.push("SYNC " + sync)
                return parts.join(" · ")
              }
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 0.7
            }
            Rectangle {
              id: almanacButton
              anchors.verticalCenter: parent.verticalCenter
              width: almanacLabel.implicitWidth + 16
              height: 22
              radius: 7
              color: almanacArea.containsMouse ? Util.alpha(root.fg, 0.10) : "transparent"
              border.width: 1
              border.color: almanacArea.containsMouse ? Util.alpha(root.fg, 0.18) : "transparent"
              Text {
                id: almanacLabel
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "ALMANAC"
                color: root.fg
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.letterSpacing: 0.8
              }
              MouseArea {
                id: almanacArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.openAlmanac()
              }
            }
          }
        }

        Rectangle {
          width: parent.width
          height: 1
          color: Util.alpha(root.fg, 0.10)
          visible: root.showDividers
        }

        // Selected day's events
        Column {
          visible: root.dayEvents.length > 0
          width: parent.width
          spacing: 6

          Text {
            textFormat: Text.PlainText
            text: root.dayEvents.length === 1 ? "1 EVENT" : root.dayEvents.length + " EVENTS"
            color: root.fg
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 0.8
          }

          Repeater {
            model: root.dayEvents
            delegate: EventCard {
              required property var modelData
              event: modelData
            }
          }
        }

        // Empty selected day
        Rectangle {
          visible: root.dayEvents.length === 0
          width: parent.width
          height: 46
          radius: 10
          color: Util.alpha(root.fg, 0.035)
          border.width: 1
          border.color: Util.alpha(root.fg, 0.07)
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "NO EVENTS SCHEDULED"
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 0.9
          }
        }

        // Upcoming events from all feeds
        Column {
          visible: root.upcoming.length > 0 && (root.dayEvents.length === 0 || root.upcoming.length > 0)
          width: parent.width
          spacing: 6

          Text {
            visible: root.dayEvents.length === 0
            textFormat: Text.PlainText
            text: "COMING UP"
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 1.0
          }

          Repeater {
            model: root.dayEvents.length === 0 ? root.upcoming : []
            delegate: EventCard {
              required property var modelData
              event: modelData
              showDay: true
            }
          }
        }

        Text {
          visible: root.dayEvents.length === 0 && root.upcoming.length === 0
          width: parent.width
          textFormat: Text.PlainText
          text: "Nothing on the calendar in the next 7 days."
          color: root.muted
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.Wrap
          horizontalAlignment: Text.AlignHCenter
        }
      }
    }
  }
}
