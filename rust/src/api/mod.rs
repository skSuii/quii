//! 接口层：桥接层 + HTTP 服务层；不写 SQL、不实现业务算法。

pub mod bridge;
pub mod dto;
pub mod handlers;
pub mod router;
pub mod server;
pub mod simple;

pub(crate) mod dto_validator;
pub(crate) mod middlewares;
pub(crate) mod request_context;
pub(crate) mod response;
pub(crate) mod state;
