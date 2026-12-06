use crate::api::dto::{LoginRequest, LoginResponse, LogoutResponse, UserInfo};
use crate::api::dto_validator::validate_login;
use crate::api::middlewares::TraceId;
use crate::api::request_context::RequestContext;
use crate::api::response::ApiEnvelope;
use crate::api::state::AppState;
use crate::db::repositories::app_user_repository;
use crate::error::{AppError, ErrorCode};
use crate::services::audit_service::{AuditContext, AuditService};
use crate::services::auth_service::AuthService;
use axum::extract::{Extension, State};
use axum::http::HeaderMap;
use axum::Json;
use serde_json::Value;

fn auth_service(state: &AppState) -> AuthService<'_> {
    AuthService::new(
        &state.inner.database,
        &state.inner.tokens,
        &state.inner.config,
    )
}

pub async fn login(
    State(state): State<AppState>,
    Extension(trace): Extension<TraceId>,
    Json(raw): Json<Value>,
) -> Result<ApiEnvelope<LoginResponse>, AppError> {
    validate_login(&raw)?;
    let request: LoginRequest = serde_json::from_value(raw).map_err(|error| {
        AppError::validation(vec!["body".to_string()], "登录请求格式非法")
            .with_cause(error.to_string())
    })?;
    let outcome = auth_service(&state).login(
        &request.username,
        &request.password,
        &AuditContext::with_trace(trace.0.clone()),
    )?;
    Ok(ApiEnvelope::success(
        LoginResponse {
            token: outcome.token,
            user: UserInfo {
                id: outcome.user_id,
                username: outcome.username,
                display_name: outcome.display_name,
                role: outcome.role,
            },
        },
        trace.0,
    ))
}

pub async fn logout(
    State(state): State<AppState>,
    ctx: RequestContext,
    Extension(trace): Extension<TraceId>,
    headers: HeaderMap,
) -> Result<ApiEnvelope<LogoutResponse>, AppError> {
    let token = headers
        .get(axum::http::header::AUTHORIZATION)
        .and_then(|value| value.to_str().ok())
        .and_then(|value| value.strip_prefix("Bearer "))
        .ok_or_else(|| AppError::new(ErrorCode::Unauthenticated, "缺少令牌"))?;
    state.inner.tokens.revoke(token);
    AuditService::new(&state.inner.database).record(
        &AuditContext::from_request(&ctx),
        "auth.logout",
        "app_user",
        ctx.user_id,
        None,
        None,
        "success",
    );
    Ok(ApiEnvelope::success(
        LogoutResponse { revoked: true },
        trace.0,
    ))
}

pub async fn me(
    State(state): State<AppState>,
    ctx: RequestContext,
    Extension(trace): Extension<TraceId>,
) -> Result<ApiEnvelope<UserInfo>, AppError> {
    let user = state
        .inner
        .database
        .with_read(|connection| app_user_repository::find_by_id(connection, ctx.user_id.unwrap_or(0)))?
        .ok_or_else(|| AppError::new(ErrorCode::Unauthenticated, "用户不存在"))?;
    Ok(ApiEnvelope::success(UserInfo::from(user), trace.0))
}
