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
use std::sync::atomic::{AtomicBool, AtomicI32, Ordering};
use std::sync::mpsc::{RecvTimeoutError, channel};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use desire_ext::{Context, Effect, EventSink, ExtError, Extension, Spec};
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
          "timeoutMs": {"type": "integer", "description": "Wall-clock limit (default 120000, max 21600000)"},
          "env": {"type": "object", "description": "Extra environment variables (max 16)"},
          "sandbox": {"type": "string", "description": "off | readonly (no writes outside temp, no network) | workspace (writes allowed under `workspace`)"},
          "workspace": {"type": "string", "description": "Writable root for sandbox=workspace"}
        },
        "required": ["tool"]
      }),
      effect: Effect::Writes,
      mode: desire_ext::Mode::OneShot,
    }
  }

  fn call(&self, ctx: &Context, args: Value) -> Result<Value, ExtError> {
    self.run(ctx, args, None)
  }

  fn call_streaming(
    &self,
    ctx: &Context,
    args: Value,
    events: &mut dyn EventSink,
  ) -> Result<Value, ExtError> {
    self.run(ctx, args, Some(events))
  }
}

impl Run {
  fn run(
    &self,
    ctx: &Context,
    args: Value,
    events: Option<&mut dyn EventSink>,
  ) -> Result<Value, ExtError> {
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
    // 后台任务要能跑到 6 小时；各调用方自己给更小的 timeoutMs。
    let timeout = ctx.budget(
      args.get("timeoutMs").and_then(Value::as_u64),
      120_000,
      6 * 60 * 60 * 1000,
    );
    let sandbox = args
      .get("sandbox")
      .and_then(Value::as_str)
      .unwrap_or("off")
      .to_ascii_lowercase();
    let workspace = args.get("workspace").and_then(Value::as_str);
    let mut env: Vec<(String, String)> = Vec::new();
    if let Some(extra) = args.get("env").and_then(Value::as_object) {
      for (key, value) in extra.iter().take(16) {
        if let Some(value) = value.as_str() {
          env.push((key.clone(), value.to_string()));
        }
      }
    }

    supervise(
      RunSpec {
        tool,
        argv: &argv,
        cwd: cwd.as_deref(),
        timeout,
        sandbox: &sandbox,
        workspace,
        env: &env,
      },
      events,
    )
  }
}

/// 宿主（desire-tools）被杀时带走整组：客户端超时/应用退出都不会留下孤儿。
static CHILD_PGID: AtomicI32 = AtomicI32::new(0);
/// 暂停标记：暂停期间看门狗不累计超时（v0.9.5 件 4-1）。
static PAUSED: AtomicBool = AtomicBool::new(false);

extern "C" fn forward_signal(_: libc::c_int) {
  let pid = CHILD_PGID.load(Ordering::SeqCst);
  if pid > 0 {
    unsafe {
      libc::kill(-pid, libc::SIGTERM);
      libc::kill(-pid, libc::SIGKILL);
    }
  }
  unsafe { libc::_exit(143) }
}

/// SIGUSR1：暂停整个子进程组（可恢复，不推进超时）。
extern "C" fn pause_signal(_: libc::c_int) {
  PAUSED.store(true, Ordering::SeqCst);
  let pid = CHILD_PGID.load(Ordering::SeqCst);
  if pid > 0 {
    unsafe {
      libc::kill(-pid, libc::SIGSTOP);
    }
  }
}

/// SIGUSR2：恢复子进程组。
extern "C" fn resume_signal(_: libc::c_int) {
  PAUSED.store(false, Ordering::SeqCst);
  let pid = CHILD_PGID.load(Ordering::SeqCst);
  if pid > 0 {
    unsafe {
      libc::kill(-pid, libc::SIGCONT);
    }
  }
}

struct RunSpec<'a> {
  tool: &'a str,
  argv: &'a [String],
  cwd: Option<&'a Path>,
  timeout: Duration,
  sandbox: &'a str,
  workspace: Option<&'a str>,
  env: &'a [(String, String)],
}

fn supervise(spec: RunSpec<'_>, mut events: Option<&mut dyn EventSink>) -> Result<Value, ExtError> {
  let RunSpec {
    tool,
    argv,
    cwd,
    timeout,
    sandbox,
    workspace,
    env,
  } = spec;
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
  for (key, value) in env {
    command.env(key, value);
  }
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
  PAUSED.store(false, Ordering::SeqCst);
  let mut child = command
    .spawn()
    .map_err(|error| ExtError::Failed(format!("spawn {program}: {error}")))?;
  let pid = child.id() as libc::pid_t;
  CHILD_PGID.store(pid, Ordering::SeqCst);
  unsafe {
    libc::signal(
      libc::SIGTERM,
      forward_signal as *const () as libc::sighandler_t,
    );
    libc::signal(
      libc::SIGINT,
      forward_signal as *const () as libc::sighandler_t,
    );
    libc::signal(
      libc::SIGUSR1,
      pause_signal as *const () as libc::sighandler_t,
    );
    libc::signal(
      libc::SIGUSR2,
      resume_signal as *const () as libc::sighandler_t,
    );
  }
  if let Some(sink) = events.as_deref_mut() {
    sink.emit("started", json!({"pid": pid}));
  }

  let (chunk_tx, chunk_rx) = channel::<(bool, Vec<u8>)>();
  let out = child
    .stdout
    .take()
    .map(|stream| capture(stream, chunk_tx.clone(), false));
  let err = child
    .stderr
    .take()
    .map(|stream| capture(stream, chunk_tx.clone(), true));
  drop(chunk_tx);

  // wait 必须在独立线程：主线程要边收边发事件。
  let (status_tx, status_rx) = channel();
  let waiter = std::thread::spawn(move || {
    let status = child.wait();
    let _ = status_tx.send(status);
  });

  let (done_tx, done_rx) = channel::<()>();
  let timed_out = Arc::new(Mutex::new(false));
  let flag = timed_out.clone();
  let watchdog = std::thread::spawn(move || {
    // 200ms tick + 暂停期间不累计（v0.9.5 件 4-1）：暂停可以很长，取消仍随时生效。
    let mut remaining = timeout;
    let mut last = Instant::now();
    loop {
      match done_rx.recv_timeout(Duration::from_millis(200)) {
        Ok(()) => break,
        Err(RecvTimeoutError::Timeout) => {
          let now = Instant::now();
          if !PAUSED.load(Ordering::SeqCst) {
            remaining = remaining.saturating_sub(now.duration_since(last));
          }
          last = now;
          if remaining.is_zero() {
            if let Ok(mut flag) = flag.lock() {
              *flag = true;
            }
            kill_group(pid, libc::SIGTERM);
            std::thread::sleep(Duration::from_secs(1));
            kill_group(pid, libc::SIGKILL);
            break;
          }
        }
        Err(RecvTimeoutError::Disconnected) => break,
      }
    }
  });

  let mut emit = |is_err: bool, bytes: &[u8]| {
    if let Some(sink) = events.as_deref_mut() {
      sink.emit(
        "output",
        json!({
          "stream": if is_err { "stderr" } else { "stdout" },
          "chunk": String::from_utf8_lossy(bytes),
        }),
      );
    }
  };

  let mut final_status: Option<std::process::ExitStatus> = None;
  loop {
    match chunk_rx.recv_timeout(Duration::from_millis(50)) {
      Ok((is_err, bytes)) => emit(is_err, &bytes),
      Err(RecvTimeoutError::Timeout) => {
        if final_status.is_none()
          && let Ok(status) = status_rx.try_recv()
        {
          final_status = Some(status.map_err(|error| ExtError::Failed(format!("wait: {error}")))?);
        }
        if final_status.is_some() {
          // 子进程已退出：把 EOF 前管道里的残余收干净（孙进程若还握着管道，最多等 300ms）。
          while let Ok((is_err, bytes)) = chunk_rx.recv_timeout(Duration::from_millis(300)) {
            emit(is_err, &bytes);
          }
          break;
        }
      }
      Err(RecvTimeoutError::Disconnected) => break,
    }
  }
  let status = match final_status {
    Some(status) => status,
    None => status_rx
      .recv()
      .map_err(|_| ExtError::Failed("lost the child status".into()))?
      .map_err(|error| ExtError::Failed(format!("wait: {error}")))?,
  };
  let _ = done_tx.send(());
  let _ = watchdog.join();
  let _ = waiter.join();
  let duration_ms = started.elapsed().as_millis() as u64;
  let timed_out = *timed_out
    .lock()
    .unwrap_or_else(|poisoned| poisoned.into_inner());

  let stdout = out.map(|sink| sink.snapshot()).unwrap_or_default();
  let stderr = err.map(|sink| sink.snapshot()).unwrap_or_default();
  let (cpu_ms, max_rss_bytes) = child_usage();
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

fn capture<R: Read + Send + 'static>(
  stream: R,
  chunks: std::sync::mpsc::Sender<(bool, Vec<u8>)>,
  is_stderr: bool,
) -> Arc<Sink> {
  let sink = Arc::new(Sink::new());
  let writer = sink.clone();
  std::thread::spawn(move || {
    let mut reader = BufReader::new(stream);
    let mut buffer = [0u8; 8192];
    loop {
      match reader.read(&mut buffer) {
        Ok(0) | Err(_) => break,
        Ok(read) => {
          writer.push(&buffer[..read]);
          let _ = chunks.send((is_stderr, buffer[..read].to_vec()));
        }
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

  /// Seatbelt 是可选能力：CI 的 macOS runner 上没有 `/usr/bin/sandbox-exec`
  /// （v0.8.97 发版实测），依赖它的用例跳过而不是判失败——产品路径本来就是
  /// "运行时探测，不可用即明确报错"。
  fn sandbox_available() -> bool {
    Path::new("/usr/bin/sandbox-exec").is_file()
  }

  fn run_supervised(
    tool: &str,
    argv: &[&str],
    timeout_ms: u64,
    sandbox: &str,
    workspace: Option<&str>,
  ) -> Value {
    let argv: Vec<String> = argv.iter().map(|item| item.to_string()).collect();
    supervise(
      RunSpec {
        tool,
        argv: &argv,
        cwd: Some(Path::new("/tmp")),
        timeout: Duration::from_millis(timeout_ms),
        sandbox,
        workspace,
        env: &[],
      },
      None,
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
      // 不能按当前目录：从 /private/tmp 下的 worktree 跑发版时，profile 明确
      // 放行 /private/tmp，测试反而会"写成功"（v0.9.9 发版闸门实际踩到）。
      // 用固定临时根之外的位置；CI/本机都可写，测试结束即删。
      let base = std::env::var_os("DESIRE_SANDBOX_TEST_DIR")
        .map(std::path::PathBuf::from)
        .unwrap_or_else(|| std::path::PathBuf::from("/private/var/tmp"));
      let dir = base.join(format!(".sandbox-test-{tag}-{}", std::process::id()));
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
    if !sandbox_available() {
      eprintln!("skipping: /usr/bin/sandbox-exec unavailable");
      return;
    }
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
    if !sandbox_available() {
      eprintln!("skipping: /usr/bin/sandbox-exec unavailable");
      return;
    }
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
      RunSpec {
        tool: "/bin/echo",
        argv: &[],
        cwd: None,
        timeout: Duration::from_secs(1),
        sandbox: "bogus",
        workspace: None,
        env: &[],
      },
      None,
    );
    assert!(matches!(error, Err(ExtError::Usage(_))));
  }

  struct Collect {
    events: Vec<(String, Value)>,
  }

  impl EventSink for Collect {
    fn emit(&mut self, event: &str, data: Value) {
      self.events.push((event.to_string(), data));
    }
  }

  #[test]
  fn streams_output_events_before_the_result() {
    let mut sink = Collect { events: Vec::new() };
    let argv = [
      "-c".to_string(),
      "echo one; sleep 0.1; echo two".to_string(),
    ];
    let value = supervise(
      RunSpec {
        tool: "/bin/sh",
        argv: &argv,
        cwd: Some(Path::new("/tmp")),
        timeout: Duration::from_secs(5),
        sandbox: "off",
        workspace: None,
        env: &[],
      },
      Some(&mut sink),
    )
    .expect("supervise");
    assert_eq!(value["exitCode"], 0);
    assert!(sink.events.iter().any(|(name, _)| name == "started"));
    let chunks: String = sink
      .events
      .iter()
      .filter(|(name, _)| name == "output")
      .filter_map(|(_, data)| data["chunk"].as_str().map(str::to_string))
      .collect();
    assert!(
      chunks.contains("one") && chunks.contains("two"),
      "chunks: {chunks:?}"
    );
  }

  #[test]
  fn extra_environment_is_applied() {
    let argv = ["-c".to_string(), "echo $DESIRE_JOB_ID".to_string()];
    let value = supervise(
      RunSpec {
        tool: "/bin/sh",
        argv: &argv,
        cwd: Some(Path::new("/tmp")),
        timeout: Duration::from_secs(5),
        sandbox: "off",
        workspace: None,
        env: &[("DESIRE_JOB_ID".to_string(), "job-123".to_string())],
      },
      None,
    )
    .expect("supervise");
    assert!(
      value["stdout"]["head"]
        .as_str()
        .unwrap()
        .contains("job-123")
    );
  }

  #[test]
  fn profile_uses_real_paths_and_network_rule() {
    let readonly = profile("readonly", None).expect("profile");
    assert!(readonly.contains("(deny network*)"));
    // temp_dir 的规范化结果因环境而异（本机 /var/folders/...，CI runner 可能是
    // /tmp 本身），断言"用了规范化后的路径"而不是写死 /private/tmp。
    let temp = std::env::temp_dir();
    let temp = std::fs::canonicalize(&temp).unwrap_or(temp);
    assert!(
      readonly.contains(&format!("(subpath \"{}\"))", temp.display())),
      "profile must allow the canonical temp dir {}: {readonly}",
      temp.display()
    );
    assert!(readonly.contains("/private/tmp"));
    let workspace = profile("workspace", Some("/tmp")).expect("profile");
    assert!(!workspace.contains("(deny network*)"));
  }
}
