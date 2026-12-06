use crate::api::dto::{
    AnalyzeAccepted, CreateInquiryRequest, InquiryDetail, InquiryListResponse, InquirySummary,
};
use crate::api::dto_validator::validate_create_inquiry;
use crate::api::middlewares::TraceId;
use crate::api::request_context::RequestContext;
use crate::api::response::{accepted, ApiEnvelope};
use crate::api::state::AppState;
use crate::auth::permission::{self, INQUIRY_READ, INQUIRY_WRITE};
use crate::db::repositories::inquiry_repository::NewInquiry;
use crate::error::{AppError, ErrorCode};
use crate::services::audit_service::{AuditContext, AuditService};
use crate::services::inquiry_service::InquiryService;
use crate::util::time::now_iso8601;
use axum::extract::{Extension, Path, Query, State};
use axum::response::Response;
use axum::Json;
use serde::Deserialize;
use serde_json::Value;

#[derive(Debug, Deserialize)]
pub struct ListQuery {
    #[serde(default = "default_page")]
    pub page: i32,
    #[serde(default = "default_page_size")]
    pub page_size: i32,
}

fn default_page() -> i32 {
    1
}
fn default_page_size() -> i32 {
    20
}

fn parse_id(raw: &str) -> Result<i64, AppError> {
    raw.parse::<i64>().map_err(|_| {
        AppError::validation(vec!["id".to_string()], "ID 必须是整数")
    })
}

pub async fn list(
    State(state): State<AppState>,
    ctx: RequestContext,
    Extension(trace): Extension<TraceId>,
    Query(query): Query<ListQuery>,
) -> Result<ApiEnvelope<InquiryListResponse>, AppError> {
    permission::require(&ctx, INQUIRY_READ)?;
    let page = query.page.max(1);
    let page_size = query.page_size.clamp(1, 100);
    let service = InquiryService::new(&state.inner.database);
    let rows = service.list(page_size)?;
    let total = rows.len() as i64;
    Ok(ApiEnvelope::success(
        InquiryListResponse {
            items: rows.into_iter().map(Into::into).collect(),
            total,
            page,
            page_size,
        },
        trace.0,
    ))
}

pub async fn create(
    State(state): State<AppState>,
    ctx: RequestContext,
    Extension(trace): Extension<TraceId>,
    Json(raw): Json<Value>,
) -> Result<ApiEnvelope<InquirySummary>, AppError> {
    permission::require(&ctx, INQUIRY_WRITE)?;
    validate_create_inquiry(&raw)?;
    let request: CreateInquiryRequest = serde_json::from_value(raw).map_err(|error| {
        AppError::validation(vec!["body".to_string()], "询价请求格式非法")
            .with_cause(error.to_string())
    })?;
    let input = NewInquiry {
        customer_id: request.customer_id,
        source_channel: request.source_channel.to_ascii_lowercase(),
        owner_id: ctx.user_id,
        raw_request: request.raw_request,
        source_tag: request
            .source_tag
            .unwrap_or_else(|| "open".to_string())
            .to_ascii_lowercase(),
    };
    permission::require_data_scope(&ctx, &input.source_tag)?;
    let now = now_iso8601();
    let service = InquiryService::new(&state.inner.database);
    let id = service.create(&input, &AuditContext::from_request(&ctx), &now)?;
    let row = service.get(id)?.ok_or_else(|| AppError::internal("任务创建后不可读"))?;
    Ok(ApiEnvelope::success(InquirySummary::from(row), trace.0))
}

pub async fn get(
    State(state): State<AppState>,
    ctx: RequestContext,
    Extension(trace): Extension<TraceId>,
    Path(id): Path<String>,
) -> Result<ApiEnvelope<InquiryDetail>, AppError> {
    permission::require(&ctx, INQUIRY_READ)?;
    let row = InquiryService::new(&state.inner.database)
        .get(parse_id(&id)?)?
        .ok_or_else(|| AppError::new(ErrorCode::ValidationFailed, "询价任务不存在"))?;
    permission::require_data_scope(&ctx, &row.source_tag)?;
    Ok(ApiEnvelope::success(InquiryDetail::from(row), trace.0))
}

/// 触发分析：长任务返回 202 + task_run_id，客户端轮询 /task-runs/{id}。
pub async fn analyze(
    State(state): State<AppState>,
    ctx: RequestContext,
    Extension(trace): Extension<TraceId>,
    Path(id): Path<String>,
) -> Result<Response, AppError> {
    permission::require(&ctx, INQUIRY_WRITE)?;
    let inquiry_id = parse_id(&id)?;
    let row = InquiryService::new(&state.inner.database)
        .get(inquiry_id)?
        .ok_or_else(|| AppError::new(ErrorCode::ValidationFailed, "询价任务不存在"))?;
    permission::require_data_scope(&ctx, &row.source_tag)?;
    let (task_run_id, task_trace_id) =
        state.inner.queue.enqueue("analyze", Some(inquiry_id), None)?;
    AuditService::new(&state.inner.database).record(
        &AuditContext::from_request(&ctx),
        "inquiry.analyze",
        "task_run",
        Some(task_run_id),
        None,
        None,
        "success",
    );
    Ok(accepted(
        AnalyzeAccepted {
            task_run_id,
            trace_id: task_trace_id,
        },
        trace.0,
    ))
}
