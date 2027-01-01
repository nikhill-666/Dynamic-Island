import QtQuick
import QtQuick.Layouts
import qs.Commons

// The Met Office NSWWS warning impact/likelihood matrix (4x4), as shown in the
// official NSWWS overview ("Warning Impact Matrix").
//
//   columns = impact   (Very low, Low, Medium, High)   -> warningImpact 1..4
//   rows    = likelihood (Very likely ... Very unlikely) -> warningLikelihood 1..4
//
// Cell colours are taken from the Met Office's own matrix graphic:
// yellow, amber, red; grey here is rendered as a faint "no warning" cell.
// Warnings passed to `warnings` tick the cell they map to (impact-1, 4-likelihood).
Item {
  id: root

  property var warnings: []
  property color foreground: "#ffffff"
  property string fontFamily: Style.font.family
  property color accent: "#7aa2f7"
  readonly property bool active: (warnings && warnings.length) > 0

  readonly property int rows: 4
  readonly property int cols: 4
  readonly property real cell: Style.space(34)
  readonly property real gap: Style.space(2)
  readonly property real labelW: Style.space(88)
  readonly property real headerH: Style.space(26)

  readonly property var rowLabels: ["Very likely", "Likely", "Unlikely", "Very unlikely"]
  readonly property var colLabels: ["Very low", "Low", "Medium", "High"]

  // grid[row][col]: impact columns, likelihood rows, Met Office colours.
  readonly property var grid: [
    ["#DEDEDE", "#F0E020", "#F09000", "#C00030"],
    ["#DEDEDE", "#F0E020", "#F09000", "#F09000"],
    ["#DEDEDE", "#DEDEDE", "#F0E020", "#F09000"],
    ["#DEDEDE", "#DEDEDE", "#F0E020", "#F0E020"]
  ]

  function isNoWarningCell(row, col) {
    var hex = (root.grid[row] || [])[col] || "#DEDEDE"
    return hex === "#DEDEDE"
  }

  function fillFor(row, col) {
    // No warnings in effect: every cube stays grey. Warnings active: cubes
    // take their official risk colours (yellow/amber/red) from the matrix.
    if (!root.active) return Util.alpha(root.foreground, 0.18)
    if (isNoWarningCell(row, col)) return Util.alpha(root.foreground, 0.12)
    return (root.grid[row] || [])[col] || "#DEDEDE"
  }

  function borderFor(row, col) {
    if (root.isTickCell(row, col)) return root.accent
    return Util.alpha(root.foreground, 0.16)
  }

  function borderWidthFor(row, col) {
    return root.isTickCell(row, col) ? 2 : 1
  }

  function cellFor(w) {
    var impact = Math.max(0, Math.min(3, Number(w && w.impact) - 1))
    var likelihood = Math.max(0, Math.min(3, 4 - Number(w && w.likelihood)))
    return { row: likelihood, col: impact }
  }

  function isTickCell(row, col) {
    var ws = root.warnings || []
    for (var i = 0; i < ws.length; i++) {
      var c = root.cellFor(ws[i])
      if (c.row === row && c.col === col) return true
    }
    return false
  }

  implicitWidth: gridLayout.implicitWidth
  implicitHeight: gridLayout.implicitHeight

  GridLayout {
    id: gridLayout
    columns: root.cols + 1
    columnSpacing: root.gap
    rowSpacing: root.gap

    // Impact column headers.
    Repeater {
      model: root.cols
      delegate: Text {
        required property int index
        Layout.row: 0
        Layout.column: index + 1
        Layout.preferredWidth: root.cell
        Layout.preferredHeight: root.headerH
        text: root.colLabels[index]
        color: Util.alpha(root.foreground, 0.6)
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
      }
    }

    // Likelihood row labels.
    Repeater {
      model: root.rows
      delegate: Text {
        required property int index
        Layout.row: index + 1
        Layout.column: 0
        Layout.preferredWidth: root.labelW
        Layout.preferredHeight: root.cell
        text: root.rowLabels[index]
        color: Util.alpha(root.foreground, 0.6)
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        horizontalAlignment: Text.AlignRight
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        textFormat: Text.PlainText
      }
    }

    // 4x4 cell grid (single flat repeater; row/col derived from index).
    Repeater {
      model: root.rows * root.cols
      delegate: Rectangle {
        required property int index
        readonly property int cr: Math.floor(index / root.cols)
        readonly property int cc: index % root.cols

        Layout.row: cr + 1
        Layout.column: cc + 1
        Layout.preferredWidth: root.cell
        Layout.preferredHeight: root.cell
        radius: Style.space(3)
        color: root.fillFor(cr, cc)
        border.width: root.borderWidthFor(cr, cc)
        border.color: root.borderFor(cr, cc)

        Text {
          anchors.centerIn: parent
          visible: root.isTickCell(cr, cc)
          text: "\uF00C"
          color: "#141414"
          font.family: root.fontFamily
          font.pixelSize: Style.font.iconSmall
          textFormat: Text.PlainText
        }
      }
    }
  }
}
