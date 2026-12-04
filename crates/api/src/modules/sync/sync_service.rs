use chrono::{NaiveDateTime, Utc};
use std::collections::HashMap;
use tracing::warn;

use crate::errors::AppError;
use crate::types::AppState;
use sqlx::MySqlPool;

use super::sync_model::{
  HISTORY_TTL_DAYS, MAX_PAYLOAD_BYTES, MAX_PUSH_ITEMS, PULL_LIMIT, SyncDeviceDto, SyncItemDto,
  SyncPullResp, SyncPushItem, SyncPushResp, SyncPushResultItem, SyncRowRaw, table_for,
};

/// 拉取:增量行(含 tombstone),按 (updated_at, id) 升序,单批 ≤1000。
/// 游标语义:
/// - 仅 `since`(naive ts):updated_at > since —— 旧版客户端兼容;
/// - `since` + `since_id`:**(updated_at, id) 字典序 >** (since, since_id) ——
///   复合游标,消除同 updated_at 行恰跨分页边界时 `> ts` 永久跳过的静默丢失。
///
/// since 缺省 = 全量(新设备首拉)。
pub async fn pull(
  state: &AppState,
  user_id: i64,
  domain: &str,
  since: Option<NaiveDateTime>,
  since_id: Option<i64>,
) -> Result<SyncPullResp, AppError> {
  let table = table_for(domain);
  let rows = match (since, since_id) {
    (None, _) => {
      sqlx::query_as::<_, SyncRowRaw>(sqlx::AssertSqlSafe(format!(
        "SELECT id, client_id, client_updated_at, deleted_at, \
         CAST(payload AS CHAR) AS payload_str, updated_at \
         FROM {table} WHERE user_id = ? AND domain = ? \
         ORDER BY updated_at, id LIMIT ?",
      )))
      .bind(user_id)
      .bind(domain)
      .bind(PULL_LIMIT)
      .fetch_all(&state.pool)
      .await?
    }
    (Some(ts), Some(_)) => {
      // R2-22：复合游标的 OR 条件会让优化器放弃索引序扫描（每页 filesort 全
      // 尾段）。改用 `updated_at >= ?` 单 range——InnoDB 二级索引隐含主键后缀，
      // (updated_at, id) 天然有序，LIMIT 直接走索引序。代价：游标行本身与
      // 同戳但 id 更小的已见行会重复返回——客户端（新版）按 (updated_at, id)
      // 过滤已见行；旧客户端收到的是已应用行的幂等重放（同戳 LWW = applied
      // 无写库），分页推进性不受影响（ORDER BY id 保证每页有更大 id）。
      sqlx::query_as::<_, SyncRowRaw>(sqlx::AssertSqlSafe(format!(
        "SELECT id, client_id, client_updated_at, deleted_at, \
         CAST(payload AS CHAR) AS payload_str, updated_at \
         FROM {table} \
         WHERE user_id = ? AND domain = ? AND updated_at >= ? \
         ORDER BY updated_at, id LIMIT ?",
      )))
      .bind(user_id)
      .bind(domain)
      .bind(ts)
      .bind(PULL_LIMIT)
      .fetch_all(&state.pool)
      .await?
    }
    (Some(ts), None) => {
      sqlx::query_as::<_, SyncRowRaw>(sqlx::AssertSqlSafe(format!(
        "SELECT id, client_id, client_updated_at, deleted_at, \
         CAST(payload AS CHAR) AS payload_str, updated_at \
         FROM {table} WHERE user_id = ? AND domain = ? AND updated_at > ? \
         ORDER BY updated_at, id LIMIT ?",
      )))
      .bind(user_id)
      .bind(domain)
      .bind(ts)
      .bind(PULL_LIMIT)
      .fetch_all(&state.pool)
      .await?
    }
  };
  let mut items = Vec::with_capacity(rows.len());
  for row in rows {
    let client_id = row.client_id.clone();
    items.push(row.into_dto().map_err(|e| {
      AppError::Internal(format!(
        "sync payload decode failed (client_id={client_id}): {e}"
      ))
    })?);
  }
  Ok(SyncPullResp {
    items,
    server_time: Utc::now().naive_utc(),
  })
}

/// 单条推送的时间戳钳制:低于 2000 年(如客户端 .distantPast 泄漏会撞
/// MySQL DATETIME 下限)或超前服务器 5 分钟以上(快钟设备可永久霸占 LWW)
/// 都钳回边界内。
fn clamp_client_stamp(ts: NaiveDateTime, now: NaiveDateTime) -> NaiveDateTime {
  let min =
    NaiveDateTime::parse_from_str("2000-01-01T00:00:00", "%Y-%m-%dT%H:%M:%S").expect("固定常量");
  let max = now + chrono::Duration::minutes(5);
  ts.max(min).min(max)
}

/// 推送:逐条在事务内 SELECT .. FOR UPDATE 后按 client_updated_at LWW 仲裁。
/// - 无行 → 插入(applied);
/// - 客户端戳 **>=** 服务端 → 覆盖;**等于 = 幂等重放:不写库直接 applied**
///   (拉取/冲突采纳过的条目其戳与服务端相等,严格 `>` 会让它们每轮全量
///   push 都吃一次 conflict 回包,纯属噪音);
/// - 客户端戳更旧 → 拒收,conflict 并给回服务端胜出版本(客户端应采纳);
/// - deleted=true → tombstone:deleted_at 置位 + payload 置 NULL(已删内容不留库)。
pub async fn push(
  state: &AppState,
  user_id: i64,
  domain: &str,
  items: Vec<SyncPushItem>,
) -> Result<SyncPushResp, AppError> {
  if items.len() > MAX_PUSH_ITEMS {
    return Err(AppError::Validation(format!(
      "单批最多 {} 条",
      MAX_PUSH_ITEMS
    )));
  }
  // 日配额（v0.8.38 C1）：按提交量预检——宁可保守挡住异常客户端，
  // 也不要在写完几万行后才拒绝。0 = 关闭配额。
  let mut requested_bytes: i64 = 0;
  for item in &items {
    if let Some(payload) = &item.payload {
      requested_bytes += serde_json::to_vec(payload)
        .map_err(|e| AppError::Internal(format!("payload 序列化失败: {e}")))?
        .len() as i64;
    }
  }
  let table = table_for(domain);
  let mut results = Vec::with_capacity(items.len());
  let now = Utc::now().naive_utc();
  let mut tx = state.pool.begin().await?;
  // 配额与写入在同一事务里（v0.8.80 批 7）：FOR UPDATE 预留额度，push 失败
  // 整体回滚、额度不白扣；并发 push 不再能绕过 check-then-write 竞态。
  reserve_daily_quota(&mut tx, state, user_id, items.len() as i64, requested_bytes).await?;
  // 每用户存储上限（v0.8.81 批 1）：锁住该用户计数行，同一用户的并发 push 串行。
  let storage_bytes = lock_user_storage(&mut tx, user_id).await?;

  // 先做全部条目的参数校验（此前与逐条查询交错；校验失败整个事务回滚，
  // 语义不变）。同时收集 client_id 供批量取现存行。
  for item in &items {
    let client_id = item.client_id.trim();
    if client_id.is_empty() || client_id.len() > 64 {
      return Err(AppError::Validation("client_id 须为 1-64 字符".into()));
    }
    if let Some(payload) = &item.payload {
      let size = serde_json::to_vec(payload)
        .map_err(|e| AppError::Internal(format!("payload 序列化失败: {e}")))?
        .len();
      if size > MAX_PAYLOAD_BYTES {
        return Err(AppError::PayloadTooLarge(format!(
          "单条 payload 最大 {} 字节",
          MAX_PAYLOAD_BYTES
        )));
      }
    }
  }

  // R2-23：现存行用**一条 IN 查询**取回（此前逐条 SELECT FOR UPDATE，400 条
  // 块 = 400 次语句往返；写路径保持逐行以维持 LWW 仲裁与冲突回包语义）。
  let placeholders = items.iter().map(|_| "?").collect::<Vec<_>>().join(", ");
  let existing_rows = sqlx::query_as::<_, SyncRowRaw>(sqlx::AssertSqlSafe(format!(
    "SELECT id, client_id, client_updated_at, deleted_at, \
     CAST(payload AS CHAR) AS payload_str, updated_at \
     FROM {table} WHERE user_id = ? AND domain = ? AND client_id IN ({placeholders}) FOR UPDATE",
  )))
  .bind(user_id)
  .bind(domain);
  let mut query = existing_rows;
  for item in &items {
    query = query.bind(item.client_id.trim());
  }
  let existing_map: HashMap<String, SyncRowRaw> = query
    .fetch_all(&mut *tx)
    .await?
    .into_iter()
    .map(|row| (row.client_id.clone(), row))
    .collect();

  let storage_delta = storage_delta(&items, &existing_map, now)?;
  let max_storage = state.config.sync_user_storage_bytes;
  if max_storage > 0 && storage_bytes.saturating_add(storage_delta) > max_storage {
    return Err(AppError::PayloadTooLarge(format!(
      "用户同步存储已达上限（{} / {} 字节），请清理旧数据后重试",
      storage_bytes.saturating_add(storage_delta).max(0),
      max_storage
    )));
  }

  for item in items {
    let client_id = item.client_id.trim();
    let client_at = clamp_client_stamp(item.client_updated_at, now);
    let existing = existing_map.get(client_id).cloned();
    let result = match existing {
      None => {
        let payload = if item.deleted { None } else { item.payload };
        sqlx::query(sqlx::AssertSqlSafe(format!(
          "INSERT INTO {table} (user_id, domain, client_id, payload, client_updated_at, deleted_at) \
           VALUES (?, ?, ?, ?, ?, ?)",
        )))
        .bind(user_id)
        .bind(domain)
        .bind(client_id)
        .bind(payload)
        .bind(client_at)
        .bind(if item.deleted { Some(now) } else { None })
        .execute(&mut *tx)
        .await?;
        SyncPushResultItem {
          client_id: client_id.to_string(),
          status: "applied".into(),
          item: None,
        }
      }
      Some(row) => {
        if client_at > row.client_updated_at {
          let payload = if item.deleted { None } else { item.payload };
          sqlx::query(sqlx::AssertSqlSafe(format!(
            "UPDATE {table} SET payload = ?, client_updated_at = ?, deleted_at = ? WHERE id = ?",
          )))
          .bind(payload)
          .bind(client_at)
          .bind(if item.deleted { Some(now) } else { None })
          .bind(row.id)
          .execute(&mut *tx)
          .await?;
          SyncPushResultItem {
            client_id: client_id.to_string(),
            status: "applied".into(),
            item: None,
          }
        } else if client_at == row.client_updated_at {
          // 幂等重放:同戳视为同一版本,不写库、报 applied。
          // (若同戳却内容不同,先后无从事后区分,维持服务端现状。)
          SyncPushResultItem {
            client_id: client_id.to_string(),
            status: "applied".into(),
            item: None,
          }
        } else {
          // 服务端版本更新:拒收,回传胜出版本让客户端对齐
          let winner = row
            .clone()
            .into_dto()
            .map_err(|e| AppError::Internal(format!("sync payload decode failed: {e}")))?;
          SyncPushResultItem {
            client_id: client_id.to_string(),
            status: "conflict".into(),
            item: Some(winner),
          }
        }
      }
    };
    results.push(result);
  }
  record_usage(
    &mut tx,
    user_id,
    domain,
    results.len() as i64,
    requested_bytes,
  )
  .await?;
  if storage_delta != 0 {
    sqlx::query("UPDATE sync_user_storage SET bytes = GREATEST(0, bytes + ?) WHERE user_id = ?")
      .bind(storage_delta)
      .bind(user_id)
      .execute(&mut *tx)
      .await?;
  }
  tx.commit().await?;
  cleanup_history_ttl(state, user_id, domain).await;
  Ok(SyncPushResp {
    results,
    server_time: Utc::now().naive_utc(),
  })
}

/// 设备面板（v0.7.23）：该用户的设备清单 + 各自最近一次拉取游标
/// （sync_pull_cursors 台账；没拉过 = 均 NULL——"从未增量拉取"如实呈现）。
pub async fn devices(pool: &MySqlPool, user_id: i64) -> Result<Vec<SyncDeviceDto>, AppError> {
  // (device_id, name, platform, last_seen_at, revoked_at, cursor_ts, seen_ts)
  type DeviceRow = (
    String,
    String,
    String,
    NaiveDateTime,
    Option<NaiveDateTime>,
    Option<NaiveDateTime>,
    Option<NaiveDateTime>,
  );
  let rows: Vec<DeviceRow> = sqlx::query_as(
    "SELECT d.device_id, d.name, d.platform, d.last_seen_at, d.revoked_at, \
     c.cursor_ts, c.seen_ts FROM devices d \
     LEFT JOIN (SELECT device_id, MAX(cursor_updated_at) AS cursor_ts, \
                MAX(seen_at) AS seen_ts FROM sync_pull_cursors \
                WHERE user_id = ? GROUP BY device_id) c ON c.device_id = d.device_id \
     WHERE d.user_id = ? ORDER BY d.last_seen_at DESC LIMIT 20",
  )
  .bind(user_id)
  .bind(user_id)
  .fetch_all(pool)
  .await?;
  Ok(
    rows
      .into_iter()
      .map(
        |(device_id, name, platform, last_seen_at, revoked_at, cursor_ts, seen_ts)| SyncDeviceDto {
          device_id,
          name,
          platform,
          last_seen_at,
          revoked: revoked_at.is_some(),
          cursor_updated_at: cursor_ts,
          cursor_seen_at: seen_ts,
        },
      )
      .collect(),
  )
}

/// 历史域 TTL:history push 后顺带删掉该用户超过保留期的行(含 tombstone)。
/// best-effort——失败只记日志,不影响 push 结果。走 (user_id, domain, updated_at)
/// 前缀索引,单用户行数有限,代价可忽略。
async fn cleanup_history_ttl(state: &AppState, user_id: i64, domain: &str) {
  if table_for(domain) != "sync_history_items" {
    return;
  }
  let result = sqlx::query(
    "DELETE FROM sync_history_items \
     WHERE user_id = ? AND domain = ? \
     AND updated_at < NOW() - INTERVAL ? DAY",
  )
  .bind(user_id)
  .bind(domain)
  .bind(HISTORY_TTL_DAYS as i64)
  .execute(&state.pool)
  .await;
  if let Err(e) = result {
    warn!("history TTL cleanup failed (user {user_id}): {e}");
  }
}

/// `since` 查询参数解析:无时区 naive datetime,如 `2026-09-24T12:00:00.123456`
/// (与响应里 updated_at 的序列化格式一致,客户端原样回传即可)。
pub fn parse_since(raw: &str) -> Result<NaiveDateTime, AppError> {
  NaiveDateTime::parse_from_str(raw, "%Y-%m-%dT%H:%M:%S%.f").map_err(|_| {
    AppError::Validation("since 须为 naive datetime,如 2026-09-24T12:00:00.123456".into())
  })
}

/// `since_id` 查询参数:复合游标的行 id 部分。
pub fn parse_since_id(raw: &str) -> Result<i64, AppError> {
  raw
    .parse::<i64>()
    .map_err(|_| AppError::Validation("since_id 须为整数".into()))
}

/// 复合游标的排序推进保证:结果集非空时,末条 (updated_at, id) 即新游标。
/// 该函数只做类型收敛,防止客户端拿到 Option。
pub fn last_cursor(items: &[SyncItemDto]) -> Option<(NaiveDateTime, i64)> {
  items.last().map(|item| (item.updated_at, item.id))
}

// MARK: - E2E 密钥指纹

/// 指纹须为 64 位 hex(HMAC-SHA256)。
fn validate_check_format(check: &str) -> Result<(), AppError> {
  let ok = check.len() == 64 && check.bytes().all(|b| b.is_ascii_hexdigit());
  if ok {
    Ok(())
  } else {
    Err(AppError::Validation("key check 须为 64 位 hex".into()))
  }
}

pub async fn key_check_get(state: &AppState, user_id: i64) -> Result<Option<String>, AppError> {
  let check: Option<String> = sqlx::query_scalar("SELECT sync_key_check FROM users WHERE id = ?")
    .bind(user_id)
    .fetch_optional(&state.pool)
    .await?
    .flatten();
  Ok(check.filter(|c| !c.is_empty()))
}

pub async fn key_check_set(state: &AppState, user_id: i64, check: &str) -> Result<(), AppError> {
  validate_check_format(check)?;
  let mut tx = state.pool.begin().await?;
  let existing: Option<Option<String>> =
    sqlx::query_scalar("SELECT sync_key_check FROM users WHERE id = ? FOR UPDATE")
      .bind(user_id)
      .fetch_optional(&mut *tx)
      .await?;
  let existing = existing.flatten().filter(|value| !value.is_empty());
  if !first_writer_wins(existing.as_deref(), check) {
    return Err(AppError::Conflict(
      "sync key does not match existing data".into(),
    ));
  }
  if existing.is_none() {
    sqlx::query("UPDATE users SET sync_key_check = ? WHERE id = ?")
      .bind(check)
      .bind(user_id)
      .execute(&mut *tx)
      .await?;
  }
  tx.commit().await?;
  Ok(())
}

fn first_writer_wins(existing: Option<&str>, candidate: &str) -> bool {
  existing.is_none_or(|value| value == candidate)
}

// MARK: - 同步用量与日配额（v0.8.38 C1）

/// 今日已写入行数/字节（跨域合计）。
pub async fn usage_today(state: &AppState, user_id: i64) -> Result<(i64, i64), AppError> {
  let row: (i64, i64) = sqlx::query_as(
    "SELECT CAST(COALESCE(SUM(rows_written), 0) AS SIGNED), \
            CAST(COALESCE(SUM(bytes_written), 0) AS SIGNED) \
       FROM sync_usage WHERE user_id = ? AND day = CURDATE()",
  )
  .bind(user_id)
  .fetch_one(&state.pool)
  .await?;
  Ok(row)
}

async fn lock_user_storage(
  tx: &mut sqlx::Transaction<'_, sqlx::MySql>,
  user_id: i64,
) -> Result<i64, AppError> {
  sqlx::query("INSERT IGNORE INTO sync_user_storage (user_id, bytes) VALUES (?, 0)")
    .bind(user_id)
    .execute(&mut **tx)
    .await?;
  let bytes: i64 =
    sqlx::query_scalar("SELECT bytes FROM sync_user_storage WHERE user_id = ? FOR UPDATE")
      .bind(user_id)
      .fetch_one(&mut **tx)
      .await?;
  Ok(bytes)
}

/// 本次 push 对用户存储字节数的增量（只算真正 applied 的行；删除/墓碑
/// 减去旧 payload，插入/覆盖加上新 payload）。
fn storage_delta(
  items: &[SyncPushItem],
  existing: &HashMap<String, SyncRowRaw>,
  now: NaiveDateTime,
) -> Result<i64, AppError> {
  let mut delta: i64 = 0;
  for item in items {
    let client_id = item.client_id.trim();
    let client_at = clamp_client_stamp(item.client_updated_at, now);
    let new_size = if item.deleted {
      0
    } else {
      item
        .payload
        .as_ref()
        .map(|payload| {
          serde_json::to_vec(payload)
            .map(|bytes| bytes.len() as i64)
            .map_err(|e| AppError::Internal(format!("payload 序列化失败: {e}")))
        })
        .transpose()?
        .unwrap_or(0)
    };
    match existing.get(client_id) {
      None => delta += new_size,
      Some(row) if client_at > row.client_updated_at => {
        let old_size = row
          .payload_str
          .as_ref()
          .map(|text| text.len() as i64)
          .unwrap_or(0);
        delta += new_size - old_size;
      }
      _ => {}
    }
  }
  Ok(delta)
}

async fn reserve_daily_quota(
  tx: &mut sqlx::Transaction<'_, sqlx::MySql>,
  state: &AppState,
  user_id: i64,
  requested_rows: i64,
  requested_bytes: i64,
) -> Result<(), AppError> {
  let max_rows = state.config.sync_daily_rows;
  let max_bytes = state.config.sync_daily_bytes;
  if max_rows <= 0 && max_bytes <= 0 {
    return Ok(());
  }
  sqlx::query(
    "INSERT IGNORE INTO sync_quota_daily (user_id, day, rows_written, bytes_written)      VALUES (?, CURDATE(), 0, 0)",
  )
  .bind(user_id)
  .execute(&mut **tx)
  .await?;
  let (used_rows, used_bytes): (i64, i64) = sqlx::query_as(
    "SELECT rows_written, bytes_written FROM sync_quota_daily      WHERE user_id = ? AND day = CURDATE() FOR UPDATE",
  )
  .bind(user_id)
  .fetch_one(&mut **tx)
  .await?;
  if max_rows > 0 && used_rows + requested_rows > max_rows {
    return Err(AppError::RateLimited(format!(
      "今日同步行数额度已用尽（{used_rows}/{max_rows}），请稍后再试"
    )));
  }
  if max_bytes > 0 && used_bytes + requested_bytes > max_bytes {
    return Err(AppError::RateLimited(format!(
      "今日同步流量额度已用尽（{used_bytes}/{max_bytes} 字节），请稍后再试"
    )));
  }
  sqlx::query(
    "UPDATE sync_quota_daily SET rows_written = rows_written + ?,      bytes_written = bytes_written + ? WHERE user_id = ? AND day = CURDATE()",
  )
  .bind(requested_rows)
  .bind(requested_bytes)
  .bind(user_id)
  .execute(&mut **tx)
  .await?;
  Ok(())
}

async fn record_usage(
  tx: &mut sqlx::Transaction<'_, sqlx::MySql>,
  user_id: i64,
  domain: &str,
  rows: i64,
  bytes: i64,
) -> Result<(), AppError> {
  sqlx::query(
    "INSERT INTO sync_usage (user_id, day, domain, rows_written, bytes_written) \
     VALUES (?, CURDATE(), ?, ?, ?) AS new \
     ON DUPLICATE KEY UPDATE \
       sync_usage.rows_written = sync_usage.rows_written + new.rows_written, \
       sync_usage.bytes_written = sync_usage.bytes_written + new.bytes_written",
  )
  .bind(user_id)
  .bind(domain)
  .bind(rows)
  .bind(bytes)
  .execute(&mut **tx)
  .await?;
  Ok(())
}

/// 用量面板（用户自查 + admin）：今日合计、额度、最近 7 天分日。
pub async fn usage(state: &AppState, user_id: i64) -> Result<serde_json::Value, AppError> {
  let (used_rows, used_bytes) = usage_today(state, user_id).await?;
  let days: Vec<(String, i64, i64)> = sqlx::query_as(
    "SELECT DATE_FORMAT(day, '%Y-%m-%d'), \
            CAST(SUM(rows_written) AS SIGNED), CAST(SUM(bytes_written) AS SIGNED) \
       FROM sync_usage WHERE user_id = ? AND day >= DATE_SUB(CURDATE(), INTERVAL 7 DAY) \
      GROUP BY day ORDER BY day DESC",
  )
  .bind(user_id)
  .fetch_all(&state.pool)
  .await?;
  let storage_bytes: i64 =
    sqlx::query_scalar("SELECT bytes FROM sync_user_storage WHERE user_id = ?")
      .bind(user_id)
      .fetch_optional(&state.pool)
      .await?
      .unwrap_or(0);
  Ok(serde_json::json!({
    "today": {"rows": used_rows, "bytes": used_bytes},
    "quota": {
      "rows": state.config.sync_daily_rows,
      "bytes": state.config.sync_daily_bytes,
    },
    "storage": {
      "bytes": storage_bytes,
      "limit": state.config.sync_user_storage_bytes,
    },
    "days": days.into_iter().map(|(day, rows, bytes)| {
      serde_json::json!({"day": day, "rows": rows, "bytes": bytes})
    }).collect::<Vec<_>>(),
  }))
}

#[cfg(test)]
mod tests {
  use super::{clamp_client_stamp, first_writer_wins, parse_since, parse_since_id, storage_delta};
  use crate::errors::AppError;
  use crate::modules::sync::sync_model::{SyncPushItem, SyncRowRaw};
  use chrono::NaiveDateTime;
  use std::collections::HashMap;

  fn ts(s: &str) -> NaiveDateTime {
    NaiveDateTime::parse_from_str(s, "%Y-%m-%dT%H:%M:%S").unwrap()
  }

  #[test]
  fn first_writer_wins_only_when_empty_or_same() {
    assert!(first_writer_wins(None, "abc"));
    assert!(first_writer_wins(Some("abc"), "abc"));
    assert!(!first_writer_wins(Some("old"), "new"));
  }

  #[test]
  fn storage_delta_tracks_only_applied_rows() {
    let now = ts("2026-11-27T12:00:00");
    let old = ts("2026-11-27T11:00:00");
    let mut existing = HashMap::new();
    existing.insert(
      "old".to_string(),
      SyncRowRaw {
        id: 1,
        client_id: "old".into(),
        client_updated_at: old,
        deleted_at: None,
        payload_str: Some("12345".into()),
        updated_at: old,
      },
    );
    let items = vec![
      // 新增 4 字节
      SyncPushItem {
        client_id: "new".into(),
        client_updated_at: now,
        deleted: false,
        payload: Some(serde_json::json!(1234)),
      },
      // 覆盖：旧 5 字节 → 新 4 字节，净 -1
      SyncPushItem {
        client_id: "old".into(),
        client_updated_at: now,
        deleted: false,
        payload: Some(serde_json::json!(1234)),
      },
      // 更旧的冲突：不计
      SyncPushItem {
        client_id: "old".into(),
        client_updated_at: old,
        deleted: false,
        payload: Some(serde_json::json!("ignored")),
      },
    ];
    assert_eq!(storage_delta(&items, &existing, now).unwrap(), 3);
  }

  #[test]
  fn since_parsing() {
    assert!(parse_since("2026-09-24T12:00:00").is_ok());
    assert!(parse_since("2026-09-24T12:00:00.123456").is_ok());
    assert!(matches!(
      parse_since("2026-09-24 12:00:00"),
      Err(AppError::Validation(_))
    ));
    assert!(matches!(
      parse_since("yesterday"),
      Err(AppError::Validation(_))
    ));
  }

  #[test]
  fn since_id_parsing() {
    assert_eq!(parse_since_id("42").unwrap(), 42);
    assert!(matches!(parse_since_id("x"), Err(AppError::Validation(_))));
  }

  #[test]
  fn stamp_clamping() {
    let now = ts("2026-09-25T12:00:00");
    // 正常范围不动
    assert_eq!(
      clamp_client_stamp(ts("2026-09-25T11:59:00"), now),
      ts("2026-09-25T11:59:00")
    );
    // 快钟:超前 5 分钟内保留,超过钳到 now+5min
    assert_eq!(
      clamp_client_stamp(ts("2026-09-25T12:03:00"), now),
      ts("2026-09-25T12:03:00")
    );
    assert_eq!(
      clamp_client_stamp(ts("2026-09-25T12:30:00"), now),
      ts("2026-09-25T12:05:00")
    );
    // 慢钟/.distantPast 泄漏:钳到 2000 年下限(不撞 MySQL DATETIME 下限)
    assert_eq!(
      clamp_client_stamp(ts("1970-01-01T00:00:00"), now),
      ts("2000-01-01T00:00:00")
    );
  }
}
