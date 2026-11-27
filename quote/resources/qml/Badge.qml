import QtQuick

// 通用状态徽标：实心用于主操作，描边用于状态标签。
Rectangle {
    id: root
    property string label: ""
    property color tone: "#4c8dff"
    property bool solid: false
    property int pointSize: 12

    implicitWidth: row.implicitWidth + 20
    implicitHeight: 26
    radius: 13
    color: solid ? tone : Qt.alpha(tone, 0.13)
    border.width: solid ? 0 : 1
    border.color: Qt.alpha(tone, 0.5)

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6
        Rectangle {
            width: 6
            height: 6
            radius: 3
            color: root.solid ? "#ffffff" : root.tone
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            text: root.label
            color: root.solid ? "#ffffff" : root.tone
            font.pixelSize: root.pointSize
            font.bold: true
        }
    }
}
