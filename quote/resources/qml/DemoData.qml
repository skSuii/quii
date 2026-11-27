import QtQuick

// 演示样机用的合成数据，取自详细设计文档第 27 节案例。
// 全部为虚构示例，不代表任何企业真实价格与规则。
QtObject {
    readonly property string traceId: "run_20261123_0001"
    readonly property string inquiryId: "I1001"
    readonly property string customer: "C001 · 华东某批发客户"
    readonly property string message: "跟上次那批 H62 铜板一样，这次要 2 mm 厚，先要 200 张"
    readonly property string dataSource: "合成数据 · 非企业实测"
    readonly property string modelNote: "本机 OCR + 云端多模态（演示为合成结果）"

    // 需求卡字段：status = recognized / candidate / needs_confirmation / missing
    readonly property var fields: [
        { code: "intent",    label: "意图",     value: "询价",                  source: "当前消息",          status: "recognized" },
        { code: "customer",  label: "客户",     value: "C001 华东某批发客户",   source: "当前会话",          status: "recognized" },
        { code: "family",    label: "商品类别", value: "铜板",                  source: "客户历史 + 图片标签", status: "candidate" },
        { code: "origin",    label: "原商品",   value: "P1001 · H62 铜板",      source: "客户上一次报价",    status: "candidate" },
        { code: "originSpec",label: "原规格",   value: "3.0 mm",                source: "P1001 属性",        status: "recognized" },
        { code: "thickness", label: "目标厚度", value: "2.0 mm",                source: "当前消息",          status: "needs_confirmation" },
        { code: "quantity",  label: "数量",     value: "200 张",                source: "当前消息",          status: "recognized" },
        { code: "width",     label: "宽度",     value: "未知",                  source: "无原始信息",        status: "missing" },
        { code: "length",    label: "长度",     value: "未知",                  source: "无原始信息",        status: "missing" },
        { code: "delivery",  label: "交货期",   value: "未知",                  source: "无原始信息",        status: "missing" }
    ]

    // 候选：命中原因分成三类，正是 Vectorless RAG 的可视化
    readonly property var candidates: [
        {
            id: 231,
            title: "H62 铜板 · 历史报价行",
            meta: "Q-2025-0188 / 行 3 · 2025-12-14",
            score: 0.86,
            matched: ["同一客户 C001", "材质 H62 一致", "同类商品 铜板"],
            different: ["厚度 3.0 → 2.0 mm", "数量 120 → 200 张"],
            unknown: ["表面处理", "交货期"],
            warnings: ["未关联库存快照"],
            evidence: [311, 312],
            recommended: true
        },
        {
            id: 245,
            title: "H62 铜板 2.5 mm · 历史报价行",
            meta: "Q-2026-0031 / 行 7 · 2026-03-02",
            score: 0.71,
            matched: ["材质 H62 一致", "规格接近"],
            different: ["不同客户", "厚度 2.5 → 2.0 mm"],
            unknown: ["含税口径"],
            warnings: ["旧价格时点，需复核"],
            evidence: [318],
            recommended: false
        },
        {
            id: 901,
            title: "H62 铜板 · 供应商报价",
            meta: "SQ-021 · 2026-11-20",
            score: 0.63,
            matched: ["材质 H62 一致", "当前有效报价"],
            different: ["非本客户历史报价"],
            unknown: ["表面要求"],
            warnings: ["含税、未含运费"],
            evidence: [321],
            recommended: false
        }
    ]

    // 证据链：点开任意数字都能回到原始记录
    readonly property var evidence: [
        {
            id: 311, type: "message", title: "客户原始消息", time: "2026-11-23 09:12",
            source: "消息 · M-1001", locator: "会话第 4 条",
            body: "跟上次那批 H62 铜板一样，这次要 2 mm 厚，先要 200 张。",
            note: "原文保留。客户用的是俗称，需查别名表确认商品。"
        },
        {
            id: 312, type: "quote_line", title: "历史报价行", time: "2025-12-14",
            source: "报价单 Q-2025-0188 · 行 3", locator: "第 2 页 / 表格第 3 行",
            body: "H62 铜板 3.0 mm × 120 张，单价 210.00 元/张，金额 25,200.00 元。",
            note: "同一客户、同材质，但厚度与数量不同，不能直接套用旧价。"
        },
        {
            id: 321, type: "supplier_quote", title: "供应商报价快照", time: "2026-11-20",
            source: "SQ-021 · 供应商 S-08", locator: "有效期至 2026-12-01",
            body: "H62 铜板 198.00 元/张，含税、未含运费，单位 元/张。",
            note: "本次成本基准候选；不得与材料测算成本重复相加。"
        },
        {
            id: 318, type: "material_price", title: "材料价格快照", time: "2026-11-21",
            source: "MP-018 · 公开行情（合成）", locator: "铜材 H62 · 元/kg",
            body: "铜材 65.00 元/kg，单张重量 3.00 kg → 195.00 元/张（参考值）。",
            note: "参考值不进入合计。口径：含税、不含运费。"
        },
        {
            id: 333, type: "pricing_rule", title: "成本规则版本", time: "2026-09-01 生效",
            source: "RULE-METAL-TRADE-01 · v3", locator: "审核人：采购负责人（演示）",
            body: "采购成本 + 运费 + 包装 → 加价 10% → 客户折扣 0 → 总价。舍入 ROUND_HALF_UP，精度 2 位。",
            note: "已使用版本不可修改，修改需新建版本。"
        }
    ]

    // 计价参数
    readonly property real materialUnit: 65.00      // 元/kg
    readonly property real weightPerSheet: 3.00     // kg/张
    readonly property real supplierPrice: 198.00    // 元/张
    readonly property real freightDefault: 2.00     // 元/张
    readonly property real packaging: 1.00          // 元/张
    readonly property real markupRate: 0.10
    readonly property real quantity: 200
}
