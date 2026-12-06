//! `fetch`：静态取页 + 正文抽取（Mozilla Readability 算法的 Rust 移植）。
//!
//! 智能体的 `readURL` 现在起一个离屏 WKWebView：轮询加载、最多 20 秒、再固定等
//! 500ms，取整页 `innerText`（导航、页脚、广告全在里面）。这里直接用 HTTP 取页 +
//! 正文抽取：静态文章页通常几十毫秒，模型拿到的也只有正文。
//!
//! 不执行页面脚本：需要 JS 渲染或登录态的页面由 Swift 侧回退到 webview。

use std::time::Duration;

use desire_ext::{Context, Effect, ExtError, Extension, Spec};
use serde_json::{Value, json};

pub struct Fetch;

impl Extension for Fetch {
  fn spec(&self) -> Spec {
    Spec {
      name: "fetch",
      summary: "Fetch an http(s) page and extract its main article content (title, byline, text, links).",
      params: json!({
        "type": "object",
        "properties": {
          "url": {"type": "string"},
          "maxChars": {"type": "integer", "description": "Text cap (default 20000, max 200000)"},
          "maxBytes": {"type": "integer", "description": "Body cap in bytes (default 8 MiB, max 32 MiB)"},
          "timeoutMs": {"type": "integer", "description": "Total budget (default 15000, max 60000)"},
          "userAgent": {"type": "string"},
          "proxy": {
            "type": "object",
            "properties": {
              "kind": {"type": "string", "description": "http (CONNECT) or socks5"},
              "host": {"type": "string"},
              "port": {"type": "integer"}
            }
          }
        },
        "required": ["url"]
      }),
      effect: Effect::Readonly,
      mode: desire_ext::Mode::OneShot,
    }
  }

  fn call(&self, ctx: &Context, args: Value) -> Result<Value, ExtError> {
    let raw = args
      .get("url")
      .and_then(Value::as_str)
      .map(str::trim)
      .filter(|url| !url.is_empty())
      .ok_or_else(|| ExtError::Usage("missing url".into()))?;
    let url =
      reqwest::Url::parse(raw).map_err(|error| ExtError::Usage(format!("invalid url: {error}")))?;
    if !matches!(url.scheme(), "http" | "https") {
      return Err(ExtError::Usage(format!(
        "unsupported scheme '{}' (only http and https)",
        url.scheme()
      )));
    }
    let max_chars = args
      .get("maxChars")
      .and_then(Value::as_u64)
      .unwrap_or(20_000)
      .clamp(1_000, 200_000) as usize;
    let max_bytes = args
      .get("maxBytes")
      .and_then(Value::as_u64)
      .unwrap_or(8 * 1024 * 1024)
      .clamp(64 * 1024, 32 * 1024 * 1024) as usize;
    let timeout = ctx.budget(
      args.get("timeoutMs").and_then(Value::as_u64),
      15_000,
      60_000,
    );
    let user_agent = args
      .get("userAgent")
      .and_then(Value::as_str)
      .map(str::to_string);
    let proxy = args.get("proxy").filter(|value| value.is_object()).cloned();

    let runtime = tokio::runtime::Builder::new_current_thread()
      .enable_all()
      .build()
      .map_err(|error| ExtError::Failed(format!("runtime: {error}")))?;
    runtime.block_on(fetch_page(
      url, max_chars, max_bytes, timeout, user_agent, proxy,
    ))
  }
}

async fn fetch_page(
  url: reqwest::Url,
  max_chars: usize,
  max_bytes: usize,
  timeout: Duration,
  user_agent: Option<String>,
  proxy: Option<Value>,
) -> Result<Value, ExtError> {
  let mut builder = reqwest::Client::builder()
    .timeout(timeout)
    .connect_timeout(Duration::from_secs(10))
    .redirect(reqwest::redirect::Policy::limited(10));
  if let Some(agent) = user_agent {
    builder = builder.user_agent(agent);
  }
  if let Some(proxy) = proxy {
    builder = builder.proxy(proxy_from_json(&proxy)?);
  }
  let client = builder
    .build()
    .map_err(|error| ExtError::Failed(format!("client: {error}")))?;

  let response = client
    .get(url)
    .send()
    .await
    .map_err(|error| request_error(&error))?;
  let status = response.status();
  let final_url = response.url().clone();
  let content_type = response
    .headers()
    .get(reqwest::header::CONTENT_TYPE)
    .and_then(|value| value.to_str().ok())
    .unwrap_or("")
    .to_string();
  if !status.is_success() {
    return Err(ExtError::Failed(format!(
      "HTTP {} from {final_url}",
      status.as_u16()
    )));
  }

  // 流式读，超过上限就停：不把大文件读进内存。
  let mut body: Vec<u8> = Vec::new();
  let mut body_truncated = false;
  {
    use futures_util::StreamExt;
    let mut stream = response.bytes_stream();
    while let Some(chunk) = stream.next().await {
      let chunk = chunk.map_err(|error| request_error(&error))?;
      let room = max_bytes.saturating_sub(body.len());
      if chunk.len() > room {
        body.extend_from_slice(&chunk[..room]);
        body_truncated = true;
        break;
      }
      body.extend_from_slice(&chunk);
    }
  }

  let mime = content_type
    .split(';')
    .next()
    .unwrap_or("")
    .trim()
    .to_ascii_lowercase();
  if mime == "text/plain" {
    let text = decode_text(&body, &content_type);
    let (text, truncated) = truncate_chars(&text, max_chars);
    return Ok(json!({
      "url": final_url.as_str(),
      "status": status.as_u16(),
      "contentType": content_type,
      "title": "",
      "text": text,
      "readable": true,
      "truncated": truncated || body_truncated,
      "links": [],
    }));
  }
  if !(mime == "text/html" || mime == "application/xhtml+xml" || mime.is_empty()) {
    return Err(ExtError::Failed(format!(
      "unsupported content type '{content_type}' — open it in the browser instead"
    )));
  }

  let html = decode_text(&body, &content_type);
  let config = dom_smoothie::Config {
    text_mode: dom_smoothie::TextMode::Markdown,
    ..Default::default()
  };
  let mut readability =
    dom_smoothie::Readability::new(html.as_str(), Some(final_url.as_str()), Some(config))
      .map_err(|error| ExtError::Failed(format!("readability: {error}")))?;
  let article = readability
    .parse()
    .map_err(|error| ExtError::Failed(format!("readability: {error}")))?;
  let text = article.text_content.to_string();
  let (text, truncated) = truncate_chars(&text, max_chars);
  let links = extract_links(article.content.as_ref(), final_url.as_str());
  Ok(json!({
    "url": final_url.as_str(),
    "status": status.as_u16(),
    "contentType": content_type,
    "title": article.title,
    "byline": article.byline,
    "excerpt": article.excerpt,
    "siteName": article.site_name,
    "lang": article.lang,
    "publishedTime": article.published_time,
    "text": text,
    "readable": text.chars().count() >= 200,
    "truncated": truncated || body_truncated,
    "links": links,
  }))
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
  // socks5h = 远端解析 DNS，与浏览器的 SOCKS5 行为一致。
  let scheme = if kind == "socks5" { "socks5h" } else { "http" };
  reqwest::Proxy::all(format!("{scheme}://{host}:{port}"))
    .map_err(|error| ExtError::Usage(format!("bad proxy: {error}")))
}

fn request_error(error: &reqwest::Error) -> ExtError {
  if error.is_timeout() {
    ExtError::Timeout
  } else if error.is_connect() {
    ExtError::Failed(format!("connection failed: {error}"))
  } else {
    ExtError::Failed(format!("request failed: {error}"))
  }
}

/// 先看 Content-Type 的 charset，再看 BOM / UTF-8 是否合法，最后按 GB18030 兜底。
fn decode_text(bytes: &[u8], content_type: &str) -> String {
  if let Some(charset) = content_type
    .split(';')
    .skip(1)
    .find_map(|part| part.trim().strip_prefix("charset="))
  {
    let label = charset.trim().trim_matches('"');
    if let Some(encoding) = encoding_rs::Encoding::for_label(label.as_bytes()) {
      let (text, _, _) = encoding.decode(bytes);
      return text.into_owned();
    }
  }
  match std::str::from_utf8(bytes) {
    Ok(text) => text.to_string(),
    Err(_) => {
      let (text, _, _) = encoding_rs::GB18030.decode(bytes);
      text.into_owned()
    }
  }
}

fn truncate_chars(text: &str, max_chars: usize) -> (String, bool) {
  if text.chars().count() <= max_chars {
    return (text.to_string(), false);
  }
  (text.chars().take(max_chars).collect(), true)
}

/// 从正文 HTML 里取链接（前 60 条，绝对化、去掉纯锚点）。
fn extract_links(html: &str, base_url: &str) -> Vec<Value> {
  let Ok(selector) = scraper::Selector::parse("a[href]") else {
    return Vec::new();
  };
  let document = scraper::Html::parse_fragment(html);
  let base = reqwest::Url::parse(base_url).ok();
  let mut links: Vec<Value> = Vec::new();
  for element in document.select(&selector) {
    if links.len() >= 60 {
      break;
    }
    let Some(href) = element.value().attr("href") else {
      continue;
    };
    // 纯锚点不是"读这篇的延伸链接"。
    if href.trim().is_empty() || href.trim_start().starts_with('#') {
      continue;
    }
    let absolute = match base.as_ref().and_then(|base| base.join(href).ok()) {
      Some(url) => url,
      None => continue,
    };
    if !matches!(absolute.scheme(), "http" | "https") {
      continue;
    }
    let text: String = element.text().collect::<String>();
    let text = text.split_whitespace().collect::<Vec<_>>().join(" ");
    if text.is_empty() {
      continue;
    }
    links.push(json!({
      "text": text.chars().take(80).collect::<String>(),
      "href": absolute.as_str(),
    }));
  }
  links
}

#[cfg(test)]
mod tests {
  use super::*;

  const ARTICLE: &str = r#"<!doctype html><html lang="zh-CN"><head>
    <title>测试文章标题</title></head><body>
    <nav><a href="/">首页</a><a href="/hot">热门</a></nav>
    <article>
      <h1>正文标题</h1>
      <p>这是第一段正文，讲的是一个足够长的故事，让正文抽取算法能判断这里才是主要内容。</p>
      <p>这是第二段正文，继续补充细节，包含一个<a href="/ref?a=1">参考链接</a>和更多文字。</p>
      <p>这是第三段正文，长度也够，正文段落越多，候选容器的得分越集中。</p>
    </article>
    <footer>版权所有 · 页脚导航 · 联系我们</footer>
    </body></html>"#;

  #[test]
  fn readability_keeps_the_article_and_drops_chrome() {
    let config = dom_smoothie::Config {
      text_mode: dom_smoothie::TextMode::Markdown,
      ..Default::default()
    };
    let mut readability =
      dom_smoothie::Readability::new(ARTICLE, Some("https://example.com/post"), Some(config))
        .expect("readability");
    let article = readability.parse().expect("article");
    assert_eq!(article.title, "测试文章标题");
    assert!(article.text_content.contains("第一段正文"));
    assert!(!article.text_content.contains("版权所有"));
    assert!(!article.text_content.contains("热门"));
  }

  #[test]
  fn links_are_absolute_and_skip_anchors() {
    let links = extract_links(
      r##"<p><a href="/ref?a=1"> 参考 链接 </a><a href="#top">锚点</a><a href="mailto:x@y">邮件</a></p>"##,
      "https://example.com/post",
    );
    assert_eq!(links.len(), 1);
    assert_eq!(links[0]["href"], "https://example.com/ref?a=1");
    assert_eq!(links[0]["text"], "参考 链接");
  }

  #[test]
  fn decoding_prefers_charset_then_utf8_then_gb18030() {
    assert_eq!(decode_text("中文".as_bytes(), "text/html"), "中文");
    let gb = encoding_rs::GB18030.encode("中文日志").0.into_owned();
    assert_eq!(decode_text(&gb, "text/html"), "中文日志");
    assert_eq!(decode_text(&gb, "text/html; charset=gb18030"), "中文日志");
    assert_eq!(
      decode_text(b"plain ascii", "text/plain; charset=utf-8"),
      "plain ascii"
    );
  }

  #[test]
  fn truncation_counts_characters_not_bytes() {
    let (text, truncated) = truncate_chars("中文中文中文", 4);
    assert_eq!(text, "中文中文");
    assert!(truncated);
    let (text, truncated) = truncate_chars("短", 10);
    assert_eq!(text, "短");
    assert!(!truncated);
  }

  #[test]
  fn proxy_json_is_validated() {
    let error = proxy_from_json(&json!({"kind": "http", "host": "", "port": 8080}));
    assert!(error.is_err());
    let error = proxy_from_json(&json!({"kind": "http", "host": "127.0.0.1"}));
    assert!(error.is_err());
    assert!(proxy_from_json(&json!({"kind": "socks5", "host": "127.0.0.1", "port": 1080})).is_ok());
    assert!(proxy_from_json(&json!({"host": "127.0.0.1", "port": 8080})).is_ok());
  }
}
