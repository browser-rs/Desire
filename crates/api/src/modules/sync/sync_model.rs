use serde::{Deserialize, Serialize};
use utoipa::ToSchema;

/// 开放同步的域(白名单)。约定:
/// - bookmarks/quickdials/reading_list/keyboard_shortcuts:client_id = 客户端生成的
///   稳定 UUID,payload = 条目本体(含排序/父子关系等,服务端不解读);
/// - settings:client_id = 设置键名,payload = 值本体;
/// - agent_memory:client_id = HMAC(事实/摘要 id 或 "profile"),payload = 条目本体;
/// - agent_prefs:client_id = 偏好键名,payload = 值本体;
/// - history:client_id = HMAC(访问 UUID),payload = 条目本体——**专表存储**
///   (见 table_for;高频日志型数据,服务端 90 天 TTL,客户端 opt-in 默认关闭);
/// - whiteboard:client_id = HMAC(会话 UUID),payload = 整板文档(块数组,服务端
///   不解读)——每会话一文档的 KV 域,客户端 opt-in 默认关闭;image 块的 data URI
///   在客户端 collect 时已剥成占位符,payload 通常为小体量 JSON;
/// - passwords / payment_cards(v0.8.92):凭据域,客户端 opt-in 默认关闭。一条记录
///   = 一条密码 / 一张卡:client_id = HMAC(真实身份),payload = 记录本体——密码、
///   卡号**只在密文内**,服务端只见 `{v, ct}`;CVV 客户端从不采集。记录级 LWW +
///   墓碑,与其它平铺域同一套引擎;
/// - agent_skills(v0.8.92):client_id = HMAC(技能文件相对路径),payload = 一个技能
///   文件(相对路径 + 内容),客户端 opt-in 默认关闭。
///
/// E2E 开启后以上 client_id 与 payload 在库里均为不透明形态(HMAC/密文)。
pub const DOMAINS: &[&str] = &[
  "bookmarks",
  "quickdials",
  "reading_list",
  "keyboard_shortcuts",
  "settings",
  "agent_memory",
  "agent_prefs",
  "history",
  "whiteboard",
  "workspace",
  "promotion",
  "jobs",
  "excerpts",
  "clipboard",
  "ebooks",
  "feeds",
  "passwords",
  "payment_cards",
  "agent_skills",
];

/// 域 → 存储表。history 独立成表(0007):写入频繁、体量大、有独立 TTL,
/// 与关键小域分开治理,通用引擎的 SQL 除表名外完全一致。
pub fn table_for(domain: &str) -> &'static str {
  // 带档案后缀的 history@<uuid> 同样落历史表（v0.8.80 批 7 修 S8：此前只认裸
  // history，history@uuid 被当作通用 sync_items，逃过 90 天 TTL 与 GC）。
  if domain == "history" || domain.starts_with("history@") {
    "sync_history_items"
  } else {
    "sync_items"
  }
}

/// 历史域服务端保留期(天):push 时顺带清理该用户更老的行(含 tombstone)。
pub const HISTORY_TTL_DAYS: u32 = 90;

pub fn is_valid_domain(domain: &str) -> bool {
  if DOMAINS.contains(&domain) {
    return true;
  }
  // 多档案（v0.8.18 方案 A）：`bookmarks@<profileUUID>` 形态——基础域命中
  // 且后缀非空、纯 ASCII 字母数字与连字符（uuid 形态；column 值参数化查询
  // 无注入面，charset 限制只为卫生）。每个后缀 = 独立的域键（游标/墓碑
  // 天然按档案隔离，通用表零迁移）。
  if let Some((base, suffix)) = domain.split_once('@') {
    return DOMAINS.contains(&base)
      && !suffix.is_empty()
      && suffix.len() <= 64
      && suffix
        .chars()
        .all(|c| c.is_ascii_alphanumeric() || c == '-');
  }
  false
}

/// 设备面板行（v0.7.23）：设备身份 + 最近拉取游标台账。
#[derive(Debug, Serialize, ToSchema)]
pub struct SyncDeviceDto {
  pub device_id: String,
  pub name: String,
  pub platform: String,
  /// 最近一次登录/刷新令牌的时间（设备活跃的粗判据）。
  pub last_seen_at: chrono::NaiveDateTime,
  pub revoked: bool,
  /// 最近一次上报的拉取游标（NULL = 从未增量拉取）。
  pub cursor_updated_at: Option<chrono::NaiveDateTime>,
  /// 游标上报时间（活跃判定用；与 GC 的 90 天窗口同源）。
  pub cursor_seen_at: Option<chrono::NaiveDateTime>,
}

#[derive(Debug, Deserialize, ToSchema)]
pub struct SyncPushItem {
  /// 客户端侧稳定 ID(≤64 字符)
  pub client_id: String,
  /// 客户端本地最后修改时间(墙上时钟,LWW 仲裁依据;服务端时间不参与)
  pub client_updated_at: chrono::NaiveDateTime,
  /// true = 删除(tombstone):payload 落库时置 NULL
  #[serde(default)]
  pub deleted: bool,
  /// 域自定义 JSON,服务端不解读
  #[serde(default)]
  pub payload: Option<serde_json::Value>,
}

#[derive(Debug, Deserialize, ToSchema)]
pub struct SyncPushReq {
  /// 单批 ≤500 条
  pub items: Vec<SyncPushItem>,
}

#[derive(Debug, Serialize, ToSchema)]
pub struct SyncItemDto {
  /// 服务端行 id——复合拉取游标的第二分量(客户端游标 = `updated_at|id`)
  pub id: i64,
  pub client_id: String,
  pub client_updated_at: chrono::NaiveDateTime,
  pub deleted: bool,
  /// tombstone 行不带 payload
  #[serde(skip_serializing_if = "Option::is_none")]
  pub payload: Option<serde_json::Value>,
  /// 服务端写入时间;拉取游标按它推进(严格大于)
  pub updated_at: chrono::NaiveDateTime,
}

#[derive(Debug, Serialize, ToSchema)]
pub struct SyncPullResp {
  pub items: Vec<SyncItemDto>,
  pub server_time: chrono::NaiveDateTime,
}

#[derive(Debug, Serialize, ToSchema)]
pub struct SyncPushResultItem {
  pub client_id: String,
  /// applied = 采纳本次推送;conflict = 服务端版本更新(item 给回胜出版本,客户端应采纳)
  pub status: String,
  #[serde(skip_serializing_if = "Option::is_none")]
  pub item: Option<SyncItemDto>,
}

#[derive(Debug, Serialize, ToSchema)]
pub struct SyncPushResp {
  pub results: Vec<SyncPushResultItem>,
  pub server_time: chrono::NaiveDateTime,
}

/// 数据库行(payload 经 CAST(payload AS CHAR) 取出,sqlx 0.9 不能直接解 JSON 列)
#[derive(Debug, Clone, sqlx::FromRow)]
pub struct SyncRowRaw {
  pub id: i64,
  pub client_id: String,
  pub client_updated_at: chrono::NaiveDateTime,
  pub deleted_at: Option<chrono::NaiveDateTime>,
  pub payload_str: Option<String>,
  pub updated_at: chrono::NaiveDateTime,
}

impl SyncRowRaw {
  pub fn into_dto(self) -> Result<SyncItemDto, serde_json::Error> {
    let payload = match self.payload_str {
      None => None,
      Some(s) => Some(serde_json::from_str::<serde_json::Value>(&s)?),
    };
    Ok(SyncItemDto {
      id: self.id,
      client_id: self.client_id,
      client_updated_at: self.client_updated_at,
      deleted: self.deleted_at.is_some(),
      payload,
      updated_at: self.updated_at,
    })
  }
}

pub const MAX_PUSH_ITEMS: usize = 500;
/// 单条 payload 上限(JSON 字节数;书签/快拨等条目实际远小于此)
pub const MAX_PAYLOAD_BYTES: usize = 256 * 1024;
/// 拉取单批上限;客户端把游标推进到末条的 (updated_at, id)
pub const PULL_LIMIT: i64 = 1000;

// MARK: - E2E 密钥指纹

#[derive(Debug, Serialize, ToSchema)]
pub struct KeyCheckResp {
  /// None = 该账号还没有设置密钥(第一台设备)
  pub check: Option<String>,
}

#[derive(Debug, Deserialize, ToSchema)]
pub struct KeyCheckBody {
  /// HMAC-SHA256(主密钥, "fingerprint") 的 64 位 hex
  pub check: String,
}

#[cfg(test)]
mod tests {
  use super::{DOMAINS, is_valid_domain, table_for};

  #[test]
  fn base_domains_valid() {
    assert!(is_valid_domain("bookmarks"));
    assert!(is_valid_domain("excerpts"));
    assert!(is_valid_domain("ebooks"));
    assert!(is_valid_domain("passwords"));
    assert!(is_valid_domain("payment_cards"));
    assert!(is_valid_domain("agent_skills"));
    assert!(!is_valid_domain("nonsense"));
  }

  /// 客户端 `SyncDomain` 的 rawValue 与这里的白名单必须逐项一致(v0.8.92 件 1/2)。
  #[test]
  fn domain_count_matches_the_client_enum() {
    assert_eq!(DOMAINS.len(), 19);
    assert_eq!(
      DOMAINS.len(),
      DOMAINS
        .iter()
        .collect::<std::collections::HashSet<_>>()
        .len()
    );
  }

  #[test]
  fn profile_suffixed_domains_valid() {
    assert!(is_valid_domain(
      "bookmarks@3f2b8c1e-1234-4abc-9def-001122334455"
    ));
    assert!(is_valid_domain("history@work"));
    // 基础域不存在 / 空后缀 / 越界字符 / 超长 → 拒
    assert!(!is_valid_domain("nonsense@abc"));
    assert!(!is_valid_domain("bookmarks@"));
    assert!(!is_valid_domain("bookmarks@a b"));
    assert!(!is_valid_domain("bookmarks@../x"));
    assert!(!is_valid_domain(&format!("bookmarks@{}", "a".repeat(65))));
  }

  #[test]
  fn history_suffix_uses_history_table() {
    assert_eq!(table_for("history"), "sync_history_items");
    assert_eq!(table_for("history@work"), "sync_history_items");
    assert_eq!(table_for("bookmarks@work"), "sync_items");
  }
}
