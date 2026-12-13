-- 002：本机文件索引。
-- 后台扫描只登记元数据，正文按批读取并截断，避免占用过多内存与磁盘。

CREATE TABLE scan_file (
    id             INTEGER PRIMARY KEY,
    path           TEXT NOT NULL UNIQUE,
    file_name      TEXT NOT NULL,
    extension      TEXT,
    size_bytes     INTEGER NOT NULL,
    modified_at    TEXT NOT NULL,
    category       TEXT NOT NULL DEFAULT 'unknown'
                   CHECK(category IN ('quote','inquiry','product','price','document','unknown')),
    status         TEXT NOT NULL DEFAULT 'pending'
                   CHECK(status IN ('pending','indexed','skipped','unsupported','error')),
    message        TEXT,
    text_excerpt   TEXT,
    content_sha256 TEXT,
    discovered_at  TEXT NOT NULL,
    processed_at   TEXT
);

CREATE INDEX idx_scan_file_status   ON scan_file(status, id);
CREATE INDEX idx_scan_file_category ON scan_file(category);
