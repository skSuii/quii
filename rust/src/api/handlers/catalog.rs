use crate::api::dto::{CreateCustomerRequest, CustomerDto, ProductDto};
use crate::api::dto_validator::validate_create_customer;
use crate::api::middlewares::TraceId;
use crate::api::request_context::RequestContext;
use crate::api::response::ApiEnvelope;
use crate::api::state::AppState;
use crate::auth::permission::{self, INQUIRY_READ, INQUIRY_WRITE, QUOTE_READ};
use crate::db::repositories::customer_repository;
use crate::error::{AppError, ErrorCode};
use crate::services::search_service::SearchService;
use crate::util::time::now_iso8601;
use axum::extract::{Extension, Path, State};
use axum::Json;
use serde_json::Value;

pub async fn customers(
    State(state): State<AppState>,
    ctx: RequestContext,
    Extension(trace): Extension<TraceId>,
) -> Result<ApiEnvelope<Vec<CustomerDto>>, AppError> {
    permission::require(&ctx, INQUIRY_READ)?;
    let rows = state
        .inner
        .database
        .with_read(|connection| customer_repository::list(connection, 100))?;
    Ok(ApiEnvelope::success(
        rows.into_iter().map(Into::into).collect::<Vec<_>>(),
        trace.0,
    ))
}

pub async fn create_customer(
    State(state): State<AppState>,
    ctx: RequestContext,
    Extension(trace): Extension<TraceId>,
    Json(raw): Json<Value>,
) -> Result<ApiEnvelope<CustomerDto>, AppError> {
    permission::require(&ctx, INQUIRY_WRITE)?;
    validate_create_customer(&raw)?;
    let request: CreateCustomerRequest = serde_json::from_value(raw).map_err(|error| {
        AppError::validation(vec!["body".to_string()], "客户请求格式非法")
            .with_cause(error.to_string())
    })?;
    let tag = request
        .source_tag
        .unwrap_or_else(|| "open".to_string())
        .to_ascii_lowercase();
    permission::require_data_scope(&ctx, &tag)?;
    let id = state.inner.database.with_write(|connection| {
        customer_repository::create(
            connection,
            &request.name,
            request.region.as_deref(),
            &tag,
            &now_iso8601(),
        )
    })?;
    let row = state
        .inner
        .database
        .with_read(|connection| customer_repository::get(connection, id))?
        .ok_or_else(|| AppError::internal("客户创建后不可读"))?;
    Ok(ApiEnvelope::success(CustomerDto::from(row), trace.0))
}

pub async fn product(
    State(state): State<AppState>,
    ctx: RequestContext,
    Extension(trace): Extension<TraceId>,
    Path(id): Path<String>,
) -> Result<ApiEnvelope<ProductDto>, AppError> {
    permission::require(&ctx, QUOTE_READ)?;
    let id = id
        .parse::<i64>()
        .map_err(|_| AppError::validation(vec!["id".to_string()], "ID 必须是整数"))?;
    let row = SearchService::new(&state.inner.database)
        .product(id)?
        .ok_or_else(|| AppError::new(ErrorCode::ValidationFailed, "商品不存在"))?;
    permission::require_data_scope(&ctx, &row.source_tag)?;
    Ok(ApiEnvelope::success(ProductDto::from(row), trace.0))
}
