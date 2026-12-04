//! 检索服务：底层框架阶段先落地最小精确召回，三路召回/打分/证据链后续接入。

use crate::db::connection::Database;
use crate::db::repositories::product_repository::{self, ProductRow};
use crate::error::AppError;

#[derive(Debug, Clone)]
pub struct SearchCandidate {
    pub source_type: String,
    pub source_id: i64,
    pub score: f64,
    pub matched: Vec<String>,
    pub warnings: Vec<String>,
    pub evidence_ids: Vec<i64>,
}

pub struct SearchService<'a> {
    database: &'a Database,
}

impl<'a> SearchService<'a> {
    pub fn new(database: &'a Database) -> Self {
        Self { database }
    }

    pub fn product(&self, id: i64) -> Result<Option<ProductRow>, AppError> {
        self.database
            .with_read(|connection| product_repository::get(connection, id))
    }

    pub fn search(&self, keyword: &str, limit: i32) -> Result<Vec<SearchCandidate>, AppError> {
        let keyword = keyword.trim();
        if keyword.is_empty() || keyword.chars().count() > 64 {
            return Err(AppError::validation(
                vec!["keyword".to_string()],
                "检索关键词长度必须在 1~64",
            ));
        }
        // 仅允许字母数字与中文，避免 FTS/通配符注入；参数绑定仍保留。
        if !keyword
            .chars()
            .all(|c| c.is_alphanumeric() || c.is_whitespace() || c == '-' || c == '_')
        {
            return Err(AppError::validation(
                vec!["keyword".to_string()],
                "检索关键词包含非法字符",
            ));
        }

        let rows = self.database.with_read(|connection| {
            product_repository::search_exact(connection, keyword, limit.clamp(1, 100))
        })?;
        Ok(rows
            .into_iter()
            .map(|row| {
                let mut matched = Vec::new();
                if row.model_no.as_deref().is_some_and(|v| v.contains(keyword)) {
                    matched.push("modelNo".to_string());
                }
                if row.name.contains(keyword) {
                    matched.push("name".to_string());
                }
                if row
                    .erp_code
                    .as_deref()
                    .is_some_and(|v| v.contains(keyword))
                {
                    matched.push("erpCode".to_string());
                }
                SearchCandidate {
                    source_type: "product".to_string(),
                    source_id: row.id,
                    score: 1.0,
                    matched,
                    warnings: vec!["尚未生成证据链，仅供文字参考".to_string()],
                    evidence_ids: Vec::new(),
                }
            })
            .collect())
    }
}
