//! `run`：智能体系统命令的监督器。
//!
//! 现状（2026-12-06 之前，`SystemCommandStore`）：超时只对**直接子进程** SIGTERM→SIGKILL，
//! `npm` / `pip` / `node` 拉起的孙进程会漏；输出超过 64KB 就丢，结果只留**前** 8000 字符
//! （日志里最有用的通常是尾部）。这里做三件事：
//!
//! 1. 独立进程组：超时/取消杀**整组**（TERM → 1s → KILL）；
//! 2. 头尾各留一段：head 64KB + tail 64KB，报告总字节数与是否截断；
//! 3. 可选 Seatbelt（`sandbox-exec`）：readonly（禁写、禁网）/ workspace（只允许写工作区）。
//!    沙箱不可用时**明确失败**，不静默降级。
//!
//! 只读性质取决于被运行的命令，所以 `effect` 报 `writes`——审批策略仍由 Swift 决定。

use std::io::{BufReader, Read};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::mpsc::{RecvTimeoutError, channel};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use desire_ext::{Context, Effect, ExtError, Extension, Spec};
use serde_json::{Value, json};

/// 每个流保留的头/尾上限。
const HEAD_CAP: usize = 64 * 1024;
const TAIL_CAP: usize = 64 * 1024;

pub struct Run;

impl Extension for Run {
  fn spec(&self) -> Spec {
    Spec {
      name: "run",
      summary: "Run a command in its own process group with head+tail output capture, group kill on timeout and an optional Seatbelt sandbox.",
      params: json!({
        "type": "object",
        "properties": {
          "tool": {"type": "string", "description": "Absolute path to the executable"},
          "args": {"type": "array", "items": {"type": "string"}},
          "cwd": {"type": "string", "description": "Working directory"},
          "timeoutMs": {"type": "integer", "description": "Wall-clock limit (default 120000, max 600000)"},
          "sandbox": {"type": "string", "description": "off | readonly (no writes outside temp, no network) | workspace (writes allowed under `workspace`)"},
          "workspace": {"type": "string", "description": "Writable root for sandbox=workspace"}
        },
        "required": ["tool"]
      }),
      effect: Effect::Writes,
    }
  }

  fn call(&self, ctx: &Context, args: Value) -> Result<Value, ExtError> {
    let tool = args
      .get("tool")
      .and_then(Value::as_str)
      .filter(|tool| tool.starts_with('/'))
      .ok_or_else(|| ExtError::Usage("tool must be an absolute path".into()))?;
    let argv: Vec<String> = args
      .get("args")
      .and_then(Value::as_array)
      .map(|items| {
        items
          .iter()
          .filter_map(|item| item.as_str().map(str::to_string))
          .collect()
      })
      .unwrap_or_default();
    let cwd = args.get("cwd").and_then(Value::as_str).map(PathBuf::from);
    let timeout = ctx.budget(
      args.get("timeoutMs").and_then(Value::as_u64),
      120_000,
      600_000,
    );
    let sandbox = args
      .get("sandbox")
      .and_then(Value::as_str)
      .unwrap_or("off")
      .to_ascii_lowercase();
    let workspace = args.get("workspace").and_then(Value::as_str);

    supervise(tool, &argv, cwd.as_deref(), timeout, &sandbox, workspace)
  }
}

fn supervise(
  tool: &str,
  argv: &[String],
  cwd: Option<&Path>,
  timeout: Duration,
  sandbox: &str,
  workspace: Option<&str>,
) -> Result<Value, ExtError> {
  let (program, arguments): (String, Vec<String>) = match sandbox {
    "off" => (tool.to_string(), argv.to_vec()),
    "readonly" | "workspace" => {
      if !Path::new("/usr/bin/sandbox-exec").is_file() {
        return Err(ExtError::Policy(
          "sandbox requested but /usr/bin/sandbox-exec is unavailable".into(),
        ));
      }
      let profile = profile(sandbox, workspace)?;
      let mut arguments = vec!["-p".to_string(), profile, tool.to_string()];
      arguments.extend(argv.iter().cloned());
      ("/usr/bin/sandbox-exec".to_string(), arguments)
    }
    other => {
      return Err(ExtError::Usage(format!(
        "unknown sandbox mode '{other}' (off | readonly | workspace)"
      )));
    }
  };

  let mut command = Command::new(&program);
  command
    .args(&arguments)
    .stdin(Stdio::null())
    .stdout(Stdio::piped())
    .stderr(Stdio::piped())
    .env_clear()
    .env(
      "PATH",
      "/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin:/opt/homebrew/bin",
    )
    .env(
      "HOME",
      std::env::var("HOME").unwrap_or_else(|_| "/tmp".into()),
    );
  if let Some(cwd) = cwd {
    command.current_dir(cwd);
  }
  // 独立进程组：超时杀 -pgid 能带走孙进程。
  #[cfg(unix)]
  {
    use std::os::unix::process::CommandExt;
    command.process_group(0);
  }

  let started = Instant::now();
  let mut child = command
    .spawn()
    .map_err(|error| ExtError::Failed(format!("spawn {program}: {error}")))?;
  let pid = child.id() as libc::pid_t;
  let out = child.stdout.take().map(capture);
  let err = child.stderr.take().map(capture);

  // 看门狗：到点先 TERM 整组，再 KILL 整组。
  let (done_tx, done_rx) = channel::<()>();
  let timed_out = Arc::new(Mutex::new(false));
  let flag = timed_out.clone();
  let watchdog = std::thread::spawn(move || {
    if let Err(RecvTimeoutError::Timeout) = done_rx.recv_timeout(timeout) {
      if let Ok(mut flag) = flag.lock() {
        *flag = true;
      }
      kill_group(pid, libc::SIGTERM);
      std::thread::sleep(Duration::from_secs(1));
      kill_group(pid, libc::SIGKILL);
    }
  });

  let status = child.wait();
  let _ = done_tx.send(());
  let _ = watchdog.join();
  let duration_ms = started.elapsed().as_millis() as u64;
  let timed_out = *timed_out
    .lock()
    .unwrap_or_else(|poisoned| poisoned.into_inner());

  let stdout = out.map(|sink| sink.snapshot()).unwrap_or_default();
  let stderr = err.map(|sink| sink.snapshot()).unwrap_or_default();
  let (cpu_ms, max_rss_bytes) = child_usage();
  let status = status.map_err(|error| ExtError::Failed(format!("wait: {error}")))?;
  let exit_code = status.code().unwrap_or(-1);
  let signal = std::os::unix::process::ExitStatusExt::signal(&status);

  Ok(json!({
    "exitCode": exit_code,
    "signal": signal,
    "durationMs": duration_ms,
    "timedOut": timed_out,
    "stdout": stdout,
    "stderr": stderr,
    "cpuMs": cpu_ms,
    "maxRssBytes": max_rss_bytes,
    "sandboxApplied": sandbox,
  }))
}

fn kill_group(pid: libc::pid_t, signal: libc::c_int) {
  if pid <= 0 {
    return;
  }
  unsafe {
    libc::kill(-pid, signal);
  }
}

#[derive(Default)]
struct SinkState {
  head: Vec<u8>,
  tail: std::collections::VecDeque<u8>,
  total: u64,
}

struct Sink {
  state: Mutex<SinkState>,
}

impl Sink {
  fn new() -> Self {
    Self {
      state: Mutex::new(SinkState::default()),
    }
  }

  fn push(&self, chunk: &[u8]) {
    let Ok(mut state) = self.state.lock() else {
      return;
    };
    state.total += chunk.len() as u64;
    let head_room = HEAD_CAP.saturating_sub(state.head.len());
    if head_room > 0 {
      let take = head_room.min(chunk.len());
      state.head.extend_from_slice(&chunk[..take]);
      if take == chunk.len() {
        return;
      }
      push_tail(&mut state.tail, &chunk[take..]);
      return;
    }
    push_tail(&mut state.tail, chunk);
  }

  fn snapshot(&self) -> Value {
    let Ok(state) = self.state.lock() else {
      return json!({"head": "", "tail": "", "totalBytes": 0, "truncated": false});
    };
    let head = String::from_utf8_lossy(&state.head).into_owned();
    let tail_bytes: Vec<u8> = state.tail.iter().copied().collect();
    let tail = String::from_utf8_lossy(&tail_bytes).into_owned();
    json!({
      "head": head,
      "tail": tail,
      "totalBytes": state.total,
      "truncated": state.total > (HEAD_CAP + TAIL_CAP) as u64,
    })
  }
}

fn push_tail(tail: &mut std::collections::VecDeque<u8>, chunk: &[u8]) {
  for byte in chunk {
    if tail.len() >= TAIL_CAP {
      tail.pop_front();
    }
    tail.push_back(*byte);
  }
}

fn capture<R: Read + Send + 'static>(stream: R) -> Arc<Sink> {
  let sink = Arc::new(Sink::new());
  let writer = sink.clone();
  std::thread::spawn(move || {
    let mut reader = BufReader::new(stream);
    let mut buffer = [0u8; 8192];
    loop {
      match reader.read(&mut buffer) {
        Ok(0) | Err(_) => break,
        Ok(read) => writer.push(&buffer[..read]),
      }
    }
  });
  sink
}

fn child_usage() -> (u64, u64) {
  unsafe {
    let mut usage: libc::rusage = std::mem::zeroed();
    if libc::getrusage(libc::RUSAGE_CHILDREN, &mut usage) != 0 {
      return (0, 0);
    }
    let user = usage.ru_utime.tv_sec as u64 * 1000 + usage.ru_utime.tv_usec as u64 / 1000;
    let system = usage.ru_stime.tv_sec as u64 * 1000 + usage.ru_stime.tv_usec as u64 / 1000;
    // macOS 的 ru_maxrss 是字节；Linux 是 KB（这里按平台各取各的口径）。
    #[cfg(target_os = "macos")]
    let rss = usage.ru_maxrss as u64;
    #[cfg(not(target_os = "macos"))]
    let rss = usage.ru_maxrss as u64 * 1024;
    (user + system, rss)
  }
}

/// 生成 Seatbelt profile。路径必须用**真实路径**（`/tmp` 是符号链接，写 `/tmp/…` 不匹配）。
fn profile(mode: &str, workspace: Option<&str>) -> Result<String, ExtError> {
  let temp = std::env::temp_dir();
  let temp = std::fs::canonicalize(&temp).unwrap_or(temp);
  let mut dirs: Vec<String> = vec![
    temp.to_string_lossy().into_owned(),
    "/private/tmp".to_string(),
  ];
  if mode == "workspace" {
    let workspace = workspace
      .ok_or_else(|| ExtError::Usage("sandbox=workspace needs a workspace path".into()))?;
    let workspace = std::fs::canonicalize(workspace)
      .map_err(|error| ExtError::Failed(format!("workspace: {error}")))?;
    dirs.push(workspace.to_string_lossy().into_owned());
  }
  let mut profile = String::from("(version 1)(allow default)(deny file-write*)");
  for dir in dirs {
    profile.push_str(&format!("(allow file-write* (subpath \"{dir}\"))"));
  }
  for device in ["/dev/null", "/dev/tty", "/dev/stdout", "/dev/stderr"] {
    profile.push_str(&format!("(allow file-write* (literal \"{device}\"))"));
  }
  if mode == "readonly" {
    profile.push_str("(deny network*)");
  }
  Ok(profile)
}

#[cfg(test)]
mod tests {
  use super::*;

  fn run_supervised(
    tool: &str,
    argv: &[&str],
    timeout_ms: u64,
    sandbox: &str,
    workspace: Option<&str>,
  ) -> Value {
    let argv: Vec<String> = argv.iter().map(|item| item.to_string()).collect();
    supervise(
      tool,
      &argv,
      Some(Path::new("/tmp")),
      Duration::from_millis(timeout_ms),
      sandbox,
      workspace,
    )
    .expect("supervise")
  }

  #[test]
  fn captures_output_and_exit_code() {
    let value = run_supervised("/bin/echo", &["hello"], 5_000, "off", None);
    assert_eq!(value["exitCode"], 0);
    assert!(value["stdout"]["head"].as_str().unwrap().contains("hello"));
    assert_eq!(value["timedOut"], false);
    let value = run_supervised(
      "/bin/sh",
      &["-c", "echo bad >&2; exit 3"],
      5_000,
      "off",
      None,
    );
    assert_eq!(value["exitCode"], 3);
    assert!(value["stderr"]["head"].as_str().unwrap().contains("bad"));
  }

  #[test]
  fn timeout_kills_and_reports() {
    let started = Instant::now();
    let value = run_supervised("/bin/sh", &["-c", "sleep 5"], 300, "off", None);
    assert_eq!(value["timedOut"], true);
    assert!(
      started.elapsed() < Duration::from_secs(3),
      "took {:?}",
      started.elapsed()
    );
  }

  #[test]
  fn timeout_kills_the_whole_group() {
    let marker = std::env::temp_dir().join(format!("desire-run-marker-{}", std::process::id()));
    let _ = std::fs::remove_file(&marker);
    let script = format!("sleep 1; touch {}", marker.display());
    let value = run_supervised("/bin/sh", &["-c", &script], 200, "off", None);
    assert_eq!(value["timedOut"], true);
    std::thread::sleep(Duration::from_millis(1_500));
    assert!(!marker.exists(), "grandchild survived the group kill");
    let _ = std::fs::remove_file(&marker);
  }

  #[test]
  fn keeps_head_and_tail_when_output_is_large() {
    let value = run_supervised(
      "/bin/sh",
      &[
        "-c",
        "i=0; while [ $i -lt 20000 ]; do echo line$i; i=$((i+1)); done",
      ],
      30_000,
      "off",
      None,
    );
    let head = value["stdout"]["head"].as_str().unwrap();
    let tail = value["stdout"]["tail"].as_str().unwrap();
    assert_eq!(value["stdout"]["truncated"], true);
    assert!(head.starts_with("line0\n"));
    assert!(
      tail.trim_end().ends_with("line19999"),
      "tail: {:?}",
      &tail[tail.len().saturating_sub(40)..]
    );
    assert!(value["stdout"]["totalBytes"].as_u64().unwrap() > 100_000);
  }

  /// 沙箱测试要写"临时目录之外"的地方（临时目录在 readonly 下也可写）。
  struct OutsideTemp {
    dir: PathBuf,
  }

  impl OutsideTemp {
    fn new(tag: &str) -> Self {
      let dir = std::env::current_dir()
        .expect("cwd")
        .join(format!(".sandbox-test-{tag}-{}", std::process::id()));
      let _ = std::fs::remove_dir_all(&dir);
      std::fs::create_dir_all(&dir).expect("sandbox test dir");
      Self { dir }
    }
  }

  impl Drop for OutsideTemp {
    fn drop(&mut self) {
      let _ = std::fs::remove_dir_all(&self.dir);
    }
  }

  #[test]
  fn readonly_sandbox_denies_writes_outside_temp() {
    let root = OutsideTemp::new("ro");
    let target = root.dir.join("denied.txt");
    let script = format!("echo x > {}", target.display());
    let value = run_supervised(
      "/bin/sh",
      &["-c", &script],
      10_000,
      "readonly",
      Some(root.dir.to_str().unwrap()),
    );
    assert_ne!(value["exitCode"], 0, "write should have failed: {value}");
    assert!(!target.exists(), "readonly sandbox allowed a write");
    assert_eq!(value["sandboxApplied"], "readonly");
  }

  #[test]
  fn workspace_sandbox_allows_writes_under_the_workspace() {
    let root = OutsideTemp::new("rw");
    let target = root.dir.join("allowed.txt");
    let script = format!("echo x > {}", target.display());
    let value = run_supervised(
      "/bin/sh",
      &["-c", &script],
      10_000,
      "workspace",
      Some(root.dir.to_str().unwrap()),
    );
    assert_eq!(value["exitCode"], 0, "{value}");
    assert!(target.exists());
  }

  #[test]
  fn unknown_sandbox_mode_is_a_usage_error() {
    let error = supervise(
      "/bin/echo",
      &[],
      None,
      Duration::from_secs(1),
      "bogus",
      None,
    );
    assert!(matches!(error, Err(ExtError::Usage(_))));
  }

  #[test]
  fn profile_uses_real_paths_and_network_rule() {
    let readonly = profile("readonly", None).expect("profile");
    assert!(readonly.contains("(deny network*)"));
    assert!(
      !readonly.contains("\"/tmp\""),
      "must use /private/tmp: {readonly}"
    );
    assert!(readonly.contains("/private/tmp"));
    let workspace = profile("workspace", Some("/tmp")).expect("profile");
    assert!(!workspace.contains("(deny network*)"));
  }
}
