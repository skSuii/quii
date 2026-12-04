//! LLM 推理服务：基于 llama-rs 封装本地 GGUF 模型（MiniCPM-V 等）推理。
//!
//! 设计口径：云端优先、本地后备。本地模型路径（`model.local_primary_path` /
//! `model.local_backup_path`）未配置时返回 `MODEL_UNAVAILABLE`；
//! 云端 Provider（OpenAI 兼容）接入后，替换 `complete` 内部实现即可。

use crate::error::{AppError, ErrorCode};
use llama_rs::backend::Backend;
use llama_rs::backend::cpu::CpuBackend;
use llama_rs::gguf::GgufFile;
use llama_rs::model::{InferenceContext, load_llama_model};
use llama_rs::sampling::{Sampler, SamplerConfig};
use llama_rs::tokenizer::Tokenizer;
use llama_rs::Model;
use std::path::PathBuf;
use std::sync::Arc;

/// 本地 LLM 推理服务（llama-rs 后端）。
pub struct LlmService {
    model_path: Option<PathBuf>,
}

impl LlmService {
    pub fn new(model_path: Option<String>) -> Self {
        Self {
            model_path: model_path.map(|path| PathBuf::from(path)),
        }
    }

    /// 是否已配置本地推理模型路径。
    pub fn is_configured(&self) -> bool {
        self.model_path
            .as_deref()
            .and_then(|path| path.to_str())
            .is_some_and(|path| !path.is_empty())
    }

    /// 当前本地模型路径（未配置时为 `None`）。
    pub fn model_path(&self) -> Option<&str> {
        self.model_path.as_deref().and_then(|path| path.to_str())
    }

    /// 执行本地推理：system + user prompt → 生成文本（供结构化输出使用）。
    pub fn complete(
        &self,
        system_prompt: Option<&str>,
        user_prompt: &str,
        max_tokens: u32,
    ) -> Result<String, AppError> {
        let Some(model_path) = self
            .model_path
            .as_deref()
            .and_then(|path| path.to_str())
            .filter(|path| !path.is_empty())
            .map(str::to_string)
        else {
            return Err(AppError::new(
                ErrorCode::ModelUnavailable,
                "本地 LLM 模型未配置，请设置 model.local_primary_path",
            ));
        };

        let prompt = match system_prompt {
            Some(system) => format!("[system]\n{system}\n[user]\n{user_prompt}"),
            None => user_prompt.to_string(),
        };

        let model = load_llama_model(&model_path)
            .map_err(|error| AppError::new(ErrorCode::ModelUnavailable, format!("LLM 模型加载失败: {error}")))?;
        let gguf = GgufFile::open(&model_path)
            .map_err(|error| AppError::new(ErrorCode::ModelUnavailable, format!("LLM GGUF 打开失败: {error}")))?;
        let tokenizer = Tokenizer::from_gguf(&gguf)
            .map_err(|error| AppError::new(ErrorCode::ModelUnavailable, format!("LLM Tokenizer 初始化失败: {error}")))?;
        let backend: Arc<dyn Backend> = Arc::new(CpuBackend::new());
        let mut context = InferenceContext::new(model.config(), backend);
        let sampler_config = SamplerConfig {
            temperature: 0.7,
            top_k: 40,
            top_p: 0.9,
            ..Default::default()
        };
        let mut sampler = Sampler::new(sampler_config, model.config().vocab_size as usize);
        let mut tokens = tokenizer
            .encode(&prompt, true)
            .map_err(|error| AppError::new(ErrorCode::ModelUnavailable, format!("LLM Tokenizer 编码失败: {error}")))?;
        for _ in 0..max_tokens {
            let logits = model
                .forward(&tokens[tokens.len() - 1..], &mut context)
                .map_err(|error| AppError::new(ErrorCode::ModelUnavailable, format!("LLM 推理失败: {error}")))?;
            let next = sampler.sample(&logits, &tokens);
            tokens.push(next);
        }
        let text = tokenizer
            .decode(&tokens[1..])
            .map_err(|error| AppError::new(ErrorCode::ModelUnavailable, format!("LLM 文本解码失败: {error}")))?;
        Ok(text)
    }
}

/// 供任务编排使用的结构化分析 prompt 前缀（MiniCPM-V 风格：结构化 JSON 输出）。
pub const LLM_ANALYZE_SYSTEM_PROMPT: &str =
    "你是资深报价工程师。根据用户原始需求，输出结构化候选需求 JSON（字段：productHints/material/qty/attributeHints），仅输出 JSON。";

/// 从 task_run 的 query_plan_json 构造用户侧推理输入。
pub fn build_llm_user_prompt(query_plan_json: Option<&str>) -> String {
    query_plan_json.unwrap_or("{}").to_string()
}
