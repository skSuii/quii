//! 持久化任务队列 + 有界工作线程：不阻塞 HTTP 线程，失败可重试可审计。
//! 具体业务执行器（OCR / 模型 / 导入）尚未接入，当前用占位处理器验证队列闭环。

use crate::config::WorkerConfig;
use crate::db::connection::Database;
use crate::db::repositories::task_run_repository;
use crate::error::AppError;
use crate::util::logging::set_trace_id;
use crate::util::time::{iso8601_after_secs, iso8601_millis_ago, new_trace_id, now_iso8601};
use log::{info, warn};
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::sync::watch;
use tokio::time::interval;

pub struct TaskQueue {
    database: Arc<Database>,
    config: WorkerConfig,
    worker_id: String,
}

impl TaskQueue {
    pub fn new(database: Arc<Database>, config: WorkerConfig) -> Self {
        Self {
            database,
            config,
            worker_id: format!("worker-{}", std::process::id()),
        }
    }

    pub fn enqueue(
        &self,
        kind: &str,
        inquiry_id: Option<i64>,
        query_plan_json: Option<&str>,
    ) -> Result<(i64, String), AppError> {
        let trace_id = new_trace_id("run");
        let now = now_iso8601();
        let id = self.database.with_write(|connection| {
            task_run_repository::enqueue(
                connection,
                &trace_id,
                kind,
                inquiry_id,
                query_plan_json,
                None,
                &now,
            )
        })?;
        Ok((id, trace_id))
    }

    /// 启动时把心跳超时的 running 任务重置为 queued。
    pub fn recover_stale(&self) -> Result<usize, AppError> {
        // 心跳阈值 = heartbeat_ms × 2；ISO 8601 格式统一，可直接字典序比较。
        let cutoff = iso8601_millis_ago(self.config.heartbeat_ms.saturating_mul(2));
        let now = now_iso8601();
        self.database.with_write(|connection| {
            task_run_repository::recover_stale(connection, &cutoff, &now)
        })
    }

    pub async fn run(self: Arc<Self>, mut shutdown: watch::Receiver<bool>) {
        let mut ticker = interval(Duration::from_millis(250));
        loop {
            tokio::select! {
                _ = ticker.tick() => {
                    if let Err(error) = self.tick().await {
                        warn!("任务队列轮询失败: {}", error.diagnostic());
                    }
                }
                _ = shutdown.changed() => {
                    if *shutdown.borrow() {
                        info!("任务队列收到关闭信号");
                        break;
                    }
                }
            }
        }
    }

    async fn tick(&self) -> Result<(), AppError> {
        let database = Arc::clone(&self.database);
        let worker_id = self.worker_id.clone();
        let max_attempts = self.config.max_attempts as i32;

        tokio::task::spawn_blocking(move || -> Result<bool, AppError> {
            let mut task = None;
            database.with_write(|connection| {
                task = task_run_repository::claim(
                    connection,
                    &worker_id,
                    &now_iso8601(),
                    max_attempts,
                )?;
                Ok(())
            })?;
            let Some(task) = task else {
                return Ok(false);
            };

            set_trace_id(&task.trace_id);
            let started = Instant::now();
            let result = execute_placeholder(&task.kind, task.query_plan_json.as_deref());

            database.with_write(|connection| match result {
                Ok(payload) => {
                    let elapsed = started.elapsed().as_millis() as i64;
                    task_run_repository::finish(
                        connection,
                        task.id,
                        &payload,
                        &now_iso8601(),
                        elapsed,
                    )?;
                    info!("任务完成 task_run_id={} kind={}", task.id, task.kind);
                    Ok(())
                }
                Err(error) => {
                    let retry_at = if task.attempts < max_attempts {
                        Some(iso8601_after_secs(5))
                    } else {
                        None
                    };
                    task_run_repository::fail(
                        connection,
                        task.id,
                        error.code.as_str(),
                        &error.message,
                        retry_at.as_deref(),
                        &now_iso8601(),
                    )?;
                    warn!("任务失败 task_run_id={} reason={}", task.id, error.message);
                    Ok(())
                }
            })?;
            Ok(true)
        })
        .await
        .map_err(|error| AppError::internal("工作线程异常").with_cause(error.to_string()))??;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::db::migrations;
    use crate::config::Config;

    #[tokio::test]
    async fn worker_claims_and_finishes_queued_task() {
        let mut config = Config::default();
        config.database.path = ":memory:".to_string();
        config.database.read_connections = 0;
        let database = Arc::new(Database::open(&config.database, &config.base_dir).unwrap());
        migrations::migrate(&database).unwrap();

        let queue = TaskQueue::new(Arc::clone(&database), config.worker.clone());
        let (id, _) = queue.enqueue("analyze", None, Some("{}")).unwrap();
        queue.tick().await.unwrap();

        let row = database
            .with_read(|connection| task_run_repository::get_by_id(connection, id))
            .unwrap()
            .unwrap();
        assert_eq!(row.state, "succeeded");
        assert_eq!(row.attempts, 1);
    }
}

/// 业务执行器占位：后续替换为 OCR / 模型 / 导入流水线。
fn execute_placeholder(kind: &str, query_plan_json: Option<&str>) -> Result<String, AppError> {
    match kind {
        "analyze" => Ok(query_plan_json.unwrap_or("{}").to_string()),
        "ocr" | "import" | "export" => Ok("{}".to_string()),
        _ => Err(AppError::validation(
            vec!["kind".to_string()],
            "未知任务类型",
        )),
    }
}

