//! 审计服务：关键操作写入 `audit_log`，与业务写操作共用同一写连接。
//!
//! - `append`：在调用方已有的写事务内追加，失败会让主操作一起回滚（强一致）。
//! - `record`：独立写入，失败只记日志，避免审计故障改变主流程对外结果。

use crate::api::request_context::RequestContext;
use crate::db::connection::Database;
use crate::db::repositories::audit_repository::{self, AuditFilter, AuditRow};
use crate::error::AppError;
use crate::util::time::{new_trace_id, now_iso8601};
use log::error;
use rusqlite::Connection;

#[flutter_rust_bridge::frb(ignore)]
#[derive(Debug, Clone)]
pub struct AuditContext {
    pub user_id: Option<i64>,
    pub trace_id: String,
}

impl AuditContext {
    /// 任务队列等后台流程调用，不代表真实用户。
    pub fn system() -> Self {
        Self {
            user_id: None,
            trace_id: new_trace_id("audit"),
        }
    }

    /// 绑定当前 HTTP 请求的 trace_id；登录成功前 user_id 可能为空。
    pub fn with_trace(trace_id: impl Into<String>) -> Self {
        Self {
            user_id: None,
            trace_id: trace_id.into(),
        }
    }

    pub fn from_request(ctx: &RequestContext) -> Self {
        Self {
            user_id: ctx.user_id,
            trace_id: ctx.trace_id.clone(),
        }
    }
}

#[flutter_rust_bridge::frb(ignore)]
pub struct AuditService<'a> {
    database: &'a Database,
}

impl<'a> AuditService<'a> {
    pub fn new(database: &'a Database) -> Self {
        Self { database }
    }

    /// 在同一写连接上追加审计记录（由调用方决定事务边界）。
    #[allow(clippy::too_many_arguments)]
    pub fn append(
        &self,
        connection: &Connection,
        ctx: &AuditContext,
        action: &str,
        object_type: &str,
        object_id: Option<i64>,
        before_json: Option<&str>,
        after_json: Option<&str>,
        result: &str,
        now: &str,
    ) -> Result<i64, AppError> {
        audit_repository::append(
            connection,
            ctx.user_id,
            action,
            object_type,
            object_id,
            before_json,
            after_json,
            result,
            &ctx.trace_id,
            now,
        )
    }

    /// 独立写入审计；失败只记日志，不改变主流程结果。
    #[allow(clippy::too_many_arguments)]
    pub fn record(
        &self,
        ctx: &AuditContext,
        action: &str,
        object_type: &str,
        object_id: Option<i64>,
        before_json: Option<&str>,
        after_json: Option<&str>,
        result: &str,
    ) {
        let now = now_iso8601();
        if let Err(error) = self.database.with_write(|connection| {
            self.append(
                connection,
                ctx,
                action,
                object_type,
                object_id,
                before_json,
                after_json,
                result,
                &now,
            )
        }) {
            error!(
                "审计写入失败 action={} result={} trace_id={} reason={}",
                action,
                result,
                ctx.trace_id,
                error.diagnostic()
            );
        }
    }

    /// 分页查询审计日志（最新在前），同时返回过滤后的总数。
    pub fn list(
        &self,
        filter: &AuditFilter,
        limit: i32,
        offset: i32,
    ) -> Result<(Vec<AuditRow>, i64), AppError> {
        self.database
            .with_read(|connection| audit_repository::list(connection, filter, limit, offset))
    }
}
