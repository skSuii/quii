//! 模型适配层：OCR / 云端多模态可替换，输出只进需求卡，不写正式表。
//! 阶段 0 提供带降级的占位实现，真实适配器按同一 trait 接入。

pub mod adapters_factory;
pub mod image_pipeline;
pub mod ocr_adapter;
pub mod vision_adapter;
