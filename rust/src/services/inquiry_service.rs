//! 询价任务服务：底层框架阶段的最小编排（创建 / 列表 / 详情）。

use crate::db::connection::Database;
use crate::db::repositories::inquiry_repository::{self, InquiryRow, NewInquiry};
use crate::error::AppError;
use crate::services::audit_service::{AuditContext, AuditService};
use rusqlite::OptionalExtension;

#[flutter_rust_bridge::frb(ignore)]
pub struct InquiryService<'a> {
    database: &'a Database,
}

impl<'a> InquiryService<'a> {
    pub fn new(database: &'a Database) -> Self {
        Self { database }
    }

    /// 创建任务、客户存在性校验与审计在同一写事务内完成。
    pub fn create(
        &self,
        input: &NewInquiry,
        audit: &AuditContext,
        now: &str,
    ) -> Result<i64, AppError> {
        self.database.with_write(|connection| {
            if let Some(customer_id) = input.customer_id {
                let exists: bool = OptionalExtension::optional(connection.query_row(
                    "SELECT EXISTS(SELECT 1 FROM customer WHERE id = ?1)",
                    rusqlite::params![customer_id],
                    |row| row.get(0),
                ))?
                .unwrap_or(false);
                if !exists {
                    return Err(AppError::validation(
                        vec!["customerId".to_string()],
                        "客户不存在",
                    ));
                }
            }
            let id = inquiry_repository::create(connection, input, now)?;
            let after = input.raw_request.as_deref().unwrap_or("");
            AuditService::new(self.database).append(
                connection,
                audit,
                "inquiry.create",
                "inquiry",
                Some(id),
                None,
                Some(after),
                "success",
                now,
            )?;
            Ok(id)
        })
    }

    pub fn list(&self, limit: i32) -> Result<Vec<InquiryRow>, AppError> {
        self.database
            .with_read(|connection| inquiry_repository::list(connection, limit))
    }

    pub fn get(&self, id: i64) -> Result<Option<InquiryRow>, AppError> {
        self.database
            .with_read(|connection| inquiry_repository::get(connection, id))
    }
}
