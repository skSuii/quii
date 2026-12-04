//! Argon2id 密码哈希（PHC 字符串），对应「详细设计01 §3.1 password_hasher.rs」。

use crate::error::{AppError, ErrorCode};
use argon2::password_hash::{PasswordHash, PasswordHasher, PasswordVerifier, SaltString};
use argon2::{Algorithm, Argon2, Params, Version};
use rand_core::OsRng;

/// mem_kib / ops 来自配置 security.argon2_mem_kib / argon2_ops。
pub fn hash_password(password: &str, mem_kib: u32, ops: u32) -> Result<String, AppError> {
    if password.is_empty() {
        return Err(AppError::validation(
            vec!["password".to_string()],
            "密码不能为空",
        ));
    }
    let salt = SaltString::generate(&mut OsRng);
    let params = Params::new(mem_kib, ops, 1, None).map_err(|error| {
        AppError::new(ErrorCode::InternalError, "Argon2 参数非法").with_cause(error.to_string())
    })?;
    let argon2 = Argon2::new(Algorithm::Argon2id, Version::V0x13, params);
    Ok(argon2
        .hash_password(password.as_bytes(), &salt)
        .map_err(|error| {
            AppError::new(ErrorCode::InternalError, "密码哈希失败").with_cause(error.to_string())
        })?
        .to_string())
}

pub fn verify_password(password: &str, stored_hash: &str) -> Result<bool, AppError> {
    let parsed = PasswordHash::new(stored_hash).map_err(|error| {
        AppError::new(ErrorCode::InternalError, "密码哈希格式非法").with_cause(error.to_string())
    })?;
    Ok(Argon2::default()
        .verify_password(password.as_bytes(), &parsed)
        .is_ok())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn hashes_and_verifies() {
        let hash = hash_password("correct horse", 8, 1).unwrap();
        assert!(hash.starts_with("$argon2id$"));
        assert!(verify_password("correct horse", &hash).unwrap());
        assert!(!verify_password("wrong", &hash).unwrap());
    }
}
