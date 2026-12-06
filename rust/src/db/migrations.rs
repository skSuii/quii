//! 版本化迁移：SQL 文件内嵌进 crate，按版本顺序在单事务中执行并记录 SHA-256 校验和。
//!
//! 安全流程（详细设计02 §7 / 01 §6.1）：迁移前在线备份 → 单事务应用全部未应用脚本 →
//! `integrity_check` → 外键检查 → 数据完整性检查 → 核心查询回归 → 写迁移记录。
//! 任一步失败整体回滚，已完成的备份保留。

use crate::db::backup;
use crate::db::connection::Database;
use crate::db::integrity;
use crate::error::{AppError, ErrorCode};
use crate::util::hashing::sha256_hex;
use crate::util::time::now_iso8601;
use rusqlite::{params, Connection};
use std::path::{Path, PathBuf};

const INIT_SQL: &str = include_str!("../../migrations/001_init.sql");

const MIGRATIONS: &[(i64, &str, &str)] = &[(1, "001_init", INIT_SQL)];

/// 迁移后必须仍可执行的核心查询（表名, SQL）。
const CORE_QUERIES: &[(&str, &str)] = &[
    ("app_user", "SELECT COUNT(*) FROM app_user"),
    ("customer", "SELECT COUNT(*) FROM customer"),
    ("product", "SELECT COUNT(*) FROM product"),
    ("inquiry", "SELECT COUNT(*) FROM inquiry"),
    ("quote", "SELECT COUNT(*) FROM quote"),
    ("draft", "SELECT COUNT(*) FROM draft"),
    ("task_run", "SELECT COUNT(*) FROM task_run"),
    ("audit_log", "SELECT COUNT(*) FROM audit_log"),
    ("search_document", "SELECT COUNT(*) FROM search_document"),
];

#[derive(Debug, Clone)]
pub struct AppliedMigration {
    pub version: i64,
    pub name: String,
    pub applied_at: String,
    pub checksum: String,
}

#[derive(Debug, Clone)]
pub struct MigrationReport {
    pub applied: Vec<AppliedMigration>,
    /// 迁移前在线备份；内存库或无需迁移时为 `None`。
    pub backup_path: Option<PathBuf>,
    /// 本次迁移后的完整性报告；无需迁移时为 `None`。
    pub integrity: Option<integrity::IntegrityReport>,
}

/// 幂等迁移：已应用版本校验校验和一致；新增版本按顺序补跑。
pub fn migrate(database: &Database, backup_dir: Option<&Path>) -> Result<MigrationReport, AppError> {
    database.with_write(|connection| migrate_connection(connection, backup_dir))
}

fn migrate_connection(
    connection: &mut Connection,
    backup_dir: Option<&Path>,
) -> Result<MigrationReport, AppError> {
    connection.execute_batch(
        "CREATE TABLE IF NOT EXISTS schema_migrations (
             version     INTEGER PRIMARY KEY,
             name        TEXT NOT NULL,
             applied_at  TEXT NOT NULL,
             checksum    TEXT NOT NULL
         );",
    )?;

    let latest_known = MIGRATIONS.last().map(|(version, _, _)| *version).unwrap_or(0);
    let current: i64 = connection.query_row(
        "SELECT COALESCE(MAX(version), 0) FROM schema_migrations",
        [],
        |row| row.get(0),
    )?;
    if current > latest_known {
        return Err(AppError::new(
            ErrorCode::ConflictVersion,
            format!(
                "数据库结构版本 {current} 高于程序支持的 {latest_known}，拒绝打开（旧程序不得打开新库）"
            ),
        ));
    }
    verify_applied(connection, current)?;

    let pending: Vec<_> = MIGRATIONS
        .iter()
        .filter(|(version, _, _)| *version > current)
        .collect();
    if pending.is_empty() {
        return Ok(MigrationReport {
            applied: Vec::new(),
            backup_path: None,
            integrity: None,
        });
    }

    // 备份在迁移事务之外完成，失败则不进入迁移。
    let backup_path = match backup_dir {
        Some(dir) if database_has_file(connection) => {
            Some(backup::online_backup_connection(connection, dir)?)
        }
        _ => None,
    };

    let transaction = connection.transaction()?;
    let mut applied = Vec::new();
    for (version, name, sql) in pending {
        transaction.execute_batch(sql)?;
        let applied_at = now_iso8601();
        let checksum = sha256_hex(sql.as_bytes());
        transaction.execute(
            "INSERT INTO schema_migrations (version, name, applied_at, checksum)
             VALUES (?1, ?2, ?3, ?4)",
            params![version, name, applied_at, checksum],
        )?;
        applied.push(AppliedMigration {
            version: *version,
            name: name.to_string(),
            applied_at,
            checksum,
        });
    }

    let integrity = run_post_migration_checks(&transaction, backup_path.as_deref())?;
    transaction.commit()?;
    Ok(MigrationReport {
        applied,
        backup_path,
        integrity: Some(integrity),
    })
}

/// 已应用的版本必须连续（1..=current）且名称/校验和与程序内脚本一致。
fn verify_applied(connection: &Connection, current: i64) -> Result<(), AppError> {
    let mut statement =
        connection.prepare("SELECT version, name, checksum FROM schema_migrations ORDER BY version")?;
    let mut rows = statement.query([])?;
    let mut expected_version = 1;
    while let Some(row) = rows.next()? {
        let version: i64 = row.get(0)?;
        let name: String = row.get(1)?;
        let checksum: String = row.get(2)?;
        if version != expected_version {
            return Err(AppError::new(
                ErrorCode::ConflictVersion,
                format!("迁移版本不连续：期望 {expected_version}，实际 {version}，请人工处理"),
            ));
        }
        let Some((_, known_name, sql)) = MIGRATIONS.iter().find(|(v, _, _)| *v == version) else {
            return Err(AppError::new(
                ErrorCode::ConflictVersion,
                format!("数据库包含未知迁移版本 {version}，请人工处理"),
            ));
        };
        if name != *known_name || checksum != sha256_hex(sql.as_bytes()) {
            return Err(AppError::new(
                ErrorCode::ConflictVersion,
                format!("迁移 {name} 的校验和与已应用版本不一致，请人工处理"),
            ));
        }
        expected_version += 1;
    }
    if expected_version - 1 != current {
        return Err(AppError::new(
            ErrorCode::ConflictVersion,
            "schema_migrations 记录与最大版本不一致，请人工处理",
        ));
    }
    Ok(())
}

fn database_has_file(connection: &Connection) -> bool {
    connection
        .query_row("PRAGMA database_list", [], |row| {
            row.get::<_, String>(2)
        })
        .map(|path| !path.is_empty())
        .unwrap_or(true)
}

fn run_post_migration_checks(
    connection: &Connection,
    backup_path: Option<&Path>,
) -> Result<integrity::IntegrityReport, AppError> {
    let backup_hint = backup_path
        .map(|path| format!("迁移前备份: {}", path.display()))
        .unwrap_or_else(|| "无迁移前备份（内存库）".to_string());

    // 1) SQLite 结构完整性：必须只返回 ok。
    let mut statement = connection.prepare("PRAGMA integrity_check")?;
    let messages: Vec<String> = statement
        .query_map([], |row| row.get(0))?
        .collect::<Result<_, _>>()?;
    if messages != ["ok"] {
        return Err(AppError::internal("迁移后 integrity_check 未通过，已回滚").with_cause(format!(
            "{}；{}",
            messages.join("; "),
            backup_hint
        )));
    }

    // 2) 外键关联检查。
    let mut statement = connection.prepare("PRAGMA foreign_key_check")?;
    let mut rows = statement.query([])?;
    let mut orphan = 0;
    while rows.next()?.is_some() {
        orphan += 1;
    }
    if orphan > 0 {
        return Err(AppError::internal(format!(
            "迁移后外键检查发现 {orphan} 条孤儿记录，已回滚"
        ))
        .with_cause(backup_hint));
    }

    // 3) 核心查询回归：表结构可读且 FTS 可查询。
    for (table, sql) in CORE_QUERIES {
        connection
            .query_row(sql, [], |_| Ok(()))
            .map_err(|error| {
                AppError::internal(format!("迁移后核心查询失败: {table}"))
                    .with_cause(format!("{}；{}", error, backup_hint))
            })?;
    }

    // 4) 数据完整性清单（详细设计02 §13）。
    let report = integrity::check_connection(connection)?;
    if !report.passed() {
        return Err(AppError::internal("迁移后数据完整性检查未通过，已回滚")
            .with_cause(format!("{}；{}", report.summary(), backup_hint)));
    }
    Ok(report)
}

/// 当前库结构版本（`MAX(version)`，空库为 0）。
pub fn current_version(database: &Database) -> Result<i64, AppError> {
    database.with_read(|connection| {
        Ok(connection
            .query_row(
                "SELECT COALESCE(MAX(version), 0) FROM schema_migrations",
                [],
                |row| row.get(0),
            )
            .unwrap_or(0))
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::config::DatabaseConfig;
    use crate::db::connection::Database;
    use std::fs;
    use std::path::Path;
    use std::time::{SystemTime, UNIX_EPOCH};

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

    fn temp_dir(label: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = std::env::temp_dir().join(format!("quote_migrate_{label}_{nanos}"));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn rejects_database_with_newer_schema_version() {
        let database = memory_database();
        migrate(&database, None).unwrap();
        database
            .with_write(|connection| {
                connection.execute(
                    "INSERT INTO schema_migrations (version, name, applied_at, checksum)
                     VALUES (99, 'future', 'x', 'y')",
                    [],
                )?;
                Ok(())
            })
            .unwrap();
        let error = migrate(&database, None).unwrap_err();
        assert_eq!(error.code, ErrorCode::ConflictVersion);
    }

    #[test]
    fn migration_is_idempotent_and_creates_core_tables() {
        let database = memory_database();
        let first = migrate(&database, None).unwrap();
        assert_eq!(first.applied.len(), 1);
        assert_eq!(first.applied[0].version, 1);
        assert!(first.integrity.as_ref().unwrap().passed());
        assert!(first.backup_path.is_none());

        let second = migrate(&database, None).unwrap();
        assert!(second.applied.is_empty());
        assert!(second.integrity.is_none());
        assert_eq!(current_version(&database).unwrap(), 1);

        database
            .with_read(|connection| {
                let tables: i64 = connection.query_row(
                    "SELECT COUNT(*) FROM sqlite_master WHERE type = 'table'",
                    [],
                    |row| row.get(0),
                )?;
                assert!(tables >= 30);
                let fts: i64 = connection.query_row(
                    "SELECT COUNT(*) FROM sqlite_master WHERE name = 'search_document'",
                    [],
                    |row| row.get(0),
                )?;
                assert_eq!(fts, 1);
                Ok(())
            })
            .unwrap();
    }

    #[test]
    fn file_database_is_backed_up_before_migration() {
        let dir = temp_dir("backup");
        let database = Database::open(
            &DatabaseConfig {
                path: "data/app.db".to_string(),
                read_connections: 0,
                busy_timeout_ms: 5_000,
            },
            &dir,
        )
        .unwrap();
        let report = migrate(&database, Some(&dir.join("backup"))).unwrap();
        let backup = report.backup_path.expect("应生成迁移前备份");
        assert!(backup.is_file());
        let copy = rusqlite::Connection::open(&backup).unwrap();
        let tables: i64 = copy
            .query_row(
                "SELECT COUNT(*) FROM sqlite_master WHERE type = 'table'",
                [],
                |row| row.get(0),
            )
            .unwrap();
        assert_eq!(tables, 1, "备份应发生在建表迁移之前，只含 schema_migrations");

        let second = migrate(&database, Some(&dir.join("backup"))).unwrap();
        assert!(second.backup_path.is_none());
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn detects_checksum_tampering() {
        let database = memory_database();
        migrate(&database, None).unwrap();
        database
            .with_write(|connection| {
                connection.execute("UPDATE schema_migrations SET checksum = 'tampered'", [])?;
                Ok(())
            })
            .unwrap();
        let error = migrate(&database, None).unwrap_err();
        assert_eq!(error.code, ErrorCode::ConflictVersion);
    }

    #[test]
    fn detects_version_gap() {
        let database = memory_database();
        migrate(&database, None).unwrap();
        database
            .with_write(|connection| {
                connection.execute(
                    "INSERT INTO schema_migrations (version, name, applied_at, checksum)
                     VALUES (3, '003_gap', 'x', 'y')",
                    [],
                )?;
                Ok(())
            })
            .unwrap();
        // 最大版本 3 高于程序支持的 1，先被“旧程序不得打开新库”拦截。
        let error = migrate(&database, None).unwrap_err();
        assert_eq!(error.code, ErrorCode::ConflictVersion);
    }
}
