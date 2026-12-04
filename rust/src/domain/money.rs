//! 金额：最小货币单位（分）的 i64 整数 + 币种，禁止 f64 累加。

use crate::domain::decimal::Decimal;
use crate::error::AppError;
use crate::util::fixed_point::{div_round_half_up, rescale};
use serde::{Deserialize, Serialize};
use std::fmt;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Money {
    minor: i64,
    currency: String,
    scale: u32,
}

impl Money {
    /// 币种最小单位的标度（人民币为 2 位小数）。
    pub const DEFAULT_SCALE: u32 = 2;

    pub fn from_minor(minor: i64, currency: impl Into<String>) -> Self {
        Self {
            minor,
            currency: currency.into(),
            scale: Self::DEFAULT_SCALE,
        }
    }

    pub fn zero(currency: impl Into<String>) -> Self {
        Self::from_minor(0, currency)
    }

    pub fn parse(value: &str, currency: impl Into<String>) -> Result<Self, AppError> {
        let decimal = Decimal::parse(value)?;
        Self::from_decimal(&decimal, currency)
    }

    pub fn from_decimal(value: &Decimal, currency: impl Into<String>) -> Result<Self, AppError> {
        let minor = value.to_minor().ok_or_else(|| {
            AppError::validation(vec!["amount".to_string()], "金额超出可表示范围")
        })?;
        Ok(Self::from_minor(minor, currency))
    }

    pub fn minor(&self) -> i64 {
        self.minor
    }

    pub fn currency(&self) -> &str {
        &self.currency
    }

    pub fn to_decimal(&self) -> Decimal {
        Decimal::from_scaled(self.minor, self.scale)
    }

    pub fn to_decimal_string(&self) -> String {
        self.to_decimal().to_decimal_string()
    }

    pub fn checked_add(&self, rhs: &Self) -> Option<Self> {
        if self.currency != rhs.currency {
            return None;
        }
        Some(Self::from_minor(self.minor.checked_add(rhs.minor)?, self.currency.clone()))
    }

    pub fn checked_sub(&self, rhs: &Self) -> Option<Self> {
        if self.currency != rhs.currency {
            return None;
        }
        Some(Self::from_minor(self.minor.checked_sub(rhs.minor)?, self.currency.clone()))
    }

    /// 按十进制比率计算（税率、加价率、折扣率），结果舍入到分。
    pub fn apply_rate(&self, rate: &Decimal) -> Option<Self> {
        let factor = rescale(rate.scaled(), rate.scale(), Self::DEFAULT_SCALE)?;
        let scaled = div_round_half_up(
            self.minor.checked_mul(factor)?,
            10_i64.pow(Self::DEFAULT_SCALE),
        )?;
        Some(Self::from_minor(scaled, self.currency.clone()))
    }
}

impl fmt::Display for Money {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{} {}", self.to_decimal_string(), self.currency)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_stores_minor_units() {
        let money = Money::parse("221.10", "CNY").unwrap();
        assert_eq!(money.minor(), 22_110);
        assert_eq!(money.to_decimal_string(), "221.10");
    }

    #[test]
    fn rejects_cross_currency_addition() {
        let a = Money::parse("1.00", "CNY").unwrap();
        let b = Money::parse("1.00", "USD").unwrap();
        assert_eq!(a.checked_add(&b), None);
    }

    #[test]
    fn rates_are_fixed_point() {
        let price = Money::parse("100.00", "CNY").unwrap();
        let tax = price.apply_rate(&Decimal::parse("0.13").unwrap()).unwrap();
        assert_eq!(tax.minor(), 1_300);
    }
}
