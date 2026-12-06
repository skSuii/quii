//! SQLite 连接管理：单写连接 + 有界读连接，WAL 读快照。

use crate::config::DatabaseConfig;
use crate::error::AppError;
use rusqlite::Connection;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Mutex;

pub struct Database {
    write: Mutex<Connection>,
    read: Vec<Mutex<Connection>>,
    read_index: AtomicUsize,
    /// 库文件路径；内存库为 `None`。
    path: Option<PathBuf>,
}

impl Database {
    /// 打开数据库并应用统一 PRAGMA。显式 `:memory:` 时读连接复用写连接。
    pub fn open(config: &DatabaseConfig, base_dir: &Path) -> Result<Self, AppError> {
        let raw = Path::new(&config.path);
        let in_memory = config.path == ":memory:";
        let path = if in_memory || raw.is_absolute() {
            raw.to_path_buf()
        } else {
            base_dir.join(raw)
        };
        if let Some(parent) = path.parent() {
            if !parent.as_os_str().is_empty() {
                fs::create_dir_all(parent)?;
            }
        }

        let write = open_connection(&path, false, config.busy_timeout_ms)?;
        let read_count = if in_memory { 0 } else { config.read_connections };
        let mut read = Vec::with_capacity(read_count);
        for _ in 0..read_count {
            read.push(Mutex::new(open_connection(
                &path,
                true,
                config.busy_timeout_ms,
            )?));
        }

        Ok(Self {
            write: Mutex::new(write),
            read,
            read_index: AtomicUsize::new(0),
            path: if in_memory { None } else { Some(path) },
        })
    }

    /// 库文件路径；内存库返回 `None`（在线备份等文件操作据此跳过）。
    pub fn path(&self) -> Option<&Path> {
        self.path.as_deref()
    }

    /// 写事务入口：所有写操作走同一个连接，避免锁竞争。
    pub fn with_write<T>(
        &self,
        operation: impl FnOnce(&mut Connection) -> Result<T, AppError>,
    ) -> Result<T, AppError> {
        let mut guard = self
            .write
            .lock()
            .map_err(|_| AppError::internal("数据库连接锁不可用"))?;
        operation(&mut guard)
    }

    /// 读快照入口：在读连接间轮询复用，无读连接时使用写连接。
    pub fn with_read<T>(
        &self,
        operation: impl FnOnce(&Connection) -> Result<T, AppError>,
    ) -> Result<T, AppError> {
        let index = self.read_index.fetch_add(1, Ordering::Relaxed);
        let connection = if self.read.is_empty() {
            &self.write
        } else {
            &self.read[index % self.read.len()]
        };
        let guard = connection
            .lock()
            .map_err(|_| AppError::internal("数据库连接锁不可用"))?;
        operation(&guard)
    }
}

fn open_connection(path: &Path, read_only: bool, busy_timeout_ms: u64) -> Result<Connection, AppError> {
    let connection = Connection::open(path)?;
    connection.execute_batch(&format!(
        "PRAGMA busy_timeout = {busy_timeout_ms};
         PRAGMA foreign_keys = ON;
         PRAGMA journal_mode = WAL;
         PRAGMA synchronous = NORMAL;
         PRAGMA encoding = 'UTF-8';
         PRAGMA temp_store = MEMORY;"
    ))?;
    if read_only {
        connection.execute_batch("PRAGMA query_only = ON;")?;
    }
    Ok(connection)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn test_config() -> DatabaseConfig {
        DatabaseConfig {
            path: ":memory:".to_string(),
            read_connections: 4,
            busy_timeout_ms: 5_000,
        }
    }

    #[test]
    fn opens_memory_database_and_enables_foreign_keys() {
        let database = Database::open(&test_config(), Path::new(".")).unwrap();
        database
            .with_read(|connection| {
                let enabled: i64 =
                    connection.query_row("PRAGMA foreign_keys", [], |row| row.get(0))?;
                assert_eq!(enabled, 1);
                Ok(())
            })
            .unwrap();
    }
}
