//! 配置加载与校验（对应「详细设计01-总体架构 §5.2 配置结构」）。
//!
//! 配置文件默认位于工作目录 `config/server.json`；文件不存在时使用默认值，
//! 便于阶段 0 零配置启动。密钥、证书不进入客户端与仓库。

use crate::error::AppError;
use serde::{Deserialize, Serialize};
use std::fs;
use std::path::{Path, PathBuf};

pub const DEFAULT_CONFIG_PATH: &str = "config/server.json";

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default, rename_all = "snake_case")]
pub struct Config {
    pub server: ServerConfig,
    pub worker: WorkerConfig,
    pub database: DatabaseConfig,
    pub storage: StorageConfig,
    pub model: ModelConfig,
    pub ocr: OcrConfig,
    pub search: SearchConfig,
    pub security: SecurityConfig,
    pub backup: BackupConfig,
    /// 工作目录（配置中的相对路径据此解析），不参与序列化。
    #[serde(skip)]
    pub base_dir: PathBuf,
    /// 是否使用了内置默认配置，不参与序列化。
    #[serde(skip)]
    pub loaded_from_default: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub struct ServerConfig {
    pub host: String,
    pub port: u16,
    pub tls_cert: Option<String>,
    pub tls_key: Option<String>,
    pub http_threads: usize,
    pub request_timeout_ms: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub struct WorkerConfig {
    pub threads: usize,
    pub max_attempts: u32,
    pub heartbeat_ms: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub struct DatabaseConfig {
    pub path: String,
    pub read_connections: usize,
    pub busy_timeout_ms: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub struct StorageConfig {
    pub attachments_dir: String,
    pub thumb_dir: String,
    pub max_upload_mb: u64,
    pub allowed_ext: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub struct ModelConfig {
    pub enabled: bool,
    pub primary: String,
    pub backup: Option<String>,
    pub timeout_ms: u64,
    pub daily_limit: u32,
    pub monthly_limit: u32,
    pub upload_masked_only: bool,
    /// 本地主模型 GGUF 路径（云端优先、本地后备；本地未配置时走降级）。
    #[serde(default)]
    pub local_primary_path: Option<String>,
    /// 本地备用模型 GGUF 路径。
    #[serde(default)]
    pub local_backup_path: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub struct OcrConfig {
    pub engine: String,
    pub lang: String,
    pub max_image_side: u32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub struct SearchConfig {
    pub max_candidates: usize,
    pub weights_file: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub struct SecurityConfig {
    pub argon2_mem_kib: u32,
    pub argon2_ops: u32,
    pub token_ttl_min: u64,
    pub max_login_attempts: u32,
    pub lock_minutes: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub struct BackupConfig {
    pub dir: String,
    pub interval_hours: u64,
    pub keep: u32,
}

impl Default for Config {
    fn default() -> Self {
        Self {
            server: ServerConfig {
                host: "127.0.0.1".to_string(),
                port: 8443,
                tls_cert: None,
                tls_key: None,
                http_threads: 8,
                request_timeout_ms: 30_000,
            },
            worker: WorkerConfig {
                threads: 4,
                max_attempts: 3,
                heartbeat_ms: 5_000,
            },
            database: DatabaseConfig {
                path: "data/pricepair.db".to_string(),
                read_connections: 4,
                busy_timeout_ms: 5_000,
            },
            storage: StorageConfig {
                attachments_dir: "data/attachments".to_string(),
                thumb_dir: "data/thumbs".to_string(),
                max_upload_mb: 20,
                allowed_ext: vec![
                    ".png".to_string(),
                    ".jpg".to_string(),
                    ".jpeg".to_string(),
                    ".webp".to_string(),
                ],
            },
            model: ModelConfig {
                enabled: true,
                primary: "qwen-vl".to_string(),
                backup: Some("minicpm-v".to_string()),
                timeout_ms: 15_000,
                daily_limit: 300,
                monthly_limit: 6_000,
                upload_masked_only: true,
                local_primary_path: None,
                local_backup_path: None,
            },
            ocr: OcrConfig {
                engine: "tesseract".to_string(),
                lang: "chi_sim+eng".to_string(),
                max_image_side: 1_600,
            },
            search: SearchConfig {
                max_candidates: 20,
                weights_file: "config/rank_weights.json".to_string(),
            },
            security: SecurityConfig {
                argon2_mem_kib: 65_536,
                argon2_ops: 3,
                token_ttl_min: 480,
                max_login_attempts: 5,
                lock_minutes: 15,
            },
            backup: BackupConfig {
                dir: "backup".to_string(),
                interval_hours: 24,
                keep: 14,
            },
            base_dir: current_dir(),
            loaded_from_default: true,
        }
    }
}

impl Config {
    /// 加载配置。`path` 为 `None` 时尝试默认路径，缺失则用内置默认值；
    /// 显式指定路径但文件缺失时报错。
    pub fn load(path: Option<&str>) -> Result<Self, AppError> {
        let explicit = path.is_some();
        let raw = path.unwrap_or(DEFAULT_CONFIG_PATH);
        let config_path = PathBuf::from(raw);
        let base_dir = base_dir_from(&config_path);

        let (contents, loaded_from_default) = if config_path.is_file() {
            (fs::read_to_string(&config_path).map_err(AppError::from)?, false)
        } else if explicit {
            return Err(AppError::config(format!(
                "配置文件不存在: {}",
                config_path.display()
            )));
        } else {
            (String::new(), true)
        };

        let mut config: Self = if contents.trim().is_empty() {
            Self::default()
        } else {
            serde_json::from_str(&contents).map_err(|e| {
                AppError::config(format!("配置文件 {} 解析失败: {e}", config_path.display()))
            })?
        };

        config.base_dir = base_dir;
        config.loaded_from_default = loaded_from_default;
        config.normalize_with_warnings();
        config.validate()?;
        Ok(config)
    }

    /// 相对路径按配置目录解析，绝对路径原样返回。
    pub fn resolve_path(&self, raw: &str) -> PathBuf {
        let path = PathBuf::from(raw);
        if path.is_absolute() {
            path
        } else {
            self.base_dir.join(path)
        }
    }

    pub fn database_path(&self) -> PathBuf {
        self.resolve_path(&self.database.path)
    }

    pub fn attachments_dir(&self) -> PathBuf {
        self.resolve_path(&self.storage.attachments_dir)
    }

    /// 设计规则表规定「告警并取默认」的项，在校验前归一化。
    fn normalize_with_warnings(&mut self) {
        let defaults = Self::default();
        if !(1..=100).contains(&self.search.max_candidates) {
            eprintln!(
                "[WARN] search.max_candidates={} 超出 1..=100，取默认 {}",
                self.search.max_candidates, defaults.search.max_candidates
            );
            self.search.max_candidates = defaults.search.max_candidates;
        }
        if !(3..=90).contains(&self.backup.keep) {
            eprintln!(
                "[WARN] backup.keep={} 超出 3..=90，取默认 {}",
                self.backup.keep, defaults.backup.keep
            );
            self.backup.keep = defaults.backup.keep;
        }
    }

    /// 启动前配置校验：返回全部违规字段，避免服务带病启动。
    pub fn validate(&self) -> Result<(), AppError> {
        let mut fields = Vec::new();
        let mut problems = Vec::new();

        if !(1024..=65535).contains(&self.server.port) {
            fields.push("server.port".to_string());
            problems.push("端口必须在 1024..=65535".to_string());
        }
        if !(2..=64).contains(&self.server.http_threads) {
            fields.push("server.http_threads".to_string());
            problems.push("http_threads 必须在 2..=64".to_string());
        }
        if self.server.request_timeout_ms == 0 {
            fields.push("server.request_timeout_ms".to_string());
            problems.push("request_timeout_ms 必须大于 0".to_string());
        }
        let tls_cert = self
            .server
            .tls_cert
            .as_deref()
            .map(str::trim)
            .filter(|value| !value.is_empty());
        let tls_key = self
            .server
            .tls_key
            .as_deref()
            .map(str::trim)
            .filter(|value| !value.is_empty());
        if tls_cert.is_some() != tls_key.is_some() {
            fields.push("server.tls_cert".to_string());
            fields.push("server.tls_key".to_string());
            problems.push("证书与私钥必须同时配置；两者都缺省时仅以明文 HTTP 启动（仅限本机开发）".to_string());
        }
        if !(1..=16).contains(&self.worker.threads) || !(1..=5).contains(&self.worker.max_attempts) {
            fields.push("worker.threads".to_string());
            fields.push("worker.max_attempts".to_string());
            problems.push("工作线程数 1..=16、最大重试次数 1..=5".to_string());
        }
        if self.database.path.trim().is_empty() || !(1..=16).contains(&self.database.read_connections) {
            fields.push("database.path".to_string());
            fields.push("database.read_connections".to_string());
            problems.push("数据库路径不能为空且读连接数必须在 1..=16".to_string());
        }
        if !(1..=100).contains(&self.storage.max_upload_mb) || self.storage.allowed_ext.is_empty() {
            fields.push("storage.max_upload_mb".to_string());
            fields.push("storage.allowed_ext".to_string());
            problems.push("上传大小 1..=100MB，允许扩展名不能为空".to_string());
        }
        if !(1000..=60000).contains(&self.model.timeout_ms)
            || self.model.daily_limit > self.model.monthly_limit
        {
            fields.push("model.timeout_ms".to_string());
            fields.push("model.daily_limit".to_string());
            problems.push("模型超时 1000..=60000ms，日限额不能高于月限额".to_string());
        }
        if self.ocr.max_image_side == 0 {
            fields.push("ocr.max_image_side".to_string());
            problems.push("max_image_side 必须大于 0".to_string());
        }
        if self.security.argon2_mem_kib == 0
            || self.security.argon2_ops == 0
            || !(30..=1440).contains(&self.security.token_ttl_min)
            || self.security.max_login_attempts == 0
        {
            fields.push("security".to_string());
            problems.push("安全参数必须大于 0".to_string());
        }
        if self.backup.keep == 0 || self.backup.interval_hours == 0 {
            fields.push("backup".to_string());
            problems.push("备份周期与保留份数必须大于 0".to_string());
        }

        if fields.is_empty() {
            Ok(())
        } else {
            Err(AppError::validation(
                fields,
                format!("配置校验失败: {}", problems.join("；")),
            ))
        }
    }
}

fn current_dir() -> PathBuf {
    std::env::current_dir().unwrap_or_else(|_| PathBuf::from("."))
}

/// 相对路径统一按工作目录解析，与 `data/...` / `config/...` 的设计口径一致。
fn base_dir_from(_config_path: &Path) -> PathBuf {
    current_dir()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn default_config_is_valid() {
        let config = Config::default();
        assert!(config.validate().is_ok());
        assert_eq!(config.server.port, 8443);
    }

    #[test]
    fn resolve_relative_paths_against_base_dir() {
        let mut config = Config::default();
        config.base_dir = PathBuf::from("workspace");
        assert_eq!(
            config.resolve_path("data/pricepair.db"),
            PathBuf::from("workspace/data/pricepair.db")
        );
    }

    #[test]
    fn warning_items_are_clamped_to_defaults() {
        let mut config = Config::default();
        config.search.max_candidates = 500;
        config.backup.keep = 1;
        config.normalize_with_warnings();
        assert_eq!(config.search.max_candidates, 20);
        assert_eq!(config.backup.keep, 14);
        assert!(config.validate().is_ok());
    }

    #[test]
    fn invalid_config_reports_fields() {
        let mut config = Config::default();
        config.server.port = 0;
        config.worker.threads = 0;
        let error = config.validate().unwrap_err();
        assert!(error.fields.iter().any(|f| f == "server.port"));
        assert!(error.fields.iter().any(|f| f == "worker.threads"));
    }

    #[test]
    fn tls_cert_and_key_must_be_configured_together() {
        let mut config = Config::default();
        config.server.tls_cert = Some("certs/cert.pem".to_string());
        let error = config.validate().unwrap_err();
        assert!(error.fields.iter().any(|f| f == "server.tls_cert"));
        assert!(error.fields.iter().any(|f| f == "server.tls_key"));

        config.server.tls_key = Some("certs/key.pem".to_string());
        assert!(config.validate().is_ok());
    }
}
