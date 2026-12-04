//! JSON Schema 前置校验：原始 `serde_json::Value` 过校验后才允许转成 DTO 进入服务层。

use crate::error::{AppError, ErrorCode};
use jsonschema::error::ValidationErrorKind;
use serde_json::Value;

const LOGIN_SCHEMA: &str = r#"{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "type": "object",
  "required": ["username", "password"],
  "additionalProperties": false,
  "properties": {
    "username": { "type": "string", "minLength": 1, "maxLength": 64 },
    "password": { "type": "string", "minLength": 1, "maxLength": 128 }
  }
}"#;

const CREATE_INQUIRY_SCHEMA: &str = r#"{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "type": "object",
  "required": ["sourceChannel"],
  "additionalProperties": false,
  "properties": {
    "customerId": { "type": ["integer", "null"] },
    "sourceChannel": { "enum": ["manual", "chat_export", "image", "email", "android"] },
    "ownerId": { "type": ["integer", "null"] },
    "rawRequest": { "type": ["string", "null"], "maxLength": 10000 },
    "sourceTag": { "enum": ["open", "synthetic", "enterprise_authorized", null] }
  }
}"#;

const CREATE_CUSTOMER_SCHEMA: &str = r#"{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "type": "object",
  "required": ["name"],
  "additionalProperties": false,
  "properties": {
    "name": { "type": "string", "minLength": 1, "maxLength": 128 },
    "region": { "type": ["string", "null"] },
    "sourceTag": { "enum": ["open", "synthetic", "enterprise_authorized", null] }
  }
}"#;

#[flutter_rust_bridge::frb(ignore)]
pub fn validate_login(value: &Value) -> Result<(), AppError> {
    validate(LOGIN_SCHEMA, value, "LoginRequest")
}

#[flutter_rust_bridge::frb(ignore)]
pub fn validate_create_inquiry(value: &Value) -> Result<(), AppError> {
    validate(CREATE_INQUIRY_SCHEMA, value, "CreateInquiryRequest")
}

#[flutter_rust_bridge::frb(ignore)]
pub fn validate_create_customer(value: &Value) -> Result<(), AppError> {
    validate(CREATE_CUSTOMER_SCHEMA, value, "CreateCustomerRequest")
}

fn validate(schema_json: &str, value: &Value, dto_name: &str) -> Result<(), AppError> {
    let schema: Value = serde_json::from_str(schema_json).map_err(|error| {
        AppError::new(ErrorCode::InternalError, "内置校验 Schema 非法")
            .with_cause(error.to_string())
    })?;
    let validator = jsonschema::validator_for(&schema).map_err(|error| {
        AppError::new(ErrorCode::InternalError, "校验器初始化失败").with_cause(error.to_string())
    })?;
    if validator.is_valid(value) {
        return Ok(());
    }
    let fields: Vec<String> = validator
        .iter_errors(value)
        .map(|error| match &error.kind {
            ValidationErrorKind::Required { property } => property
                .as_str()
                .unwrap_or(dto_name)
                .to_string(),
            ValidationErrorKind::AdditionalProperties { unexpected } => unexpected
                .first()
                .cloned()
                .unwrap_or_else(|| dto_name.to_string()),
            _ => {
                let path = error.instance_path.to_string();
                if path.is_empty() {
                    dto_name.to_string()
                } else {
                    path.trim_start_matches('/').to_string()
                }
            }
        })
        .collect();
    Err(AppError::validation(
        fields,
        format!("{dto_name} 未通过 JSON Schema 校验"),
    ))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn accepts_valid_and_rejects_invalid_login() {
        let valid = serde_json::json!({"username": "admin", "password": "secret"});
        assert!(validate_login(&valid).is_ok());
        let invalid = serde_json::json!({"username": "admin"});
        let error = validate_login(&invalid).unwrap_err();
        assert_eq!(error.code, ErrorCode::ValidationFailed);
        assert!(
            error.fields.iter().any(|field| field == "password"),
            "fields={:?}",
            error.fields
        );
    }

    #[test]
    fn rejects_unknown_channel_and_extra_fields() {
        let invalid = serde_json::json!({"sourceChannel": "carrier-pigeon"});
        assert!(validate_create_inquiry(&invalid).is_err());
        let extra = serde_json::json!({"sourceChannel": "manual", "hack": 1});
        assert!(validate_create_inquiry(&extra).is_err());
    }
}
