use crate::api::dto::HealthResponse;
use crate::api::middlewares::TraceId;
use crate::api::response::ApiEnvelope;
use crate::api::state::AppState;
use crate::db::migrations;
use crate::error::AppError;
use axum::extract::{Extension, State};

pub async fn health(
    State(state): State<AppState>,
    Extension(trace): Extension<TraceId>,
) -> Result<ApiEnvelope<HealthResponse>, AppError> {
    let schema_version = migrations::current_version(&state.inner.database)?;
    Ok(ApiEnvelope::success(
        HealthResponse {
            status: "ok".to_string(),
            app_version: crate::api::bridge::APP_VERSION.to_string(),
            schema_version,
            trace_id: trace.0.clone(),
        },
        trace.0,
    ))
}
