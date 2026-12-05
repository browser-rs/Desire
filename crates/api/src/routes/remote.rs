use crate::modules::remote::remote_blob_controller;
use crate::modules::remote::remote_controller;
use crate::types::AppState;
use axum::Router;
use axum::routing::{get, post};

/// 远程控制：配对 REST + 双信箱推送/拉取 + 订阅 WS。全部在 jwt_auth 保护层内;
/// WS 的角色/设备经查询参数,业务载荷为 E2E 密文,服务器只路由。
pub fn router() -> Router<AppState> {
  Router::new()
    .route(
      "/remote/pairing/start",
      post(remote_controller::pairing_start),
    )
    .route(
      "/remote/pairing/claim",
      post(remote_controller::pairing_claim),
    )
    .route(
      "/remote/pairing/revoke",
      post(remote_controller::pairing_revoke),
    )
    .route(
      "/remote/pairing/revoke-all",
      post(remote_controller::pairing_revoke_all),
    )
    .route("/remote/devices", get(remote_controller::devices))
    .route("/remote/pull", get(remote_controller::pull_inbox))
    .route("/remote/push", post(remote_controller::push_frame))
    .route("/remote/ack", post(remote_controller::ack))
    .route("/remote/inbox/stats", get(remote_controller::inbox_stats))
    .route(
      "/remote/inbox/cleanup",
      post(remote_controller::inbox_cleanup),
    )
    .route("/remote/ws", get(remote_controller::ws))
    // 大文件中转（v0.8.92 件 3）：上传 / 列表 / 下载 / 删除 / 过期清扫。
    // 请求体是 E2E 密文的原样字节，服务端流式落盘并自行限长（单文件 + 账号存量）。
    .route(
      "/remote/blobs",
      get(remote_blob_controller::list).post(remote_blob_controller::upload),
    )
    .route(
      "/remote/blobs/cleanup",
      post(remote_blob_controller::cleanup),
    )
    .route(
      "/remote/blobs/{id}",
      get(remote_blob_controller::download).delete(remote_blob_controller::remove),
    )
    // 续命（v0.8.94 件 4）：白板图片引用到期前延长保留时间。
    .route(
      "/remote/blobs/{id}/renew",
      post(remote_blob_controller::renew),
    )
}
