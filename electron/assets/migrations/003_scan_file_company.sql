-- 003：文件索引的公司与文档日期，用于「按月 → 按公司」分组展示。

ALTER TABLE scan_file ADD COLUMN company TEXT;
ALTER TABLE scan_file ADD COLUMN document_date TEXT;

CREATE INDEX idx_scan_file_company ON scan_file(company);
CREATE INDEX idx_scan_file_document_date ON scan_file(document_date);
