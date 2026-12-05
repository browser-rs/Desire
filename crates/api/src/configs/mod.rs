use anyhow::{Context, bail};
use chrono::Duration;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Env {
  Dev,
  Prod,
}

impl Env {
  pub fn parse(s: &str) -> anyhow::Result<Self> {
    match s {
      "dev" => Ok(Env::Dev),
      "prod" => Ok(Env::Prod),
      other => bail!("invalid DESIRE_ENV '{other}', expected 'dev' or 'prod'"),
    }
  }
}

#[derive(Debug, Clone)]
pub struct Config {
  pub env: Env,
  pub database_url: String,
  pub jwt_secret: String,
  pub access_token_ttl: Duration,
  pub refresh_token_ttl: Duration,
  pub bind_addr: String,
  /// Redis 地址(缓存加速);空 = 不启用,业务直连 DB。
  /// 例 redis://:password@127.0.0.1:6379/0
  pub redis_url: String,
  /// 同步日配额（v0.8.38 C1）：按用户/日合计的写入行数与字节。
  /// 0 = 关闭配额（只保留分钟级限流）。
  pub sync_daily_rows: i64,
  pub sync_daily_bytes: i64,
  /// 每用户同步存储上限（payload 字节总和；0 = 不限）。
  pub sync_user_storage_bytes: i64,
  /// Prometheus /metrics 的 Bearer token（v0.8.38 C6）。
  /// 空 = 仅 dev 环境可访问，prod 返回 404。
  pub metrics_token: String,
  /// 是否信任反向代理传来的 `x-forwarded-for`（v0.8.81 批 1）。
  /// 默认 false：只用 TCP 对端地址；只有确认前面是自己的反代才打开。
  pub trust_proxy: bool,
  /// 远程大文件中转（v0.8.92 件 3）：blob 落服务器本地卷的根目录。
  /// 多实例部署时必须是共享卷；默认相对工作目录。
  pub remote_blob_dir: String,
  /// 单个 blob 上限（密文字节；超出 413）。
  pub remote_blob_max_bytes: i64,
  /// 每用户 blob 存量上限（密文字节总和；0 = 不限）。
  pub remote_blob_quota_bytes: i64,
  /// blob 保留小时数（过期清理；Mac 落盘成功会提前删）。
  pub remote_blob_ttl_hours: i64,
}

fn env_or(key: &str, default: &str) -> String {
  std::env::var(key).unwrap_or_else(|_| default.to_string())
}

impl Config {
  pub fn from_env() -> anyhow::Result<Self> {
    let env = Env::parse(&env_or("DESIRE_ENV", "dev"))?;
    let database_url = std::env::var("DATABASE_URL")
      .context("DATABASE_URL env var is required (e.g. mysql://user:pass@host:3306/desire)")?;
    let jwt_secret = env_or("DESIRE_API_JWT_SECRET", "api-dev-secret");
    // 生产环境禁止使用已知默认密钥:漏配时任何人可伪造任意用户 token,必须启动即失败
    if env == Env::Prod && jwt_secret == "api-dev-secret" {
      bail!("DESIRE_API_JWT_SECRET must be set to a real secret when DESIRE_ENV=prod");
    }
    Ok(Config {
      env,
      database_url,
      jwt_secret,
      access_token_ttl: Duration::seconds(
        env_or("DESIRE_API_ACCESS_TTL", "7200")
          .parse()
          .unwrap_or(7200),
      ),
      refresh_token_ttl: Duration::seconds(
        env_or("DESIRE_API_REFRESH_TTL", "1209600")
          .parse()
          .unwrap_or(1209600),
      ),
      bind_addr: env_or("DESIRE_API_BIND_ADDR", "0.0.0.0:18090"),
      redis_url: env_or("DESIRE_REDIS_URL", ""),
      sync_daily_rows: env_or("DESIRE_API_SYNC_DAILY_ROWS", "50000")
        .parse()
        .unwrap_or(50_000),
      sync_daily_bytes: env_or("DESIRE_API_SYNC_DAILY_BYTES", "67108864")
        .parse()
        .unwrap_or(64 * 1024 * 1024),
      sync_user_storage_bytes: env_or("DESIRE_API_USER_STORAGE_BYTES", "268435456")
        .parse()
        .unwrap_or(256 * 1024 * 1024),
      metrics_token: env_or("DESIRE_API_METRICS_TOKEN", ""),
      trust_proxy: env_or("DESIRE_API_TRUST_PROXY", "false") == "true",
      remote_blob_dir: env_or("DESIRE_REMOTE_BLOB_DIR", "data/remote-blobs"),
      remote_blob_max_bytes: env_or("DESIRE_REMOTE_BLOB_MAX_BYTES", "104857600")
        .parse()
        .unwrap_or(100 * 1024 * 1024),
      remote_blob_quota_bytes: env_or("DESIRE_REMOTE_BLOB_QUOTA_BYTES", "1073741824")
        .parse()
        .unwrap_or(1024 * 1024 * 1024),
      remote_blob_ttl_hours: env_or("DESIRE_REMOTE_BLOB_TTL_HOURS", "168")
        .parse()
        .unwrap_or(168),
    })
  }
}

#[cfg(test)]
mod tests {
  use super::{Config, Env};
  use std::sync::Mutex;

  static ENV_LOCK: Mutex<()> = Mutex::new(());

  #[test]
  fn from_env_dev_defaults() {
    let _guard = ENV_LOCK.lock().unwrap();
    unsafe {
      std::env::remove_var("DESIRE_ENV");
      std::env::set_var("DATABASE_URL", "mysql://root:root@127.0.0.1:3306/desire");
      std::env::set_var("DESIRE_API_JWT_SECRET", "s3cret");
    }
    let c = Config::from_env().unwrap();
    assert_eq!(c.env, Env::Dev);
    assert_eq!(c.database_url, "mysql://root:root@127.0.0.1:3306/desire");
    assert_eq!(c.jwt_secret, "s3cret");
    assert_eq!(c.bind_addr, "0.0.0.0:18090");
    unsafe {
      std::env::remove_var("DATABASE_URL");
      std::env::remove_var("DESIRE_API_JWT_SECRET");
    }
  }

  #[test]
  fn invalid_env_rejected() {
    let _guard = ENV_LOCK.lock().unwrap();
    unsafe {
      std::env::set_var("DESIRE_ENV", "staging");
      std::env::set_var("DATABASE_URL", "mysql://root:root@127.0.0.1:3306/desire");
    }
    assert!(Config::from_env().is_err());
    unsafe {
      std::env::remove_var("DESIRE_ENV");
      std::env::remove_var("DATABASE_URL");
    }
  }

  #[test]
  fn prod_rejects_default_jwt_secret() {
    let _guard = ENV_LOCK.lock().unwrap();
    unsafe {
      std::env::set_var("DESIRE_ENV", "prod");
      std::env::set_var("DATABASE_URL", "mysql://root:root@127.0.0.1:3306/desire");
      std::env::remove_var("DESIRE_API_JWT_SECRET");
    }
    let err = Config::from_env().unwrap_err().to_string();
    assert!(err.contains("DESIRE_API_JWT_SECRET"));
    unsafe {
      std::env::set_var("DESIRE_API_JWT_SECRET", "real-secret");
    }
    assert!(Config::from_env().is_ok());
    unsafe {
      std::env::remove_var("DESIRE_ENV");
      std::env::remove_var("DATABASE_URL");
      std::env::remove_var("DESIRE_API_JWT_SECRET");
    }
  }
}
