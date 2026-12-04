//! 数量：数值 + 单位 + 原文（保留用户原始表述以便审计）。

use crate::domain::decimal::Decimal;
use crate::error::AppError;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Quantity {
    raw_text: String,
    value: Decimal,
    unit_code: String,
}

impl Quantity {
    pub fn new(raw_text: impl Into<String>, value: Decimal, unit_code: impl Into<String>) -> Self {
        Self {
            raw_text: raw_text.into(),
            value,
            unit_code: unit_code.into(),
        }
    }

    pub fn parse(text: &str, unit_code: &str) -> Result<Self, AppError> {
        let value = Decimal::parse(text)?;
        Ok(Self::new(text.trim(), value, unit_code))
    }

    pub fn raw_text(&self) -> &str {
        &self.raw_text
    }

    pub fn value(&self) -> &Decimal {
        &self.value
    }

    pub fn unit_code(&self) -> &str {
        &self.unit_code
    }

    pub fn scaled(&self) -> i64 {
        self.value.scaled()
    }

    pub fn scale(&self) -> u32 {
        self.value.scale()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keeps_original_text() {
        let quantity = Quantity::parse(" 2.0 ", "mm").unwrap();
        assert_eq!(quantity.raw_text(), "2.0");
        assert_eq!(quantity.scaled(), 20);
        assert_eq!(quantity.unit_code(), "mm");
    }
}
