use axum::Json;
use utoipa::OpenApi;

#[derive(OpenApi)]
#[openapi(
  info(title = "Desire API", version = "0.0.1"),
  paths(
    crate::modules::auth::auth_controller::register,
    crate::modules::auth::auth_controller::login,
    crate::modules::auth::auth_controller::refresh,
    crate::modules::auth::auth_controller::logout,
    crate::modules::auth::auth_controller::me,
    crate::modules::auth::auth_controller::update_me,
    crate::modules::auth::auth_controller::set_password,
    crate::modules::auth::auth_controller::list_devices,
    crate::modules::auth::auth_controller::revoke_device,
    crate::modules::auth::auth_controller::revoke_all_devices,
    crate::modules::auth::auth_controller::delete_account,
    crate::modules::auth::auth_controller::recover,
    crate::modules::auth::auth_controller::recovery_code,
    crate::modules::auth::auth_controller::audit_log,
    crate::modules::sync::sync_controller::pull,
    crate::modules::sync::sync_controller::push,
    crate::modules::sync::sync_controller::usage,
    crate::modules::remote::remote_controller::ack,
    crate::modules::remote::remote_controller::inbox_stats,
    crate::modules::remote::remote_controller::inbox_cleanup,
    crate::modules::remote::remote_controller::pairing_revoke_all,
    crate::modules::remote::remote_blob_controller::upload,
    crate::modules::remote::remote_blob_controller::download,
    crate::modules::remote::remote_blob_controller::remove,
    crate::modules::remote::remote_blob_controller::list,
    crate::modules::remote::remote_blob_controller::cleanup,
    crate::modules::growth::growth_controller::event,
    crate::modules::growth::growth_controller::summary,
  ),
  components(schemas(
    crate::modules::auth::auth_model::RegisterReq,
    crate::modules::auth::auth_model::LoginReq,
    crate::modules::auth::auth_model::DeviceInfoReq,
    crate::modules::auth::auth_model::TokenPair,
    crate::modules::auth::auth_model::SetPasswordReq,
    crate::modules::auth::auth_model::UpdateProfileReq,
    crate::modules::auth::auth_model::MeDto,
    crate::modules::auth::auth_model::RevokeDeviceReq,
    crate::modules::auth::auth_model::ConfirmPasswordReq,
    crate::modules::auth::auth_model::DeviceDto,
    crate::modules::auth::auth_model::RecoverReq,
    crate::modules::auth::auth_model::RecoveryCodeResp,
    crate::modules::auth::auth_model::AuditEventDto,
    crate::modules::sync::sync_model::SyncPushReq,
    crate::modules::sync::sync_model::SyncPushItem,
    crate::modules::sync::sync_model::SyncItemDto,
    crate::modules::sync::sync_model::SyncPullResp,
    crate::modules::sync::sync_model::SyncPushResp,
    crate::modules::sync::sync_model::SyncPushResultItem,
    crate::modules::growth::growth_model::GrowthEventReq,
    crate::modules::growth::growth_model::GrowthBucket,
    crate::modules::growth::growth_model::GrowthDay,
    crate::modules::growth::growth_model::GrowthBreakdown,
    crate::modules::growth::growth_model::GrowthSummary,
  )),
  tags((name = "auth", description = "账号 / 设备 / 令牌"),
       (name = "sync", description = "跨设备同步(按域 push/pull)"),
       (name = "growth", description = "匿名增长事件与聚合（无 IP/Cookie/PII）")),
)]
struct ApiDoc;

/// OpenAPI 契约仅 dev 暴露(routes/mod.rs 挂载时按 Env 判)。
/// 后续 Desire 客户端的模型/路由层可以从这份 spec 生成。
pub async fn openapi_json() -> Json<serde_json::Value> {
  Json(serde_json::to_value(ApiDoc::openapi()).unwrap_or(serde_json::Value::Null))
}
