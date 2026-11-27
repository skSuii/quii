import QtQuick
import QtQuick.Layouts

// 屏幕 ③：成本测算 —— 确定性计算 + 口径不重复 + 人工覆盖留痕
Item {
    id: root
    property QtObject theme: null
    property QtObject caseData: null
    property string basis: "supplier"        // supplier | material
    property real freight: caseData ? caseData.freightDefault : 2.0
    property bool overridden: false
    property bool showExport: false
    property bool exported: false

    signal backToInquiry()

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

    function money(v) {
        var s = v.toFixed(2)
        var parts = s.split(".")
        parts[0] = parts[0].replace(/\B(?=(\d{3})+(?!\d))/g, ",")
        return parts.join(".")
    }

    function compute() {
        var materialCost = caseData ? caseData.materialUnit * caseData.weightPerSheet : 195.0
        var supplier     = caseData ? caseData.supplierPrice : 198.0
        var purchase     = basis === "supplier" ? supplier : materialCost
        var reference    = basis === "supplier" ? materialCost : supplier
        var pack         = caseData ? caseData.packaging : 1.0
        var rate         = caseData ? caseData.markupRate : 0.10
        var qty          = caseData ? caseData.quantity : 200
        var subtotal     = purchase + freight + pack
        var unit         = Math.round(subtotal * (1 + rate) * 100) / 100
        var total        = Math.round(unit * qty * 100) / 100
        return {
            materialCost: materialCost, supplier: supplier, purchase: purchase,
            reference: reference, packaging: pack, subtotal: subtotal,
            unit: unit, total: total, qty: qty,
            basisLabel: basis === "supplier" ? "供应商报价 SQ-021" : "材料价格换算 MP-018"
        }
    }

    function buildSteps(res) {
        return [
            { n: 1, label: "商品与规格",  formula: "P1001 · H62 铜板 · 2.0 mm", value: "已确认",
              badge: "人工确认",       kind: "human" },
            { n: 2, label: "数量与单位",  formula: "取自当前消息",               value: res.qty + " 张",
              badge: "原文识别",       kind: "human" },
            { n: 3, label: "材料参考成本", formula: "3.00 kg × 65.00 元/kg",       value: money(res.reference) + " 元/张",
              badge: "参考 · 不入合计", kind: "ref" },
            { n: 4, label: "采购成本基准", formula: res.basisLabel,                value: money(res.purchase) + " 元/张",
              badge: "程序计算",       kind: "calc" },
            { n: 5, label: "运费",        formula: overridden ? "原值 2.00 · 原因：客户偏远" : "来源：供应商计费口径",
              value: money(freight) + " 元/张", badge: overridden ? "人工覆盖" : "程序计算",
              kind: overridden ? "override" : "calc" },
            { n: 6, label: "包装及其他",  formula: "已确认费用",                  value: money(res.packaging) + " 元/张",
              badge: "程序计算",       kind: "calc" },
            { n: 7, label: "核算成本合计", formula: "采购 + 运费 + 包装",           value: money(res.subtotal) + " 元/张",
              badge: "程序计算",       kind: "calc" },
            { n: 8, label: "加价 10%",    formula: "规则 RULE-METAL-TRADE-01 v3",  value: money(res.unit) + " 元/张",
              badge: "程序计算",       kind: "calc" },
            { n: 9, label: "总价",        formula: money(res.unit) + " × " + res.qty + " 张",
              value: money(res.total) + " 元", badge: "程序计算", kind: "calc" }
        ]
    }

    function kindTone(k) {
        if (k === "human") return green
        if (k === "ref") return purple
        if (k === "override") return amber
        return accent
    }

    readonly property var result: compute()
    readonly property var stepList: buildSteps(result)

    Rectangle {
        id: titleBar
        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
        height: 52
        color: panelAlt
        Rectangle { anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                    height: 1; color: border }
        RowLayout {
            anchors.fill: parent; anchors.leftMargin: 20; anchors.rightMargin: 20
            Text { text: "③ 成本测算"; color: txt; font.pixelSize: 19; font.bold: true }
            Text { text: "确定性计算 · 口径不重复 · 人工覆盖留痕"; color: sub; font.pixelSize: 13 }
            Item { Layout.fillWidth: true }
            Badge { label: "F-14 / F-15 同输入同规则结果一致"; tone: green; pointSize: 11 }
        }
    }

    Item {
        anchors.top: titleBar.bottom; anchors.bottom: parent.bottom
        anchors.left: parent.left; anchors.right: parent.right
        anchors.margins: 16

        // ---------- 左栏：输入 / 规则 / 结果 ----------
        Rectangle {
            id: leftCol
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 300
            color: panel; radius: 10
            border.width: 1; border.color: border
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 14; spacing: 9

                Text { text: "本次输入"; color: txt; font.pixelSize: 15; font.bold: true }

                Rectangle {
                    Layout.fillWidth: true; Layout.preferredHeight: 70
                    radius: 8; color: panelAlt; border.width: 1; border.color: border
                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 10; spacing: 2
                        Text { text: "商品  P1001 · H62 铜板"; color: txt; font.pixelSize: 12; font.bold: true }
                        Text { text: "规格  2.0 mm · 200 张"; color: sub; font.pixelSize: 11 }
                        Text { text: "来源  客户历史报价 + 人工确认"; color: green; font.pixelSize: 10 }
                    }
                }

                Text { text: "成本基准（二选一）"; color: sub; font.pixelSize: 11; Layout.topMargin: 2 }

                Rectangle {
                    Layout.fillWidth: true; Layout.preferredHeight: 50; radius: 8
                    color: basis === "supplier" ? Qt.alpha(accent, 0.18) : panelAlt
                    border.width: basis === "supplier" ? 2 : 1
                    border.color: basis === "supplier" ? accent : border
                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 9; spacing: 1
                        Text { text: "供应商报价 SQ-021"; color: txt; font.pixelSize: 12; font.bold: true }
                        Text { text: "198.00 元/张 · 含税未含运费"; color: sub; font.pixelSize: 10 }
                    }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: root.basis = "supplier" }
                }
                Rectangle {
                    Layout.fillWidth: true; Layout.preferredHeight: 50; radius: 8
                    color: basis === "material" ? Qt.alpha(accent, 0.18) : panelAlt
                    border.width: basis === "material" ? 2 : 1
                    border.color: basis === "material" ? accent : border
                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 9; spacing: 1
                        Text { text: "材料价格换算 MP-018"; color: txt; font.pixelSize: 12; font.bold: true }
                        Text { text: "65.00 元/kg × 3.00 kg = 195.00 元/张"; color: sub; font.pixelSize: 10 }
                    }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: root.basis = "material" }
                }

                Rectangle {
                    Layout.fillWidth: true; Layout.preferredHeight: 50; radius: 8
                    color: Qt.alpha(amber, 0.10); border.width: 1; border.color: Qt.alpha(amber, 0.4)
                    Text {
                        anchors.fill: parent; anchors.margins: 9
                        text: "规则：另一项自动变为参考值，不重复计入合计。"
                        color: amber; font.pixelSize: 11; wrapMode: Text.WrapAnywhere
                        verticalAlignment: Text.AlignVCenter
                    }
                }

                Rectangle {
                    Layout.fillWidth: true; Layout.preferredHeight: 50; radius: 8
                    color: panelAlt; border.width: 1; border.color: border
                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 9; spacing: 1
                        Text { text: "规则 RULE-METAL-TRADE-01 · v3"; color: txt; font.pixelSize: 11; font.bold: true }
                        Text { text: "已使用版本不可修改 · ROUND_HALF_UP"; color: sub; font.pixelSize: 10 }
                    }
                }

                // 结果卡片
                Rectangle {
                    Layout.fillWidth: true; Layout.preferredHeight: 140
                    radius: 10
                    color: Qt.alpha(green, 0.10)
                    border.width: 1; border.color: Qt.alpha(green, 0.45)
                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 12; spacing: 3
                        Text { text: "内部报价草稿 · 参考总价"; color: sub; font.pixelSize: 11 }
                        Text { text: money(root.result.total); color: green
                               font.pixelSize: 28; font.bold: true }
                        Text { text: "单价 " + money(root.result.unit) + " 元/张 × "
                                     + root.result.qty + " 张"
                               color: txt; font.pixelSize: 11 }
                        Item { Layout.fillHeight: true }
                        Badge { label: "草稿 v1 · 待审核"; tone: amber; pointSize: 10 }
                    }
                }

                Item { Layout.fillHeight: true }

                Rectangle {
                    Layout.fillWidth: true; Layout.preferredHeight: 42; radius: 8
                    color: green
                    Text { anchors.centerIn: parent; text: "导出内部草稿（Excel / PDF）"
                           color: "#ffffff"; font.pixelSize: 12; font.bold: true }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: root.showExport = true }
                }
                Text {
                    visible: root.exported
                    Layout.fillWidth: true
                    text: "✓ 已生成导出记录（演示），审计已留痕。"
                    color: green; font.pixelSize: 10; horizontalAlignment: Text.AlignHCenter
                }
                Rectangle {
                    width: 100; height: 28; radius: 6; color: Qt.alpha(accent, 0.14)
                    border.width: 1; border.color: Qt.alpha(accent, 0.5)
                    Text { anchors.centerIn: parent; text: "← 返回询价"
                           color: accent; font.pixelSize: 11; font.bold: true }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: root.backToInquiry() }
                }
            }
        }

        // ---------- 中栏：计算明细 ----------
        Rectangle {
            anchors.left: leftCol.right
            anchors.right: parent.right
            anchors.leftMargin: 14
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            color: panel; radius: 10
            border.width: 1; border.color: border
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 14; spacing: 5
                RowLayout {
                    Text { text: "计算明细（9 步）"; color: txt; font.pixelSize: 15; font.bold: true }
                    Item { Layout.fillWidth: true }
                    Text { text: "每个中间值都有来源或规则编号"; color: sub; font.pixelSize: 11 }
                }

                Repeater {
                    model: root.stepList
                    delegate: Rectangle {
                        id: stepRow
                        property var s: modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: 44
                        radius: 7
                        color: panelAlt
                        border.width: 1
                        border.color: s.n === 9 ? Qt.alpha(green, 0.6) : border

                        Row {
                            anchors.fill: parent
                            anchors.margins: 9
                            spacing: 12

                            Rectangle {
                                width: 26; height: 26; radius: 13
                                anchors.verticalCenter: parent.verticalCenter
                                color: Qt.alpha(kindTone(stepRow.s.kind), 0.16)
                                Text { anchors.centerIn: parent; text: stepRow.s.n
                                       color: kindTone(stepRow.s.kind); font.bold: true; font.pixelSize: 11 }
                            }

                            Column {
                                width: 230
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 1
                                Text { text: stepRow.s.label; color: txt; font.pixelSize: 12; font.bold: true }
                                Text { width: 225
                                       text: stepRow.s.formula; color: sub; font.pixelSize: 10
                                       elide: Text.ElideRight }
                            }

                            Badge {
                                anchors.verticalCenter: parent.verticalCenter
                                label: stepRow.s.badge
                                tone: kindTone(stepRow.s.kind)
                                pointSize: 10
                            }

                            Text {
                                width: 130
                                anchors.verticalCenter: parent.verticalCenter
                                horizontalAlignment: Text.AlignRight
                                text: stepRow.s.value
                                color: stepRow.s.n === 9 ? green : txt
                                font.pixelSize: stepRow.s.n === 9 ? 14 : 12
                                font.bold: stepRow.s.n === 9
                            }

                            Rectangle {
                                visible: stepRow.s.n === 5
                                width: 56; height: 24; radius: 5
                                anchors.verticalCenter: parent.verticalCenter
                                color: Qt.alpha(amber, 0.14)
                                border.width: 1; border.color: Qt.alpha(amber, 0.5)
                                Text { anchors.centerIn: parent
                                       text: root.overridden ? "还原" : "覆盖"
                                       color: amber; font.pixelSize: 10; font.bold: true }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.overridden = !root.overridden
                                        root.freight = root.overridden ? 2.50 : caseData.freightDefault
                                    }
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true; Layout.preferredHeight: 30; radius: 6
                    color: Qt.alpha(red, 0.10); border.width: 1; border.color: Qt.alpha(red, 0.4)
                    Text {
                        anchors.centerIn: parent
                        text: "风险：宽度、长度、交货期仍缺失 · 最终报价由报价员审核，不自动对客"
                        color: red; font.pixelSize: 11
                    }
                }
            }
        }
    }

    // 导出确认浮层
    Rectangle {
        id: overlay
        anchors.fill: parent
        color: Qt.alpha("#000000", 0.68)
        visible: root.showExport
        z: 50
        MouseArea { anchors.fill: parent; onClicked: root.showExport = false }

        Rectangle {
            anchors.centerIn: parent
            width: 520; height: 360
            radius: 12
            color: panel
            border.width: 1; border.color: border
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 20; spacing: 10
                Text { text: "导出内部报价草稿 · 预览"; color: txt; font.pixelSize: 17; font.bold: true }
                Rectangle {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    radius: 8; color: panelAlt; border.width: 1; border.color: border
                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 14; spacing: 6
                        Text { text: "客户        " + (caseData ? caseData.customer : ""); color: txt; font.pixelSize: 12 }
                        Text { text: "商品        P1001 · H62 铜板 · 2.0 mm"; color: txt; font.pixelSize: 12 }
                        Text { text: "数量        " + root.result.qty + " 张"; color: txt; font.pixelSize: 12 }
                        Text { text: "单价        " + money(root.result.unit) + " 元/张"; color: txt; font.pixelSize: 12 }
                        Text { text: "总价        " + money(root.result.total) + " 元"; color: green; font.pixelSize: 12; font.bold: true }
                        Text { text: "审批        待审核（草稿）"; color: amber; font.pixelSize: 12 }
                        Item { Layout.fillHeight: true }
                        Text { text: "对客文件默认不含供应商、材料成本与内部利润；\n导出的数字均可回到本任务证据链。"
                               color: sub; font.pixelSize: 10; wrapMode: Text.WrapAnywhere }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Item { Layout.fillWidth: true }
                    Rectangle {
                        width: 88; height: 34; radius: 6
                        color: Qt.alpha(sub, 0.14)
                        Text { anchors.centerIn: parent; text: "取消"; color: txt; font.pixelSize: 12 }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: root.showExport = false }
                    }
                    Rectangle {
                        width: 132; height: 34; radius: 6; color: green
                        Text { anchors.centerIn: parent; text: "确认导出（演示）"
                               color: "#ffffff"; font.pixelSize: 12; font.bold: true }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: { root.exported = true; root.showExport = false }
                        }
                    }
                }
            }
        }
    }
}
