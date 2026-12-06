//! 服务层：编排业务、管理事务边界、写审计。
//! 服务层不拼接 SQL，不信任客户端未校验值；纯计算留在 domain/util。

pub mod audit_service;
pub mod auth_service;
pub mod inquiry_service;
pub mod llm_service;
pub mod maintenance;
pub mod search_service;
pub mod task_queue;
