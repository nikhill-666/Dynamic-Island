import QtQuick

// The month at a glance: always six ISO weeks, fixed cell geometry, so the
// grid never jumps height as months change length. Each cell carries up to
// three events; the rest are counted, never hidden silently.
Item {
    id: root

    property var weeks: []
    property var weekdayNames: []
    property var eventsByDate: ({})
    property string todayKey: ""
    property string selectedKey: ""
    property var timeText: null

    signal dayClicked(string key)
    signal eventClicked(var evt)

    readonly property string mono: "CaskaydiaMono Nerd Font Mono"
    readonly property color fgColor: theme.foreground
    readonly property color accentColor: theme.accent
    readonly property color lineColor: Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.11)
    readonly property real weekColumn: 34
    readonly property real headerHeight: 30
    readonly property real cellHeight: Math.max(1, (height - headerHeight) / 6)

    Column {
        anchors.fill: parent

        Row {
            width: parent.width
            height: root.headerHeight

            Item {
                width: root.weekColumn
                height: parent.height
                Text {
                    anchors.centerIn: parent
                    text: "WK"
                    color: root.fgColor
                    opacity: 0.34
                    font.family: root.mono
                    font.pixelSize: 8
                    font.letterSpacing: 1.2
                }
            }

            Repeater {
                model: root.weekdayNames

                delegate: Item {
                    width: (root.width - root.weekColumn) / 7
                    height: parent.height
                    Text {
                        anchors.centerIn: parent
                        text: modelData
                        color: root.fgColor
                        opacity: (modelData === "SAT" || modelData === "SUN") ? 0.38 : 0.62
                        font.family: root.mono
                        font.pixelSize: 9
                        font.letterSpacing: 1.4
                    }
                }
            }
        }

        Repeater {
            model: root.weeks

            delegate: Row {
                id: weekRow
                width: root.width
                height: root.cellHeight

                Item {
                    width: root.weekColumn
                    height: parent.height

                    Rectangle {
                        anchors.right: parent.right
                        width: 1
                        height: parent.height
                        color: root.lineColor
                    }

                    Text {
                        anchors.top: parent.top
                        anchors.topMargin: 7
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: modelData.week
                        color: root.fgColor
                        opacity: modelData.days.some(function(d) { return d.today }) ? 0.8 : 0.3
                        font.family: root.mono
                        font.pixelSize: 8
                    }
                }

                Repeater {
                    model: modelData.days

                    delegate: Item {
                        id: cell
                        width: (root.width - root.weekColumn) / 7
                        height: weekRow.height

                        readonly property bool isToday: modelData.key === root.todayKey
                        readonly property bool isSelected: modelData.key === root.selectedKey
                        readonly property var dayEvents: (root.eventsByDate && root.eventsByDate[modelData.key]) || []

                        Rectangle {
                            anchors.fill: parent
                            color: cell.isSelected
                                ? Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.075)
                                : (cell.isToday
                                    ? Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.045)
                                    : (hover.hovered && modelData.inMonth
                                        ? Qt.rgba(root.fgColor.r, root.fgColor.g, root.fgColor.b, 0.045)
                                        : "transparent"))
                            Behavior on color { ColorAnimation { duration: 90 } }
                        }

                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: 1
                            color: root.lineColor
                        }

                        Rectangle {
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            anchors.right: parent.right
                            width: 1
                            color: root.lineColor
                        }

                        Rectangle {
                            anchors.fill: parent
                            color: "transparent"
                            border.width: 1
                            border.color: cell.isSelected
                                ? Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.85)
                                : "transparent"
                            z: 3
                        }

                        Column {
                            anchors.fill: parent
                            anchors.margins: 7
                            spacing: 2
                            opacity: modelData.inMonth ? 1 : 0.32

                            Item {
                                width: parent.width
                                height: 18

                                Text {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.day
                                    color: cell.isToday ? theme.accent : root.fgColor
                                    opacity: modelData.inMonth ? (cell.isToday ? 1 : 0.86) : 0.7
                                    font.family: root.mono
                                    font.pixelSize: 13
                                    font.bold: cell.isToday
                                }

                                Rectangle {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: cell.dayEvents.length > 0
                                    width: countText.implicitWidth + 8
                                    height: 14
                                    radius: 7
                                    color: Qt.rgba(root.fgColor.r, root.fgColor.g, root.fgColor.b, 0.08)

                                    Text {
                                        id: countText
                                        anchors.centerIn: parent
                                        text: cell.dayEvents.length
                                        color: root.fgColor
                                        opacity: 0.6
                                        font.family: root.mono
                                        font.pixelSize: 8
                                    }
                                }
                            }

                            Repeater {
                                model: cell.dayEvents.slice(0, 2)

                                delegate: Item {
                                    width: parent.width
                                    height: 14

                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 2
                                        height: 9
                                        radius: 1
                                        color: modelData.color || theme.accent
                                    }

                                    Text {
                                        anchors.left: parent.left
                                        anchors.leftMargin: 6
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: (root.timeText && !modelData.allDay ? root.timeText(modelData) + "  " : "") + modelData.title
                                        color: root.fgColor
                                        opacity: 0.78
                                        font.family: root.mono
                                        font.pixelSize: 8
                                        elide: Text.ElideRight
                                    }

                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                    TapHandler {
                                        onTapped: root.eventClicked(modelData)
                                    }
                                }
                            }

                            Text {
                                visible: cell.dayEvents.length > 2
                                text: "+" + (cell.dayEvents.length - 2) + " MORE"
                                color: theme.accent
                                opacity: 0.75
                                font.family: root.mono
                                font.pixelSize: 7
                                font.letterSpacing: 0.8
                            }
                        }

                        HoverHandler {
                            id: hover
                            cursorShape: Qt.PointingHandCursor
                        }

                        TapHandler {
                            onTapped: root.dayClicked(modelData.key)
                        }
                    }
                }
            }
        }
    }
}
