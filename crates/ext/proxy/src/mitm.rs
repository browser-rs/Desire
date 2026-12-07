//! 3b：HTTPS 检查（本地 CA + TLS 终止）——响应 mock、请求头改写、URL 级日志。
//!
//! 只在用户明确开启、并且证书已被系统信任时工作；CONNECT 进来的连接在本进程内
//! 用本地 CA 签的叶证书终止 TLS，再作为客户端连回源站（系统根 + 可选测试根）。
//!
//! v1 限制（如实标注）：每个连接只处理一次请求-响应（转发时强制
//! `Connection: close`）；`wss` 这类升级后的双向流会被断开，SSE 这类"一直发"的
//! 响应可以流式转发。

use std::collections::HashMap;
use std::io::{self, Read, Write};
use std::net::TcpStream;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::mpsc::{Sender, channel};
use std::sync::{Arc, Mutex};
use std::time::Duration;
use std::time::Instant;

use rcgen::{
  BasicConstraints, CertificateParams, DistinguishedName, DnType, ExtendedKeyUsagePurpose, IsCa,
  Issuer, KeyPair, SanType,
};
use rustls::pki_types::{PrivateKeyDer, PrivatePkcs8KeyDer, ServerName};
use rustls::{ClientConfig, ClientConnection, RootCertStore, ServerConfig, ServerConnection};
use serde_json::{Value, json};

/// 生成一对新的 CA（证书 PEM + 私钥 PEM）。私钥由调用方存进钥匙串。
pub fn generate_ca() -> Result<(String, String), String> {
  let key = KeyPair::generate().map_err(|error| format!("ca key: {error}"))?;
  let mut params =
    CertificateParams::new(Vec::<String>::new()).map_err(|error| format!("ca params: {error}"))?;
  let mut name = DistinguishedName::new();
  name.push(DnType::CommonName, "Desire Local Proxy CA");
  params.distinguished_name = name;
  params.is_ca = IsCa::Ca(BasicConstraints::Unconstrained);
  params.key_usages = vec![
    rcgen::KeyUsagePurpose::KeyCertSign,
    rcgen::KeyUsagePurpose::CrlSign,
    rcgen::KeyUsagePurpose::DigitalSignature,
  ];
  let cert = params
    .self_signed(&key)
    .map_err(|error| format!("ca cert: {error}"))?;
  Ok((cert.pem(), key.serialize_pem()))
}

#[derive(Clone, Debug, Default)]
pub struct MockRule {
  pub url_contains: String,
  pub status: u16,
  pub content_type: String,
  pub body: String,
}

#[derive(Clone, Debug, Default)]
pub struct HeaderRule {
  pub name: String,
  pub value: String,
}

#[derive(Clone, Debug, Default)]
pub struct MitmConfig {
  pub cert_pem: String,
  pub key_pem: String,
  /// 只检查这些主机（空 = 全部）。
  pub hosts: Vec<String>,
  /// 这些主机不检查（直接隧道；证书固定 / WebSocket 站点用）。
  pub exclude_hosts: Vec<String>,
  pub mocks: Vec<MockRule>,
  pub request_headers: Vec<HeaderRule>,
  /// URL 断点（v0.8.100；空 = 不启用）。
  pub breakpoints: Vec<BreakpointRule>,
  /// 测试用：额外信任的上游 CA（生产不设）。
  pub upstream_ca_pem: Option<String>,
}

impl MitmConfig {
  pub fn from_json(value: &Value) -> Option<Self> {
    let object = value.as_object()?;
    let cert_pem = object.get("certPem").and_then(Value::as_str)?.to_string();
    let key_pem = object.get("keyPem").and_then(Value::as_str)?.to_string();
    let hosts = string_list(object.get("hosts"));
    let exclude_hosts = string_list(object.get("excludeHosts"));
    let mocks = object
      .get("mocks")
      .and_then(Value::as_array)
      .map(|items| {
        items
          .iter()
          .filter_map(|item| {
            Some(MockRule {
              url_contains: item.get("urlContains").and_then(Value::as_str)?.to_string(),
              status: item.get("status").and_then(Value::as_u64).unwrap_or(200) as u16,
              content_type: item
                .get("contentType")
                .and_then(Value::as_str)
                .unwrap_or("application/json")
                .to_string(),
              body: item
                .get("body")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_string(),
            })
          })
          .collect()
      })
      .unwrap_or_default();
    let request_headers = object
      .get("requestHeaders")
      .and_then(Value::as_array)
      .map(|items| {
        items
          .iter()
          .filter_map(|item| {
            Some(HeaderRule {
              name: item.get("name").and_then(Value::as_str)?.to_string(),
              value: item
                .get("value")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_string(),
            })
          })
          .collect()
      })
      .unwrap_or_default();
    let breakpoints = object
      .get("breakpoints")
      .and_then(Value::as_array)
      .map(|items| {
        items
          .iter()
          .filter_map(|item| {
            let pattern = item.get("pattern").and_then(Value::as_str)?;
            if pattern.is_empty() {
              return None;
            }
            Some(BreakpointRule {
              pattern: pattern.to_string(),
              methods: item
                .get("methods")
                .and_then(Value::as_array)
                .map(|values| {
                  values
                    .iter()
                    .filter_map(Value::as_str)
                    .map(|value| value.to_ascii_uppercase())
                    .collect()
                })
                .unwrap_or_default(),
            })
          })
          .collect()
      })
      .unwrap_or_default();
    Some(Self {
      cert_pem,
      key_pem,
      hosts,
      exclude_hosts,
      mocks,
      request_headers,
      breakpoints,
      upstream_ca_pem: object
        .get("upstreamCaPem")
        .and_then(Value::as_str)
        .map(str::to_string),
    })
  }

  pub fn intercepts(&self, host: &str) -> bool {
    let host = host.to_ascii_lowercase();
    if self
      .exclude_hosts
      .iter()
      .any(|pattern| matches_host(&host, pattern))
    {
      return false;
    }
    if self.hosts.is_empty() {
      return true;
    }
    self
      .hosts
      .iter()
      .any(|pattern| matches_host(&host, pattern))
  }

  fn breakpoint_matches(&self, url: &str, method: &str) -> bool {
    self.breakpoints.iter().any(|rule| {
      url.contains(&rule.pattern)
        && (rule.methods.is_empty()
          || rule
            .methods
            .iter()
            .any(|value| value.eq_ignore_ascii_case(method)))
    })
  }

  fn mock_for(&self, url: &str) -> Option<&MockRule> {
    self
      .mocks
      .iter()
      .find(|rule| url.contains(&rule.url_contains))
  }
}

fn matches_host(host: &str, pattern: &str) -> bool {
  let pattern = pattern.to_ascii_lowercase();
  host == pattern || host.ends_with(&format!(".{pattern}"))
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

/// 运行期的 MITM 状态：叶证书缓存 + 上游客户端配置。
pub struct Mitm {
  config: MitmConfig,
  leaves: Mutex<HashMap<String, Arc<ServerConfig>>>,
  upstream: Mutex<Option<Arc<ClientConfig>>>,
}

impl Mitm {
  pub fn intercepts(&self, host: &str) -> bool {
    self.config.intercepts(host)
  }

  pub fn new(config: MitmConfig) -> Self {
    Self {
      config,
      leaves: Mutex::new(HashMap::new()),
      upstream: Mutex::new(None),
    }
  }

  fn server_config(&self, host: &str) -> Result<Arc<ServerConfig>, String> {
    if let Ok(cache) = self.leaves.lock()
      && let Some(config) = cache.get(host)
    {
      return Ok(config.clone());
    }
    let config = issue_server_config(&self.config.cert_pem, &self.config.key_pem, host)?;
    if let Ok(mut cache) = self.leaves.lock() {
      cache.insert(host.to_string(), config.clone());
    }
    Ok(config)
  }

  fn upstream_config(&self) -> Arc<ClientConfig> {
    if let Ok(guard) = self.upstream.lock()
      && let Some(config) = guard.as_ref()
    {
      return config.clone();
    }
    let mut roots = RootCertStore::empty();
    let native = rustls_native_certs::load_native_certs();
    for cert in native.certs {
      let _ = roots.add(cert);
    }
    if let Some(pem) = &self.config.upstream_ca_pem {
      for cert in rustls_pemfile::certs(&mut pem.as_bytes()).flatten() {
        let _ = roots.add(cert);
      }
    }
    let mut config = ClientConfig::builder()
      .with_root_certificates(roots)
      .with_no_client_auth();
    config.alpn_protocols = vec![b"http/1.1".to_vec()];
    let config = Arc::new(config);
    if let Ok(mut guard) = self.upstream.lock() {
      *guard = Some(config.clone());
    }
    config
  }
}

/// 用给定的 CA 给 `host` 签一张叶证书并组装 rustls 服务端配置（ALPN http/1.1）。
/// MITM 与测试里的"源站"共用它，保证两边证书同一条链。
pub fn issue_server_config(
  ca_cert_pem: &str,
  ca_key_pem: &str,
  host: &str,
) -> Result<Arc<ServerConfig>, String> {
  let key = KeyPair::from_pem(ca_key_pem).map_err(|error| format!("ca key: {error}"))?;
  let issuer =
    Issuer::from_ca_cert_pem(ca_cert_pem, key).map_err(|error| format!("ca issuer: {error}"))?;
  let leaf_key = KeyPair::generate().map_err(|error| format!("leaf key: {error}"))?;
  let mut params = CertificateParams::new(Vec::<String>::new())
    .map_err(|error| format!("leaf params: {error}"))?;
  let mut name = DistinguishedName::new();
  name.push(DnType::CommonName, host);
  params.distinguished_name = name;
  params.is_ca = IsCa::NoCa;
  params.subject_alt_names = vec![san(host)?];
  params.extended_key_usages = vec![ExtendedKeyUsagePurpose::ServerAuth];
  // OpenSSL（Python ssl 等）要求叶证书带 AKI 才能和根证书的 SKI 对上，
  // 缺了会报 "Missing Authority Key Identifier"——必须显式打开。
  params.use_authority_key_identifier_extension = true;
  let cert = params
    .signed_by(&leaf_key, &issuer)
    .map_err(|error| format!("leaf cert: {error}"))?;
  let key_der = PrivateKeyDer::Pkcs8(PrivatePkcs8KeyDer::from(leaf_key.serialize_der()));
  let mut config = ServerConfig::builder()
    .with_no_client_auth()
    .with_single_cert(vec![cert.der().clone()], key_der)
    .map_err(|error| format!("server config: {error}"))?;
  config.alpn_protocols = vec![b"http/1.1".to_vec()];
  Ok(Arc::new(config))
}

fn san(host: &str) -> Result<SanType, String> {
  if let Ok(ip) = host.parse::<std::net::IpAddr>() {
    return Ok(SanType::IpAddress(ip));
  }
  host
    .to_string()
    .try_into()
    .map(SanType::DnsName)
    .map_err(|error| format!("bad host name '{host}': {error}"))
}

/// MITM 连接的处理结果（字节数供账本用）。
pub struct MitmResult {
  pub bytes_in: u64,
  pub bytes_out: u64,
  pub url: Option<String>,
  pub mocked: bool,
}

/// 断点规则（v0.8.100）：URL 包含 pattern；methods 空 = 全部方法。
#[derive(Clone, Debug, Default)]
pub struct BreakpointRule {
  pub pattern: String,
  pub methods: Vec<String>,
}

/// 断点决策（控制行 `resolveBreakpoint` → 挂起的请求线程）。
#[derive(Clone, Debug)]
pub enum BreakpointDecision {
  Allow,
  Block,
  Mock {
    status: u16,
    content_type: String,
    body: String,
  },
  Modify {
    headers: Vec<(String, String)>,
    /// 请求体整体替换（仅 Fixed ≤ BREAKPOINT_BODY_LIMIT 的请求可替换）。
    request_body: Option<String>,
    /// 响应体整体替换（上游体丢弃，客户端收到这条）。
    response_body: Option<String>,
  },
}

/// 命中断点的请求在这里挂起，等待 Swift/Agent 的决策或 30 秒超时放行。
pub struct BreakpointRuntime {
  events: Sender<Value>,
  pending: Mutex<std::collections::HashMap<u64, Sender<BreakpointDecision>>>,
  next_id: AtomicU64,
}

impl BreakpointRuntime {
  pub fn new(events: Sender<Value>) -> Self {
    Self {
      events,
      pending: Mutex::new(std::collections::HashMap::new()),
      next_id: AtomicU64::new(1),
    }
  }

  pub fn pending_count(&self) -> usize {
    self.pending.lock().map(|value| value.len()).unwrap_or(0)
  }

  pub fn resolve(&self, id: u64, decision: BreakpointDecision) -> bool {
    let sender = self
      .pending
      .lock()
      .ok()
      .and_then(|mut pending| pending.remove(&id));
    if let Some(sender) = sender {
      let _ = sender.send(decision);
      return true;
    }
    false
  }

  #[allow(clippy::too_many_arguments)]
  fn wait(
    &self,
    host: &str,
    method: &str,
    url: &str,
    headers: &str,
    request_body: &str,
    request_body_truncated: bool,
  ) -> BreakpointDecision {
    let id = self.next_id.fetch_add(1, Ordering::SeqCst);
    let (sender, receiver) = channel();
    if let Ok(mut pending) = self.pending.lock() {
      pending.insert(id, sender);
    }
    let _ = self.events.send(json!({
      "event": "breakpoint",
      "data": {
        "id": id,
        "host": host,
        "method": method,
        "url": url,
        "headers": headers,
        "requestBody": request_body,
        "requestBodyTruncated": request_body_truncated,
        "timeoutMs": 30000,
      }
    }));
    let decision = receiver
      .recv_timeout(Duration::from_secs(30))
      .unwrap_or(BreakpointDecision::Allow);
    if let Ok(mut pending) = self.pending.lock() {
      pending.remove(&id);
    }
    decision
  }
}

/// 每个请求的记账回调：method, url, status, bytes_in, bytes_out, ms, mocked,
/// request_headers, request_body, response_body, body_truncated。
pub(crate) type RequestRecorder<'a> = &'a mut dyn FnMut(
  &str,
  &str,
  u16,
  u64,
  u64,
  u64,
  bool,
  Option<&str>,
  Option<&str>,
  Option<&str>,
  bool,
);

const BODY_CAPTURE_LIMIT: usize = 32 * 1024;
const HEADER_CAPTURE_LIMIT: usize = 8 * 1024;
/// 断点可预读/可替换的请求体上限（Fixed 体）。超限原样转发、不支持换体。
const BREAKPOINT_BODY_LIMIT: usize = 64 * 1024;

/// 有界 body 捕获（请求/响应各一份；超限只留前 32KB 并标记）。
#[derive(Default)]
pub(crate) struct BodyCapture {
  data: Vec<u8>,
  truncated: bool,
}

impl BodyCapture {
  fn new() -> Self {
    Self::default()
  }

  fn append(&mut self, bytes: &[u8]) {
    if self.truncated || bytes.is_empty() {
      return;
    }
    let remaining = BODY_CAPTURE_LIMIT.saturating_sub(self.data.len());
    if bytes.len() > remaining {
      self.data.extend_from_slice(&bytes[..remaining]);
      self.truncated = true;
    } else {
      self.data.extend_from_slice(bytes);
    }
  }

  fn is_empty(&self) -> bool {
    self.data.is_empty() && !self.truncated
  }

  fn preview(&self) -> Option<String> {
    if self.is_empty() {
      return None;
    }
    match std::str::from_utf8(&self.data) {
      Ok(text) if !text.contains('\0') => Some(text.to_string()),
      _ => Some(format!(
        "(binary, {}{} bytes)",
        self.data.len(),
        if self.truncated { "+" } else { "" }
      )),
    }
  }
}

fn clip(value: &str, max: usize) -> (&str, bool) {
  if value.len() <= max {
    return (value, false);
  }
  let mut end = max;
  while end > 0 && !value.is_char_boundary(end) {
    end -= 1;
  }
  (&value[..end], true)
}

pub(crate) fn handle(
  client: TcpStream,
  host: &str,
  port: u16,
  mitm: &Mitm,
  limiter: Option<crate::SharedLimiter>,
  breakpoints: Option<&BreakpointRuntime>,
  record: RequestRecorder<'_>,
) -> io::Result<MitmResult> {
  let mut client = client;
  client.write_all(b"HTTP/1.1 200 Connection Established\r\n\r\n")?;
  let server_config = mitm.server_config(host).map_err(io::Error::other)?;
  let connection = ServerConnection::new(server_config).map_err(io::Error::other)?;
  let mut tls = rustls::StreamOwned::new(connection, client);

  let mut bytes_in = 0u64;
  let mut bytes_out = 0u64;
  let mut first_url: Option<String> = None;
  let mut mocked_any = false;

  // 长连接：同一条客户端 TLS 连接上循环处理请求；上游仍每请求一条短连接
  // （省掉的是客户端侧的 CONNECT/TLS 握手，这是主要收益）。
  while let Ok(head) = read_head(&mut tls) {
    if head.is_empty() {
      break;
    }
    let Some((method, path, version, mut headers)) = parse_request(&head) else {
      break;
    };
    let url = format!("https://{host}{path}");
    if first_url.is_none() {
      first_url = Some(url.clone());
    }
    let request_started = Instant::now();
    let request_head_bytes = head.len() as u64;
    let client_close = wants_close(&headers);
    let headers_preview = headers
      .iter()
      .map(|(name, value)| format!("{name}: {value}"))
      .collect::<Vec<_>>()
      .join("\r\n");
    let (headers_clipped, headers_truncated) = clip(&headers_preview, HEADER_CAPTURE_LIMIT);

    let upgrade = headers
      .iter()
      .any(|(name, _)| name.eq_ignore_ascii_case("upgrade"));

    // 断点（v0.8.100；v0.9.0 件 6 起可带体改写）：在 mock/转发之前挂起，
    // 等 UI/Agent 决策或 30 秒超时。Fixed ≤ BREAKPOINT_BODY_LIMIT 的请求体
    // 在挂起前**预读**——事件带预览、决策可整体替换；chunked/超大体的改写
    // 不支持（请求体原样转发，事件里没有预览）。
    let mut held_request_body: Option<Vec<u8>> = None;
    let mut response_body_override: Option<String> = None;
    if let Some(runtime) = breakpoints {
      if mitm.config.breakpoint_matches(&url, &method) {
        let mut body_preview = String::new();
        let mut body_preview_truncated = false;
        if !upgrade {
          let shape = RequestBody::from_headers(&headers);
          eprintln!(
            "[dbg] bp pre-read shape={}",
            match shape {
              RequestBody::None => "none",
              RequestBody::Fixed(_) => "fixed",
              RequestBody::Chunked => "chunked",
            }
          );
          match shape {
            RequestBody::None => {
              held_request_body = Some(Vec::new());
            }
            RequestBody::Fixed(length) if length <= BREAKPOINT_BODY_LIMIT as u64 => {
              let mut buffer = vec![0u8; length as usize];
              let mut filled = 0usize;
              while filled < buffer.len() {
                let read = tls.read(&mut buffer[filled..])?;
                if read == 0 {
                  break;
                }
                filled += read;
              }
              buffer.truncate(filled);
              let lossy = String::from_utf8_lossy(&buffer);
              let (text, truncated) = clip(&lossy, BODY_CAPTURE_LIMIT);
              body_preview = text.to_string();
              body_preview_truncated = truncated;
              held_request_body = Some(buffer);
            }
            // chunked / 超大体：不预读、不支持改写。
            _ => {}
          }
        }
        match runtime.wait(
          host,
          &method,
          &url,
          headers_clipped,
          &body_preview,
          body_preview_truncated,
        ) {
          BreakpointDecision::Allow => {}
          BreakpointDecision::Modify {
            headers: overrides,
            request_body,
            response_body,
          } => {
            for (name, value) in overrides {
              if let Some(existing) = headers
                .iter_mut()
                .find(|(key, _)| key.eq_ignore_ascii_case(&name))
              {
                existing.1 = value;
              } else {
                headers.push((name, value));
              }
            }
            if let Some(replacement) = request_body {
              // 只有预读成功的请求才可换体（chunked/超大忽略替换，原样转发）。
              if held_request_body.is_some() {
                let bytes = replacement.into_bytes();
                headers.retain(|(name, _)| {
                  !name.eq_ignore_ascii_case("content-length")
                    && !name.eq_ignore_ascii_case("transfer-encoding")
                });
                headers.push(("Content-Length".to_string(), bytes.len().to_string()));
                held_request_body = Some(bytes);
              }
            }
            response_body_override = response_body;
          }
          BreakpointDecision::Block => {
            let body = "Blocked by a breakpoint.";
            let mut discard = BodyCapture::new();
            let body_bytes = if let Some(held) = held_request_body.as_deref() {
              discard.append(held);
              held.len() as u64
            } else {
              forward_request_body(
                &mut tls,
                &mut std::io::sink(),
                RequestBody::from_headers(&headers),
                limiter.as_ref(),
                &mut discard,
              )?
            };
            let response = format!(
              "HTTP/1.1 403 Forbidden\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: {}\r\nConnection: {}\r\n\r\n",
              body.len(),
              if client_close { "close" } else { "keep-alive" }
            );
            tls.write_all(response.as_bytes())?;
            tls.write_all(body.as_bytes())?;
            tls.flush()?;
            let response_bytes = response.len() as u64 + body.len() as u64;
            bytes_in += request_head_bytes + body_bytes;
            bytes_out += response_bytes;
            record(
              &method,
              &url,
              403,
              request_head_bytes + body_bytes,
              response_bytes,
              request_started.elapsed().as_millis() as u64,
              false,
              Some(headers_clipped),
              discard.preview().as_deref(),
              Some(body),
              headers_truncated || discard.truncated,
            );
            if client_close {
              break;
            }
            continue;
          }
          BreakpointDecision::Mock {
            status,
            content_type,
            body,
          } => {
            let mut discard = BodyCapture::new();
            let body_bytes = if let Some(held) = held_request_body.as_deref() {
              discard.append(held);
              held.len() as u64
            } else {
              forward_request_body(
                &mut tls,
                &mut std::io::sink(),
                RequestBody::from_headers(&headers),
                limiter.as_ref(),
                &mut discard,
              )?
            };
            let payload = body.as_bytes();
            let response = format!(
              "HTTP/1.1 {} {}\r\nContent-Type: {}\r\nContent-Length: {}\r\nConnection: {}\r\n\r\n",
              status,
              status_text(status),
              content_type,
              payload.len(),
              if client_close { "close" } else { "keep-alive" }
            );
            tls.write_all(response.as_bytes())?;
            if let Some(limiter) = &limiter {
              limiter.wait(payload.len());
            }
            tls.write_all(payload)?;
            tls.flush()?;
            let response_bytes = response.len() as u64 + payload.len() as u64;
            bytes_in += request_head_bytes + body_bytes;
            bytes_out += response_bytes;
            record(
              &method,
              &url,
              status,
              request_head_bytes + body_bytes,
              response_bytes,
              request_started.elapsed().as_millis() as u64,
              false,
              Some(headers_clipped),
              discard.preview().as_deref(),
              Some(body.as_str()),
              headers_truncated || discard.truncated,
            );
            if client_close {
              break;
            }
            continue;
          }
        }
      }
    }

    // 规则：响应 mock 优先。
    if let Some(mock) = mitm.config.mock_for(&url) {
      mocked_any = true;
      // 请求体必须读掉，否则下一条 keep-alive 请求会从 body 中间开始解析。
      let mut request_capture = BodyCapture::new();
      let body_bytes = if let Some(held) = held_request_body.as_deref() {
        request_capture.append(held);
        held.len() as u64
      } else {
        forward_request_body(
          &mut tls,
          &mut std::io::sink(),
          RequestBody::from_headers(&headers),
          limiter.as_ref(),
          &mut request_capture,
        )?
      };
      let (mock_body, mock_truncated) = clip(&mock.body, BODY_CAPTURE_LIMIT);
      let body = mock.body.as_bytes();
      let response = format!(
        "HTTP/1.1 {} {}\r\nContent-Type: {}\r\nContent-Length: {}\r\nConnection: {}\r\n\r\n",
        mock.status,
        status_text(mock.status),
        mock.content_type,
        body.len(),
        if client_close { "close" } else { "keep-alive" }
      );
      tls.write_all(response.as_bytes())?;
      if let Some(limiter) = &limiter {
        limiter.wait(body.len());
      }
      tls.write_all(body)?;
      tls.flush()?;
      let response_bytes = response.len() as u64 + body.len() as u64;
      bytes_in += request_head_bytes + body_bytes;
      bytes_out += response_bytes;
      record(
        &method,
        &url,
        mock.status,
        request_head_bytes + body_bytes,
        response_bytes,
        request_started.elapsed().as_millis() as u64,
        true,
        Some(headers_clipped),
        request_capture.preview().as_deref(),
        Some(mock_body),
        headers_truncated || mock_truncated || request_capture.truncated,
      );
      if client_close {
        break;
      }
      continue;
    }

    // 规则：请求头改写（同名覆盖）。
    for rule in &mitm.config.request_headers {
      if let Some(existing) = headers
        .iter_mut()
        .find(|(name, _)| name.eq_ignore_ascii_case(&rule.name))
      {
        existing.1 = rule.value.clone();
      } else {
        headers.push((rule.name.clone(), rule.value.clone()));
      }
    }

    let request_body = RequestBody::from_headers(&headers);
    let mut request = format!("{method} {path} {version}\r\n");
    for (name, value) in &headers {
      if name.eq_ignore_ascii_case("proxy-connection") {
        continue;
      }
      if name.eq_ignore_ascii_case("connection") && !upgrade {
        continue;
      }
      request.push_str(&format!("{name}: {value}\r\n"));
    }
    if upgrade {
      // WebSocket/h2c：保留 Upgrade/Connection，升级后走双向 relay。
      request.push_str("\r\n");
    } else {
      // 上游短连接：响应结束即 EOF，便于按 framing 转发。
      request.push_str("Connection: close\r\n\r\n");
    }

    let upstream = TcpStream::connect((host, port))?;
    let server_name = ServerName::try_from(host.to_string()).map_err(io::Error::other)?;
    let client_connection =
      ClientConnection::new(mitm.upstream_config(), server_name).map_err(io::Error::other)?;
    let mut origin = rustls::StreamOwned::new(client_connection, upstream);
    origin.write_all(request.as_bytes())?;
    bytes_in += request.len() as u64;
    let mut request_capture = BodyCapture::new();
    if let Some(held) = held_request_body.take() {
      // 断点预读过的请求体（可能已被决策替换）：直接写上游，不再从客户端流式转发。
      if let Some(limiter) = &limiter {
        limiter.wait(held.len());
      }
      origin.write_all(&held)?;
      request_capture.append(&held);
      bytes_in += held.len() as u64;
    } else {
      bytes_in += forward_request_body(
        &mut tls,
        &mut origin,
        request_body,
        limiter.as_ref(),
        &mut request_capture,
      )?;
    }

    let response_head = read_head(&mut origin)?;
    if response_head.is_empty() {
      break;
    }
    let status = parse_status(&response_head);
    if status == 101 && upgrade {
      // 升级成功：原样转发 101，然后把两个 TLS 流按字节双向转发。
      tls.write_all(response_head.as_bytes())?;
      tls.flush()?;
      let (relay_in, relay_out) = relay_upgraded(&mut tls, &mut origin, limiter.as_ref())?;
      bytes_in += relay_in;
      bytes_out += response_head.len() as u64 + relay_out;
      record(
        &method,
        &url,
        101,
        bytes_in,
        bytes_out,
        request_started.elapsed().as_millis() as u64,
        false,
        Some(headers_clipped),
        request_capture.preview().as_deref(),
        None,
        headers_truncated || request_capture.truncated,
      );
      break;
    }
    if let Some(override_body) = response_body_override.as_deref() {
      // v0.9.0 件 6：响应体整体替换。上游体直接丢弃（上游是短连接，弃 socket 即可），
      // 客户端收到自造响应：状态行沿用上游，逐跳/体相关头重写（Content-Length 重算、
      // Transfer-Encoding/Content-Encoding 摘除）。
      let payload = override_body.as_bytes();
      let status_line = response_head.lines().next().unwrap_or("HTTP/1.1 200 OK");
      let mut head = String::new();
      head.push_str(status_line);
      head.push_str("\r\n");
      for line in response_head.split("\r\n").skip(1) {
        if line.is_empty() {
          break;
        }
        let lower = line.to_ascii_lowercase();
        if lower.starts_with("connection:")
          || lower.starts_with("proxy-connection:")
          || lower.starts_with("content-length:")
          || lower.starts_with("transfer-encoding:")
          || lower.starts_with("content-encoding:")
        {
          continue;
        }
        head.push_str(line);
        head.push_str("\r\n");
      }
      head.push_str(&format!("Content-Length: {}\r\n", payload.len()));
      head.push_str(if client_close {
        "Connection: close\r\n\r\n"
      } else {
        "Connection: keep-alive\r\n\r\n"
      });
      tls.write_all(head.as_bytes())?;
      if let Some(limiter) = &limiter {
        limiter.wait(payload.len());
      }
      tls.write_all(payload)?;
      tls.flush()?;
      let (preview, preview_truncated) = clip(override_body, BODY_CAPTURE_LIMIT);
      let response_bytes = head.len() as u64 + payload.len() as u64;
      bytes_out += response_bytes;
      record(
        &method,
        &url,
        status,
        bytes_in,
        response_bytes,
        request_started.elapsed().as_millis() as u64,
        false,
        Some(headers_clipped),
        request_capture.preview().as_deref(),
        Some(preview),
        headers_truncated || request_capture.truncated || preview_truncated,
      );
      if client_close {
        break;
      }
      continue;
    }
    let framing = ResponseFraming::parse(&response_head, &method);
    let force_close = client_close || framing == ResponseFraming::UntilEof;
    let rewritten = rewrite_response_head(&response_head, force_close);
    tls.write_all(rewritten.as_bytes())?;
    let mut response_capture = BodyCapture::new();
    let response_body_bytes = copy_response_body(
      &mut origin,
      &mut tls,
      framing,
      limiter.as_ref(),
      &mut response_capture,
    )?;
    let response_bytes = rewritten.len() as u64 + response_body_bytes;
    bytes_out += response_bytes;
    record(
      &method,
      &url,
      status,
      bytes_in,
      response_bytes,
      request_started.elapsed().as_millis() as u64,
      false,
      Some(headers_clipped),
      request_capture.preview().as_deref(),
      response_capture.preview().as_deref(),
      headers_truncated || request_capture.truncated || response_capture.truncated,
    );
    tls.flush()?;
    if force_close {
      break;
    }
  }

  tls.conn.send_close_notify();
  let _ = tls.flush();
  Ok(MitmResult {
    bytes_in,
    bytes_out,
    url: first_url,
    mocked: mocked_any,
  })
}

type ParsedRequest = (String, String, String, Vec<(String, String)>);

fn parse_status(head: &str) -> u16 {
  head
    .lines()
    .next()
    .and_then(|line| line.split_whitespace().nth(1))
    .and_then(|value| value.parse().ok())
    .unwrap_or(0)
}

fn parse_request(head: &str) -> Option<ParsedRequest> {
  let mut lines = head.split("\r\n");
  let request_line = lines.next().unwrap_or("");
  let mut parts = request_line.split_whitespace();
  let method = parts.next().unwrap_or("").to_string();
  let path = parts.next().unwrap_or("").to_string();
  let version = parts.next().unwrap_or("HTTP/1.1").to_string();
  if method.is_empty() || path.is_empty() {
    return None;
  }
  let mut headers = Vec::new();
  for line in lines {
    if line.is_empty() {
      break;
    }
    if let Some((name, value)) = line.split_once(':') {
      headers.push((name.trim().to_string(), value.trim().to_string()));
    }
  }
  Some((method, path, version, headers))
}

fn wants_close(headers: &[(String, String)]) -> bool {
  header_value(headers, "connection")
    .map(|value| value.to_ascii_lowercase().contains("close"))
    .unwrap_or(false)
}

enum RequestBody {
  None,
  Fixed(u64),
  Chunked,
}

impl RequestBody {
  fn from_headers(headers: &[(String, String)]) -> Self {
    if header_value(headers, "transfer-encoding")
      .map(|value| value.to_ascii_lowercase().contains("chunked"))
      .unwrap_or(false)
    {
      return Self::Chunked;
    }
    match header_value(headers, "content-length").and_then(|value| value.parse::<u64>().ok()) {
      Some(0) | None => Self::None,
      Some(length) => Self::Fixed(length),
    }
  }
}

fn forward_request_body(
  client: &mut impl Read,
  origin: &mut impl Write,
  body: RequestBody,
  limiter: Option<&crate::SharedLimiter>,
  capture: &mut BodyCapture,
) -> io::Result<u64> {
  let mut total = 0u64;
  match body {
    RequestBody::None => {}
    RequestBody::Fixed(length) => {
      let mut remaining = length;
      let mut buffer = [0u8; 16 * 1024];
      while remaining > 0 {
        // **按剩余字节数读**：多读的字节会被这里丢弃（read 会跨越 body 边界，
        // 下一条 keep-alive 请求的字节随之丢失——v0.9.0 件 6 单测抓到的 bug）。
        let want = (remaining as usize).min(buffer.len());
        let read = client.read(&mut buffer[..want])?;
        if read == 0 {
          break;
        }
        let take = read;
        if let Some(limiter) = limiter {
          limiter.wait(take);
        }
        origin.write_all(&buffer[..take])?;
        capture.append(&buffer[..take]);
        total += take as u64;
        remaining -= take as u64;
      }
    }
    RequestBody::Chunked => loop {
      let line = read_line(client)?;
      origin.write_all(line.as_bytes())?;
      origin.write_all(b"\r\n")?;
      total += line.len() as u64 + 2;
      let size =
        usize::from_str_radix(line.split(';').next().unwrap_or("0").trim(), 16).unwrap_or(0);
      if size == 0 {
        let tail = read_line(client)?;
        origin.write_all(tail.as_bytes())?;
        origin.write_all(b"\r\n")?;
        break;
      }
      let mut remaining = size + 2;
      let mut buffer = [0u8; 16 * 1024];
      while remaining > 0 {
        // 同上：只读本 chunk 剩余字节，绝不吞掉下一行。
        let want = remaining.min(buffer.len());
        let read = client.read(&mut buffer[..want])?;
        if read == 0 {
          break;
        }
        let take = read;
        if let Some(limiter) = limiter {
          limiter.wait(take);
        }
        origin.write_all(&buffer[..take])?;
        let payload = take.min(remaining.saturating_sub(2));
        capture.append(&buffer[..payload]);
        total += take as u64;
        remaining -= take;
      }
    },
  }
  Ok(total)
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum ResponseFraming {
  None,
  Fixed(u64),
  Chunked,
  UntilEof,
}

impl ResponseFraming {
  fn parse(head: &str, method: &str) -> Self {
    let status = head
      .lines()
      .next()
      .and_then(|line| line.split_whitespace().nth(1))
      .and_then(|value| value.parse::<u16>().ok())
      .unwrap_or(0);
    if method.eq_ignore_ascii_case("HEAD")
      || status == 204
      || status == 304
      || (100..200).contains(&status)
    {
      return Self::None;
    }
    let mut headers = Vec::new();
    for line in head.split("\r\n").skip(1) {
      if line.is_empty() {
        break;
      }
      if let Some((name, value)) = line.split_once(':') {
        headers.push((name.trim().to_string(), value.trim().to_string()));
      }
    }
    if let Some(length) =
      header_value(&headers, "content-length").and_then(|value| value.parse::<u64>().ok())
    {
      return if length == 0 {
        Self::None
      } else {
        Self::Fixed(length)
      };
    }
    if header_value(&headers, "transfer-encoding")
      .map(|value| value.to_ascii_lowercase().contains("chunked"))
      .unwrap_or(false)
    {
      return Self::Chunked;
    }
    Self::UntilEof
  }
}

/// 去掉逐跳的 Connection 头，按"是否继续复用"重写。
fn rewrite_response_head(head: &str, force_close: bool) -> String {
  let mut out = String::new();
  let mut lines = head.split("\r\n");
  out.push_str(lines.next().unwrap_or("HTTP/1.1 502 Bad Gateway"));
  out.push_str("\r\n");
  for line in lines {
    if line.is_empty() {
      break;
    }
    let lower = line.to_ascii_lowercase();
    if lower.starts_with("connection:") || lower.starts_with("proxy-connection:") {
      continue;
    }
    out.push_str(line);
    out.push_str("\r\n");
  }
  out.push_str(if force_close {
    "Connection: close\r\n\r\n"
  } else {
    "Connection: keep-alive\r\n\r\n"
  });
  out
}

fn copy_response_body(
  origin: &mut impl Read,
  client: &mut impl Write,
  framing: ResponseFraming,
  limiter: Option<&crate::SharedLimiter>,
  capture: &mut BodyCapture,
) -> io::Result<u64> {
  let mut total = 0u64;
  match framing {
    ResponseFraming::None => {}
    ResponseFraming::Fixed(length) => {
      let mut remaining = length;
      let mut buffer = [0u8; 16 * 1024];
      while remaining > 0 {
        // **按剩余字节数读**：多读的字节会被丢弃（read 跨越 body 边界时
        // 会吞掉下一个 chunk 行/后续字节——v0.9.0 件 6 修复的同类 bug）。
        let want = (remaining as usize).min(buffer.len());
        let read = origin.read(&mut buffer[..want])?;
        if read == 0 {
          break;
        }
        let take = read;
        if let Some(limiter) = limiter {
          limiter.wait(take);
        }
        client.write_all(&buffer[..take])?;
        capture.append(&buffer[..take]);
        total += take as u64;
        remaining -= take as u64;
      }
    }
    ResponseFraming::Chunked => loop {
      let line = read_line(origin)?;
      client.write_all(line.as_bytes())?;
      client.write_all(b"\r\n")?;
      total += line.len() as u64 + 2;
      let size =
        usize::from_str_radix(line.split(';').next().unwrap_or("0").trim(), 16).unwrap_or(0);
      if size == 0 {
        let tail = read_line(origin)?;
        client.write_all(tail.as_bytes())?;
        client.write_all(b"\r\n")?;
        break;
      }
      let mut remaining = size + 2;
      let mut buffer = [0u8; 16 * 1024];
      while remaining > 0 {
        let want = remaining.min(buffer.len());
        let read = origin.read(&mut buffer[..want])?;
        if read == 0 {
          break;
        }
        let take = read;
        if let Some(limiter) = limiter {
          limiter.wait(take);
        }
        client.write_all(&buffer[..take])?;
        let payload = take.min(remaining.saturating_sub(2));
        capture.append(&buffer[..payload]);
        total += take as u64;
        remaining -= take;
      }
    },
    ResponseFraming::UntilEof => {
      let mut buffer = [0u8; 16 * 1024];
      loop {
        match origin.read(&mut buffer) {
          Ok(0) | Err(_) => break,
          Ok(read) => {
            if let Some(limiter) = limiter {
              limiter.wait(read);
            }
            client.write_all(&buffer[..read])?;
            capture.append(&buffer[..read]);
            total += read as u64;
          }
        }
      }
    }
  }
  Ok(total)
}

/// 升级后的双向 relay（v0.8.100）：两个 TLS 流都切成非阻塞，单线程轮询搬运
/// 明文；任一方向 EOF 即收尾（best-effort close_notify）。返回 (入, 出) 字节。
fn relay_upgraded(
  client: &mut rustls::StreamOwned<rustls::ServerConnection, TcpStream>,
  origin: &mut rustls::StreamOwned<rustls::ClientConnection, TcpStream>,
  limiter: Option<&crate::SharedLimiter>,
) -> io::Result<(u64, u64)> {
  client.sock.set_nonblocking(true)?;
  origin.sock.set_nonblocking(true)?;
  let mut to_origin: Vec<u8> = Vec::new();
  let mut to_client: Vec<u8> = Vec::new();
  let mut in_bytes = 0u64;
  let mut out_bytes = 0u64;
  let mut client_open = true;
  let mut origin_open = true;

  loop {
    let mut progress = false;

    if client_open {
      match client.conn.read_tls(&mut client.sock) {
        Ok(0) => client_open = false,
        Ok(read) => {
          progress = true;
          in_bytes += read as u64;
          client
            .conn
            .process_new_packets()
            .map_err(io::Error::other)?;
        }
        Err(ref error) if error.kind() == io::ErrorKind::WouldBlock => {}
        Err(error) => return Err(error),
      }
    }
    loop {
      let mut buffer = [0u8; 16 * 1024];
      match client.conn.reader().read(&mut buffer) {
        Ok(0) => break,
        Ok(read) => {
          if let Some(limiter) = limiter {
            limiter.wait(read);
          }
          to_origin.extend_from_slice(&buffer[..read]);
          progress = true;
        }
        Err(ref error) if error.kind() == io::ErrorKind::WouldBlock => break,
        Err(error) => return Err(error),
      }
    }
    while !to_origin.is_empty() {
      match origin.conn.writer().write(&to_origin) {
        Ok(0) => break,
        Ok(written) => {
          to_origin.drain(..written);
          progress = true;
        }
        Err(ref error) if error.kind() == io::ErrorKind::WouldBlock => break,
        Err(error) => return Err(error),
      }
    }
    progress |= flush_client(&mut origin.conn, &mut origin.sock)? > 0;

    if origin_open {
      match origin.conn.read_tls(&mut origin.sock) {
        Ok(0) => origin_open = false,
        Ok(read) => {
          progress = true;
          out_bytes += read as u64;
          origin
            .conn
            .process_new_packets()
            .map_err(io::Error::other)?;
        }
        Err(ref error) if error.kind() == io::ErrorKind::WouldBlock => {}
        Err(error) => return Err(error),
      }
    }
    loop {
      let mut buffer = [0u8; 16 * 1024];
      match origin.conn.reader().read(&mut buffer) {
        Ok(0) => break,
        Ok(read) => {
          if let Some(limiter) = limiter {
            limiter.wait(read);
          }
          to_client.extend_from_slice(&buffer[..read]);
          progress = true;
        }
        Err(ref error) if error.kind() == io::ErrorKind::WouldBlock => break,
        Err(error) => return Err(error),
      }
    }
    while !to_client.is_empty() {
      match client.conn.writer().write(&to_client) {
        Ok(0) => break,
        Ok(written) => {
          to_client.drain(..written);
          progress = true;
        }
        Err(ref error) if error.kind() == io::ErrorKind::WouldBlock => break,
        Err(error) => return Err(error),
      }
    }
    progress |= flush_server(&mut client.conn, &mut client.sock)? > 0;

    if !client_open && to_origin.is_empty() {
      break;
    }
    if !origin_open && to_client.is_empty() {
      break;
    }
    if !progress {
      std::thread::sleep(Duration::from_millis(5));
    }
  }

  client.conn.send_close_notify();
  let _ = flush_server(&mut client.conn, &mut client.sock);
  origin.conn.send_close_notify();
  let _ = flush_client(&mut origin.conn, &mut origin.sock);
  Ok((in_bytes, out_bytes))
}

fn flush_server(connection: &mut ServerConnection, socket: &mut TcpStream) -> io::Result<u64> {
  let mut total = 0u64;
  while connection.wants_write() {
    match connection.write_tls(socket) {
      Ok(0) => break,
      Ok(written) => total += written as u64,
      Err(ref error) if error.kind() == io::ErrorKind::WouldBlock => break,
      Err(error) => return Err(error),
    }
  }
  Ok(total)
}

fn flush_client(connection: &mut ClientConnection, socket: &mut TcpStream) -> io::Result<u64> {
  let mut total = 0u64;
  while connection.wants_write() {
    match connection.write_tls(socket) {
      Ok(0) => break,
      Ok(written) => total += written as u64,
      Err(ref error) if error.kind() == io::ErrorKind::WouldBlock => break,
      Err(error) => return Err(error),
    }
  }
  Ok(total)
}

fn status_text(status: u16) -> &'static str {
  match status {
    200 => "OK",
    201 => "Created",
    204 => "No Content",
    301 => "Moved Permanently",
    302 => "Found",
    304 => "Not Modified",
    400 => "Bad Request",
    401 => "Unauthorized",
    403 => "Forbidden",
    404 => "Not Found",
    500 => "Internal Server Error",
    502 => "Bad Gateway",
    503 => "Service Unavailable",
    _ => "OK",
  }
}

fn header_value(headers: &[(String, String)], name: &str) -> Option<String> {
  headers
    .iter()
    .find(|(key, _)| key.eq_ignore_ascii_case(name))
    .map(|(_, value)| value.clone())
}

fn read_head<R: Read>(stream: &mut R) -> io::Result<String> {
  // 逐字节读到 \r\n\r\n：块读会吞掉请求体的开头，body 转发随之丢字节。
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

fn read_line<R: Read>(stream: &mut R) -> io::Result<String> {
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
    if line.len() > 64 * 1024 {
      break;
    }
  }
  Ok(String::from_utf8_lossy(&line).into_owned())
}

#[cfg(test)]
mod tests {
  use super::*;

  #[test]
  fn generates_a_ca_and_leaf_chain() {
    let (cert_pem, key_pem) = generate_ca().expect("ca");
    assert!(cert_pem.contains("BEGIN CERTIFICATE"));
    assert!(key_pem.contains("PRIVATE KEY"));
    let config = MitmConfig {
      cert_pem,
      key_pem,
      ..Default::default()
    };
    let mitm = Mitm::new(config);
    let first = mitm.server_config("example.com").expect("leaf");
    let second = mitm.server_config("example.com").expect("cached");
    assert!(Arc::ptr_eq(&first, &second), "leaf config should be cached");
    assert!(mitm.server_config("127.0.0.1").is_ok());
  }

  fn start_tls_origin(config: Arc<ServerConfig>, seen: Arc<Mutex<Vec<String>>>) -> u16 {
    let listener = std::net::TcpListener::bind(("127.0.0.1", 0)).expect("origin bind");
    let port = listener.local_addr().expect("addr").port();
    std::thread::spawn(move || {
      for stream in listener.incoming().flatten() {
        let config = config.clone();
        let seen = seen.clone();
        std::thread::spawn(move || {
          let Ok(connection) = ServerConnection::new(config) else {
            return;
          };
          let mut tls = rustls::StreamOwned::new(connection, stream);
          let head = read_head(&mut tls).unwrap_or_default();
          if let Some(line) = head
            .lines()
            .find(|line| line.to_ascii_lowercase().starts_with("x-desire-test:"))
          {
            seen.lock().expect("seen").push(line.to_string());
          }
          let body = "origin-body";
          let response = format!(
            "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
            body.len()
          );
          let _ = tls.write_all(response.as_bytes());
          let _ = tls.flush();
          tls.conn.send_close_notify();
          let _ = tls.flush();
        });
      }
    });
    port
  }

  fn tls_client(
    ca_pem: &str,
    proxy_port: u16,
    origin_port: u16,
  ) -> rustls::StreamOwned<ClientConnection, TcpStream> {
    let mut tcp = TcpStream::connect(("127.0.0.1", proxy_port)).expect("connect proxy");
    tcp
      .write_all(format!("CONNECT 127.0.0.1:{origin_port} HTTP/1.1\r\n\r\n").as_bytes())
      .expect("CONNECT");
    let mut head = [0u8; 64];
    let _ = tcp.read(&mut head).expect("read 200");
    let mut roots = RootCertStore::empty();
    for cert in rustls_pemfile::certs(&mut ca_pem.as_bytes()).flatten() {
      roots.add(cert).expect("root");
    }
    let config = ClientConfig::builder()
      .with_root_certificates(roots)
      .with_no_client_auth();
    let name = ServerName::try_from("127.0.0.1").expect("name");
    let connection = ClientConnection::new(Arc::new(config), name).expect("client conn");
    rustls::StreamOwned::new(connection, tcp)
  }

  #[test]
  fn mitm_mocks_and_rewrites_headers_over_tls() {
    let (ca_cert, ca_key) = generate_ca().expect("ca");
    let origin_config = issue_server_config(&ca_cert, &ca_key, "127.0.0.1").expect("origin cfg");
    let seen = Arc::new(Mutex::new(Vec::new()));
    let origin_port = start_tls_origin(origin_config, seen.clone());

    let (event_tx, _event_rx) = std::sync::mpsc::channel();
    let mitm_config = MitmConfig {
      cert_pem: ca_cert.clone(),
      key_pem: ca_key.clone(),
      upstream_ca_pem: Some(ca_cert.clone()),
      mocks: vec![MockRule {
        url_contains: "/mocked".to_string(),
        status: 200,
        content_type: "text/plain".to_string(),
        body: "mocked-body".to_string(),
      }],
      request_headers: vec![HeaderRule {
        name: "X-Desire-Test".to_string(),
        value: "1".to_string(),
      }],
      ..Default::default()
    };
    let config = crate::Config {
      upstream: None,
      throttle: crate::Throttle::default(),
      rules: crate::Rules::default(),
      mitm: Some(mitm_config),
    };
    let mut proxy = crate::ProxyServer::start(config, event_tx).expect("proxy");

    // 1) 透传 + 请求头改写：源站应该看到 X-Desire-Test: 1。
    let mut client = tls_client(&ca_cert, proxy.port, origin_port);
    client
      .write_all(b"GET /echo HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n")
      .expect("write");
    let mut response = String::new();
    client.read_to_string(&mut response).expect("read");
    assert!(response.contains("origin-body"), "{response}");
    let headers = seen.lock().expect("seen").clone();
    assert!(
      headers
        .iter()
        .any(|line| line.eq_ignore_ascii_case("x-desire-test: 1")),
      "origin did not receive the rewritten header: {headers:?}"
    );

    // 2) 响应 mock：不碰源站。
    let mut client = tls_client(&ca_cert, proxy.port, origin_port);
    client
      .write_all(b"GET /mocked HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n")
      .expect("write");
    let mut response = String::new();
    client.read_to_string(&mut response).expect("read");
    assert!(response.contains("mocked-body"), "{response}");
    assert_eq!(
      seen.lock().expect("seen").len(),
      1,
      "mock must not reach the origin"
    );

    let stats = proxy.stats();
    assert!(
      stats["hosts"]["127.0.0.1"].as_u64().unwrap_or(0) > 0,
      "{stats}"
    );
    proxy.stop();
  }

  fn read_one_response(stream: &mut impl Read) -> String {
    let head = read_head(stream).expect("response head");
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
    format!("{head}{}", String::from_utf8_lossy(&body[..read]))
  }

  fn mitm_config(
    ca_cert: &str,
    ca_key: &str,
    hosts: Vec<String>,
    exclude: Vec<String>,
  ) -> MitmConfig {
    MitmConfig {
      cert_pem: ca_cert.to_string(),
      key_pem: ca_key.to_string(),
      upstream_ca_pem: Some(ca_cert.to_string()),
      hosts,
      exclude_hosts: exclude,
      ..Default::default()
    }
  }

  fn start_ws_origin(config: Arc<ServerConfig>) -> u16 {
    let listener = std::net::TcpListener::bind(("127.0.0.1", 0)).expect("ws bind");
    let port = listener.local_addr().expect("addr").port();
    std::thread::spawn(move || {
      if let Ok((stream, _)) = listener.accept() {
        let Ok(connection) = ServerConnection::new(config) else {
          return;
        };
        let mut tls = rustls::StreamOwned::new(connection, stream);
        let head = read_head(&mut tls).unwrap_or_default();
        if !head.to_ascii_lowercase().contains("upgrade: websocket") {
          return;
        }
        if tls
          .write_all(
            b"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n\r\n",
          )
          .is_err()
        {
          return;
        }
        let _ = tls.flush();
        let mut buffer = [0u8; 1024];
        loop {
          match tls.read(&mut buffer) {
            Ok(0) | Err(_) => break,
            Ok(read) => {
              if tls.write_all(&buffer[..read]).is_err() {
                break;
              }
              let _ = tls.flush();
            }
          }
        }
      }
    });
    port
  }

  #[test]
  fn websocket_upgrade_relays_bytes_both_ways() {
    let (ca_cert, ca_key) = generate_ca().expect("ca");
    let origin_config = issue_server_config(&ca_cert, &ca_key, "127.0.0.1").expect("origin cfg");
    let origin_port = start_ws_origin(origin_config);
    let (event_tx, _event_rx) = std::sync::mpsc::channel();
    let mut proxy = crate::ProxyServer::start(
      crate::Config {
        upstream: None,
        throttle: crate::Throttle::default(),
        rules: crate::Rules::default(),
        mitm: Some(mitm_config(&ca_cert, &ca_key, Vec::new(), Vec::new())),
      },
      event_tx,
    )
    .expect("proxy");

    let mut client = tls_client(&ca_cert, proxy.port, origin_port);
    client
      .write_all(
        b"GET /ws HTTP/1.1\r\nHost: 127.0.0.1\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n\r\n",
      )
      .expect("write upgrade");
    let head = read_head(&mut client).expect("read 101");
    assert!(head.starts_with("HTTP/1.1 101"), "{head}");
    client.write_all(b"ping-1").expect("ping 1");
    let mut reply = [0u8; 6];
    client.read_exact(&mut reply).expect("echo 1");
    assert_eq!(&reply, b"ping-1");
    client.write_all(b"ping-2").expect("ping 2");
    client.read_exact(&mut reply).expect("echo 2");
    assert_eq!(&reply, b"ping-2");
    proxy.stop();
  }

  #[test]
  fn keep_alive_serves_two_requests_on_one_connection() {
    let (ca_cert, ca_key) = generate_ca().expect("ca");
    let origin_config = issue_server_config(&ca_cert, &ca_key, "127.0.0.1").expect("origin cfg");
    let seen = Arc::new(Mutex::new(Vec::new()));
    let origin_port = start_tls_origin(origin_config, seen);
    let (event_tx, event_rx) = std::sync::mpsc::channel();
    let mut proxy = crate::ProxyServer::start(
      crate::Config {
        upstream: None,
        throttle: crate::Throttle::default(),
        rules: crate::Rules::default(),
        mitm: Some(mitm_config(&ca_cert, &ca_key, Vec::new(), Vec::new())),
      },
      event_tx,
    )
    .expect("proxy");

    let mut client = tls_client(&ca_cert, proxy.port, origin_port);
    client
      .write_all(b"GET /one HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n")
      .expect("write one");
    let first = read_one_response(&mut client);
    assert!(first.contains("origin-body"), "{first}");
    // 同一 TLS 连接上的第二个请求（没有重新 CONNECT）。
    client
      .write_all(b"GET /two HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n")
      .expect("write two");
    let second = read_one_response(&mut client);
    assert!(second.contains("origin-body"), "{second}");
    // 客户端读到第二个响应时，处理线程可能还没从 handle() 返回（connections
    // 在返回后自增）；给一个小窗口，避免并行测试下的时序抖动。
    let deadline = std::time::Instant::now() + std::time::Duration::from_secs(2);
    let mut stats = proxy.stats();
    while stats["connections"].as_u64() != Some(1) && std::time::Instant::now() < deadline {
      std::thread::sleep(std::time::Duration::from_millis(10));
      stats = proxy.stats();
    }
    assert_eq!(stats["connections"].as_u64(), Some(1), "{stats}");

    // 按请求记账：两个请求两条事件，各自带 method/status/url。
    std::thread::sleep(std::time::Duration::from_millis(100));
    let mut events = Vec::new();
    while let Ok(value) = event_rx.try_recv() {
      if value.get("event").and_then(Value::as_str) == Some("request") {
        events.push(value["data"].clone());
      }
    }
    assert_eq!(events.len(), 2, "{events:?}");
    assert!(
      events
        .iter()
        .all(|event| event["method"] == "GET" && event["status"] == 200),
      "{events:?}"
    );
    let urls: Vec<&str> = events
      .iter()
      .filter_map(|event| event["url"].as_str())
      .collect();
    assert!(
      urls.iter().any(|url| url.ends_with("/one")) && urls.iter().any(|url| url.ends_with("/two")),
      "{urls:?}"
    );
    proxy.stop();
  }

  #[test]
  #[test]
  fn excluded_hosts_are_tunneled_without_url_logging() {
    let (ca_cert, ca_key) = generate_ca().expect("ca");
    let origin_config = issue_server_config(&ca_cert, &ca_key, "127.0.0.1").expect("origin cfg");
    let seen = Arc::new(Mutex::new(Vec::new()));
    let origin_port = start_tls_origin(origin_config, seen);
    let (event_tx, event_rx) = std::sync::mpsc::channel();
    let mut proxy = crate::ProxyServer::start(
      crate::Config {
        upstream: None,
        throttle: crate::Throttle::default(),
        rules: crate::Rules::default(),
        mitm: Some(mitm_config(
          &ca_cert,
          &ca_key,
          Vec::new(),
          vec!["127.0.0.1".to_string()],
        )),
      },
      event_tx,
    )
    .expect("proxy");

    let mut client = tls_client(&ca_cert, proxy.port, origin_port);
    client
      .write_all(b"GET /tunneled HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n")
      .expect("write");
    let mut response = String::new();
    client.read_to_string(&mut response).expect("read");
    assert!(response.contains("origin-body"), "{response}");
    std::thread::sleep(std::time::Duration::from_millis(200));
    let mut saw_url = false;
    while let Ok(value) = event_rx.try_recv() {
      if value.get("event").and_then(Value::as_str) == Some("request")
        && value.get("data").and_then(|data| data.get("url")).is_some()
      {
        saw_url = true;
      }
    }
    assert!(!saw_url, "excluded host must be tunneled, not inspected");
    proxy.stop();
  }

  #[test]
  fn mock_matching_and_intercept_list() {
    let config = MitmConfig {
      hosts: vec!["api.example.com".to_string()],
      mocks: vec![MockRule {
        url_contains: "/v1/user".to_string(),
        status: 200,
        content_type: "application/json".to_string(),
        body: r#"{"name":"mock"}"#.to_string(),
      }],
      ..Default::default()
    };
    assert!(config.intercepts("api.example.com"));
    assert!(config.intercepts("x.api.example.com"));
    assert!(!config.intercepts("other.com"));
    assert!(
      config
        .mock_for("https://api.example.com/v1/user/1")
        .is_some()
    );
    assert!(
      config
        .mock_for("https://api.example.com/v1/orders")
        .is_none()
    );
  }

  // ---- v0.9.0 件 6：断点体改写 ----

  /// 读一条完整响应（head + 按 Content-Length 读体），用于 keep-alive 多次请求。
  fn read_client_response(
    client: &mut rustls::StreamOwned<ClientConnection, TcpStream>,
  ) -> (String, String) {
    let head = read_head(client).expect("response head");
    let mut length = 0usize;
    for line in head.split("\r\n").skip(1) {
      if let Some((name, value)) = line.split_once(':') {
        if name.eq_ignore_ascii_case("content-length") {
          length = value.trim().parse().unwrap_or(0);
        }
      }
    }
    let mut body = vec![0u8; length];
    if length > 0 {
      client.read_exact(&mut body).expect("response body");
    }
    (head, String::from_utf8_lossy(&body).to_string())
  }

  /// 记录请求体、原样回显（体空时回 "origin-body"）的上游；固定/分块体都读。
  fn start_body_echo_origin(config: Arc<ServerConfig>, recorded: Arc<Mutex<Vec<Vec<u8>>>>) -> u16 {
    let listener = std::net::TcpListener::bind(("127.0.0.1", 0)).expect("origin bind");
    let port = listener.local_addr().expect("addr").port();
    std::thread::spawn(move || {
      for stream in listener.incoming().flatten() {
        let config = config.clone();
        let recorded = recorded.clone();
        std::thread::spawn(move || {
          let Ok(connection) = ServerConnection::new(config) else {
            return;
          };
          let mut tls = rustls::StreamOwned::new(connection, stream);
          let Ok(head) = read_head(&mut tls) else {
            return;
          };
          if head.is_empty() {
            return;
          }
          let lower = head.to_ascii_lowercase();
          let mut body = Vec::new();
          if let Some(length) = lower
            .lines()
            .find_map(|line| line.strip_prefix("content-length:"))
            .and_then(|value| value.trim().parse::<usize>().ok())
          {
            let mut buffer = vec![0u8; length];
            if tls.read_exact(&mut buffer).is_ok() {
              body = buffer;
            }
          } else if lower.contains("transfer-encoding: chunked") {
            loop {
              let Ok(line) = read_line(&mut tls) else { break };
              let size = usize::from_str_radix(line.split(';').next().unwrap_or("0").trim(), 16)
                .unwrap_or(0);
              if size == 0 {
                let _ = read_line(&mut tls);
                break;
              }
              let mut chunk = vec![0u8; size + 2];
              if tls.read_exact(&mut chunk).is_err() {
                break;
              }
              body.extend_from_slice(&chunk[..size]);
            }
          }
          recorded.lock().expect("recorded").push(body.clone());
          let echoed = if body.is_empty() {
            b"origin-body".to_vec()
          } else {
            body
          };
          let response = format!(
            "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
            echoed.len(),
            String::from_utf8_lossy(&echoed)
          );
          let _ = tls.write_all(response.as_bytes());
          let _ = tls.flush();
          tls.conn.send_close_notify();
          let _ = tls.flush();
        });
      }
    });
    port
  }

  fn start_breakpoint_proxy(
    ca_cert: &str,
    ca_key: &str,
    breakpoints: Vec<BreakpointRule>,
  ) -> (crate::ProxyServer, std::sync::mpsc::Receiver<Value>) {
    let (event_tx, event_rx) = std::sync::mpsc::channel();
    let config = crate::Config {
      upstream: None,
      throttle: crate::Throttle::default(),
      rules: crate::Rules::default(),
      mitm: Some(MitmConfig {
        cert_pem: ca_cert.to_string(),
        key_pem: ca_key.to_string(),
        upstream_ca_pem: Some(ca_cert.to_string()),
        breakpoints,
        ..Default::default()
      }),
    };
    (
      crate::ProxyServer::start(config, event_tx).expect("proxy"),
      event_rx,
    )
  }

  #[test]
  fn breakpoint_rewrites_request_body_with_content_length() {
    let (ca_cert, ca_key) = generate_ca().expect("ca");
    let origin_config = issue_server_config(&ca_cert, &ca_key, "127.0.0.1").expect("origin cfg");
    let recorded = Arc::new(Mutex::new(Vec::new()));
    let origin_port = start_body_echo_origin(origin_config, recorded.clone());
    let (proxy, event_rx) = start_breakpoint_proxy(
      &ca_cert,
      &ca_key,
      vec![BreakpointRule {
        pattern: "/submit".to_string(),
        methods: vec!["POST".to_string()],
      }],
    );
    let runtime = proxy.breakpoints.clone();
    let previews = Arc::new(Mutex::new(Vec::new()));
    let previews_thread = previews.clone();
    let decider = std::thread::spawn(move || {
      while let Ok(event) = event_rx.recv_timeout(std::time::Duration::from_secs(5)) {
        if event["event"] != "breakpoint" {
          continue;
        }
        let id = event["data"]["id"].as_u64().expect("id");
        previews_thread.lock().expect("previews").push(
          event["data"]["requestBody"]
            .as_str()
            .unwrap_or("")
            .to_string(),
        );
        let _ = runtime.resolve(
          id,
          BreakpointDecision::Modify {
            headers: Vec::new(),
            request_body: Some("replaced-body".to_string()),
            response_body: None,
          },
        );
        break;
      }
    });

    let mut client = tls_client(&ca_cert, proxy.port, origin_port);
    client
      .write_all(
        b"POST /submit HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: 13\r\nConnection: close\r\n\r\noriginal-body",
      )
      .expect("write");
    let mut response = String::new();
    client.read_to_string(&mut response).expect("read");
    decider.join().expect("decider");

    assert!(response.contains("replaced-body"), "{response}");
    let bodies = recorded.lock().expect("recorded").clone();
    assert_eq!(
      bodies
        .first()
        .map(|body| String::from_utf8_lossy(body).to_string()),
      Some("replaced-body".to_string())
    );
    let seen_previews = previews.lock().expect("previews").clone();
    assert_eq!(
      seen_previews.first().map(String::as_str),
      Some("original-body")
    );
  }

  #[test]
  fn breakpoint_rewrites_response_body_and_client_keeps_alive() {
    let (ca_cert, ca_key) = generate_ca().expect("ca");
    let origin_config = issue_server_config(&ca_cert, &ca_key, "127.0.0.1").expect("origin cfg");
    let recorded = Arc::new(Mutex::new(Vec::new()));
    let origin_port = start_body_echo_origin(origin_config, recorded.clone());
    let (proxy, event_rx) = start_breakpoint_proxy(
      &ca_cert,
      &ca_key,
      vec![BreakpointRule {
        pattern: "/rewrite".to_string(),
        methods: vec!["GET".to_string()],
      }],
    );
    let runtime = proxy.breakpoints.clone();
    let decider = std::thread::spawn(move || {
      while let Ok(event) = event_rx.recv_timeout(std::time::Duration::from_secs(5)) {
        if event["event"] != "breakpoint" {
          continue;
        }
        let id = event["data"]["id"].as_u64().expect("id");
        let _ = runtime.resolve(
          id,
          BreakpointDecision::Modify {
            headers: Vec::new(),
            request_body: None,
            response_body: Some("overridden".to_string()),
          },
        );
        break;
      }
    });

    let mut client = tls_client(&ca_cert, proxy.port, origin_port);
    client
      .write_all(b"GET /rewrite HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n")
      .expect("write first");
    let (head, body) = read_client_response(&mut client);
    assert_eq!(body, "overridden", "{head}");
    assert!(
      head.to_ascii_lowercase().contains("content-length: 10"),
      "{head}"
    );

    // override 没有破坏 keep-alive：同一客户端连接上的下一条请求照常转发。
    client
      .write_all(b"GET /plain HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n")
      .expect("write second");
    let mut rest = String::new();
    client.read_to_string(&mut rest).expect("read second");
    assert!(rest.contains("origin-body"), "{rest}");
    decider.join().expect("decider");
  }

  #[test]
  fn breakpoint_does_not_rewrite_chunked_request_body() {
    let (ca_cert, ca_key) = generate_ca().expect("ca");
    let origin_config = issue_server_config(&ca_cert, &ca_key, "127.0.0.1").expect("origin cfg");
    let recorded = Arc::new(Mutex::new(Vec::new()));
    let origin_port = start_body_echo_origin(origin_config, recorded.clone());
    let (proxy, event_rx) = start_breakpoint_proxy(
      &ca_cert,
      &ca_key,
      vec![BreakpointRule {
        pattern: "/chunked".to_string(),
        methods: vec!["POST".to_string()],
      }],
    );
    let runtime = proxy.breakpoints.clone();
    let previews = Arc::new(Mutex::new(Vec::new()));
    let previews_thread = previews.clone();
    let decider = std::thread::spawn(move || {
      while let Ok(event) = event_rx.recv_timeout(std::time::Duration::from_secs(5)) {
        if event["event"] != "breakpoint" {
          continue;
        }
        let id = event["data"]["id"].as_u64().expect("id");
        previews_thread.lock().expect("previews").push(
          event["data"]["requestBody"]
            .as_str()
            .unwrap_or("")
            .to_string(),
        );
        // chunked 不预读：替换请求被忽略，原文照发。
        let _ = runtime.resolve(
          id,
          BreakpointDecision::Modify {
            headers: Vec::new(),
            request_body: Some("hacked".to_string()),
            response_body: None,
          },
        );
        break;
      }
    });

    let mut client = tls_client(&ca_cert, proxy.port, origin_port);
    client
      .write_all(
        b"POST /chunked HTTP/1.1\r\nHost: 127.0.0.1\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\nc\r\nchunked-body\r\n0\r\n\r\n",
      )
      .expect("write");
    let mut response = String::new();
    client.read_to_string(&mut response).expect("read");
    decider.join().expect("decider");

    assert!(response.contains("chunked-body"), "{response}");
    let bodies = recorded.lock().expect("recorded").clone();
    assert_eq!(
      bodies
        .first()
        .map(|body| String::from_utf8_lossy(body).to_string()),
      Some("chunked-body".to_string())
    );
    let seen_previews = previews.lock().expect("previews").clone();
    assert_eq!(seen_previews.first().map(String::as_str), Some(""));
  }
}
