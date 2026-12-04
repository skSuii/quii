//! 审计日志仓储：关键操作由服务层写入，与业务事务同提交。

use crate::error::AppError;
use rusqlite::{params, Connection};

#[allow(clippy::too_many_arguments)]
pub fn append(
    connection: &Connection,
    user_id: Option<i64>,
    action: &str,
    object_type: &str,
    object_id: Option<i64>,
    before_json: Option<&str>,
    after_json: Option<&str>,
    result: &str,
    trace_id: &str,
    now: &str,
) -> Result<i64, AppError> {
    connection.execute(
        "INSERT INTO audit_log (user_id, action, object_type, object_id, before_json,
                                after_json, result, trace_id, created_at)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)",
        params![
            user_id,
            action,
            object_type,
            object_id,
            before_json,
            after_json,
            result,
            trace_id,
            now
        ],
    )?;
    Ok(connection.last_insert_rowid())
}
