//! 数据完整性检查（对应详细设计02 §13 清单）。
//!
//! 检查结果作为质量报告返回；`Blocking` 项不通过时调用方应拒绝提交迁移/导入。
//! FTS 同步检查等依赖尚未接入的能力以 `Warning` 标记，不阻断启动。

use crate::db::connection::Database;
use crate::error::AppError;
use rusqlite::Connection;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Severity {
    /// 不通过即视为数据不可用（迁移/导入必须回滚）。
    Blocking,
    /// 记录到质量报告，但不阻断启动。
    Warning,
}

#[derive(Debug, Clone)]
pub struct IntegrityCheck {
    pub name: &'static str,
    pub description: &'static str,
    pub severity: Severity,
    pub violations: i64,
}

impl IntegrityCheck {
    pub fn passed(&self) -> bool {
        self.violations == 0
    }
}

#[derive(Debug, Clone, Default)]
pub struct IntegrityReport {
    pub checks: Vec<IntegrityCheck>,
}

impl IntegrityReport {
    /// 所有 `Blocking` 检查通过即为通过。
    pub fn passed(&self) -> bool {
        self.failed_blocking().is_empty()
    }

    pub fn failed_blocking(&self) -> Vec<&IntegrityCheck> {
        self.checks
            .iter()
            .filter(|check| check.severity == Severity::Blocking && !check.passed())
            .collect()
    }

    pub fn warnings(&self) -> Vec<&IntegrityCheck> {
        self.checks
            .iter()
            .filter(|check| check.severity == Severity::Warning && !check.passed())
            .collect()
    }

    /// 一行摘要，写启动日志用。
    pub fn summary(&self) -> String {
        let blocking = self.failed_blocking();
        let warnings = self.warnings();
        if blocking.is_empty() && warnings.is_empty() {
            return format!("{} 项检查全部通过", self.checks.len());
        }
        let mut parts = Vec::new();
        if !blocking.is_empty() {
            parts.push(format!(
                "阻断项: {}",
                blocking
                    .iter()
                    .map(|check| format!("{}({})", check.name, check.violations))
                    .collect::<Vec<_>>()
                    .join(", ")
            ));
        }
        if !warnings.is_empty() {
            parts.push(format!(
                "告警项: {}",
                warnings
                    .iter()
                    .map(|check| format!("{}({})", check.name, check.violations))
                    .collect::<Vec<_>>()
                    .join(", ")
            ));
        }
        parts.join("；")
    }
}

/// 在只读快照上执行全部检查。
pub fn run(database: &Database) -> Result<IntegrityReport, AppError> {
    database.with_read(check_connection)
}

/// 在给定连接（含迁移事务）上执行全部检查。
pub fn check_connection(connection: &Connection) -> Result<IntegrityReport, AppError> {
    let checks = vec![
        IntegrityCheck {
            name: "foreign_keys",
            description: "外键孤儿（PRAGMA foreign_key_check）",
            severity: Severity::Blocking,
            violations: foreign_key_violations(connection)?,
        },
        IntegrityCheck {
            name: "customer_alias_conflict",
            description: "同别名且已审核的活跃客户冲突",
            severity: Severity::Blocking,
            violations: scalar(
                connection,
                "SELECT COUNT(*) FROM customer_alias a
                 JOIN customer c ON c.id = a.customer_id
                 WHERE a.reviewed = 1 AND c.status = 'active'
                   AND EXISTS (
                       SELECT 1 FROM customer_alias b
                       JOIN customer d ON d.id = b.customer_id
                       WHERE b.alias = a.alias AND b.reviewed = 1
                         AND d.status = 'active' AND b.customer_id <> a.customer_id)",
            )?,
        },
        IntegrityCheck {
            name: "quote_line_amount",
            description: "报价行金额 = 数量 × 单价（允许 1 分舍入差）",
            severity: Severity::Blocking,
            violations: quote_line_amount_mismatches(connection)?,
        },
        IntegrityCheck {
            name: "quantity_scale",
            description: "数量标度不得为负",
            severity: Severity::Blocking,
            violations: scalar(
                connection,
                "SELECT COUNT(*) FROM (
                     SELECT 1 FROM inquiry_line WHERE qty_scale < 0
                     UNION ALL SELECT 1 FROM requirement_field WHERE value_scale < 0
                     UNION ALL SELECT 1 FROM quote_line WHERE qty_scale < 0
                     UNION ALL SELECT 1 FROM inventory_snapshot WHERE qty_scale < 0
                     UNION ALL SELECT 1 FROM cost_calculation WHERE qty_scale < 0
                     UNION ALL SELECT 1 FROM draft_line WHERE qty_scale < 0
                 )",
            )?,
        },
        IntegrityCheck {
            name: "snapshot_duplicates",
            description: "快照表按唯一键重复",
            severity: Severity::Blocking,
            violations: scalar(
                connection,
                "SELECT COUNT(*) FROM (
                     SELECT 1 FROM inventory_snapshot
                     GROUP BY source, captured_at, product_id, warehouse HAVING COUNT(*) > 1
                     UNION ALL
                     SELECT 1 FROM supplier_quote
                     GROUP BY source, observed_at, supplier_id, product_id, material, grade
                     HAVING COUNT(*) > 1
                     UNION ALL
                     SELECT 1 FROM material_price
                     GROUP BY source, observed_at, material, grade HAVING COUNT(*) > 1
                 )",
            )?,
        },
        IntegrityCheck {
            name: "evidence_dangling",
            description: "证据关联指向的源记录不存在",
            severity: Severity::Blocking,
            violations: evidence_dangling(connection)?,
        },
        IntegrityCheck {
            name: "source_tag_approval",
            description: "企业授权数据必须登记 approval_id",
            severity: Severity::Blocking,
            violations: scalar(connection, SOURCE_TAG_APPROVAL_SQL)?,
        },
        IntegrityCheck {
            name: "draft_version",
            description: "同一询价的草稿版本重复",
            severity: Severity::Blocking,
            violations: scalar(
                connection,
                "SELECT COUNT(*) FROM (
                     SELECT 1 FROM draft GROUP BY inquiry_id, version HAVING COUNT(*) > 1
                 )",
            )?,
        },
        IntegrityCheck {
            name: "fts_index",
            description: "FTS5 检索表存在且可查询",
            severity: Severity::Blocking,
            violations: match connection.query_row(
                "SELECT COUNT(*) FROM search_document",
                [],
                |row| row.get::<_, i64>(0),
            ) {
                Ok(_) => 0,
                Err(_) => 1,
            },
        },
    ];
    Ok(IntegrityReport { checks })
}

const SOURCE_TAG_APPROVAL_SQL: &str = "
    SELECT COUNT(*) FROM (
        SELECT 1 FROM customer WHERE source_tag = 'enterprise_authorized' AND approval_id IS NULL
        UNION ALL
        SELECT 1 FROM product WHERE source_tag = 'enterprise_authorized' AND approval_id IS NULL
        UNION ALL
        SELECT 1 FROM inquiry WHERE source_tag = 'enterprise_authorized' AND approval_id IS NULL
        UNION ALL
        SELECT 1 FROM quote WHERE source_tag = 'enterprise_authorized' AND approval_id IS NULL
        UNION ALL
        SELECT 1 FROM inventory_snapshot WHERE source_tag = 'enterprise_authorized' AND approval_id IS NULL
        UNION ALL
        SELECT 1 FROM supplier_quote WHERE source_tag = 'enterprise_authorized' AND approval_id IS NULL
        UNION ALL
        SELECT 1 FROM material_price WHERE source_tag = 'enterprise_authorized' AND approval_id IS NULL
        UNION ALL
        SELECT 1 FROM import_batch WHERE source_tag = 'enterprise_authorized' AND approval_id IS NULL
    )";

fn scalar(connection: &Connection, sql: &str) -> Result<i64, AppError> {
    Ok(connection.query_row(sql, [], |row| row.get(0))?)
}

fn foreign_key_violations(connection: &Connection) -> Result<i64, AppError> {
    let mut statement = connection.prepare("PRAGMA foreign_key_check")?;
    let mut rows = statement.query([])?;
    let mut count = 0;
    while rows.next()?.is_some() {
        count += 1;
    }
    Ok(count)
}

fn quote_line_amount_mismatches(connection: &Connection) -> Result<i64, AppError> {
    let mut statement = connection.prepare(
        "SELECT qty_scaled, qty_scale, unit_price_minor, amount_minor
         FROM quote_line
         WHERE unit_price_minor IS NOT NULL AND amount_minor IS NOT NULL
           AND qty_scale BETWEEN 0 AND 9",
    )?;
    let mut rows = statement.query([])?;
    let mut mismatches = 0;
    while let Some(row) = rows.next()? {
        let qty_scaled: i64 = row.get(0)?;
        let qty_scale: i64 = row.get(1)?;
        let unit_price: i64 = row.get(2)?;
        let amount: i64 = row.get(3)?;
        let factor = 10i128.pow(qty_scale as u32);
        let exact = i128::from(qty_scaled) * i128::from(unit_price);
        let expected = if exact >= 0 {
            (exact + factor / 2) / factor
        } else {
            (exact - factor / 2) / factor
        };
        if (i128::from(amount) - expected).abs() > 1 {
            mismatches += 1;
        }
    }
    Ok(mismatches)
}

fn evidence_dangling(connection: &Connection) -> Result<i64, AppError> {
    Ok(connection.query_row(
        "SELECT COUNT(*) FROM evidence_link e
         WHERE (e.source_type = 'message'
                AND NOT EXISTS (SELECT 1 FROM message s WHERE s.id = e.source_id))
            OR (e.source_type = 'attachment'
                AND NOT EXISTS (SELECT 1 FROM attachment s WHERE s.id = e.source_id))
            OR (e.source_type = 'quote_line'
                AND NOT EXISTS (SELECT 1 FROM quote_line s WHERE s.id = e.source_id))
            OR (e.source_type = 'inventory_snapshot'
                AND NOT EXISTS (SELECT 1 FROM inventory_snapshot s WHERE s.id = e.source_id))
            OR (e.source_type = 'supplier_quote'
                AND NOT EXISTS (SELECT 1 FROM supplier_quote s WHERE s.id = e.source_id))
            OR (e.source_type = 'material_price'
                AND NOT EXISTS (SELECT 1 FROM material_price s WHERE s.id = e.source_id))
            OR (e.source_type = 'pricing_rule'
                AND NOT EXISTS (SELECT 1 FROM pricing_rule s WHERE s.id = e.source_id))",
        [],
        |row| row.get(0),
    )?)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::config::DatabaseConfig;
    use crate::db::migrations;
    use crate::util::time::now_iso8601;
    use std::path::Path;

    fn memory_database() -> Database {
        Database::open(
            &DatabaseConfig {
                path: ":memory:".to_string(),
                read_connections: 0,
                busy_timeout_ms: 5_000,
            },
            Path::new("."),
        )
        .unwrap()
    }

    fn check(report: &IntegrityReport, name: &str) -> IntegrityCheck {
        report
            .checks
            .iter()
            .find(|check| check.name == name)
            .cloned()
            .unwrap_or_else(|| panic!("缺少检查项 {name}"))
    }

    #[test]
    fn fresh_database_passes_all_checks() {
        let database = memory_database();
        migrations::migrate(&database, None).unwrap();
        let report = run(&database).unwrap();
        assert!(report.passed(), "{}", report.summary());
    }

    #[test]
    fn enterprise_data_without_approval_is_blocking() {
        let database = memory_database();
        migrations::migrate(&database, None).unwrap();
        let now = now_iso8601();
        database
            .with_write(|connection| {
                connection.execute(
                    "INSERT INTO customer (name, source_tag, created_at, updated_at)
                     VALUES ('企业客户', 'enterprise_authorized', ?1, ?1)",
                    rusqlite::params![now],
                )?;
                Ok(())
            })
            .unwrap();
        let report = run(&database).unwrap();
        assert!(!report.passed());
        assert_eq!(check(&report, "source_tag_approval").violations, 1);
    }

    #[test]
    fn unreviewed_alias_conflict_is_detected() {
        let database = memory_database();
        migrations::migrate(&database, None).unwrap();
        let now = now_iso8601();
        database
            .with_write(|connection| {
                connection.execute(
                    "INSERT INTO customer (id, name, created_at, updated_at) VALUES (1, 'A', ?1, ?1),
                            (2, 'B', ?1, ?1)",
                    rusqlite::params![now],
                )?;
                // 触发器只拦截 reviewed=1 的插入；先插 0 再改成 1，模拟历史脏数据。
                connection.execute(
                    "INSERT INTO customer_alias (customer_id, alias, reviewed) VALUES (1, '同名', 0), (2, '同名', 0)",
                    [],
                )?;
                connection.execute("UPDATE customer_alias SET reviewed = 1", [])?;
                Ok(())
            })
            .unwrap();
        let report = run(&database).unwrap();
        assert!(!report.passed());
        assert!(check(&report, "customer_alias_conflict").violations > 0);
    }

    #[test]
    fn quote_line_amount_mismatch_is_detected() {
        let database = memory_database();
        migrations::migrate(&database, None).unwrap();
        let now = now_iso8601();
        database
            .with_write(|connection| {
                connection.execute(
                    "INSERT INTO quote (quote_no, quote_date, status, created_at)
                     VALUES ('Q1', ?1, 'historical', ?1)",
                    rusqlite::params![now],
                )?;
                let quote_id = connection.last_insert_rowid();
                connection.execute(
                    "INSERT INTO quote_line
                     (quote_id, line_no, qty_text, qty_scaled, qty_scale, qty_unit_code,
                      unit_price_minor, amount_minor)
                     VALUES (?1, 1, '2', 2, 0, '件', 100, 999)",
                    rusqlite::params![quote_id],
                )?;
                Ok(())
            })
            .unwrap();
        let report = run(&database).unwrap();
        assert!(!report.passed());
        assert_eq!(check(&report, "quote_line_amount").violations, 1);
    }
}
