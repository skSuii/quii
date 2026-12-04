//! 无外部 IO 的通用工具层（不依赖 HTTP / DB / 模型 / 文件系统业务状态）。
//! 对应设计文档 `util/` 模块。

pub mod fixed_point;
pub mod hashing;
pub mod logging;
pub mod time;
pub mod units;
