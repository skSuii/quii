//! 属性三态值：数值 / 文本 / 枚举。数值一律走定点数。

use crate::domain::decimal::Decimal;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum AttributeValue {
    Number {
        value: Decimal,
        unit_code: Option<String>,
    },
    Text {
        value: String,
    },
    Enum {
        value: String,
    },
}

impl AttributeValue {
    pub fn kind(&self) -> &'static str {
        match self {
            Self::Number { .. } => "number",
            Self::Text { .. } => "text",
            Self::Enum { .. } => "enum",
        }
    }

    /// 用于展示与审计的原文形式。
    pub fn as_text(&self) -> String {
        match self {
            Self::Number { value, unit_code } => match unit_code {
                Some(unit) => format!("{} {}", value, unit),
                None => value.to_string(),
            },
            Self::Text { value } | Self::Enum { value } => value.clone(),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn number_value_keeps_scale_and_unit() {
        let value = AttributeValue::Number {
            value: Decimal::parse("2.00").unwrap(),
            unit_code: Some("mm".to_string()),
        };
        assert_eq!(value.kind(), "number");
        assert_eq!(value.as_text(), "2.00 mm");
    }
}
