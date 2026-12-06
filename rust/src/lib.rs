//! quote 底层框架：Flutter 经 flutter_rust_bridge 调用。
//!
//! 分层：api（桥接/校验）→ services（后续）→ domain/rules/util → db/adapters。

pub mod api;
pub mod auth;
pub mod config;
pub mod db;
pub mod model_adapters;
pub mod domain;
pub mod error;
pub mod platform;
pub mod services;
pub mod util;

mod frb_generated;
