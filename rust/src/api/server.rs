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
use crate::services::task_queue::TaskQueue;
use crate::util::logging::{self, set_trace_id};
use crate::util::time::new_trace_id;
use log::info;
use std::fs;
use std::net::SocketAddr;
use std::sync::Arc;
use tokio::sync::watch;

/// 启动服务；Ctrl+C 后停止工作线程、WAL checkpoint、返回。
pub async fn run(config_path: Option<String>) -> Result<(), AppError> {
    let config = Config::load(config_path.as_deref())?;
    logging::init_logging();
    let trace_id = new_trace_id("run");
    set_trace_id(&trace_id);

    fs::create_dir_all(config.attachments_dir()).map_err(AppError::from)?;
    let database = Arc::new(Database::open(&config.database, &config.base_dir)?);
    let applied = migrations::migrate(&database)?;
    info!(
        "数据库就绪: path={} schema={} applied={}",
        config.database.path,
        applied.len(),
        applied.len()
    );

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
    let listener = tokio::net::TcpListener::bind(address).await.map_err(|error| {
        AppError::new(ErrorCode::InternalError, "HTTP 监听失败").with_cause(error.to_string())
    })?;
    info!("pq-server 监听 http://{address} (base /api/v1)");

    let (shutdown_tx, shutdown_rx) = watch::channel(false);
    let worker = tokio::spawn(queue.run(shutdown_rx));
    let shutdown = async move {
        let _ = tokio::signal::ctrl_c().await;
        let _ = shutdown_tx.send(true);
    };

    axum::serve(listener, app)
        .with_graceful_shutdown(shutdown)
        .await
        .map_err(|error| {
            AppError::new(ErrorCode::InternalError, "HTTP 服务异常").with_cause(error.to_string())
        })?;

    let _ = worker.await;
    database.with_write(|connection| {
        connection.execute_batch("PRAGMA wal_checkpoint(TRUNCATE);")?;
        Ok(())
    })?;
    info!("pq-server 已关闭，WAL 已落盘");
    Ok(())
}
