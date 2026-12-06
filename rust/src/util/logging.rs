//! 结构化日志初始化（字段口径：ts / level / trace_id / module / message）。
//! 同时输出到 stderr 与按日滚动的日志文件；日志中不输出完整令牌、客户电话、
//! 模型密钥或 SQL 全文。

use crate::error::AppError;
use crate::util::time::now_iso8601;
use log::{Level, LevelFilter, Log, Metadata, Record};
use std::cell::RefCell;
use std::fs::{self, File, OpenOptions};
use std::io::Write;
use std::path::PathBuf;
use std::sync::{Mutex, OnceLock};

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
static LOG_DIR: OnceLock<PathBuf> = OnceLock::new();
static LOG_FILE: LogFile = LogFile {
    current: Mutex::new(None),
};

struct StructuredLogger {}

/// 按日期滚动：`quote-YYYY-MM-DD.log`。
struct LogFile {
    current: Mutex<Option<(String, File)>>,
}

impl LogFile {
    fn write_line(&self, date: &str, line: &str) {
        let Some(dir) = LOG_DIR.get() else {
            return;
        };
        let Ok(mut slot) = self.current.lock() else {
            return;
        };
        let needs_open = slot.as_ref().map(|(open_date, _)| open_date != date).unwrap_or(true);
        if needs_open {
            let path = dir.join(format!("quote-{date}.log"));
            match OpenOptions::new().create(true).append(true).open(path) {
                Ok(file) => *slot = Some((date.to_string(), file)),
                Err(_) => return,
            }
        }
        if let Some((_, file)) = slot.as_mut() {
            let _ = writeln!(file, "{line}");
        }
    }
}

impl Log for StructuredLogger {
    fn enabled(&self, metadata: &Metadata<'_>) -> bool {
        metadata.level() <= Level::Info
    }

    fn log(&self, record: &Record<'_>) {
        if !self.enabled(record.metadata()) {
            return;
        }
        let timestamp = now_iso8601();
        let trace = current_trace_id().unwrap_or_else(|| "-".to_string());
        let line = format!(
            "{} {} trace_id={} module={} {}",
            timestamp,
            record.level(),
            trace,
            record.target(),
            record.args()
        );
        eprintln!("{line}");
        let date = timestamp.get(0..10).unwrap_or("unknown");
        LOG_FILE.write_line(date, &line);
    }

    fn flush(&self) {
        if let Ok(mut slot) = LOG_FILE.current.lock() {
            if let Some((_, file)) = slot.as_mut() {
                let _ = file.flush();
            }
        }
    }
}

/// 幂等初始化；`log_dir` 不可写时返回错误（启动退出码 3）。
/// 已设置过 logger 时保持原样，但仍会校验日志目录。
pub fn init_logging(log_dir: Option<PathBuf>) -> Result<(), AppError> {
    if let Some(dir) = log_dir {
        fs::create_dir_all(&dir)?;
        // 以实际写入探测目录可写，避免只读目录在运行期静默丢日志。
        let probe = dir.join(".write-probe");
        fs::write(&probe, b"")?;
        let _ = fs::remove_file(&probe);
        let _ = LOG_DIR.set(dir);
    }
    if log::set_logger(&LOGGER).is_ok() {
        log::set_max_level(LevelFilter::Info);
    }
    Ok(())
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

    #[test]
    fn log_directory_must_be_writable() {
        let dir = std::env::temp_dir().join(format!(
            "quote_logs_{}",
            std::process::id()
        ));
        init_logging(Some(dir.clone())).unwrap();
        assert!(dir.is_dir());
        let _ = std::fs::remove_dir_all(&dir);
    }
}
