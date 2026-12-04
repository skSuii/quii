//! HTTP 服务共享状态：配置、写/读连接、令牌服务、任务队列与限流器。

use crate::auth::token_service::TokenService;
use crate::config::Config;
use crate::db::connection::Database;
use crate::services::task_queue::TaskQueue;
use std::collections::HashMap;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

#[derive(Clone)]
pub struct AppState {
    pub inner: Arc<AppStateInner>,
}

pub struct AppStateInner {
    pub config: Config,
    pub database: Arc<Database>,
    pub tokens: Arc<TokenService>,
    pub queue: Arc<TaskQueue>,
    pub rate_limiter: RateLimiter,
    pub boot_trace_id: String,
}

impl AppState {
    pub fn new(
        config: Config,
        database: Arc<Database>,
        tokens: Arc<TokenService>,
        queue: Arc<TaskQueue>,
        boot_trace_id: String,
    ) -> Self {
        Self {
            inner: Arc::new(AppStateInner {
                config,
                database,
                tokens,
                queue,
                rate_limiter: RateLimiter::new(60, Duration::from_secs(60)),
                boot_trace_id,
            }),
        }
    }

    pub fn trace_id(&self) -> &str {
        &self.inner.boot_trace_id
    }
}

/// 简单滑动窗口限流：按 IP 计数，超限返回 RATE_LIMITED。
pub struct RateLimiter {
    hits: Mutex<HashMap<String, (u64, Instant)>>,
    max: u64,
    window: Duration,
}

impl RateLimiter {
    pub fn new(max: u64, window: Duration) -> Self {
        Self {
            hits: Mutex::new(HashMap::new()),
            max,
            window,
        }
    }

    pub fn allow(&self, key: &str) -> bool {
        let Ok(mut hits) = self.hits.lock() else {
            return false;
        };
        let now = Instant::now();
        let entry = hits.entry(key.to_string()).or_insert((0, now));
        if now.duration_since(entry.1) >= self.window {
            *entry = (0, now);
        }
        entry.0 += 1;
        entry.0 <= self.max
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rate_limiter_counts_within_window() {
        let limiter = RateLimiter::new(2, Duration::from_secs(60));
        assert!(limiter.allow("127.0.0.1"));
        assert!(limiter.allow("127.0.0.1"));
        assert!(!limiter.allow("127.0.0.1"));
    }
}
