//! 图片流水线占位：解码/缩放/裁切/脱敏/phash 的真实实现后续接入 `image` crate。
//! 阶段 0 只提供基于 SHA-256 的附件去重摘要接口，避免上层写死文件哈希逻辑。

use crate::error::AppError;
use crate::util::hashing::sha256_hex;
use std::fs;
use std::path::Path;

/// 读取原图字节并返回 (sha256, 字节数)；附件表按 (inquiry_id, sha256) 去重。
pub fn digest_file(path: &Path) -> Result<(String, u64), AppError> {
    let bytes = fs::read(path)?;
    Ok((sha256_hex(&bytes), bytes.len() as u64))
}
