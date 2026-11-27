import QtQuick
import QtQuick.Layouts

// 屏幕 ④：数据底座 —— 直接操作 C++ 内核与 SQLite 真实数据
Item {
    id: root
    property QtObject theme: null
    property QtObject caseData: null

    readonly property color panel:    theme ? theme.panel    : "#18233a"
    readonly property color panelAlt: theme ? theme.panelAlt : "#1f2c48"
    readonly property color border:   theme ? theme.border   : "#2b3c5e"
    readonly property color txt:      theme ? theme.text     : "#e8eefb"
    readonly property color sub:      theme ? theme.textSub  : "#94a6c6"
    readonly property color accent:   theme ? theme.accent   : "#4c8dff"
    readonly property color green:    theme ? theme.green    : "#35c07a"
    readonly property color amber:    theme ? theme.amber    : "#ffb020"
    readonly property color red:      theme ? theme.red      : "#ff5c6c"

    Rectangle {
        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
        height: 52; color: panelAlt
        Rectangle { anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                    height: 1; color: border }
        RowLayout {
            anchors.fill: parent; anchors.leftMargin: 20; anchors.rightMargin: 20
            Text { text: "④ 数据底座"; color: txt; font.pixelSize: 19; font.bold: true }
            Text { text: "Qt 6 + C++ 业务内核 · SQLite 真实持久化"; color: sub; font.pixelSize: 13 }
            Item { Layout.fillWidth: true }
            Badge { label: "F-01 / F-14 / F-19 / F-20"; tone: green; pointSize: 11 }
        }
    }

    RowLayout {
        anchors.top: parent.top; anchors.topMargin: 68
        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
        anchors.margins: 16; spacing: 14

        // ---------- 左：操作台 ----------
        Rectangle {
            Layout.preferredWidth: 320; Layout.fillHeight: true
            color: panel; radius: 10; border.width: 1; border.color: border
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 14; spacing: 8

                Text { text: "业务动作（C++ Q_INVOKABLE）"; color: txt; font.pixelSize: 15; font.bold: true }
                Rectangle {
                    Layout.fillWidth: true; Layout.preferredHeight: 46; radius: 6
                    color: Qt.alpha(accent, 0.10); border.width: 1; border.color: Qt.alpha(accent, 0.4)
                    Text { anchors.fill: parent; anchors.margins: 8; text: caseData.dbStats
                           color: accent; font.pixelSize: 10; wrapMode: Text.WrapAnywhere
                           verticalAlignment: Text.AlignVCenter }
                }

                Button { text: "重新分析（三路召回）"; accent: root.accent; panel: root.panelAlt
                         borderColor: root.border; onClicked: workbench.analyze() }
                Button { text: "补全规格：宽度 1000 mm"; accent: root.green; panel: root.panelAlt
                         borderColor: root.border; onClicked: workbench.confirmField(5, "1000") }
                Button { text: "补全规格：长度 2000 mm"; accent: root.green; panel: root.panelAlt
                         borderColor: root.border; onClicked: workbench.confirmField(6, "2000") }
                Button { text: "生成草稿（供应商基准）"; accent: root.accent; panel: root.panelAlt
                         borderColor: root.border; onClicked: workbench.createDraft("supplier", 2.0, 1.0) }
                Button { text: "重算草稿（材料基准）"; accent: root.purple; panel: root.panelAlt
                         borderColor: root.border; onClicked: workbench.createDraft("material", 2.0, 1.0) }
                Button { text: "提交审核"; accent: root.amber; panel: root.panelAlt
                         borderColor: root.border; onClicked: workbench.submitDraft() }
                Button { text: "审核通过"; accent: root.green; panel: root.panelAlt
                         borderColor: root.border; onClicked: workbench.approveDraft(true, "价格与依据核对无误") }
                Button { text: "退回草稿"; accent: root.red; panel: root.panelAlt
                         borderColor: root.border; onClicked: workbench.approveDraft(false, "规格需复核") }
                Button { text: "导出内部草稿"; accent: root.accent; panel: root.panelAlt
                         borderColor: root.border; onClicked: exportPreview.text = workbench.exportDraft() }
                Button { text: "备份数据库"; accent: root.green; panel: root.panelAlt
                         borderColor: root.border; onClicked: workbench.backup() }

                Rectangle {
                    Layout.fillWidth: true; Layout.preferredHeight: 40; radius: 6
                    color: Qt.alpha(red, 0.10); border.width: 1; border.color: Qt.alpha(red, 0.4)
                    Text { anchors.fill: parent; anchors.margins: 8
                           text: (caseData.lastError.length > 0 ? "错误：" + caseData.lastError : "状态：" + caseData.status)
                           color: caseData.lastError.length > 0 ? red : green
                           font.pixelSize: 10; wrapMode: Text.WrapAnywhere
                           verticalAlignment: Text.AlignVCenter }
                }
                Item { Layout.fillHeight: true }
            }
        }

        // ---------- 中：实时数据表 ----------
        Rectangle {
            Layout.fillWidth: true; Layout.fillHeight: true
            color: panel; radius: 10; border.width: 1; border.color: border
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 14; spacing: 6

                Text { text: "询价任务（SQLite）"; color: txt; font.pixelSize: 14; font.bold: true }
                Repeater {
                    model: caseData.tasks
                    delegate: Rectangle {
                        Layout.fillWidth: true; Layout.preferredHeight: 34; radius: 5
                        color: panelAlt; border.width: 1; border.color: border
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 9; anchors.rightMargin: 9
                            Text { text: "#" + modelData.id + "  " + modelData.customer_name
                                   color: txt; font.pixelSize: 11; Layout.fillWidth: true; elide: Text.ElideRight }
                            Text { text: modelData.status + "  v" + modelData.content_version
                                   color: accent; font.pixelSize: 10 }
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: workbench.selectTask(modelData.id) }
                    }
                }

                Text { text: "价格快照（供应商 / 材料 / 库存）"; color: txt; font.pixelSize: 14; font.bold: true
                       Layout.topMargin: 4 }
                Repeater {
                    model: caseData.snapshots
                    delegate: Rectangle {
                        Layout.fillWidth: true; Layout.preferredHeight: 30; radius: 5
                        color: panelAlt; border.width: 1; border.color: border
                        Text {
                            anchors.fill: parent; anchors.margins: 8
                            text: "SQ-" + modelData.id + "  " + (modelData.price_minor / 100).toFixed(2) + " 元/" +
                                  modelData.unit_code + "   材料参考 " + (modelData.material_minor / 100).toFixed(2) +
                                  " 元/kg   库存 " + modelData.qty_text
                            color: txt; font.pixelSize: 10; verticalAlignment: Text.AlignVCenter
                        }
                    }
                }

                Text { text: "草稿版本"; color: txt; font.pixelSize: 14; font.bold: true; Layout.topMargin: 4 }
                Repeater {
                    model: caseData.drafts
                    delegate: Rectangle {
                        Layout.fillWidth: true; Layout.preferredHeight: 30; radius: 5
                        color: panelAlt; border.width: 1; border.color: border
                        Text { anchors.fill: parent; anchors.margins: 8
                               text: "草稿 #" + modelData.id + " v" + modelData.version + "  " +
                                     modelData.status + "  " + (modelData.total_minor / 100).toFixed(2) + " 元"
                               color: modelData.status === "approved" ? green : amber
                               font.pixelSize: 10; verticalAlignment: Text.AlignVCenter }
                    }
                }
                Text { id: exportPreview; text: ""; color: sub; font.pixelSize: 10
                       Layout.fillWidth: true; wrapMode: Text.WrapAnywhere; Layout.maximumHeight: 90 }
            }
        }

        // ---------- 右：审计 / 导入 / 计算步骤 ----------
        Rectangle {
            Layout.preferredWidth: 350; Layout.fillHeight: true
            color: panel; radius: 10; border.width: 1; border.color: border
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 14; spacing: 6
                Text { text: "审计日志（与事务同提交）"; color: txt; font.pixelSize: 14; font.bold: true }
                Repeater {
                    model: caseData.audit
                    delegate: Rectangle {
                        Layout.fillWidth: true; Layout.preferredHeight: 38; radius: 5
                        color: panelAlt; border.width: 1; border.color: border
                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: 7; spacing: 0
                            Text { text: modelData.action; color: accent; font.pixelSize: 11; font.bold: true }
                            Text { text: modelData.object_type + " #" + modelData.object_id + " · " +
                                         modelData.trace_id; color: sub; font.pixelSize: 9
                                   elide: Text.ElideRight }
                        }
                    }
                }
                Text { text: "成本计算步骤（定点整数）"; color: txt; font.pixelSize: 14; font.bold: true
                       Layout.topMargin: 4 }
                Repeater {
                    model: caseData.steps
                    delegate: RowLayout {
                        Layout.fillWidth: true
                        Text { text: modelData.n + " " + modelData.label; color: txt; font.pixelSize: 10
                               Layout.fillWidth: true }
                        Text { text: modelData.value; color: modelData.kind === "ref" ? purple : green
                               font.pixelSize: 10 }
                    }
                }
            }
        }
    }

    component Button: Rectangle {
        id: btn
        property string text: ""
        property color accent: "#4c8dff"
        property color panel: "#1f2c48"
        property color borderColor: "#2b3c5e"
        signal clicked()
        Layout.fillWidth: true; Layout.preferredHeight: 34; radius: 6
        color: panel; border.width: 1; border.color: borderColor
        Text { anchors.centerIn: parent; text: btn.text; color: btn.accent
               font.pixelSize: 11; font.bold: true }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: btn.clicked() }
    }
}
