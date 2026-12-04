//! 单位字典与换算（阶段 0 覆盖长度 / 质量 / 件数常用单位）。
//! 换算全程定点整数，不引入浮点误差。

use crate::domain::decimal::Decimal;
use crate::error::AppError;

/// (别名, 量纲, 规范码, 相对基准的倍数)
const UNITS: &[(&str, &str, &str, i64)] = &[
    ("mm", "length", "mm", 1),
    ("毫米", "length", "mm", 1),
    ("cm", "length", "cm", 10),
    ("厘米", "length", "cm", 10),
    ("m", "length", "m", 1_000),
    ("米", "length", "m", 1_000),
    ("g", "mass", "g", 1),
    ("克", "mass", "g", 1),
    ("kg", "mass", "kg", 1_000),
    ("千克", "mass", "kg", 1_000),
    ("公斤", "mass", "kg", 1_000),
    ("t", "mass", "t", 1_000_000),
    ("吨", "mass", "t", 1_000_000),
    ("pcs", "count", "pcs", 1),
    ("件", "count", "pcs", 1),
    ("个", "count", "pcs", 1),
    ("sheet", "count", "sheet", 1),
    ("张", "count", "sheet", 1),
];

fn lookup(unit: &str) -> Option<(&'static str, &'static str, i64)> {
    let key = unit.trim().to_ascii_lowercase();
    UNITS
        .iter()
        .find(|(alias, _, _, _)| *alias == key)
        .map(|(_, dimension, canonical, factor)| (*dimension, *canonical, *factor))
}

pub fn normalize(unit: &str) -> Option<&'static str> {
    lookup(unit).map(|(_, canonical, _)| canonical)
}

/// `from` → `to` 的换算系数（分子 / 分母），仅允许同量纲。
pub fn conversion_factor(from: &str, to: &str) -> Result<(i64, i64), AppError> {
    let (from_dimension, _, from_factor) = lookup(from)
        .ok_or_else(|| AppError::invalid_unit(format!("未知单位: {from}")))?;
    let (to_dimension, _, to_factor) =
        lookup(to).ok_or_else(|| AppError::invalid_unit(format!("未知单位: {to}")))?;
    if from_dimension != to_dimension {
        return Err(AppError::invalid_unit(format!(
            "{from} 与 {to} 不属于同一量纲"
        )));
    }
    Ok((from_factor, to_factor))
}

pub fn convert(value: &Decimal, from: &str, to: &str) -> Result<Decimal, AppError> {
    let (numerator, denominator) = conversion_factor(from, to)?;
    let converted = value
        .checked_mul_int(numerator)
        .and_then(|scaled| scaled.checked_div_int(denominator))
        .ok_or_else(|| AppError::invalid_unit("单位换算结果溢出"))?;
    Ok(converted)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn converts_between_compatible_units() {
        let value = Decimal::parse("1.5").unwrap();
        assert_eq!(convert(&value, "m", "cm").unwrap().to_string(), "150.0");
        assert_eq!(convert(&value, "kg", "g").unwrap().to_string(), "1500.0");
    }

    #[test]
    fn rejects_cross_dimension() {
        let value = Decimal::parse("1").unwrap();
        assert!(convert(&value, "mm", "kg").is_err());
        assert!(convert(&value, "光年", "m").is_err());
    }

    #[test]
    fn aliases_normalize_to_canonical_codes() {
        assert_eq!(normalize("毫米"), Some("mm"));
        assert_eq!(normalize("  KG "), Some("kg"));
    }
}
