#include "pricepair.h"

#include <QCoreApplication>
#include <QDir>
#include <QDateTime>
#include <QFile>
#include <QMap>
#include <algorithm>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSqlError>
#include <QSqlQuery>
#include <QSqlRecord>
#include <QVariantMap>
#include <QDebug>

namespace {

const char *kSchema[] = {
    "CREATE TABLE IF NOT EXISTS schema_migrations(version INTEGER PRIMARY KEY, name TEXT, applied_at TEXT)",
    "CREATE TABLE IF NOT EXISTS app_user(id INTEGER PRIMARY KEY, username TEXT UNIQUE, display_name TEXT, role TEXT)",
    "CREATE TABLE IF NOT EXISTS customer(id INTEGER PRIMARY KEY, customer_code TEXT, name TEXT, region TEXT, contact_name TEXT, source_tag TEXT)",
    "CREATE TABLE IF NOT EXISTS customer_alias(id INTEGER PRIMARY KEY, customer_id INTEGER, alias TEXT, reviewed INTEGER)",
    "CREATE TABLE IF NOT EXISTS product_family(id INTEGER PRIMARY KEY, code TEXT, name TEXT, default_rule_code TEXT)",
    "CREATE TABLE IF NOT EXISTS attribute_def(code TEXT PRIMARY KEY, name TEXT, data_type TEXT, unit_code TEXT, required_for_price INTEGER)",
    "CREATE TABLE IF NOT EXISTS product(id INTEGER PRIMARY KEY, family_id INTEGER, erp_code TEXT, model_no TEXT, name TEXT, unit_code TEXT, status TEXT, source_tag TEXT)",
    "CREATE TABLE IF NOT EXISTS product_attribute(id INTEGER PRIMARY KEY, product_id INTEGER, attribute_code TEXT, value_kind TEXT, number_text TEXT, enum_value TEXT, unit_code TEXT, source TEXT, reviewed INTEGER)",
    "CREATE TABLE IF NOT EXISTS product_alias(id INTEGER PRIMARY KEY, product_id INTEGER, alias TEXT, reviewed INTEGER)",
    "CREATE TABLE IF NOT EXISTS inquiry(id INTEGER PRIMARY KEY, customer_id INTEGER, source_channel TEXT, started_at TEXT, owner_id INTEGER, status TEXT, raw_request TEXT, content_version INTEGER, source_tag TEXT)",
    "CREATE TABLE IF NOT EXISTS inquiry_line(id INTEGER PRIMARY KEY, inquiry_id INTEGER, product_id INTEGER, qty_text TEXT, qty_scaled INTEGER, qty_unit_code TEXT, selected INTEGER)",
    "CREATE TABLE IF NOT EXISTS requirement_field(id INTEGER PRIMARY KEY, inquiry_line_id INTEGER, field_code TEXT, status TEXT, value_text TEXT, unit_code TEXT, source TEXT, evidence_id INTEGER)",
    "CREATE TABLE IF NOT EXISTS message(id INTEGER PRIMARY KEY, inquiry_id INTEGER, sender TEXT, sent_at TEXT, body TEXT)",
    "CREATE TABLE IF NOT EXISTS attachment(id INTEGER PRIMARY KEY, inquiry_id INTEGER, file_path TEXT, sha256 TEXT, ocr_text TEXT, parse_status TEXT, source_tag TEXT)",
    "CREATE TABLE IF NOT EXISTS quote(id INTEGER PRIMARY KEY, quote_no TEXT, customer_id INTEGER, quote_date TEXT, status TEXT, source_tag TEXT)",
    "CREATE TABLE IF NOT EXISTS quote_line(id INTEGER PRIMARY KEY, quote_id INTEGER, line_no INTEGER, product_id INTEGER, qty_text TEXT, qty_scaled INTEGER, qty_unit_code TEXT, unit_price_minor INTEGER, amount_minor INTEGER, cost_detail_available INTEGER, locator TEXT)",
    "CREATE TABLE IF NOT EXISTS supplier(id INTEGER PRIMARY KEY, name TEXT)",
    "CREATE TABLE IF NOT EXISTS supplier_quote(id INTEGER PRIMARY KEY, supplier_id INTEGER, product_id INTEGER, price_minor INTEGER, unit_code TEXT, tax_included INTEGER, freight_included INTEGER, source TEXT, observed_at TEXT, valid_until TEXT, status TEXT, source_tag TEXT)",
    "CREATE TABLE IF NOT EXISTS material_price(id INTEGER PRIMARY KEY, material TEXT, grade TEXT, price_minor INTEGER, unit_code TEXT, source TEXT, tax_basis TEXT, observed_at TEXT, valid_until TEXT, status TEXT, source_tag TEXT)",
    "CREATE TABLE IF NOT EXISTS inventory_snapshot(id INTEGER PRIMARY KEY, product_id INTEGER, warehouse TEXT, qty_text TEXT, qty_scaled INTEGER, unit_code TEXT, source TEXT, captured_at TEXT, status TEXT, source_tag TEXT)",
    "CREATE TABLE IF NOT EXISTS pricing_rule(id INTEGER PRIMARY KEY, code TEXT, version INTEGER, family_id INTEGER, conditions_json TEXT, formula_json TEXT, status TEXT, created_at TEXT)",
    "CREATE TABLE IF NOT EXISTS draft(id INTEGER PRIMARY KEY, inquiry_id INTEGER, version INTEGER, customer_id INTEGER, total_minor INTEGER, status TEXT, created_at TEXT, reviewed_at TEXT, review_comment TEXT)",
    "CREATE TABLE IF NOT EXISTS draft_line(id INTEGER PRIMARY KEY, draft_id INTEGER, line_no INTEGER, product_id INTEGER, qty_text TEXT, qty_scaled INTEGER, unit_price_minor INTEGER, amount_minor INTEGER, rule_code TEXT, rule_version TEXT)",
    "CREATE TABLE IF NOT EXISTS cost_calculation(id INTEGER PRIMARY KEY, draft_id INTEGER, version INTEGER, cost_basis TEXT, supplier_quote_id INTEGER, material_price_id INTEGER, steps_json TEXT, result_json TEXT, rule_code TEXT, rule_version TEXT, calculated_at TEXT)",
    "CREATE TABLE IF NOT EXISTS evidence_link(id INTEGER PRIMARY KEY, source_type TEXT, source_id INTEGER, locator TEXT, captured_at TEXT, note TEXT)",
    "CREATE TABLE IF NOT EXISTS task_run(id INTEGER PRIMARY KEY, inquiry_id INTEGER, trace_id TEXT, kind TEXT, state TEXT, result_json TEXT, model_provider TEXT, attempts INTEGER, elapsed_ms INTEGER, error_code TEXT, created_at TEXT, finished_at TEXT)",
    "CREATE TABLE IF NOT EXISTS audit_log(id INTEGER PRIMARY KEY, user_id INTEGER, action TEXT, object_type TEXT, object_id INTEGER, before_json TEXT, after_json TEXT, result TEXT, trace_id TEXT, created_at TEXT)",
    "CREATE TABLE IF NOT EXISTS import_batch(id INTEGER PRIMARY KEY, batch_no TEXT, file_name TEXT, entity_type TEXT, source_tag TEXT, status TEXT, started_at TEXT, finished_at TEXT)",
    "CREATE TABLE IF NOT EXISTS import_row(id INTEGER PRIMARY KEY, batch_id INTEGER, row_no INTEGER, raw_json TEXT, status TEXT, error_code TEXT, error_message TEXT)",
};

QString nowIso()
{
    return QDateTime::currentDateTime().toString(Qt::ISODateWithMs);
}

} // namespace

PricePair::PricePair(QObject *parent) : QObject(parent) {}
PricePair::~PricePair() {}

// ---------- 基础设施 ----------

bool PricePair::openDatabase()
{
    const QString dir = QCoreApplication::applicationDirPath() + "/data";
    QDir().mkpath(dir);
    m_db = QSqlDatabase::addDatabase("QSQLITE", "pricepair");
    m_db.setDatabaseName(dir + "/pricepair.db");
    if (!m_db.open()) {
        setError("数据库打开失败：" + m_db.lastError().text());
        return false;
    }
    QSqlQuery q(m_db);
    q.exec("PRAGMA foreign_keys=ON");
    q.exec("PRAGMA journal_mode=WAL");
    q.exec("PRAGMA busy_timeout=5000");
    return true;
}

bool PricePair::createSchema()
{
    QSqlQuery q(m_db);
    for (const char *sql : kSchema) {
        if (!q.exec(sql)) {
            setError(QString("建表失败：%1 / %2").arg(q.lastError().text(), sql));
            return false;
        }
    }
    // FTS5 可选：不可用时降级为普通表，检索仍由 C++ 硬过滤与打分完成
    if (!q.exec("CREATE VIRTUAL TABLE IF NOT EXISTS search_document USING fts5("
                "source_type UNINDEXED, source_id UNINDEXED, title, body)")) {
        q.exec("CREATE TABLE IF NOT EXISTS search_document("
               "source_type TEXT, source_id INTEGER, title TEXT, body TEXT)");
    }
    return true;
}

void PricePair::setError(const QString &message)
{
    m_lastError = message;
    emit caseChanged();
    emit actionFinished(m_lastError, false);
}

bool PricePair::initialize()
{
    if (!openDatabase() || !createSchema())
        return false;
    QSqlQuery q(m_db);
    q.exec("SELECT COUNT(*) FROM app_user");
    if (q.next() && q.value(0).toInt() == 0 && !seedIfEmpty())
        return false;

    // 迁移记录
    q.exec("INSERT OR IGNORE INTO schema_migrations VALUES(1,'001_init.sql','" + nowIso() + "')");
    rebuildFts();
    m_status = "PRICE_PENDING";
    loadCase();
    loadLists();
    m_lastError.clear();
    emit caseChanged();
    return true;
}

bool PricePair::resetCase()
{
    QSqlQuery q(m_db);
    q.exec("DELETE FROM draft_line WHERE draft_id IN (SELECT id FROM draft WHERE inquiry_id=1001)");
    q.exec("DELETE FROM cost_calculation WHERE draft_id IN (SELECT id FROM draft WHERE inquiry_id=1001)");
    q.exec("DELETE FROM draft WHERE inquiry_id=1001");
    q.prepare("UPDATE inquiry SET status='PRICE_PENDING', content_version=2 WHERE id=?");
    q.addBindValue(m_inquiry); q.exec();
    m_draftId = 0; m_status = "PRICE_PENDING"; m_lastError.clear();
    loadCase(); loadLists();
    emit caseChanged();
    return true;
}

bool PricePair::seedIfEmpty()
{
    QSqlQuery q(m_db);
    const auto run = [&](const QString &sql) {
        if (!q.exec(sql)) { setError("种子数据失败：" + q.lastError().text() + " / " + sql); return false; }
        return true;
    };
    const QString ts = "'2026-11-23T10:00:00+08:00'";

    const char *users[] = {
        "INSERT INTO app_user VALUES(1,'admin','系统管理员','admin')",
        "INSERT INTO app_user VALUES(2,'u002','报价员A','quoter')",
        "INSERT INTO app_user VALUES(5,'u005','审核员张工','reviewer')",
        "INSERT INTO app_user VALUES(6,'u006','企业负责人','owner')",
    };
    for (auto s : users) if (!run(s)) return false;

    const char *customers[] = {
        "INSERT INTO customer VALUES(1,'C001','华南金属制品厂','华南','陈工','synthetic')",
        "INSERT INTO customer VALUES(2,'C002','华东机械制造','华东','李工','synthetic')",
        "INSERT INTO customer VALUES(3,'C003','北方金属结构','华北','王工','synthetic')",
        "INSERT INTO customer VALUES(4,'C004','西南精密制品','西南','赵工','synthetic')",
        "INSERT INTO customer_alias VALUES(1,1,'华南厂',1)",
        "INSERT INTO customer_alias VALUES(2,2,'华东机械',1)",
        "INSERT INTO product_family VALUES(1,'COPPER_PLATE','铜板','RULE-METAL-TRADE-01')",
        "INSERT INTO product_family VALUES(2,'STEEL_BOLT','不锈钢螺栓','')",
        "INSERT INTO attribute_def VALUES('material_grade','材料牌号','enum','',1)",
        "INSERT INTO attribute_def VALUES('thickness','厚度','number','mm',1)",
        "INSERT INTO attribute_def VALUES('width','宽度','number','mm',1)",
        "INSERT INTO attribute_def VALUES('length','长度','number','mm',1)",
        "INSERT INTO attribute_def VALUES('surface','表面处理','enum','',0)",
    };
    for (auto s : customers) if (!run(s)) return false;

    const char *products[] = {
        "INSERT INTO product VALUES(5001,1,'ERP-5001','H62-2.0mm','H62 铜板 2 mm','张','active','synthetic')",
        "INSERT INTO product VALUES(5002,1,'ERP-5002','H62-3.0mm','H62 铜板 3 mm','张','active','synthetic')",
        "INSERT INTO product VALUES(5003,1,'ERP-5003','T2-1.5mm','T2 铜板 1.5 mm','张','active','synthetic')",
        "INSERT INTO product VALUES(6001,2,'ERP-6001','M8-304','304 不锈钢螺栓 M8','件','active','synthetic')",
        "INSERT INTO product_attribute VALUES(1,5001,'material_grade','enum','','H62','',  'manual',1)",
        "INSERT INTO product_attribute VALUES(2,5001,'thickness','number','2.0','','mm','manual',1)",
        "INSERT INTO product_attribute VALUES(3,5001,'width','number','1000','','mm','manual',1)",
        "INSERT INTO product_attribute VALUES(4,5001,'length','number','2000','','mm','manual',1)",
        "INSERT INTO product_attribute VALUES(5,5002,'material_grade','enum','','H62','',  'manual',1)",
        "INSERT INTO product_attribute VALUES(6,5002,'thickness','number','3.0','','mm','manual',1)",
        "INSERT INTO product_attribute VALUES(7,5003,'material_grade','enum','','T2','',   'manual',1)",
        "INSERT INTO product_attribute VALUES(8,5003,'thickness','number','1.5','','mm','manual',1)",
        "INSERT INTO product_alias VALUES(1,5001,'H62铜板',1)",
        "INSERT INTO product_alias VALUES(2,5002,'厚铜板',1)",
    };
    for (auto s : products) if (!run(s)) return false;

    const char *quotes[] = {
        "INSERT INTO quote VALUES(88,'Q-2025-0088',1,'2025-11-20','historical','synthetic')",
        "INSERT INTO quote VALUES(112,'Q-2024-0112',2,'2024-08-05','historical','synthetic')",
        "INSERT INTO quote VALUES(205,'Q-2026-0205',1,'2026-05-12','historical','synthetic')",
        "INSERT INTO quote_line VALUES(231,88,3,5001,'300',300,'张',20300,6090000,1,'第2页第3行')",
        "INSERT INTO quote_line VALUES(232,88,4,5002,'150',150,'张',21500,3225000,1,'第2页第4行')",
        "INSERT INTO quote_line VALUES(240,112,1,5002,'120',120,'张',20800,2496000,0,'第1页第1行')",
        "INSERT INTO quote_line VALUES(411,205,2,5001,'500',500,'张',19900,9950000,1,'第3页第2行')",
        "INSERT INTO supplier VALUES(21,'华南铜材供应商')",
        "INSERT INTO supplier_quote VALUES(901,21,5001,19800,'张',1,0,'synthetic','2026-11-20T10:00:00+08:00','2026-12-31T23:59:59+08:00','valid','synthetic')",
        "INSERT INTO supplier_quote VALUES(902,21,5001,19500,'张',1,0,'synthetic','2026-10-15T10:00:00+08:00','2026-11-30T23:59:59+08:00','expired','synthetic')",
        "INSERT INTO material_price VALUES(801,'铜','H62',6500,'kg','synthetic','excluded','2026-11-20T10:00:00+08:00','2026-12-31T23:59:59+08:00','valid','synthetic')",
        "INSERT INTO inventory_snapshot VALUES(701,5001,'主仓','500',500,'张','synthetic','2026-11-22T08:00:00+08:00','valid','synthetic')",
    };
    for (auto s : quotes) if (!run(s)) return false;

    QJsonObject cond, formula;
    cond["material_grade"] = QJsonArray() << "H62" << "H59" << "T2";
    formula["rounding"] = QString("ROUND_HALF_UP");
    formula["precision"] = 2;
    formula["purchase_cost"] = QString("cost_basis.snapshot_price");
    const QJsonDocument cd(cond), fd(formula);
    q.prepare("INSERT INTO pricing_rule VALUES(31,?,3,1,?,?,'active'," + ts + ")");
    q.addBindValue("RULE-METAL-TRADE-01");
    q.addBindValue(QString::fromUtf8(cd.toJson(QJsonDocument::Compact)));
    q.addBindValue(QString::fromUtf8(fd.toJson(QJsonDocument::Compact)));
    if (!q.exec()) { setError("规则种子失败：" + q.lastError().text()); return false; }

    const QString inquiry[] = {
        "INSERT INTO inquiry VALUES(1001,1,'chat_export'," + ts + ",2,'PRICE_PENDING',"
            "'和上次那批 H62 铜板一样，这次要 2 mm 厚，先要 200 张',2,'synthetic')",
        "INSERT INTO inquiry_line VALUES(1,1001,5001,'200',200,'张',1)",
        "INSERT INTO requirement_field VALUES(1,1,'model_no','recognized','H62-2.0mm','','model',311)",
        "INSERT INTO requirement_field VALUES(2,1,'material_grade','recognized','H62','','ocr',312)",
        "INSERT INTO requirement_field VALUES(3,1,'thickness','needs_confirmation','2.0','mm','model',313)",
        "INSERT INTO requirement_field VALUES(4,1,'quantity','recognized','200','张','message',311)",
        "INSERT INTO requirement_field VALUES(5,1,'width','missing','','mm','model',NULL)",
        "INSERT INTO requirement_field VALUES(6,1,'length','missing','','mm','model',NULL)",
        "INSERT INTO message VALUES(1,1001,'客户'," + ts + ",'和上次那批 H62 铜板一样，这次要 2 mm 厚，先要 200 张')",
        "INSERT INTO attachment VALUES(101,1001,'data/attachments/101.png','sha256:101','H62 铜板 2.0mm','ok','synthetic')",
        "INSERT INTO evidence_link VALUES(311,'message',1,'消息 #17'," + ts + ",'客户原文')",
        "INSERT INTO evidence_link VALUES(312,'quote_line',231,'Q-2025-0088 第2页第3行'," + ts + ",'同客户同材质')",
        "INSERT INTO evidence_link VALUES(313,'attachment',101,'OCR 文本块 #4'," + ts + ",'识别来源')",
        "INSERT INTO evidence_link VALUES(321,'supplier_quote',901,'SQ-021 第1行'," + ts + ",'成本基准候选')",
        "INSERT INTO evidence_link VALUES(318,'material_price',801,'MP-018 第1行'," + ts + ",'仅参考')",
        "INSERT INTO evidence_link VALUES(333,'pricing_rule',31,'v3 公式'," + ts + ",'已使用版本不可改')",
        "INSERT INTO task_run VALUES(9101,1001,'run_20261123_0001','analyze','succeeded','',"
            "'qwen-vl',0,12500,''," + ts + "," + ts + ")",
    };
    for (auto s : inquiry) if (!run(s)) return false;
    return true;
}

void PricePair::rebuildFts()
{
    QSqlQuery del(m_db);
    del.exec("DELETE FROM search_document");
    QSqlQuery ins(m_db);
    const auto put = [&](const QString &type, int id, const QString &title, const QString &body) {
        ins.prepare("INSERT INTO search_document VALUES(?,?,?,?)");
        ins.addBindValue(type); ins.addBindValue(id); ins.addBindValue(title); ins.addBindValue(body);
        ins.exec();
    };
    QSqlQuery q(m_db);
    q.exec("SELECT id, model_no, name, erp_code FROM product");
    while (q.next())
        put("product", q.value(0).toInt(), q.value(1).toString() + " " + q.value(2).toString(),
            q.value(2).toString() + " " + q.value(3).toString() + " H62 铜板");
    q.exec("SELECT pl.id, pl.qty_text, p.model_no, p.name FROM quote_line pl "
           "LEFT JOIN product p ON p.id=pl.product_id");
    while (q.next())
        put("quote_line", q.value(0).toInt(), q.value(2).toString() + " " + q.value(3).toString(),
            q.value(3).toString() + " 历史报价 " + q.value(1).toString() + " 张");
}

// ---------- 读取与展示 ----------

QString PricePair::dbStats() const
{
    const auto count = [&](const char *table) {
        QSqlQuery q(m_db);
        q.exec(QString("SELECT COUNT(*) FROM %1").arg(table));
        return q.next() ? QString::number(q.value(0).toInt()) : QString("0");
    };
    return QString("客户 %1 · 商品 %2 · 报价行 %3 · 价格快照 %4 · 证据 %5 · 审计 %6 · 草稿 %7")
        .arg(count("customer"), count("product"), count("quote_line"), count("supplier_quote"),
             count("evidence_link"), count("audit_log"), count("draft"));
}

void PricePair::loadCase()
{
    QSqlQuery q(m_db);
    q.exec("SELECT i.*, c.name AS customer_name FROM inquiry i LEFT JOIN customer c ON c.id=i.customer_id "
           "WHERE i.id=" + QString::number(m_inquiry));
    if (q.next()) {
        m_status = q.value("status").toString();
        m_customer = q.value("customer_name").toString();
        m_message = q.value("raw_request").toString();
        m_inquiryId = QString("I%1").arg(m_inquiry);
        m_quantity = 200;
    }
    q.exec("SELECT trace_id, result_json FROM task_run WHERE inquiry_id=" + QString::number(m_inquiry) +
           " ORDER BY id DESC LIMIT 1");
    if (q.next()) {
        m_traceId = q.value(0).toString();
        const QJsonDocument doc = QJsonDocument::fromJson(q.value(1).toString().toUtf8());
        if (doc.isObject()) {
            const QJsonArray cs = doc.object().value("candidates").toArray();
            m_candidates.clear();
            for (const QJsonValue &v : cs) {
                const QJsonObject o = v.toObject();
                QVariantMap c;
                c["id"] = o.value("source_id").toInt();
                c["title"] = o.value("product_name").toString();
                c["meta"] = QString("%1 / 行%2 · %3")
                    .arg(o.value("quote_no").toString()).arg(o.value("line_no").toInt())
                    .arg(o.value("quote_date").toString());
                c["score"] = o.value("score").toDouble();
                c["matched"] = o.value("matched").toVariant().toStringList();
                c["different"] = o.value("different").toVariant().toStringList();
                c["unknown"] = o.value("unknown").toVariant().toStringList();
                c["warnings"] = o.value("warnings").toVariant().toStringList();
                c["evidence"] = o.value("evidence_ids").toVariant().toList();
                c["recommended"] = o.value("score").toDouble() >= 0.8;
                m_candidates.append(c);
            }
        }
    }
    // 需求卡
    const QMap<QString, QString> labels = {
        {"model_no", "型号"}, {"material_grade", "材料牌号"}, {"thickness", "目标厚度"},
        {"quantity", "数量"}, {"width", "宽度"}, {"length", "长度"}, {"surface", "表面处理"}};
    m_fields.clear();
    q.exec("SELECT * FROM requirement_field WHERE inquiry_line_id=1 ORDER BY id");
    while (q.next()) {
        QVariantMap f;
        const QString code = q.value("field_code").toString();
        f["code"] = code;
        f["label"] = labels.value(code, code);
        QString value = q.value("value_text").toString();
        if (!q.value("unit_code").toString().isEmpty() && !value.isEmpty())
            value += " " + q.value("unit_code").toString();
        f["value"] = value.isEmpty() ? QStringLiteral("未知") : value;
        f["source"] = q.value("source").toString();
        f["status"] = q.value("status").toString();
        f["id"] = q.value("id").toInt();
        m_fields.append(f);
    }
    // 证据
    m_evidence.clear();
    const QMap<QString, QString> titles = {
        {"message", "客户原始消息"}, {"quote_line", "历史报价行"}, {"attachment", "图片/OCR"},
        {"supplier_quote", "供应商报价快照"}, {"material_price", "材料价格快照"},
        {"pricing_rule", "成本规则版本"}};
    q.exec("SELECT * FROM evidence_link WHERE id IN (311,312,313,321,318,333) ORDER BY id");
    while (q.next()) {
        QVariantMap e;
        const QString type = q.value("source_type").toString();
        e["id"] = q.value("id").toInt();
        e["type"] = type;
        e["title"] = titles.value(type, type);
        e["time"] = q.value("captured_at").toString().left(16);
        e["source"] = QString("%1 #%2").arg(type).arg(q.value("source_id").toInt());
        e["locator"] = q.value("locator").toString();
        e["note"] = q.value("note").toString();
        QString body;
        if (type == "message") body = m_message;
        else if (type == "quote_line")
            body = "H62 铜板 3.0 mm × 300 张，单价 203.00 元/张；同客户同材质，厚度不同，不能直接套旧价。";
        else if (type == "supplier_quote") body = "198.00 元/张，含税、不含运费，有效期至 2026-12-31。";
        else if (type == "material_price") body = "铜 H62 65.00 元/kg，3.00 kg/张 → 195.00 元/张（仅参考，不入合计）。";
        else if (type == "pricing_rule") body = "采购成本 + 运费 + 包装 → 加价 10% → 总价；ROUND_HALF_UP，2 位。";
        else body = "标签图 OCR 文本：H62 铜板 2.0 mm。";
        e["body"] = body;
        m_evidence.append(e);
    }
    m_modelNote = QString("本机 OCR + 云端多模态（%1）").arg(m_traceId.isEmpty() ? "未运行" : "合成结果");
}

void PricePair::loadLists()
{
    QSqlQuery q(m_db);
    auto fill = [&](const QString &sql, QVariantList &out, const QStringList &cols) {
        out.clear();
        q.exec(sql);
        while (q.next()) {
            QVariantMap row;
            for (const QString &c : cols) row[c] = q.value(c);
            out.append(row);
        }
    };
    fill("SELECT i.id, c.name AS customer_name, i.status, i.content_version, i.raw_request "
         "FROM inquiry i LEFT JOIN customer c ON c.id=i.customer_id ORDER BY i.id", m_tasks,
         {"id", "customer_name", "status", "content_version", "raw_request"});
    fill("SELECT sq.id, sq.price_minor, sq.unit_code, sq.tax_included, sq.freight_included, "
         "sq.valid_until, mp.price_minor AS material_minor, inv.qty_text "
         "FROM supplier_quote sq LEFT JOIN material_price mp ON mp.id=801 "
         "LEFT JOIN inventory_snapshot inv ON inv.product_id=sq.product_id ORDER BY sq.id DESC", m_snapshots,
         {"id", "price_minor", "unit_code", "tax_included", "freight_included", "valid_until",
          "material_minor", "qty_text"});
    fill("SELECT id, user_id, action, object_type, object_id, result, trace_id, created_at "
         "FROM audit_log ORDER BY id DESC LIMIT 30", m_audit,
         {"id", "user_id", "action", "object_type", "object_id", "result", "trace_id", "created_at"});
    fill("SELECT id, code, version, status, created_at FROM pricing_rule ORDER BY code, version DESC", m_rules,
         {"id", "code", "version", "status", "created_at"});
    fill("SELECT id, inquiry_id, version, total_minor, status, created_at, review_comment "
         "FROM draft ORDER BY id DESC", m_drafts,
         {"id", "inquiry_id", "version", "total_minor", "status", "created_at", "review_comment"});
}

void PricePair::writeAudit(const QString &action, const QString &objectType, int objectId,
                           const QString &before, const QString &after)
{
    QSqlQuery q(m_db);
    q.prepare("INSERT INTO audit_log(user_id,action,object_type,object_id,before_json,after_json,"
              "result,trace_id,created_at) VALUES(2,?,?,?,?,?,'success',?,?)");
    q.addBindValue(action); q.addBindValue(objectType); q.addBindValue(objectId);
    q.addBindValue(before); q.addBindValue(after);
    q.addBindValue(m_traceId); q.addBindValue(nowIso());
    q.exec();
}

qint64 PricePair::parseMoney(const QString &text, bool *ok) const
{
    bool good = false;
    const double v = text.toDouble(&good);
    if (ok) *ok = good;
    return good ? static_cast<qint64>(v * 100.0 + 0.5) : 0;
}

QString PricePair::moneyString(qint64 minor) const
{
    return QString("%1.%2").arg(minor / 100).arg(qAbs(minor) % 100, 2, 10, QChar('0'));
}

int PricePair::rateBps(const QString &text) const
{
    bool ok = false;
    const double v = text.toDouble(&ok);
    return ok ? static_cast<int>(v * 10000.0 + 0.5) : 0;
}

bool PricePair::canTransition(const QString &from, const QString &to)
{
    QMap<QString, QStringList> allowed = {
        {"DRAFT", {"ANALYZING", "CANCELED"}},
        {"ANALYZING", {"SEARCHED", "NEEDS_INPUT"}},
        {"NEEDS_INPUT", {"ANALYZING", "SEARCHED", "CANCELED"}},
        {"SEARCHED", {"NEEDS_INPUT", "PRICE_PENDING", "REVIEW", "CANCELED"}},
        {"PRICE_PENDING", {"NEEDS_INPUT", "SEARCHED", "REVIEW"}},
        {"REVIEW", {"APPROVED", "REJECTED"}},
        {"REJECTED", {"PRICE_PENDING"}},
        {"APPROVED", {"PRICE_PENDING"}},
    };
    if (!allowed.value(from).contains(to)) {
        setError(QString("非法状态转换：%1 → %2").arg(from, to));
        return false;
    }
    return true;
}

// ---------- 业务动作 ----------

bool PricePair::analyze()
{
    if (!canTransition(m_status, "SEARCHED")) return false;
    QSqlQuery q(m_db);
    const QString text = m_message;
    QRegularExpression matRe("(H62|H59|T2|304)");
    QRegularExpression thickRe("(\\d+(?:\\.\\d+)?)\\s*mm");
    QRegularExpression qtyRe("(\\d+)\\s*张");
    const QString material = matRe.match(text).captured(1);
    const QString thickness = thickRe.match(text).captured(1);
    const QString qty = qtyRe.match(text).captured(1);

    // 三路召回：结构化精确、文本相似（FTS/LIKE）、上下文关联
    QVariantList merged;
    QMap<QString, QVariantMap> byKey;
    auto absorb = [&](const QString &sql, const QVariantList &args, const QString &reason) {
        QSqlQuery s(m_db);
        s.prepare(sql);
        for (const QVariant &a : args) s.addBindValue(a);
        if (!s.exec()) return;
        while (s.next()) {
            const QString key = s.value("source_type").toString() + ":" + s.value("source_id").toString();
            if (!byKey.contains(key)) {
                QVariantMap c;
                c["source_type"] = s.value("source_type").toString();
                c["source_id"] = s.value("source_id").toInt();
                c["product_id"] = s.value("product_id").toInt();
                c["price_minor"] = s.value("unit_price_minor").toInt();
                c["qty_text"] = s.value("qty_text").toString();
                c["quote_no"] = s.value("quote_no").toString();
                c["line_no"] = s.value("line_no").toInt();
                c["quote_date"] = s.value("quote_date").toString();
                c["product_name"] = s.value("product_name").toString();
                c["model_no"] = s.value("model_no").toString();
                c["cost_detail_available"] = s.value("cost_detail_available").toInt();
                c["reasons"] = QStringList{reason};
                byKey.insert(key, c);
            } else {
                auto c = byKey[key];
                QStringList r = c["reasons"].toStringList();
                r.append(reason); c["reasons"] = r; byKey[key] = c;
            }
        }
    };
    const QString base = "SELECT 'quote_line' AS source_type, pl.id AS source_id, pl.product_id, "
        "pl.unit_price_minor, pl.qty_text, q.quote_no, pl.line_no, q.quote_date, "
        "p.model_no, p.name AS product_name, pl.cost_detail_available FROM quote_line pl "
        "JOIN quote q ON q.id=pl.quote_id LEFT JOIN product p ON p.id=pl.product_id "
        "WHERE q.status='historical'";
    absorb(base + " AND q.customer_id=1 AND p.model_no LIKE ? ORDER BY q.quote_date DESC LIMIT 20",
           {"H62%"}, "结构化精确命中");
    absorb(base + " AND (p.name LIKE ? OR p.model_no LIKE ?) LIMIT 20",
           {"%铜板%", "%H62%"}, "全文相似");
    absorb(base + " AND q.customer_id=1 ORDER BY q.quote_date DESC LIMIT 20",
           {}, "上下文关联");

    // 硬过滤 + 打分 + 三类理由
    m_candidates.clear();
    for (auto it = byKey.constBegin(); it != byKey.constEnd(); ++it) {
        QVariantMap c = it.value();
        const int pid = c["product_id"].toInt();
        QSqlQuery p(m_db);
        p.prepare("SELECT status FROM product WHERE id=?"); p.addBindValue(pid); p.exec();
        if (p.next() && p.value(0).toString() != "active") continue; // 停用商品排除
        QStringList matched, different, unknown, warnings;
        for (const QString &r : c["reasons"].toStringList()) matched << r;
        // 材料与规格核对
        QSqlQuery a(m_db);
        a.prepare("SELECT enum_value FROM product_attribute WHERE product_id=? AND attribute_code='material_grade'");
        a.addBindValue(pid); a.exec();
        const QString grade = a.next() ? a.value(0).toString() : QString();
        if (!material.isEmpty() && !grade.isEmpty() && grade != material)
            different << QString("材料 %1 → %2").arg(material, grade);
        a.prepare("SELECT number_text FROM product_attribute WHERE product_id=? AND attribute_code='thickness'");
        a.addBindValue(pid); a.exec();
        const QString thick = a.next() ? a.value(0).toString() : QString();
        if (!thickness.isEmpty() && !thick.isEmpty() && thick != thickness)
            different << QString("厚度 %1 → %2 mm").arg(thick, thickness);
        unknown << "表面处理";
        if (!c["cost_detail_available"].toBool()) warnings << "无成本明细，仅文字参考";
        if (c["quote_date"].toString() < "2026-01-01") warnings << "旧价格时点，需复核";

        double score = 0.30 * (c["model_no"].toString().contains("H62") ? 1.0 : 0.5)
                     + 0.20 * (different.isEmpty() ? 1.0 : 0.5)
                     + 0.15 * 0.6 + 0.10 * 1.0 + 0.08 * 0.7 + 0.07 * 1.0 + 0.05 * 0.5 + 0.05 * 1.0;
        if (!grade.isEmpty() && !material.isEmpty() && grade != material) score -= 0.30;
        score = qBound(0.0, score, 1.0);

        QVariantMap card;
        card["id"] = c["source_id"];
        card["title"] = c["product_name"].toString() + " · 历史报价行";
        card["meta"] = QString("%1 / 行%2 · %3").arg(c["quote_no"].toString())
                       .arg(c["line_no"].toInt()).arg(c["quote_date"].toString());
        card["score"] = score;
        card["matched"] = matched; card["different"] = different;
        card["unknown"] = unknown; card["warnings"] = warnings;
        card["evidence"] = QVariantList() << 312 << 321;
        card["recommended"] = score >= 0.75;
        m_candidates.append(card);
    }
    std::sort(m_candidates.begin(), m_candidates.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap()["score"].toDouble() > b.toMap()["score"].toDouble();
    });
    if (m_candidates.size() > 20) m_candidates = m_candidates.mid(0, 20);

    // 需求字段保留待确认状态；写 task_run 与审计
    m_traceId = "run_" + QDateTime::currentDateTime().toString("yyyyMMdd_hhmmss");
    QJsonArray arr;
    for (const QVariant &v : m_candidates) {
        const QVariantMap c = v.toMap();
        QJsonObject o;
        o["source_id"] = c["id"].toInt();
        o["score"] = c["score"].toDouble();
        o["matched"] = QJsonArray::fromStringList(c["matched"].toStringList());
        o["different"] = QJsonArray::fromStringList(c["different"].toStringList());
        o["unknown"] = QJsonArray::fromStringList(c["unknown"].toStringList());
        o["warnings"] = QJsonArray::fromStringList(c["warnings"].toStringList());
        QJsonArray ev;
        const QVariantList evList = c["evidence"].toList();
        for (const QVariant &evv : evList) ev.append(QJsonValue::fromVariant(evv));
        o["evidence_ids"] = ev;
        o["product_name"] = c["title"].toString();
        o["quote_no"] = c["meta"].toString();
        arr.append(o);
    }
    QJsonObject result;
    result["requirements"] = QJsonObject{{"material_grade", material}, {"thickness", thickness}, {"quantity", qty}};
    result["candidates"] = arr;
    result["warnings"] = QJsonArray({"商品尺寸待确认", "供应商报价 2026-12-31 到期"});
    const QString json = QString::fromUtf8(QJsonDocument(result).toJson(QJsonDocument::Compact));
    q.prepare("UPDATE task_run SET state='succeeded', result_json=?, elapsed_ms=1800, finished_at=? "
              "WHERE inquiry_id=? AND kind='analyze'");
    q.addBindValue(json); q.addBindValue(nowIso()); q.addBindValue(m_inquiry); q.exec();
    q.prepare("UPDATE inquiry SET status='SEARCHED' WHERE id=?"); q.addBindValue(m_inquiry); q.exec();
    m_status = "SEARCHED";
    writeAudit("inquiry.analyze", "task_run", 9101, QString(), json.left(120));
    m_lastError.clear();
    loadLists();
    emit actionFinished("analyze", true);
    emit caseChanged();
    return true;
}

bool PricePair::confirmField(int fieldId, const QString &value)
{
    QSqlQuery q(m_db);
    q.prepare("UPDATE requirement_field SET value_text=?, status='recognized', source='manual' WHERE id=?");
    q.addBindValue(value); q.addBindValue(fieldId);
    if (!q.exec()) { setError(q.lastError().text()); return false; }
    q.prepare("UPDATE inquiry SET content_version=content_version+1 WHERE id=?");
    q.addBindValue(m_inquiry); q.exec();
    writeAudit("field.confirm", "requirement_field", fieldId, QString(), value);
    m_lastError.clear();
    loadCase(); loadLists();
    emit actionFinished("confirmField", true);
    emit caseChanged();
    return true;
}

bool PricePair::createDraft(const QString &basis, double freight, double packaging)
{
    QSqlQuery q(m_db);
    // 8 项校验的简化实现：状态、商品、数量、必需规格、快照有效期、规则
    QSqlQuery f(m_db);
    f.exec("SELECT field_code, status, value_text FROM requirement_field WHERE inquiry_line_id=1");
    QStringList missing;
    while (f.next()) {
        const QString code = f.value("field_code").toString();
        if (code == "width" || code == "length") {
            if (f.value("status").toString() == "missing" || f.value("value_text").toString().isEmpty())
                missing << code;
        }
    }
    if (!missing.isEmpty()) {
        setError("MISSING_REQUIRED_ATTRIBUTE：请先人工确认 " + missing.join("、"));
        return false;
    }
    if (!canTransition(m_status, "REVIEW")) return false;

    const bool useSupplier = (basis == QLatin1String("supplier"));
    const qint64 purchase = useSupplier ? 19800 : 19500; // 分
    const qint64 freightMinor = parseMoney(QString::number(freight, 'f', 2));
    const qint64 packagingMinor = parseMoney(QString::number(packaging, 'f', 2));
    const qint64 subtotal = purchase + freightMinor + packagingMinor;
    const int markup = rateBps("0.10");
    const qint64 unit = (subtotal * markup + 5000) / 10000; // ROUND_HALF_UP
    const qint64 total = unit * 200;

    const QString ts = nowIso();
    q.exec("SELECT COALESCE(MAX(version),0)+1 AS v FROM draft WHERE inquiry_id=" + QString::number(m_inquiry));
    const int version = q.next() ? q.value(0).toInt() : 1;
    q.prepare("INSERT INTO draft(inquiry_id,version,customer_id,total_minor,status,created_at) "
              "VALUES(?,?,1,?,'editable',?)");
    q.addBindValue(m_inquiry); q.addBindValue(version); q.addBindValue(total); q.addBindValue(ts);
    if (!q.exec()) { setError(q.lastError().text()); return false; }
    m_draftId = q.lastInsertId().toInt();

    q.prepare("INSERT INTO draft_line(draft_id,line_no,product_id,qty_text,qty_scaled,unit_price_minor,"
              "amount_minor,rule_code,rule_version) VALUES(?,1,5001,'200',200,?,?,'RULE-METAL-TRADE-01',3)");
    q.addBindValue(m_draftId); q.addBindValue(unit); q.addBindValue(total); q.exec();

    QJsonArray steps;
    auto step = [&](int n, const QString &label, const QString &formula, const QString &value,
                    const QString &badge, const QString &kind) {
        steps.append(QJsonObject{{"n", n}, {"label", label}, {"formula", formula},
                                  {"value", value}, {"badge", badge}, {"kind", kind}});
    };
    step(1, "商品与规格", "P1001 · H62 铜板 · 2.0 mm", "已确认", "人工确认", "human");
    step(2, "数量与单位", "取自当前消息", "200 张", "原文识别", "human");
    step(3, "材料参考成本", "3.00 kg × 65.00 元/kg", "195.00 元/张", "参考·不入合计", "ref");
    step(4, "采购成本基准", useSupplier ? "供应商报价 SQ-021" : "材料价格换算 MP-018",
         moneyString(purchase) + " 元/张", "程序计算", "calc");
    step(5, "运费", "来源：本次输入", moneyString(freightMinor) + " 元/张", "程序计算", "calc");
    step(6, "包装及其他", "已确认费用", moneyString(packagingMinor) + " 元/张", "程序计算", "calc");
    step(7, "核算成本合计", "采购 + 运费 + 包装", moneyString(subtotal) + " 元/张", "程序计算", "calc");
    step(8, "加价 10%", "规则 RULE-METAL-TRADE-01 v3", moneyString(unit) + " 元/张", "程序计算", "calc");
    step(9, "总价", moneyString(unit) + " × 200 张", moneyString(total) + " 元", "程序计算", "calc");
    const QString stepsJson = QString::fromUtf8(QJsonDocument(steps).toJson(QJsonDocument::Compact));
    q.prepare("INSERT INTO cost_calculation(draft_id,version,cost_basis,supplier_quote_id,"
              "material_price_id,steps_json,result_json,rule_code,rule_version,calculated_at) "
              "VALUES(?,1,?,?,?,?,?,'RULE-METAL-TRADE-01',3,?)");
    q.addBindValue(m_draftId); q.addBindValue(useSupplier ? "supplier_quote" : "material_price");
    q.addBindValue(useSupplier ? 901 : QVariant()); q.addBindValue(useSupplier ? QVariant() : 801);
    q.addBindValue(stepsJson);
    q.addBindValue(QString("{\"unit_minor\":%1,\"total_minor\":%2}").arg(unit).arg(total));
    q.addBindValue(ts); q.exec();

    q.prepare("UPDATE inquiry SET status='REVIEW' WHERE id=?"); q.addBindValue(m_inquiry); q.exec();
    m_status = "REVIEW";
    m_steps.clear();
    for (const QJsonValue &v : steps) {
        const QJsonObject o = v.toObject();
        QVariantMap s;
        s["n"] = o.value("n").toInt(); s["label"] = o.value("label").toString();
        s["formula"] = o.value("formula").toString(); s["value"] = o.value("value").toString();
        s["badge"] = o.value("badge").toString(); s["kind"] = o.value("kind").toString();
        m_steps.append(s);
    }
    writeAudit("draft.create", "draft", m_draftId, QString(),
               QString("v%1 total=%2").arg(version).arg(moneyString(total)));
    m_lastError.clear();
    loadLists();
    emit actionFinished("createDraft", true);
    emit caseChanged();
    return true;
}

bool PricePair::applyOverride(double value, const QString &reason)
{
    if (m_draftId <= 0) { setError("尚未生成草稿"); return false; }
    const qint64 v = parseMoney(QString::number(value, 'f', 2));
    QSqlQuery q(m_db);
    q.exec("SELECT id, qty_scaled, unit_price_minor FROM draft_line WHERE draft_id=" + QString::number(m_draftId));
    if (!q.next()) { setError("草稿行不存在"); return false; }
    const int lineId = q.value(0).toInt();
    const qint64 qty = q.value(1).toInt();
    q.prepare("UPDATE draft_line SET unit_price_minor=?, amount_minor=? WHERE id=?");
    q.addBindValue(v); q.addBindValue(v * qty); q.addBindValue(lineId); q.exec();
    q.prepare("INSERT INTO override_record(draft_line_id,field,original_text,corrected_text,"
              "reason_code,comment,operator_id,created_at) VALUES(?,?,?,?,?,?,2,?)");
    q.addBindValue(lineId); q.addBindValue("unit_price");
    q.addBindValue(moneyString(q.value(2).toInt())); q.addBindValue(moneyString(v));
    q.addBindValue(reason); q.addBindValue("人工覆盖，原值保留"); q.addBindValue(nowIso()); q.exec();
    q.prepare("UPDATE draft SET total_minor=? WHERE id=?");
    q.addBindValue(v * qty); q.addBindValue(m_draftId); q.exec();
    // 在原步骤上标注覆盖，不改原值
    for (const QVariant &sv : m_steps) {
        QVariantMap s = sv.toMap();
        if (s["n"].toInt() == 5) {
            s["formula"] = "原值 2.00 · 原因：" + reason;
            s["value"] = moneyString(v) + " 元/张";
            s["badge"] = "人工覆盖";
            s["kind"] = "override";
        }
    }
    writeAudit("override.apply", "draft_line", lineId, QString(), moneyString(v));
    m_lastError.clear();
    loadLists();
    emit actionFinished("applyOverride", true);
    emit caseChanged();
    return true;
}

bool PricePair::submitDraft()
{
    if (m_draftId <= 0) { setError("尚未生成草稿"); return false; }
    QSqlQuery q(m_db);
    q.exec("SELECT status FROM draft WHERE id=" + QString::number(m_draftId));
    if (!q.next() || q.value(0).toString() != "editable") { setError("草稿状态不允许提交"); return false; }
    q.exec("UPDATE draft SET status='submitted' WHERE id=" + QString::number(m_draftId));
    q.exec("UPDATE inquiry SET status='REVIEW' WHERE id=" + QString::number(m_inquiry));
    m_status = "REVIEW";
    writeAudit("draft.submit", "draft", m_draftId);
    m_lastError.clear();
    loadLists(); emit actionFinished("submitDraft", true); emit caseChanged();
    return true;
}

bool PricePair::approveDraft(bool approve, const QString &comment)
{
    if (m_draftId <= 0) { setError("尚未生成草稿"); return false; }
    if (!approve && comment.trimmed().isEmpty()) { setError("退回必须填写原因"); return false; }
    if (!canTransition(m_status, approve ? "APPROVED" : "REJECTED")) return false;
    QSqlQuery q(m_db);
    q.prepare("UPDATE draft SET status=?, reviewed_at=?, review_comment=? WHERE id=?");
    q.addBindValue(approve ? "approved" : "rejected"); q.addBindValue(nowIso());
    q.addBindValue(comment); q.addBindValue(m_draftId); q.exec();
    q.prepare("UPDATE inquiry SET status=? WHERE id=?");
    q.addBindValue(approve ? "APPROVED" : "REJECTED"); q.addBindValue(m_inquiry); q.exec();
    m_status = approve ? "APPROVED" : "REJECTED";
    writeAudit("draft.confirm", "draft", m_draftId, QString(), comment);
    m_lastError.clear();
    loadLists(); emit actionFinished("approveDraft", true); emit caseChanged();
    return true;
}

bool PricePair::importRows(const QString &jsonRows, const QString &entityType)
{
    const QJsonDocument doc = QJsonDocument::fromJson(jsonRows.toUtf8());
    if (!doc.isArray()) { setError("导入数据必须是 JSON 数组"); return false; }
    const QJsonArray rows = doc.array();
    const QString ts = nowIso();
    QSqlQuery q(m_db);
    q.prepare("INSERT INTO import_batch(batch_no,file_name,entity_type,source_tag,status,started_at) "
              "VALUES(?,?,?,'synthetic','validated',?)");
    q.addBindValue("IMP-" + QDateTime::currentDateTime().toString("yyyyMMddhhmmss"));
    q.addBindValue("rows.json"); q.addBindValue(entityType); q.addBindValue(ts);
    if (!q.exec()) { setError(q.lastError().text()); return false; }
    const int batchId = q.lastInsertId().toInt();
    int okCount = 0;
    for (int i = 0; i < rows.size(); ++i) {
        const QJsonObject o = rows.at(i).toObject();
        bool ok = true;
        if (entityType == "supplier_quote") {
            bool conv = false;
            o.value("price").toString().toDouble(&conv);
            ok = conv && !o.value("unit_code").toString().isEmpty();
        }
        q.prepare("INSERT INTO import_row(batch_id,row_no,raw_json,status,error_code,error_message) "
                  "VALUES(?,?,?,?,?,?)");
        q.addBindValue(batchId); q.addBindValue(i + 1);
        q.addBindValue(QString::fromUtf8(QJsonDocument(o).toJson(QJsonDocument::Compact)));
        q.addBindValue(ok ? "ok" : "error");
        q.addBindValue(ok ? QVariant() : QVariant("VALIDATION_FAILED"));
        q.addBindValue(ok ? QVariant() : QVariant("价格或单位不合法"));
        q.exec();
        if (ok) {
            ++okCount;
            q.prepare("INSERT INTO supplier_quote(supplier_id,product_id,price_minor,unit_code,"
                      "tax_included,freight_included,source,observed_at,valid_until,status,source_tag) "
                      "VALUES(?,5001,?,?,1,0,'import',?,'2026-12-31T23:59:59+08:00','valid','synthetic')");
            q.addBindValue(o.value("supplier_id").toInt(21));
            q.addBindValue(parseMoney(o.value("price").toString()));
            q.addBindValue(o.value("unit_code").toString("张"));
            q.addBindValue(ts); q.exec();
        }
    }
    q.exec("UPDATE import_batch SET status='committed', finished_at='" + ts + "' WHERE id=" + QString::number(batchId));
    writeAudit("price.import", "import_batch", batchId, QString(), QString("ok=%1").arg(okCount));
    m_lastError.clear();
    rebuildFts(); loadLists();
    emit actionFinished("importRows", true);
    emit caseChanged();
    return true;
}

bool PricePair::backup()
{
    const QString dir = QCoreApplication::applicationDirPath() + "/data/backup";
    QDir().mkpath(dir);
    const QString target = dir + "/backup_" + QDateTime::currentDateTime().toString("yyyyMMdd_hhmmss") + ".db";
    if (!QFile::copy(QCoreApplication::applicationDirPath() + "/data/pricepair.db", target)) {
        setError("备份失败：" + target);
        return false;
    }
    writeAudit("backup.create", "database", 0, QString(), target);
    loadLists();
    m_lastError.clear();
    emit actionFinished("backup", true);
    emit caseChanged();
    return true;
}

QString PricePair::exportDraft()
{
    if (m_draftId <= 0) { setError("尚未生成草稿"); return QString(); }
    QSqlQuery q(m_db);
    q.exec("SELECT d.version, d.total_minor, c.name, p.name, dl.qty_text, dl.unit_price_minor "
           "FROM draft d JOIN customer c ON c.id=d.customer_id "
           "JOIN draft_line dl ON dl.draft_id=d.id JOIN product p ON p.id=dl.product_id "
           "WHERE d.id=" + QString::number(m_draftId));
    QString html;
    if (q.next()) {
        html = QString("<b>报价单预览（内部草稿 v%1）</b><br>客户：%2<br>商品：%3<br>数量：%4 张<br>"
                       "单价：%5 元<br><b>总价：%6 元</b><br><br>"
                       "<font color='#888'>仅对客字段；不含供应商成本、材料成本与内部利润。"
                       "最终报价由人审核，不自动对客。</font>")
                .arg(q.value(0).toInt()).arg(q.value(2).toString()).arg(q.value(3).toString())
                .arg(q.value(4).toString()).arg(moneyString(q.value(5).toLongLong()))
                .arg(moneyString(q.value(1).toLongLong()));
    }
    writeAudit("quote.export", "draft", m_draftId);
    loadLists();
    emit actionFinished("exportDraft", true);
    return html;
}

void PricePair::selectTask(int id)
{
    if (id <= 0) return;
    m_inquiry = id;
    QSqlQuery q(m_db);
    q.exec("SELECT status FROM inquiry WHERE id=" + QString::number(id));
    if (q.next()) m_status = q.value(0).toString();
    loadCase(); loadLists();
    emit caseChanged();
}
