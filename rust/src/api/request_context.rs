//! 请求上下文：用户、角色、trace_id、数据范围。权限判定只在后端进行。

use crate::api::state::AppState;
use crate::error::{AppError, ErrorCode};
use crate::services::auth_service::AuthService;
use crate::util::time::new_trace_id;
use axum::extract::FromRequestParts;
use axum::http::request::Parts;

#[flutter_rust_bridge::frb(ignore)]
#[derive(Debug, Clone)]
pub struct RequestContext {
    pub user_id: Option<i64>,
    pub username: String,
    pub role: String,
    pub trace_id: String,
    pub data_scope: Vec<String>,
}

#[flutter_rust_bridge::frb(ignore)]
impl RequestContext {
    /// 系统内部调用（如启动初始化），不代表真实用户。
    pub fn system() -> Self {
        Self {
            user_id: None,
            username: "system".to_string(),
            role: "owner".to_string(),
            trace_id: new_trace_id("run"),
            data_scope: Vec::new(),
        }
    }

    /// 权限位。完整矩阵见「详细设计03-后端接口 §5」，此处先落地角色基础能力。
    pub fn can(&self, permission: &str) -> bool {
        match self.role.as_str() {
            "owner" => true,
            "admin" => !matches!(permission, "audit.export" | "backup.delete"),
            "reviewer" => matches!(
                permission,
                "inquiry.read"
                    | "quote.read"
                    | "quote.confirm"
                    | "quote.export"
                    | "search.read"
            ),
            "quoter" => matches!(
                permission,
                "inquiry.read"
                    | "inquiry.write"
                    | "quote.read"
                    | "quote.draft"
                    | "search.read"
                    | "feedback.write"
            ),
            "purchaser" | "warehouse" => {
                matches!(permission, "inquiry.read" | "quote.read" | "search.read")
            }
            _ => false,
        }
    }

    pub fn sees_source_tag(&self, tag: &str) -> bool {
        match tag {
            "open" | "synthetic" => true,
            "enterprise_authorized" => self
                .data_scope
                .iter()
                .any(|scope| scope == "enterprise_authorized"),
            _ => false,
        }
    }
}

/// axum 提取器：从 `Authorization: Bearer <token>` 构建请求上下文。
/// 用户角色以数据库为准，令牌只用于身份与会话校验。
impl FromRequestParts<AppState> for RequestContext {
    type Rejection = AppError;

    async fn from_request_parts(parts: &mut Parts, state: &AppState) -> Result<Self, Self::Rejection> {
        let unauthenticated = || AppError::new(ErrorCode::Unauthenticated, "未登录或令牌失效");
        let header = parts
            .headers
            .get(axum::http::header::AUTHORIZATION)
            .and_then(|value| value.to_str().ok())
            .ok_or_else(unauthenticated)?;
        let token = header.strip_prefix("Bearer ").ok_or_else(unauthenticated)?;
        let claims = state.inner.tokens.verify(token)?;
        let user = AuthService::new(
            &state.inner.database,
            &state.inner.tokens,
            &state.inner.config,
        )
        .user_from_claims(&claims)?
        .ok_or_else(unauthenticated)?;

        let data_scope = if matches!(user.role.as_str(), "owner" | "admin") {
            vec!["enterprise_authorized".to_string()]
        } else {
            Vec::new()
        };
        Ok(Self {
            user_id: Some(user.id),
            username: user.username,
            role: user.role,
            trace_id: claims.jti,
            data_scope,
        })
    }
}
