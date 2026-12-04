//! 统一 JSON 响应包装：成功 `{ok:true,data,...}`，失败 `{ok:false,error,...}`。
//! HTTP 状态从错误码映射，异常细节不进入响应体。

use crate::error::AppError;
use crate::util::time::new_trace_id;
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use axum::Json;
use serde::Serialize;

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ErrorBody {
    pub code: String,
    pub message: String,
    pub fields: Vec<String>,
}

impl From<&AppError> for ErrorBody {
    fn from(error: &AppError) -> Self {
        Self {
            code: error.code.as_str().to_string(),
            message: error.message.clone(),
            fields: error.fields.clone(),
        }
    }
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ApiEnvelope<T> {
    pub ok: bool,
    pub data: Option<T>,
    pub error: Option<ErrorBody>,
    pub warnings: Vec<String>,
    pub trace_id: String,
    #[serde(skip)]
    pub status: u16,
}

impl<T> ApiEnvelope<T> {
    pub fn success(data: T, trace_id: impl Into<String>) -> Self {
        Self {
            ok: true,
            data: Some(data),
            error: None,
            warnings: Vec::new(),
            trace_id: trace_id.into(),
            status: 200,
        }
    }

    pub fn failure(error: &AppError, trace_id: impl Into<String>) -> Self {
        Self {
            ok: false,
            data: None,
            error: Some(ErrorBody::from(error)),
            warnings: Vec::new(),
            trace_id: trace_id.into(),
            status: error.code.http_status(),
        }
    }

    pub fn with_warnings(mut self, warnings: Vec<String>) -> Self {
        self.warnings = warnings;
        self
    }
}

impl<T: Serialize> IntoResponse for ApiEnvelope<T> {
    fn into_response(self) -> Response {
        let status = StatusCode::from_u16(self.status).unwrap_or(StatusCode::INTERNAL_SERVER_ERROR);
        (status, Json(self)).into_response()
    }
}

impl IntoResponse for AppError {
    fn into_response(self) -> Response {
        ApiEnvelope::<()>::failure(&self, new_trace_id("http")).into_response()
    }
}

/// 长任务返回 202 + task_run_id。
pub fn accepted<T: Serialize>(data: T, trace_id: impl Into<String>) -> Response {
    let mut envelope = ApiEnvelope::success(data, trace_id);
    envelope.status = 202;
    envelope.into_response()
}
