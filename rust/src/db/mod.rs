//! 基础设施层：SQLite 连接、版本化迁移与仓储。
//! 只允许做 SQL / 事务 / 映射，不做业务判断与权限判断。

pub mod backup;
pub mod connection;
pub mod integrity;
pub mod migrations;
pub mod repositories;
