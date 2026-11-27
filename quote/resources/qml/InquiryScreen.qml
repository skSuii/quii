import QtQuick
import QtQuick.Layouts

// 屏幕 ①：询价任务 —— 原始资料 / 需求卡 / 可解释候选
Item {
    id: root
    property QtObject theme: null
    property QtObject caseData: null

    signal openEvidence(int evidenceId)
    signal openCost()

    readonly property color panel:      theme ? theme.panel    : "#18233a"
    readonly property color panelAlt:   theme ? theme.panelAlt : "#1f2c48"
    readonly property color border:     theme ? theme.border   : "#2b3c5e"
    readonly property color txt:        theme ? theme.text     : "#e8eefb"
    readonly property color sub:        theme ? theme.textSub  : "#94a6c6"
    readonly property color accent:     theme ? theme.accent   : "#4c8dff"
    readonly property color green:      theme ? theme.green    : "#35c07a"
    readonly property color amber:      theme ? theme.amber    : "#ffb020"
    readonly property color red:        theme ? theme.red      : "#ff5c6c"

    function statusInfo(s) {
        if (s === "recognized")          return ["已识别", green]
        if (s === "candidate")           return ["候选", accent]
        if (s === "needs_confirmation")  return ["待确认", amber]
        if (s === "missing")             return ["缺失", red]
        return [s, sub]
    }

    function tagList(c) {
        var a = []
        var i
        for (i = 0; i < c.matched.length; i++)   a.push({ text: "+ " + c.matched[i],   tone: green })
        for (i = 0; i < c.different.length; i++) a.push({ text: "≠ " + c.different[i], tone: amber })
        for (i = 0; i < c.unknown.length; i++)   a.push({ text: "? " + c.unknown[i],   tone: sub })
        return a
    }

    // ---- 标题条 ----
    Rectangle {
        id: titleBar
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 52
        color: panelAlt
        Rectangle { anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                    height: 1; color: border }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 20
            anchors.rightMargin: 20
            Text { text: "① 询价任务"; color: txt; font.pixelSize: 19; font.bold: true }
            Text { text: "原始资料 → 需求卡 → 可解释候选"; color: sub; font.pixelSize: 13 }
            Item { Layout.fillWidth: true }
            Badge { label: "F-05 / F-06 / F-08 · 命中原因可解释"; tone: accent; pointSize: 11 }
        }
    }

    RowLayout {
        anchors.top: titleBar.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: 16
        spacing: 14

        // ---------- 第一栏：原始资料 ----------
        Rectangle {
            Layout.preferredWidth: 300
            Layout.fillHeight: true
            color: panel
            radius: 10
            border.width: 1
            border.color: border
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 10

                RowLayout {
                    Text { text: "询价任务"; color: txt; font.pixelSize: 15; font.bold: true }
                    Item { Layout.fillWidth: true }
                    Badge { label: "待补全"; tone: amber; pointSize: 11 }
                }
                Text { text: caseData ? caseData.inquiryId + "  ·  " + caseData.customer : ""
                       color: sub; font.pixelSize: 12; Layout.bottomMargin: 2 }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 150
                    radius: 8
                    color: "#33415c"
                    Rectangle {
                        anchors.centerIn: parent
                        width: 150; height: 86; radius: 3
                        color: "#8fa3bf"
                        border.color: "#c2d0e4"; border.width: 2
                        rotation: -6
                        Rectangle {
                            anchors.centerIn: parent
                            width: 96; height: 36; radius: 2
                            color: "#eef3fa"
                            Text { anchors.centerIn: parent; text: "H62 铜板"
                                   color: "#23304a"; font.bold: true; font.pixelSize: 14 }
                        }
                    }
                    Text {
                        anchors.left: parent.left; anchors.bottom: parent.bottom
                        anchors.margins: 8
                        text: "A101 · 商品图（合成占位）"
                        color: "#dbe6f7"; font.pixelSize: 11
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 92
                    radius: 8
                    color: panelAlt
                    border.width: 1
                    border.color: border
                    Text {
                        anchors.fill: parent
                        anchors.margins: 10
                        text: "客户原文：\u201C" + (caseData ? caseData.message : "") + "\u201D"
                        color: txt; font.pixelSize: 12; wrapMode: Text.WrapAnywhere
                        verticalAlignment: Text.AlignVCenter
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 54
                    radius: 8
                    color: Qt.alpha(amber, 0.10)
                    border.width: 1
                    border.color: Qt.alpha(amber, 0.4)
                    Text {
                        anchors.fill: parent; anchors.margins: 10
                        text: "OCR 读出：H62 / 铜板 / 2.0 mm\n置信度不足，规格需人工确认"
                        color: amber; font.pixelSize: 11; wrapMode: Text.WrapAnywhere
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                Item { Layout.fillHeight: true }
            }
        }

        // ---------- 第二栏：需求卡 ----------
        Rectangle {
            Layout.preferredWidth: 350
            Layout.fillHeight: true
            color: panel
            radius: 10
            border.width: 1
            border.color: border
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 8

                RowLayout {
                    Text { text: "需求卡"; color: txt; font.pixelSize: 15; font.bold: true }
                    Item { Layout.fillWidth: true }
                    Text { text: "模型抽取 + 规则校验"; color: sub; font.pixelSize: 11 }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 34
                    radius: 6
                    color: Qt.alpha(accent, 0.10)
                    Text {
                        anchors.centerIn: parent
                        text: "关键字段必须人工确认后才能进入成本测算"
                        color: accent; font.pixelSize: 11; font.bold: true
                    }
                }

                Repeater {
                    model: caseData ? caseData.fields : []
                    delegate: Rectangle {
                        id: fieldRow
                        property var si: statusInfo(modelData.status)
                        Layout.fillWidth: true
                        Layout.preferredHeight: 46
                        radius: 6
                        color: panelAlt
                        border.width: 1
                        border.color: border
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            ColumnLayout {
                                Layout.preferredWidth: 60
                                spacing: 0
                                Text { text: modelData.label; color: sub; font.pixelSize: 11 }
                                Text { text: modelData.source; color: Qt.alpha(sub, 0.75); font.pixelSize: 9 }
                            }
                            Text {
                                Layout.fillWidth: true
                                text: modelData.value
                                color: txt; font.pixelSize: 12; font.bold: true
                                elide: Text.ElideRight
                            }
                            Badge { label: fieldRow.si[0]; tone: fieldRow.si[1]; pointSize: 10 }
                        }
                    }
                }
            }
        }

        // ---------- 第三栏：候选 ----------
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: panel
            radius: 10
            border.width: 1
            border.color: border
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 10

                RowLayout {
                    Text { text: "商品 / 历史报价候选"; color: txt; font.pixelSize: 15; font.bold: true }
                    Badge { label: "3 条"; tone: accent; pointSize: 11 }
                    Item { Layout.fillWidth: true }
                    Text { text: "硬条件过滤 + 可解释打分"; color: sub; font.pixelSize: 11 }
                }

                Repeater {
                    model: caseData ? caseData.candidates : []
                    delegate: Rectangle {
                        id: card
                        property var c: modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: 176
                        radius: 8
                        color: panelAlt
                        border.width: c.recommended ? 2 : 1
                        border.color: c.recommended ? accent : border

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 5
                            RowLayout {
                                Text { text: c.title; color: txt; font.pixelSize: 13; font.bold: true
                                       Layout.fillWidth: true; elide: Text.ElideRight }
                                Badge { label: "score " + c.score.toFixed(2); tone: accent; pointSize: 10 }
                                Badge { label: "推荐"; tone: green; solid: true; pointSize: 10
                                        visible: c.recommended }
                            }
                            Text { text: c.meta; color: sub; font.pixelSize: 10 }

                            Flow {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 54
                                spacing: 5
                                Repeater {
                                    model: tagList(card.c)
                                    delegate: Badge { label: modelData.text; tone: modelData.tone; pointSize: 10 }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 22
                                radius: 4
                                color: Qt.alpha(red, 0.10)
                                Text {
                                    anchors.centerIn: parent
                                    text: "风险：" + card.c.warnings.join(" · ")
                                    color: red; font.pixelSize: 10
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Item { Layout.fillWidth: true }
                                Rectangle {
                                    width: 96; height: 28; radius: 6
                                    color: Qt.alpha(accent, 0.14)
                                    border.width: 1; border.color: Qt.alpha(accent, 0.5)
                                    Text { anchors.centerIn: parent; text: "查看证据"
                                           color: accent; font.pixelSize: 11; font.bold: true }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                onClicked: root.openEvidence(card.c.evidence[0]) }
                                }
                                Rectangle {
                                    width: 108; height: 28; radius: 6; color: accent
                                    Text { anchors.centerIn: parent; text: "接受并测算"
                                           color: "#ffffff"; font.pixelSize: 11; font.bold: true }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                onClicked: root.openCost() }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
