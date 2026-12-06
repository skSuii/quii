//! 审计日志仓储：关键操作由服务层写入，与业务事务同提交。

use crate::error::AppError;
use rusqlite::{params, params_from_iter, Connection, ToSql};

/// `/admin/audit` 的可选过滤条件；全部参数绑定，不拼接外部输入。
#[derive(Debug, Default, Clone)]
pub struct AuditFilter {
    pub user_id: Option<i64>,
    pub action: Option<String>,
    pub object_type: Option<String>,
    pub from: Option<String>,
    pub to: Option<String>,
    pub result: Option<String>,
}

/// 审计记录（供 `/admin/audit` 查询，敏感内容只从日志*外部*读取，不返回原始 SQL）。
#[derive(Debug, Clone)]
pub struct AuditRow {
    pub id: i64,
    pub user_id: Option<i64>,
    pub action: String,
    pub object_type: String,
    pub object_id: Option<i64>,
    pub result: String,
    pub trace_id: Option<String>,
    pub created_at: String,
}

fn filter_sql(filter: &AuditFilter) -> (String, Vec<Box<dyn ToSql>>) {
    let mut conditions = Vec::new();
    let mut values: Vec<Box<dyn ToSql>> = Vec::new();
    if let Some(user_id) = filter.user_id {
        conditions.push("user_id = ?");
        values.push(Box::new(user_id));
    }
    if let Some(action) = filter.action.as_deref().map(str::trim).filter(|v| !v.is_empty()) {
        conditions.push("action = ?");
        values.push(Box::new(action.to_string()));
    }
    if let Some(object_type) = filter
        .object_type
        .as_deref()
        .map(str::trim)
        .filter(|v| !v.is_empty())
    {
        conditions.push("object_type = ?");
        values.push(Box::new(object_type.to_string()));
    }
    if let Some(result) = filter.result.as_deref().map(str::trim).filter(|v| !v.is_empty()) {
        conditions.push("result = ?");
        values.push(Box::new(result.to_string()));
    }
    if let Some(from) = filter.from.as_deref().map(str::trim).filter(|v| !v.is_empty()) {
        conditions.push("created_at >= ?");
        values.push(Box::new(from.to_string()));
    }
    if let Some(to) = filter.to.as_deref().map(str::trim).filter(|v| !v.is_empty()) {
        conditions.push("created_at <= ?");
        values.push(Box::new(to.to_string()));
    }
    let where_sql = if conditions.is_empty() {
        String::new()
    } else {
        format!("WHERE {}", conditions.join(" AND "))
    };
    (where_sql, values)
}

/// 按时间倒序分页查询审计日志，返回（当页记录，总数）。
pub fn list(
    connection: &Connection,
    filter: &AuditFilter,
    limit: i32,
    offset: i32,
) -> Result<(Vec<AuditRow>, i64), AppError> {
    let (where_sql, values) = filter_sql(filter);
    let total: i64 = connection.query_row(
        &format!("SELECT COUNT(*) FROM audit_log {where_sql}"),
        params_from_iter(values.iter()),
        |row| row.get(0),
    )?;

    let mut statement = connection.prepare(&format!(
        "SELECT id, user_id, action, object_type, object_id, result, trace_id, created_at
         FROM audit_log {where_sql} ORDER BY created_at DESC, id DESC LIMIT ? OFFSET ?"
    ))?;
    let mut bound = values;
    bound.push(Box::new(limit));
    bound.push(Box::new(offset));
    let rows = statement.query_map(params_from_iter(bound.iter()), |row| {
        Ok(AuditRow {
            id: row.get(0)?,
            user_id: row.get(1)?,
            action: row.get(2)?,
            object_type: row.get(3)?,
            object_id: row.get(4)?,
            result: row.get(5)?,
            trace_id: row.get(6)?,
            created_at: row.get(7)?,
        })
    })?;
    Ok((rows.collect::<Result<Vec<_>, _>>()?, total))
}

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

#[cfg(test)]
mod tests {
    use super::*;
    use crate::config::Config;
    use crate::db::connection::Database;
    use crate::db::migrations;
    use std::sync::Arc;

    fn test_database() -> Arc<Database> {
        let mut config = Config::default();
        config.database.path = ":memory:".to_string();
        config.database.read_connections = 0;
        let database = Arc::new(Database::open(&config.database, &config.base_dir).unwrap());
        migrations::migrate(&database, None).unwrap();
        database
    }

    #[test]
    fn append_and_filter_list_are_consistent() {
        let database = test_database();
        database
            .with_write(|connection| {
                crate::db::repositories::app_user_repository::insert(
                    connection,
                    "auditor",
                    "审计员",
                    "dummy-hash",
                    "admin",
                    "2026-12-06T00:00:00Z",
                )?;
                append(
                    connection, Some(1), "inquiry.create", "inquiry", Some(10),
                    None, Some("request"), "success", "trace-1", "2026-12-06T00:00:00Z",
                )?;
                append(
                    connection, Some(1), "auth.login", "app_user", Some(1),
                    None, None, "failure", "trace-2", "2026-12-06T01:00:00Z",
                )?;
                append(
                    connection, None, "task.run", "task_run", Some(7),
                    None, None, "success", "trace-3", "2026-12-06T02:00:00Z",
                )?;
                Ok(())
            })
            .unwrap();

        let (rows, total) = database
            .with_read(|connection| list(connection, &AuditFilter::default(), 10, 0))
            .unwrap();
        assert_eq!(total, 3);
        assert_eq!(rows.len(), 3);
        assert_eq!(rows[0].action, "task.run");

        let filter = AuditFilter {
            user_id: Some(1),
            result: Some("success".to_string()),
            ..Default::default()
        };
        let (rows, total) = database
            .with_read(|connection| list(connection, &filter, 10, 0))
            .unwrap();
        assert_eq!(total, 1);
        assert_eq!(rows[0].action, "inquiry.create");
    }
}
