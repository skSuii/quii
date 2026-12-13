-- 初始结构：来自《详细设计02-数据库 §3 完整 DDL》
-- 版本表 schema_migrations 由迁移框架创建，不在本文件内重复定义。

-- 3.1 用户、客户与权限
CREATE TABLE app_user (
    id            INTEGER PRIMARY KEY,
    username      TEXT NOT NULL UNIQUE,
    display_name  TEXT NOT NULL,
    password_hash TEXT NOT NULL,
    role          TEXT NOT NULL CHECK(role IN
                  ('quoter','purchaser','warehouse','reviewer','admin','owner')),
    status        TEXT NOT NULL DEFAULT 'active' CHECK(status IN ('active','disabled')),
    failed_login  INTEGER NOT NULL DEFAULT 0,
    locked_until  TEXT,
    created_at    TEXT NOT NULL,
    updated_at    TEXT NOT NULL
);

CREATE TABLE customer (
    id            INTEGER PRIMARY KEY,
    customer_code TEXT UNIQUE,
    name          TEXT NOT NULL,
    region        TEXT,
    contact_name  TEXT,
    status        TEXT NOT NULL DEFAULT 'active' CHECK(status IN ('active','inactive','suspect_duplicate')),
    source_system TEXT,
    source_id     TEXT,
    source_tag    TEXT NOT NULL DEFAULT 'open',
    approval_id   TEXT,
    created_at    TEXT NOT NULL,
    updated_at    TEXT NOT NULL,
    UNIQUE(source_system, source_id)
);

CREATE TABLE customer_alias (
    id           INTEGER PRIMARY KEY,
    customer_id  INTEGER NOT NULL REFERENCES customer(id),
    alias        TEXT NOT NULL,
    source       TEXT,
    reviewed     INTEGER NOT NULL DEFAULT 0,
    source_tag   TEXT NOT NULL DEFAULT 'open',
    UNIQUE(alias, customer_id)
);

-- 3.2 商品、属性与别名
CREATE TABLE product_family (
    id              INTEGER PRIMARY KEY,
    code            TEXT NOT NULL UNIQUE,
    name            TEXT NOT NULL,
    attr_template   TEXT NOT NULL DEFAULT '[]',
    default_rule_code TEXT,
    status          TEXT NOT NULL DEFAULT 'active',
    created_at      TEXT NOT NULL
);

CREATE TABLE attribute_def (
    id              INTEGER PRIMARY KEY,
    code            TEXT NOT NULL UNIQUE,
    name            TEXT NOT NULL,
    data_type       TEXT NOT NULL CHECK(data_type IN ('number','text','enum')),
    unit_code       TEXT,
    enum_values     TEXT,
    required_for_price INTEGER NOT NULL DEFAULT 0,
    display_order   INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE product (
    id            INTEGER PRIMARY KEY,
    family_id     INTEGER NOT NULL REFERENCES product_family(id),
    erp_code      TEXT,
    model_no      TEXT,
    name          TEXT NOT NULL,
    unit_code     TEXT NOT NULL,
    status        TEXT NOT NULL DEFAULT 'active' CHECK(status IN ('active','inactive','suspect_duplicate')),
    brand         TEXT,
    origin        TEXT,
    standard      TEXT,
    source_system TEXT,
    source_id     TEXT,
    source_tag    TEXT NOT NULL DEFAULT 'open',
    approval_id   TEXT,
    created_at    TEXT NOT NULL,
    updated_at    TEXT NOT NULL,
    UNIQUE(source_system, source_id)
);

CREATE TABLE product_alias (
    id          INTEGER PRIMARY KEY,
    product_id  INTEGER NOT NULL REFERENCES product(id),
    alias       TEXT NOT NULL,
    alias_type  TEXT NOT NULL DEFAULT 'colloquial'
                CHECK(alias_type IN ('colloquial','abbr','typo','supplier','legacy')),
    reviewed    INTEGER NOT NULL DEFAULT 0,
    source      TEXT,
    UNIQUE(product_id, alias)
);

CREATE TABLE product_attribute (
    id             INTEGER PRIMARY KEY,
    product_id     INTEGER NOT NULL REFERENCES product(id),
    attribute_code TEXT NOT NULL REFERENCES attribute_def(code),
    value_kind     TEXT NOT NULL CHECK(value_kind IN ('number','text','enum')),
    number_text    TEXT,
    number_scaled  INTEGER,
    number_scale   INTEGER,
    text_value     TEXT,
    enum_value     TEXT,
    unit_code      TEXT,
    source         TEXT NOT NULL,
    confidence     REAL,
    reviewed       INTEGER NOT NULL DEFAULT 0,
    created_at     TEXT NOT NULL,
    UNIQUE(product_id, attribute_code, source)
);

-- 3.3 询价、消息与附件
CREATE TABLE inquiry (
    id             INTEGER PRIMARY KEY,
    customer_id    INTEGER REFERENCES customer(id),
    source_channel TEXT NOT NULL CHECK(source_channel IN
                   ('manual','chat_export','image','email','android')),
    started_at     TEXT NOT NULL,
    owner_id       INTEGER REFERENCES app_user(id),
    status         TEXT NOT NULL CHECK(status IN
                   ('DRAFT','ANALYZING','NEEDS_INPUT','SEARCHED','PRICE_PENDING',
                    'REVIEW','APPROVED','REJECTED','CANCELED')),
    raw_request    TEXT,
    content_version INTEGER NOT NULL DEFAULT 1,
    source_tag     TEXT NOT NULL DEFAULT 'open',
    approval_id    TEXT,
    created_at     TEXT NOT NULL,
    updated_at     TEXT NOT NULL
);

CREATE TABLE inquiry_line (
    id              INTEGER PRIMARY KEY,
    inquiry_id      INTEGER NOT NULL REFERENCES inquiry(id),
    product_id      INTEGER REFERENCES product(id),
    raw_description TEXT,
    qty_text        TEXT,
    qty_scaled      INTEGER,
    qty_scale       INTEGER,
    qty_unit_code   TEXT,
    selected        INTEGER NOT NULL DEFAULT 0,
    confirmed_by    INTEGER REFERENCES app_user(id),
    confirmed_at    TEXT
);

CREATE TABLE requirement_field (
    id            INTEGER PRIMARY KEY,
    inquiry_line_id INTEGER NOT NULL REFERENCES inquiry_line(id),
    field_code    TEXT NOT NULL,
    status        TEXT NOT NULL CHECK(status IN ('recognized','inferred','needs_confirmation','missing')),
    value_text    TEXT,
    value_scaled  INTEGER,
    value_scale   INTEGER,
    unit_code     TEXT,
    source        TEXT NOT NULL,
    evidence_id   INTEGER,
    confirmed_by  INTEGER REFERENCES app_user(id),
    confirmed_at  TEXT
);

CREATE TABLE message (
    id            INTEGER PRIMARY KEY,
    inquiry_id    INTEGER NOT NULL REFERENCES inquiry(id),
    sender        TEXT NOT NULL,
    sent_at       TEXT,
    body          TEXT NOT NULL,
    source        TEXT,
    attachment_id INTEGER REFERENCES attachment(id),
    content_hash  TEXT
);

CREATE TABLE attachment (
    id             INTEGER PRIMARY KEY,
    inquiry_id     INTEGER REFERENCES inquiry(id),
    file_path      TEXT NOT NULL,
    thumb_path     TEXT,
    masked_path    TEXT,
    media_type     TEXT NOT NULL,
    mime_type      TEXT,
    width          INTEGER,
    height         INTEGER,
    size_bytes     INTEGER NOT NULL,
    sha256         TEXT NOT NULL,
    phash          TEXT,
    ocr_text       TEXT,
    ocr_blocks_json TEXT,
    parse_status   TEXT NOT NULL DEFAULT 'pending' CHECK(parse_status IN
                   ('pending','ok','partial','failed','manual')),
    source_tag     TEXT NOT NULL DEFAULT 'open',
    created_at     TEXT NOT NULL,
    UNIQUE(inquiry_id, sha256)
);

-- 3.4 历史报价、成本与证据
CREATE TABLE quote (
    id             INTEGER PRIMARY KEY,
    quote_no       TEXT NOT NULL,
    customer_id    INTEGER REFERENCES customer(id),
    quote_date     TEXT NOT NULL,
    date_confidence TEXT NOT NULL DEFAULT 'exact' CHECK(date_confidence IN ('exact','approx','unknown')),
    currency       TEXT NOT NULL DEFAULT 'CNY',
    tax_rate_text  TEXT,
    status         TEXT NOT NULL CHECK(status IN ('historical','draft','approved','void')),
    source_file_id INTEGER REFERENCES attachment(id),
    source_system  TEXT,
    source_id      TEXT,
    source_tag     TEXT NOT NULL DEFAULT 'open',
    approval_id    TEXT,
    created_at     TEXT NOT NULL,
    UNIQUE(source_system, source_id)
);

CREATE TABLE quote_line (
    id             INTEGER PRIMARY KEY,
    quote_id       INTEGER NOT NULL REFERENCES quote(id),
    line_no        INTEGER NOT NULL,
    product_id     INTEGER REFERENCES product(id),
    raw_product_text TEXT,
    qty_text       TEXT NOT NULL,
    qty_scaled     INTEGER NOT NULL,
    qty_scale      INTEGER NOT NULL,
    qty_unit_code  TEXT NOT NULL,
    parameter_text TEXT,
    unit_price_minor INTEGER,
    amount_minor   INTEGER,
    currency       TEXT NOT NULL DEFAULT 'CNY',
    rule_version   TEXT,
    note           TEXT,
    cost_detail_available INTEGER NOT NULL DEFAULT 0,
    locator        TEXT,
    UNIQUE(quote_id, line_no)
);

CREATE TABLE cost_calculation (
    id                INTEGER PRIMARY KEY,
    quote_line_id     INTEGER REFERENCES quote_line(id),
    draft_id          INTEGER REFERENCES draft(id),
    version           INTEGER NOT NULL DEFAULT 1,
    cost_basis        TEXT NOT NULL CHECK(cost_basis IN ('supplier_quote','material_price')),
    supplier_quote_id INTEGER REFERENCES supplier_quote(id),
    material_price_id INTEGER REFERENCES material_price(id),
    qty_text          TEXT NOT NULL,
    qty_scaled        INTEGER NOT NULL,
    qty_scale         INTEGER NOT NULL,
    qty_unit_code     TEXT NOT NULL,
    components_json   TEXT NOT NULL,
    steps_json        TEXT NOT NULL,
    result_json       TEXT NOT NULL,
    rule_code         TEXT NOT NULL,
    rule_version      INTEGER NOT NULL,
    calculated_at     TEXT NOT NULL,
    calculated_by     INTEGER REFERENCES app_user(id),
    UNIQUE(draft_id, version)
);

CREATE TABLE evidence_link (
    id            INTEGER PRIMARY KEY,
    quote_line_id INTEGER REFERENCES quote_line(id),
    inquiry_line_id INTEGER REFERENCES inquiry_line(id),
    requirement_field_id INTEGER REFERENCES requirement_field(id),
    source_type   TEXT NOT NULL CHECK(source_type IN
                  ('message','attachment','quote_line','inventory_snapshot',
                   'supplier_quote','material_price','pricing_rule','manual')),
    source_id     INTEGER NOT NULL,
    locator       TEXT,
    captured_at   TEXT NOT NULL,
    note          TEXT
);
CREATE INDEX idx_evidence_source ON evidence_link(source_type, source_id);

-- 3.5 库存、供应商报价与材料价格（快照）
CREATE TABLE inventory_snapshot (
    id             INTEGER PRIMARY KEY,
    product_id     INTEGER NOT NULL REFERENCES product(id),
    warehouse      TEXT NOT NULL,
    qty_text       TEXT NOT NULL,
    qty_scaled     INTEGER NOT NULL,
    qty_scale      INTEGER NOT NULL,
    unit_code      TEXT NOT NULL,
    source         TEXT NOT NULL,
    captured_at    TEXT NOT NULL,
    status         TEXT NOT NULL DEFAULT 'valid' CHECK(status IN ('valid','void')),
    source_tag     TEXT NOT NULL DEFAULT 'open',
    approval_id    TEXT,
    UNIQUE(source, captured_at, product_id, warehouse)
);

CREATE TABLE supplier (
    id            INTEGER PRIMARY KEY,
    name          TEXT NOT NULL,
    region        TEXT,
    contact_name  TEXT,
    status        TEXT NOT NULL DEFAULT 'active',
    source_system TEXT,
    source_id     TEXT,
    UNIQUE(source_system, source_id)
);

CREATE TABLE supplier_quote (
    id              INTEGER PRIMARY KEY,
    supplier_id     INTEGER NOT NULL REFERENCES supplier(id),
    product_id      INTEGER REFERENCES product(id),
    material        TEXT,
    grade           TEXT,
    price_minor     INTEGER NOT NULL,
    currency        TEXT NOT NULL DEFAULT 'CNY',
    unit_code       TEXT NOT NULL,
    tax_included    INTEGER NOT NULL DEFAULT 0,
    freight_included INTEGER NOT NULL DEFAULT 0,
    freight_basis   TEXT,
    source          TEXT NOT NULL,
    observed_at     TEXT NOT NULL,
    valid_until     TEXT,
    status          TEXT NOT NULL DEFAULT 'valid' CHECK(status IN ('valid','void','expired')),
    source_tag      TEXT NOT NULL DEFAULT 'open',
    approval_id     TEXT,
    UNIQUE(source, observed_at, supplier_id, product_id, material, grade)
);

CREATE TABLE material_price (
    id           INTEGER PRIMARY KEY,
    material     TEXT NOT NULL,
    grade        TEXT,
    price_minor  INTEGER NOT NULL,
    currency     TEXT NOT NULL DEFAULT 'CNY',
    unit_code    TEXT NOT NULL,
    source       TEXT NOT NULL,
    tax_basis    TEXT NOT NULL DEFAULT 'unknown' CHECK(tax_basis IN ('included','excluded','unknown')),
    freight_included INTEGER NOT NULL DEFAULT 0,
    observed_at  TEXT NOT NULL,
    valid_until  TEXT,
    status       TEXT NOT NULL DEFAULT 'valid' CHECK(status IN ('valid','void','expired')),
    source_tag   TEXT NOT NULL DEFAULT 'open',
    approval_id  TEXT,
    UNIQUE(source, observed_at, material, grade)
);

-- 3.6 规则、草稿与审核
CREATE TABLE pricing_rule (
    id            INTEGER PRIMARY KEY,
    code          TEXT NOT NULL,
    version       INTEGER NOT NULL,
    family_id     INTEGER REFERENCES product_family(id),
    material_scope TEXT,
    conditions_json TEXT NOT NULL,
    formula_json  TEXT NOT NULL,
    valid_from    TEXT,
    valid_to      TEXT,
    approved_by   INTEGER REFERENCES app_user(id),
    status        TEXT NOT NULL DEFAULT 'active' CHECK(status IN ('active','retired')),
    created_at    TEXT NOT NULL,
    UNIQUE(code, version)
);

CREATE TABLE draft (
    id            INTEGER PRIMARY KEY,
    inquiry_id    INTEGER NOT NULL REFERENCES inquiry(id),
    version       INTEGER NOT NULL,
    customer_id   INTEGER REFERENCES customer(id),
    total_minor   INTEGER NOT NULL,
    currency      TEXT NOT NULL DEFAULT 'CNY',
    status        TEXT NOT NULL CHECK(status IN ('editable','submitted','approved','rejected','exported')),
    created_by    INTEGER REFERENCES app_user(id),
    created_at    TEXT NOT NULL,
    reviewed_by   INTEGER REFERENCES app_user(id),
    reviewed_at   TEXT,
    review_comment TEXT,
    UNIQUE(inquiry_id, version)
);

CREATE TABLE draft_line (
    id            INTEGER PRIMARY KEY,
    draft_id      INTEGER NOT NULL REFERENCES draft(id),
    quote_line_id INTEGER REFERENCES quote_line(id),
    product_id    INTEGER REFERENCES product(id),
    line_no       INTEGER NOT NULL,
    qty_text      TEXT NOT NULL,
    qty_scaled    INTEGER NOT NULL,
    qty_scale     INTEGER NOT NULL,
    unit_price_minor INTEGER NOT NULL,
    amount_minor  INTEGER NOT NULL,
    rule_code     TEXT NOT NULL,
    rule_version  INTEGER NOT NULL,
    cost_calc_id  INTEGER REFERENCES cost_calculation(id),
    UNIQUE(draft_id, line_no)
);

CREATE TABLE override_record (
    id            INTEGER PRIMARY KEY,
    draft_line_id INTEGER NOT NULL REFERENCES draft_line(id),
    field         TEXT NOT NULL,
    original_text TEXT NOT NULL,
    corrected_text TEXT NOT NULL,
    reason_code   TEXT NOT NULL CHECK(reason_code IN
                  ('candidate_wrong','param_wrong','unit_wrong','rule_unfit','price_changed','other')),
    comment       TEXT,
    operator_id   INTEGER REFERENCES app_user(id),
    created_at    TEXT NOT NULL
);

-- 3.7 任务运行、反馈、导入与审计
CREATE TABLE task_run (
    id             INTEGER PRIMARY KEY,
    inquiry_id     INTEGER REFERENCES inquiry(id),
    trace_id       TEXT NOT NULL UNIQUE,
    kind           TEXT NOT NULL CHECK(kind IN ('analyze','import','export','ocr')),
    state          TEXT NOT NULL CHECK(state IN ('queued','running','succeeded','failed','canceled')),
    query_plan_json TEXT,
    candidate_json TEXT,
    model_provider TEXT,
    model_name     TEXT,
    model_version  TEXT,
    options_hash   TEXT,
    attempts       INTEGER NOT NULL DEFAULT 0,
    next_retry_at  TEXT,
    worker_id      TEXT,
    heartbeat_at   TEXT,
    error_code     TEXT,
    error_message  TEXT,
    elapsed_ms     INTEGER,
    created_at     TEXT NOT NULL,
    finished_at    TEXT
);

CREATE TABLE feedback (
    id            INTEGER PRIMARY KEY,
    inquiry_id    INTEGER NOT NULL REFERENCES inquiry(id),
    task_run_id   INTEGER REFERENCES task_run(id),
    feedback_type TEXT NOT NULL CHECK(feedback_type IN
                  ('candidate_correct','candidate_wrong','alias_wrong','ocr_wrong',
                   'rule_unfit','missing_field','other')),
    suggested_value TEXT,
    corrected_value TEXT,
    reason_code   TEXT NOT NULL,
    comment       TEXT,
    user_id       INTEGER REFERENCES app_user(id),
    created_at    TEXT NOT NULL
);

CREATE TABLE import_batch (
    id            INTEGER PRIMARY KEY,
    batch_no      TEXT NOT NULL UNIQUE,
    file_name     TEXT NOT NULL,
    file_sha256   TEXT NOT NULL,
    entity_type   TEXT NOT NULL CHECK(entity_type IN
                  ('product','quote','inventory','supplier_quote','material_price','alias','message')),
    field_map_json TEXT NOT NULL,
    operator_id   INTEGER REFERENCES app_user(id),
    source_tag    TEXT NOT NULL CHECK(source_tag IN ('open','synthetic','enterprise_authorized')),
    approval_id   TEXT,
    status        TEXT NOT NULL CHECK(status IN ('staged','validated','committed','rolled_back')),
    started_at    TEXT NOT NULL,
    finished_at   TEXT
);

CREATE TABLE import_row (
    id           INTEGER PRIMARY KEY,
    batch_id     INTEGER NOT NULL REFERENCES import_batch(id),
    row_no       INTEGER NOT NULL,
    raw_json     TEXT NOT NULL,
    mapped_json  TEXT,
    status       TEXT NOT NULL CHECK(status IN ('ok','warning','error','skipped')),
    error_code   TEXT,
    error_message TEXT,
    formal_id    INTEGER,
    UNIQUE(batch_id, row_no)
);

CREATE TABLE audit_log (
    id          INTEGER PRIMARY KEY,
    user_id     INTEGER REFERENCES app_user(id),
    action      TEXT NOT NULL,
    object_type TEXT NOT NULL,
    object_id   INTEGER,
    before_json TEXT,
    after_json  TEXT,
    result      TEXT NOT NULL CHECK(result IN ('success','failure','denied')),
    trace_id    TEXT,
    created_at  TEXT NOT NULL
);

-- 3.8 全文索引
CREATE VIRTUAL TABLE search_document USING fts5(
    source_type UNINDEXED,
    source_id   UNINDEXED,
    title,
    model_no,
    aliases,
    body,
    normalized_numbers,
    tokenize = 'unicode61'
);

-- 3.9 索引、触发器与约束
CREATE INDEX idx_product_code        ON product(erp_code);
CREATE INDEX idx_product_model       ON product(model_no);
CREATE INDEX idx_product_family      ON product(family_id, status);
CREATE INDEX idx_alias_alias         ON product_alias(alias);
CREATE INDEX idx_attr_product        ON product_attribute(product_id, attribute_code);
CREATE INDEX idx_quote_customer_date ON quote(customer_id, quote_date);
CREATE INDEX idx_quote_line_quote    ON quote_line(quote_id);
CREATE INDEX idx_quote_line_product  ON quote_line(product_id);
CREATE INDEX idx_inquiry_customer    ON inquiry(customer_id, status);
CREATE INDEX idx_inqline_inquiry     ON inquiry_line(inquiry_id);
CREATE INDEX idx_msg_inquiry_time    ON message(inquiry_id, sent_at);
CREATE INDEX idx_att_inquiry_hash    ON attachment(inquiry_id, sha256);
CREATE INDEX idx_inv_product_time    ON inventory_snapshot(product_id, captured_at);
CREATE INDEX idx_sq_product_time     ON supplier_quote(product_id, observed_at);
CREATE INDEX idx_sq_material_time    ON supplier_quote(material, observed_at);
CREATE INDEX idx_mp_material_time    ON material_price(material, observed_at);
CREATE INDEX idx_calc_draft          ON cost_calculation(draft_id, version);
CREATE INDEX idx_draft_inquiry       ON draft(inquiry_id, version);
CREATE INDEX idx_run_inquiry         ON task_run(inquiry_id, created_at);
CREATE INDEX idx_audit_time          ON audit_log(created_at);

CREATE TRIGGER trg_rule_version_immutable BEFORE UPDATE ON pricing_rule
WHEN EXISTS (SELECT 1 FROM cost_calculation c
             WHERE c.rule_code = OLD.code AND c.rule_version = OLD.version)
BEGIN
    SELECT RAISE(ABORT, 'RULE_VERSION_IN_USE');
END;

CREATE TRIGGER trg_customer_alias_unique BEFORE INSERT ON customer_alias
WHEN NEW.reviewed = 1 AND EXISTS (
    SELECT 1 FROM customer_alias a JOIN customer c ON c.id = a.customer_id
    WHERE a.alias = NEW.alias AND a.reviewed = 1 AND c.status = 'active'
      AND a.customer_id <> NEW.customer_id)
BEGIN
    SELECT RAISE(ABORT, 'ALIAS_CONFLICT');
END;
