//! 客户仓储。

use crate::error::AppError;
use rusqlite::{params, Connection, OptionalExtension};

#[derive(Debug, Clone)]
pub struct CustomerRow {
    pub id: i64,
    pub customer_code: Option<String>,
    pub name: String,
    pub region: Option<String>,
    pub source_tag: String,
    pub status: String,
}

fn map_row(row: &rusqlite::Row<'_>) -> rusqlite::Result<CustomerRow> {
    Ok(CustomerRow {
        id: row.get(0)?,
        customer_code: row.get(1)?,
        name: row.get(2)?,
        region: row.get(3)?,
        source_tag: row.get(4)?,
        status: row.get(5)?,
    })
}

const COLUMNS: &str = "id, customer_code, name, region, source_tag, status";

pub fn list(connection: &Connection, limit: i32) -> Result<Vec<CustomerRow>, AppError> {
    let mut statement = connection.prepare(&format!(
        "SELECT {COLUMNS} FROM customer ORDER BY id DESC LIMIT ?1"
    ))?;
    let mut result = Vec::new();
    for row in statement.query_map(params![limit], map_row)? {
        result.push(row?);
    }
    Ok(result)
}

pub fn get(connection: &Connection, id: i64) -> Result<Option<CustomerRow>, AppError> {
    Ok(connection
        .query_row(
            &format!("SELECT {COLUMNS} FROM customer WHERE id = ?1"),
            params![id],
            map_row,
        )
        .optional()?)
}

pub fn create(
    connection: &mut Connection,
    name: &str,
    region: Option<&str>,
    source_tag: &str,
    now: &str,
) -> Result<i64, AppError> {
    let transaction = connection.transaction()?;
    transaction.execute(
        "INSERT INTO customer (name, region, source_tag, status, created_at, updated_at)
         VALUES (?1, ?2, ?3, 'active', ?4, ?4)",
        params![name, region, source_tag, now],
    )?;
    let id = transaction.last_insert_rowid();
    transaction.commit()?;
    Ok(id)
}
