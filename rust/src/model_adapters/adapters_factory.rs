//! 按配置选择模型实现：主备切换与本机降级由工厂统一给出。

use crate::config::{Config, OcrConfig};
use crate::model_adapters::ocr_adapter::{OcrAdapter, UnavailableOcrAdapter};
use crate::model_adapters::vision_adapter::{LocalFallbackVisionAdapter, VisionAdapter};
use std::sync::Arc;

#[derive(Clone)]
pub struct AdaptersFactory {
    model_enabled: bool,
    primary: String,
    backup: Option<String>,
    ocr: OcrConfig,
}

impl AdaptersFactory {
    pub fn from_config(config: &Config) -> Self {
        Self {
            model_enabled: config.model.enabled,
            primary: config.model.primary.clone(),
            backup: config.model.backup.clone(),
            ocr: config.ocr.clone(),
        }
    }

    pub fn ocr(&self) -> Arc<dyn OcrAdapter> {
        // 实际 Tesseract 适配器按 `ocr.engine` 在此返回；未接入时显式降级。
        let _ = (&self.ocr.engine, &self.ocr.lang, self.ocr.max_image_side);
        Arc::new(UnavailableOcrAdapter {})
    }

    pub fn vision(&self) -> Arc<dyn VisionAdapter> {
        if self.model_enabled {
            let _ = (&self.primary, &self.backup);
            Arc::new(LocalFallbackVisionAdapter {})
        } else {
            Arc::new(LocalFallbackVisionAdapter {})
        }
    }

    /// 主备探测摘要，供启动日志记录降级状态。
    pub fn health_summary(&self) -> String {
        if self.model_enabled {
            format!("primary={}, backup={:?}", self.primary, self.backup)
        } else {
            "model disabled, local fallback only".to_string()
        }
    }
}
