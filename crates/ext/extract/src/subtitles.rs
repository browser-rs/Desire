//! 字幕取文（v0.9.21 ⑫）：SRT / WebVTT / ASS(SSA) → 带时间戳的纯文本。
//!
//! 一条字幕一行 `[起 → 止] 文本`：模型要的是"谁在什么时候说了什么"，不是逐帧样式。
//! ASS 的花括号样式标签、WebVTT 的内联标签与 cue 设置都去掉（`<v 说话人>` 保留成
//! `说话人: `）；时间统一成 `HH:MM:SS.mmm`。字幕文件常是 GBK 系编码——UTF-8 读不了时
//! 按 GB18030 兜底（`decode_text`，与 CSV 同一条路）。
//!
//! 只读，不写任何文件。

use std::path::Path;

use desire_ext::ExtError;

/// 一条文档里最多取多少条字幕（再多也看不完，输出还会被 maxChars 截）。
const MAX_CUES: usize = 2_000;
/// 单条字幕文本的上限。
const MAX_CUE_CHARS: usize = 300;

/// 读一个字幕文件：返回（格式名、成文的稿子、条数）。
pub(crate) fn subtitles(path: &Path) -> Result<(&'static str, String, usize), ExtError> {
  let bytes = std::fs::read(path).map_err(|error| ExtError::Failed(format!("open: {error}")))?;
  let format = path
    .extension()
    .and_then(|ext| ext.to_str())
    .unwrap_or("")
    .to_ascii_lowercase();
  let raw = crate::decode_text(&bytes);
  let cues = match format.as_str() {
    "srt" => parse_srt(&raw),
    "vtt" => parse_vtt(&raw),
    "ass" | "ssa" => parse_ass(&raw),
    other => {
      return Err(ExtError::Usage(format!(
        "unsupported subtitle type '{other}'"
      )));
    }
  };
  let format_name: &'static str = match format.as_str() {
    "srt" => "srt",
    "vtt" => "vtt",
    _ => "ass",
  };
  // 同一条字幕被拆成多块（卡拉 OK / 滚动字幕）时合并成一行，免得满屏重复。
  let mut merged: Vec<Cue> = Vec::new();
  for (start, end, body) in cues.iter().take(MAX_CUES) {
    if let Some(last) = merged.last_mut()
      && last.2 == *body
    {
      last.1 = end.clone();
      continue;
    }
    merged.push((start.clone(), end.clone(), body.clone()));
  }
  let mut text = format!("# Subtitles ({format_name} · {} cues)\n\n", cues.len());
  for (start, end, body) in &merged {
    text.push_str(&format!("[{start} → {end}] {body}\n"));
  }
  if cues.len() > MAX_CUES {
    text.push_str(&format!("\n… {} more cue(s)\n", cues.len() - MAX_CUES));
  }
  Ok((format_name, text, cues.len()))
}

type Cue = (String, String, String);

fn push_cue(out: &mut Vec<Cue>, start: &str, end: &str, body: &str) {
  let body = clip(clean_inline(body), MAX_CUE_CHARS);
  if body.is_empty() {
    return;
  }
  out.push((start.to_string(), end.to_string(), body));
}

fn clip(text: String, limit: usize) -> String {
  if text.chars().count() <= limit {
    return text;
  }
  let mut clipped: String = text.chars().take(limit).collect();
  clipped.push('…');
  clipped
}

/// SRT：块之间空行；块 = 可选序号 + `起 --> 止`（可能带坐标）+ 一到多行文本。
fn parse_srt(raw: &str) -> Vec<Cue> {
  let mut cues = Vec::new();
  let mut lines = raw.lines().peekable();
  while let Some(line) = lines.next() {
    let Some((start, end)) = parse_arrow(line) else {
      continue;
    };
    let mut body: Vec<&str> = Vec::new();
    while let Some(next) = lines.peek() {
      if next.trim().is_empty() {
        break;
      }
      if parse_arrow(next).is_some() {
        break;
      }
      body.push(lines.next().unwrap_or(""));
    }
    push_cue(&mut cues, &start, &end, &body.join(" "));
  }
  cues
}

/// WebVTT：`WEBVTT` 头（可带元数据）之后是块；`NOTE` / `STYLE` / `REGION` 块跳过；
/// cue 可以带标识行；时间后面可能跟 `align:` / `line:` 这类设置，忽略。
fn parse_vtt(raw: &str) -> Vec<Cue> {
  let mut cues = Vec::new();
  let mut lines = raw.lines().peekable();
  // 头：第一行 WEBVTT，之后到第一个空行为止是元数据。
  if lines
    .peek()
    .is_some_and(|line| line.trim_start().starts_with("WEBVTT"))
  {
    lines.next();
    while let Some(line) = lines.peek() {
      if line.trim().is_empty() {
        lines.next();
        break;
      }
      lines.next();
    }
  }
  while let Some(line) = lines.next() {
    let trimmed = line.trim();
    if trimmed.is_empty() {
      continue;
    }
    let upper = trimmed.to_ascii_uppercase();
    if upper.starts_with("NOTE") || upper.starts_with("STYLE") || upper.starts_with("REGION") {
      while let Some(next) = lines.peek() {
        if next.trim().is_empty() {
          break;
        }
        lines.next();
      }
      continue;
    }
    // 标识行：不带时间的非空行，后面紧跟时间行。
    let mut candidate = trimmed;
    if parse_arrow(candidate).is_none() {
      let Some(next) = lines.next() else { break };
      candidate = next.trim();
    }
    let Some((start, end)) = parse_arrow(candidate) else {
      continue;
    };
    let mut body: Vec<&str> = Vec::new();
    while let Some(next) = lines.peek() {
      if next.trim().is_empty() {
        break;
      }
      body.push(lines.next().unwrap_or(""));
    }
    push_cue(&mut cues, &start, &end, &body.join(" "));
  }
  cues
}

/// ASS / SSA：`[Events]` 段里 `Format:` 给出列序（各家不同），`Dialogue:` 按列取。
/// 只取 Dialogue（Comment 是注释）；说话人（Name 列）非空时放前面。
fn parse_ass(raw: &str) -> Vec<Cue> {
  let mut cues = Vec::new();
  let mut in_events = false;
  let mut columns: Vec<String> = Vec::new();
  for line in raw.lines() {
    let trimmed = line.trim();
    if trimmed.starts_with('[') {
      in_events = trimmed.eq_ignore_ascii_case("[Events]");
      columns.clear();
      continue;
    }
    if !in_events {
      continue;
    }
    if let Some(rest) = trimmed.strip_prefix("Format:") {
      columns = rest
        .split(',')
        .map(|name| name.trim().to_ascii_lowercase())
        .collect();
      continue;
    }
    let Some(rest) = trimmed.strip_prefix("Dialogue:") else {
      continue;
    };
    if columns.is_empty() {
      continue;
    }
    // Text 是最后一列、可以带逗号：按列数限分。
    let fields: Vec<&str> = rest.splitn(columns.len(), ',').collect();
    if fields.len() != columns.len() {
      continue;
    }
    let field = |name: &str| -> &str {
      columns
        .iter()
        .position(|column| column == name)
        .and_then(|index| fields.get(index))
        .copied()
        .unwrap_or("")
        .trim()
    };
    let (Some(start), Some(end)) = (normalize_time(field("start")), normalize_time(field("end")))
    else {
      continue;
    };
    let speaker = field("name");
    let mut body = field("text")
      .replace("\\N", " ")
      .replace("\\n", " ")
      .replace("\\h", " ");
    body = strip_braces(&body);
    if !speaker.is_empty() {
      body = format!("{speaker}: {body}");
    }
    push_cue(&mut cues, &start, &end, &body);
  }
  cues
}

/// `起 --> 止 [设置]` → 两个归一化时间。
fn parse_arrow(line: &str) -> Option<(String, String)> {
  let (start, rest) = line.split_once("-->")?;
  let end = rest.split_whitespace().next()?;
  Some((normalize_time(start.trim())?, normalize_time(end.trim())?))
}

/// `0:00:01,000` / `00:01.000` / `0:00:01.00` → `HH:MM:SS.mmm`。
fn normalize_time(raw: &str) -> Option<String> {
  let cleaned = raw.trim().trim_end_matches(['}', ']']);
  let mut parts = cleaned.split(':').collect::<Vec<_>>();
  if parts.len() < 2 || parts.len() > 3 {
    return None;
  }
  let (hours, minutes, seconds) = if parts.len() == 3 {
    (
      parts[0].to_string(),
      parts[1].to_string(),
      parts[2].to_string(),
    )
  } else {
    ("0".to_string(), parts[0].to_string(), parts[1].to_string())
  };
  parts.clear();
  let (secs, millis) = seconds
    .split_once([',', '.'])
    .map(|(secs, frac)| (secs.to_string(), frac.to_string()))
    .unwrap_or((seconds.clone(), "0".to_string()));
  let hours: u32 = hours.parse().ok()?;
  let minutes: u32 = minutes.parse().ok()?;
  let secs: u32 = secs.parse().ok()?;
  if minutes > 59 || secs > 59 {
    return None;
  }
  let mut frac: String = millis.chars().take(3).collect();
  while frac.len() < 3 {
    frac.push('0');
  }
  Some(format!("{hours:02}:{minutes:02}:{secs:02}.{frac}"))
}

/// 去掉 SRT / VTT 文本里的内联标注；`<v 说话人>` 变成 `说话人: `，换行类标签变空格。
fn clean_inline(text: &str) -> String {
  let mut out = String::with_capacity(text.len());
  let mut rest = text;
  while let Some(open) = rest.find('<') {
    out.push_str(&rest[..open]);
    let tail = &rest[open + 1..];
    let Some(close) = tail.find('>') else {
      out.push('<');
      out.push_str(tail);
      rest = "";
      break;
    };
    let tag = tail[..close].trim();
    let lower = tag.to_ascii_lowercase();
    // `<v 张三>` / `<v.loud 张三>`：保留说话人（原文大小写）。
    if lower == "v" || lower.starts_with("v ") || lower.starts_with("v.") {
      if let Some((_, raw_name)) = tag.split_once(' ') {
        let raw_name = raw_name.trim();
        if !raw_name.is_empty() {
          out.push_str(&format!("{raw_name}: "));
        }
      }
    } else if lower == "br" || lower.starts_with("br ") || lower == "br/" {
      out.push(' ');
    }
    rest = &tail[close + 1..];
  }
  out.push_str(rest);
  decode_entities(out.trim())
}

fn decode_entities(text: &str) -> String {
  text
    .replace("&amp;", "&")
    .replace("&lt;", "<")
    .replace("&gt;", ">")
    .replace("&quot;", "\"")
    .replace("&#39;", "'")
    .replace("&nbsp;", " ")
}

/// ASS 的 `{\i1}` 这类覆盖标签。
fn strip_braces(text: &str) -> String {
  let mut out = String::with_capacity(text.len());
  let mut depth = 0usize;
  for character in text.chars() {
    match character {
      '{' => depth += 1,
      '}' if depth > 0 => depth -= 1,
      other if depth == 0 => out.push(other),
      _ => {}
    }
  }
  out.trim().to_string()
}

#[cfg(test)]
mod tests {
  use super::*;

  fn write(name: &str, body: &[u8]) -> std::path::PathBuf {
    let dir = std::env::temp_dir().join(format!(
      "desire-subtitles-{}-{}",
      std::process::id(),
      std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_nanos()
    ));
    std::fs::create_dir_all(&dir).unwrap();
    let path = dir.join(name);
    std::fs::write(&path, body).unwrap();
    path
  }

  #[test]
  fn srt_normalizes_times_and_joins_wrapped_lines() {
    let path = write(
      "sample.srt",
      b"1\r\n00:00:01,000 --> 00:00:03,500\r\n\xe7\xac\xac\xe4\xb8\x80\xe5\x8f\xa5\r\n\xe7\xbb\xad\xe5\x86\x99\r\n\r\n2\r\n00:00:04,000 --> 00:00:06,000 X1:0 X2:10\r\n\xe7\xac\xac\xe4\xba\x8c\xe5\x8f\xa5\r\n",
    );
    let (format, text, cues) = subtitles(&path).unwrap();
    let _ = std::fs::remove_dir_all(path.parent().unwrap());
    assert_eq!(format, "srt");
    assert_eq!(cues, 2);
    assert!(
      text.contains("[00:00:01.000 → 00:00:03.500] 第一句 续写"),
      "{text}"
    );
    assert!(
      text.contains("[00:00:04.000 → 00:00:06.000] 第二句"),
      "{text}"
    );
  }

  #[test]
  fn vtt_keeps_speakers_and_drops_cue_settings() {
    let path = write(
      "sample.vtt",
      b"WEBVTT\nKind: captions\n\nNOTE \xe8\xbf\x99\xe6\x98\xaf\xe6\xb3\xa8\xe9\x87\x8a\n\ncue-1\n00:01.500 --> 00:03.000 align:start line:90%\n<v \xe5\xbc\xa0\xe4\xb8\x89>Hello &amp; <i>world</i>\n\n-id-2\n00:00:03,250 --> 00:00:05,000\n<v.loud \xe6\x9d\x8e\xe5\x9b\x9b>\xe4\xbd\xa0\xe5\xa5\xbd</v>\n",
    );
    let (format, text, cues) = subtitles(&path).unwrap();
    let _ = std::fs::remove_dir_all(path.parent().unwrap());
    assert_eq!((format, cues), ("vtt", 2), "{text}");
    assert!(
      text.contains("[00:00:01.500 → 00:00:03.000] 张三: Hello & world"),
      "{text}"
    );
    assert!(
      text.contains("[00:00:03.250 → 00:00:05.000] 李四: 你好"),
      "{text}"
    );
    assert!(
      !text.contains("align:start") && !text.contains("这是注释"),
      "{text}"
    );
  }

  #[test]
  fn ass_follows_format_columns_and_strips_override_tags() {
    let body = "[Script Info]\nTitle: demo\n\n[V4+ Styles]\nFormat: Name, Fontname\nStyle: Default,Arial\n\n[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\nDialogue: 0,0:00:01.00,0:00:03.50,Default,Alice,0,0,0,,{\\i1}Hello, world\\Nsecond line\nComment: 0,0:00:03.50,0:00:04.00,Default,Alice,0,0,0,,should not appear\nDialogue: 0,0:00:04.00,0:00:05.00,Default,,0,0,0,,no speaker here\n";
    let path = write("sample.ass", body.as_bytes());
    let (format, text, cues) = subtitles(&path).unwrap();
    let _ = std::fs::remove_dir_all(path.parent().unwrap());
    assert_eq!((format, cues), ("ass", 2), "{text}");
    assert!(
      text.contains("[00:00:01.000 → 00:00:03.500] Alice: Hello, world second line"),
      "{text}"
    );
    assert!(
      text.contains("[00:00:04.000 → 00:00:05.000] no speaker here"),
      "{text}"
    );
    assert!(
      !text.contains("should not appear") && !text.contains("{\\i1}"),
      "{text}"
    );
  }

  #[test]
  fn gbk_encoded_srt_is_decoded() {
    // 「你好」的 GB18030 编码。
    let mut body = b"1\n00:00:01,000 --> 00:00:02,000\n".to_vec();
    body.extend_from_slice(&[0xc4, 0xe3, 0xba, 0xc3]);
    body.push(b'\n');
    let path = write("gbk.srt", &body);
    let (_, text, cues) = subtitles(&path).unwrap();
    let _ = std::fs::remove_dir_all(path.parent().unwrap());
    assert_eq!(cues, 1);
    assert!(text.contains("你好"), "{text}");
  }

  #[test]
  fn repeated_identical_cues_collapse() {
    let path = write(
      "repeat.vtt",
      b"WEBVTT\n\n00:00:01.000 --> 00:00:01.500\n\xe5\x97\xaf\n\n00:00:01.500 --> 00:00:02.000\n\xe5\x97\xaf\n\n00:00:02.000 --> 00:00:03.000\n\xe5\xa5\xbd\n",
    );
    let (_, text, _) = subtitles(&path).unwrap();
    let _ = std::fs::remove_dir_all(path.parent().unwrap());
    assert!(text.contains("[00:00:01.000 → 00:00:02.000] 嗯"), "{text}");
    assert_eq!(text.matches("嗯").count(), 1, "{text}");
  }
}
