//! 容错 HTML → Markdown（v0.9.18 ⑫）。
//!
//! 只做取文：标题/段落/列表/链接/表格/代码块；跳过 script/style/nav/header/
//! footer/aside/noscript/svg/template 的**内容**。属性解析不追求完整 HTML5，
//! 只取 href；非法标签原样当文本，不 panic。

pub fn to_markdown(html: &str) -> String {
  let mut out: Vec<String> = Vec::new();
  let mut paragraph = String::new();
  let mut title = String::new();
  let mut in_title = false;
  let mut skip_depth = 0usize;
  let mut link: Option<(String, String)> = None;
  let mut heading_level: Option<u8> = None;
  let mut list_item = false;
  let mut in_pre = false;
  let mut pre_text = String::new();
  let mut in_table = false;
  let mut rows: Vec<Vec<String>> = Vec::new();
  let mut row: Vec<String> = Vec::new();
  let mut cell = String::new();
  let mut in_cell = false;

  let mut push_text = |target: &mut String, text: &str, preserve: bool| {
    if preserve {
      target.push_str(text);
      return;
    }
    let decoded = decode_entities(text);
    for ch in decoded.chars() {
      if ch.is_whitespace() {
        if !target.ends_with(' ') && !target.is_empty() {
          target.push(' ');
        }
      } else {
        target.push(ch);
      }
    }
  };

  let flush_paragraph = |out: &mut Vec<String>, paragraph: &mut String, bullet: bool| {
    let text = paragraph.trim();
    if text.is_empty() {
      paragraph.clear();
      return;
    }
    let line = if bullet {
      format!("- {}", text.replace('\n', " "))
    } else {
      text.to_string()
    };
    out.push(line);
    paragraph.clear();
  };

  let mut index = 0usize;
  let bytes = html.as_bytes();
  while index < bytes.len() {
    // 文本段
    if bytes[index] != b'<' {
      let start = index;
      while index < bytes.len() && bytes[index] != b'<' {
        index += 1;
      }
      let text = &html[start..index];
      if in_title {
        push_text(&mut title, text, false);
      } else if skip_depth == 0 {
        if in_pre {
          pre_text.push_str(text);
        } else if in_cell {
          push_text(&mut cell, text, false);
        } else if let Some((_, link_text)) = link.as_mut() {
          push_text(link_text, text, false);
        } else {
          push_text(&mut paragraph, text, false);
        }
      }
      continue;
    }
    // 标签
    let Some(end) = html[index..].find('>') else {
      break;
    };
    let raw_tag = &html[index + 1..index + end];
    index += end + 1;
    let trimmed = raw_tag.trim();
    if trimmed.is_empty() || trimmed.starts_with('!') || trimmed.starts_with('?') {
      continue;
    }
    let closing = trimmed.starts_with('/');
    let body = trimmed.trim_start_matches('/').trim_end_matches('/').trim();
    let name_end = body
      .find(|c: char| c.is_whitespace() || c == '/')
      .unwrap_or(body.len());
    let name = body[..name_end].to_ascii_lowercase();
    let attrs = &body[name_end..];

    if skip_depth > 0 {
      if closing {
        skip_depth = skip_depth.saturating_sub(1);
      } else if !trimmed.ends_with('/') {
        skip_depth += 1;
      }
      continue;
    }

    match (closing, name.as_str()) {
      (false, "title") => in_title = true,
      (true, "title") => in_title = false,
      (
        false,
        "script" | "style" | "nav" | "header" | "footer" | "aside" | "noscript" | "svg"
        | "template",
      ) => skip_depth += 1,
      (false, "h1" | "h2" | "h3" | "h4" | "h5" | "h6") => {
        flush_paragraph(&mut out, &mut paragraph, false);
        heading_level = Some((name.as_bytes()[1] - b'0').max(1));
      }
      (true, "h1" | "h2" | "h3" | "h4" | "h5" | "h6") => {
        let level = heading_level.unwrap_or(1) as usize;
        let text = paragraph.trim();
        if !text.is_empty() {
          out.push(format!("{} {}", "#".repeat(level), text.replace('\n', " ")));
        }
        paragraph.clear();
        heading_level = None;
      }
      (false, "p" | "div" | "section" | "article" | "main") => {
        flush_paragraph(&mut out, &mut paragraph, false);
      }
      (true, "p" | "div" | "section" | "article" | "main") => {
        flush_paragraph(&mut out, &mut paragraph, false);
      }
      (false, "br") => paragraph.push('\n'),
      (false, "li") => {
        flush_paragraph(&mut out, &mut paragraph, false);
        list_item = true;
      }
      (true, "li") => {
        flush_paragraph(&mut out, &mut paragraph, list_item);
        list_item = false;
      }
      (false, "a") => {
        let href = attribute(attrs, "href").unwrap_or_default();
        link = Some((href, String::new()));
      }
      (true, "a") => {
        if let Some((href, text)) = link.take() {
          let label = text.trim();
          if !label.is_empty() {
            if href.is_empty() || href.starts_with('#') {
              paragraph.push_str(label);
            } else {
              paragraph.push_str(&format!("[{label}]({})", href.trim()));
            }
          }
        }
      }
      (false, "pre") => {
        flush_paragraph(&mut out, &mut paragraph, false);
        in_pre = true;
        pre_text.clear();
      }
      (true, "pre") => {
        in_pre = false;
        let text = pre_text.trim_end().to_string();
        if !text.is_empty() {
          out.push(format!("```\n{text}\n```"));
        }
        pre_text.clear();
      }
      (false, "table") => {
        flush_paragraph(&mut out, &mut paragraph, false);
        in_table = true;
        rows.clear();
      }
      (true, "table") => {
        in_table = false;
        if !rows.is_empty() {
          out.push(md_table(&rows));
        }
        rows.clear();
      }
      (false, "tr") => row.clear(),
      (true, "tr") => {
        if !row.is_empty() {
          rows.push(row.clone());
        }
        row.clear();
      }
      (false, "td" | "th") => {
        cell.clear();
        in_cell = true;
      }
      (true, "td" | "th") => {
        row.push(cell.trim().to_string());
        cell.clear();
        in_cell = false;
      }
      _ => {}
    }
  }
  flush_paragraph(&mut out, &mut paragraph, false);
  if !pre_text.trim().is_empty() {
    out.push(format!("```\n{}\n```", pre_text.trim_end()));
  }
  let mut markdown = String::new();
  let title = title.trim();
  if !title.is_empty() {
    markdown.push_str(&format!("# {title}\n\n"));
  }
  markdown.push_str(&out.join("\n\n"));
  if !markdown.ends_with('\n') {
    markdown.push('\n');
  }
  markdown
}

fn attribute(attrs: &str, name: &str) -> Option<String> {
  let lower = attrs.to_ascii_lowercase();
  let pattern = format!("{name}=");
  let mut search = 0usize;
  while let Some(offset) = lower[search..].find(&pattern) {
    let start = search + offset;
    // 属性名边界：前一个字符必须是空白（避免 data-href 命中 href）
    let before_ok = start == 0
      || lower[..start]
        .chars()
        .next_back()
        .is_some_and(|c| c.is_whitespace());
    if !before_ok {
      search = start + pattern.len();
      continue;
    }
    let value_start = start + pattern.len();
    let rest = &attrs[value_start..];
    let value = if let Some(stripped) = rest.strip_prefix('"') {
      stripped.split('"').next().unwrap_or("")
    } else if let Some(stripped) = rest.strip_prefix('\'') {
      stripped.split('\'').next().unwrap_or("")
    } else {
      rest.split_whitespace().next().unwrap_or("")
    };
    return Some(decode_entities(value));
  }
  None
}

fn decode_entities(text: &str) -> String {
  let mut out = String::with_capacity(text.len());
  let mut rest = text;
  while let Some(start) = rest.find('&') {
    out.push_str(&rest[..start]);
    let after = &rest[start..];
    let Some(end) = after.find(';').filter(|end| *end <= 12) else {
      out.push('&');
      rest = &after[1..];
      continue;
    };
    let entity = &after[1..end];
    let replacement = match entity {
      "amp" => Some('&'),
      "lt" => Some('<'),
      "gt" => Some('>'),
      "quot" => Some('"'),
      "apos" | "#39" => Some('\''),
      "nbsp" => Some(' '),
      _ => entity
        .strip_prefix("#x")
        .or_else(|| entity.strip_prefix("#X"))
        .and_then(|hex| u32::from_str_radix(hex, 16).ok())
        .or_else(|| {
          entity
            .strip_prefix('#')
            .and_then(|dec| dec.parse::<u32>().ok())
        })
        .and_then(char::from_u32),
    };
    if let Some(ch) = replacement {
      out.push(ch);
    } else {
      out.push_str(&after[..=end]);
    }
    rest = &after[end + 1..];
  }
  out.push_str(rest);
  out
}

fn md_cell(value: &str) -> String {
  value
    .split_whitespace()
    .collect::<Vec<_>>()
    .join(" ")
    .replace('|', "\\|")
}

fn md_table(rows: &[Vec<String>]) -> String {
  let width = rows.iter().map(Vec::len).max().unwrap_or(0);
  let mut out = String::new();
  for (index, row) in rows.iter().enumerate() {
    let mut cells = row.clone();
    cells.resize(width, String::new());
    out.push_str(&format!(
      "| {} |\n",
      cells
        .iter()
        .map(|cell| md_cell(cell))
        .collect::<Vec<_>>()
        .join(" | ")
    ));
    if index == 0 {
      out.push_str(&format!("| {} |\n", vec!["---"; width].join(" | ")));
    }
  }
  out
}

#[cfg(test)]
mod tests {
  use super::*;

  #[test]
  fn headings_paragraphs_and_links() {
    let html = r#"<html><head><title>Doc</title><style>.x{color:red}</style></head>
      <body><nav>skip me</nav><h1>Title</h1><p>Hello <b>world</b> &amp; <a href="https://e.dev/x?q=1">link</a>.</p>
      <ul><li>one</li><li>two</li></ul><script>alert(1)</script></body></html>"#;
    let md = to_markdown(html);
    assert!(md.starts_with("# Doc\n"), "{md}");
    assert!(md.contains("# Title"), "{md}");
    assert!(
      md.contains("Hello world & [link](https://e.dev/x?q=1)."),
      "{md}"
    );
    assert!(md.contains("- one"), "{md}");
    assert!(!md.contains("skip me"), "{md}");
    assert!(!md.contains("alert"), "{md}");
    assert!(!md.contains("color:red"), "{md}");
  }

  #[test]
  fn tables_and_code() {
    let html = r#"<table><tr><th>Name</th><th>Value</th></tr>
      <tr><td>A | B</td><td>1</td></tr></table><pre>let a = 1;
let b = 2;</pre>"#;
    let md = to_markdown(html);
    assert!(md.contains("| Name | Value |"), "{md}");
    assert!(md.contains("| A \\| B | 1 |"), "{md}");
    assert!(md.contains("```\nlet a = 1;\nlet b = 2;\n```"), "{md}");
  }

  #[test]
  fn unclosed_tags_do_not_panic() {
    let md = to_markdown("<p>hello <b>there");
    assert!(md.contains("hello there"), "{md}");
  }
}
