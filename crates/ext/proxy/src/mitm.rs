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
use std::sync::{Arc, Mutex};

use rcgen::{
  BasicConstraints, CertificateParams, DistinguishedName, DnType, ExtendedKeyUsagePurpose, IsCa,
  Issuer, KeyPair, SanType,
};
use rustls::pki_types::{PrivateKeyDer, PrivatePkcs8KeyDer, ServerName};
use rustls::{ClientConfig, ClientConnection, RootCertStore, ServerConfig, ServerConnection};
use serde_json::Value;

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
  pub mocks: Vec<MockRule>,
  pub request_headers: Vec<HeaderRule>,
  /// 测试用：额外信任的上游 CA（生产不设）。
  pub upstream_ca_pem: Option<String>,
}

impl MitmConfig {
  pub fn from_json(value: &Value) -> Option<Self> {
    let object = value.as_object()?;
    let cert_pem = object.get("certPem").and_then(Value::as_str)?.to_string();
    let key_pem = object.get("keyPem").and_then(Value::as_str)?.to_string();
    let hosts = string_list(object.get("hosts"));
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
    Some(Self {
      cert_pem,
      key_pem,
      hosts,
      mocks,
      request_headers,
      upstream_ca_pem: object
        .get("upstreamCaPem")
        .and_then(Value::as_str)
        .map(str::to_string),
    })
  }

  pub fn intercepts(&self, host: &str) -> bool {
    if self.hosts.is_empty() {
      return true;
    }
    let host = host.to_ascii_lowercase();
    self.hosts.iter().any(|pattern| {
      let pattern = pattern.to_ascii_lowercase();
      host == pattern || host.ends_with(&format!(".{pattern}"))
    })
  }

  fn mock_for(&self, url: &str) -> Option<&MockRule> {
    self
      .mocks
      .iter()
      .find(|rule| url.contains(&rule.url_contains))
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

pub(crate) fn handle(
  client: TcpStream,
  host: &str,
  port: u16,
  mitm: &Mitm,
  limiter: Option<crate::SharedLimiter>,
) -> io::Result<MitmResult> {
  let mut client = client;
  client.write_all(b"HTTP/1.1 200 Connection Established\r\n\r\n")?;
  let server_config = mitm.server_config(host).map_err(io::Error::other)?;
  let connection = ServerConnection::new(server_config).map_err(io::Error::other)?;
  let mut tls = rustls::StreamOwned::new(connection, client);

  let head = read_head(&mut tls)?;
  if head.is_empty() {
    return Ok(MitmResult {
      bytes_in: 0,
      bytes_out: 0,
      url: None,
      mocked: false,
    });
  }
  let mut lines = head.split("\r\n");
  let request_line = lines.next().unwrap_or("");
  let mut parts = request_line.split_whitespace();
  let method = parts.next().unwrap_or("GET").to_string();
  let path = parts.next().unwrap_or("/").to_string();
  let version = parts.next().unwrap_or("HTTP/1.1").to_string();
  let mut headers: Vec<(String, String)> = Vec::new();
  for line in lines {
    if line.is_empty() {
      break;
    }
    if let Some((name, value)) = line.split_once(':') {
      headers.push((name.trim().to_string(), value.trim().to_string()));
    }
  }
  let url = format!("https://{host}{path}");
  let mut bytes_in = 0u64;

  // 规则：响应 mock 优先。
  if let Some(mock) = mitm.config.mock_for(&url) {
    let body = mock.body.as_bytes();
    let response = format!(
      "HTTP/1.1 {} {}\r\nContent-Type: {}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
      mock.status,
      status_text(mock.status),
      mock.content_type,
      body.len()
    );
    tls.write_all(response.as_bytes())?;
    if let Some(limiter) = &limiter {
      limiter.wait(body.len());
    }
    tls.write_all(body)?;
    tls.flush()?;
    tls.conn.send_close_notify();
    let _ = tls.flush();
    return Ok(MitmResult {
      bytes_in,
      bytes_out: body.len() as u64,
      url: Some(url),
      mocked: true,
    });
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

  let mut request = format!("{method} {path} {version}\r\n");
  for (name, value) in &headers {
    if name.eq_ignore_ascii_case("proxy-connection") || name.eq_ignore_ascii_case("connection") {
      continue;
    }
    request.push_str(&format!("{name}: {value}\r\n"));
  }
  // v1：一次交换，强制短连接。
  request.push_str("Connection: close\r\n\r\n");

  let upstream = TcpStream::connect((host, port))?;
  let server_name = ServerName::try_from(host.to_string()).map_err(io::Error::other)?;
  let client_connection =
    ClientConnection::new(mitm.upstream_config(), server_name).map_err(io::Error::other)?;
  let mut origin = rustls::StreamOwned::new(client_connection, upstream);
  origin.write_all(request.as_bytes())?;
  bytes_in += request.len() as u64;

  // 请求体（Content-Length / chunked）原样转发。
  let length = header_value(&headers, "content-length").and_then(|value| value.parse::<u64>().ok());
  let chunked = header_value(&headers, "transfer-encoding")
    .map(|value| value.to_ascii_lowercase().contains("chunked"))
    .unwrap_or(false);
  if let Some(length) = length {
    let mut remaining = length;
    let mut buffer = [0u8; 16 * 1024];
    while remaining > 0 {
      let read = tls.read(&mut buffer)?;
      if read == 0 {
        break;
      }
      let take = read.min(remaining as usize);
      origin.write_all(&buffer[..take])?;
      bytes_in += take as u64;
      remaining -= take as u64;
    }
  } else if chunked {
    // 极简 chunked 转发：逐块复制直到终止块。
    loop {
      let line = read_line(&mut tls)?;
      origin.write_all(line.as_bytes())?;
      origin.write_all(b"\r\n")?;
      bytes_in += line.len() as u64 + 2;
      let size =
        usize::from_str_radix(line.split(';').next().unwrap_or("0").trim(), 16).unwrap_or(0);
      if size == 0 {
        // 终止块 + trailer 结束。
        let tail = read_line(&mut tls)?;
        origin.write_all(tail.as_bytes())?;
        origin.write_all(b"\r\n")?;
        break;
      }
      let mut remaining = size + 2; // 数据 + CRLF
      let mut buffer = [0u8; 16 * 1024];
      while remaining > 0 {
        let read = tls.read(&mut buffer)?;
        if read == 0 {
          break;
        }
        let take = read.min(remaining);
        origin.write_all(&buffer[..take])?;
        bytes_in += take as u64;
        remaining -= take;
      }
    }
  }

  // 响应：流式回传给客户端（SSE 这类"一直发"的也按到达节奏转发）。
  let mut bytes_out = 0u64;
  let mut buffer = [0u8; 16 * 1024];
  loop {
    match origin.read(&mut buffer) {
      Ok(0) | Err(_) => break,
      Ok(read) => {
        if let Some(limiter) = &limiter {
          limiter.wait(read);
        }
        tls.write_all(&buffer[..read])?;
        tls.flush()?;
        bytes_out += read as u64;
      }
    }
  }
  tls.conn.send_close_notify();
  let _ = tls.flush();
  Ok(MitmResult {
    bytes_in,
    bytes_out,
    url: Some(url),
    mocked: false,
  })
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
      .write_all(b"GET /echo HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n")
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
      .write_all(b"GET /mocked HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n")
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
}
