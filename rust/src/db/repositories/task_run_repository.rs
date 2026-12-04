//! 持久化任务队列仓储：投递 / 领取 / 心跳 / 完成 / 失败重试 / 启动恢复。

use crate::error::AppError;
use rusqlite::{params, Connection, OptionalExtension};

#[derive(Debug, Clone)]
pub struct TaskRunRow {
    pub id: i64,
    pub trace_id: String,
    pub kind: String,
    pub state: String,
    pub inquiry_id: Option<i64>,
    pub attempts: i32,
    pub error_code: Option<String>,
    pub query_plan_json: Option<String>,
    pub candidate_json: Option<String>,
    pub created_at: String,
}

fn map_row(row: &rusqlite::Row<'_>) -> rusqlite::Result<TaskRunRow> {
    Ok(TaskRunRow {
        id: row.get(0)?,
        trace_id: row.get(1)?,
        kind: row.get(2)?,
        state: row.get(3)?,
        inquiry_id: row.get(4)?,
        attempts: row.get(5)?,
        error_code: row.get(6)?,
        query_plan_json: row.get(7)?,
        candidate_json: row.get(8)?,
        created_at: row.get(9)?,
    })
}

const COLUMNS: &str = "id, trace_id, kind, state, inquiry_id, attempts, error_code, \
                       query_plan_json, candidate_json, created_at";

pub fn enqueue(
    connection: &mut Connection,
    trace_id: &str,
    kind: &str,
    inquiry_id: Option<i64>,
    query_plan_json: Option<&str>,
    options_hash: Option<&str>,
    now: &str,
) -> Result<i64, AppError> {
    let transaction = connection.transaction()?;
    transaction.execute(
        "INSERT INTO task_run (trace_id, kind, state, inquiry_id, query_plan_json,
                               options_hash, attempts, created_at)
         VALUES (?1, ?2, 'queued', ?3, ?4, ?5, 0, ?6)",
        params![trace_id, kind, inquiry_id, query_plan_json, options_hash, now],
    )?;
    let id = transaction.last_insert_rowid();
    transaction.commit()?;
    Ok(id)
}

pub fn get_by_id(connection: &Connection, id: i64) -> Result<Option<TaskRunRow>, AppError> {
    Ok(connection
        .query_row(
            &format!("SELECT {COLUMNS} FROM task_run WHERE id = ?1"),
            params![id],
            map_row,
        )
        .optional()?)
}

/// 在单事务里领取一条到期任务；超过最大重试次数的任务直接置为 failed。
pub fn claim(
    connection: &mut Connection,
    worker_id: &str,
    now: &str,
    max_attempts: i32,
) -> Result<Option<TaskRunRow>, AppError> {
    let transaction = connection.transaction()?;
    let selected: Option<TaskRunRow> = transaction
        .query_row(
            &format!(
                "SELECT {COLUMNS} FROM task_run
                 WHERE state = 'queued' AND (next_retry_at IS NULL OR next_retry_at <= ?1)
                 ORDER BY id LIMIT 1"
            ),
            params![now],
            map_row,
        )
        .optional()?;

    let Some(mut row) = selected else {
        return Ok(None);
    };
    if row.attempts + 1 > max_attempts {
        transaction.execute(
            "UPDATE task_run SET state = 'failed', error_code = 'INTERNAL_ERROR',
                                 error_message = '超过最大重试次数', finished_at = ?1
             WHERE id = ?2",
            params![now, row.id],
        )?;
        transaction.commit()?;
        return Ok(None);
    }

    transaction.execute(
        "UPDATE task_run SET state = 'running', attempts = attempts + 1,
                             worker_id = ?1, heartbeat_at = ?2
         WHERE id = ?3",
        params![worker_id, now, row.id],
    )?;
    transaction.commit()?;
    row.state = "running".to_string();
    row.attempts += 1;
    Ok(Some(row))
}

pub fn heartbeat(connection: &mut Connection, id: i64, now: &str) -> Result<(), AppError> {
    connection.execute(
        "UPDATE task_run SET heartbeat_at = ?1 WHERE id = ?2 AND state = 'running'",
        params![now, id],
    )?;
    Ok(())
}

pub fn finish(
    connection: &mut Connection,
    id: i64,
    candidate_json: &str,
    now: &str,
    elapsed_ms: i64,
) -> Result<(), AppError> {
    connection.execute(
        "UPDATE task_run SET state = 'succeeded', candidate_json = ?1,
                             finished_at = ?2, elapsed_ms = ?3, error_code = NULL
         WHERE id = ?4",
        params![candidate_json, now, elapsed_ms, id],
    )?;
    Ok(())
}

/// `next_retry_at` 为 `Some` 时重新入队，否则终态 failed。
pub fn fail(
    connection: &mut Connection,
    id: i64,
    error_code: &str,
    error_message: &str,
    next_retry_at: Option<&str>,
    now: &str,
) -> Result<(), AppError> {
    if let Some(next) = next_retry_at {
        connection.execute(
            "UPDATE task_run SET state = 'queued', error_code = ?1, error_message = ?2,
                                 next_retry_at = ?3
             WHERE id = ?4",
            params![error_code, error_message, next, id],
        )?;
    } else {
        connection.execute(
            "UPDATE task_run SET state = 'failed', error_code = ?1, error_message = ?2,
                                 finished_at = ?3
             WHERE id = ?4",
            params![error_code, error_message, now, id],
        )?;
    }
    Ok(())
}

/// 启动时恢复心跳超时的 running 任务（attempts 保留）。
pub fn recover_stale(connection: &mut Connection, heartbeat_cutoff: &str, now: &str) -> Result<usize, AppError> {
    let transaction = connection.transaction()?;
    transaction.execute(
        "UPDATE task_run SET state = 'queued'
         WHERE state = 'running' AND COALESCE(heartbeat_at, created_at) < ?1",
        params![heartbeat_cutoff],
    )?;
    let count: i64 = transaction.query_row(
        "SELECT COUNT(*) FROM task_run WHERE state = 'queued' AND COALESCE(heartbeat_at, created_at) < ?1",
        params![heartbeat_cutoff],
        |row| row.get(0),
    )?;
    let _ = now;
    transaction.commit()?;
    Ok(count as usize)
}
