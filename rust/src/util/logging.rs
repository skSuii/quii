//! 结构化日志初始化（字段口径：ts / level / trace_id / module / message）。
//! 日志中不输出完整令牌、客户电话、模型密钥或 SQL 全文。

use crate::util::time::now_iso8601;
use log::{Level, LevelFilter, Log, Metadata, Record};
use std::cell::RefCell;

thread_local! {
    static TRACE_ID: RefCell<Option<String>> = const { RefCell::new(None) };
}

/// 为当前线程（任务队列工作线程）绑定 trace_id。
pub fn set_trace_id(trace_id: impl Into<String>) {
    TRACE_ID.with(|slot| *slot.borrow_mut() = Some(trace_id.into()));
}

pub fn clear_trace_id() {
    TRACE_ID.with(|slot| *slot.borrow_mut() = None);
}

pub fn current_trace_id() -> Option<String> {
    TRACE_ID.with(|slot| slot.borrow().clone())
}

static LOGGER: StructuredLogger = StructuredLogger {};

struct StructuredLogger {}

impl Log for StructuredLogger {
    fn enabled(&self, metadata: &Metadata<'_>) -> bool {
        metadata.level() <= Level::Info
    }

    fn log(&self, record: &Record<'_>) {
        if !self.enabled(record.metadata()) {
            return;
        }
        let trace = current_trace_id().unwrap_or_else(|| "-".to_string());
        eprintln!(
            "{} {} trace_id={} module={} {}",
            now_iso8601(),
            record.level(),
            trace,
            record.target(),
            record.args()
        );
    }

    fn flush(&self) {}
}

/// 幂等初始化；已设置过 logger 时保持原样。
pub fn init_logging() {
    if log::set_logger(&LOGGER).is_ok() {
        log::set_max_level(LevelFilter::Info);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn trace_id_is_thread_local() {
        set_trace_id("run_test_0001");
        assert_eq!(current_trace_id().as_deref(), Some("run_test_0001"));
        clear_trace_id();
        assert_eq!(current_trace_id(), None);
    }
}
