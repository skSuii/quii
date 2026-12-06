//! 定时维护线程：心跳超时任务回收、过期价格快照标记、备份提醒与 WAL 检查点。
//!
//! 对应详细设计01 §2.2 的 timer thread；所有写操作仍走唯一写连接。

use crate::config::Config;
use crate::db::connection::Database;
use crate::db::repositories::task_run_repository;
use crate::error::AppError;
use crate::util::time::{iso8601_millis_ago, now_iso8601};
use log::{info, warn};
use std::fs;
use std::path::PathBuf;
use std::sync::Arc;
use std::time::{Duration, SystemTime};
use tokio::sync::watch;
use tokio::time::{interval, MissedTickBehavior};

/// 维护周期（秒）。
const TICK_SECS: u64 = 60;

#[derive(Debug, Clone, Default)]
pub struct MaintenanceReport {
    pub stale_tasks_recovered: usize,
    pub expired_prices: usize,
    pub backup_due: bool,
}

pub struct Maintenance {
    database: Arc<Database>,
    backup_dir: PathBuf,
    backup_interval_hours: u64,
    heartbeat_ms: u64,
}

impl Maintenance {
    pub fn new(database: Arc<Database>, config: &Config) -> Self {
        Self {
            database,
            backup_dir: config.resolve_path(&config.backup.dir),
            backup_interval_hours: config.backup.interval_hours,
            heartbeat_ms: config.worker.heartbeat_ms,
        }
    }

    /// 执行一轮维护（可独立测试）。
    pub fn run_once(&self) -> Result<MaintenanceReport, AppError> {
        let cutoff = iso8601_millis_ago(self.heartbeat_ms.saturating_mul(2));
        let now = now_iso8601();
        let (stale_tasks_recovered, expired_prices) = self.database.with_write(|connection| {
            let recovered = task_run_repository::recover_stale(connection, &cutoff)?;
            // 快照只作废不删除：过期价格统一标记 expired。
            let expired = connection.execute(
                "UPDATE supplier_quote SET status = 'expired'
                 WHERE status = 'valid' AND valid_until IS NOT NULL
                   AND valid_until <> '' AND valid_until < ?1",
                rusqlite::params![now],
            )? + connection.execute(
                "UPDATE material_price SET status = 'expired'
                 WHERE status = 'valid' AND valid_until IS NOT NULL
                   AND valid_until <> '' AND valid_until < ?1",
                rusqlite::params![now],
            )?;
            connection.execute_batch("PRAGMA wal_checkpoint(PASSIVE);")?;
            Ok((recovered, expired))
        })?;

        Ok(MaintenanceReport {
            stale_tasks_recovered,
            expired_prices,
            backup_due: self.backup_due(),
        })
    }

    /// 最近一份备份超过 `backup.interval_hours` 时提醒。
    fn backup_due(&self) -> bool {
        let Ok(entries) = fs::read_dir(&self.backup_dir) else {
            return true;
        };
        let newest = entries
            .flatten()
            .filter(|entry| entry.path().is_file())
            .filter_map(|entry| entry.metadata().ok()?.modified().ok())
            .max();
        match newest {
            Some(modified) => SystemTime::now()
                .duration_since(modified)
                .map(|elapsed| {
                    elapsed > Duration::from_secs(self.backup_interval_hours.saturating_mul(3600))
                })
                .unwrap_or(true),
            None => true,
        }
    }

    pub async fn run(self: Arc<Self>, mut shutdown: watch::Receiver<bool>) {
        let mut ticker = interval(Duration::from_secs(TICK_SECS));
        ticker.set_missed_tick_behavior(MissedTickBehavior::Skip);
        loop {
            if *shutdown.borrow() {
                break;
            }
            tokio::select! {
                _ = ticker.tick() => match self.run_once() {
                    Ok(report) => {
                        if report.stale_tasks_recovered > 0 || report.expired_prices > 0 {
                            info!(
                                "维护: 回收任务 {} 条，过期价格 {} 条",
                                report.stale_tasks_recovered, report.expired_prices
                            );
                        }
                        if report.backup_due {
                            warn!("备份提醒: 距上次备份已超过 {} 小时", self.backup_interval_hours);
                        }
                    }
                    Err(error) => warn!("维护任务失败: {}", error.diagnostic()),
                },
                changed = shutdown.changed() => {
                    if changed.is_err() || *shutdown.borrow() {
                        break;
                    }
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::db::migrations;
    use crate::util::time::now_iso8601;
    use std::path::Path;

    fn test_database() -> Arc<Database> {
        let mut config = Config::default();
        config.database.path = ":memory:".to_string();
        config.database.read_connections = 0;
        let database = Arc::new(Database::open(&config.database, &config.base_dir).unwrap());
        migrations::migrate(&database, None).unwrap();
        database
    }

    #[test]
    fn maintenance_recovers_stale_tasks_and_expires_prices() {
        let database = test_database();
        let now = now_iso8601();
        database
            .with_write(|connection| {
                connection.execute(
                    "INSERT INTO task_run (trace_id, kind, state, attempts, heartbeat_at, created_at)
                     VALUES ('run_stale', 'analyze', 'running', 1, '1970-01-01T00:00:00.000Z',
                             '1970-01-01T00:00:00.000Z')",
                    [],
                )?;
                connection.execute(
                    "INSERT INTO supplier (id, name) VALUES (1, '供应商')",
                    [],
                )?;
                connection.execute(
                    "INSERT INTO supplier_quote
                     (supplier_id, price_minor, unit_code, source, observed_at, valid_until, status)
                     VALUES (1, 100, '件', 'test', ?1, '1970-01-01T00:00:00.000Z', 'valid')",
                    rusqlite::params![now],
                )?;
                connection.execute(
                    "INSERT INTO material_price
                     (material, price_minor, unit_code, source, observed_at, valid_until, status)
                     VALUES ('铝', 200, 'kg', 'test', ?1, '1970-01-01T00:00:00.000Z', 'valid')",
                    rusqlite::params![now],
                )?;
                Ok(())
            })
            .unwrap();

        let mut config = Config::default();
        config.worker.heartbeat_ms = 5_000;
        let maintenance = Maintenance::new(Arc::clone(&database), &config);
        let report = maintenance.run_once().unwrap();
        assert_eq!(report.stale_tasks_recovered, 1);
        assert_eq!(report.expired_prices, 2);
        assert!(report.backup_due);

        let states: (String, String, String) = database
            .with_read(|connection| {
                let task: String = connection.query_row(
                    "SELECT state FROM task_run WHERE trace_id = 'run_stale'",
                    [],
                    |row| row.get(0),
                )?;
                let supplier: String = connection.query_row(
                    "SELECT status FROM supplier_quote WHERE id = 1",
                    [],
                    |row| row.get(0),
                )?;
                let material: String = connection.query_row(
                    "SELECT status FROM material_price WHERE id = 1",
                    [],
                    |row| row.get(0),
                )?;
                Ok((task, supplier, material))
            })
            .unwrap();
        assert_eq!(states, ("queued".to_string(), "expired".to_string(), "expired".to_string()));

        // 再次执行不应重复计数。
        assert_eq!(maintenance.run_once().unwrap().expired_prices, 0);
        let _ = Path::new(".");
    }
}
