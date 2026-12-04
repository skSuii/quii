//! 十进制字符串 ↔ 定点整数。内部一律 `i64 scaled + scale`，禁止浮点。

use crate::error::AppError;
use crate::util::fixed_point::{
    div_round_half_up, div_round_half_up_i128, pow10, rescale, MAX_SCALE,
};
use serde::{Deserialize, Deserializer, Serialize, Serializer};
use std::fmt;
use std::str::FromStr;

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct Decimal {
    scaled: i64,
    scale: u32,
}

impl Decimal {
    pub const ZERO: Self = Self { scaled: 0, scale: 0 };

    pub fn from_scaled(scaled: i64, scale: u32) -> Self {
        Self { scaled, scale }
    }

    pub fn scaled(&self) -> i64 {
        self.scaled
    }

    pub fn scale(&self) -> u32 {
        self.scale
    }

    /// 解析十进制字符串（如 `"2.0"`、`"-221.10"`），拒绝指数与多余字符。
    pub fn parse(input: &str) -> Result<Self, AppError> {
        let invalid = || AppError::validation(vec!["decimal".to_string()], "十进制格式非法");
        let raw = input.trim();
        if raw.is_empty() {
            return Err(invalid());
        }
        let (negative, body) = match raw.as_bytes()[0] {
            b'+' => (false, &raw[1..]),
            b'-' => (true, &raw[1..]),
            _ => (false, raw),
        };
        if body.is_empty() {
            return Err(invalid());
        }
        let (integer, fraction) = match body.split_once('.') {
            Some((left, right)) => (left, right),
            None => (body, ""),
        };
        if integer.is_empty() && fraction.is_empty() {
            return Err(invalid());
        }
        if !integer.bytes().all(|b| b.is_ascii_digit())
            || !fraction.bytes().all(|b| b.is_ascii_digit())
            || fraction.len() > MAX_SCALE as usize
        {
            return Err(invalid());
        }

        let scale = fraction.len() as u32;
        let factor = i64::from(pow10(scale).ok_or_else(invalid)?);
        let integer_value = if integer.is_empty() {
            0
        } else {
            integer.parse::<i64>().map_err(|_| invalid())?
        };
        let fraction_value = if fraction.is_empty() {
            0
        } else {
            fraction.parse::<i64>().map_err(|_| invalid())?
        };
        let scaled = integer_value
            .checked_mul(factor)
            .and_then(|value| value.checked_add(fraction_value))
            .ok_or_else(invalid)?;
        Ok(Self::from_scaled(if negative { -scaled } else { scaled }, scale))
    }

    pub fn to_decimal_string(&self) -> String {
        if self.scale == 0 {
            return self.scaled.to_string();
        }
        let sign = if self.scaled < 0 { "-" } else { "" };
        let absolute = self.scaled.unsigned_abs();
        let factor = pow10(self.scale).unwrap_or(1) as u64;
        let integer = absolute / factor;
        let fraction = absolute % factor;
        format!(
            "{}{}.{:0width$}",
            sign,
            integer,
            fraction,
            width = self.scale as usize
        )
    }

    /// 换算到「分」（scale=2）的定点整数。
    pub fn to_minor(&self) -> Option<i64> {
        rescale(self.scaled, self.scale, 2)
    }

    pub fn checked_add(&self, rhs: &Self) -> Option<Self> {
        let scale = self.scale.max(rhs.scale);
        let left = rescale(self.scaled, self.scale, scale)?;
        let right = rescale(rhs.scaled, rhs.scale, scale)?;
        Some(Self::from_scaled(left.checked_add(right)?, scale))
    }

    pub fn checked_sub(&self, rhs: &Self) -> Option<Self> {
        let scale = self.scale.max(rhs.scale);
        let left = rescale(self.scaled, self.scale, scale)?;
        let right = rescale(rhs.scaled, rhs.scale, scale)?;
        Some(Self::from_scaled(left.checked_sub(right)?, scale))
    }

    pub fn checked_neg(&self) -> Option<Self> {
        Some(Self::from_scaled(self.scaled.checked_neg()?, self.scale))
    }

    pub fn checked_mul_int(&self, factor: i64) -> Option<Self> {
        Some(Self::from_scaled(self.scaled.checked_mul(factor)?, self.scale))
    }

    pub fn checked_div_int(&self, divisor: i64) -> Option<Self> {
        Some(Self::from_scaled(
            div_round_half_up(self.scaled, divisor)?,
            self.scale,
        ))
    }

    /// 乘法保留至多 `MAX_SCALE` 位小数，中间值用 i128 防溢出。
    pub fn checked_mul(&self, rhs: &Self) -> Option<Self> {
        let total_scale = self.scale + rhs.scale;
        let target = total_scale.min(MAX_SCALE);
        let value = i128::from(self.scaled) * i128::from(rhs.scaled);
        let scaled = if total_scale == target {
            i64::try_from(value).ok()?
        } else {
            let factor = 10_i128.checked_pow(total_scale - target)?;
            i64::try_from(div_round_half_up_i128(value, factor)?).ok()?
        };
        Some(Self::from_scaled(scaled, target))
    }

    /// 除法结果固定保留 `MAX_SCALE` 位小数。
    pub fn checked_div(&self, rhs: &Self) -> Option<Self> {
        if rhs.scaled == 0 {
            return None;
        }
        let numerator = i128::from(self.scaled) * 10_i128.pow(MAX_SCALE + rhs.scale);
        let denominator = i128::from(rhs.scaled) * 10_i128.pow(self.scale);
        let scaled = i64::try_from(div_round_half_up_i128(numerator, denominator)?).ok()?;
        Some(Self::from_scaled(scaled, MAX_SCALE))
    }
}

impl FromStr for Decimal {
    type Err = AppError;

    fn from_str(value: &str) -> Result<Self, Self::Err> {
        Self::parse(value)
    }
}

impl fmt::Display for Decimal {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.to_decimal_string())
    }
}

impl Serialize for Decimal {
    fn serialize<S: Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        serializer.serialize_str(&self.to_decimal_string())
    }
}

impl<'de> Deserialize<'de> for Decimal {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        let text = String::deserialize(deserializer)?;
        Self::parse(&text).map_err(serde::de::Error::custom)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_and_format() {
        let value = Decimal::parse("-001.10").unwrap();
        assert_eq!(value.scaled(), -110);
        assert_eq!(value.scale(), 2);
        assert_eq!(value.to_string(), "-1.10");
        assert_eq!(Decimal::parse("2").unwrap().to_string(), "2");
    }

    #[test]
    fn rejects_invalid_input() {
        assert!(Decimal::parse("").is_err());
        assert!(Decimal::parse("1.2.3").is_err());
        assert!(Decimal::parse("1e3").is_err());
        assert!(Decimal::parse("1.2345678901").is_err());
    }

    #[test]
    fn arithmetic_uses_fixed_point() {
        let a = Decimal::parse("1.25").unwrap();
        let b = Decimal::parse("2.5").unwrap();
        assert_eq!(a.checked_add(&b).unwrap().to_string(), "3.75");
        assert_eq!(b.checked_sub(&a).unwrap().to_string(), "1.25");
        assert_eq!(a.checked_mul(&b).unwrap().to_string(), "3.125");
        // 除以整数保持原标度，2.5 / 2 在 1 位小数下按 half-up 得 1.3
        assert_eq!(b.checked_div_int(2).unwrap().to_string(), "1.3");
        // 需要保留精度时用 checked_div（固定 MAX_SCALE 位）
        assert_eq!(b.checked_div(&Decimal::parse("2").unwrap()).unwrap().to_string(), "1.250000000");
    }

    #[test]
    fn json_is_decimal_string() {
        let value = Decimal::parse("2.50").unwrap();
        let json = serde_json::to_string(&value).unwrap();
        assert_eq!(json, "\"2.50\"");
        assert_eq!(serde_json::from_str::<Decimal>(&json).unwrap(), value);
    }
}
