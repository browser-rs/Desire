//! `desire-tools`：端上扩展宿主。
//!
//! 只做五件事：读一行 JSON 请求 → 查注册表 → 执行 → 把结果写成一行 JSON →
//! 按错误类型给退出码。功能代码都在 `crates/ext/*`，加一个扩展 = 加一个 crate
//! 并在 [`registry`] 里注册一行（见 docs/RUST-TOOLS-DESIGN.md §2.7）。
//!
//! 调用形态（协议只增不改）：
//! ```text
//! → {"protocol":1,"command":"ping","args":{}}
//! ← {"type":"result","protocol":1,"ok":true,"elapsedMs":0,"result":{"pong":true}}
//! ```
//! stdout 只放协议行（一行一条，以 `result` 收尾）；日志只走 stderr。

use std::io::{self, BufRead, Write};
use std::time::{Duration, Instant};

use desire_ext::{
  Context, Control, EventSink, ExtError, Extension, Mode, PROTOCOL, Registry, Request, Spec,
};
use serde_json::{Value, json};

/// 结果上限：扩展自己先截断，这里只是兜底（防止把应用内存打满）。
const MAX_RESULT_BYTES: usize = 8 * 1024 * 1024;

/// 一次性命令的默认硬超时；`args.timeoutMs` 只能往下调。
const DEFAULT_TIMEOUT: Duration = Duration::from_secs(120);
/// 宿主层的硬上限：各扩展自己还有更紧的预算（fetch 60s 等）。后台任务要能跑到 6 小时。
const MAX_TIMEOUT: Duration = Duration::from_secs(6 * 60 * 60);

fn main() {
  let argv: Vec<String> = std::env::args().skip(1).collect();
  let registry = registry();

  // 发布闸门 / 测试直接调用：`desire-tools info` 不读 stdin。
  match argv.first().map(String::as_str) {
    Some("info") => {
      println!("{}", registry.info());
      return;
    }
    Some("--version") => {
      println!("desire-tools {}", env!("CARGO_PKG_VERSION"));
      return;
    }
    _ => {}
  }

  let mut line = String::new();
  match io::stdin().lock().read_line(&mut line) {
    Ok(_) if !line.trim().is_empty() => {}
    _ => finish(
      Err(ExtError::Usage("expected a JSON request on stdin".into())),
      0,
    ),
  }
  let request: Request = match serde_json::from_str(&line) {
    Ok(request) => request,
    Err(error) => finish(Err(ExtError::Usage(format!("invalid request: {error}"))), 0),
  };
  if request.protocol != PROTOCOL {
    eprintln!(
      "desire-tools: protocol mismatch (request {}, host {})",
      request.protocol, PROTOCOL
    );
    let error = json!({
      "type": "result",
      "protocol": PROTOCOL,
      "ok": false,
      "elapsedMs": 0,
      "error": {
        "code": "protocol",
        "message": format!("protocol mismatch: request {} != {}", request.protocol, PROTOCOL),
      },
    });
    let _ = writeln!(io::stdout(), "{error}");
    let _ = io::stdout().flush();
    std::process::exit(5);
  }
  let Some(extension) = registry.get(&request.command) else {
    finish(
      Err(ExtError::Usage(format!(
        "unknown command '{}' (known: {})",
        request.command,
        registry.names().join(", ")
      ))),
      0,
    );
  };

  let spec = extension.spec();
  let is_service = spec.mode == Mode::Service;
  let budget = request
    .args
    .get("timeoutMs")
    .and_then(Value::as_u64)
    .map(Duration::from_millis)
    .unwrap_or(DEFAULT_TIMEOUT)
    .min(MAX_TIMEOUT);
  // 看门狗是**兜底**，不是预算本身：扩展用 `budget` 管自己的超时（`run` 还要留
  // TERM→1s→KILL 的升级时间），所以这里多给 5 秒。否则 300ms 的命令超时会被宿主
  // 在 300ms 直接杀掉，扩展自己的整组击杀根本没机会跑。
  let timeout = budget + Duration::from_secs(5);

  if !is_service {
    std::thread::spawn(move || {
      std::thread::sleep(timeout);
      eprintln!("desire-tools: watchdog fired after {timeout:?}");
      let error = json!({
        "type": "result",
        "protocol": PROTOCOL,
        "ok": false,
        "elapsedMs": timeout.as_millis() as u64,
        "error": {"code": "timeout", "message": "timed out"},
      });
      let _ = writeln!(io::stdout(), "{error}");
      let _ = io::stdout().flush();
      std::process::exit(ExtError::Timeout.exit_code());
    });
  }

  // 长驻服务：把 stdin 上的后续行转发进控制通道；EOF = 关闭。
  let (control_tx, control_rx) = std::sync::mpsc::channel::<Value>();
  std::thread::spawn(move || {
    let stdin = io::stdin();
    let mut buffer = String::new();
    loop {
      buffer.clear();
      match stdin.lock().read_line(&mut buffer) {
        Ok(0) | Err(_) => break,
        Ok(_) => {
          let text = buffer.trim();
          if text.is_empty() {
            continue;
          }
          if let Ok(value) = serde_json::from_str::<Value>(text)
            && control_tx.send(value).is_err()
          {
            break;
          }
        }
      }
    }
    let _ = control_tx.send(json!({"control": "shutdown"}));
  });

  let started = Instant::now();
  let ctx = Context {
    deadline: if is_service {
      None
    } else {
      Some(started + budget)
    },
    control: Control::new(control_rx),
  };
  let outcome = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
    let mut events = StdoutSink;
    extension.call_streaming(&ctx, request.args, &mut events)
  }))
  .unwrap_or_else(|_| Err(ExtError::Failed("internal error (panic)".into())));
  // 结果大小兜底。
  let outcome = outcome.and_then(|value| {
    let bytes = serde_json::to_string(&value)
      .map_err(|error| ExtError::Failed(format!("result is not serialisable: {error}")))?
      .len();
    if bytes > MAX_RESULT_BYTES {
      Err(ExtError::Failed(format!(
        "result too large ({bytes} bytes, limit {MAX_RESULT_BYTES})"
      )))
    } else {
      Ok(value)
    }
  });
  finish(outcome, started.elapsed().as_millis() as u64);
}

/// 写结果行并按错误类型退出。
fn finish(outcome: Result<Value, ExtError>, elapsed_ms: u64) -> ! {
  let exit = outcome.as_ref().err().map(ExtError::exit_code).unwrap_or(0);
  let line = match &outcome {
    Ok(value) => json!({
      "type": "result",
      "protocol": PROTOCOL,
      "ok": true,
      "elapsedMs": elapsed_ms,
      "result": value,
    }),
    Err(error) => json!({
      "type": "result",
      "protocol": PROTOCOL,
      "ok": false,
      "elapsedMs": elapsed_ms,
      "error": {"code": error.code(), "message": error.message()},
    }),
  };
  let mut stdout = io::stdout();
  let _ = writeln!(stdout, "{line}");
  let _ = stdout.flush();
  std::process::exit(exit);
}

/// 流式事件出口：一行一条 `{"type":"event",…}`，与结果行同一个 stdout。
struct StdoutSink;

impl EventSink for StdoutSink {
  fn emit(&mut self, event: &str, data: Value) {
    let line = json!({"type": "event", "protocol": PROTOCOL, "event": event, "data": data});
    let mut stdout = io::stdout();
    let _ = writeln!(stdout, "{line}");
    let _ = stdout.flush();
  }
}

/// 扩展注册表。**加扩展只改这里一行。**
fn registry() -> Registry {
  let mut registry = Registry::new();
  registry.register(Ping);
  registry.register(desire_ext_fetch::Fetch);
  registry.register(desire_ext_extract::Document);
  registry.register(desire_ext_run::Run);
  registry.register(desire_ext_proxy::Proxy);
  registry.register(desire_ext_proxy::MitmCa);
  registry.register(desire_ext_download::Download);
  registry
}

/// 内置 `ping`：握手与链路测试用，不依赖任何扩展。
struct Ping;

impl Extension for Ping {
  fn spec(&self) -> Spec {
    Spec {
      name: "ping",
      summary: "Returns pong and echoes the args; used to verify the protocol end to end.",
      params: json!({"type": "object", "properties": {}, "required": []}),
      effect: desire_ext::Effect::Readonly,
      mode: Mode::OneShot,
    }
  }

  fn call(&self, _ctx: &Context, args: Value) -> Result<Value, ExtError> {
    Ok(json!({"pong": true, "echo": args}))
  }
}
