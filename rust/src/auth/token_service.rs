//! HMAC-SHA256 令牌签发/校验（有效期来自 security.token_ttl_min）。
//! 格式：base64url(JSON claims).base64url(HMAC-SHA256(payload))。

use crate::error::{AppError, ErrorCode};
use crate::util::time::new_trace_id;
use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use base64::Engine;
use hmac::{Hmac, Mac};
use log::warn;
use serde::{Deserialize, Serialize};
use sha2::Sha256;
use std::collections::HashSet;
use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};

type HmacSha256 = Hmac<Sha256>;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Claims {
    pub sub: i64,
    pub username: String,
    pub role: String,
    pub iat: u64,
    pub exp: u64,
    pub jti: String,
}

pub struct TokenService {
    secret: Vec<u8>,
    ttl_min: u64,
    revoked: Mutex<HashSet<String>>,
}

impl TokenService {
    /// 密钥只从环境变量读取，缺省仅用于本地开发并告警。
    pub fn from_config(ttl_min: u64) -> Self {
        let secret = std::env::var("PQ_TOKEN_SECRET").unwrap_or_else(|_| {
            warn!("PQ_TOKEN_SECRET 未设置，使用开发密钥；生产环境必须覆盖");
            "pq-dev-secret-change-me".to_string()
        });
        Self {
            secret: secret.into_bytes(),
            ttl_min,
            revoked: Mutex::new(HashSet::new()),
        }
    }

    pub fn ttl_min(&self) -> u64 {
        self.ttl_min
    }

    pub fn issue(&self, user_id: i64, username: &str, role: &str) -> Result<String, AppError> {
        let now = now_secs();
        let claims = Claims {
            sub: user_id,
            username: username.to_string(),
            role: role.to_string(),
            iat: now,
            exp: now + self.ttl_min * 60,
            jti: new_trace_id("tok"),
        };
        let payload = serde_json::to_vec(&claims)
            .map_err(|error| AppError::internal("令牌编码失败").with_cause(error.to_string()))?;
        let encoded = URL_SAFE_NO_PAD.encode(payload);
        let signature = self.sign(encoded.as_bytes())?;
        Ok(format!("{encoded}.{}", URL_SAFE_NO_PAD.encode(signature)))
    }

    pub fn verify(&self, token: &str) -> Result<Claims, AppError> {
        let unauthenticated = || AppError::new(ErrorCode::Unauthenticated, "令牌无效或已过期");
        let (payload, signature) = token.split_once('.').ok_or_else(unauthenticated)?;
        if self.is_revoked(token) {
            return Err(unauthenticated());
        }
        let actual = URL_SAFE_NO_PAD
            .decode(signature)
            .map_err(|_| unauthenticated())?;
        let mut mac = HmacSha256::new_from_slice(&self.secret).map_err(|error| {
            AppError::internal("令牌校验初始化失败").with_cause(error.to_string())
        })?;
        mac.update(payload.as_bytes());
        mac.verify_slice(&actual).map_err(|_| unauthenticated())?;

        let bytes = URL_SAFE_NO_PAD.decode(payload).map_err(|_| unauthenticated())?;
        let claims: Claims =
            serde_json::from_slice(&bytes).map_err(|_| unauthenticated())?;
        if claims.exp <= now_secs() {
            return Err(unauthenticated());
        }
        Ok(claims)
    }

    pub fn revoke(&self, token: &str) {
        if let Ok(mut revoked) = self.revoked.lock() {
            revoked.insert(token.to_string());
        }
    }

    fn is_revoked(&self, token: &str) -> bool {
        self.revoked
            .lock()
            .map(|revoked| revoked.contains(token))
            .unwrap_or(false)
    }

    fn sign(&self, payload: &[u8]) -> Result<Vec<u8>, AppError> {
        let mut mac = HmacSha256::new_from_slice(&self.secret).map_err(|error| {
            AppError::internal("令牌签名初始化失败").with_cause(error.to_string())
        })?;
        mac.update(payload);
        Ok(mac.finalize().into_bytes().to_vec())
    }
}

fn now_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn issue_verify_revoke() {
        let service = TokenService::from_config(480);
        let token = service.issue(7, "alice", "quoter").unwrap();
        let claims = service.verify(&token).unwrap();
        assert_eq!(claims.sub, 7);
        assert_eq!(claims.role, "quoter");

        service.revoke(&token);
        assert_eq!(
            service.verify(&token).unwrap_err().code,
            ErrorCode::Unauthenticated
        );
        assert!(service.verify("garbage").is_err());
    }
}
