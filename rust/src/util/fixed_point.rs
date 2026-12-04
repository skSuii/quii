//! 定点数基础运算：禁止浮点累加金额，统一四舍五入（half away from zero）。

/// 最大小数标度，超过该精度不再保留额外位数。
pub const MAX_SCALE: u32 = 9;

/// 10^scale，溢出返回 `None`。
pub fn pow10(scale: u32) -> Option<i64> {
    if scale > 18 {
        return None;
    }
    10_i64.checked_pow(scale)
}

/// 半远离零取整除法（除数必须为正）。
pub fn div_round_half_up(numerator: i64, denominator: i64) -> Option<i64> {
    if denominator <= 0 {
        return None;
    }
    let quotient = numerator.checked_div(denominator)?;
    let remainder = numerator.checked_rem(denominator)?;
    let threshold = denominator / 2 + denominator % 2;
    if remainder >= threshold {
        quotient.checked_add(1)
    } else if remainder <= -threshold {
        quotient.checked_sub(1)
    } else {
        Some(quotient)
    }
}

/// 把定点整数从 `from` 标度换算到 `to` 标度，按统一规则舍入。
pub fn rescale(scaled: i64, from: u32, to: u32) -> Option<i64> {
    if from == to {
        return Some(scaled);
    }
    if to > from {
        scaled.checked_mul(pow10(to - from)?)
    } else {
        div_round_half_up(scaled, pow10(from - to)?)
    }
}

/// i128 版本的半远离零取整除法，用于乘法中间值。
pub fn div_round_half_up_i128(numerator: i128, denominator: i128) -> Option<i128> {
    if denominator <= 0 {
        return None;
    }
    let quotient = numerator.checked_div(denominator)?;
    let remainder = numerator.checked_rem(denominator)?;
    let threshold = denominator / 2 + denominator % 2;
    if remainder >= threshold {
        quotient.checked_add(1)
    } else if remainder <= -threshold {
        quotient.checked_sub(1)
    } else {
        Some(quotient)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rescale_rounds_half_away_from_zero() {
        assert_eq!(rescale(1_234, 3, 2), Some(123));
        assert_eq!(rescale(1_235, 3, 2), Some(124));
        assert_eq!(rescale(-1_235, 3, 2), Some(-124));
        assert_eq!(rescale(123, 2, 4), Some(12_300));
        // 除数为 1 时 remainder=0 不能被当作半值
        assert_eq!(div_round_half_up(15_000, 1), Some(15_000));
        assert_eq!(div_round_half_up(-15_000, 1), Some(-15_000));
    }

    #[test]
    fn pow10_overflow_returns_none() {
        assert_eq!(pow10(2), Some(100));
        assert_eq!(pow10(19), None);
    }
}
