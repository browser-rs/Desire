//! desire-ext：端上 Rust 扩展的协议与注册表。
//!
//! 一个扩展 = 实现 [`Extension`] 的一个库 crate；宿主 `desire-tools` 只负责
//! 读请求、查注册表、执行、写结果，不含任何功能代码。协议只增不改：
//! 新增命令 / 字段都不动 `PROTOCOL`，不兼容的改动才加一。

use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

/// 协议版本。
pub const PROTOCOL: u32 = 1;

/// stdin 第一行的请求。未知字段忽略（前向兼容）。
#[derive(Debug, Deserialize)]
pub struct Request {
  pub protocol: u32,
  pub command: String,
  #[serde(default)]
  pub args: Value,
}

/// 命令自述：`info` 返回给 Swift 侧做契约核对（工具定义 ↔ 参数 Schema）。
#[derive(Debug, Clone, Serialize)]
pub struct Spec {
  pub name: &'static str,
  pub summary: &'static str,
  /// 参数 JSON Schema（object）。
  pub params: Value,
  /// readonly / writes：只用于核对，审批策略由 Swift 决定。
  pub effect: Effect,
  /// 一次性命令还是长驻服务。
  pub mode: Mode,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Effect {
  Readonly,
  Writes,
}

/// 一次性命令（请求 → 结果）还是长驻服务（结果在关闭时才出现）。
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Mode {
  #[default]
  OneShot,
  Service,
}

/// 调用上下文：截止时刻由宿主注入（一次性命令还有宿主看门狗兜底）。
#[derive(Debug, Clone)]
pub struct Context {
  pub deadline: Option<Instant>,
  /// 长驻服务用：宿主把 stdin 上的后续行（`{"control":…}`）转发进来；
  /// stdin 关闭时收到 `{"control":"shutdown"}`。一次性命令用不到。
  pub control: Control,
}

/// 控制消息通道（克隆共享同一个接收端）。
#[derive(Debug, Clone, Default)]
pub struct Control {
  rx: Option<Arc<Mutex<std::sync::mpsc::Receiver<Value>>>>,
}

impl Control {
  pub fn new(rx: std::sync::mpsc::Receiver<Value>) -> Self {
    Self {
      rx: Some(Arc::new(Mutex::new(rx))),
    }
  }

  /// 非阻塞取一条控制消息。
  pub fn try_recv(&self) -> Option<Value> {
    let rx = self.rx.as_ref()?;
    let guard = rx.lock().ok()?;
    guard.try_recv().ok()
  }

  /// 等到下一条控制消息或超时（`None` = 超时/通道断开）。
  pub fn recv_timeout(&self, timeout: Duration) -> Option<Value> {
    let rx = self.rx.as_ref()?;
    let guard = rx.lock().ok()?;
    guard.recv_timeout(timeout).ok()
  }
}

impl Context {
  pub fn remaining(&self) -> Option<Duration> {
    self
      .deadline
      .map(|deadline| deadline.saturating_duration_since(Instant::now()))
  }

  /// 把调用方给的毫秒数夹到上限，并且不超过宿主给的总截止时间。
  pub fn budget(&self, requested_ms: Option<u64>, default_ms: u64, max_ms: u64) -> Duration {
    let asked = Duration::from_millis(requested_ms.unwrap_or(default_ms).min(max_ms));
    match self.remaining() {
      Some(left) => asked.min(left),
      None => asked,
    }
  }
}

/// 扩展错误：退出码是给 Swift 侧的分支判据。
#[derive(Debug)]
pub enum ExtError {
  /// 参数缺失 / 非法（退出码 2）。
  Usage(String),
  /// 执行失败（退出码 1）。
  Failed(String),
  /// 策略拒绝（退出码 3）。
  Policy(String),
  /// 超时（退出码 4）。
  Timeout,
}

impl ExtError {
  pub fn exit_code(&self) -> i32 {
    match self {
      ExtError::Usage(_) => 2,
      ExtError::Failed(_) => 1,
      ExtError::Policy(_) => 3,
      ExtError::Timeout => 4,
    }
  }

  pub fn code(&self) -> &'static str {
    match self {
      ExtError::Usage(_) => "usage",
      ExtError::Failed(_) => "failed",
      ExtError::Policy(_) => "policy",
      ExtError::Timeout => "timeout",
    }
  }

  pub fn message(&self) -> String {
    match self {
      ExtError::Usage(message) | ExtError::Failed(message) | ExtError::Policy(message) => {
        message.clone()
      }
      ExtError::Timeout => "timed out".to_string(),
    }
  }
}

/// 流式事件出口：宿主把它写到 stdout 的 `{"type":"event",…}` 行。
pub trait EventSink: Send {
  fn emit(&mut self, event: &str, data: Value);
}

pub trait Extension: Send + Sync {
  fn spec(&self) -> Spec;
  fn call(&self, ctx: &Context, args: Value) -> Result<Value, ExtError>;

  /// 需要边跑边报进度的扩展覆盖它；默认退化成一次性 [`Extension::call`]。
  fn call_streaming(
    &self,
    ctx: &Context,
    args: Value,
    _events: &mut dyn EventSink,
  ) -> Result<Value, ExtError> {
    self.call(ctx, args)
  }
}

/// 注册表：顺序稳定（`info` 的输出与注册顺序一致）。
#[derive(Default)]
pub struct Registry {
  entries: Vec<Box<dyn Extension>>,
}

impl Registry {
  pub fn new() -> Self {
    Self::default()
  }

  pub fn register<E: Extension + 'static>(&mut self, extension: E) -> &mut Self {
    self.entries.push(Box::new(extension));
    self
  }

  pub fn get(&self, name: &str) -> Option<&dyn Extension> {
    self
      .entries
      .iter()
      .find(|entry| entry.spec().name == name)
      .map(|entry| entry.as_ref())
  }

  pub fn names(&self) -> Vec<&'static str> {
    self.entries.iter().map(|entry| entry.spec().name).collect()
  }

  pub fn info(&self) -> Value {
    json!({
      "protocol": PROTOCOL,
      "version": env!("CARGO_PKG_VERSION"),
      "commands": self.entries.iter().map(|entry| {
        let spec = entry.spec();
        json!({
          "name": spec.name,
          "summary": spec.summary,
          "params": spec.params,
          "effect": spec.effect,
          "mode": spec.mode,
        })
      }).collect::<Vec<_>>(),
    })
  }
}

#[cfg(test)]
mod tests {
  use super::*;

  struct Echo;

  impl Extension for Echo {
    fn spec(&self) -> Spec {
      Spec {
        name: "echo",
        summary: "returns its args",
        params: json!({"type": "object"}),
        effect: Effect::Readonly,
        mode: Mode::OneShot,
      }
    }

    fn call(&self, _ctx: &Context, args: Value) -> Result<Value, ExtError> {
      Ok(args)
    }
  }

  #[test]
  fn registry_finds_and_reports() {
    let mut registry = Registry::new();
    registry.register(Echo);
    assert_eq!(registry.names(), vec!["echo"]);
    assert!(registry.get("echo").is_some());
    assert!(registry.get("missing").is_none());
    let info = registry.info();
    assert_eq!(info["protocol"], PROTOCOL);
    assert_eq!(info["commands"][0]["name"], "echo");
    assert_eq!(info["commands"][0]["effect"], "readonly");
  }

  #[test]
  fn error_codes_are_stable() {
    assert_eq!(ExtError::Usage("x".into()).exit_code(), 2);
    assert_eq!(ExtError::Failed("x".into()).exit_code(), 1);
    assert_eq!(ExtError::Policy("x".into()).exit_code(), 3);
    assert_eq!(ExtError::Timeout.exit_code(), 4);
    assert_eq!(ExtError::Timeout.message(), "timed out");
  }

  #[test]
  fn budget_is_clamped() {
    let ctx = Context {
      deadline: None,
      control: Control::default(),
    };
    assert_eq!(
      ctx.budget(Some(5_000), 1_000, 60_000),
      Duration::from_millis(5_000)
    );
    assert_eq!(
      ctx.budget(None, 1_000, 60_000),
      Duration::from_millis(1_000)
    );
    assert_eq!(
      ctx.budget(Some(999_999), 1_000, 60_000),
      Duration::from_millis(60_000)
    );
    let soon = Context {
      deadline: Some(Instant::now() + Duration::from_millis(50)),
      control: Control::default(),
    };
    assert!(soon.budget(Some(60_000), 1_000, 60_000) <= Duration::from_millis(50));
  }
}
