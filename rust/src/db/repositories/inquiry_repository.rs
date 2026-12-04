//! 询价任务仓储：创建 / 列表 / 详情（底层框架的最小读写闭环）。

use crate::error::AppError;
use rusqlite::{params, Connection, OptionalExtension};

#[derive(Debug, Clone)]
pub struct NewInquiry {
    pub customer_id: Option<i64>,
    pub source_channel: String,
    pub owner_id: Option<i64>,
    pub raw_request: Option<String>,
    pub source_tag: String,
}

#[derive(Debug, Clone)]
pub struct InquiryRow {
    pub id: i64,
    pub customer_id: Option<i64>,
    pub source_channel: String,
    pub started_at: String,
    pub status: String,
    pub content_version: i32,
    pub source_tag: String,
    pub raw_request: Option<String>,
    pub created_at: String,
    pub updated_at: String,
}

const COLUMNS: &str = "id, customer_id, source_channel, started_at, status, content_version, \
                       source_tag, raw_request, created_at, updated_at";

fn map_row(row: &rusqlite::Row<'_>) -> rusqlite::Result<InquiryRow> {
    Ok(InquiryRow {
        id: row.get(0)?,
        customer_id: row.get(1)?,
        source_channel: row.get(2)?,
        started_at: row.get(3)?,
        status: row.get(4)?,
        content_version: row.get(5)?,
        source_tag: row.get(6)?,
        raw_request: row.get(7)?,
        created_at: row.get(8)?,
        updated_at: row.get(9)?,
    })
}

pub fn create(
    connection: &mut Connection,
    input: &NewInquiry,
    now: &str,
) -> Result<i64, AppError> {
    let transaction = connection.transaction()?;
    transaction.execute(
        "INSERT INTO inquiry
            (customer_id, source_channel, started_at, owner_id, status, raw_request,
             content_version, source_tag, created_at, updated_at)
         VALUES (?1, ?2, ?3, ?4, 'DRAFT', ?5, 1, ?6, ?7, ?7)",
        params![
            input.customer_id,
            input.source_channel,
            now,
            input.owner_id,
            input.raw_request,
            input.source_tag,
            now,
        ],
    )?;
    let id = transaction.last_insert_rowid();
    transaction.commit()?;
    Ok(id)
}

pub fn list(connection: &Connection, limit: i32) -> Result<Vec<InquiryRow>, AppError> {
    let mut statement = connection.prepare(&format!(
        "SELECT {COLUMNS} FROM inquiry ORDER BY id DESC LIMIT ?1"
    ))?;
    let rows = statement.query_map(params![limit], map_row)?;
    let mut result = Vec::new();
    for row in rows {
        result.push(row?);
    }
    Ok(result)
}

pub fn get(connection: &Connection, id: i64) -> Result<Option<InquiryRow>, AppError> {
    Ok(connection
        .query_row(&format!("SELECT {COLUMNS} FROM inquiry WHERE id = ?1"), params![id], map_row)
        .optional()?)
}
