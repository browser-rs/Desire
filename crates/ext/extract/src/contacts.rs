//! 日历与联系人取文（v0.9.21 ⑫）：iCalendar（`.ics`）→ 事件、vCard（`.vcf`）→ 联系人字段。
//!
//! 两者都是"一行一个属性、长行折行"的纯文本格式（RFC 5545 / 6350）：先展开折行，
//! 再按 `名;参数:值` 拆。只取人看得懂的字段（标题 / 时间 / 地点 / 参与人 / 描述；
//! 姓名 / 组织 / 电话 / 邮箱 / 地址…），不搬 RRULE 之外的二进制扩展。
//! vCard 2.1 常见 quoted-printable + CHARSET，按参数指定的编码解（encoding_rs 认标签）。
//!
//! 只读，不写任何文件；不引新依赖。

use std::path::Path;

use desire_ext::ExtError;

/// 最多取多少条（事件 / 联系人）。
const MAX_ENTRIES: usize = 500;
/// 描述 / 备注这类长字段的上限。
const MAX_LONG_TEXT: usize = 2_000;
/// 参与人 / 电话这类列表字段的上限。
const MAX_LIST_ITEMS: usize = 10;

/// 读一个 `.ics`：返回（成文的稿子、事件数）。
pub(crate) fn calendar(path: &Path) -> Result<(String, usize), ExtError> {
  let bytes = std::fs::read(path).map_err(|error| ExtError::Failed(format!("open: {error}")))?;
  let raw = crate::decode_text(&bytes);
  let objects = objects(&raw);
  let events: Vec<&[Property]> = objects
    .iter()
    .filter(|(kind, _)| kind == "VEVENT")
    .map(|(_, properties)| properties.as_slice())
    .collect();
  let mut text = format!("# Calendar ({} event(s))\n", events.len());
  for properties in events.iter().take(MAX_ENTRIES) {
    let field =
      |name: &str| -> Option<&Property> { properties.iter().find(|(key, _, _)| key == name) };
    let title = field("SUMMARY")
      .map(|(_, _, value)| escaped(value))
      .filter(|value| !value.is_empty())
      .unwrap_or_else(|| "(untitled)".to_string());
    let start = field("DTSTART").map(|(_, params, value)| datetime(value, params));
    let end = field("DTEND").map(|(_, params, value)| datetime(value, params));
    let duration = field("DURATION").map(|(_, _, value)| value.clone());
    let when = match (&start, &end, &duration) {
      (Some(start), Some(end), _) => format!("{start} → {end}"),
      (Some(start), None, Some(duration)) => format!("{start} (+{duration})"),
      (Some(start), None, None) => start.clone(),
      _ => "(no time)".to_string(),
    };
    text.push_str(&format!("\n## {when} · {title}\n"));
    for (label, name) in [
      ("Location", "LOCATION"),
      ("Organizer", "ORGANIZER"),
      ("Status", "STATUS"),
      ("Repeats", "RRULE"),
      ("Categories", "CATEGORIES"),
    ] {
      if let Some((_, _, value)) = field(name) {
        let value = escaped(value);
        if !value.is_empty() {
          text.push_str(&format!("- {label}: {}\n", strip_mailto(&value)));
        }
      }
    }
    let attendees: Vec<String> = properties
      .iter()
      .filter(|(key, _, _)| key == "ATTENDEE")
      .take(MAX_LIST_ITEMS)
      .map(|(_, _, value)| strip_mailto(&escaped(value)))
      .filter(|value| !value.is_empty())
      .collect();
    if !attendees.is_empty() {
      text.push_str(&format!("- Attendees: {}\n", attendees.join(", ")));
    }
    if let Some((_, _, value)) = field("DESCRIPTION") {
      let value = collapsed(&escaped(value), MAX_LONG_TEXT);
      if !value.is_empty() {
        text.push_str(&format!("- Description: {value}\n"));
      }
    }
  }
  if events.len() > MAX_ENTRIES {
    text.push_str(&format!(
      "\n… {} more event(s)\n",
      events.len() - MAX_ENTRIES
    ));
  }
  Ok((text, events.len()))
}

/// 读一个 `.vcf`：返回（成文的稿子、联系人数）。
pub(crate) fn contacts(path: &Path) -> Result<(String, usize), ExtError> {
  let bytes = std::fs::read(path).map_err(|error| ExtError::Failed(format!("open: {error}")))?;
  let raw = crate::decode_text(&bytes);
  let cards = objects(&raw);
  let mut text = format!("# Contacts ({} card(s))\n", cards.len());
  for (_, properties) in cards.iter().take(MAX_ENTRIES) {
    let values = |name: &str| -> Vec<&Property> {
      properties
        .iter()
        .filter(|(key, _, _)| key == name)
        .collect()
    };
    let name = values("FN")
      .first()
      .map(|(_, params, value)| card_value(value, params))
      .filter(|value| !value.is_empty())
      .unwrap_or_else(|| {
        values("N")
          .first()
          .map(|(_, params, value)| format_structured_name(&card_value(value, params)))
          .unwrap_or_else(|| "(no name)".to_string())
      });
    text.push_str(&format!("\n## {name}\n"));
    for (label, name) in [
      ("Organization", "ORG"),
      ("Title", "TITLE"),
      ("Nickname", "NICKNAME"),
      ("Birthday", "BDAY"),
    ] {
      if let Some((_, params, value)) = values(name).first() {
        let value = card_value(value, params);
        if !value.is_empty() {
          text.push_str(&format!("- {label}: {}\n", structured(&value)));
        }
      }
    }
    for (label, name) in [
      ("Phone", "TEL"),
      ("Email", "EMAIL"),
      ("Address", "ADR"),
      ("URL", "URL"),
    ] {
      let entries: Vec<String> = values(name)
        .into_iter()
        .take(MAX_LIST_ITEMS)
        .map(|(_, params, value)| {
          let value = card_value(value, params);
          let value = if name == "ADR" {
            structured(&value)
          } else {
            value
          };
          let kind = params
            .iter()
            .find(|(key, _)| key == "TYPE")
            .map(|(_, value)| value.to_ascii_lowercase())
            .filter(|value| !value.is_empty());
          match kind {
            Some(kind) if !value.is_empty() => format!("{value} ({kind})"),
            _ => value,
          }
        })
        .filter(|value| !value.is_empty())
        .collect();
      if !entries.is_empty() {
        text.push_str(&format!("- {label}: {}\n", entries.join(", ")));
      }
    }
    if let Some((_, params, value)) = values("NOTE").first() {
      let value = collapsed(&card_value(value, params), MAX_LONG_TEXT);
      if !value.is_empty() {
        text.push_str(&format!("- Note: {value}\n"));
      }
    }
  }
  if cards.len() > MAX_ENTRIES {
    text.push_str(&format!("\n… {} more card(s)\n", cards.len() - MAX_ENTRIES));
  }
  Ok((text, cards.len()))
}

type Property = (String, Vec<(String, String)>, String);
type Object = (String, Vec<Property>);

/// 展开折行，按 BEGIN/END 切对象，属性行拆成（名、参数、值）。
fn objects(raw: &str) -> Vec<Object> {
  let mut out: Vec<Object> = Vec::new();
  let mut current: Option<Object> = None;
  for line in unfold(raw) {
    let Some((name, params, value)) = parse_line(&line) else {
      continue;
    };
    if name == "BEGIN" {
      current = Some((value.to_ascii_uppercase(), Vec::new()));
      continue;
    }
    if name == "END" {
      if let Some(object) = current.take() {
        out.push(object);
      }
      continue;
    }
    if let Some((_, properties)) = current.as_mut() {
      properties.push((name, params, value));
    }
  }
  out
}

/// RFC 的折行：以空格 / 制表符开头的行接上一行；vCard 2.1 的 QP 软换行（行尾 `=`）也接上。
fn unfold(raw: &str) -> Vec<String> {
  let mut lines: Vec<String> = Vec::new();
  for physical in raw.split('\n') {
    let line = physical.strip_suffix('\r').unwrap_or(physical);
    if let Some(last) = lines.last_mut()
      && let Some(stripped) = line.strip_prefix([' ', '\t'])
    {
      let soft = last.ends_with('=');
      if soft {
        last.pop();
      }
      last.push_str(stripped);
      continue;
    }
    lines.push(line.to_string());
  }
  // QP 软换行（行尾 `=`）而下一行不以空白开头：并上去——但下一行得像属性值而不是新属性。
  let mut merged: Vec<String> = Vec::new();
  for line in lines {
    if let Some(last) = merged.last_mut()
      && last.ends_with('=')
      && !line.is_empty()
      && !looks_like_property(&line)
    {
      last.pop();
      last.push_str(&line);
      continue;
    }
    merged.push(line);
  }
  merged
}

/// `NAME:` / `NAME;PARAM=…:` 这种属性行（QP 软换行的续行不会是这种形状）。
fn looks_like_property(line: &str) -> bool {
  let head = line.split(':').next().unwrap_or("");
  !head.is_empty()
    && head.chars().all(|character| {
      character.is_ascii_alphanumeric() || matches!(character, '-' | ';' | '.' | '=')
    })
}

/// `名;参数=值;参数:值` →（名、参数、值）。冒号可能出现在引号参数里，先找引号外的第一个。
fn parse_line(line: &str) -> Option<Property> {
  if line.trim().is_empty() {
    return None;
  }
  let mut in_quotes = false;
  let mut colon = None;
  for (index, character) in line.char_indices() {
    match character {
      '"' => in_quotes = !in_quotes,
      ':' if !in_quotes => {
        colon = Some(index);
        break;
      }
      _ => {}
    }
  }
  let colon = colon?;
  let head = &line[..colon];
  let value = line[colon + 1..].to_string();
  let mut parts = head.split(';');
  let mut name = parts.next()?.trim().to_string();
  // vCard 的分组前缀（`item1.EMAIL`）：只认最后一段。
  if let Some((_, tail)) = name.rsplit_once('.') {
    name = tail.to_string();
  }
  let name = name.to_ascii_uppercase();
  if name.is_empty() {
    return None;
  }
  let params = parts
    .filter_map(|part| {
      let (key, value) = part.split_once('=')?;
      Some((
        key.trim().to_ascii_uppercase(),
        value.trim().trim_matches('"').to_string(),
      ))
    })
    .collect();
  Some((name, params, value))
}

/// iCalendar 的转义：`\n` `\,` `\;` `\\`。
fn escaped(value: &str) -> String {
  let mut out = String::with_capacity(value.len());
  let mut characters = value.chars();
  while let Some(character) = characters.next() {
    if character == '\\' {
      match characters.next() {
        Some('n') | Some('N') => out.push('\n'),
        Some(other) => out.push(other),
        None => out.push('\\'),
      }
      continue;
    }
    out.push(character);
  }
  out.trim().to_string()
}

fn strip_mailto(value: &str) -> String {
  let lower = value.to_ascii_lowercase();
  if lower.starts_with("mailto:") {
    value["mailto:".len()..].to_string()
  } else {
    value.to_string()
  }
}

/// 长文本压成一行（模型读着省 token），并截断。
fn collapsed(text: &str, limit: usize) -> String {
  let flat = text.split_whitespace().collect::<Vec<_>>().join(" ");
  if flat.chars().count() <= limit {
    return flat;
  }
  let mut clipped: String = flat.chars().take(limit).collect();
  clipped.push('…');
  clipped
}

/// `20240501T100000Z` / `20240501T100000` / `20240501`（VALUE=DATE）→ 可读时间。
/// 时区不做转换：值带 `Z` 记 UTC，带 `TZID` 参数把时区名附在后面，如实呈现。
fn datetime(value: &str, params: &[(String, String)]) -> String {
  let value = value.trim();
  let all_day = params
    .iter()
    .any(|(key, value)| key == "VALUE" && value.eq_ignore_ascii_case("DATE"));
  if all_day || (value.len() == 8 && value.chars().all(|character| character.is_ascii_digit())) {
    return format_date(value);
  }
  let utc = value.ends_with('Z');
  let core = value.trim_end_matches('Z');
  let date = core
    .get(..8)
    .map(format_date)
    .unwrap_or_else(|| value.to_string());
  let time = core
    .get(9..13)
    .map(|hhmm| format!("{}:{}", &hhmm[..2], &hhmm[2..]));
  let mut out = match time {
    Some(time) => format!("{date} {time}"),
    None => date,
  };
  if utc {
    out.push_str(" UTC");
  } else if let Some((_, tzid)) = params.iter().find(|(key, _)| key == "TZID") {
    out.push_str(&format!(" ({tzid})"));
  }
  out
}

fn format_date(digits: &str) -> String {
  if digits.len() == 8 && digits.chars().all(|character| character.is_ascii_digit()) {
    format!("{}-{}-{}", &digits[..4], &digits[4..6], &digits[6..8])
  } else {
    digits.to_string()
  }
}

/// vCard 的值：按参数解 quoted-printable / CHARSET，`\;` `\,` `\n` 转义还原（N / ADR 的分号保留）。
fn card_value(value: &str, params: &[(String, String)]) -> String {
  let param = |name: &str| {
    params
      .iter()
      .find(|(key, _)| key == name)
      .map(|(_, value)| value.as_str())
  };
  let decoded = if param("ENCODING").is_some_and(|encoding| {
    encoding.eq_ignore_ascii_case("QUOTED-PRINTABLE") || encoding.eq_ignore_ascii_case("Q")
  }) {
    quoted_printable(value, param("CHARSET").unwrap_or("utf-8"))
  } else {
    value.to_string()
  };
  let decoded = if decoded.contains('\\') {
    escaped(&decoded)
  } else {
    decoded.trim().to_string()
  };
  decoded.trim().to_string()
}

fn quoted_printable(value: &str, charset: &str) -> String {
  let bytes = value.as_bytes();
  let mut out: Vec<u8> = Vec::with_capacity(bytes.len());
  let mut index = 0;
  while index < bytes.len() {
    if bytes[index] == b'=' && index + 2 < bytes.len() {
      let hex = &value[index + 1..index + 3];
      if let Ok(byte) = u8::from_str_radix(hex, 16) {
        out.push(byte);
        index += 3;
        continue;
      }
    }
    out.push(bytes[index]);
    index += 1;
  }
  let encoding =
    encoding_rs::Encoding::for_label(charset.trim().as_bytes()).unwrap_or(encoding_rs::UTF_8);
  let (text, _, _) = encoding.decode(&out);
  text.into_owned()
}

/// `N` / `ADR` 这类结构化字段：分号分段、逗号分隔的多个值用 ` / ` 连起来。
fn structured(value: &str) -> String {
  value
    .split(';')
    .map(|part| {
      part
        .split(',')
        .map(str::trim)
        .filter(|part| !part.is_empty())
        .collect::<Vec<_>>()
        .join(" ")
    })
    .filter(|part| !part.is_empty())
    .collect::<Vec<_>>()
    .join(" / ")
}

/// `N:张三;三;;;` → `张三 三`（先姓后名，中文习惯其实是名前姓后，这里保持结构的顺序）。
fn format_structured_name(value: &str) -> String {
  let parts: Vec<&str> = value
    .split(';')
    .map(str::trim)
    .filter(|part| !part.is_empty())
    .collect();
  if parts.is_empty() {
    return String::new();
  }
  parts.join(" ")
}

#[cfg(test)]
mod tests {
  use super::*;

  fn write(name: &str, body: &[u8]) -> std::path::PathBuf {
    let dir = std::env::temp_dir().join(format!(
      "desire-contacts-{}-{}",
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
  fn ics_reads_events_with_folded_lines_and_escapes() {
    let body = "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:1@example.com\r\n\
DTSTART;TZID=Asia/Shanghai:20240501T100000\r\nDTEND;TZID=Asia/Shanghai:20240501T110000\r\n\
SUMMARY:周会\r\nLOCATION:会议室 A\r\nORGANIZER:mailto:alice@example.com\r\n\
ATTENDEE;CN=Bob:mailto:bob@example.com\r\nATTENDEE;CN=Carol:mailto:carol@example.com\r\n\
RRULE:FREQ=WEEKLY;BYDAY=MO\r\nDESCRIPTION:讨论\\,排期\\n下一步\r\n 续写\r\nEND:VEVENT\r\n\
BEGIN:VEVENT\r\nDTSTART;VALUE=DATE:20240601\r\nDTEND;VALUE=DATE:20240602\r\nSUMMARY:假期\r\n\
END:VEVENT\r\nEND:VCALENDAR\r\n";
    let path = write("sample.ics", body.as_bytes());
    let (text, events) = calendar(&path).unwrap();
    let _ = std::fs::remove_dir_all(path.parent().unwrap());
    assert_eq!(events, 2);
    assert!(
      text
        .contains("## 2024-05-01 10:00 (Asia/Shanghai) → 2024-05-01 11:00 (Asia/Shanghai) · 周会"),
      "{text}"
    );
    assert!(text.contains("- Location: 会议室 A"), "{text}");
    assert!(text.contains("- Organizer: alice@example.com"), "{text}");
    assert!(
      text.contains("- Attendees: bob@example.com, carol@example.com"),
      "{text}"
    );
    assert!(text.contains("- Repeats: FREQ=WEEKLY;BYDAY=MO"), "{text}");
    // 折行按 RFC 直接接上（不留空格），转义还原后再压成一行；`\,` 还原成逗号。
    assert!(
      text.contains("- Description: 讨论,排期 下一步续写"),
      "{text}"
    );
    assert!(text.contains("## 2024-06-01 → 2024-06-02 · 假期"), "{text}");
  }

  #[test]
  fn vcf_reads_fields_and_quoted_printable() {
    let body = "BEGIN:VCARD\r\nVERSION:3.0\r\nFN:张三\r\nORG:Acme;研发\r\nTITLE:工程师\r\n\
TEL;TYPE=cell:+86 138 0000 0000\r\nEMAIL;TYPE=work:z@example.com\r\n\
ADR;TYPE=home:;;北京市;;;\r\nNOTE:老友\r\nEND:VCARD\r\nBEGIN:VCARD\r\nVERSION:2.1\r\n\
FN;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:=E6=9D=8E=E5=9B=9B\r\nTEL;TYPE=work:010-1234\r\nEND:VCARD\r\n";
    let path = write("sample.vcf", body.as_bytes());
    let (text, cards) = contacts(&path).unwrap();
    let _ = std::fs::remove_dir_all(path.parent().unwrap());
    assert_eq!(cards, 2);
    assert!(text.contains("## 张三"), "{text}");
    assert!(text.contains("- Organization: Acme / 研发"), "{text}");
    assert!(text.contains("- Phone: +86 138 0000 0000 (cell)"), "{text}");
    assert!(text.contains("- Email: z@example.com (work)"), "{text}");
    assert!(text.contains("- Address: 北京市 (home)"), "{text}");
    assert!(text.contains("## 李四"), "{text}");
  }

  #[test]
  fn vcf_group_prefix_and_structured_name() {
    let body =
      "BEGIN:VCARD\nVERSION:3.0\nN:Smith;John;;;\nitem1.EMAIL:john@example.com\nEND:VCARD\n";
    let path = write("n.vcf", body.as_bytes());
    let (text, cards) = contacts(&path).unwrap();
    let _ = std::fs::remove_dir_all(path.parent().unwrap());
    assert_eq!(cards, 1);
    assert!(text.contains("## Smith John"), "{text}");
    assert!(text.contains("john@example.com"), "{text}");
  }
}
