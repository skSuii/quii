//! 认证服务：登录、用户装载、启动引导管理员。

use crate::auth::password_hasher::{hash_password, verify_password};
use crate::auth::token_service::TokenService;
use crate::auth::token_service::Claims;
use crate::config::Config;
use crate::db::connection::Database;
use crate::db::repositories::app_user_repository::{self, AppUserRow};
use crate::error::{AppError, ErrorCode};
use crate::services::audit_service::{AuditContext, AuditService};
use crate::util::time::{iso8601_after_secs, now_iso8601};
use log::warn;

#[derive(Debug, Clone)]
pub struct LoginResult {
    pub token: String,
    pub user_id: i64,
    pub username: String,
    pub display_name: String,
    pub role: String,
}

pub struct AuthService<'a> {
    database: &'a Database,
    tokens: &'a TokenService,
    config: &'a Config,
}

impl<'a> AuthService<'a> {
    pub fn new(database: &'a Database, tokens: &'a TokenService, config: &'a Config) -> Self {
        Self {
            database,
            tokens,
            config,
        }
    }

    /// 空库时用环境变量引导一个管理员，便于阶段 0 登录联调。
    pub fn ensure_bootstrap_admin(&self) -> Result<(), AppError> {
        let empty = self
            .database
            .with_read(|connection| app_user_repository::count(connection))?;
        if empty > 0 {
            return Ok(());
        }
        let password = std::env::var("PQ_ADMIN_PASSWORD").unwrap_or_else(|_| {
            warn!("PQ_ADMIN_PASSWORD 未设置，使用开发口令 admin123；生产环境必须覆盖");
            "admin123".to_string()
        });
        let hash = hash_password(
            &password,
            self.config.security.argon2_mem_kib,
            self.config.security.argon2_ops,
        )?;
        let now = now_iso8601();
        self.database.with_write(|connection| {
            if app_user_repository::count(connection)? > 0 {
                return Ok(());
            }
            app_user_repository::insert(connection, "admin", "系统管理员", &hash, "admin", &now)?;
            Ok(())
        })
    }

    pub fn login(
        &self,
        username: &str,
        password: &str,
        audit: &AuditContext,
    ) -> Result<LoginResult, AppError> {
        let audit_service = AuditService::new(self.database);
        let user = match self
            .database
            .with_read(|connection| app_user_repository::find_by_username(connection, username))?
        {
            Some(user) => user,
            None => {
                audit_service.record(audit, "auth.login", "app_user", None, None, None, "denied");
                return Err(AppError::new(ErrorCode::Unauthenticated, "用户名或密码错误"));
            }
        };
        let mut actor = audit.clone();
        actor.user_id = Some(user.id);

        let (failed, locked_until) = self
            .database
            .with_read(|connection| app_user_repository::login_state(connection, user.id))?;
        let now = now_iso8601();
        if let Some(until) = locked_until {
            if until > now {
                audit_service.record(
                    &actor,
                    "auth.login",
                    "app_user",
                    Some(user.id),
                    None,
                    None,
                    "denied",
                );
                return Err(AppError::new(
                    ErrorCode::RateLimited,
                    "登录失败次数过多，账号已临时锁定",
                ));
            }
        }

        if !verify_password(password, &user.password_hash)? {
            let attempts = failed + 1;
            let locked = if attempts >= self.config.security.max_login_attempts as i32 {
                Some(iso8601_after_secs(self.config.security.lock_minutes * 60))
            } else {
                None
            };
            self.database.with_write(|connection| {
                app_user_repository::record_failed_login(
                    connection,
                    user.id,
                    if locked.is_some() { 0 } else { attempts },
                    locked.as_deref(),
                )?;
                audit_service.append(
                    connection,
                    &actor,
                    "auth.login",
                    "app_user",
                    Some(user.id),
                    None,
                    None,
                    "failure",
                    &now,
                )?;
                Ok(())
            })?;
            return Err(AppError::new(
                ErrorCode::Unauthenticated,
                "用户名或密码错误",
            ));
        }

        let now = now_iso8601();
        self.database.with_write(|connection| {
            app_user_repository::reset_failed_login(connection, user.id)?;
            audit_service.append(
                connection,
                &actor,
                "auth.login",
                "app_user",
                Some(user.id),
                None,
                None,
                "success",
                &now,
            )?;
            Ok(())
        })?;
        let token = self.tokens.issue(user.id, &user.username, &user.role)?;
        Ok(LoginResult {
            token,
            user_id: user.id,
            username: user.username,
            display_name: user.display_name,
            role: user.role,
        })
    }

    pub fn user_from_claims(&self, claims: &Claims) -> Result<Option<AppUserRow>, AppError> {
        let user = self
            .database
            .with_read(|connection| app_user_repository::find_by_id(connection, claims.sub))?;
        match user {
            Some(user) if user.status == "active" => Ok(Some(user)),
            _ => Ok(None),
        }
    }
}
