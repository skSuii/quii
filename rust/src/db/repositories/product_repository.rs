//! 商品仓储：详情与最小精确检索（FTS 检索后续接入 SearchService）。

use crate::error::AppError;
use rusqlite::{params, Connection, OptionalExtension};

#[derive(Debug, Clone)]
pub struct ProductRow {
    pub id: i64,
    pub family_id: i64,
    pub erp_code: Option<String>,
    pub model_no: Option<String>,
    pub name: String,
    pub unit_code: String,
    pub source_tag: String,
}

fn map_row(row: &rusqlite::Row<'_>) -> rusqlite::Result<ProductRow> {
    Ok(ProductRow {
        id: row.get(0)?,
        family_id: row.get(1)?,
        erp_code: row.get(2)?,
        model_no: row.get(3)?,
        name: row.get(4)?,
        unit_code: row.get(5)?,
        source_tag: row.get(6)?,
    })
}

const COLUMNS: &str = "id, family_id, erp_code, model_no, name, unit_code, source_tag";

pub fn get(connection: &Connection, id: i64) -> Result<Option<ProductRow>, AppError> {
    Ok(connection
        .query_row(
            &format!("SELECT {COLUMNS} FROM product WHERE id = ?1"),
            params![id],
            map_row,
        )
        .optional()?)
}

/// 简单的型号/名称精确片段匹配；参数绑定避免 SQL 注入。
pub fn search_exact(
    connection: &Connection,
    keyword: &str,
    limit: i32,
) -> Result<Vec<ProductRow>, AppError> {
    let pattern = format!("%{keyword}%");
    let mut statement = connection.prepare(&format!(
        "SELECT {COLUMNS} FROM product
         WHERE model_no LIKE ?1 OR name LIKE ?1 OR erp_code LIKE ?1
         ORDER BY id LIMIT ?2"
    ))?;
    let mut result = Vec::new();
    for row in statement.query_map(params![pattern, limit], map_row)? {
        result.push(row?);
    }
    Ok(result)
}
