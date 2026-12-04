//! 用户仓储：登录与令牌校验所需的读写。

use crate::error::AppError;
use rusqlite::{params, Connection, OptionalExtension};

#[derive(Debug, Clone)]
pub struct AppUserRow {
    pub id: i64,
    pub username: String,
    pub display_name: String,
    pub password_hash: String,
    pub role: String,
    pub status: String,
}

fn map_row(row: &rusqlite::Row<'_>) -> rusqlite::Result<AppUserRow> {
    Ok(AppUserRow {
        id: row.get(0)?,
        username: row.get(1)?,
        display_name: row.get(2)?,
        password_hash: row.get(3)?,
        role: row.get(4)?,
        status: row.get(5)?,
    })
}

const COLUMNS: &str = "id, username, display_name, password_hash, role, status";

pub fn find_by_username(connection: &Connection, username: &str) -> Result<Option<AppUserRow>, AppError> {
    Ok(connection
        .query_row(
            &format!("SELECT {COLUMNS} FROM app_user WHERE username = ?1"),
            params![username],
            map_row,
        )
        .optional()?)
}

pub fn find_by_id(connection: &Connection, id: i64) -> Result<Option<AppUserRow>, AppError> {
    Ok(connection
        .query_row(
            &format!("SELECT {COLUMNS} FROM app_user WHERE id = ?1"),
            params![id],
            map_row,
        )
        .optional()?)
}

pub fn insert(
    connection: &mut Connection,
    username: &str,
    display_name: &str,
    password_hash: &str,
    role: &str,
    now: &str,
) -> Result<i64, AppError> {
    let transaction = connection.transaction()?;
    transaction.execute(
        "INSERT INTO app_user (username, display_name, password_hash, role, status,
                               failed_login, created_at, updated_at)
         VALUES (?1, ?2, ?3, ?4, 'active', 0, ?5, ?5)",
        params![username, display_name, password_hash, role, now],
    )?;
    let id = transaction.last_insert_rowid();
    transaction.commit()?;
    Ok(id)
}

pub fn count(connection: &Connection) -> Result<i64, AppError> {
    Ok(connection.query_row("SELECT COUNT(*) FROM app_user", [], |row| row.get(0))?)
}

pub fn record_failed_login(
    connection: &mut Connection,
    id: i64,
    failed_login: i32,
    locked_until: Option<&str>,
) -> Result<(), AppError> {
    connection.execute(
        "UPDATE app_user SET failed_login = ?1, locked_until = ?2 WHERE id = ?3",
        params![failed_login, locked_until, id],
    )?;
    Ok(())
}

pub fn reset_failed_login(connection: &mut Connection, id: i64) -> Result<(), AppError> {
    connection.execute(
        "UPDATE app_user SET failed_login = 0, locked_until = NULL WHERE id = ?1",
        params![id],
    )?;
    Ok(())
}

/// 读取锁定状态（含失败次数），登录校验用。
pub fn login_state(
    connection: &Connection,
    id: i64,
) -> Result<(i32, Option<String>), AppError> {
    Ok(connection.query_row(
        "SELECT failed_login, locked_until FROM app_user WHERE id = ?1",
        params![id],
        |row| Ok((row.get(0)?, row.get(1)?)),
    )?)
}
