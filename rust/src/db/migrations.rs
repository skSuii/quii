//! 版本化迁移：SQL 文件内嵌进 crate，按版本顺序在单事务中执行并记录 SHA-256 校验和。

use crate::db::connection::Database;
use crate::error::{AppError, ErrorCode};
use crate::util::hashing::sha256_hex;
use crate::util::time::now_iso8601;
use rusqlite::{params, OptionalExtension};

const INIT_SQL: &str = include_str!("../../migrations/001_init.sql");

const MIGRATIONS: &[(i64, &str, &str)] = &[(1, "001_init", INIT_SQL)];

#[derive(Debug, Clone)]
pub struct AppliedMigration {
    pub version: i64,
    pub name: String,
    pub applied_at: String,
    pub checksum: String,
}

/// 幂等迁移：已应用版本校验校验和一致；新增版本按顺序补跑。
pub fn migrate(database: &Database) -> Result<Vec<AppliedMigration>, AppError> {
    database.with_write(|connection| {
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

        let mut applied = Vec::new();
        for &(version, name, sql) in MIGRATIONS {
            let existing: Option<(String, String)> = connection
                .query_row(
                    "SELECT name, checksum FROM schema_migrations WHERE version = ?1",
                    params![version],
                    |row| Ok((row.get(0)?, row.get(1)?)),
                )
                .optional()?;

            let checksum = sha256_hex(sql.as_bytes());
            if let Some((existing_name, existing_checksum)) = existing {
                if existing_name != name || existing_checksum != checksum {
                    return Err(AppError::new(
                        ErrorCode::ConflictVersion,
                        format!("迁移 {name} 的校验和与已应用版本不一致，请人工处理"),
                    ));
                }
                continue;
            }

            let transaction = connection.transaction()?;
            transaction.execute_batch(sql)?;
            let applied_at = now_iso8601();
            transaction.execute(
                "INSERT INTO schema_migrations (version, name, applied_at, checksum)
                 VALUES (?1, ?2, ?3, ?4)",
                params![version, name, applied_at, checksum],
            )?;
            transaction.commit()?;
            applied.push(AppliedMigration {
                version,
                name: name.to_string(),
                applied_at,
                checksum,
            });
        }
        Ok(applied)
    })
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

    #[test]
    fn rejects_database_with_newer_schema_version() {
        let database = memory_database();
        migrate(&database).unwrap();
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
        let error = migrate(&database).unwrap_err();
        assert_eq!(error.code, ErrorCode::ConflictVersion);
    }

    #[test]
    fn migration_is_idempotent_and_creates_core_tables() {
        let database = memory_database();
        let first = migrate(&database).unwrap();
        assert_eq!(first.len(), 1);
        assert_eq!(first[0].version, 1);
        assert!(migrate(&database).unwrap().is_empty());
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
}
