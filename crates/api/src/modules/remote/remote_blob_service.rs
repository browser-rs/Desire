use chrono::{Duration, NaiveDateTime, Utc};
use std::path::{Path, PathBuf};

use crate::errors::AppError;
use crate::types::AppState;

/// blob id = uuid simple（32 位小写十六进制）。它同时是磁盘文件名的一部分，所以路径
/// 参数只认这个形状——绝不拿用户输入拼路径。
pub fn is_valid_id(id: &str) -> bool {
  id.len() == 32
    && id
      .bytes()
      .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}

/// 收件方只有两种：Mac 自己拉取补投时只认 `desktop`，自己上传给手机的产物
/// （`controller`）不会被当成"手机发来的文件"再落地一遍。
pub fn is_valid_recipient(value: &str) -> bool {
  // desktop/controller = 远程链路的方向；sync = 账号级（跨设备同步的白板图片等），
  // 不进任何设备的补投列表，只按 id 取（同账号鉴权）。
  matches!(value, "desktop" | "controller" | "sync")
}

/// 落盘路径：<root>/<user_id>/<id 前两位>/<id>。按账号分目录；前两位再分一层，
/// 免得单目录里堆太多文件。
pub fn blob_path(root: &Path, user_id: i64, id: &str) -> PathBuf {
  root.join(user_id.to_string()).join(&id[..2]).join(id)
}

/// 上传中的临时文件：同目录、`.part` 后缀——中断留下的残件不会被当成完整 blob。
pub fn part_path(root: &Path, user_id: i64, id: &str) -> PathBuf {
  let mut path = blob_path(root, user_id, id);
  path.set_extension("part");
  path
}

/// 每行即一条尚未落地的 blob（Mac 取走后删除；过期由 sweep 删除）。
pub struct BlobRow {
  pub id: String,
  pub desktop_device_id: String,
  pub recipient: String,
  pub meta: String,
  pub size: i64,
  pub created_at: NaiveDateTime,
}

pub struct BlobMeta<'a> {
  pub desktop_device_id: &'a str,
  pub recipient: &'a str,
  pub meta: &'a str,
  pub size: i64,
}

fn row_of(tuple: (String, String, String, String, i64, NaiveDateTime)) -> BlobRow {
  BlobRow {
    id: tuple.0,
    desktop_device_id: tuple.1,
    recipient: tuple.2,
    meta: tuple.3,
    size: tuple.4,
    created_at: tuple.5,
  }
}

pub async fn insert(
  state: &AppState,
  user_id: i64,
  id: &str,
  meta: BlobMeta<'_>,
  ttl_hours: i64,
) -> Result<(), AppError> {
  let now = Utc::now().naive_utc();
  sqlx::query(
    "INSERT INTO remote_blobs (id, user_id, desktop_device_id, recipient, meta, size, created_at, expires_at) \
     VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
  )
  .bind(id)
  .bind(user_id)
  .bind(meta.desktop_device_id)
  .bind(meta.recipient)
  .bind(meta.meta)
  .bind(meta.size)
  .bind(now)
  .bind(now + Duration::hours(ttl_hours.max(1)))
  .execute(&state.pool)
  .await?;
  Ok(())
}

/// 取本人名下的一条（按账号隔离：别人的 id 在这里查不到）。过期的视同不存在：
/// 客户端这边到点即失效，磁盘回收由 sweep 慢一步没关系。
pub async fn find(state: &AppState, user_id: i64, id: &str) -> Result<Option<BlobRow>, AppError> {
  let now = Utc::now().naive_utc();
  let row: Option<(String, String, String, String, i64, NaiveDateTime)> = sqlx::query_as(
    "SELECT id, desktop_device_id, recipient, meta, size, created_at FROM remote_blobs \
     WHERE user_id = ? AND id = ? AND expires_at > ?",
  )
  .bind(user_id)
  .bind(id)
  .bind(now)
  .fetch_optional(&state.pool)
  .await?;
  Ok(row.map(row_of))
}

/// 某桌面名下给 `recipient` 的、尚未落地的全部 blob（补投用；旧的在前）。
pub async fn list_for_device(
  state: &AppState,
  user_id: i64,
  desktop_device_id: &str,
  recipient: &str,
) -> Result<Vec<BlobRow>, AppError> {
  let now = Utc::now().naive_utc();
  let rows: Vec<(String, String, String, String, i64, NaiveDateTime)> = sqlx::query_as(
    "SELECT id, desktop_device_id, recipient, meta, size, created_at FROM remote_blobs \
     WHERE user_id = ? AND desktop_device_id = ? AND recipient = ? AND expires_at > ? \
     ORDER BY created_at, id",
  )
  .bind(user_id)
  .bind(desktop_device_id)
  .bind(recipient)
  .bind(now)
  .fetch_all(&state.pool)
  .await?;
  Ok(rows.into_iter().map(row_of).collect())
}

/// 用户当前的 blob 存量（密文字节总和）。
pub async fn used_bytes(state: &AppState, user_id: i64) -> Result<i64, AppError> {
  // MySQL 的 SUM() 回 DECIMAL，sqlx 按 i64 解不出来——必须 CAST AS SIGNED（同 sync_service）。
  let used: i64 = sqlx::query_scalar(
    "SELECT CAST(COALESCE(SUM(size), 0) AS SIGNED) FROM remote_blobs WHERE user_id = ?",
  )
  .bind(user_id)
  .fetch_one(&state.pool)
  .await?;
  Ok(used)
}

/// 续命（v0.8.94 件 4）：只延长**尚未过期**的 blob 的 `expires_at`。
///
/// 白板图片这类跨设备引用会在客户端按"上传超过 3.5 天"主动续一次：浏览器连开
/// 几周是常态，不续命的话 7 天到点后新设备只能看到占位符。已过期的不复活——
/// 过期即失效的语义不变（持有原图的设备会重传，换新引用）。
pub async fn renew(
  state: &AppState,
  user_id: i64,
  id: &str,
  ttl_hours: i64,
) -> Result<Option<NaiveDateTime>, AppError> {
  let now = Utc::now().naive_utc();
  let expires = now + Duration::hours(ttl_hours.max(1));
  let result = sqlx::query(
    "UPDATE remote_blobs SET expires_at = ? WHERE user_id = ? AND id = ? AND expires_at > ?",
  )
  .bind(expires)
  .bind(user_id)
  .bind(id)
  .bind(now)
  .execute(&state.pool)
  .await?;
  Ok(if result.rows_affected() > 0 {
    Some(expires)
  } else {
    None
  })
}

/// 删掉本人名下的一条并返回它；文件由调用方删。
pub async fn take(state: &AppState, user_id: i64, id: &str) -> Result<Option<BlobRow>, AppError> {
  let found = find(state, user_id, id).await?;
  if found.is_some() {
    sqlx::query("DELETE FROM remote_blobs WHERE user_id = ? AND id = ?")
      .bind(user_id)
      .bind(id)
      .execute(&state.pool)
      .await?;
  }
  Ok(found)
}

/// 过期清扫（全表）：先删行、再删文件。行先删是刻意的——文件删不掉只是一块孤儿磁盘，
/// 不会让任何人读到过期数据；返回删掉的行数。每次上传前对本用户做一遍（惰性回收，
/// 不需要常驻任务），`POST /remote/blobs/cleanup` 做全量。
pub async fn sweep_expired(state: &AppState, user_id: Option<i64>) -> Result<u64, AppError> {
  let now = Utc::now().naive_utc();
  let expired: Vec<(String, i64)> = if let Some(user_id) = user_id {
    sqlx::query_as("SELECT id, user_id FROM remote_blobs WHERE user_id = ? AND expires_at <= ?")
      .bind(user_id)
      .bind(now)
      .fetch_all(&state.pool)
      .await?
  } else {
    sqlx::query_as("SELECT id, user_id FROM remote_blobs WHERE expires_at <= ?")
      .bind(now)
      .fetch_all(&state.pool)
      .await?
  };
  if expired.is_empty() {
    return Ok(0);
  }
  let mut deleted = 0u64;
  for (id, owner) in &expired {
    let result = sqlx::query("DELETE FROM remote_blobs WHERE id = ? AND expires_at <= ?")
      .bind(id)
      .bind(now)
      .execute(&state.pool)
      .await?;
    deleted += result.rows_affected();
    let path = blob_path(Path::new(&state.config.remote_blob_dir), *owner, id);
    if let Err(error) = tokio::fs::remove_file(&path).await
      && error.kind() != std::io::ErrorKind::NotFound
    {
      tracing::warn!("remote blob {id}: expired row removed, file left behind: {error}");
    }
  }
  Ok(deleted)
}

#[cfg(test)]
mod tests {
  use std::path::Path;

  use super::{blob_path, is_valid_id, is_valid_recipient, part_path};

  #[test]
  fn id_only_accepts_uuid_simple_shape() {
    assert!(is_valid_id("0123456789abcdef0123456789abcdef"));
    assert!(!is_valid_id("0123456789ABCDEF0123456789ABCDEF"));
    assert!(!is_valid_id("../../etc/passwd"));
    assert!(!is_valid_id("0123456789abcdef0123456789abcde"));
    assert!(!is_valid_id("0123456789abcdef0123456789abcdef0"));
    assert!(!is_valid_id(""));
  }

  #[test]
  fn recipient_only_accepts_the_known_directions() {
    assert!(is_valid_recipient("desktop"));
    assert!(is_valid_recipient("controller"));
    assert!(is_valid_recipient("sync"));
    assert!(!is_valid_recipient("phone"));
    assert!(!is_valid_recipient(""));
  }

  #[test]
  fn paths_are_account_scoped_and_never_derive_from_user_input() {
    let root = Path::new("/srv/blobs");
    assert_eq!(
      blob_path(root, 7, "0123456789abcdef0123456789abcdef"),
      Path::new("/srv/blobs/7/01/0123456789abcdef0123456789abcdef")
    );
    assert_eq!(
      part_path(root, 7, "0123456789abcdef0123456789abcdef"),
      Path::new("/srv/blobs/7/01/0123456789abcdef0123456789abcdef.part")
    );
  }
}
