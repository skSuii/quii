//! 角色 → 权限位。前端隐藏按钮只改善体验，越权一律由后端拒绝。

use crate::api::request_context::RequestContext;
use crate::error::AppError;

pub const INQUIRY_READ: &str = "inquiry.read";
pub const INQUIRY_WRITE: &str = "inquiry.write";
pub const QUOTE_READ: &str = "quote.read";
pub const QUOTE_DRAFT: &str = "quote.draft";
pub const QUOTE_CONFIRM: &str = "quote.confirm";
pub const QUOTE_EXPORT: &str = "quote.export";
pub const SEARCH_READ: &str = "search.read";
pub const FEEDBACK_WRITE: &str = "feedback.write";
pub const ADMIN_IMPORT: &str = "admin.import";
pub const ADMIN_AUDIT: &str = "admin.audit";

pub fn require(ctx: &RequestContext, permission: &str) -> Result<(), AppError> {
    if ctx.can(permission) {
        Ok(())
    } else {
        Err(AppError::permission_denied(format!(
            "当前角色 {} 无权限执行 {}",
            ctx.role, permission
        )))
    }
}

pub fn require_data_scope(ctx: &RequestContext, source_tag: &str) -> Result<(), AppError> {
    if ctx.sees_source_tag(source_tag) {
        Ok(())
    } else {
        Err(AppError::permission_denied(
            "数据分级超出当前用户的数据范围",
        ))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn quoter_cannot_confirm_quotes() {
        let ctx = RequestContext {
            user_id: Some(1),
            username: "u".to_string(),
            role: "quoter".to_string(),
            trace_id: "t".to_string(),
            data_scope: Vec::new(),
        };
        assert!(require(&ctx, INQUIRY_WRITE).is_ok());
        assert_eq!(
            require(&ctx, QUOTE_CONFIRM).unwrap_err().code,
            crate::error::ErrorCode::PermissionDenied
        );
    }
}
