use crate::api::dto::TaskRunDto;
use crate::api::middlewares::TraceId;
use crate::api::request_context::RequestContext;
use crate::api::response::ApiEnvelope;
use crate::api::state::AppState;
use crate::auth::permission::{self, INQUIRY_READ};
use crate::db::repositories::task_run_repository;
use crate::error::{AppError, ErrorCode};
use axum::extract::{Extension, Path, State};

pub async fn get(
    State(state): State<AppState>,
    ctx: RequestContext,
    Extension(trace): Extension<TraceId>,
    Path(id): Path<String>,
) -> Result<ApiEnvelope<TaskRunDto>, AppError> {
    permission::require(&ctx, INQUIRY_READ)?;
    let id = id
        .parse::<i64>()
        .map_err(|_| AppError::validation(vec!["id".to_string()], "ID 必须是整数"))?;
    let row = state
        .inner
        .database
        .with_read(|connection| task_run_repository::get_by_id(connection, id))?
        .ok_or_else(|| AppError::new(ErrorCode::ValidationFailed, "任务运行记录不存在"))?;
    Ok(ApiEnvelope::success(TaskRunDto::from(row), trace.0))
}
