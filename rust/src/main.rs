//! pq-server 入口：配置→日志→DB 迁移→服务装配→HTTP 监听→优雅关闭。

use rust_lib_quote::api::server;
use std::process::ExitCode;

#[tokio::main]
async fn main() -> ExitCode {
    let config_path = std::env::args().nth(1);
    match server::run(config_path).await {
        Ok(()) => ExitCode::SUCCESS,
        Err(failure) => {
            eprintln!("pq-server 启动失败: {}", failure.error.diagnostic());
            ExitCode::from(failure.exit_code)
        }
    }
}
