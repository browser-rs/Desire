//! 下载引擎（v0.8.97）：Range 多段并发、进度事件、暂停/取消、SHA-256。
//!
//! 长驻服务（`Mode::Service`）：`ready` 事件带总大小与段数，之后每 250ms 一条
//! `progress`；`pause`/`resume`/`cancel` 走 `Context.control`。分段各自写
//! `<path>.partN`，完成后按序拼接并边拼边算 SHA-256；服务器不支持 Range 时
//! 自动退回单连接。取消/失败会清掉分片。

use std::fs::{self, File, OpenOptions};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU8, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, mpsc};
use std::time::{Duration, Instant};

use desire_ext::{Context, EventSink, ExtError, Extension, Mode, Spec};
use futures_util::StreamExt;
use futures_util::stream::FuturesUnordered;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};

const RUN: u8 = 0;
const PAUSE: u8 = 1;
const CANCEL: u8 = 2;
/// 应用退出（stdin EOF）：停止但**保留**分片，供下次启动续传。
const SHUTDOWN: u8 = 3;

const DEFAULT_CONNECTIONS: usize = 4;
const DEFAULT_MIN_SEGMENT: u64 = 1024 * 1024;

/// 下载自身的限速（v0.8.99）：所有分片共用一个令牌桶（债务模型）。
#[derive(Clone)]
struct RateLimiter {
  state: Arc<Mutex<RateState>>,
}

struct RateState {
  rate: f64,
  allowance: f64,
  last: Instant,
}

impl RateLimiter {
  fn new(rate: u64) -> Self {
    Self {
      state: Arc::new(Mutex::new(RateState {
        rate: rate as f64,
        allowance: 0.0,
        last: Instant::now(),
      })),
    }
  }

  fn set_rate(&self, rate: u64) {
    if let Ok(mut state) = self.state.lock() {
      state.rate = rate as f64;
      state.allowance = 0.0;
      state.last = Instant::now();
    }
  }

  fn wait(&self, bytes: usize) {
    let sleep_for = {
      let Ok(mut state) = self.state.lock() else {
        return;
      };
      if state.rate <= 0.0 {
        return;
      }
      let now = Instant::now();
      state.allowance += now.duration_since(state.last).as_secs_f64() * state.rate;
      state.last = now;
      state.allowance = state.allowance.min(state.rate);
      state.allowance -= bytes as f64;
      if state.allowance < 0.0 {
        Duration::from_secs_f64(-state.allowance / state.rate)
      } else {
        Duration::ZERO
      }
    };
    if !sleep_for.is_zero() {
      std::thread::sleep(sleep_for);
    }
  }
}

/// 下载扩展：一个长驻服务，完成/取消时返回结果。
pub struct Download;

impl Extension for Download {
  fn spec(&self) -> Spec {
    Spec {
      name: "download",
      summary: "Download a URL to a file with parallel Range requests, progress events, pause/resume/cancel and a SHA-256. Service: emits ready{total,segments}, progress, paused/resumed, done; control lines pause/resume/cancel.",
      params: json!({
        "type": "object",
        "properties": {
          "url": {"type": "string", "description": "http(s) URL"},
          "path": {"type": "string", "description": "absolute destination file path"},
          "connections": {"type": "integer", "description": "parallel Range requests (default 4; 1 = single stream)"},
          "minSegmentBytes": {"type": "integer", "description": "smaller files use fewer segments (default 1 MiB)"},
          "headers": {"type": "object", "description": "extra request headers (string values)"},
          "proxy": {
            "type": "object",
            "properties": {
              "kind": {"type": "string", "description": "http (CONNECT) or socks5"},
              "host": {"type": "string"},
              "port": {"type": "integer"}
            }
          },
          "expectedSha256": {"type": "string", "description": "fail if the finished file does not match"},
          "keepPartial": {"type": "boolean", "description": "resume from existing <path>.partN files (cross-restart resume)"},
          "expectedTotal": {"type": "integer", "description": "total size from the previous run; a mismatch restarts from scratch"},
          "bytesPerSecond": {"type": "integer", "description": "per-download speed limit in bytes/s (0 = unlimited; stacks with the local proxy throttle)"}
        },
        "required": ["url", "path"]
      }),
      effect: desire_ext::Effect::Writes,
      mode: Mode::Service,
    }
  }

  fn call(&self, _ctx: &Context, _args: Value) -> Result<Value, ExtError> {
    Err(ExtError::Usage("download is a long-running service".into()))
  }

  fn call_streaming(
    &self,
    ctx: &Context,
    args: Value,
    events: &mut dyn EventSink,
  ) -> Result<Value, ExtError> {
    let spec = DownloadSpec::from_json(args)?;
    let state = Arc::new(AtomicU8::new(RUN));
    let limiter = Arc::new(RateLimiter::new(spec.bytes_per_second));
    let (event_tx, event_rx) = mpsc::channel::<Value>();
    let (result_tx, result_rx) = mpsc::channel::<Result<Value, ExtError>>();
    let worker_state = state.clone();
    let worker_limiter = limiter.clone();
    let worker = std::thread::spawn(move || {
      let result = run_transfer(&spec, &event_tx, &worker_state, &worker_limiter);
      let _ = result_tx.send(result);
    });

    let mut finished: Option<Result<Value, ExtError>> = None;
    while finished.is_none() {
      drain_events(&event_rx, events);
      if let Some(message) = ctx.control.recv_timeout(Duration::from_millis(80)) {
        match message.get("control").and_then(Value::as_str) {
          Some("pause") => state.store(PAUSE, Ordering::SeqCst),
          Some("resume") => state.store(RUN, Ordering::SeqCst),
          Some("cancel") => state.store(CANCEL, Ordering::SeqCst),
          Some("shutdown") => state.store(SHUTDOWN, Ordering::SeqCst),
          Some("limit") => {
            if let Some(rate) = message.get("bytesPerSecond").and_then(Value::as_u64) {
              limiter.set_rate(rate);
            }
          }
          _ => {}
        }
      }
      match result_rx.try_recv() {
        Ok(result) => finished = Some(result),
        Err(mpsc::TryRecvError::Disconnected) => {
          finished = Some(Err(ExtError::Failed("download worker exited".into())))
        }
        Err(mpsc::TryRecvError::Empty) => {}
      }
    }
    drain_events(&event_rx, events);
    let _ = worker.join();
    finished.unwrap_or_else(|| Err(ExtError::Failed("download produced no result".into())))
  }
}

fn drain_events(rx: &mpsc::Receiver<Value>, events: &mut dyn EventSink) {
  while let Ok(value) = rx.try_recv() {
    let Some(name) = value.get("event").and_then(Value::as_str) else {
      continue;
    };
    let data = value.get("data").cloned().unwrap_or(Value::Null);
    events.emit(name, data);
  }
}

fn emit(events: &mpsc::Sender<Value>, event: &str, data: Value) {
  let _ = events.send(json!({"event": event, "data": data}));
}

#[derive(Debug)]
struct DownloadSpec {
  url: String,
  path: String,
  connections: usize,
  min_segment: u64,
  headers: Vec<(String, String)>,
  proxy: Option<Value>,
  expected_sha256: Option<String>,
  /// 保留已有 `<path>.partN`，从文件长度续传（跨重启恢复）。
  keep_partial: bool,
  /// 上次看到的总大小；与本次探测不一致 = 资源变了，清分片从头下。
  expected_total: Option<u64>,
  /// 自身限速（0 = 不限；与本地代理的全局节流叠加）。
  bytes_per_second: u64,
}

impl DownloadSpec {
  fn from_json(args: Value) -> Result<Self, ExtError> {
    let url = args
      .get("url")
      .and_then(Value::as_str)
      .map(str::trim)
      .filter(|value| !value.is_empty())
      .ok_or_else(|| ExtError::Usage("missing url".into()))?;
    let parsed =
      reqwest::Url::parse(url).map_err(|error| ExtError::Usage(format!("invalid url: {error}")))?;
    if !matches!(parsed.scheme(), "http" | "https") {
      return Err(ExtError::Usage(format!(
        "unsupported scheme '{}' (only http and https)",
        parsed.scheme()
      )));
    }
    let path = args
      .get("path")
      .and_then(Value::as_str)
      .map(str::trim)
      .filter(|value| !value.is_empty())
      .ok_or_else(|| ExtError::Usage("missing path".into()))?;
    if !Path::new(path).is_absolute() {
      return Err(ExtError::Usage("path must be absolute".into()));
    }
    let connections = args
      .get("connections")
      .and_then(Value::as_u64)
      .unwrap_or(DEFAULT_CONNECTIONS as u64)
      .clamp(1, 16) as usize;
    let min_segment = args
      .get("minSegmentBytes")
      .and_then(Value::as_u64)
      .unwrap_or(DEFAULT_MIN_SEGMENT)
      .clamp(16 * 1024, 64 * 1024 * 1024);
    let headers = args
      .get("headers")
      .and_then(Value::as_object)
      .map(|object| {
        object
          .iter()
          .filter_map(|(name, value)| {
            value
              .as_str()
              .map(|value| (name.clone(), value.to_string()))
          })
          .collect()
      })
      .unwrap_or_default();
    Ok(Self {
      url: url.to_string(),
      path: path.to_string(),
      connections,
      min_segment,
      headers,
      proxy: args.get("proxy").filter(|value| value.is_object()).cloned(),
      expected_sha256: args
        .get("expectedSha256")
        .and_then(Value::as_str)
        .filter(|value| !value.is_empty())
        .map(str::to_string),
      keep_partial: args
        .get("keepPartial")
        .and_then(Value::as_bool)
        .unwrap_or(false),
      expected_total: args
        .get("expectedTotal")
        .and_then(Value::as_u64)
        .filter(|value| *value > 0),
      bytes_per_second: args
        .get("bytesPerSecond")
        .and_then(Value::as_u64)
        .unwrap_or(0),
    })
  }
}

fn run_transfer(
  spec: &DownloadSpec,
  events: &mpsc::Sender<Value>,
  state: &Arc<AtomicU8>,
  limiter: &Arc<RateLimiter>,
) -> Result<Value, ExtError> {
  let runtime = tokio::runtime::Builder::new_current_thread()
    .enable_all()
    .build()
    .map_err(|error| ExtError::Failed(format!("runtime: {error}")))?;
  runtime.block_on(transfer(spec, events, state, limiter))
}

async fn transfer(
  spec: &DownloadSpec,
  events: &mpsc::Sender<Value>,
  state: &Arc<AtomicU8>,
  limiter: &Arc<RateLimiter>,
) -> Result<Value, ExtError> {
  // 先报 ready（服务已起来），再探测——单次下载失败（被代理挡下、404…）
  // 走最终结果，不表现为"服务启动失败"，调用方也就不会因此禁用引擎。
  emit(events, "ready", json!({"started": true}));
  let client = build_client(spec)?;
  let probe = probe(&client, spec).await?;
  if state.load(Ordering::SeqCst) == CANCEL {
    return Ok(json!({"cancelled": true}));
  }
  if state.load(Ordering::SeqCst) == SHUTDOWN {
    return Ok(json!({"shutdown": true, "kept": true}));
  }
  if let Some(parent) = Path::new(&spec.path).parent() {
    let _ = fs::create_dir_all(parent);
  }

  let total = probe.total;
  let segments = if total == 0 {
    Vec::new()
  } else if probe.supports_range {
    plan_segments(total, spec.connections, spec.min_segment)
  } else {
    vec![(0, total - 1)]
  };
  let parts: Vec<PathBuf> = (0..segments.len())
    .map(|index| part_path(&spec.path, index))
    .collect();

  // 续传：总大小与上次不一致、或分片长度越界 → 清掉重下（宁可重下，不拼错文件）。
  let mut restarted = false;
  if let Some(expected) = spec.expected_total
    && expected != total
  {
    restarted = true;
  }
  let keep = spec.keep_partial && !restarted && parts_valid(&parts, &segments);
  if !keep {
    for part in &parts {
      let _ = fs::remove_file(part);
    }
    if spec.keep_partial && spec.expected_total.is_some() {
      restarted = true;
    }
  }
  // 续传时进度从"盘上已有的字节"起算，而不是 0（否则行会先跳回 0 再爬）。
  let initial: u64 = parts
    .iter()
    .map(|part| fs::metadata(part).map(|meta| meta.len()).unwrap_or(0))
    .sum();
  emit(
    events,
    "meta",
    json!({
      "total": total,
      "segments": segments.len(),
      "supportsRange": probe.supports_range,
      "resumable": probe.supports_range,
      "restarted": restarted,
      "received": initial,
    }),
  );

  let received = Arc::new(AtomicU64::new(initial));
  let started = Instant::now();
  let mut paused = false;

  if !segments.is_empty() {
    loop {
      if state.load(Ordering::SeqCst) == CANCEL {
        cleanup(&parts, &spec.path);
        return Ok(json!({"cancelled": true}));
      }
      if state.load(Ordering::SeqCst) == SHUTDOWN {
        return Ok(json!({"shutdown": true, "kept": true}));
      }
      let outcomes = download_round(
        &client, spec, &segments, &parts, state, &received, events, total, limiter,
      )
      .await?;
      if let Some(error) = outcomes.iter().find_map(|outcome| match outcome {
        Outcome::Failed(message) => Some(message.clone()),
        _ => None,
      }) {
        cleanup(&parts, &spec.path);
        return Err(ExtError::Failed(error));
      }
      if outcomes
        .iter()
        .any(|outcome| matches!(outcome, Outcome::Cancelled))
      {
        if state.load(Ordering::SeqCst) == SHUTDOWN {
          return Ok(json!({"shutdown": true, "kept": true}));
        }
        cleanup(&parts, &spec.path);
        return Ok(json!({"cancelled": true}));
      }
      if outcomes
        .iter()
        .any(|outcome| matches!(outcome, Outcome::Paused))
      {
        paused = true;
        emit(
          events,
          "paused",
          json!({"received": received.load(Ordering::Relaxed), "total": total}),
        );
        loop {
          if state.load(Ordering::SeqCst) == CANCEL {
            cleanup(&parts, &spec.path);
            return Ok(json!({"cancelled": true}));
          }
          if state.load(Ordering::SeqCst) == SHUTDOWN {
            return Ok(json!({"shutdown": true, "kept": true}));
          }
          if state.load(Ordering::SeqCst) == RUN {
            break;
          }
          tokio::time::sleep(Duration::from_millis(100)).await;
        }
        emit(
          events,
          "resumed",
          json!({"received": received.load(Ordering::Relaxed), "total": total}),
        );
        continue;
      }
      break;
    }
  }

  let (bytes, sha256) = assemble(&parts, &spec.path)?;
  for part in &parts {
    let _ = fs::remove_file(part);
  }
  if let Some(expected) = &spec.expected_sha256
    && !expected.eq_ignore_ascii_case(&sha256)
  {
    let _ = fs::remove_file(&spec.path);
    return Err(ExtError::Failed(format!(
      "sha256 mismatch: expected {expected}, got {sha256}"
    )));
  }
  let result = json!({
    "path": spec.path,
    "bytes": bytes,
    "sha256": sha256,
    "segments": segments.len(),
    "elapsedMs": started.elapsed().as_millis() as u64,
    "paused": paused,
    "restarted": restarted,
  });
  emit(events, "done", result.clone());
  Ok(result)
}

struct Probe {
  total: u64,
  supports_range: bool,
}

async fn probe(client: &reqwest::Client, spec: &DownloadSpec) -> Result<Probe, ExtError> {
  // 探测只取头部：显式短连接，避免把"未读 body"的连接放回池里，
  // 下一个请求复用时会读到残留字节（IncompleteMessage，v0.8.98 实测）。
  let response = request(client, spec)
    .header(reqwest::header::RANGE, "bytes=0-0")
    .header(reqwest::header::CONNECTION, "close")
    .send()
    .await
    .map_err(|error| request_error(&error))?;
  let status = response.status();
  if status == reqwest::StatusCode::PARTIAL_CONTENT {
    let total = response
      .headers()
      .get(reqwest::header::CONTENT_RANGE)
      .and_then(|value| value.to_str().ok())
      .and_then(parse_content_range_total)
      .ok_or_else(|| ExtError::Failed("206 without a usable Content-Range".into()))?;
    return Ok(Probe {
      total,
      supports_range: true,
    });
  }
  if status.is_success() {
    let total = response.content_length().unwrap_or(0);
    return Ok(Probe {
      total,
      supports_range: false,
    });
  }
  Err(ExtError::Failed(format!("HTTP {}", status.as_u16())))
}

fn request(client: &reqwest::Client, spec: &DownloadSpec) -> reqwest::RequestBuilder {
  let mut request = client
    .get(&spec.url)
    .header(reqwest::header::ACCEPT_ENCODING, "identity");
  for (name, value) in &spec.headers {
    request = request.header(name, value);
  }
  request
}

#[allow(clippy::too_many_arguments)]
async fn download_round(
  client: &reqwest::Client,
  spec: &DownloadSpec,
  segments: &[(u64, u64)],
  parts: &[PathBuf],
  state: &Arc<AtomicU8>,
  received: &Arc<AtomicU64>,
  events: &mpsc::Sender<Value>,
  total: u64,
  limiter: &Arc<RateLimiter>,
) -> Result<Vec<Outcome>, ExtError> {
  let mut futures = FuturesUnordered::new();
  for (index, (start, end)) in segments.iter().enumerate() {
    futures.push(segment_worker(
      client.clone(),
      spec.url.clone(),
      spec.headers.clone(),
      *start,
      *end,
      parts[index].clone(),
      state.clone(),
      received.clone(),
      limiter.clone(),
    ));
  }
  let mut outcomes = Vec::new();
  let mut last_received = received.load(Ordering::Relaxed);
  let mut last_at = Instant::now();
  let mut ticker = tokio::time::interval(Duration::from_millis(250));
  ticker.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Skip);
  while !futures.is_empty() {
    tokio::select! {
      _ = ticker.tick() => {
        let now = received.load(Ordering::Relaxed);
        let elapsed = last_at.elapsed().as_secs_f64().max(0.001);
        let speed = (now.saturating_sub(last_received)) as f64 / elapsed;
        emit(events, "progress", json!({
          "received": now,
          "total": total,
          "speed": speed as u64,
        }));
        last_received = now;
        last_at = Instant::now();
      }
      Some(outcome) = futures.next() => outcomes.push(outcome),
    }
  }
  Ok(outcomes)
}

#[derive(Debug)]
enum Outcome {
  Complete,
  Paused,
  Cancelled,
  Failed(String),
}

#[allow(clippy::too_many_arguments)]
async fn segment_worker(
  client: reqwest::Client,
  url: String,
  headers: Vec<(String, String)>,
  start: u64,
  end: u64,
  part: PathBuf,
  state: Arc<AtomicU8>,
  received: Arc<AtomicU64>,
  limiter: Arc<RateLimiter>,
) -> Outcome {
  let existing = fs::metadata(&part).map(|meta| meta.len()).unwrap_or(0);
  let begin = start + existing;
  if begin > end {
    return Outcome::Complete;
  }
  let mut request = client
    .get(&url)
    .header(reqwest::header::RANGE, format!("bytes={begin}-{end}"))
    .header(reqwest::header::ACCEPT_ENCODING, "identity");
  for (name, value) in &headers {
    request = request.header(name, value);
  }
  let response = match request.send().await {
    Ok(response) => response,
    Err(error) => return Outcome::Failed(format!("{error}")),
  };
  let status = response.status();
  let partial = status == reqwest::StatusCode::PARTIAL_CONTENT;
  if !partial && !(status.is_success() && begin == 0) {
    return Outcome::Failed(format!("HTTP {} for bytes {begin}-{end}", status.as_u16()));
  }
  if partial {
    let matches = response
      .headers()
      .get(reqwest::header::CONTENT_RANGE)
      .and_then(|value| value.to_str().ok())
      .and_then(parse_content_range_start)
      .map(|value| value == begin)
      .unwrap_or(false);
    if !matches {
      return Outcome::Failed(format!("Content-Range does not start at {begin}"));
    }
  }
  let mut file = match OpenOptions::new().create(true).append(true).open(&part) {
    Ok(file) => file,
    Err(error) => return Outcome::Failed(format!("open {}: {error}", part.display())),
  };
  let mut stream = response.bytes_stream();
  while let Some(chunk) = stream.next().await {
    let current = state.load(Ordering::SeqCst);
    if current == CANCEL || current == SHUTDOWN {
      return Outcome::Cancelled;
    }
    if current == PAUSE {
      return Outcome::Paused;
    }
    let chunk = match chunk {
      Ok(chunk) => chunk,
      Err(error) => return Outcome::Failed(format!("{error}")),
    };
    limiter.wait(chunk.len());
    if let Err(error) = file.write_all(&chunk) {
      return Outcome::Failed(format!("write {}: {error}", part.display()));
    }
    received.fetch_add(chunk.len() as u64, Ordering::Relaxed);
  }
  Outcome::Complete
}

fn assemble(parts: &[PathBuf], path: &str) -> Result<(u64, String), ExtError> {
  let mut out =
    File::create(path).map_err(|error| ExtError::Failed(format!("create {path}: {error}")))?;
  let mut hasher = Sha256::new();
  let mut total = 0u64;
  let mut buffer = [0u8; 64 * 1024];
  for part in parts {
    let mut file = File::open(part)
      .map_err(|error| ExtError::Failed(format!("open {}: {error}", part.display())))?;
    loop {
      let read = file
        .read(&mut buffer)
        .map_err(|error| ExtError::Failed(format!("read {}: {error}", part.display())))?;
      if read == 0 {
        break;
      }
      hasher.update(&buffer[..read]);
      out
        .write_all(&buffer[..read])
        .map_err(|error| ExtError::Failed(format!("write {path}: {error}")))?;
      total += read as u64;
    }
  }
  out
    .flush()
    .map_err(|error| ExtError::Failed(format!("flush {path}: {error}")))?;
  Ok((total, hex(hasher.finalize().as_slice())))
}

fn hex(bytes: &[u8]) -> String {
  use std::fmt::Write as _;
  let mut out = String::with_capacity(bytes.len() * 2);
  for byte in bytes {
    let _ = write!(out, "{byte:02x}");
  }
  out
}

/// 现有分片是否还能接着用：每个分片长度不超过对应区间的长度。
fn parts_valid(parts: &[PathBuf], segments: &[(u64, u64)]) -> bool {
  parts.iter().zip(segments).all(|(part, (start, end))| {
    let length = fs::metadata(part).map(|meta| meta.len()).unwrap_or(0);
    length <= end - start + 1
  })
}

fn part_path(path: &str, index: usize) -> PathBuf {
  PathBuf::from(format!("{path}.part{index}"))
}

fn cleanup(parts: &[PathBuf], path: &str) {
  for part in parts {
    let _ = fs::remove_file(part);
  }
  let _ = fs::remove_file(path);
}

fn plan_segments(total: u64, connections: usize, min_segment: u64) -> Vec<(u64, u64)> {
  let count = ((total / min_segment.max(1)).max(1) as usize).min(connections.max(1));
  let chunk = total / count as u64;
  let mut segments = Vec::with_capacity(count);
  let mut start = 0u64;
  for index in 0..count {
    let end = if index + 1 == count {
      total - 1
    } else {
      start + chunk - 1
    };
    segments.push((start, end));
    start = end + 1;
  }
  segments
}

fn parse_content_range_total(value: &str) -> Option<u64> {
  value.rsplit('/').next()?.trim().parse().ok()
}

fn parse_content_range_start(value: &str) -> Option<u64> {
  let rest = value.strip_prefix("bytes ")?.split('/').next()?;
  rest.split('-').next()?.trim().parse().ok()
}

fn is_loopback_url(url: &str) -> bool {
  let Ok(parsed) = reqwest::Url::parse(url) else {
    return false;
  };
  let Some(host) = parsed.host_str() else {
    return false;
  };
  let host = host.trim_start_matches('[').trim_end_matches(']');
  host.eq_ignore_ascii_case("localhost")
    || host
      .parse::<std::net::IpAddr>()
      .map(|ip| ip.is_loopback())
      .unwrap_or(false)
}

fn build_client(spec: &DownloadSpec) -> Result<reqwest::Client, ExtError> {
  let mut builder = reqwest::Client::builder()
    .connect_timeout(Duration::from_secs(15))
    .read_timeout(Duration::from_secs(60))
    .redirect(reqwest::redirect::Policy::limited(10));
  if let Some(proxy) = &spec.proxy {
    builder = builder.proxy(proxy_from_json(proxy)?);
  } else if is_loopback_url(&spec.url) {
    // hyper-util 的 macOS 系统代理读取不认 ExceptionsList：本机服务（含测试
    // fixture）配了系统代理就会被送进代理端口。显式 proxy 参数优先，缺省时
    // 回环地址直连。
    builder = builder.no_proxy();
  }
  builder
    .build()
    .map_err(|error| ExtError::Failed(format!("client: {error}")))
}

fn proxy_from_json(proxy: &Value) -> Result<reqwest::Proxy, ExtError> {
  let kind = proxy
    .get("kind")
    .and_then(Value::as_str)
    .unwrap_or("http")
    .to_ascii_lowercase();
  let host = proxy
    .get("host")
    .and_then(Value::as_str)
    .filter(|host| !host.is_empty())
    .ok_or_else(|| ExtError::Usage("proxy.host missing".into()))?;
  let port = proxy
    .get("port")
    .and_then(Value::as_u64)
    .filter(|port| *port > 0 && *port < 65_536)
    .ok_or_else(|| ExtError::Usage("proxy.port missing".into()))?;
  let scheme = if kind == "socks5" { "socks5h" } else { "http" };
  reqwest::Proxy::all(format!("{scheme}://{host}:{port}"))
    .map_err(|error| ExtError::Usage(format!("bad proxy: {error}")))
}

fn request_error(error: &reqwest::Error) -> ExtError {
  if error.is_timeout() {
    ExtError::Timeout
  } else if error.is_connect() {
    ExtError::Failed(format!("connect: {error}"))
  } else {
    ExtError::Failed(format!("request: {error}"))
  }
}

#[cfg(test)]
mod tests {
  use super::*;
  #[test]
  fn loopback_detection_matches_local_hosts_only() {
    assert!(is_loopback_url("http://127.0.0.1:8888/a"));
    assert!(is_loopback_url("http://localhost:8888/a"));
    assert!(is_loopback_url("http://[::1]:8888/a"));
    assert!(!is_loopback_url("http://192.168.1.2:8888/a"));
    assert!(!is_loopback_url("https://example.com/a"));
    assert!(!is_loopback_url("not a url"));
  }

  use std::net::TcpListener;
  use std::sync::Mutex;

  fn body(length: usize) -> Vec<u8> {
    (0..length).map(|index| (index * 31 % 251) as u8).collect()
  }

  fn sha256(data: &[u8]) -> String {
    let mut hasher = Sha256::new();
    hasher.update(data);
    hex(hasher.finalize().as_slice())
  }

  struct Collector(Arc<Mutex<Vec<(String, Value)>>>);

  impl EventSink for Collector {
    fn emit(&mut self, event: &str, data: Value) {
      self.0.lock().unwrap().push((event.to_string(), data));
    }
  }

  /// 最小 HTTP/1.1 服务器：支持 Range 或忽略 Range；每个连接一个响应后关闭。
  fn serve(content: Vec<u8>, support_range: bool) -> u16 {
    let listener = TcpListener::bind(("127.0.0.1", 0)).expect("bind");
    let port = listener.local_addr().unwrap().port();
    std::thread::spawn(move || {
      for stream in listener.incoming().flatten() {
        let content = content.clone();
        std::thread::spawn(move || {
          let mut stream = stream;
          let mut head = Vec::new();
          let mut buffer = [0u8; 4096];
          while !head.windows(4).any(|window| window == b"\r\n\r\n") {
            let Ok(read) = stream.read(&mut buffer) else {
              return;
            };
            if read == 0 {
              return;
            }
            head.extend_from_slice(&buffer[..read]);
          }
          let head = String::from_utf8_lossy(&head).to_string();
          let range = head
            .lines()
            .find_map(|line| {
              line
                .strip_prefix("Range: bytes=")
                .or_else(|| line.strip_prefix("range: bytes="))
            })
            .and_then(|value| value.split('-').collect::<Vec<_>>().first().copied())
            .and_then(|start| start.trim().parse::<usize>().ok());
          if support_range {
            let start = range.unwrap_or(0);
            let end = head
              .lines()
              .find_map(|line| {
                line
                  .strip_prefix("Range: bytes=")
                  .or_else(|| line.strip_prefix("range: bytes="))
              })
              .and_then(|value| value.split('-').nth(1))
              .and_then(|end| end.trim().parse::<usize>().ok())
              .unwrap_or(content.len().saturating_sub(1))
              .min(content.len().saturating_sub(1));
            let slice = &content[start..=end];
            let response = format!(
              "HTTP/1.1 206 Partial Content\r\nContent-Length: {}\r\nContent-Range: bytes {}-{}/{}\r\nConnection: close\r\n\r\n",
              slice.len(),
              start,
              end,
              content.len()
            );
            let _ = stream.write_all(response.as_bytes());
            let _ = stream.write_all(slice);
          } else {
            let response = format!(
              "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
              content.len()
            );
            let _ = stream.write_all(response.as_bytes());
            let _ = stream.write_all(&content);
          }
        });
      }
    });
    port
  }

  /// 慢速服务器：每 16KB 睡一下，给暂停/取消留出窗口。
  fn serve_slow(content: Vec<u8>) -> u16 {
    let listener = TcpListener::bind(("127.0.0.1", 0)).expect("bind");
    let port = listener.local_addr().unwrap().port();
    std::thread::spawn(move || {
      for stream in listener.incoming().flatten() {
        let content = content.clone();
        std::thread::spawn(move || {
          let mut stream = stream;
          let mut head = Vec::new();
          let mut buffer = [0u8; 4096];
          while !head.windows(4).any(|window| window == b"\r\n\r\n") {
            let Ok(read) = stream.read(&mut buffer) else {
              return;
            };
            if read == 0 {
              return;
            }
            head.extend_from_slice(&buffer[..read]);
          }
          let head = String::from_utf8_lossy(&head).to_string();
          let range = head.lines().find_map(|line| {
            line
              .strip_prefix("Range: bytes=")
              .or_else(|| line.strip_prefix("range: bytes="))
          });
          let (start, end) = match range {
            Some(value) => {
              let mut parts = value.split('-');
              let start = parts
                .next()
                .and_then(|v| v.trim().parse::<usize>().ok())
                .unwrap_or(0);
              let end = parts
                .next()
                .and_then(|v| v.trim().parse::<usize>().ok())
                .unwrap_or(content.len().saturating_sub(1))
                .min(content.len().saturating_sub(1));
              (start, end)
            }
            None => (0, content.len().saturating_sub(1)),
          };
          let slice = &content[start..=end];
          let response = format!(
            "HTTP/1.1 206 Partial Content\r\nContent-Length: {}\r\nContent-Range: bytes {}-{}/{}\r\nConnection: close\r\n\r\n",
            slice.len(),
            start,
            end,
            content.len()
          );
          if stream.write_all(response.as_bytes()).is_err() {
            return;
          }
          for chunk in slice.chunks(16 * 1024) {
            if stream.write_all(chunk).is_err() {
              return;
            }
            std::thread::sleep(std::time::Duration::from_millis(10));
          }
        });
      }
    });
    port
  }

  fn run_with_controls(
    url: &str,
    path: &str,
    connections: usize,
    min_segment: u64,
    controls: Vec<(std::time::Duration, Value)>,
  ) -> (Result<Value, ExtError>, Vec<(String, Value)>) {
    run_with_controls_extra(url, path, connections, min_segment, controls, json!({}))
  }

  fn run_with_controls_extra(
    url: &str,
    path: &str,
    connections: usize,
    min_segment: u64,
    controls: Vec<(std::time::Duration, Value)>,
    extra: Value,
  ) -> (Result<Value, ExtError>, Vec<(String, Value)>) {
    let (control_tx, control_rx) = mpsc::channel();
    let sender = control_tx.clone();
    std::thread::spawn(move || {
      for (delay, message) in controls {
        std::thread::sleep(delay);
        let _ = sender.send(message);
      }
    });
    let ctx = Context {
      deadline: None,
      control: desire_ext::Control::new(control_rx),
    };
    let events = Arc::new(Mutex::new(Vec::new()));
    let mut sink = Collector(events.clone());
    let mut args = json!({
      "url": url,
      "path": path,
      "connections": connections,
      "minSegmentBytes": min_segment,
    });
    if let (Some(target), Some(extra)) = (args.as_object_mut(), extra.as_object()) {
      for (key, value) in extra {
        target.insert(key.clone(), value.clone());
      }
    }
    let result = Download.call_streaming(&ctx, args, &mut sink);
    drop(control_tx);
    let events = events.lock().unwrap().clone();
    (result, events)
  }

  #[test]
  fn pause_and_resume_finish_the_file() {
    let content = body(512 * 1024);
    let port = serve_slow(content.clone());
    let dir = std::env::temp_dir().join(format!("desire-download-pause-{}", std::process::id()));
    let _ = fs::create_dir_all(&dir);
    let path = dir.join("paused.bin");
    let (result, events) = run_with_controls(
      &format!("http://127.0.0.1:{port}/file.bin"),
      path.to_str().unwrap(),
      2,
      64 * 1024,
      vec![
        (
          std::time::Duration::from_millis(80),
          json!({"control": "pause"}),
        ),
        (
          std::time::Duration::from_millis(250),
          json!({"control": "resume"}),
        ),
      ],
    );
    let result = result.expect("download");
    assert_eq!(fs::read(&path).expect("file"), content);
    assert_eq!(result["sha256"].as_str(), Some(sha256(&content).as_str()));
    assert_eq!(result["paused"], json!(true));
    let names: Vec<&str> = events.iter().map(|(name, _)| name.as_str()).collect();
    assert!(names.contains(&"paused"), "{names:?}");
    assert!(names.contains(&"resumed"), "{names:?}");
    let _ = fs::remove_dir_all(&dir);
  }

  #[test]
  fn cancel_stops_and_removes_partials() {
    let content = body(512 * 1024);
    let port = serve_slow(content);
    let dir = std::env::temp_dir().join(format!("desire-download-cancel-{}", std::process::id()));
    let _ = fs::create_dir_all(&dir);
    let path = dir.join("cancelled.bin");
    let (result, _events) = run_with_controls(
      &format!("http://127.0.0.1:{port}/file.bin"),
      path.to_str().unwrap(),
      2,
      64 * 1024,
      vec![(
        std::time::Duration::from_millis(80),
        json!({"control": "cancel"}),
      )],
    );
    let result = result.expect("cancel result");
    assert_eq!(result["cancelled"], json!(true));
    assert!(!path.exists());
    let leftovers: Vec<_> = fs::read_dir(&dir)
      .expect("dir")
      .flatten()
      .map(|entry| entry.file_name().to_string_lossy().to_string())
      .collect();
    assert!(leftovers.is_empty(), "{leftovers:?}");
    let _ = fs::remove_dir_all(&dir);
  }

  fn run(
    url: &str,
    path: &str,
    connections: usize,
    min_segment: u64,
  ) -> (Result<Value, ExtError>, Vec<(String, Value)>) {
    let (control_tx, control_rx) = mpsc::channel();
    let ctx = Context {
      deadline: None,
      control: desire_ext::Control::new(control_rx),
    };
    let events = Arc::new(Mutex::new(Vec::new()));
    let mut sink = Collector(events.clone());
    let result = Download.call_streaming(
      &ctx,
      json!({
        "url": url,
        "path": path,
        "connections": connections,
        "minSegmentBytes": min_segment,
      }),
      &mut sink,
    );
    drop(control_tx);
    let events = events.lock().unwrap().clone();
    (result, events)
  }

  #[test]
  fn segments_parallel_download_and_hash() {
    let content = body(512 * 1024);
    let port = serve(content.clone(), true);
    let dir = std::env::temp_dir().join(format!("desire-download-{}", std::process::id()));
    let _ = fs::create_dir_all(&dir);
    let path = dir.join("segments.bin");
    let (result, events) = run(
      &format!("http://127.0.0.1:{port}/file.bin"),
      path.to_str().unwrap(),
      4,
      64 * 1024,
    );
    let result = result.expect("download");
    assert_eq!(fs::read(&path).expect("file"), content);
    assert_eq!(result["bytes"].as_u64(), Some(content.len() as u64));
    assert_eq!(result["sha256"].as_str(), Some(sha256(&content).as_str()));
    assert!(result["segments"].as_u64().unwrap_or(0) >= 2);
    let names: Vec<&str> = events.iter().map(|(name, _)| name.as_str()).collect();
    assert!(names.contains(&"ready"), "{names:?}");
    assert!(names.contains(&"done"), "{names:?}");
    assert!(
      events.iter().any(|(name, _)| name == "progress"),
      "{names:?}"
    );
    let _ = fs::remove_dir_all(&dir);
  }

  #[test]
  fn falls_back_to_single_stream_without_range() {
    let content = body(128 * 1024);
    let port = serve(content.clone(), false);
    let dir = std::env::temp_dir().join(format!("desire-download-single-{}", std::process::id()));
    let _ = fs::create_dir_all(&dir);
    let path = dir.join("single.bin");
    let (result, events) = run(
      &format!("http://127.0.0.1:{port}/file.bin"),
      path.to_str().unwrap(),
      4,
      64 * 1024,
    );
    let result = result.expect("download");
    assert_eq!(fs::read(&path).expect("file"), content);
    assert_eq!(result["segments"].as_u64(), Some(1));
    let meta = events
      .iter()
      .find(|(name, _)| name == "meta")
      .map(|(_, data)| data.clone())
      .expect("meta");
    assert_eq!(meta["supportsRange"], json!(false));
    let _ = fs::remove_dir_all(&dir);
  }

  #[test]
  fn checksum_mismatch_fails_and_removes_the_file() {
    let content = body(64 * 1024);
    let port = serve(content.clone(), true);
    let dir = std::env::temp_dir().join(format!("desire-download-sha-{}", std::process::id()));
    let _ = fs::create_dir_all(&dir);
    let path = dir.join("bad.bin");
    let (control_tx, control_rx) = mpsc::channel();
    let ctx = Context {
      deadline: None,
      control: desire_ext::Control::new(control_rx),
    };
    let events = Arc::new(Mutex::new(Vec::new()));
    let mut sink = Collector(events);
    let result = Download.call_streaming(
      &ctx,
      json!({
        "url": format!("http://127.0.0.1:{port}/file.bin"),
        "path": path.to_str().unwrap(),
        "expectedSha256": "deadbeef",
      }),
      &mut sink,
    );
    drop(control_tx);
    assert!(result.is_err(), "{result:?}");
    assert!(!path.exists());
    let _ = fs::remove_dir_all(&dir);
  }

  #[test]
  fn shutdown_keeps_parts_and_resume_finishes() {
    let content = body(512 * 1024);
    let total = content.len() as u64;
    let port = serve_slow(content.clone());
    let dir = std::env::temp_dir().join(format!("desire-download-resume-{}", std::process::id()));
    let _ = fs::create_dir_all(&dir);
    let path = dir.join("resume.bin");
    let url = format!("http://127.0.0.1:{port}/file.bin");

    // 第一次：下到一半收到 shutdown（应用退出）——分片必须保留。
    let (first, _) = run_with_controls(
      &url,
      path.to_str().unwrap(),
      2,
      64 * 1024,
      vec![(
        std::time::Duration::from_millis(80),
        json!({"control": "shutdown"}),
      )],
    );
    let first = first.expect("shutdown result");
    assert_eq!(first["shutdown"], json!(true), "{first}");
    let kept: u64 = (0..2)
      .map(|index| {
        fs::metadata(part_path(path.to_str().unwrap(), index))
          .map(|meta| meta.len())
          .unwrap_or(0)
      })
      .sum();
    assert!(kept > 0, "shutdown must keep partial files");

    // 第二次：keepPartial + 上次总大小 → 从分片长度续传并完成。
    let (second, _) = run_with_controls_extra(
      &url,
      path.to_str().unwrap(),
      2,
      64 * 1024,
      vec![],
      json!({"keepPartial": true, "expectedTotal": total}),
    );
    let second = second.expect("resume result");
    assert_eq!(second["restarted"], json!(false), "{second}");
    assert_eq!(fs::read(&path).expect("file"), content);
    assert_eq!(second["sha256"].as_str(), Some(sha256(&content).as_str()));
    let _ = fs::remove_dir_all(&dir);
  }

  #[test]
  fn expected_total_mismatch_restarts_from_scratch() {
    let content = body(512 * 1024);
    let port = serve_slow(content.clone());
    let dir = std::env::temp_dir().join(format!("desire-download-restart-{}", std::process::id()));
    let _ = fs::create_dir_all(&dir);
    let path = dir.join("restart.bin");
    let url = format!("http://127.0.0.1:{port}/file.bin");

    let (first, _) = run_with_controls(
      &url,
      path.to_str().unwrap(),
      2,
      64 * 1024,
      vec![(
        std::time::Duration::from_millis(80),
        json!({"control": "shutdown"}),
      )],
    );
    assert_eq!(first.expect("shutdown")["shutdown"], json!(true));

    // 上次总大小对不上（资源变了）：清分片从头下，最终文件仍正确。
    let (second, _) = run_with_controls_extra(
      &url,
      path.to_str().unwrap(),
      2,
      64 * 1024,
      vec![],
      json!({"keepPartial": true, "expectedTotal": 999_999}),
    );
    let second = second.expect("restart result");
    assert_eq!(second["restarted"], json!(true), "{second}");
    assert_eq!(fs::read(&path).expect("file"), content);
    let _ = fs::remove_dir_all(&dir);
  }

  #[test]
  fn rate_limit_slows_the_download() {
    let content = body(512 * 1024);
    let port = serve(content.clone(), true);
    let dir = std::env::temp_dir().join(format!("desire-download-limit-{}", std::process::id()));
    let _ = fs::create_dir_all(&dir);
    let path = dir.join("limited.bin");
    let started = Instant::now();
    let (result, _) = run_with_controls_extra(
      &format!("http://127.0.0.1:{port}/file.bin"),
      path.to_str().unwrap(),
      1,
      64 * 1024,
      vec![],
      json!({"bytesPerSecond": 100_000}),
    );
    let result = result.expect("download");
    let elapsed = started.elapsed();
    assert!(
      elapsed >= Duration::from_millis(3500),
      "512KB at 100KB/s should take ≥3.5s, took {elapsed:?}"
    );
    assert_eq!(result["sha256"].as_str(), Some(sha256(&content).as_str()));
    let _ = fs::remove_dir_all(&dir);
  }

  #[test]
  fn limit_control_changes_speed_live() {
    let content = body(1024 * 1024);
    let port = serve(content.clone(), true);
    let dir =
      std::env::temp_dir().join(format!("desire-download-limit-live-{}", std::process::id()));
    let _ = fs::create_dir_all(&dir);
    let path = dir.join("live.bin");
    let started = Instant::now();
    let (result, _) = run_with_controls_extra(
      &format!("http://127.0.0.1:{port}/file.bin"),
      path.to_str().unwrap(),
      1,
      64 * 1024,
      vec![(
        Duration::from_millis(300),
        json!({"control": "limit", "bytesPerSecond": 0}),
      )],
      json!({"bytesPerSecond": 200_000}),
    );
    let result = result.expect("download");
    let elapsed = started.elapsed();
    assert!(
      elapsed < Duration::from_millis(2500),
      "lifting the limit should finish 1MB quickly, took {elapsed:?}"
    );
    assert_eq!(result["sha256"].as_str(), Some(sha256(&content).as_str()));
    let _ = fs::remove_dir_all(&dir);
  }

  #[test]
  fn segment_planning_splits_and_caps() {
    let segments = plan_segments(4 * 1024 * 1024, 4, 1024 * 1024);
    assert_eq!(segments.len(), 4);
    assert_eq!(segments.first(), Some(&(0, 1024 * 1024 - 1)));
    assert_eq!(
      segments.last().map(|(_, end)| *end),
      Some(4 * 1024 * 1024 - 1)
    );
    let small = plan_segments(512 * 1024, 8, 1024 * 1024);
    assert_eq!(small.len(), 1);
  }
}
