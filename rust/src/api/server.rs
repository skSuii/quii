//! axum 服务封装：配置 → 日志 → DB 迁移 → 服务装配 → 监听 → 优雅关闭。

use crate::api::router;
use crate::api::state::AppState;
use crate::auth::token_service::TokenService;
use crate::config::Config;
use crate::db::connection::Database;
use crate::db::migrations;
use crate::error::{AppError, ErrorCode};
use crate::services::llm_service::LlmService;
use crate::model_adapters::adapters_factory::AdaptersFactory;
use crate::services::auth_service::AuthService;
use crate::services::maintenance::Maintenance;
use crate::services::task_queue::TaskQueue;
use crate::util::logging::{self, set_trace_id};
use crate::util::time::new_trace_id;
use axum_server::tls_rustls::RustlsConfig;
use axum_server::Handle;
use log::{info, warn};
use std::fs;
use std::net::SocketAddr;
use std::path::Path;
use std::sync::Arc;
use std::time::Duration;
use tokio::sync::watch;

/// 启动失败：退出码对应详细设计01 §6.1 的启动步骤。
#[derive(Debug)]
pub struct StartupError {
    pub exit_code: u8,
    pub error: AppError,
}

impl StartupError {
    fn new(exit_code: u8, error: AppError) -> Self {
        Self { exit_code, error }
    }
}

impl From<AppError> for StartupError {
    fn from(error: AppError) -> Self {
        Self::new(1, error)
    }
}

/// 启动服务；Ctrl+C 后停止工作线程、WAL checkpoint、返回。
pub async fn run(config_path: Option<String>) -> Result<(), StartupError> {
    let config = Config::load(config_path.as_deref()).map_err(|error| StartupError::new(2, error))?;
    logging::init_logging(Some(config.resolve_path("data/logs")))
        .map_err(|error| StartupError::new(3, error))?;
    let trace_id = new_trace_id("run");
    set_trace_id(&trace_id);

    fs::create_dir_all(config.attachments_dir())
        .map_err(AppError::from)
        .map_err(|error| StartupError::new(4, error))?;
    let database = Arc::new(
        Database::open(&config.database, &config.base_dir)
            .map_err(|error| StartupError::new(4, error))?,
    );
    let backup_dir = config.resolve_path(&config.backup.dir);
    let migration = migrations::migrate(&database, Some(&backup_dir)).map_err(|error| {
        if error.code == ErrorCode::ConflictVersion {
            StartupError::new(5, error)
        } else {
            StartupError::new(6, error)
        }
    })?;
    info!(
        "数据库就绪: path={} schema={} applied={} backup={}",
        config.database.path,
        migrations::current_version(&database)?,
        migration.applied.len(),
        migration
            .backup_path
            .as_ref()
            .map(|path| path.display().to_string())
            .unwrap_or_else(|| "-".to_string())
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

    let tokens = Arc::new(TokenService::from_config(config.security.token_ttl_min));
    AuthService::new(&database, &tokens, &config).ensure_bootstrap_admin()?;

    let adapters = AdaptersFactory::from_config(&config);
    info!("模型适配器: {}", adapters.health_summary());

    let queue = Arc::new(TaskQueue::new(
        Arc::clone(&database),
        config.worker.clone(),
        Arc::new(LlmService::new(config.model.local_primary_path.clone())),
    ));
    let recovered = queue.recover_stale()?;
    info!("启动任务恢复: {recovered} 条");

    let state = AppState::new(
        config.clone(),
        Arc::clone(&database),
        Arc::clone(&tokens),
        Arc::clone(&queue),
        trace_id,
    );
    let app = router::build(state);

    let host = config.server.host.parse::<std::net::IpAddr>().map_err(|error| {
        AppError::validation(vec!["server.host".to_string()], "server.host 不是合法 IP")
            .with_cause(error.to_string())
    })?;
    let address = SocketAddr::new(host, config.server.port);
    let (shutdown_tx, shutdown_rx) = watch::channel(false);
    let worker = tokio::spawn(queue.run(shutdown_rx));
    let maintenance = Arc::new(Maintenance::new(Arc::clone(&database), &config));
    let maintenance_worker = tokio::spawn(maintenance.run(shutdown_tx.subscribe()));

    // Ctrl+C：先让工作线程停止，再给在途 HTTP 请求 30 秒收尾。
    let handle = Handle::new();
    let worker_stop = shutdown_tx.clone();
    let http_stop = handle.clone();
    tokio::spawn(async move {
        let _ = tokio::signal::ctrl_c().await;
        let _ = worker_stop.send(true);
        http_stop.graceful_shutdown(Some(Duration::from_secs(30)));
    });

    let make_service = app.into_make_service();
    let tls_cert = config
        .server
        .tls_cert
        .as_deref()
        .map(str::trim)
        .filter(|value| !value.is_empty());
    let tls_key = config
        .server
        .tls_key
        .as_deref()
        .map(str::trim)
        .filter(|value| !value.is_empty());
    let serve_error = |error: std::io::Error| {
        AppError::new(ErrorCode::InternalError, "HTTP 服务异常").with_cause(error.to_string())
    };

    if let (Some(cert), Some(key)) = (tls_cert, tls_key) {
        let tls = tls_config(&config.resolve_path(cert), &config.resolve_path(key)).await?;
        info!("pq-server 监听 https://{address} (TLS 1.2+，base /api/v1)");
        axum_server::bind_rustls(address, tls)
            .first_request_timeout(Duration::from_millis(config.server.request_timeout_ms))
            .handle(handle)
            .serve(make_service)
            .await
            .map_err(serve_error)?;
    } else {
        warn!("未配置 server.tls_cert / server.tls_key：以明文 HTTP 启动，仅限本机开发，禁止暴露到局域网或公网");
        info!("pq-server 监听 http://{address} (base /api/v1)");
        axum_server::bind(address)
            .first_request_timeout(Duration::from_millis(config.server.request_timeout_ms))
            .handle(handle)
            .serve(make_service)
            .await
            .map_err(serve_error)?;
    }

    let _ = shutdown_tx.send(true);
    let _ = worker.await;
    let _ = maintenance_worker.await;
    database.with_write(|connection| {
        connection.execute_batch("PRAGMA wal_checkpoint(TRUNCATE);")?;
        Ok(())
    })?;
    info!("pq-server 已关闭，WAL 已落盘");
    Ok(())
}

/// 加载 PEM 证书与私钥。口令只从环境变量 `PQ_TLS_KEY_PASSWORD` 读取，不进配置/仓库。
async fn tls_config(cert_path: &Path, key_path: &Path) -> Result<RustlsConfig, AppError> {
    for (field, path) in [
        ("server.tls_cert", cert_path),
        ("server.tls_key", key_path),
    ] {
        if !path.is_file() {
            return Err(AppError::validation(
                vec![field.to_string()],
                format!("TLS 文件不存在: {}", path.display()),
            ));
        }
    }
    let password = std::env::var("PQ_TLS_KEY_PASSWORD").ok();
    let result = match password.as_deref().filter(|value| !value.is_empty()) {
        Some(password) => {
            RustlsConfig::from_pem_file_with_password(cert_path, key_path, password).await
        }
        None => RustlsConfig::from_pem_file(cert_path, key_path).await,
    };
    result.map_err(|error| {
        AppError::validation(
            vec!["server.tls_cert".to_string(), "server.tls_key".to_string()],
            "TLS 证书或私钥加载失败",
        )
        .with_cause(error.to_string())
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn tls_config_reports_missing_certificate() {
        let error = tls_config(
            Path::new("definitely-missing-cert.pem"),
            Path::new("definitely-missing-key.pem"),
        )
        .await
        .unwrap_err();
        assert!(error.fields.iter().any(|field| field == "server.tls_cert"));
    }
}
