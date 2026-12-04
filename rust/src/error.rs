//! 统一错误模型。
//!
//! 设计文档约定：领域层返回 `Result<T, Error>`，API 层把内部异常映射为
//! 稳定的错误码结构，绝不把 SQL / 文件路径 / 异常细节暴露给客户端。
//! 错误码与 HTTP 状态对照见「详细设计03-后端接口 §1.2」。

use std::fmt;

/// 全量错误码（与设计文档 §1.2 保持一致）。
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum ErrorCode {
    ValidationFailed,
    InvalidUnit,
    InvalidCostBasis,
    MissingCostInput,
    MissingRequiredAttribute,
    PriceExpired,
    NoReliableEvidence,
    RuleNotApplicable,
    ModelOutputInvalid,
    ModelUnavailable,
    PermissionDenied,
    Unauthenticated,
    ConflictVersion,
    DuplicateImport,
    RateLimited,
    InternalError,
}

impl ErrorCode {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::ValidationFailed => "VALIDATION_FAILED",
            Self::InvalidUnit => "INVALID_UNIT",
            Self::InvalidCostBasis => "INVALID_COST_BASIS",
            Self::MissingCostInput => "MISSING_COST_INPUT",
            Self::MissingRequiredAttribute => "MISSING_REQUIRED_ATTRIBUTE",
            Self::PriceExpired => "PRICE_EXPIRED",
            Self::NoReliableEvidence => "NO_RELIABLE_EVIDENCE",
            Self::RuleNotApplicable => "RULE_NOT_APPLICABLE",
            Self::ModelOutputInvalid => "MODEL_OUTPUT_INVALID",
            Self::ModelUnavailable => "MODEL_UNAVAILABLE",
            Self::PermissionDenied => "PERMISSION_DENIED",
            Self::Unauthenticated => "UNAUTHENTICATED",
            Self::ConflictVersion => "CONFLICT_VERSION",
            Self::DuplicateImport => "DUPLICATE_IMPORT",
            Self::RateLimited => "RATE_LIMITED",
            Self::InternalError => "INTERNAL_ERROR",
        }
    }

    pub fn http_status(self) -> u16 {
        match self {
            Self::ValidationFailed | Self::InvalidUnit => 400,
            Self::InvalidCostBasis
            | Self::MissingCostInput
            | Self::MissingRequiredAttribute
            | Self::PriceExpired
            | Self::NoReliableEvidence
            | Self::RuleNotApplicable => 422,
            Self::ModelOutputInvalid => 502,
            Self::ModelUnavailable => 503,
            Self::PermissionDenied => 403,
            Self::Unauthenticated => 401,
            Self::ConflictVersion | Self::DuplicateImport => 409,
            Self::RateLimited => 429,
            Self::InternalError => 500,
        }
    }
}

impl fmt::Display for ErrorCode {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.as_str())
    }
}

/// 应用错误：错误码 + 面向用户的消息 + 字段列表 + 仅用于日志的内部原因。
#[derive(thiserror::Error, Debug, Clone)]
#[error("{code}: {message}")]
pub struct AppError {
    pub code: ErrorCode,
    pub message: String,
    pub fields: Vec<String>,
    pub(crate) cause: Option<String>,
}

impl AppError {
    pub fn new(code: ErrorCode, message: impl Into<String>) -> Self {
        Self {
            code,
            message: message.into(),
            fields: Vec::new(),
            cause: None,
        }
    }

    pub fn validation(fields: Vec<String>, message: impl Into<String>) -> Self {
        Self {
            code: ErrorCode::ValidationFailed,
            message: message.into(),
            fields,
            cause: None,
        }
    }

    pub fn config(message: impl Into<String>) -> Self {
        Self::new(ErrorCode::ValidationFailed, message)
    }

    pub fn invalid_unit(message: impl Into<String>) -> Self {
        Self::new(ErrorCode::InvalidUnit, message)
    }

    pub fn not_found(message: impl Into<String>) -> Self {
        Self::new(ErrorCode::ValidationFailed, message)
    }

    pub fn permission_denied(message: impl Into<String>) -> Self {
        Self::new(ErrorCode::PermissionDenied, message)
    }

    pub fn internal(message: impl Into<String>) -> Self {
        Self::new(ErrorCode::InternalError, message)
    }

    pub fn with_cause(mut self, cause: impl Into<String>) -> Self {
        self.cause = Some(cause.into());
        self
    }

    /// 日志用完整诊断信息（含内部原因），不会返回给客户端。
    pub fn diagnostic(&self) -> String {
        match &self.cause {
            Some(cause) => format!("{}: {} ({cause})", self.code, self.message),
            None => format!("{}: {}", self.code, self.message),
        }
    }
}

impl From<rusqlite::Error> for AppError {
    fn from(error: rusqlite::Error) -> Self {
        Self::internal("数据库操作失败").with_cause(error.to_string())
    }
}

impl From<std::io::Error> for AppError {
    fn from(error: std::io::Error) -> Self {
        Self::internal("文件读写失败").with_cause(error.to_string())
    }
}

impl From<serde_json::Error> for AppError {
    fn from(error: serde_json::Error) -> Self {
        Self::validation(vec!["json".to_string()], "JSON 解析失败")
            .with_cause(error.to_string())
    }
}
