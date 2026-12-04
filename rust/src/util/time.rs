//! 时间与 trace_id 生成。时间统一 ISO 8601 UTC（毫秒精度）。

use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

/// 当前 UTC 时间，如 `2026-11-23T09:30:00.123Z`。
pub fn now_iso8601() -> String {
    format_instant(SystemTime::now())
}

/// 从当前时刻向后 `seconds` 秒的 ISO 8601 时间（用于登录锁定等）。
pub fn iso8601_after_secs(seconds: u64) -> String {
    format_instant(SystemTime::now() + Duration::from_secs(seconds))
}

/// 当前时刻之前 `milliseconds` 毫秒的 ISO 8601 时间（用于心跳超时判定）。
pub fn iso8601_millis_ago(milliseconds: u64) -> String {
    let now = SystemTime::now();
    let instant = now
        .checked_sub(Duration::from_millis(milliseconds))
        .unwrap_or(now);
    format_instant(instant)
}

fn format_instant(instant: SystemTime) -> String {
    let duration = instant.duration_since(UNIX_EPOCH).unwrap_or_default();
    let seconds = duration.as_secs() as i64;
    let millis = duration.subsec_millis();
    let days = seconds.div_euclid(86_400);
    let of_day = seconds.rem_euclid(86_400);
    let (year, month, day) = civil_from_days(days);
    format!(
        "{year:04}-{month:02}-{day:02}T{:02}:{:02}:{:02}.{millis:03}Z",
        of_day / 3600,
        (of_day % 3600) / 60,
        of_day % 60
    )
}

/// 生成形如 `run_20261123_0001` 的 trace_id（与 task_run.trace_id 对应）。
pub fn new_trace_id(prefix: &str) -> String {
    static SEQUENCE: AtomicU64 = AtomicU64::new(0);
    let days = (SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs() as i64)
        .div_euclid(86_400);
    let (year, month, day) = civil_from_days(days);
    let sequence = SEQUENCE.fetch_add(1, Ordering::Relaxed) % 10_000;
    format!("{prefix}_{year:04}{month:02}{day:02}_{sequence:04}")
}

/// 1970-01-01 起的天数 → 公历年月日（Howard Hinnant 算法）。
fn civil_from_days(days: i64) -> (i64, i64, i64) {
    let z = days + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365;
    let year = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let day = doy - (153 * mp + 2) / 5 + 1;
    let month = mp + if mp < 10 { 3 } else { -9 };
    (year + i64::from(month <= 2), month, day)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn epoch_is_1970_01_01() {
        assert_eq!(civil_from_days(0), (1970, 1, 1));
        assert_eq!(civil_from_days(1), (1970, 1, 2));
    }

    #[test]
    fn trace_id_has_expected_prefix_shape() {
        let id = new_trace_id("run");
        assert!(id.starts_with("run_20"));
        assert_eq!(id.len(), "run_20260101_0001".len());
    }
}
