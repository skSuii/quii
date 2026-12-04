//! 领域层：只做纯计算与不变量校验，不依赖 HTTP / DB / 模型 / 文件系统。

pub mod attribute_value;
pub mod decimal;
pub mod money;
pub mod quantity;
