//! 本机 OCR 适配器接口与降级实现。

use crate::error::{AppError, ErrorCode};
use std::path::Path;

#[derive(Debug, Clone)]
pub struct OcrResult {
    pub text: String,
    pub confidence: f64,
    pub blocks_json: String,
}

pub trait OcrAdapter: Send + Sync {
    fn recognize(&self, image_path: &Path) -> Result<OcrResult, AppError>;
}

/// 未配置 Tesseract 时的降级实现：明确失败，由调用方转人工，不静默返回空结果。
pub struct UnavailableOcrAdapter {}

impl OcrAdapter for UnavailableOcrAdapter {
    fn recognize(&self, _image_path: &Path) -> Result<OcrResult, AppError> {
        Err(AppError::new(
            ErrorCode::ModelUnavailable,
            "本机 OCR 未配置，附件已转人工处理",
        ))
    }
}
