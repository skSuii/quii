//! 面向 Dart（flutter_rust_bridge）的底层框架入口。
//!
//! 客户端只通过这些函数访问底层能力，不接触 SQL / 文件路径 / 内部异常。

use crate::api::dto::{
    BootstrapResult, ConfigInfo, CreateInquiryRequest, HealthResult, InquiryDetail, InquirySummary,
};
use crate::api::request_context::RequestContext;
use crate::config::Config;
use crate::db::connection::Database;
use crate::db::migrations;
use crate::db::repositories::inquiry_repository::NewInquiry;
use crate::services::audit_service::AuditContext;
use crate::services::inquiry_service::InquiryService;
use crate::error::AppError;
use crate::util::logging::{self, set_trace_id};
use crate::util::time::{new_trace_id, now_iso8601};
use log::{info, warn};
use std::fmt;
use std::fs;
use std::sync::OnceLock;

pub const APP_VERSION: &str = env!("CARGO_PKG_VERSION");

const SOURCE_CHANNELS: &[&str] = &["manual", "chat_export", "image", "email", "android"];
const SOURCE_TAGS: &[&str] = &["open", "synthetic", "enterprise_authorized"];
const MAX_RAW_REQUEST_CHARS: usize = 10_000;

struct BridgeRuntime {
    config: Config,
    database: Database,
    trace_id: String,
}

static APP_STATE: OnceLock<BridgeRuntime> = OnceLock::new();

/// 跨桥接边界的错误：只有稳定错误码、用户消息与字段列表。
#[derive(Debug, Clone)]
pub struct BridgeError {
    pub code: String,
    pub message: String,
    pub fields: Vec<String>,
}

impl From<AppError> for BridgeError {
    fn from(error: AppError) -> Self {
        Self {
            code: error.code.as_str().to_string(),
            message: error.message,
            fields: error.fields,
        }
    }
}

impl fmt::Display for BridgeError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}: {}", self.code, self.message)
    }
}

impl std::error::Error for BridgeError {}

fn state() -> Result<&'static BridgeRuntime, BridgeError> {
    APP_STATE
        .get()
        .ok_or_else(|| BridgeError::from(AppError::internal("底层服务尚未初始化，请先调用 bootstrap")))
}

fn bootstrap_result(state: &BridgeRuntime, applied: i32) -> BootstrapResult {
    BootstrapResult {
        app_version: APP_VERSION.to_string(),
        schema_version: migrations::current_version(&state.database).unwrap_or(0),
        database_path: state.config.database_path().to_string_lossy().to_string(),
        loaded_from_default: state.config.loaded_from_default,
        migrations_applied: applied,
        trace_id: state.trace_id.clone(),
    }
}

/// 启动底层框架：日志 → 配置校验 → 目录准备 → DB 连接 → 版本化迁移。
/// 可重复调用，已初始化时直接返回当前状态。
pub fn bootstrap(config_path: Option<String>) -> Result<BootstrapResult, BridgeError> {
    // 时序与设计文档 §6.1 一致：先校验配置，再初始化日志与 trace_id。
    let config = Config::load(config_path.as_deref())?;
    logging::init_logging(Some(config.resolve_path("data/logs")))?;
    let context = RequestContext::system();
    set_trace_id(&context.trace_id);

    if let Some(state) = APP_STATE.get() {
        return Ok(bootstrap_result(state, 0));
    }

    if !config.model.enabled {
        warn!("模型调用已关闭，全部走本机降级");
    }
    fs::create_dir_all(config.attachments_dir()).map_err(AppError::from)?;
    let database = Database::open(&config.database, &config.base_dir)?;
    let backup_dir = config.resolve_path(&config.backup.dir);
    let migration = migrations::migrate(&database, Some(&backup_dir))?;
    info!(
        "底层框架启动完成: db={} schema={} applied={}",
        config.database.path,
        migrations::current_version(&database)?,
        migration.applied.len()
    );
    if let Some(integrity) = &migration.integrity {
        info!("迁移后数据完整性: {}", integrity.summary());
        for warning in integrity.warnings() {
            warn!(
                "数据完整性告警: {} ({})",
                warning.name, warning.violations
            );
        }
    }

    let state = APP_STATE.get_or_init(|| BridgeRuntime {
        config,
        database,
        trace_id: context.trace_id.clone(),
    });
    Ok(bootstrap_result(state, migration.applied.len() as i32))
}

/// 健康检查：客户端启动时可据此判断底层是否可用。
pub fn health() -> Result<HealthResult, BridgeError> {
    let state = state()?;
    Ok(HealthResult {
        ok: true,
        app_version: APP_VERSION.to_string(),
        schema_version: migrations::current_version(&state.database)?,
        trace_id: new_trace_id("health"),
    })
}

/// 当前生效配置的可公开摘要（不含密钥、证书路径）。
pub fn config_info() -> Result<ConfigInfo, BridgeError> {
    let state = state()?;
    Ok(ConfigInfo {
        host: state.config.server.host.clone(),
        port: state.config.server.port,
        database_path: state.config.database_path().to_string_lossy().to_string(),
        attachments_dir: state.config.attachments_dir().to_string_lossy().to_string(),
        worker_threads: state.config.worker.threads as i32,
        model_enabled: state.config.model.enabled,
        loaded_from_default: state.config.loaded_from_default,
    })
}

/// 创建询价任务（阶段 0 的最小写闭环，字段确认与状态机后续接入）。
pub fn create_inquiry(request: CreateInquiryRequest) -> Result<i64, BridgeError> {
    let state = state()?;
    let channel = request.source_channel.trim().to_ascii_lowercase();
    if !SOURCE_CHANNELS.contains(&channel.as_str()) {
        return Err(AppError::validation(
            vec!["sourceChannel".to_string()],
            "来源渠道必须是 manual/chat_export/image/email/android",
        )
        .into());
    }
    let tag = request
        .source_tag
        .unwrap_or_else(|| "open".to_string())
        .trim()
        .to_ascii_lowercase();
    if !SOURCE_TAGS.contains(&tag.as_str()) {
        return Err(AppError::validation(
            vec!["sourceTag".to_string()],
            "数据分级必须是 open/synthetic/enterprise_authorized",
        )
        .into());
    }
    let raw_request = request
        .raw_request
        .map(|text| text.trim().to_string())
        .filter(|text| !text.is_empty());
    if raw_request.as_ref().is_some_and(|text| text.chars().count() > MAX_RAW_REQUEST_CHARS) {
        return Err(AppError::validation(
            vec!["rawRequest".to_string()],
            "原始需求文本过长",
        )
        .into());
    }

    let trace_id = new_trace_id("run");
    set_trace_id(&trace_id);
    let now = now_iso8601();
    let input = NewInquiry {
        customer_id: request.customer_id,
        source_channel: channel,
        owner_id: request.owner_id,
        raw_request,
        source_tag: tag,
    };

    let id = InquiryService::new(&state.database)
        .create(&input, &AuditContext::with_trace(trace_id.clone()), &now)?;
    info!("创建询价任务 id={id} trace_id={trace_id}");
    Ok(id)
}

pub fn list_inquiries(limit: i32) -> Result<Vec<InquirySummary>, BridgeError> {
    let state = state()?;
    let limit = limit.clamp(1, 100);
    let rows = InquiryService::new(&state.database).list(limit)?;
    Ok(rows.into_iter().map(Into::into).collect())
}

pub fn get_inquiry(id: i64) -> Result<Option<InquiryDetail>, BridgeError> {
    let state = state()?;
    Ok(InquiryService::new(&state.database)
        .get(id)?
        .map(Into::into))
}

/// 设置原生窗口标题（Windows 标题栏）。
pub fn set_window_title(title: String) -> bool {
    crate::platform::set_title(&title)
}

/// 同步原生标题栏配色（Windows 标题栏）。
///
/// 颜色为 0xAARRGGBB；返回原生窗口是否接受了设置。
pub fn set_window_caption_style(
    dark_mode: bool,
    caption_argb: u32,
    text_argb: u32,
    border_argb: u32,
) -> bool {
    crate::platform::set_caption_style(dark_mode, caption_argb, text_argb, border_argb)
}
