//! `/admin/audit`：审计日志查询。只返回元数据，before/after_json 不对外暴露。

use crate::api::dto::AuditListResponse;
use crate::api::middlewares::TraceId;
use crate::api::request_context::RequestContext;
use crate::api::response::ApiEnvelope;
use crate::api::state::AppState;
use crate::auth::permission::{self, ADMIN_AUDIT};
use crate::db::repositories::audit_repository::AuditFilter;
use crate::error::AppError;
use crate::services::audit_service::AuditService;
use axum::extract::{Extension, Query, State};
use serde::Deserialize;

#[derive(Debug, Deserialize)]
pub struct AuditQuery {
    #[serde(default = "default_page")]
    pub page: i32,
    #[serde(default = "default_page_size")]
    pub page_size: i32,
    pub user_id: Option<i64>,
    pub action: Option<String>,
    pub object_type: Option<String>,
    pub from: Option<String>,
    pub to: Option<String>,
    pub result: Option<String>,
}

fn default_page() -> i32 {
    1
}

fn default_page_size() -> i32 {
    20
}

pub async fn list(
    State(state): State<AppState>,
    ctx: RequestContext,
    Extension(trace): Extension<TraceId>,
    Query(query): Query<AuditQuery>,
) -> Result<ApiEnvelope<AuditListResponse>, AppError> {
    permission::require(&ctx, ADMIN_AUDIT)?;
    if let Some(result) = query
        .result
        .as_deref()
        .map(str::trim)
        .filter(|value| !value.is_empty())
    {
        if !matches!(result, "success" | "failure" | "denied") {
            return Err(AppError::validation(
                vec!["result".to_string()],
                "result 必须是 success/failure/denied",
            ));
        }
    }
    let page = query.page.max(1);
    let page_size = query.page_size.clamp(1, 100);
    let filter = AuditFilter {
        user_id: query.user_id,
        action: query.action,
        object_type: query.object_type,
        from: query.from,
        to: query.to,
        result: query.result,
    };
    let (rows, total) = AuditService::new(&state.inner.database).list(
        &filter,
        page_size,
        (page - 1) * page_size,
    )?;
    Ok(ApiEnvelope::success(
        AuditListResponse {
            items: rows.into_iter().map(Into::into).collect(),
            total,
            page,
            page_size,
        },
        trace.0,
    ))
}
