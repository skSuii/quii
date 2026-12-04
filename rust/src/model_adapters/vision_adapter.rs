//! 云端多模态适配器接口与主备/降级工厂的实现基础。

use crate::error::{AppError, ErrorCode};

#[derive(Debug, Clone)]
pub struct VisionResult {
    pub text: String,
    pub provider: String,
    pub warnings: Vec<String>,
}

pub trait VisionAdapter: Send + Sync {
    fn name(&self) -> &str;
    fn describe(&self, masked_image_id: &str, prompt: &str) -> Result<VisionResult, AppError>;
}

/// 本机降级：只返回说明，不产生正式产品/价格，也不绕过权限。
pub struct LocalFallbackVisionAdapter {}

impl VisionAdapter for LocalFallbackVisionAdapter {
    fn name(&self) -> &str {
        "local-fallback"
    }

    fn describe(&self, masked_image_id: &str, _prompt: &str) -> Result<VisionResult, AppError> {
        Ok(VisionResult {
            text: String::new(),
            provider: self.name().to_string(),
            warnings: vec![format!(
                "云端模型不可用，附件 {masked_image_id} 已转人工，未生成正式数据"
            )],
        })
    }
}

/// 主备均不可用时的显式错误（交由服务层记录 MODEL_UNAVAILABLE）。
pub fn unavailable(name: &str) -> AppError {
    AppError::new(
        ErrorCode::ModelUnavailable,
        format!("模型接口 {name} 不可用"),
    )
}
