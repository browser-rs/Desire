//! `proxy`：本地网络代理（批 3a，不碰 TLS）。
//!
//! 只监听 `127.0.0.1` 的随机端口，app 把它写进 `WKWebsiteDataStore.proxyConfigurations`。
//! 能力：
//! - **节流**：每连接每个方向按字节限速（令牌桶），并可注入延迟——补上"WebKit 无 API"
//!   的真网络节流与下载限速；
//! - **主机规则**：阻断 / 只放行（HTTPS 只能看到 CONNECT 的 host，如实标注）；
//! - **账本**：按 host 记字节与连接数；
//! - **上游串联**：用户自己的 HTTP CONNECT / SOCKS5 代理作为上游，不丢现有功能。
//!
//! 不做 MITM：响应 mock / 请求头改写需要本地 CA，那是 3b（单独审定）。

use std::collections::HashMap;
use std::io::{self, Read, Write};
use std::net::{IpAddr, Shutdown, SocketAddr, TcpListener, TcpStream};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::mpsc::{Receiver, Sender, channel};
use std::sync::{Arc, Mutex, RwLock};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use desire_ext::{Context, Effect, EventSink, ExtError, Extension, Mode, Spec};
use serde_json::{Value, json};

pub mod mitm;

pub struct Proxy;

impl Extension for Proxy {
  fn spec(&self) -> Spec {
    Spec {
      name: "proxy",
      summary: "Local HTTP/CONNECT proxy (127.0.0.1) with byte throttling, host rules and a traffic ledger. Service: emits ready{port}, then runs until stdin closes.",
      params: json!({
        "type": "object",
        "properties": {
          "upstream": {
            "type": "object",
            "properties": {
              "kind": {"type": "string", "description": "http (CONNECT) or socks5"},
              "host": {"type": "string"},
              "port": {"type": "integer"}
            }
          },
          "throttle": {
            "type": "object",
            "properties": {
              "bytesPerSecond": {"type": "integer", "description": "0 = unlimited"},
              "latencyMs": {"type": "integer"},
              "jitterMs": {"type": "integer"},
              "hosts": {"type": "array", "items": {"type": "string"}, "description": "only throttle these hosts (empty = all)"}
            }
          },
          "rules": {
            "type": "object",
            "properties": {
              "blockHosts": {"type": "array", "items": {"type": "string"}},
              "allowHosts": {"type": "array", "items": {"type": "string"}}
            }
          },
          "dns": {
            "type": "object",
            "description": "Optional DNS over HTTPS for proxied public traffic; loopback/private hosts bypass the proxy. provider presets use built-in bootstrap IPs; custom requires https://host[/path]",
            "properties": {
              "mode": {"type": "string", "description": "system (default) or doh"},
              "provider": {"type": "string", "description": "cloudflare | quad9 | google | custom"},
              "url": {"type": "string", "description": "custom https DoH endpoint"},
              "timeoutMs": {"type": "integer", "description": "lookup timeout (1000-15000, default 5000)"},
              "fallbackToSystem": {"type": "boolean", "description": "fall back to system DNS when DoH fails (default true)"}
            }
          },
          "mitm": {
            "type": "object",
            "description": "HTTPS inspection (3b): local CA terminates TLS for matching hosts; supports response mocks, request header overrides and URL-level logging",
            "properties": {
              "certPem": {"type": "string"},
              "keyPem": {"type": "string"},
              "hosts": {"type": "array", "items": {"type": "string"}},
              "excludeHosts": {"type": "array", "items": {"type": "string"}, "description": "hosts to tunnel without inspection (certificate pinning / WebSockets)"},
              "mocks": {"type": "array", "items": {"type": "object"}},
              "requestHeaders": {"type": "array", "items": {"type": "object"}},
              "upstreamCaPem": {"type": "string"}
            }
          }
        }
      }),
      effect: Effect::Writes,
      mode: Mode::Service,
    }
  }

  fn call(&self, _ctx: &Context, _args: Value) -> Result<Value, ExtError> {
    Err(ExtError::Usage("proxy is a long-running service".into()))
  }

  fn call_streaming(
    &self,
    ctx: &Context,
    args: Value,
    events: &mut dyn EventSink,
  ) -> Result<Value, ExtError> {
    let config = Config::from_json(&args)?;
    let (event_tx, event_rx) = channel::<Value>();
    let mut server = ProxyServer::start(config, event_tx)?;
    events.emit("ready", json!({"port": server.port}));

    let mut stopped = false;
    while !stopped {
      drain_events(&event_rx, events);
      if let Some(message) = ctx.control.recv_timeout(Duration::from_millis(100)) {
        match message.get("control").and_then(Value::as_str) {
          Some("shutdown") => stopped = true,
          Some("throttle") => {
            if let Some(data) = message.get("data") {
              server.update_throttle(data);
            }
          }
          Some("rules") => {
            if let Some(data) = message.get("data") {
              server.update_rules(data);
            }
          }
          Some("resolveBreakpoint") => {
            if let Some(id) = message.get("id").and_then(Value::as_u64) {
              let action = message
                .get("action")
                .and_then(Value::as_str)
                .unwrap_or("allow");
              let decision = match action {
                "block" => mitm::BreakpointDecision::Block,
                "mock" => mitm::BreakpointDecision::Mock {
                  status: message.get("status").and_then(Value::as_u64).unwrap_or(200) as u16,
                  content_type: message
                    .get("contentType")
                    .and_then(Value::as_str)
                    .unwrap_or("application/json")
                    .to_string(),
                  body: message
                    .get("body")
                    .and_then(Value::as_str)
                    .unwrap_or("{}")
                    .to_string(),
                },
                "modify" => mitm::BreakpointDecision::Modify {
                  headers: message
                    .get("headers")
                    .and_then(Value::as_object)
                    .map(|object| {
                      object
                        .iter()
                        .map(|(name, value)| {
                          (name.clone(), value.as_str().unwrap_or("").to_string())
                        })
                        .collect()
                    })
                    .unwrap_or_default(),
                  request_body: message
                    .get("requestBody")
                    .and_then(Value::as_str)
                    .map(str::to_string),
                  response_body: message
                    .get("responseBody")
                    .and_then(Value::as_str)
                    .map(str::to_string),
                },
                _ => mitm::BreakpointDecision::Allow,
              };
              let resolved = server.breakpoints.resolve(id, decision);
              events.emit(
                "breakpointResolved",
                json!({"id": id, "resolved": resolved}),
              );
            }
          }
          Some("stats") => events.emit("stats", server.stats()),
          _ => {}
        }
      }
    }
    server.stop();
    drain_events(&event_rx, events);
    Ok(json!({"stopped": true, "stats": server.stats()}))
  }
}

/// 生成本地 MITM CA（一次性）：证书与私钥交给 Swift 存钥匙串。
pub struct MitmCa;

impl Extension for MitmCa {
  fn spec(&self) -> Spec {
    Spec {
      name: "mitm-ca",
      summary: "Generate a local CA (certPem + keyPem) used for HTTPS inspection. Store the key in the Keychain; never log it.",
      params: json!({"type": "object", "properties": {}}),
      effect: Effect::Writes,
      mode: Mode::OneShot,
    }
  }

  fn call(&self, _ctx: &Context, _args: Value) -> Result<Value, ExtError> {
    let (cert_pem, key_pem) = mitm::generate_ca().map_err(ExtError::Failed)?;
    Ok(json!({"certPem": cert_pem, "keyPem": key_pem}))
  }
}

fn drain_events(rx: &Receiver<Value>, events: &mut dyn EventSink) {
  while let Ok(value) = rx.try_recv() {
    let name = value
      .get("event")
      .and_then(Value::as_str)
      .unwrap_or("event")
      .to_string();
    let data = value.get("data").cloned().unwrap_or(Value::Null);
    events.emit(&name, data);
  }
}

// MARK: - 配置

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum UpstreamKind {
  Http,
  Socks5,
}

#[derive(Clone, Debug)]
struct Upstream {
  kind: UpstreamKind,
  host: String,
  port: u16,
  username: Option<String>,
  password: Option<String>,
}

#[derive(Clone, Debug)]
struct DnsConfig {
  provider: String,
  custom_url: Option<String>,
  timeout_ms: u64,
  fallback_to_system: bool,
}

impl DnsConfig {
  fn from_json(value: Option<&Value>) -> Result<Option<Self>, ExtError> {
    let Some(value) = value else { return Ok(None) };
    let mode = value
      .get("mode")
      .and_then(Value::as_str)
      .unwrap_or("system")
      .to_ascii_lowercase();
    if mode == "system" {
      return Ok(None);
    }
    if mode != "doh" {
      return Err(ExtError::Usage("dns.mode must be system or doh".into()));
    }
    let provider = value
      .get("provider")
      .and_then(Value::as_str)
      .unwrap_or("cloudflare")
      .to_ascii_lowercase();
    if !["cloudflare", "quad9", "google", "custom"].contains(&provider.as_str()) {
      return Err(ExtError::Usage(format!(
        "unsupported DoH provider '{provider}'"
      )));
    }
    let custom_url = value
      .get("url")
      .and_then(Value::as_str)
      .map(str::trim)
      .filter(|value| !value.is_empty())
      .map(str::to_string);
    if provider == "custom" && custom_url.is_none() {
      return Err(ExtError::Usage(
        "dns.url is required for a custom DoH provider".into(),
      ));
    }
    let timeout_ms = value
      .get("timeoutMs")
      .and_then(Value::as_u64)
      .unwrap_or(5_000)
      .clamp(1_000, 15_000);
    let fallback_to_system = value
      .get("fallbackToSystem")
      .and_then(Value::as_bool)
      .unwrap_or(true);
    Ok(Some(Self {
      provider,
      custom_url,
      timeout_ms,
      fallback_to_system,
    }))
  }
}

#[derive(Clone, Debug, Default)]
struct Throttle {
  bytes_per_second: u64,
  latency_ms: u64,
  jitter_ms: u64,
  /// 只对这些主机限速（空 = 全部；相等或子域后缀，与 Rules 同口径）。
  hosts: Vec<String>,
}

impl Throttle {
  fn applies_to(&self, host: &str) -> bool {
    if self.hosts.is_empty() {
      return true;
    }
    let host = host.to_ascii_lowercase();
    self.hosts.iter().any(|pattern| {
      let pattern = pattern.to_ascii_lowercase();
      host == pattern || host.ends_with(&format!(".{pattern}"))
    })
  }
}

#[derive(Clone, Debug, Default)]
struct Rules {
  block_hosts: Vec<String>,
  allow_hosts: Vec<String>,
}

impl Rules {
  fn verdict(&self, host: &str) -> bool {
    let host = host.to_ascii_lowercase();
    let matches = |pattern: &String| {
      let pattern = pattern.to_ascii_lowercase();
      host == pattern || host.ends_with(&format!(".{pattern}"))
    };
    if self.block_hosts.iter().any(matches) {
      return false;
    }
    if !self.allow_hosts.is_empty() {
      return self.allow_hosts.iter().any(matches);
    }
    true
  }
}

#[derive(Clone, Debug)]
struct Config {
  upstream: Option<Upstream>,
  throttle: Throttle,
  rules: Rules,
  mitm: Option<mitm::MitmConfig>,
  dns: Option<DnsConfig>,
}

impl Config {
  fn from_json(args: &Value) -> Result<Self, ExtError> {
    let upstream = args
      .get("upstream")
      .and_then(Value::as_object)
      .and_then(|object| {
        let host = object.get("host").and_then(Value::as_str)?;
        let port = object.get("port").and_then(Value::as_u64)? as u16;
        let kind = match object.get("kind").and_then(Value::as_str).unwrap_or("http") {
          "socks5" => UpstreamKind::Socks5,
          _ => UpstreamKind::Http,
        };
        Some(Upstream {
          kind,
          host: host.to_string(),
          port,
          username: object
            .get("username")
            .and_then(Value::as_str)
            .filter(|value| !value.is_empty())
            .map(str::to_string),
          password: object
            .get("password")
            .and_then(Value::as_str)
            .map(str::to_string),
        })
      });
    let throttle = args
      .get("throttle")
      .map(|value| Throttle {
        bytes_per_second: value
          .get("bytesPerSecond")
          .and_then(Value::as_u64)
          .unwrap_or(0),
        latency_ms: value.get("latencyMs").and_then(Value::as_u64).unwrap_or(0),
        jitter_ms: value.get("jitterMs").and_then(Value::as_u64).unwrap_or(0),
        hosts: string_list(value.get("hosts")),
      })
      .unwrap_or_default();
    let rules = args
      .get("rules")
      .map(|value| Rules {
        block_hosts: string_list(value.get("blockHosts")),
        allow_hosts: string_list(value.get("allowHosts")),
      })
      .unwrap_or_default();
    Ok(Self {
      upstream,
      throttle,
      rules,
      mitm: args.get("mitm").and_then(mitm::MitmConfig::from_json),
      dns: DnsConfig::from_json(args.get("dns"))?,
    })
  }
}

fn string_list(value: Option<&Value>) -> Vec<String> {
  value
    .and_then(Value::as_array)
    .map(|items| {
      items
        .iter()
        .filter_map(Value::as_str)
        .map(str::to_string)
        .collect()
    })
    .unwrap_or_default()
}

// MARK: - 服务

struct DohResolver {
  runtime: tokio::runtime::Runtime,
  resolver: hickory_resolver::TokioResolver,
}

impl DohResolver {
  fn new(config: &DnsConfig) -> Result<Self, ExtError> {
    let resolver_config = match config.provider.as_str() {
      "cloudflare" => {
        hickory_resolver::config::ResolverConfig::https(&hickory_resolver::config::CLOUDFLARE)
      }
      "quad9" => hickory_resolver::config::ResolverConfig::https(&hickory_resolver::config::QUAD9),
      "google" => {
        hickory_resolver::config::ResolverConfig::https(&hickory_resolver::config::GOOGLE)
      }
      "custom" => custom_doh_config(
        config
          .custom_url
          .as_deref()
          .ok_or_else(|| ExtError::Usage("missing custom DoH URL".into()))?,
      )?,
      other => {
        return Err(ExtError::Usage(format!(
          "unsupported DoH provider '{other}'"
        )));
      }
    };
    let mut opts = hickory_resolver::config::ResolverOpts::default();
    opts.timeout = Duration::from_millis(config.timeout_ms);
    opts.attempts = 1;
    opts.cache_size = 512;
    opts.use_hosts_file = hickory_resolver::config::ResolveHosts::Never;
    let runtime = tokio::runtime::Builder::new_multi_thread()
      .worker_threads(2)
      .enable_all()
      .build()
      .map_err(|error| ExtError::Failed(format!("DoH runtime: {error}")))?;
    let resolver = hickory_resolver::Resolver::builder_with_config(
      resolver_config,
      hickory_resolver::net::runtime::TokioRuntimeProvider::default(),
    )
    .with_options(opts)
    .build()
    .map_err(|error| ExtError::Failed(format!("DoH resolver: {error}")))?;
    Ok(Self { runtime, resolver })
  }

  fn resolve(&self, host: &str) -> Result<Vec<IpAddr>, ExtError> {
    let lookup = self
      .runtime
      .block_on(self.resolver.lookup_ip(host))
      .map_err(|error| ExtError::Failed(format!("DoH lookup {host}: {error}")))?;
    Ok(lookup.iter().collect())
  }
}

fn custom_doh_config(raw: &str) -> Result<hickory_resolver::config::ResolverConfig, ExtError> {
  use std::net::ToSocketAddrs;
  let rest = raw
    .strip_prefix("https://")
    .ok_or_else(|| ExtError::Usage("custom DoH URL must start with https://".into()))?;
  let (authority, path) = match rest.find('/') {
    Some(index) => (&rest[..index], &rest[index..]),
    None => (rest, "/dns-query"),
  };
  if authority.is_empty() || authority.contains(':') {
    return Err(ExtError::Usage(
      "custom DoH URL must be https://host[/path] (port not supported)".into(),
    ));
  }
  let path = if path.is_empty() { "/dns-query" } else { path };
  let ip = if let Ok(ip) = authority.parse::<IpAddr>() {
    ip
  } else {
    // 自定义 endpoint 的 host 需要一次系统解析；provider 预设使用内置
    // bootstrap IP，不依赖系统 DNS。
    (authority, 443u16)
      .to_socket_addrs()
      .map_err(|error| ExtError::Failed(format!("custom DoH host: {error}")))?
      .next()
      .ok_or_else(|| ExtError::Failed("custom DoH host resolved to no address".into()))?
      .ip()
  };
  let server = hickory_resolver::config::NameServerConfig::https(
    ip,
    Arc::from(authority),
    Some(Arc::from(path)),
  );
  Ok(hickory_resolver::config::ResolverConfig::from_name_servers(
    vec![server],
  ))
}

struct DnsRuntime {
  resolver: Option<DohResolver>,
  fallback_to_system: bool,
  queries: AtomicU64,
  failures: AtomicU64,
  fallbacks: AtomicU64,
}

impl DnsRuntime {
  fn from_config(config: Option<&DnsConfig>) -> Result<Self, ExtError> {
    let Some(config) = config else {
      return Ok(Self::system());
    };
    Ok(Self {
      resolver: Some(DohResolver::new(config)?),
      fallback_to_system: config.fallback_to_system,
      queries: AtomicU64::new(0),
      failures: AtomicU64::new(0),
      fallbacks: AtomicU64::new(0),
    })
  }

  fn system() -> Self {
    Self {
      resolver: None,
      fallback_to_system: true,
      queries: AtomicU64::new(0),
      failures: AtomicU64::new(0),
      fallbacks: AtomicU64::new(0),
    }
  }

  fn connect(&self, host: &str, port: u16, events: &Sender<Value>) -> io::Result<TcpStream> {
    let Some(resolver) = self.resolver.as_ref() else {
      return TcpStream::connect((host, port));
    };
    if host.parse::<IpAddr>().is_ok() {
      return TcpStream::connect((host, port));
    }
    match resolver.resolve(host) {
      Ok(addresses) if !addresses.is_empty() => {
        self.queries.fetch_add(1, Ordering::Relaxed);
        let _ = events.send(json!({
          "event": "dns",
          "data": {"status": "ok"}
        }));
        let mut last: Option<io::Error> = None;
        // IPv4 优先，并且给每个地址一个短超时：IPv6 不可达时不能把整条
        // 请求拖到系统 connect 超时（v0.9.10 实测 example.com 20s 超时）。
        let mut ordered = addresses;
        ordered.sort_by_key(|address| !address.is_ipv4());
        for address in ordered {
          match TcpStream::connect_timeout(&SocketAddr::new(address, port), Duration::from_secs(4))
          {
            Ok(stream) => return Ok(stream),
            Err(error) => last = Some(error),
          }
        }
        Err(last.unwrap_or_else(|| io::Error::other("DoH returned no usable address")))
      }
      Ok(_) => {
        self.failures.fetch_add(1, Ordering::Relaxed);
        self.fallback(host, port, events, "empty")
      }
      Err(error) => {
        self.failures.fetch_add(1, Ordering::Relaxed);
        let _ = events.send(json!({
          "event": "dns",
          "data": {"status": "failed", "message": error.message()}
        }));
        self.fallback(host, port, events, "error")
      }
    }
  }

  fn fallback(
    &self,
    host: &str,
    port: u16,
    events: &Sender<Value>,
    reason: &str,
  ) -> io::Result<TcpStream> {
    if !self.fallback_to_system {
      return Err(io::Error::other(format!("DoH failed ({reason})")));
    }
    self.fallbacks.fetch_add(1, Ordering::Relaxed);
    let _ = events.send(json!({
      "event": "dns",
      "data": {"status": "fallback", "reason": reason}
    }));
    TcpStream::connect((host, port))
  }
}

pub struct ProxyServer {
  pub port: u16,
  config: Arc<RwLock<Config>>,
  ledger: Arc<Mutex<HashMap<String, u64>>>,
  connections: Arc<AtomicU64>,
  blocked: Arc<AtomicU64>,
  shutdown: Arc<AtomicBool>,
  /// 所有连接/方向共用的令牌桶（按主机节流时只有命中的连接使用它）。
  shared: SharedLimiter,
  /// URL 断点运行时（挂起请求等决策；v0.8.100）。
  breakpoints: Arc<mitm::BreakpointRuntime>,
  accept_thread: Option<std::thread::JoinHandle<()>>,
}

impl ProxyServer {
  fn start(config: Config, events: Sender<Value>) -> Result<Self, ExtError> {
    let listener = TcpListener::bind(("127.0.0.1", 0))
      .map_err(|error| ExtError::Failed(format!("bind: {error}")))?;
    listener
      .set_nonblocking(true)
      .map_err(|error| ExtError::Failed(format!("nonblocking: {error}")))?;
    let port = listener
      .local_addr()
      .map_err(|error| ExtError::Failed(format!("addr: {error}")))?
      .port();
    let mitm = config
      .mitm
      .clone()
      .map(|value| Arc::new(mitm::Mitm::new(value)));
    let dns_config = config.dns.clone();
    let config = Arc::new(RwLock::new(config));
    let ledger: Arc<Mutex<HashMap<String, u64>>> = Arc::new(Mutex::new(HashMap::new()));
    let connections = Arc::new(AtomicU64::new(0));
    let blocked = Arc::new(AtomicU64::new(0));
    let shutdown = Arc::new(AtomicBool::new(false));
    let breakpoints = Arc::new(mitm::BreakpointRuntime::new(events.clone()));
    let dns = Arc::new(DnsRuntime::from_config(dns_config.as_ref())?);
    let shared = SharedLimiter::new(
      config
        .read()
        .map(|value| value.throttle.bytes_per_second)
        .unwrap_or(0),
    );

    let accept_thread = {
      let config = config.clone();
      let mitm = mitm.clone();
      let ledger = ledger.clone();
      let connections = connections.clone();
      let blocked = blocked.clone();
      let shutdown = shutdown.clone();
      let events = events.clone();
      let shared = shared.clone();
      let breakpoints = breakpoints.clone();
      let dns = dns.clone();
      std::thread::spawn(move || {
        while !shutdown.load(Ordering::SeqCst) {
          match listener.accept() {
            Ok((stream, _)) => {
              // macOS 上 accept() 会继承监听端的非阻塞标志，必须显式改回阻塞，
              // 否则转发线程一读就 WouldBlock、连接立刻被关。
              if stream.set_nonblocking(false).is_err() {
                continue;
              }
              let config = config.clone();
              let mitm = mitm.clone();
              let ledger = ledger.clone();
              let connections = connections.clone();
              let blocked = blocked.clone();
              let events = events.clone();
              let shutdown = shutdown.clone();
              let shared = shared.clone();
              let breakpoints = breakpoints.clone();
              let dns = dns.clone();
              std::thread::spawn(move || {
                if let Err(error) = handle_connection(
                  stream,
                  config,
                  mitm,
                  ledger,
                  connections,
                  blocked,
                  events,
                  shutdown,
                  shared,
                  breakpoints,
                  dns,
                ) {
                  let _ = error;
                }
              });
            }
            Err(ref error) if error.kind() == io::ErrorKind::WouldBlock => {
              std::thread::sleep(Duration::from_millis(25));
            }
            Err(_) => break,
          }
        }
      })
    };

    Ok(Self {
      port,
      config,
      ledger,
      connections,
      blocked,
      shutdown,
      shared,
      breakpoints,
      accept_thread: Some(accept_thread),
    })
  }

  fn update_throttle(&self, data: &Value) {
    if let Ok(mut config) = self.config.write() {
      config.throttle = Throttle {
        bytes_per_second: data
          .get("bytesPerSecond")
          .and_then(Value::as_u64)
          .unwrap_or(0),
        latency_ms: data.get("latencyMs").and_then(Value::as_u64).unwrap_or(0),
        jitter_ms: data.get("jitterMs").and_then(Value::as_u64).unwrap_or(0),
        hosts: string_list(data.get("hosts")),
      };
      self.shared.set_rate(
        data
          .get("bytesPerSecond")
          .and_then(Value::as_u64)
          .unwrap_or(0),
      );
    }
  }

  fn update_rules(&self, data: &Value) {
    if let Ok(mut config) = self.config.write() {
      config.rules = Rules {
        block_hosts: string_list(data.get("blockHosts")),
        allow_hosts: string_list(data.get("allowHosts")),
      };
    }
  }

  fn stats(&self) -> Value {
    let ledger = self
      .ledger
      .lock()
      .map(|ledger| ledger.clone())
      .unwrap_or_default();
    json!({
      "port": self.port,
      "connections": self.connections.load(Ordering::SeqCst),
      "blocked": self.blocked.load(Ordering::SeqCst),
      "hosts": ledger,
    })
  }

  fn stop(&mut self) {
    self.shutdown.store(true, Ordering::SeqCst);
    if let Some(thread) = self.accept_thread.take() {
      let _ = thread.join();
    }
  }
}

impl Drop for ProxyServer {
  fn drop(&mut self) {
    self.shutdown.store(true, Ordering::SeqCst);
  }
}

// MARK: - 连接处理

#[allow(clippy::too_many_arguments)]
fn handle_connection(
  mut client: TcpStream,
  config: Arc<RwLock<Config>>,
  mitm: Option<Arc<mitm::Mitm>>,
  ledger: Arc<Mutex<HashMap<String, u64>>>,
  connections: Arc<AtomicU64>,
  blocked: Arc<AtomicU64>,
  events: Sender<Value>,
  shutdown: Arc<AtomicBool>,
  shared: SharedLimiter,
  breakpoints: Arc<mitm::BreakpointRuntime>,
  dns: Arc<DnsRuntime>,
) -> io::Result<()> {
  let started = Instant::now();
  let (throttle, rules, upstream) = {
    let config = config
      .read()
      .map_err(|_| io::Error::other("config poisoned"))?;
    (
      config.throttle.clone(),
      config.rules.clone(),
      config.upstream.clone(),
    )
  };
  let head = read_head(&mut client)?;
  if head.is_empty() {
    return Ok(());
  }
  let request_line = head.lines().next().unwrap_or("");
  let mut parts = request_line.split_whitespace();
  let method = parts.next().unwrap_or("").to_string();
  let target = parts.next().unwrap_or("");

  // 先解析目标，再查规则——明文与 CONNECT 都受规则约束。
  enum Target {
    Connect,
    Plain { path: String, headers: String },
  }
  let (host, port, kind) = if method.eq_ignore_ascii_case("CONNECT") {
    match parse_host_port(target) {
      Some((host, port)) => (host, port, Target::Connect),
      None => {
        write_status(&mut client, 400, "Bad CONNECT target")?;
        return Ok(());
      }
    }
  } else if let Some(rest) = target.strip_prefix("http://") {
    match parse_url_host(rest) {
      Some((host, port, path)) => {
        let mut headers = String::new();
        for line in head.lines().skip(1) {
          if line.is_empty() {
            break;
          }
          if line.to_ascii_lowercase().starts_with("proxy-connection:") {
            continue;
          }
          headers.push_str(line);
          headers.push_str("\r\n");
        }
        (host, port, Target::Plain { path, headers })
      }
      None => {
        write_status(&mut client, 400, "Bad URL")?;
        return Ok(());
      }
    }
  } else {
    write_status(&mut client, 400, "Unsupported request")?;
    return Ok(());
  };

  // 延迟与限速都只作用于配置里列出的主机（空 = 全部）。
  let throttled = throttle.applies_to(&host);
  if throttled && throttle.latency_ms > 0 {
    std::thread::sleep(Duration::from_millis(
      throttle.latency_ms + jitter(&throttle),
    ));
  }
  let limiter = if throttled { Some(shared) } else { None };

  if !rules.verdict(&host) {
    blocked.fetch_add(1, Ordering::SeqCst);
    write_status(&mut client, 403, "Blocked by network rules")?;
    record(
      &ledger,
      &events,
      &host,
      "connect",
      started,
      Ok((0, 0)),
      true,
      None,
      false,
    );
    return Ok(());
  }

  match kind {
    Target::Plain { path, headers } => {
      let version = request_line.rsplit(' ').next().unwrap_or("HTTP/1.1");
      let payload = format!("{method} {path} {version}\r\n{headers}\r\n");
      let mut upstream_stream = match connect_target(upstream.as_ref(), &dns, &host, port, &events)
      {
        Ok(stream) => stream,
        Err(error) => {
          write_status(&mut client, 502, &format!("Cannot reach {host}:{port}"))?;
          record(
            &ledger,
            &events,
            &host,
            "http",
            started,
            Ok((0, 0)),
            false,
            None,
            false,
          );
          return Err(error);
        }
      };
      write_limited(&mut upstream_stream, payload.as_bytes(), limiter.as_ref())?;
      // 请求体（Content-Length / chunked）必须跟着转发——只发头会让上游等
      // 一个永远不来的 body（v0.8.97 E72 实测：模型请求经代理即被截断）。
      let mut bytes_in = payload.len() as u64;
      bytes_in += forward_request_body(
        &mut client,
        &mut upstream_stream,
        &headers,
        limiter.as_ref(),
      )?;
      connections.fetch_add(1, Ordering::SeqCst);
      let result = relay(client, upstream_stream, limiter)
        .map(|(relayed_in, relayed_out)| (relayed_in + bytes_in, relayed_out));
      record(
        &ledger, &events, &host, "http", started, result, false, None, false,
      );
      Ok(())
    }
    Target::Connect => {
      if let Some(mitm) = mitm.filter(|value| value.intercepts(&host)) {
        let mut record_request = |method: &str,
                                  url: &str,
                                  status: u16,
                                  bytes_in: u64,
                                  bytes_out: u64,
                                  ms: u64,
                                  mocked: bool,
                                  request_headers: Option<&str>,
                                  request_body: Option<&str>,
                                  response_body: Option<&str>,
                                  body_truncated: bool| {
          if let Ok(mut ledger) = ledger.lock() {
            *ledger.entry(host.clone()).or_insert(0) += bytes_in + bytes_out;
          }
          let _ = events.send(json!({
            "event": "request",
            "data": {
              "host": host,
              "kind": if status == 101 { "websocket" } else { "mitm" },
              "method": method,
              "url": url,
              "status": status,
              "bytesIn": bytes_in,
              "bytesOut": bytes_out,
              "ms": ms,
              "blocked": false,
              "mocked": mocked,
              "requestHeaders": request_headers,
              "requestBody": request_body,
              "responseBody": response_body,
              "bodyTruncated": body_truncated,
            }
          }));
        };
        match mitm::handle(
          client,
          &host,
          port,
          &mitm,
          limiter,
          Some(breakpoints.as_ref()),
          &|host, port| dns.connect(host, port, &events),
          &mut record_request,
        ) {
          Ok(_result) => {
            // MITM 也是一条连接（此前漏计，keep-alive 用例暴露）。
            connections.fetch_add(1, Ordering::SeqCst);
          }
          Err(error) => {
            record(
              &ledger,
              &events,
              &host,
              "mitm",
              started,
              Ok((0, 0)),
              false,
              None,
              false,
            );
            return Err(error);
          }
        }
        return Ok(());
      }
      let upstream_stream = match connect_target(upstream.as_ref(), &dns, &host, port, &events) {
        Ok(stream) => stream,
        Err(error) => {
          write_status(&mut client, 502, &format!("Cannot reach {host}:{port}"))?;
          record(
            &ledger,
            &events,
            &host,
            "connect",
            started,
            Ok((0, 0)),
            false,
            None,
            false,
          );
          return Err(error);
        }
      };
      connections.fetch_add(1, Ordering::SeqCst);
      client.write_all(b"HTTP/1.1 200 Connection Established\r\n\r\n")?;
      let result = relay(client, upstream_stream, limiter);
      record(
        &ledger, &events, &host, "connect", started, result, false, None, false,
      );
      if shutdown.load(Ordering::SeqCst) {
        return Ok(());
      }
      Ok(())
    }
  }
}

#[allow(clippy::too_many_arguments)]
fn record(
  ledger: &Arc<Mutex<HashMap<String, u64>>>,
  events: &Sender<Value>,
  host: &str,
  kind: &str,
  started: Instant,
  result: io::Result<(u64, u64)>,
  blocked: bool,
  url: Option<&str>,
  mocked: bool,
) {
  let (bytes_in, bytes_out) = result.unwrap_or((0, 0));
  if let Ok(mut ledger) = ledger.lock() {
    *ledger.entry(host.to_string()).or_insert(0) += bytes_in + bytes_out;
  }
  let mut data = json!({
    "host": host,
    "kind": kind,
    "bytesIn": bytes_in,
    "bytesOut": bytes_out,
    "ms": started.elapsed().as_millis() as u64,
    "blocked": blocked,
  });
  if let Some(url) = url {
    data["url"] = json!(url);
  }
  if mocked {
    data["mocked"] = json!(true);
  }
  let _ = events.send(json!({"event": "request", "data": data}));
}

/// 把请求体原样转给上游（Content-Length 或 chunked）；返回转发的字节数。
fn forward_request_body(
  client: &mut TcpStream,
  upstream: &mut TcpStream,
  headers: &str,
  limiter: Option<&SharedLimiter>,
) -> io::Result<u64> {
  let length =
    header_value(headers, "content-length").and_then(|value| value.trim().parse::<u64>().ok());
  let chunked = header_value(headers, "transfer-encoding")
    .map(|value| value.to_ascii_lowercase().contains("chunked"))
    .unwrap_or(false);
  let mut total = 0u64;
  if let Some(length) = length {
    let mut remaining = length;
    let mut buffer = [0u8; 16 * 1024];
    while remaining > 0 {
      let read = client.read(&mut buffer)?;
      if read == 0 {
        break;
      }
      let take = read.min(remaining as usize);
      if let Some(limiter) = limiter {
        limiter.wait(take);
      }
      upstream.write_all(&buffer[..take])?;
      total += take as u64;
      remaining -= take as u64;
    }
  } else if chunked {
    loop {
      let line = read_line(client)?;
      upstream.write_all(line.as_bytes())?;
      upstream.write_all(b"\r\n")?;
      let size =
        usize::from_str_radix(line.split(';').next().unwrap_or("0").trim(), 16).unwrap_or(0);
      if size == 0 {
        let tail = read_line(client)?;
        upstream.write_all(tail.as_bytes())?;
        upstream.write_all(b"\r\n")?;
        break;
      }
      let mut remaining = size + 2;
      let mut buffer = [0u8; 16 * 1024];
      while remaining > 0 {
        let read = client.read(&mut buffer)?;
        if read == 0 {
          break;
        }
        let take = read.min(remaining);
        if let Some(limiter) = limiter {
          limiter.wait(take);
        }
        upstream.write_all(&buffer[..take])?;
        total += take as u64;
        remaining -= take;
      }
    }
  }
  Ok(total)
}

fn header_value(headers: &str, name: &str) -> Option<String> {
  headers.lines().find_map(|line| {
    let (key, value) = line.split_once(':')?;
    if key.trim().eq_ignore_ascii_case(name) {
      Some(value.trim().to_string())
    } else {
      None
    }
  })
}

fn read_line(stream: &mut TcpStream) -> io::Result<String> {
  let mut line = Vec::new();
  let mut byte = [0u8; 1];
  loop {
    let read = stream.read(&mut byte)?;
    if read == 0 {
      break;
    }
    if byte[0] == b'\n' {
      break;
    }
    if byte[0] != b'\r' {
      line.push(byte[0]);
    }
  }
  Ok(String::from_utf8_lossy(&line).to_string())
}

fn read_head(stream: &mut TcpStream) -> io::Result<String> {
  // 逐字节读到 \r\n\r\n：块读会把请求体的开头一起吞掉，后面的 body 转发
  // 就永远等不到那几个字节（v0.8.97 POST 实测死锁）。
  let mut head = Vec::new();
  let mut byte = [0u8; 1];
  loop {
    let read = stream.read(&mut byte)?;
    if read == 0 {
      break;
    }
    head.push(byte[0]);
    if head.ends_with(b"\r\n\r\n") {
      break;
    }
  }
  Ok(String::from_utf8_lossy(&head).to_string())
}

fn write_status(stream: &mut TcpStream, code: u16, message: &str) -> io::Result<()> {
  let body = message;
  let response = format!(
    "HTTP/1.1 {code} {}\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
    if code == 403 { "Forbidden" } else { "Error" },
    body.len()
  );
  stream.write_all(response.as_bytes())
}

fn parse_host_port(target: &str) -> Option<(String, u16)> {
  let (host, port) = target.rsplit_once(':')?;
  let port = port.parse().ok()?;
  if host.is_empty() {
    return None;
  }
  Some((host.trim_matches(['[', ']']).to_string(), port))
}

fn parse_url_host(rest: &str) -> Option<(String, u16, String)> {
  let (authority, path) = match rest.find('/') {
    Some(index) => (&rest[..index], &rest[index..]),
    None => (rest, "/"),
  };
  let (host, port) = match authority.rsplit_once(':') {
    Some((host, port)) if port.chars().all(|c| c.is_ascii_digit()) => (host, port.parse().ok()?),
    _ => (authority, 80),
  };
  if host.is_empty() {
    return None;
  }
  Some((host.to_string(), port, path.to_string()))
}

fn connect_target(
  upstream: Option<&Upstream>,
  dns: &DnsRuntime,
  host: &str,
  port: u16,
  events: &Sender<Value>,
) -> io::Result<TcpStream> {
  match upstream {
    None => dns.connect(host, port, events),
    Some(upstream) => {
      let mut stream = TcpStream::connect((upstream.host.as_str(), upstream.port))?;
      stream.set_read_timeout(Some(Duration::from_secs(15)))?;
      match upstream.kind {
        UpstreamKind::Http => {
          let auth = match (&upstream.username, &upstream.password) {
            (Some(username), Some(password)) => format!(
              "Proxy-Authorization: Basic {}\r\n",
              base64::encode(format!("{username}:{password}"))
            ),
            _ => String::new(),
          };
          let request =
            format!("CONNECT {host}:{port} HTTP/1.1\r\nHost: {host}:{port}\r\n{auth}\r\n");
          stream.write_all(request.as_bytes())?;
          let response = read_head(&mut stream)?;
          if !response.starts_with("HTTP/1.1 200") && !response.starts_with("HTTP/1.0 200") {
            return Err(io::Error::other(format!(
              "upstream refused CONNECT: {}",
              response.lines().next().unwrap_or("")
            )));
          }
        }
        UpstreamKind::Socks5 => {
          socks5_connect(
            &mut stream,
            host,
            port,
            upstream.username.as_deref(),
            upstream.password.as_deref(),
          )?;
        }
      }
      stream.set_read_timeout(None)?;
      Ok(stream)
    }
  }
}

fn socks5_connect(
  stream: &mut TcpStream,
  host: &str,
  port: u16,
  username: Option<&str>,
  password: Option<&str>,
) -> io::Result<()> {
  let credentials = match (username, password) {
    (Some(username), Some(password)) if !username.is_empty() => Some((username, password)),
    _ => None,
  };
  // 有凭据时同时提供 no-auth 与 user/pass（RFC 1929），让服务器挑。
  let methods: &[u8] = if credentials.is_some() {
    &[0x05, 0x02, 0x00, 0x02]
  } else {
    &[0x05, 0x01, 0x00]
  };
  stream.write_all(methods)?;
  let mut response = [0u8; 2];
  stream.read_exact(&mut response)?;
  match response {
    [0x05, 0x00] => {}
    [0x05, 0x02] => {
      let Some((username, password)) = credentials else {
        return Err(io::Error::other("socks5: server requires credentials"));
      };
      if username.len() > 255 || password.len() > 255 {
        return Err(io::Error::other("socks5: credentials too long"));
      }
      let mut auth = vec![0x01, username.len() as u8];
      auth.extend_from_slice(username.as_bytes());
      auth.push(password.len() as u8);
      auth.extend_from_slice(password.as_bytes());
      stream.write_all(&auth)?;
      let mut reply = [0u8; 2];
      stream.read_exact(&mut reply)?;
      if reply != [0x01, 0x00] {
        return Err(io::Error::other("socks5: authentication failed"));
      }
    }
    _ => return Err(io::Error::other("socks5: no acceptable auth method")),
  }
  let mut request = vec![0x05, 0x01, 0x00, 0x03, host.len() as u8];
  request.extend_from_slice(host.as_bytes());
  request.extend_from_slice(&port.to_be_bytes());
  stream.write_all(&request)?;
  let mut reply = [0u8; 4];
  stream.read_exact(&mut reply)?;
  if reply[1] != 0x00 {
    return Err(io::Error::other(format!(
      "socks5: connect failed ({})",
      reply[1]
    )));
  }
  let address_len = match reply[3] {
    0x01 => 4,
    0x04 => 16,
    0x03 => {
      let mut len = [0u8; 1];
      stream.read_exact(&mut len)?;
      len[0] as usize
    }
    _ => return Err(io::Error::other("socks5: bad address type")),
  };
  let mut discard = vec![0u8; address_len + 2];
  stream.read_exact(&mut discard)?;
  Ok(())
}

// MARK: - 节流与转发

#[derive(Debug)]
struct Limiter {
  rate: f64,
  allowance: f64,
  last: Instant,
}

impl Limiter {
  // 状态由 SharedLimiter 持有；这里只保留数据结构。
}

/// 共享令牌桶：整个代理（所有连接、两个方向）共用一个桶。
///
/// 债务模型：先在锁内扣掉这笔额度（允许为负），再按债务时长睡眠。并发的请求
/// 会依次累积债务，所以总速率不会被并发放大；睡眠在锁外，不阻塞其它连接。
#[derive(Clone)]
pub(crate) struct SharedLimiter {
  state: Arc<Mutex<Limiter>>,
}

impl SharedLimiter {
  fn new(rate: u64) -> Self {
    Self {
      state: Arc::new(Mutex::new(Limiter {
        rate: rate as f64,
        allowance: 0.0,
        last: Instant::now(),
      })),
    }
  }

  fn set_rate(&self, rate: u64) {
    if let Ok(mut limiter) = self.state.lock() {
      limiter.rate = rate as f64;
      limiter.allowance = 0.0;
      limiter.last = Instant::now();
    }
  }

  pub(crate) fn wait(&self, bytes: usize) {
    let sleep_for = {
      let Ok(mut limiter) = self.state.lock() else {
        return;
      };
      if limiter.rate <= 0.0 {
        return;
      }
      let now = Instant::now();
      limiter.allowance += now.duration_since(limiter.last).as_secs_f64() * limiter.rate;
      limiter.last = now;
      // 最多攒 1 秒的突发。
      limiter.allowance = limiter.allowance.min(limiter.rate);
      limiter.allowance -= bytes as f64;
      if limiter.allowance < 0.0 {
        Duration::from_secs_f64(-limiter.allowance / limiter.rate)
      } else {
        Duration::ZERO
      }
    };
    if !sleep_for.is_zero() {
      std::thread::sleep(sleep_for);
    }
  }
}

fn write_limited(
  stream: &mut TcpStream,
  data: &[u8],
  limiter: Option<&SharedLimiter>,
) -> io::Result<()> {
  let mut offset = 0;
  while offset < data.len() {
    let end = (offset + 16 * 1024).min(data.len());
    if let Some(limiter) = limiter {
      limiter.wait(end - offset);
    }
    stream.write_all(&data[offset..end])?;
    offset = end;
  }
  Ok(())
}

/// 双向转发；返回 (client→upstream, upstream→client) 的字节数。
fn relay(
  client: TcpStream,
  upstream: TcpStream,
  limiter: Option<SharedLimiter>,
) -> io::Result<(u64, u64)> {
  let client_read = client.try_clone()?;
  let upstream_read = upstream.try_clone()?;
  let client_write = Arc::new(Mutex::new(client));
  let upstream_write = Arc::new(Mutex::new(upstream));

  let pump =
    |mut reader: TcpStream, writer: Arc<Mutex<TcpStream>>, limiter: Option<SharedLimiter>| {
      std::thread::spawn(move || -> u64 {
        let mut total = 0u64;
        let mut buffer = vec![0u8; 16 * 1024];
        loop {
          match reader.read(&mut buffer) {
            Ok(0) => break,
            Ok(read) => {
              if let Some(limiter) = &limiter {
                limiter.wait(read);
              }
              let Ok(mut writer) = writer.lock() else { break };
              if writer.write_all(&buffer[..read]).is_err() {
                break;
              }
              total += read as u64;
            }
            Err(_) => break,
          }
        }
        // 半关闭：读端 EOF 后给对端发 FIN，另一方向还能继续。
        let _ = reader.shutdown(Shutdown::Read);
        if let Ok(writer) = writer.lock() {
          let _ = writer.shutdown(Shutdown::Write);
        }
        total
      })
    };

  let to_upstream = pump(client_read, upstream_write.clone(), limiter.clone());
  let to_client = pump(upstream_read, client_write.clone(), limiter);
  let bytes_up = to_upstream.join().unwrap_or(0);
  let bytes_down = to_client.join().unwrap_or(0);
  let _ = client_write
    .lock()
    .map(|stream| stream.shutdown(Shutdown::Both));
  let _ = upstream_write
    .lock()
    .map(|stream| stream.shutdown(Shutdown::Both));
  Ok((bytes_up, bytes_down))
}

fn jitter(throttle: &Throttle) -> u64 {
  if throttle.jitter_ms == 0 {
    return 0;
  }
  let nanos = SystemTime::now()
    .duration_since(UNIX_EPOCH)
    .map(|duration| duration.subsec_nanos() as u64)
    .unwrap_or(0);
  nanos % (throttle.jitter_ms + 1)
}

#[cfg(test)]
mod tests {
  use super::*;
  use std::net::TcpListener;

  /// 一个最小 origin：读请求头，回固定 body，然后关连接。
  fn origin(body: &'static str) -> u16 {
    let listener = TcpListener::bind(("127.0.0.1", 0)).expect("origin bind");
    let port = listener.local_addr().expect("addr").port();
    std::thread::spawn(move || {
      for stream in listener.incoming().flatten() {
        let mut stream = stream;
        let _ = read_head(&mut stream);
        let response = format!(
          "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
          body.len()
        );
        let _ = stream.write_all(response.as_bytes());
      }
    });
    port
  }

  fn start_proxy(config: Config) -> ProxyServer {
    let (tx, _rx) = channel();
    ProxyServer::start(config, tx).expect("proxy start")
  }

  fn config(throttle: Throttle, rules: Rules) -> Config {
    Config {
      upstream: None,
      throttle,
      rules,
      mitm: None,
      dns: None,
    }
  }

  #[test]
  fn forwards_plain_http() {
    let port = origin("hello-through-proxy");
    let mut proxy = start_proxy(config(Throttle::default(), Rules::default()));
    let mut stream = TcpStream::connect(("127.0.0.1", proxy.port)).expect("connect");
    stream
      .write_all(
        format!("GET http://127.0.0.1:{port}/ HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\n\r\n")
          .as_bytes(),
      )
      .expect("write");
    let mut response = String::new();
    stream.read_to_string(&mut response).expect("read");
    assert!(response.contains("hello-through-proxy"), "{response}");
    proxy.stop();
  }

  /// origin 把收到的请求体原样回显（验证 POST body 转发）。
  fn echo_origin() -> u16 {
    let listener = TcpListener::bind(("127.0.0.1", 0)).expect("origin bind");
    let port = listener.local_addr().expect("addr").port();
    std::thread::spawn(move || {
      for stream in listener.incoming().flatten() {
        let mut stream = stream;
        let head = read_head(&mut stream).unwrap_or_default();
        let length = head
          .lines()
          .find_map(|line| {
            let (key, value) = line.split_once(':')?;
            if key.trim().eq_ignore_ascii_case("content-length") {
              value.trim().parse::<usize>().ok()
            } else {
              None
            }
          })
          .unwrap_or(0);
        let mut body = vec![0u8; length];
        let mut read = 0;
        while read < length {
          match stream.read(&mut body[read..]) {
            Ok(0) | Err(_) => break,
            Ok(count) => read += count,
          }
        }
        let response =
          format!("HTTP/1.1 200 OK\r\nContent-Length: {read}\r\nConnection: close\r\n\r\n");
        let _ = stream.write_all(response.as_bytes());
        let _ = stream.write_all(&body[..read]);
      }
    });
    port
  }

  #[test]
  fn forwards_plain_post_body() {
    let port = echo_origin();
    let mut proxy = start_proxy(config(Throttle::default(), Rules::default()));
    let mut stream = TcpStream::connect(("127.0.0.1", proxy.port)).expect("connect");
    let body: String = (0..300 * 1024)
      .map(|index| (b'a' + (index % 26) as u8) as char)
      .collect();
    let request = format!(
      "POST http://127.0.0.1:{port}/echo HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nContent-Type: text/plain\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
      body.len()
    );
    stream.write_all(request.as_bytes()).expect("write");
    let mut response = Vec::new();
    stream.read_to_end(&mut response).expect("read");
    let text = String::from_utf8_lossy(&response);
    let (head, echoed) = text.split_once("\r\n\r\n").expect("split");
    assert!(head.starts_with("HTTP/1.1 200"), "{head}");
    assert_eq!(echoed.len(), body.len());
    assert_eq!(echoed, body);
    proxy.stop();
  }

  #[test]
  fn forwards_connect_tunnels() {
    let port = origin("hello-through-tunnel");
    let mut proxy = start_proxy(config(Throttle::default(), Rules::default()));
    let mut stream = TcpStream::connect(("127.0.0.1", proxy.port)).expect("connect");
    stream
      .write_all(format!("CONNECT 127.0.0.1:{port} HTTP/1.1\r\n\r\n").as_bytes())
      .expect("write");
    let mut head = [0u8; 64];
    let read = stream.read(&mut head).expect("read head");
    let head = String::from_utf8_lossy(&head[..read]).to_string();
    assert!(head.starts_with("HTTP/1.1 200"), "{head}");
    stream
      .write_all(format!("GET / HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\n\r\n").as_bytes())
      .expect("write");
    let mut response = String::new();
    stream.read_to_string(&mut response).expect("read");
    assert!(response.contains("hello-through-tunnel"), "{response}");
    proxy.stop();
  }

  #[test]
  fn shared_throttle_applies_across_connections() {
    let body: &'static str = Box::leak("x".repeat(40 * 1024).into_boxed_str());
    let port = origin(body);
    let mut proxy = start_proxy(config(
      Throttle {
        bytes_per_second: 50_000,
        latency_ms: 0,
        jitter_ms: 0,
        hosts: vec![],
      },
      Rules::default(),
    ));
    let started = Instant::now();
    let handles: Vec<_> = (0..2)
      .map(|_| {
        let proxy_port = proxy.port;
        std::thread::spawn(move || {
          let mut stream = TcpStream::connect(("127.0.0.1", proxy_port)).expect("connect");
          stream
            .write_all(
              format!("GET http://127.0.0.1:{port}/ HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\n\r\n")
                .as_bytes(),
            )
            .expect("write");
          let mut response = Vec::new();
          stream.read_to_end(&mut response).expect("read");
          assert!(String::from_utf8_lossy(&response).contains("xxx"));
        })
      })
      .collect();
    for handle in handles {
      handle.join().expect("join");
    }
    let elapsed = started.elapsed();
    assert!(
      elapsed >= Duration::from_millis(1200),
      "two 40KB streams at 50KB/s should share one bucket (≥1.2s), took {elapsed:?}"
    );
    proxy.stop();
  }

  #[test]
  fn throttle_hosts_scope_limits_only_listed_hosts() {
    let body: &'static str = Box::leak("y".repeat(40 * 1024).into_boxed_str());
    let port = origin(body);
    let mut proxy = start_proxy(config(
      Throttle {
        bytes_per_second: 50_000,
        latency_ms: 0,
        jitter_ms: 0,
        hosts: vec!["localhost".to_string()],
      },
      Rules::default(),
    ));
    // 不在清单里：不节流。
    let started = Instant::now();
    let mut stream = TcpStream::connect(("127.0.0.1", proxy.port)).expect("connect");
    stream
      .write_all(
        format!("GET http://127.0.0.1:{port}/ HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\n\r\n")
          .as_bytes(),
      )
      .expect("write");
    let mut response = String::new();
    stream.read_to_string(&mut response).expect("read");
    assert!(response.contains("yyy"));
    let fast = started.elapsed();
    assert!(
      fast < Duration::from_millis(500),
      "unlisted host must not be throttled: {fast:?}"
    );
    // 在清单里：节流。
    let started = Instant::now();
    let mut stream = TcpStream::connect(("127.0.0.1", proxy.port)).expect("connect");
    stream
      .write_all(
        format!("GET http://localhost:{port}/ HTTP/1.1\r\nHost: localhost:{port}\r\n\r\n")
          .as_bytes(),
      )
      .expect("write");
    let mut response = String::new();
    stream.read_to_string(&mut response).expect("read");
    assert!(response.contains("yyy"));
    let slow = started.elapsed();
    assert!(
      slow >= Duration::from_millis(500),
      "listed host must be throttled: {slow:?}"
    );
    proxy.stop();
  }

  #[test]
  fn throttle_slows_the_body() {
    let body: &'static str = Box::leak("x".repeat(40 * 1024).into_boxed_str());
    let port = origin(body);
    let mut proxy = start_proxy(config(
      Throttle {
        bytes_per_second: 100_000,
        latency_ms: 0,
        jitter_ms: 0,
        hosts: vec![],
      },
      Rules::default(),
    ));
    let started = Instant::now();
    let mut stream = TcpStream::connect(("127.0.0.1", proxy.port)).expect("connect");
    stream
      .write_all(
        format!("GET http://127.0.0.1:{port}/ HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\n\r\n")
          .as_bytes(),
      )
      .expect("write");
    let mut response = String::new();
    stream.read_to_string(&mut response).expect("read");
    let elapsed = started.elapsed();
    assert!(response.contains("xxxx"), "body missing");
    assert!(
      elapsed >= Duration::from_millis(250),
      "40KB at 100KB/s took only {elapsed:?}"
    );
    proxy.stop();
  }

  #[test]
  fn rules_block_hosts() {
    let port = origin("should-not-appear");
    let mut proxy = start_proxy(config(
      Throttle::default(),
      Rules {
        block_hosts: vec!["127.0.0.1".to_string()],
        allow_hosts: vec![],
      },
    ));
    let mut stream = TcpStream::connect(("127.0.0.1", proxy.port)).expect("connect");
    stream
      .write_all(format!("CONNECT 127.0.0.1:{port} HTTP/1.1\r\n\r\n").as_bytes())
      .expect("write");
    let mut response = String::new();
    stream.read_to_string(&mut response).expect("read");
    assert!(response.starts_with("HTTP/1.1 403"), "{response}");
    proxy.stop();
  }

  #[test]
  fn rules_block_plain_http_too() {
    let port = origin("should-not-appear");
    let mut proxy = start_proxy(config(
      Throttle::default(),
      Rules {
        block_hosts: vec!["127.0.0.1".to_string()],
        allow_hosts: vec![],
      },
    ));
    let mut stream = TcpStream::connect(("127.0.0.1", proxy.port)).expect("connect");
    stream
      .write_all(
        format!("GET http://127.0.0.1:{port}/ HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\n\r\n")
          .as_bytes(),
      )
      .expect("write");
    let mut response = String::new();
    stream.read_to_string(&mut response).expect("read");
    assert!(response.starts_with("HTTP/1.1 403"), "{response}");
    proxy.stop();
  }

  #[test]
  fn ledger_records_bytes() {
    let port = origin("ledger-bytes");
    let mut proxy = start_proxy(config(Throttle::default(), Rules::default()));
    let mut stream = TcpStream::connect(("127.0.0.1", proxy.port)).expect("connect");
    stream
      .write_all(format!("CONNECT 127.0.0.1:{port} HTTP/1.1\r\n\r\n").as_bytes())
      .expect("write");
    let mut head = [0u8; 64];
    let _ = stream.read(&mut head).expect("head");
    stream
      .write_all(format!("GET / HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\n\r\n").as_bytes())
      .expect("write");
    let mut response = String::new();
    stream.read_to_string(&mut response).expect("read");
    drop(stream);
    std::thread::sleep(Duration::from_millis(150));
    let stats = proxy.stats();
    assert!(stats["connections"].as_u64().unwrap_or(0) >= 1, "{stats}");
    let hosts = stats["hosts"].as_object().cloned().unwrap_or_default();
    assert!(
      hosts.values().any(|value| value.as_u64().unwrap_or(0) > 0),
      "{stats}"
    );
    proxy.stop();
  }

  #[test]
  fn host_rules_allow_list() {
    let rules = Rules {
      block_hosts: vec![],
      allow_hosts: vec!["example.com".to_string()],
    };
    assert!(rules.verdict("example.com"));
    assert!(rules.verdict("api.example.com"));
    assert!(!rules.verdict("other.com"));
    let blocking = Rules {
      block_hosts: vec!["ads.example.com".to_string()],
      allow_hosts: vec![],
    };
    assert!(!blocking.verdict("ads.example.com"));
    assert!(!blocking.verdict("x.ads.example.com"));
    assert!(blocking.verdict("example.com"));
  }

  #[test]
  fn upstream_http_connect_sends_basic_auth() {
    use std::net::TcpListener;
    let listener = TcpListener::bind(("127.0.0.1", 0)).expect("bind");
    let port = listener.local_addr().expect("addr").port();
    let seen = Arc::new(Mutex::new(String::new()));
    let seen_thread = seen.clone();
    std::thread::spawn(move || {
      if let Ok((mut stream, _)) = listener.accept() {
        if let Ok(head) = read_head(&mut stream) {
          *seen_thread.lock().unwrap() = head;
        }
        let _ = stream.write_all(b"HTTP/1.1 200 Connection Established\r\n\r\n");
        std::thread::sleep(Duration::from_millis(200));
      }
    });
    let upstream = Upstream {
      kind: UpstreamKind::Http,
      host: "127.0.0.1".to_string(),
      port,
      username: Some("user".to_string()),
      password: Some("pass".to_string()),
    };
    let (events, _events_rx) = channel::<Value>();
    let dns = DnsRuntime::system();
    let _stream =
      connect_target(Some(&upstream), &dns, "example.com", 443, &events).expect("connect");
    std::thread::sleep(Duration::from_millis(50));
    let head = seen.lock().unwrap().clone();
    assert!(
      head.contains("Proxy-Authorization: Basic dXNlcjpwYXNz"),
      "{head}"
    );
  }

  #[test]
  fn upstream_socks5_sends_credentials() {
    use std::io::Read;
    use std::net::TcpListener;
    let listener = TcpListener::bind(("127.0.0.1", 0)).expect("bind");
    let port = listener.local_addr().expect("addr").port();
    let seen = Arc::new(Mutex::new((String::new(), String::new())));
    let seen_thread = seen.clone();
    std::thread::spawn(move || {
      if let Ok((mut stream, _)) = listener.accept() {
        let mut greeting = [0u8; 2];
        if stream.read_exact(&mut greeting).is_err() {
          return;
        }
        let mut methods = vec![0u8; greeting[1] as usize];
        let _ = stream.read_exact(&mut methods);
        if !methods.contains(&0x02) {
          return;
        }
        let _ = stream.write_all(&[0x05, 0x02]);
        let mut auth_head = [0u8; 2];
        if stream.read_exact(&mut auth_head).is_err() {
          return;
        }
        let mut user = vec![0u8; auth_head[1] as usize];
        let _ = stream.read_exact(&mut user);
        let mut length = [0u8; 1];
        let _ = stream.read_exact(&mut length);
        let mut password = vec![0u8; length[0] as usize];
        let _ = stream.read_exact(&mut password);
        *seen_thread.lock().unwrap() = (
          String::from_utf8_lossy(&user).to_string(),
          String::from_utf8_lossy(&password).to_string(),
        );
        let _ = stream.write_all(&[0x01, 0x00]);
        // CONNECT request: ver/cmd/rsv/atyp + domain + port.
        let mut request = [0u8; 4];
        if stream.read_exact(&mut request).is_err() {
          return;
        }
        let mut host_len = [0u8; 1];
        let _ = stream.read_exact(&mut host_len);
        let mut rest = vec![0u8; host_len[0] as usize + 2];
        let _ = stream.read_exact(&mut rest);
        let _ = stream.write_all(&[0x05, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0]);
        std::thread::sleep(Duration::from_millis(200));
      }
    });
    let upstream = Upstream {
      kind: UpstreamKind::Socks5,
      host: "127.0.0.1".to_string(),
      port,
      username: Some("user".to_string()),
      password: Some("pass".to_string()),
    };
    let (events, _events_rx) = channel::<Value>();
    let dns = DnsRuntime::system();
    let _stream =
      connect_target(Some(&upstream), &dns, "example.com", 443, &events).expect("connect");
    let (user, password) = seen.lock().unwrap().clone();
    assert_eq!(user, "user");
    assert_eq!(password, "pass");
  }

  #[test]
  fn doh_config_validates_provider_and_url() {
    let cloudflare = DnsConfig::from_json(Some(&json!({"mode": "doh"})))
      .expect("cloudflare config")
      .expect("doh");
    assert_eq!(cloudflare.provider, "cloudflare");
    assert_eq!(cloudflare.timeout_ms, 5_000);
    assert!(cloudflare.fallback_to_system);

    assert!(
      DnsConfig::from_json(Some(&json!({"mode": "system"})))
        .expect("system")
        .is_none()
    );
    assert!(DnsConfig::from_json(Some(&json!({"mode": "doh", "provider": "bad"}))).is_err());
    assert!(DnsConfig::from_json(Some(&json!({"mode": "doh", "provider": "custom"}))).is_err());
    assert!(custom_doh_config("http://dns.example/dns-query").is_err());
    assert!(custom_doh_config("https://127.0.0.1/dns-query").is_ok());

    let capped = DnsConfig::from_json(Some(&json!({
      "mode": "doh", "provider": "cloudflare", "timeoutMs": 99_999
    })))
    .expect("capped")
    .expect("doh");
    assert_eq!(capped.timeout_ms, 15_000);
  }
}
