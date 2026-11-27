import QtQuick
import QtQuick.Layouts

// 屏幕 ②：证据链 —— 每个数字都能回到原始记录
Item {
    id: root
    property QtObject theme: null
    property QtObject caseData: null
    property int selectedId: 312

    signal backToInquiry()
    signal openCost()

    readonly property color panel:    theme ? theme.panel    : "#18233a"
    readonly property color panelAlt: theme ? theme.panelAlt : "#1f2c48"
    readonly property color border:   theme ? theme.border   : "#2b3c5e"
    readonly property color txt:      theme ? theme.text     : "#e8eefb"
    readonly property color sub:      theme ? theme.textSub  : "#94a6c6"
    readonly property color accent:   theme ? theme.accent   : "#4c8dff"
    readonly property color green:    theme ? theme.green    : "#35c07a"
    readonly property color amber:    theme ? theme.amber    : "#ffb020"
    readonly property color red:      theme ? theme.red      : "#ff5c6c"
    readonly property color purple:   theme ? theme.purple   : "#a274ff"

    function typeInfo(t) {
        if (t === "message")         return ["原消息", accent]
        if (t === "quote_line")      return ["历史报价行", green]
        if (t === "supplier_quote")  return ["供应商报价", amber]
        if (t === "material_price")  return ["材料价格", purple]
        if (t === "pricing_rule")    return ["成本规则", red]
        return [t, sub]
    }

    function currentEvidence() {
        var list = caseData ? caseData.evidence : []
        for (var i = 0; i < list.length; i++)
            if (list[i].id === root.selectedId) return list[i]
        return list.length ? list[0] : null
    }

    Rectangle {
        id: titleBar
        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
        height: 52
        color: panelAlt
        Rectangle { anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                    height: 1; color: border }
        RowLayout {
            anchors.fill: parent; anchors.leftMargin: 20; anchors.rightMargin: 20
            Text { text: "② 证据链"; color: txt; font.pixelSize: 19; font.bold: true }
            Text { text: "每条引用都能定位到真实来源"; color: sub; font.pixelSize: 13 }
            Item { Layout.fillWidth: true }
            Badge { label: "F-17 证据面板"; tone: green; pointSize: 11 }
        }
    }

    RowLayout {
        anchors.top: titleBar.bottom
        anchors.bottom: banner.top
        anchors.left: parent.left; anchors.right: parent.right
        anchors.margins: 16
        spacing: 14

        // 左：证据时间线
        Rectangle {
            Layout.preferredWidth: 360
            Layout.fillHeight: true
            color: panel; radius: 10
            border.width: 1; border.color: border
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 14; spacing: 8
                Text { text: "引用列表（5）"; color: txt; font.pixelSize: 15; font.bold: true }
                Text { text: "trace_id：" + (caseData ? caseData.traceId : ""); color: sub; font.pixelSize: 10 }

                Repeater {
                    model: caseData ? caseData.evidence : []
                    delegate: Rectangle {
                        id: evRow
                        property var e: modelData
                        property var ti: typeInfo(modelData.type)
                        Layout.fillWidth: true
                        Layout.preferredHeight: 62
                        radius: 7
                        color: root.selectedId === e.id ? Qt.alpha(accent, 0.16) : panelAlt
                        border.width: root.selectedId === e.id ? 2 : 1
                        border.color: root.selectedId === e.id ? accent : border
                        RowLayout {
                            anchors.fill: parent; anchors.margins: 9
                            Rectangle {
                                width: 34; height: 34; radius: 17
                                color: Qt.alpha(evRow.ti[1], 0.18)
                                Text { anchors.centerIn: parent; text: evRow.e.id
                                       color: evRow.ti[1]; font.bold: true; font.pixelSize: 12 }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 2
                                Text { text: evRow.e.title; color: txt; font.pixelSize: 12; font.bold: true }
                                Text { text: evRow.e.time + "  ·  " + evRow.e.source
                                       color: sub; font.pixelSize: 10; elide: Text.ElideRight }
                            }
                            Badge { label: evRow.ti[0]; tone: evRow.ti[1]; pointSize: 10 }
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: root.selectedId = evRow.e.id }
                    }
                }
            }
        }

        // 右：证据详情
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: panel; radius: 10
            border.width: 1; border.color: border
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 18; spacing: 12
                RowLayout {
                    Text {
                        text: currentEvidence() ? currentEvidence().title : ""
                        color: txt; font.pixelSize: 18; font.bold: true
                        Layout.fillWidth: true
                    }
                    Badge {
                        label: currentEvidence() ? ("ID " + currentEvidence().id) : ""
                        tone: accent; pointSize: 11
                    }
                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    rowSpacing: 8; columnSpacing: 20
                    Text { text: "来源"; color: sub; font.pixelSize: 11; Layout.preferredWidth: 60 }
                    Text { text: currentEvidence() ? currentEvidence().source : ""
                           color: txt; font.pixelSize: 12; Layout.fillWidth: true }
                    Text { text: "定位"; color: sub; font.pixelSize: 11 }
                    Text { text: currentEvidence() ? currentEvidence().locator : ""
                           color: txt; font.pixelSize: 12; Layout.fillWidth: true }
                    Text { text: "时间"; color: sub; font.pixelSize: 11 }
                    Text { text: currentEvidence() ? currentEvidence().time : ""
                           color: txt; font.pixelSize: 12; Layout.fillWidth: true }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 130
                    radius: 8
                    color: panelAlt
                    border.width: 1; border.color: border
                    Text {
                        anchors.fill: parent; anchors.margins: 14
                        text: "\u201C" + (currentEvidence() ? currentEvidence().body : "") + "\u201D"
                        color: txt; font.pixelSize: 14; wrapMode: Text.WrapAnywhere
                        verticalAlignment: Text.AlignVCenter
                        lineHeight: 1.5
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 58
                    radius: 8
                    color: Qt.alpha(amber, 0.10)
                    border.width: 1; border.color: Qt.alpha(amber, 0.4)
                    Text {
                        anchors.fill: parent; anchors.margins: 12
                        text: "说明：" + (currentEvidence() ? currentEvidence().note : "")
                        color: amber; font.pixelSize: 12; wrapMode: Text.WrapAnywhere
                        verticalAlignment: Text.AlignVCenter
                    }
                }

                Item { Layout.fillHeight: true }
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: "模型不能编造单号或价格；无证据时显示空状态。"
                           color: sub; font.pixelSize: 11; Layout.fillWidth: true }
                    Rectangle {
                        width: 100; height: 32; radius: 6; color: Qt.alpha(accent, 0.14)
                        border.width: 1; border.color: Qt.alpha(accent, 0.5)
                        Text { anchors.centerIn: parent; text: "返回询价"
                               color: accent; font.pixelSize: 12; font.bold: true }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: root.backToInquiry() }
                    }
                    Rectangle {
                        width: 120; height: 32; radius: 6; color: accent
                        Text { anchors.centerIn: parent; text: "进入成本测算"
                               color: "#ffffff"; font.pixelSize: 12; font.bold: true }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: root.openCost() }
                    }
                }
            }
        }
    }

    Rectangle {
        id: banner
        anchors.bottom: parent.bottom
        anchors.left: parent.left; anchors.right: parent.right
        anchors.margins: 16
        height: 40
        radius: 8
        color: Qt.alpha(purple, 0.10)
        border.width: 1; border.color: Qt.alpha(purple, 0.4)
        RowLayout {
            anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12
            Text { text: "创新点：同一字段出现多个值时并列展示，不自动选一个；模型返回证据 ID 必须存在且有权访问。"
                   color: purple; font.pixelSize: 12; font.bold: true; Layout.fillWidth: true }
        }
    }
}
