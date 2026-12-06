//! 持久化任务队列 + 有界工作线程：不阻塞 HTTP 线程，失败可重试可审计。
//! 具体业务执行器：analyze → 本地 LLM（llama-rs）；OCR / 导入 / 导出后续接入。

use crate::config::WorkerConfig;
use crate::db::connection::Database;
use crate::db::repositories::task_run_repository::{self, TaskRunRow};
use crate::error::AppError;
use crate::services::audit_service::{AuditContext, AuditService};
use crate::services::llm_service::LlmService;
use crate::util::logging::set_trace_id;
use crate::util::time::{iso8601_after_secs, iso8601_millis_ago, new_trace_id, now_iso8601};
use log::{info, warn};
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::sync::{oneshot, watch};
use tokio::task::JoinHandle;
use tokio::time::{interval, MissedTickBehavior};

pub struct TaskQueue {
    database: Arc<Database>,
    config: WorkerConfig,
    worker_id: String,
    llm: Arc<LlmService>,
}

impl TaskQueue {
    pub fn new(database: Arc<Database>, config: WorkerConfig, llm: Arc<LlmService>) -> Self {
        Self {
            database,
            config,
            worker_id: format!("worker-{}", std::process::id()),
            llm,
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
        self.database
            .with_write(|connection| task_run_repository::recover_stale(connection, &cutoff))
    }

    /// 启动 `worker.threads` 个工作线程；关闭信号到达后停止领取，等待在途任务完成。
    pub async fn run(self: Arc<Self>, shutdown: watch::Receiver<bool>) {
        let threads = self.config.threads.max(1);
        let mut handles = Vec::with_capacity(threads);
        for index in 0..threads {
            let queue = Arc::clone(&self);
            let shutdown = shutdown.clone();
            handles.push(tokio::spawn(
                async move { queue.worker_loop(shutdown, index).await },
            ));
        }
        for handle in handles {
            let _ = handle.await;
        }
        info!("任务队列 {threads} 个工作线程已停止");
    }

    async fn worker_loop(self: Arc<Self>, mut shutdown: watch::Receiver<bool>, index: usize) {
        let worker_id = format!("{}-{index}", self.worker_id);
        let mut ticker = interval(Duration::from_millis(250));
        ticker.set_missed_tick_behavior(MissedTickBehavior::Skip);
        loop {
            if *shutdown.borrow() {
                break;
            }
            tokio::select! {
                _ = ticker.tick() => {
                    if let Err(error) = self.tick_with(&worker_id).await {
                        warn!("任务队列轮询失败: {}", error.diagnostic());
                    }
                }
                changed = shutdown.changed() => {
                    if changed.is_err() || *shutdown.borrow() {
                        break;
                    }
                }
            }
        }
    }

    /// 单次轮询（测试与单线程调用）。
    pub async fn tick(&self) -> Result<(), AppError> {
        self.tick_with(&self.worker_id).await
    }

    async fn tick_with(&self, worker_id: &str) -> Result<(), AppError> {
        let Some(task) = self.claim(worker_id).await? else {
            return Ok(());
        };

        set_trace_id(&task.trace_id);
        let started = Instant::now();
        let (stop_heartbeat, heartbeat) = self.spawn_heartbeat(task.id);

        let llm = Arc::clone(&self.llm);
        let kind = task.kind.clone();
        let query_plan = task.query_plan_json.clone();
        let result = tokio::task::spawn_blocking(move || {
            execute_task(&llm, &kind, query_plan.as_deref())
        })
        .await
        .map_err(|error| AppError::internal("工作线程异常").with_cause(error.to_string()))?;

        let _ = stop_heartbeat.send(());
        let _ = heartbeat.await;
        self.complete(task, result, started).await
    }

    async fn claim(&self, worker_id: &str) -> Result<Option<TaskRunRow>, AppError> {
        let database = Arc::clone(&self.database);
        let worker_id = worker_id.to_string();
        let max_attempts = self.config.max_attempts as i32;
        tokio::task::spawn_blocking(move || {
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
            Ok::<_, AppError>(task)
        })
        .await
        .map_err(|error| AppError::internal("工作线程异常").with_cause(error.to_string()))?
    }

    /// 执行期间每 `worker.heartbeat_ms` 更新一次心跳；任务结束由发送端停止。
    fn spawn_heartbeat(&self, task_id: i64) -> (oneshot::Sender<()>, JoinHandle<()>) {
        let (stop_tx, mut stop_rx) = oneshot::channel();
        let database = Arc::clone(&self.database);
        let heartbeat_ms = self.config.heartbeat_ms.max(100);
        let handle = tokio::spawn(async move {
            let mut ticker = interval(Duration::from_millis(heartbeat_ms));
            ticker.set_missed_tick_behavior(MissedTickBehavior::Skip);
            ticker.tick().await; // interval 的第一次 tick 立即完成，先消费掉
            loop {
                tokio::select! {
                    _ = ticker.tick() => {
                        let database = Arc::clone(&database);
                        let now = now_iso8601();
                        let _ = tokio::task::spawn_blocking(move || {
                            database.with_write(|connection| {
                                task_run_repository::heartbeat(connection, task_id, &now)
                            })
                        })
                        .await;
                    }
                    _ = &mut stop_rx => break,
                }
            }
        });
        (stop_tx, handle)
    }

    async fn complete(
        &self,
        task: TaskRunRow,
        result: Result<String, AppError>,
        started: Instant,
    ) -> Result<(), AppError> {
        let database = Arc::clone(&self.database);
        let max_attempts = self.config.max_attempts as i32;
        tokio::task::spawn_blocking(move || {
            database.with_write(|connection| {
                let mut audit = AuditContext::system();
                audit.trace_id = task.trace_id.clone();
                let audit_service = AuditService::new(&database);
                let now = now_iso8601();
                match result {
                    Ok(payload) => {
                        let elapsed = started.elapsed().as_millis() as i64;
                        task_run_repository::finish(
                            connection,
                            task.id,
                            &payload,
                            &now,
                            elapsed,
                        )?;
                        audit_service.append(
                            connection,
                            &audit,
                            "task.run",
                            "task_run",
                            Some(task.id),
                            None,
                            Some(&payload),
                            "success",
                            &now,
                        )?;
                        info!("任务完成 task_run_id={} kind={}", task.id, task.kind);
                    }
                    Err(error) => {
                        let retry_at = if task.attempts < max_attempts {
                            Some(iso8601_after_secs(retry_delay_secs(task.attempts)))
                        } else {
                            None
                        };
                        task_run_repository::fail(
                            connection,
                            task.id,
                            error.code.as_str(),
                            &error.message,
                            retry_at.as_deref(),
                            &now,
                        )?;
                        audit_service.append(
                            connection,
                            &audit,
                            "task.run",
                            "task_run",
                            Some(task.id),
                            None,
                            Some(&error.message),
                            "failure",
                            &now,
                        )?;
                        warn!(
                            "任务失败 task_run_id={} attempts={} reason={}",
                            task.id, task.attempts, error.message
                        );
                    }
                }
                Ok(())
            })
        })
        .await
        .map_err(|error| AppError::internal("工作线程异常").with_cause(error.to_string()))?
    }
}

/// 重试退避：`next_retry_at = now + min(2^attempts, 8) × 30s`（详细设计01 §8）。
pub fn retry_delay_secs(attempts: i32) -> u64 {
    let exponent = attempts.clamp(1, 3) as u32;
    (1u64 << exponent).min(8) * 30
}

/// 任务执行分发：analyze 走本地 LLM（llama-rs），其余为占位实现。
fn execute_task(llm: &LlmService, kind: &str, query_plan_json: Option<&str>) -> Result<String, AppError> {
    match kind {
        "analyze" => {
            if llm.model_path().is_some() {
                let system_prompt = Some(crate::services::llm_service::LLM_ANALYZE_SYSTEM_PROMPT);
                let user_prompt = crate::services::llm_service::build_llm_user_prompt(query_plan_json);
                return llm.complete(system_prompt, &user_prompt, 2048);
            }
            Ok(query_plan_json.unwrap_or("{}").to_string())
        }
        "ocr" | "import" | "export" => Ok("{}".to_string()),
        _ => Err(AppError::validation(
            vec!["kind".to_string()],
            "未知任务类型",
        )),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::config::Config;
    use crate::db::migrations;

    fn test_queue() -> (Arc<TaskQueue>, Arc<Database>) {
        let mut config = Config::default();
        config.database.path = ":memory:".to_string();
        config.database.read_connections = 0;
        let database = Arc::new(Database::open(&config.database, &config.base_dir).unwrap());
        migrations::migrate(&database, None).unwrap();
        let queue = Arc::new(TaskQueue::new(
            Arc::clone(&database),
            config.worker.clone(),
            Arc::new(crate::services::llm_service::LlmService::new(None)),
        ));
        (queue, database)
    }

    #[tokio::test]
    async fn worker_claims_and_finishes_queued_task() {
        let (queue, database) = test_queue();
        let (id, _) = queue.enqueue("analyze", None, Some("{}")).unwrap();
        queue.tick().await.unwrap();

        let row = database
            .with_read(|connection| task_run_repository::get_by_id(connection, id))
            .unwrap()
            .unwrap();
        assert_eq!(row.state, "succeeded");
        assert_eq!(row.attempts, 1);

        let audit_count: i64 = database
            .with_read(|connection| {
                connection
                    .query_row(
                        "SELECT COUNT(*) FROM audit_log WHERE action = 'task.run' AND result = 'success'",
                        [],
                        |row| row.get(0),
                    )
                    .map_err(AppError::from)
            })
            .unwrap();
        assert_eq!(audit_count, 1);
    }

    #[tokio::test]
    async fn recover_stale_requeues_timed_out_task() {
        let (queue, database) = test_queue();
        database
            .with_write(|connection| {
                connection.execute(
                    "INSERT INTO task_run (trace_id, kind, state, attempts, heartbeat_at, created_at)
                     VALUES ('run_stale', 'analyze', 'running', 1, '1970-01-01T00:00:00.000Z',
                             '1970-01-01T00:00:00.000Z')",
                    [],
                )?;
                Ok(())
            })
            .unwrap();
        assert_eq!(queue.recover_stale().unwrap(), 1);
        let state: String = database
            .with_read(|connection| {
                Ok(connection.query_row(
                    "SELECT state FROM task_run WHERE trace_id = 'run_stale'",
                    [],
                    |row| row.get(0),
                )?)
            })
            .unwrap();
        assert_eq!(state, "queued");
        assert_eq!(queue.recover_stale().unwrap(), 0);
    }

    #[test]
    fn retry_backoff_follows_design_table() {
        assert_eq!(retry_delay_secs(1), 60);
        assert_eq!(retry_delay_secs(2), 120);
        assert_eq!(retry_delay_secs(3), 240);
        assert_eq!(retry_delay_secs(9), 240);
    }
}

