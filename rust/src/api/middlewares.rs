//! HTTP 横切中间件：trace_id / 访问日志 / 简单限流；CORS 在 router 层装配。

use crate::api::response::ApiEnvelope;
use crate::api::state::AppState;
use crate::error::{AppError, ErrorCode};
use crate::util::time::new_trace_id;
use axum::extract::{Request, State};
use axum::middleware::Next;
use axum::response::{IntoResponse, Response};
use log::info;
use std::time::Instant;

#[derive(Debug, Clone)]
pub struct TraceId(pub String);

#[flutter_rust_bridge::frb(ignore)]
pub async fn trace_and_log(mut request: Request, next: Next) -> Response {
    let trace_id = new_trace_id("http");
    request.extensions_mut().insert(TraceId(trace_id.clone()));
    let method = request.method().to_string();
    let uri = request.uri().to_string();
    let started = Instant::now();

    let response = next.run(request).await;
    info!(
        "method={} uri={} status={} elapsed_ms={} trace_id={}",
        method,
        uri,
        response.status().as_u16(),
        started.elapsed().as_millis(),
        trace_id
    );
    response
}

#[flutter_rust_bridge::frb(ignore)]
pub async fn rate_limit(State(state): State<AppState>, request: Request, next: Next) -> Response {
    let key = request
        .headers()
        .get("x-forwarded-for")
        .and_then(|value| value.to_str().ok())
        .unwrap_or("unknown")
        .to_string();
    if !state.inner.rate_limiter.allow(&key) {
        let error = AppError::new(ErrorCode::RateLimited, "请求过于频繁，请稍后重试");
        return ApiEnvelope::<()>::failure(&error, new_trace_id("http")).into_response();
    }
    next.run(request).await
}
