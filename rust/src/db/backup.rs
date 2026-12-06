//! 数据库在线备份：`VACUUM INTO` 生成一致性副本，命名 `backup_YYYYMMDD_NNN.db`。
//!
//! 用于迁移前保护（详细设计02 §7）与后续定时备份；内存库不产生文件备份。

use crate::db::connection::Database;
use crate::error::AppError;
use crate::util::time::now_iso8601;
use rusqlite::params;
use std::fs;
use std::path::{Path, PathBuf};

/// 在 `backup_dir` 下生成一份在线备份，返回备份文件路径。
pub fn online_backup(database: &Database, backup_dir: &Path) -> Result<PathBuf, AppError> {
    if database.path().is_none() {
        return Err(AppError::internal("内存数据库不支持在线备份"));
    }
    database.with_write(|connection| online_backup_connection(connection, backup_dir))
}

/// 在已持有的写连接上生成在线备份（迁移事务外调用，避免重复加锁）。
pub fn online_backup_connection(
    connection: &rusqlite::Connection,
    backup_dir: &Path,
) -> Result<PathBuf, AppError> {
    fs::create_dir_all(backup_dir)?;

    let stamp = now_iso8601();
    let date = stamp
        .get(0..10)
        .unwrap_or("0000-00-00")
        .replace('-', "");
    let mut sequence = next_sequence(backup_dir, &date)?;
    let mut target = backup_dir.join(backup_name(&date, sequence));
    while target.exists() {
        sequence += 1;
        target = backup_dir.join(backup_name(&date, sequence));
    }

    connection.execute("VACUUM INTO ?1", params![target.to_string_lossy().as_ref()])?;
    Ok(target)
}

fn backup_name(date: &str, sequence: u32) -> String {
    format!("backup_{date}_{sequence:03}.db")
}

/// 当日已有备份的最大序号 + 1。
fn next_sequence(dir: &Path, date: &str) -> Result<u32, AppError> {
    let prefix = format!("backup_{date}_");
    let mut max = 0;
    for entry in fs::read_dir(dir)? {
        let entry = entry?;
        let name = entry.file_name();
        let name = name.to_string_lossy();
        let Some(rest) = name.strip_prefix(&prefix) else {
            continue;
        };
        let Some(sequence) = rest.strip_suffix(".db").and_then(|s| s.parse::<u32>().ok()) else {
            continue;
        };
        max = max.max(sequence);
    }
    Ok(max + 1)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::config::DatabaseConfig;
    use crate::db::migrations;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn temp_dir(label: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = std::env::temp_dir().join(format!("quote_{label}_{nanos}"));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn memory_database_is_rejected() {
        let database = Database::open(
            &DatabaseConfig {
                path: ":memory:".to_string(),
                read_connections: 0,
                busy_timeout_ms: 5_000,
            },
            Path::new("."),
        )
        .unwrap();
        let error = online_backup(&database, Path::new("backup")).unwrap_err();
        assert_eq!(error.code, crate::error::ErrorCode::InternalError);
    }

    #[test]
    fn file_database_backup_is_readable_and_sequenced() {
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
        migrations::migrate(&database, None).unwrap();

        let backup_dir = dir.join("backup");
        let first = online_backup(&database, &backup_dir).unwrap();
        let second = online_backup(&database, &backup_dir).unwrap();
        assert!(first.is_file());
        assert!(second.is_file());
        assert_ne!(first, second);

        let copy = rusqlite::Connection::open(&first).unwrap();
        let tables: i64 = copy
            .query_row(
                "SELECT COUNT(*) FROM sqlite_master WHERE type = 'table'",
                [],
                |row| row.get(0),
            )
            .unwrap();
        assert!(tables >= 30);
        let _ = fs::remove_dir_all(&dir);
    }
}
