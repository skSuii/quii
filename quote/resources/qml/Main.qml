import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// 智询问价 · 现代简洁工作台
// 真实业务内核：C++ PricePair + SQLite（由 main.cpp 以 workbench 注入）
ApplicationWindow {
    id: win
    width: 1280
    height: 820
    minimumWidth: 1024
    minimumHeight: 700
    visible: true
    title: "智询问价 · 询价复用与核价工作台"
    color: c.bg

    property int step: 0
    property string basis: "supplier"
    property string notice: ""
    property real freight: 2.0
    property real packaging: 1.0

    QtObject {
        id: c
        readonly property color bg:        dark ? "#f5f7fb" : "#111827"
        readonly property color panel:     dark ? "#ffffff" : "#1f2937"
        readonly property color panelAlt:  dark ? "#f0f3fa" : "#273449"
        readonly property color border:    dark ? "#e5eaf3" : "#374151"
        readonly property color text:      dark ? "#1e293b" : "#e5e7eb"
        readonly property color sub:       dark ? "#7c8aa5" : "#9ca3af"
        readonly property color accent:    "#5468e8"
        readonly property color green:     "#18a67a"
        readonly property color amber:     "#e6951a"
        readonly property color red:       "#e05260"
        readonly property color purple:    "#8b5cf6"
        property bool dark: true
    }

    function statusText(s) {
        return ({DRAFT:"草稿", ANALYZING:"分析中", NEEDS_INPUT:"待补全", SEARCHED:"已检索",
                 PRICE_PENDING:"待成本确认", REVIEW:"待审核", APPROVED:"已确认",
                 REJECTED:"已退回", CANCELED:"已取消"})[s] || s
    }
    function fieldStatus(s) {
        return ({recognized:["已确认", c.green], candidate:["候选", c.accent],
                 needs_confirmation:["待确认", c.amber], missing:["缺失", c.red]})[s] || [s, c.sub]
    }
    function money(v) { return Number(v).toFixed(2) }
    function say(msg) { notice = msg; noticeTimer.restart() }

    // ---------- 顶栏 ----------
    Rectangle {
        id: header
        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
        height: 72; color: c.panel
        Rectangle { anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                    height: 1; color: c.border }
        RowLayout {
            anchors.fill: parent; anchors.leftMargin: 26; anchors.rightMargin: 26; spacing: 14
            Rectangle { width: 42; height: 42; radius: 12; color: c.accent
                Text { anchors.centerIn: parent; text: "价"; color: "#fff"; font.pixelSize: 20; font.bold: true } }
            ColumnLayout { spacing: 1
                Text { text: "智询问价"; color: c.text; font.pixelSize: 19; font.bold: true }
                Text { text: "客户一句话 + 一张图 → 可复算的报价草稿"; color: c.sub; font.pixelSize: 11 }
            }
            // 三个清晰的步骤，导航紧跟标题，不挤到屏幕外
            Repeater {
                model: ["① 询价分析", "② 证据链", "③ 成本报价"]
                delegate: Rectangle {
                    width: 126; height: 38; radius: 19
                    color: win.step === index ? c.accent : c.panelAlt
                    Text { anchors.centerIn: parent; text: modelData; font.pixelSize: 12; font.bold: true
                           color: win.step === index ? "#fff" : c.sub }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: win.step = index }
                }
            }
            Item { Layout.fillWidth: true }
            Rectangle { width: 72; height: 34; radius: 17; color: c.panelAlt
                Text { anchors.centerIn: parent; text: c.dark ? "☀ 亮色" : "☾ 暗色"
                       color: c.sub; font.pixelSize: 11 }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: c.dark = !c.dark }
            }
        }
    }

    // ---------- 内容 ----------
    Item {
        anchors.top: header.bottom; anchors.bottom: statusBar.top
        anchors.left: parent.left; anchors.right: parent.right

        // ===== 步骤 1：询价分析 =====
        Item { visible: win.step === 0; anchors.fill: parent
            RowLayout {
                anchors.fill: parent; anchors.margins: 22; spacing: 18
                Rectangle { // 左：原始资料 + 需求卡
                    Layout.preferredWidth: 430; Layout.fillHeight: true
                    color: c.panel; radius: 16; border.width: 1; border.color: c.border
                    ColumnLayout { anchors.fill: parent; anchors.margins: 20; spacing: 12
                        SectionTitle { text: "询价任务 " + workbench.inquiryId + " · " + workbench.customer }
                        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 96; radius: 12; color: c.panelAlt
                            Text { anchors.fill: parent; anchors.margins: 14; text: "“" + workbench.message + "”"
                                   color: c.text; font.pixelSize: 15; wrapMode: Text.WordWrap
                                   verticalAlignment: Text.AlignVCenter } }
                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "需求卡"; color: c.sub; font.pixelSize: 12 }
                            Item { Layout.fillWidth: true }
                            Text { text: "共 " + workbench.fields.length + " 项"; color: c.sub; font.pixelSize: 11 }
                        }
                        Repeater {
                            model: workbench.fields
                            delegate: Rectangle {
                                Layout.fillWidth: true; Layout.preferredHeight: 46; radius: 9; color: c.panelAlt
                                RowLayout { anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12
                                    Text { text: modelData.label; color: c.sub; font.pixelSize: 12
                                           Layout.preferredWidth: 78 }
                                    Text { text: modelData.value; color: c.text; font.pixelSize: 13; font.bold: true
                                           Layout.fillWidth: true; elide: Text.ElideRight }
                                    Pill { text: fieldStatus(modelData.status)[0]; tone: fieldStatus(modelData.status)[1] }
                                }
                            }
                        }
                        Item { Layout.fillHeight: true }
                        FlatButton { text: "开始分析"; tone: c.accent; onClicked: workbench.analyze() }
                    }
                }
                Rectangle { // 右：候选
                    Layout.fillWidth: true; Layout.fillHeight: true
                    color: c.panel; radius: 16; border.width: 1; border.color: c.border
                    ColumnLayout { anchors.fill: parent; anchors.margins: 20; spacing: 10
                        RowLayout { Layout.fillWidth: true
                            SectionTitle { text: "可解释候选" }
                            Item { Layout.fillWidth: true }
                            Text { text: workbench.candidates.length + " 条"; color: c.accent; font.pixelSize: 12 }
                        }
                        Text { text: "命中 / 差异 / 未知三类原因并列展示，模型只排序，不定价。"
                               color: c.sub; font.pixelSize: 11; Layout.bottomMargin: 4 }
                        Repeater {
                            model: workbench.candidates
                            delegate: Rectangle {
                                id: candCard
                                property var cand: modelData
                                Layout.fillWidth: true; Layout.preferredHeight: 134; radius: 12
                                color: c.panelAlt; border.width: cand.recommended ? 2 : 1
                                border.color: cand.recommended ? c.accent : c.border
                                ColumnLayout { anchors.fill: parent; anchors.margins: 13; spacing: 5
                                    RowLayout { Layout.fillWidth: true
                                        Text { text: cand.title; color: c.text; font.pixelSize: 13; font.bold: true
                                               Layout.fillWidth: true; elide: Text.ElideRight }
                                        Pill { text: "分数 " + cand.score.toFixed(2); tone: c.accent }
                                    }
                                    Text { text: cand.meta; color: c.sub; font.pixelSize: 10 }
                                    Text {
                                        Layout.fillWidth: true; Layout.preferredHeight: 42
                                        text: "命中 + " + cand.matched.join(" / ")
                                              + "    差异 ≠ " + cand.different.join(" / ")
                                              + "    未知 ? " + cand.unknown.join(" / ")
                                        color: c.text; font.pixelSize: 10; wrapMode: Text.WordWrap
                                    }
                                    RowLayout { Layout.fillWidth: true
                                        Text { text: "风险 " + cand.warnings.join(" · "); color: c.red
                                               font.pixelSize: 10; Layout.fillWidth: true; elide: Text.ElideRight }
                                        FlatButton { text: "证据"; tone: c.accent; small: true
                                                     onClicked: win.step = 1 }
                                        FlatButton { text: "接受并测算"; tone: c.green; small: true
                                                     onClicked: win.step = 2 }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ===== 步骤 2：证据链 =====
        Item { visible: win.step === 1; anchors.fill: parent
            RowLayout { anchors.fill: parent; anchors.margins: 22; spacing: 18
                Rectangle { Layout.preferredWidth: 340; Layout.fillHeight: true; color: c.panel
                    radius: 16; border.width: 1; border.color: c.border
                    ColumnLayout { anchors.fill: parent; anchors.margins: 18; spacing: 8
                        SectionTitle { text: "证据列表" }
                        Repeater {
                            model: workbench.evidence
                            delegate: Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 60; radius: 10
                                color: evSel.idx === index ? c.panelAlt : "transparent"
                                border.width: 1; border.color: evSel.idx === index ? c.accent : c.border
                                RowLayout { anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                                    Rectangle { width: 32; height: 32; radius: 16; color: c.accent
                                        Text { anchors.centerIn: parent; text: modelData.id; color: "#fff"
                                               font.pixelSize: 11; font.bold: true } }
                                    ColumnLayout { spacing: 1; Layout.fillWidth: true
                                        Text { text: modelData.title; color: c.text; font.pixelSize: 12; font.bold: true }
                                        Text { text: modelData.source; color: c.sub; font.pixelSize: 10
                                               elide: Text.ElideRight }
                                    }
                                }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: evSel.idx = index }
                            }
                        }
                        Item { Layout.fillHeight: true }
                        FlatButton { text: "返回分析"; tone: c.accent; onClicked: win.step = 0 }
                    }
                    QtObject { id: evSel; property int idx: 0 }
                }
                Rectangle { id: evidencePanel; Layout.fillWidth: true; Layout.fillHeight: true; color: c.panel
                    radius: 16; border.width: 1; border.color: c.border
                    property var currentEv: (workbench.evidence.length > evSel.idx)
                                            ? workbench.evidence[evSel.idx] : null
                    ColumnLayout { anchors.fill: parent; anchors.margins: 24; spacing: 14
                        RowLayout { Layout.fillWidth: true
                            Text { text: evidencePanel.currentEv ? evidencePanel.currentEv.title : "无证据"; color: c.text
                                   font.pixelSize: 20; font.bold: true; Layout.fillWidth: true }
                            Pill { text: evidencePanel.currentEv ? ("ID " + evidencePanel.currentEv.id) : "—"; tone: c.accent }
                        }
                        GridLayout { Layout.fillWidth: true; columns: 2; rowSpacing: 10; columnSpacing: 16
                            Text { text: "来源"; color: c.sub; font.pixelSize: 12; Layout.preferredWidth: 48 }
                            Text { text: evidencePanel.currentEv ? evidencePanel.currentEv.source : ""; color: c.text; font.pixelSize: 13
                                   Layout.fillWidth: true }
                            Text { text: "定位"; color: c.sub; font.pixelSize: 12 }
                            Text { text: evidencePanel.currentEv ? evidencePanel.currentEv.locator : ""; color: c.text; font.pixelSize: 13
                                   Layout.fillWidth: true }
                            Text { text: "时间"; color: c.sub; font.pixelSize: 12 }
                            Text { text: evidencePanel.currentEv ? evidencePanel.currentEv.time : ""; color: c.text; font.pixelSize: 13
                                   Layout.fillWidth: true }
                        }
                        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 150; radius: 12; color: c.panelAlt
                            Text { anchors.fill: parent; anchors.margins: 16
                                   text: "“" + (evidencePanel.currentEv ? evidencePanel.currentEv.body : "") + "”"
                                   color: c.text; font.pixelSize: 14; wrapMode: Text.WordWrap
                                   verticalAlignment: Text.AlignVCenter } }
                        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 56; radius: 12
                            color: Qt.alpha(c.amber, 0.12); border.width: 1; border.color: Qt.alpha(c.amber, 0.4)
                            Text { anchors.fill: parent; anchors.margins: 12; font.pixelSize: 12; color: c.amber
                                   text: "说明：" + (evidencePanel.currentEv ? evidencePanel.currentEv.note : "未找到可核实依据，请人工核对。")
                                   wrapMode: Text.WordWrap; verticalAlignment: Text.AlignVCenter } }
                        Item { Layout.fillHeight: true }
                        RowLayout { Layout.fillWidth: true
                            Text { text: "模型只返回证据 ID；每条都要校验存在且可见。"; color: c.sub
                                   font.pixelSize: 11; Layout.fillWidth: true }
                            FlatButton { text: "进入成本报价"; tone: c.accent; onClicked: win.step = 2 }
                        }
                    }
                }
            }
        }

        // ===== 步骤 3：成本报价 =====
        Item { visible: win.step === 2; anchors.fill: parent
            RowLayout { anchors.fill: parent; anchors.margins: 22; spacing: 18
                Rectangle { Layout.preferredWidth: 360; Layout.fillHeight: true; color: c.panel
                    radius: 16; border.width: 1; border.color: c.border
                    ColumnLayout { anchors.fill: parent; anchors.margins: 18; spacing: 10
                        SectionTitle { text: "成本基准（二选一）" }
                        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 62; radius: 11
                            color: win.basis === "supplier" ? Qt.alpha(c.accent, 0.12) : c.panelAlt
                            border.width: win.basis === "supplier" ? 2 : 1
                            border.color: win.basis === "supplier" ? c.accent : c.border
                            ColumnLayout { anchors.fill: parent; anchors.margins: 10; spacing: 1
                                Text { text: "供应商报价 SQ-021"; color: c.text; font.pixelSize: 13; font.bold: true }
                                Text { text: "198.00 元/张 · 含税未含运费"; color: c.sub; font.pixelSize: 10 } }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: win.basis = "supplier" } }
                        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 62; radius: 11
                            color: win.basis === "material" ? Qt.alpha(c.accent, 0.12) : c.panelAlt
                            border.width: win.basis === "material" ? 2 : 1
                            border.color: win.basis === "material" ? c.accent : c.border
                            ColumnLayout { anchors.fill: parent; anchors.margins: 10; spacing: 1
                                Text { text: "材料价格换算 MP-018"; color: c.text; font.pixelSize: 13; font.bold: true }
                                Text { text: "65.00 元/kg × 3.00 kg = 195.00 元/张"; color: c.sub; font.pixelSize: 10 } }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: win.basis = "material" } }
                        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 44; radius: 9
                            color: Qt.alpha(c.amber, 0.10); border.width: 1; border.color: Qt.alpha(c.amber, 0.35)
                            Text { anchors.fill: parent; anchors.margins: 9; text: "另一项仅作参考，不重复计入合计"
                                   color: c.amber; font.pixelSize: 11; verticalAlignment: Text.AlignVCenter } }
                        RowLayout { Layout.fillWidth: true
                            ColumnLayout { Layout.fillWidth: true
                                Text { text: "运费 元/张"; color: c.sub; font.pixelSize: 11 }
                                TextField { id: freightInput; width: 120; text: "2.00"; onTextChanged: win.freight = Number(text) } }
                            ColumnLayout { Layout.fillWidth: true
                                Text { text: "包装 元/张"; color: c.sub; font.pixelSize: 11 }
                                TextField { id: packInput; width: 120; text: "1.00"; onTextChanged: win.packaging = Number(text) } }
                        }
                        Item { Layout.fillHeight: true }
                        FlatButton { text: "补全规格（宽度/长度）"; tone: c.green
                            onClicked: { workbench.confirmField(5, "1000"); workbench.confirmField(6, "2000");
                                         say("规格已人工确认") } }
                        FlatButton { text: "生成草稿"; tone: c.accent
                            onClicked: { if (workbench.createDraft(win.basis, win.freight, win.packaging))
                                             say("草稿已生成：定点计算，9 步留痕"); else say(workbench.lastError) } }
                        FlatButton { text: "提交审核"; tone: c.amber; onClicked: { workbench.submitDraft(); say("已提交审核") } }
                        FlatButton { text: "审核通过"; tone: c.green
                            onClicked: { workbench.approveDraft(true, "价格与依据核对无误"); say("已审核通过") } }
                        FlatButton { text: "导出预览"; tone: c.accent
                            onClicked: { exportText.text = workbench.exportDraft(); exportSheet.visible = true } }
                    }
                }
                Rectangle { Layout.fillWidth: true; Layout.fillHeight: true; color: c.panel
                    radius: 16; border.width: 1; border.color: c.border
                    ColumnLayout { anchors.fill: parent; anchors.margins: 22; spacing: 8
                        RowLayout { Layout.fillWidth: true
                            SectionTitle { text: "计算明细" }
                            Item { Layout.fillWidth: true }
                            Text { text: "共 " + workbench.steps.length + " 步"; color: c.sub; font.pixelSize: 11 } }
                        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 106; radius: 14
                            color: Qt.alpha(c.green, 0.10); border.width: 1; border.color: Qt.alpha(c.green, 0.4)
                            ColumnLayout { anchors.fill: parent; anchors.margins: 15; spacing: 2
                                Text { text: "内部报价草稿 · 参考总价"; color: c.sub; font.pixelSize: 11 }
                                Text { text: workbench.drafts.length
                                       ? "¥ " + (workbench.drafts[0].total_minor / 100).toFixed(2) : "¥ 0.00"
                                       color: c.green; font.pixelSize: 30; font.bold: true }
                                Text { text: "来源：RULE-METAL-TRADE-01 v3 · ROUND_HALF_UP"
                                       color: c.sub; font.pixelSize: 10 } } }
                        Repeater {
                            model: workbench.steps
                            delegate: Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 38; radius: 9
                                color: c.panelAlt
                                RowLayout { anchors.fill: parent; anchors.leftMargin: 11; anchors.rightMargin: 11
                                    Rectangle { width: 22; height: 22; radius: 11
                                        color: Qt.alpha(modelData.kind === "ref" ? c.purple :
                                                        modelData.kind === "override" ? c.amber : c.accent, 0.18)
                                        Text { anchors.centerIn: parent; text: modelData.n; font.pixelSize: 10
                                               font.bold: true
                                               color: modelData.kind === "ref" ? c.purple :
                                                      modelData.kind === "override" ? c.amber : c.accent } }
                                    Text { text: modelData.label; color: c.text; font.pixelSize: 12
                                           Layout.fillWidth: true }
                                    Text { text: modelData.value; color: c.text; font.pixelSize: 12; font.bold: true }
                                } }
                        }
                        Item { Layout.fillHeight: true }
                        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 40; radius: 9
                            color: Qt.alpha(c.red, 0.09); border.width: 1; border.color: Qt.alpha(c.red, 0.3)
                            Text { anchors.fill: parent; anchors.margins: 9; font.pixelSize: 11; color: c.red
                                   text: workbench.lastError.length > 0 ? "提示：" + workbench.lastError
                                         : "缺必需规格 / 价格过期 / 口径冲突时不会生成确定价"
                                   wrapMode: Text.WordWrap; verticalAlignment: Text.AlignVCenter } }
                    }
                }
            }
        }
    }

    // ---------- 底部状态 ----------
    Rectangle {
        id: statusBar; anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
        height: 34; color: c.panel
        Rectangle { anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                    height: 1; color: c.border }
        RowLayout { anchors.fill: parent; anchors.leftMargin: 22; anchors.rightMargin: 22; spacing: 16
            Text { text: "trace_id  " + workbench.traceId; color: c.sub; font.pixelSize: 10 }
            Text { text: "状态 " + statusText(workbench.status); color: c.accent; font.pixelSize: 10 }
            Item { Layout.fillWidth: true }
            Text { text: workbench.dataSource; color: c.amber; font.pixelSize: 10 }
        }
    }

    // ---------- 轻量提示 ----------
    Rectangle { id: toast; anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: statusBar.top
        anchors.bottomMargin: 18; width: Math.min(600, implicitWidth + 36); height: 40; radius: 20
        color: c.text; opacity: notice.length > 0 ? 0.95 : 0; visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 180 } }
        Text { anchors.centerIn: parent; text: notice; color: c.panel; font.pixelSize: 12 }
        Timer { id: noticeTimer; interval: 2600; onTriggered: notice = "" }
    }

    // ---------- 导出预览 ----------
    Rectangle { id: exportSheet; anchors.fill: parent; color: "#99000000"; visible: false; z: 20
        MouseArea { anchors.fill: parent; onClicked: exportSheet.visible = false }
        Rectangle { anchors.centerIn: parent; width: 620; height: 420; radius: 16
            color: c.panel; border.width: 1; border.color: c.border
            ColumnLayout { anchors.fill: parent; anchors.margins: 22; spacing: 12
                RowLayout { Layout.fillWidth: true
                    Text { text: "导出预览"; color: c.text; font.pixelSize: 18; font.bold: true
                           Layout.fillWidth: true }
                    FlatButton { text: "关闭"; tone: c.sub; small: true; onClicked: exportSheet.visible = false } }
                Rectangle { Layout.fillWidth: true; Layout.fillHeight: true; radius: 10; color: c.panelAlt
                    Flickable { anchors.fill: parent; anchors.margins: 14; contentHeight: exportText.height
                        Text { id: exportText; width: parent.width; color: c.text; font.pixelSize: 13
                               textFormat: Text.RichText; wrapMode: Text.WordWrap } } }
            }
        }
    }

    // ---------- 复用组件 ----------
    component SectionTitle: Text {
        text: ""; color: c.text; font.pixelSize: 16; font.bold: true
    }
    component Pill: Rectangle {
        id: pill
        property string text: ""
        property color tone: c.accent
        readonly property int tw: fontMetrics.boundingRect(text).width + 18
        TextMetrics { id: fontMetrics; font.pixelSize: 10; text: pill.text }
        radius: 11; color: Qt.alpha(tone, 0.12); border.width: 1; border.color: Qt.alpha(tone, 0.35)
        implicitWidth: tw; implicitHeight: 22
        Text { anchors.centerIn: parent; text: pill.text; color: tone; font.pixelSize: 10 }
    }
    component FlatButton: Rectangle {
        id: pill
        property string text: ""
        property color tone: c.accent
        property bool small: false
        signal clicked()
        Layout.fillWidth: !small; Layout.preferredHeight: small ? 28 : 42
        radius: small ? 8 : 10; color: tone
        Text { anchors.centerIn: parent; text: pill.text; color: "#fff"; font.pixelSize: small ? 10 : 13
               font.bold: true }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: pill.clicked() }
    }
}
