use std::collections::HashMap;
use std::path::Path as FsPath;
use std::time::Duration;

use axum::Extension;
use axum::body::{Body, Bytes};
use axum::extract::{Path, Query, State};
use axum::http::{StatusCode, header};
use axum::response::{IntoResponse, Response};
use futures_util::StreamExt;
use tokio::io::{AsyncReadExt, AsyncWriteExt};

use crate::errors::AppError;
use crate::types::AppState;
use crate::utils::jwt::Claims;

use super::remote_blob_service as blobs;
use super::remote_controller::{api_err, api_ok};
use super::remote_service;

/// 一次读取块的大小（下载流式回传用）。
const READ_CHUNK: usize = 64 * 1024;
/// `meta` 是 E2E 密文的 base64（URL 解码后），不是任意文本。
const META_MAX_CHARS: usize = 1024;

fn blob_root(state: &AppState) -> &FsPath {
  FsPath::new(&state.config.remote_blob_dir)
}

/// POST /remote/blobs?device=<desktop_device_id>&to=<desktop|controller>&meta=<E2E 密文>
/// 上传一个大文件：请求体是 E2E 密文的原样字节，`meta` 是同一把会话密钥加密的
/// 元信息（文件名 / MIME / SHA-256）。服务器两者都不解读，只记大小。
///
/// 流式落盘、边写边计数：超过单文件上限或账号存量上限立即中断并删残件（413）。
/// 配对过的两端都能传（手机发文件给 Mac，Mac 给手机发产物预览）。`to` = 这份 blob
/// 给谁（缺省 desktop）：收件方靠它在列表里只看到给自己的。响应 `{id, size}`，
/// id 放进业务帧告诉对端去取。
#[utoipa::path(post, path = "/remote/blobs", tag = "remote", responses((status = 200)))]
pub async fn upload(
  State(state): State<AppState>,
  Extension(claims): Extension<Claims>,
  Query(params): Query<HashMap<String, String>>,
  body: Body,
) -> Response {
  let device = params.get("device").cloned().unwrap_or_default();
  if device.is_empty() || device.len() > 64 {
    return api_err(AppError::Validation("invalid device".into()));
  }
  let meta = params.get("meta").cloned().unwrap_or_default();
  if meta.len() > META_MAX_CHARS || !meta.bytes().all(|b| b.is_ascii_graphic()) {
    return api_err(AppError::Validation("invalid meta".into()));
  }
  let recipient = params.get("to").map(String::as_str).unwrap_or("desktop");
  if !blobs::is_valid_recipient(recipient) {
    return api_err(AppError::Validation("invalid recipient".into()));
  }
  if !state.rate_limiter.allow(
    &format!("remote-blob-up-{}-{}", claims.sub, device),
    30,
    Duration::from_secs(3600),
  ) {
    return api_err(AppError::RateLimited("uploads too frequent".into()));
  }
  // 远程链路的两端必须是配对过的设备；`to=sync` 是账号级的同步负载（白板图片等），
  // 不经过任何配对，鉴权只有"同一账号"这一层。
  if recipient != "sync" && !remote_service::pairing_exists(&state, claims.sub, &device).await {
    return api_err(AppError::Forbidden("not paired".into()));
  }
  // 惰性回收：过期 blob 在每次上传前清一遍本账号的，不依赖常驻任务。
  if let Err(error) = blobs::sweep_expired(&state, Some(claims.sub)).await {
    return api_err(error);
  }
  let per_file = state.config.remote_blob_max_bytes.max(1);
  let quota = state.config.remote_blob_quota_bytes;
  let room = if quota > 0 {
    match blobs::used_bytes(&state, claims.sub).await {
      Ok(used) => quota.saturating_sub(used),
      Err(error) => return api_err(error),
    }
  } else {
    i64::MAX
  };
  // 先到先触发：单文件上限与账号剩余存量取小。
  let ceiling = per_file.min(room);

  let id = uuid::Uuid::new_v4().simple().to_string();
  let part = blobs::part_path(blob_root(&state), claims.sub, &id);
  let target = blobs::blob_path(blob_root(&state), claims.sub, &id);
  if let Some(parent) = target.parent()
    && let Err(error) = tokio::fs::create_dir_all(parent).await
  {
    return api_err(AppError::Internal(format!("blob dir: {error}")));
  }
  let mut file = match tokio::fs::File::create(&part).await {
    Ok(file) => file,
    Err(error) => return api_err(AppError::Internal(format!("blob file: {error}"))),
  };

  let mut stream = body.into_data_stream();
  let mut written: i64 = 0;
  let mut failure: Option<AppError> = None;
  while let Some(chunk) = stream.next().await {
    let chunk: Bytes = match chunk {
      Ok(chunk) => chunk,
      Err(error) => {
        failure = Some(AppError::Internal(format!("upload aborted: {error}")));
        break;
      }
    };
    written += i64::try_from(chunk.len()).unwrap_or(i64::MAX);
    if written > ceiling {
      failure = Some(AppError::PayloadTooLarge(if room < per_file {
        "blob 存量已达账号上限".into()
      } else {
        "blob 超过单文件上限".into()
      }));
      break;
    }
    if let Err(error) = file.write_all(&chunk).await {
      failure = Some(AppError::Internal(format!("blob write: {error}")));
      break;
    }
  }
  drop(file);
  if let Some(error) = failure {
    let _ = tokio::fs::remove_file(&part).await;
    return api_err(error);
  }
  if written == 0 {
    let _ = tokio::fs::remove_file(&part).await;
    return api_err(AppError::Validation("empty blob".into()));
  }
  if let Err(error) = tokio::fs::rename(&part, &target).await {
    let _ = tokio::fs::remove_file(&part).await;
    return api_err(AppError::Internal(format!("blob rename: {error}")));
  }
  match blobs::insert(
    &state,
    claims.sub,
    &id,
    blobs::BlobMeta {
      desktop_device_id: &device,
      recipient,
      meta: &meta,
      size: written,
    },
    state.config.remote_blob_ttl_hours,
  )
  .await
  {
    Ok(()) => api_ok(serde_json::json!({"id": id, "size": written})),
    Err(error) => {
      // 行没写进去就不能留文件：否则是一块谁也引用不到的孤儿磁盘。
      let _ = tokio::fs::remove_file(&target).await;
      api_err(error)
    }
  }
}

/// 文件 → 字节流（64KB 一块），下载不把整个 blob 读进内存。
fn file_stream(file: tokio::fs::File) -> impl futures_util::Stream<Item = std::io::Result<Bytes>> {
  futures_util::stream::unfold(
    (file, vec![0u8; READ_CHUNK]),
    |(mut file, mut buf)| async move {
      match file.read(&mut buf).await {
        Ok(0) => None,
        Ok(read) => Some((Ok(Bytes::copy_from_slice(&buf[..read])), (file, buf))),
        Err(error) => Some((Err(error), (file, buf))),
      }
    },
  )
}

/// GET /remote/blobs/{id} —— 下载密文（流式回传）。只能取本人名下的。
#[utoipa::path(get, path = "/remote/blobs/{id}", tag = "remote", responses((status = 200)))]
pub async fn download(
  State(state): State<AppState>,
  Extension(claims): Extension<Claims>,
  Path(id): Path<String>,
) -> Response {
  if !blobs::is_valid_id(&id) {
    return api_err(AppError::Validation("invalid blob id".into()));
  }
  match blobs::find(&state, claims.sub, &id).await {
    Ok(Some(_)) => {}
    Ok(None) => return api_err(AppError::NotFound("no such blob".into())),
    Err(error) => return api_err(error),
  }
  let path = blobs::blob_path(blob_root(&state), claims.sub, &id);
  let file = match tokio::fs::File::open(&path).await {
    Ok(file) => file,
    Err(_) => {
      // 有行没有文件：这块存储已经丢了，把行也清掉，别让对端一直来取。
      let _ = blobs::take(&state, claims.sub, &id).await;
      return api_err(AppError::NotFound("blob file missing".into()));
    }
  };
  let length = file.metadata().await.map(|meta| meta.len()).unwrap_or(0);
  Response::builder()
    .header(header::CONTENT_TYPE, "application/octet-stream")
    .header(header::CONTENT_LENGTH, length.to_string())
    .body(Body::from_stream(file_stream(file)))
    .unwrap_or_else(|_| StatusCode::INTERNAL_SERVER_ERROR.into_response())
}

/// DELETE /remote/blobs/{id} —— 取走方落盘成功后删除（也可由上传方撤回）。
#[utoipa::path(delete, path = "/remote/blobs/{id}", tag = "remote", responses((status = 200)))]
pub async fn remove(
  State(state): State<AppState>,
  Extension(claims): Extension<Claims>,
  Path(id): Path<String>,
) -> Response {
  if !blobs::is_valid_id(&id) {
    return api_err(AppError::Validation("invalid blob id".into()));
  }
  match blobs::take(&state, claims.sub, &id).await {
    Ok(Some(_)) => {
      let _ = tokio::fs::remove_file(blobs::blob_path(blob_root(&state), claims.sub, &id)).await;
      api_ok(serde_json::json!({"deleted": true}))
    }
    Ok(None) => api_ok(serde_json::json!({"deleted": false})),
    Err(error) => api_err(error),
  }
}

/// POST /remote/blobs/{id}/renew —— 延长一个尚未过期的 blob 的保留时间。
///
/// 白板图片的跨设备引用（v0.8.94 件 4）每 3.5 天续一次；已过期的回 404，客户端
/// 重新上传。同账号鉴权（与下载一致），不需要配对。
#[utoipa::path(post, path = "/remote/blobs/{id}/renew", tag = "remote", responses((status = 200)))]
pub async fn renew(
  State(state): State<AppState>,
  Extension(claims): Extension<Claims>,
  Path(id): Path<String>,
) -> Response {
  if !blobs::is_valid_id(&id) {
    return api_err(AppError::Validation("invalid blob id".into()));
  }
  if !state.rate_limiter.allow(
    &format!("remote-blob-renew-{}", claims.sub),
    120,
    Duration::from_secs(3600),
  ) {
    return api_err(AppError::RateLimited("renews too frequent".into()));
  }
  match blobs::renew(&state, claims.sub, &id, state.config.remote_blob_ttl_hours).await {
    Ok(Some(expires)) => api_ok(serde_json::json!({
      "id": id,
      "expiresAt": expires.and_utc().timestamp(),
    })),
    Ok(None) => api_err(AppError::NotFound("blob not found or expired".into())),
    Err(error) => api_err(error),
  }
}

/// GET /remote/blobs?device=<desktop_device_id>&to=<desktop|controller> —— 本人在该
/// 桌面名下给 `to` 的、尚未落地的 blob（旧的在前；缺省 desktop）。补投用：业务帧
/// 只保留 24 小时，blob 留 7 天——离线超过一天的 Mac 靠这张表把漏掉的文件补回来。
#[utoipa::path(get, path = "/remote/blobs", tag = "remote", responses((status = 200)))]
pub async fn list(
  State(state): State<AppState>,
  Extension(claims): Extension<Claims>,
  Query(params): Query<HashMap<String, String>>,
) -> Response {
  let device = params.get("device").cloned().unwrap_or_default();
  if device.is_empty() || device.len() > 64 {
    return api_err(AppError::Validation("invalid device".into()));
  }
  let recipient = params.get("to").map(String::as_str).unwrap_or("desktop");
  if !blobs::is_valid_recipient(recipient) {
    return api_err(AppError::Validation("invalid recipient".into()));
  }
  match blobs::list_for_device(&state, claims.sub, &device, recipient).await {
    Ok(rows) => api_ok(serde_json::json!({
      "blobs": rows.iter().map(|row| serde_json::json!({
        "id": row.id,
        "meta": row.meta,
        "size": row.size,
        "createdAt": row.created_at.and_utc().to_rfc3339(),
      })).collect::<Vec<_>>()
    })),
    Err(error) => api_err(error),
  }
}

/// POST /remote/blobs/cleanup —— 全量清扫过期 blob（行 + 文件）。只动已过期的数据，
/// 任何登录用户都能触发；平时不用调（上传时惰性回收），给运维与测试留的显式入口。
#[utoipa::path(post, path = "/remote/blobs/cleanup", tag = "remote", responses((status = 200)))]
pub async fn cleanup(
  State(state): State<AppState>,
  Extension(claims): Extension<Claims>,
) -> Response {
  if !state.rate_limiter.allow(
    &format!("remote-blob-cleanup-{}", claims.sub),
    10,
    Duration::from_secs(3600),
  ) {
    return api_err(AppError::RateLimited("cleanup too frequent".into()));
  }
  match blobs::sweep_expired(&state, None).await {
    Ok(deleted) => api_ok(serde_json::json!({"deleted": deleted})),
    Err(error) => api_err(error),
  }
}
