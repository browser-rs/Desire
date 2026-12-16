//! `document`：表格 / 文档 / 演示文稿取文。
//!
//! 现状（2026-12-06）：xlsx / pptx 是 `/usr/bin/unzip -p` + 手写 XML 解析，docx 走
//! `textutil`。这里用成熟库做同一件事：calamine（xlsx/xlsb/xls/ods）+ quick-xml
//! （docx/pptx，含标题、表格、批注、备注）。输出 Markdown，Swift 侧按原格式展示。
//!
//! 只读：不写任何文件。

use std::collections::HashMap;
use std::io::Read;

use base64::Engine as _;
use std::path::{Path, PathBuf};

use desire_ext::{Context, Effect, ExtError, Extension, Spec};

mod contacts;
mod html;
mod mobi;
mod notebook;
mod rtf;
mod subtitles;
use serde_json::{Value, json};

pub struct Document;

impl Extension for Document {
  fn spec(&self) -> Spec {
    Spec {
      name: "document",
      summary: "Extract text from a spreadsheet (xlsx/xlsb/xls/ods), Word (docx), PowerPoint (pptx), OpenDocument text/presentation/drawing/flat XML (odt/odp/odg/fodt/fodp/fods), EPUB (epub), FictionBook (fb2), Kindle e-books (mobi/azw/azw3, unencrypted PalmDOC/KF8), XPS/OpenXPS (xps/oxps), Visio (vsdx/vsdm), RTF, HTML, MHTML, e-mail (eml/msg/mbox), subtitles (srt/vtt/ass/ssa), Jupyter notebooks (ipynb), calendars (ics) or contact cards (vcf) as Markdown.",
      params: json!({
        "type": "object",
        "properties": {
          "path": {"type": "string", "description": "Absolute path to the document"},
          "maxChars": {"type": "integer", "description": "Output cap (default 60000, max 200000)"},
          "maxRows": {"type": "integer", "description": "Row cap per sheet (default 200, max 2000)"},
          "maxCols": {"type": "integer", "description": "Column cap per sheet (default 40, max 200)"}
        },
        "required": ["path"]
      }),
      effect: Effect::Readonly,
      mode: desire_ext::Mode::OneShot,
    }
  }

  fn call(&self, _ctx: &Context, args: Value) -> Result<Value, ExtError> {
    let path = args
      .get("path")
      .and_then(Value::as_str)
      .filter(|path| !path.is_empty())
      .ok_or_else(|| ExtError::Usage("missing path".into()))?;
    let max_chars = args
      .get("maxChars")
      .and_then(Value::as_u64)
      .unwrap_or(60_000)
      .clamp(1_000, 200_000) as usize;
    let max_rows = args
      .get("maxRows")
      .and_then(Value::as_u64)
      .unwrap_or(200)
      .clamp(1, 2_000) as usize;
    let max_cols = args
      .get("maxCols")
      .and_then(Value::as_u64)
      .unwrap_or(40)
      .clamp(1, 200) as usize;
    let max_slides = args
      .get("maxSlides")
      .and_then(Value::as_u64)
      .unwrap_or(60)
      .clamp(1, 500) as usize;
    let include_notes = args.get("notes").and_then(Value::as_bool).unwrap_or(true);
    // v0.9.23 ⑫-1：可选 attachmentsDir —— 把 eml/msg/mbox 的附件落盘到该目录
    // （名字消毒、拒绝 .. 与控制字符、重名追加 -1、不覆盖既有文件）。
    let attachments_dir = args
      .get("attachmentsDir")
      .and_then(Value::as_str)
      .map(str::trim)
      .filter(|dir| !dir.is_empty())
      .map(PathBuf::from);
    let file = Path::new(path);
    if !file.is_file() {
      return Err(ExtError::Failed(format!("file not found: {path}")));
    }
    let extension = file
      .extension()
      .and_then(|ext| ext.to_str())
      .unwrap_or("")
      .to_ascii_lowercase();
    let mut attachments: Option<Vec<EmailAttachment>> = None;
    // 各格式的附加字段（表单条数 / 字幕条数…）：merge 进结果，主流程保持一条。
    let (kind, text, sheets, slide_count, extra) = match extension.as_str() {
      "xlsx" | "xlsm" | "xlsb" | "xls" | "ods" | "xltx" | "xltm" => {
        let (text, sheets) = spreadsheet(file, max_rows, max_cols)?;
        ("spreadsheet", text, Some(sheets), 0, None)
      }
      "docx" | "docm" | "dotx" | "dotm" => ("docx", docx(file)?, None, 0, None),
      "pptx" | "pptm" | "ppsx" | "potx" | "potm" => {
        let (text, count) = pptx(file, max_slides, include_notes)?;
        ("pptx", text, None, count, None)
      }
      "html" | "htm" => ("html", html_document(file)?, None, 0, None),
      "mhtml" | "mht" => ("mhtml", mhtml_document(file)?, None, 0, None),
      "csv" | "tsv" => ("table", table(file, max_rows, max_cols)?, None, 0, None),
      "odt" => ("odt", odt(file)?, None, 0, None),
      "odp" => {
        let (text, slides) = odp(file)?;
        ("odp", text, None, slides, None)
      }
      "odg" => ("odg", odg(file)?, None, 0, None),
      "fb2" => {
        let (text, sections) = fb2(file)?;
        (
          "fb2",
          text,
          None,
          0,
          Some(json!({"sectionCount": sections})),
        )
      }
      "fodt" => ("fodt", fodt(file)?, None, 0, None),
      "fodp" => {
        let (text, slides) = fodp(file)?;
        ("fodp", text, None, slides, None)
      }
      "fods" => {
        let (text, sheets) = fods(file, max_rows, max_cols)?;
        ("fods", text, Some(sheets), 0, None)
      }
      "xps" | "oxps" => {
        let (text, pages) = xps(file)?;
        let kind = if extension == "oxps" { "oxps" } else { "xps" };
        (kind, text, None, 0, Some(json!({"pageCount": pages})))
      }
      "vsdx" | "vsdm" => {
        let (text, pages) = vsdx(file)?;
        let kind = if extension == "vsdm" { "vsdm" } else { "vsdx" };
        (kind, text, None, 0, Some(json!({"pageCount": pages})))
      }
      "rtf" => ("rtf", rtf_document(file)?, None, 0, None),
      "epub" => ("epub", epub(file)?, None, 0, None),
      "eml" => {
        let (text, list) = eml_parts(file)?;
        attachments = Some(list);
        ("email", text, None, 0, None)
      }
      "emlx" => {
        let (text, list) = emlx_parts(file)?;
        attachments = Some(list);
        ("email", text, None, 0, None)
      }
      "msg" => {
        let (text, list) = outlook_msg_parts(file)?;
        attachments = Some(list);
        ("email", text, None, 0, None)
      }
      "mbox" => {
        let (text, list) = mbox_parts(file)?;
        attachments = Some(list);
        ("email", text, None, 0, None)
      }
      "srt" | "vtt" | "ass" | "ssa" => {
        let (format, text, cues) = subtitles::subtitles(file)?;
        (
          "subtitles",
          text,
          None,
          0,
          Some(json!({"format": format, "cues": cues})),
        )
      }
      "ipynb" => {
        let (text, cells) = notebook::notebook(file)?;
        ("notebook", text, None, 0, Some(json!({"cells": cells})))
      }
      "ics" | "ifb" => {
        let (text, events) = contacts::calendar(file)?;
        ("calendar", text, None, 0, Some(json!({"events": events})))
      }
      "vcf" => {
        let (text, cards) = contacts::contacts(file)?;
        ("contacts", text, None, 0, Some(json!({"cards": cards})))
      }
      "mobi" | "azw" | "azw3" => {
        let book = mobi::extract(file)?;
        let kind = if extension == "azw3" { "azw3" } else { "mobi" };
        let mut extra = serde_json::Map::new();
        extra.insert("format".into(), json!(book.format));
        if !book.title.is_empty() {
          extra.insert("title".into(), json!(book.title));
        }
        if !book.author.is_empty() {
          extra.insert("author".into(), json!(book.author));
        }
        (kind, book.text, None, 0, Some(Value::Object(extra)))
      }
      other => {
        return Err(ExtError::Usage(format!(
          "unsupported document type '{other}' (xlsx/xlsb/xls/ods, docx/docm/dotx, pptx/pptm/ppsx/potx, odt/odp/odg/fodt/fodp/fods, xps/oxps, vsdx/vsdm, epub, fb2, mobi/azw/azw3, rtf, html, mhtml, eml/emlx, msg, mbox, csv, tsv, srt/vtt/ass/ssa, ipynb, ics, vcf)"
        )));
      }
    };
    let (text, truncated) = truncate_chars(&text, max_chars);
    let mut result = json!({"kind": kind, "text": text, "truncated": truncated});
    if let Some(sheets) = sheets {
      result["sheets"] = Value::Array(sheets);
    }
    if slide_count > 0 {
      result["slideCount"] = json!(slide_count);
    }
    if let Some(mut list) = attachments {
      if let Some(dir) = attachments_dir.as_deref() {
        write_email_attachments(dir, &mut list)?;
      }
      result["attachments"] = serde_json::to_value(list).unwrap_or(Value::Array(vec![]));
    }
    if let Some(extra) = extra.and_then(|value| value.as_object().cloned()) {
      for (key, value) in extra {
        result[key] = value;
      }
    }
    Ok(result)
  }
}

/// 邮件附件清单（v0.9.5 件 ⑫；v0.9.23 ⑫-1 加 attachmentsDir 落盘）：
/// 默认只列名与字节大小；`path` 仅在写了 attachmentsDir 时出现。
/// `data` 只在进程内用于落盘，不参与 JSON。
#[derive(Debug, Clone, PartialEq, Eq, serde::Serialize)]
struct EmailAttachment {
  name: String,
  size: u64,
  #[serde(skip_serializing_if = "Option::is_none")]
  path: Option<String>,
  #[serde(skip)]
  data: Vec<u8>,
}

/// 附件文件名消毒：去路径成分（`..`/`/`/`\`）、控制字符与冒号，折叠 `.`，
/// 为空或只剩点/过长时退回 attachment-N。
fn sanitize_attachment_name(raw: &str, index: usize) -> String {
  let base = raw.rsplit(['/', '\\']).next().unwrap_or(raw);
  let cleaned: String = base
    .chars()
    .filter(|ch| !ch.is_control() && !matches!(ch, '/' | '\\' | ':' | '\0'))
    .collect();
  let trimmed = cleaned.trim().trim_matches('.').trim();
  if trimmed.is_empty() || trimmed == "." || trimmed == ".." {
    return format!("attachment-{}", index + 1);
  }
  trimmed.chars().take(120).collect()
}

/// 重名 / 已存在文件 → 在扩展名前追加 -1、-2…（绝不覆盖既有文件）。
fn unique_attachment_path(dir: &Path, name: &str) -> PathBuf {
  let first = dir.join(name);
  if !first.exists() {
    return first;
  }
  let (stem, extension) = match name.rsplit_once('.') {
    Some((stem, ext)) if !stem.is_empty() && !ext.is_empty() => (stem, format!(".{ext}")),
    _ => (name, String::new()),
  };
  let mut counter = 1usize;
  loop {
    let candidate = dir.join(format!("{stem}-{counter}{extension}"));
    if !candidate.exists() {
      return candidate;
    }
    counter += 1;
  }
}

/// 把附件字节写到目录（v0.9.23 ⑫-1）：逐个消毒命名 + 去重 + 不覆盖。
fn write_email_attachments(
  dir: &Path,
  attachments: &mut [EmailAttachment],
) -> Result<(), ExtError> {
  std::fs::create_dir_all(dir)
    .map_err(|error| ExtError::Failed(format!("could not create attachments dir: {error}")))?;
  for (index, attachment) in attachments.iter_mut().enumerate() {
    if attachment.data.is_empty() {
      continue;
    }
    let safe = sanitize_attachment_name(&attachment.name, index);
    let target = unique_attachment_path(dir, &safe);
    std::fs::write(&target, &attachment.data)
      .map_err(|error| ExtError::Failed(format!("could not write attachment: {error}")))?;
    attachment.path = Some(target.to_string_lossy().into_owned());
  }
  Ok(())
}

/// HTML 取文（v0.9.18 ⑫）：容错标签扫描，跳过脚本/导航噪声，输出 Markdown。
fn html_document(path: &Path) -> Result<String, ExtError> {
  let bytes = std::fs::read(path)
    .map_err(|error| ExtError::Failed(format!("could not read html: {error}")))?;
  Ok(html::to_markdown(&decode_html_bytes(&bytes)))
}

fn decode_html_bytes(bytes: &[u8]) -> String {
  if bytes.starts_with(&[0xEF, 0xBB, 0xBF]) {
    return String::from_utf8_lossy(&bytes[3..]).into_owned();
  }
  if bytes.starts_with(&[0xFF, 0xFE]) {
    let units: Vec<u16> = bytes[2..]
      .as_chunks::<2>()
      .0
      .iter()
      .map(|pair| u16::from_le_bytes(*pair))
      .collect();
    return String::from_utf16_lossy(&units);
  }
  let head_len = bytes.len().min(4096);
  let head = String::from_utf8_lossy(&bytes[..head_len]).to_ascii_lowercase();
  let label = ["charset=", "encoding="].iter().find_map(|needle| {
    let start = head.find(needle)? + needle.len();
    let rest = &head[start..];
    let rest = rest.trim_start_matches(['"', '\'']);
    let end = rest
      .find(|c: char| c == '"' || c == '\'' || c == '>' || c == ';' || c.is_whitespace())
      .unwrap_or(rest.len());
    Some(rest[..end].to_string())
  });
  let encoding = label
    .as_deref()
    .and_then(|label| encoding_rs::Encoding::for_label(label.as_bytes()))
    .unwrap_or(encoding_rs::UTF_8);
  let (text, _, _) = encoding.decode(bytes);
  text.into_owned()
}

/// MHTML 取文（v0.9.18 ⑫）：multipart/related 里挑 text/html（退 text/plain），
/// 复用邮件那套 boundary/传输编码/charset 解码。
fn mhtml_document(path: &Path) -> Result<String, ExtError> {
  let bytes = std::fs::read(path)
    .map_err(|error| ExtError::Failed(format!("could not read mhtml: {error}")))?;
  let (raw_headers, body) = split_headers_body(&bytes);
  let headers = parse_headers(raw_headers);
  let part = mhtml_html_part(&headers, body, 0).unwrap_or_default();
  Ok(html::to_markdown(&part))
}

fn mhtml_html_part(headers: &[(String, String)], body: &[u8], depth: usize) -> Option<String> {
  if depth > 6 {
    return None;
  }
  let content_type = header_value(headers, "content-type").unwrap_or("text/html");
  let lower = content_type.to_ascii_lowercase();
  if lower.starts_with("multipart/") {
    let boundary = header_param(content_type, "boundary")?;
    let text = String::from_utf8_lossy(body);
    let marker = format!("--{boundary}");
    let mut html: Option<String> = None;
    let mut plain: Option<String> = None;
    let mut current: Vec<&str> = Vec::new();
    let mut in_part = false;
    let flush = |lines: &mut Vec<&str>, html: &mut Option<String>, plain: &mut Option<String>| {
      if lines.is_empty() {
        return;
      }
      let joined = lines.join("\n");
      let part = joined.as_bytes();
      let (raw_headers, raw_body) = split_headers_body(part);
      let part_headers = parse_headers(raw_headers);
      let part_type = header_value(&part_headers, "content-type")
        .unwrap_or("text/plain")
        .to_ascii_lowercase();
      if part_type.starts_with("multipart/") {
        if let Some(nested) = mhtml_html_part(&part_headers, raw_body, depth + 1) {
          html.get_or_insert(nested);
        }
      } else if part_type.starts_with("text/html") {
        if html.is_none() {
          *html = Some(email_part_text(&part_headers, raw_body));
        }
      } else if part_type.starts_with("text/plain") && plain.is_none() {
        *plain = Some(email_part_text(&part_headers, raw_body));
      }
      lines.clear();
    };
    for line in text.lines() {
      if line.starts_with(&marker) {
        if !in_part {
          in_part = true;
          current.clear();
          continue;
        }
        flush(&mut current, &mut html, &mut plain);
        current.clear();
        if line.starts_with(&format!("{marker}--")) {
          break;
        }
        continue;
      }
      if in_part {
        current.push(line);
      }
    }
    if in_part && !current.is_empty() {
      flush(&mut current, &mut html, &mut plain);
    }
    return html.or(plain);
  }
  Some(email_part_text(headers, body))
}

/// RTF 取文（v0.9.17 ⑫）：只读，编码按 \ansicpgN 解码。
fn rtf_document(path: &Path) -> Result<String, ExtError> {
  let bytes = std::fs::read(path)
    .map_err(|error| ExtError::Failed(format!("could not read rtf: {error}")))?;
  Ok(rtf::extract(&bytes))
}

fn truncate_chars(text: &str, max_chars: usize) -> (String, bool) {
  if text.chars().count() <= max_chars {
    return (text.to_string(), false);
  }
  (text.chars().take(max_chars).collect(), true)
}

fn md_cell(value: &str) -> String {
  let flat = value.split_whitespace().collect::<Vec<_>>().join(" ");
  flat.replace('|', "\\|")
}

fn md_row(cells: &[String]) -> String {
  format!(
    "| {} |",
    cells
      .iter()
      .map(|cell| md_cell(cell))
      .collect::<Vec<_>>()
      .join(" | ")
  )
}

fn md_table(rows: &[Vec<String>]) -> String {
  let mut out = String::new();
  for (index, row) in rows.iter().enumerate() {
    out.push_str(&md_row(row));
    out.push('\n');
    if index == 0 {
      out.push_str(&format!("| {} |\n", vec!["---"; row.len()].join(" | ")));
    }
  }
  out
}

// MARK: - 表格

fn spreadsheet(
  path: &Path,
  max_rows: usize,
  max_cols: usize,
) -> Result<(String, Vec<Value>), ExtError> {
  use calamine::{Data, Reader, open_workbook_auto};
  let mut workbook = open_workbook_auto(path)
    .map_err(|error| ExtError::Failed(format!("open workbook: {error}")))?;
  let names = workbook.sheet_names().to_owned();
  let mut out = String::new();
  let mut sheets: Vec<Value> = Vec::new();
  for (index, name) in names.iter().enumerate() {
    if index >= 10 {
      out.push_str(&format!("\n… {} more sheet(s)\n", names.len() - 10));
      break;
    }
    let Ok(range) = workbook.worksheet_range(name) else {
      continue;
    };
    let (height, width) = range.get_size();
    out.push_str(&format!(
      "## Sheet \"{name}\" ({height} rows × {width} cols)\n"
    ));
    let mut rows: Vec<Vec<String>> = Vec::new();
    for row in range.rows().take(max_rows) {
      rows.push(
        row
          .iter()
          .take(max_cols)
          .map(|cell| match cell {
            Data::Empty => String::new(),
            Data::String(text) => text.clone(),
            Data::Float(value) => format_number(*value),
            Data::Int(value) => value.to_string(),
            Data::Bool(value) => value.to_string(),
            Data::DateTime(value) => excel_datetime(value.as_f64()),
            Data::DateTimeIso(text) => text.clone(),
            Data::DurationIso(text) => text.clone(),
            Data::Error(error) => format!("#{error:?}"),
          })
          .collect(),
      );
    }
    if rows.is_empty() {
      out.push_str("(empty)\n");
    } else {
      out.push_str(&md_table(&rows));
    }
    if height > max_rows {
      out.push_str(&format!("… {} more row(s)\n", height - max_rows));
    }
    out.push('\n');
    sheets.push(json!({
      "name": name,
      "rows": rows,
      "rowsTotal": height,
      "cols": width,
    }));
  }
  Ok((out, sheets))
}

fn format_number(value: f64) -> String {
  if value.fract() == 0.0 && value.abs() < 1e15 {
    format!("{}", value as i64)
  } else {
    let text = format!("{value}");
    text
  }
}

/// Excel 序列日期（1899-12-30 为 0；1900 闰年 bug 之后的日子都按这个基准）。
fn excel_datetime(serial: f64) -> String {
  let days = serial.trunc() as i64;
  let seconds = ((serial - serial.trunc()) * 86_400.0).round() as i64;
  let base = chrono::NaiveDate::from_ymd_opt(1899, 12, 30);
  let Some(date) = base.and_then(|base| base.checked_add_signed(chrono::Duration::days(days)))
  else {
    return format_number(serial);
  };
  let time =
    chrono::NaiveTime::from_num_seconds_from_midnight_opt(seconds.rem_euclid(86_400) as u32, 0);
  match time {
    Some(time) if seconds != 0 => {
      format!("{} {}", date.format("%Y-%m-%d"), time.format("%H:%M:%S"))
    }
    _ => date.format("%Y-%m-%d").to_string(),
  }
}

// MARK: - ODT

fn odt(path: &Path) -> Result<String, ExtError> {
  let xml = zip_entry(path, "content.xml")?;
  let mut reader = quick_xml::Reader::from_str(&xml);
  let mut out = String::new();
  let mut in_paragraph = false;
  let mut in_cell = false;
  let mut cell_open = false;
  loop {
    match reader.read_event() {
      Ok(quick_xml::events::Event::Start(event)) | Ok(quick_xml::events::Event::Empty(event)) => {
        match local_name(event.name().as_ref()).as_str() {
          "p" | "h" => in_paragraph = true,
          "table-cell" => {
            in_cell = true;
            if cell_open {
              out.push_str(" | ");
            }
            cell_open = true;
          }
          "line-break" if in_paragraph => out.push('\n'),
          "tab" if in_paragraph => out.push('\t'),
          "s" if in_paragraph && !out.ends_with([' ', '\n', '\t']) => out.push(' '),
          _ => {}
        }
      }
      Ok(quick_xml::events::Event::End(event)) => {
        match local_name(event.name().as_ref()).as_str() {
          "p" | "h" => {
            if in_paragraph {
              // 单元格里的段落不另起一行——表格行的分隔由 table-cell/row 负责。
              if !in_cell {
                out.push('\n');
              }
              in_paragraph = false;
            }
          }
          "table-cell" => in_cell = false,
          "table-row" => {
            out.push('\n');
            cell_open = false;
          }
          _ => {}
        }
      }
      Ok(quick_xml::events::Event::Text(event)) if in_paragraph || in_cell => {
        out.push_str(&event_text(&event));
      }
      Ok(quick_xml::events::Event::Eof) => break,
      Err(error) => return Err(ExtError::Failed(format!("odt xml: {error}"))),
      _ => {}
    }
  }
  Ok(collapse_blank_lines(&out))
}

// MARK: - ODP / ODG

/// OpenDocument 演示/绘图取文（v0.9.25 ⑫-1）：只读 `content.xml`，按
/// `<draw:page>` 分页抽段落/标题/表格单元格；跳过批注、脚注与脚本事件，
/// 不读其他 zip 部件、不执行任何内容。
fn odf_presentation_text(path: &Path, slide_headings: bool) -> Result<(String, usize), ExtError> {
  let xml = zip_entry(path, "content.xml")?;
  odf_presentation_xml(&xml, slide_headings)
}

fn odf_presentation_xml(xml: &str, slide_headings: bool) -> Result<(String, usize), ExtError> {
  let mut reader = quick_xml::Reader::from_str(xml);
  let mut out = String::new();
  let mut in_paragraph = false;
  let mut in_cell = false;
  let mut cell_open = false;
  let mut skip_depth = 0usize;
  let mut slides = 0usize;
  loop {
    match reader.read_event() {
      Ok(quick_xml::events::Event::Start(event)) => {
        let name = local_name(event.name().as_ref());
        if matches!(
          name.as_str(),
          "annotation" | "script" | "event-listener" | "binary-data"
        ) {
          skip_depth += 1;
          continue;
        }
        if skip_depth > 0 {
          continue;
        }
        match name.as_str() {
          "page" => {
            slides += 1;
            if !out.is_empty() && !out.ends_with('\n') {
              out.push('\n');
            }
            if !out.is_empty() {
              out.push('\n');
            }
            if slide_headings {
              out.push_str(&format!("## Slide {slides}\n"));
            }
          }
          "p" | "h" => in_paragraph = true,
          "table-cell" => {
            in_cell = true;
            if cell_open {
              out.push_str(" | ");
            }
            cell_open = true;
          }
          _ => {}
        }
      }
      Ok(quick_xml::events::Event::Empty(event)) => {
        if skip_depth > 0 {
          continue;
        }
        match local_name(event.name().as_ref()).as_str() {
          "line-break" if in_paragraph => out.push('\n'),
          "tab" if in_paragraph => out.push('\t'),
          "s" if in_paragraph && !out.ends_with([' ', '\n', '\t']) => out.push(' '),
          _ => {}
        }
      }
      Ok(quick_xml::events::Event::End(event)) => {
        let name = local_name(event.name().as_ref());
        if matches!(
          name.as_str(),
          "annotation" | "script" | "event-listener" | "binary-data"
        ) {
          skip_depth = skip_depth.saturating_sub(1);
          continue;
        }
        if skip_depth > 0 {
          continue;
        }
        match name.as_str() {
          "p" | "h" => {
            if in_paragraph {
              if !in_cell {
                out.push('\n');
              }
              in_paragraph = false;
            }
          }
          "table-cell" => in_cell = false,
          "table-row" => {
            out.push('\n');
            cell_open = false;
          }
          _ => {}
        }
      }
      Ok(quick_xml::events::Event::Text(event)) if skip_depth == 0 && (in_paragraph || in_cell) => {
        out.push_str(&event_text(&event));
      }
      Ok(quick_xml::events::Event::Eof) => break,
      Err(error) => return Err(ExtError::Failed(format!("odf xml: {error}"))),
      _ => {}
    }
  }
  Ok((collapse_blank_lines(&out), slides))
}

fn odp(path: &Path) -> Result<(String, usize), ExtError> {
  odf_presentation_text(path, true)
}

fn odg(path: &Path) -> Result<String, ExtError> {
  Ok(odf_presentation_text(path, false)?.0)
}

// MARK: - XPS / OpenXPS

/// XPS / OpenXPS 取文（v0.9.26 ⑫-1）：固定页顺序
/// `FixedDocumentSequence.fdseq` → DocumentReference Source 指向的 `.fdoc` →
/// PageContent Source 指向的 `.fpage`；按 XML 顺序抽取 `<Glyphs UnicodeString="…">`，
/// 每页输出 `## Page N`。只读这些 XML 部件，忽略媒体/脚本。
fn xps(path: &Path) -> Result<(String, usize), ExtError> {
  let fdseq = xps_xml(path, "FixedDocumentSequence.fdseq")?;
  let mut document_parts: Vec<String> = Vec::new();
  {
    let mut reader = quick_xml::Reader::from_str(&fdseq);
    loop {
      match reader.read_event() {
        Ok(quick_xml::events::Event::Start(event)) | Ok(quick_xml::events::Event::Empty(event)) => {
          if local_name(event.name().as_ref()) == "DocumentReference"
            && let Some(source) = attribute(&event, "Source")
          {
            document_parts.push(source);
          }
        }
        Ok(quick_xml::events::Event::Eof) => break,
        Err(error) => return Err(ExtError::Failed(format!("xps fdseq xml: {error}"))),
        _ => {}
      }
    }
  }
  if document_parts.is_empty() {
    return Err(ExtError::Failed("xps has no document references".into()));
  }
  let mut page_parts: Vec<String> = Vec::new();
  for document in document_parts {
    let document_xml = xps_xml(path, &document)?;
    let mut reader = quick_xml::Reader::from_str(&document_xml);
    let mut found = 0usize;
    loop {
      match reader.read_event() {
        Ok(quick_xml::events::Event::Start(event)) | Ok(quick_xml::events::Event::Empty(event)) => {
          if local_name(event.name().as_ref()) == "PageContent"
            && let Some(source) = attribute(&event, "Source")
          {
            page_parts.push(source);
            found += 1;
          }
        }
        Ok(quick_xml::events::Event::Eof) => break,
        Err(error) => return Err(ExtError::Failed(format!("xps fdoc xml: {error}"))),
        _ => {}
      }
    }
    if found == 0 {
      return Err(ExtError::Failed(format!(
        "xps document has no pages: {document}"
      )));
    }
  }
  let mut out = String::new();
  for (index, page) in page_parts.iter().enumerate() {
    let page_xml = xps_xml(path, page)?;
    let mut reader = quick_xml::Reader::from_str(&page_xml);
    let mut text = String::new();
    loop {
      match reader.read_event() {
        Ok(quick_xml::events::Event::Start(event)) | Ok(quick_xml::events::Event::Empty(event)) => {
          if local_name(event.name().as_ref()) == "Glyphs"
            && let Some(unicode) = attribute(&event, "UnicodeString")
          {
            text.push_str(&unicode);
          }
        }
        Ok(quick_xml::events::Event::Eof) => break,
        Err(error) => return Err(ExtError::Failed(format!("xps fpage xml: {error}"))),
        _ => {}
      }
    }
    if !out.is_empty() {
      out.push('\n');
    }
    out.push_str(&format!("## Page {}\n", index + 1));
    let trimmed = collapse_blank_lines(&text);
    out.push_str(trimmed.trim());
    if !out.ends_with('\n') {
      out.push('\n');
    }
  }
  Ok((out.trim_end().to_string(), page_parts.len()))
}

/// 读 XPS 包内 XML：按条目名精确匹配；Source 可能带前导 `/`，zip 条目通常不带；
/// 再退一步按大小写不敏感的后缀匹配（不同打包器路径大小写不一致）。
fn xps_xml(path: &Path, part: &str) -> Result<String, ExtError> {
  let normalized = part.trim_start_matches('/').replace('\\', "/");
  if let Ok(xml) = zip_entry(path, &normalized) {
    return Ok(xml);
  }
  if let Ok(xml) = zip_entry(path, part) {
    return Ok(xml);
  }
  let target = normalized.to_ascii_lowercase();
  for name in zip_names(path)? {
    let candidate = name.trim_start_matches('/').replace('\\', "/");
    if candidate.to_ascii_lowercase() == target {
      return zip_entry(path, &name);
    }
  }
  Err(ExtError::Failed(format!("missing xps part {part}")))
}

// MARK: - Visio VSDX / VSDM

/// Visio `.vsdx` / `.vsdm` 取文（v0.9.27 ⑫-1）：按 `visio/pages/pages.xml` 的
/// Page 顺序读 `visio/pages/pageN.xml`，抽取 `<Text>` 节点文本（含嵌套 cp 格式
/// 与实体反转义）；输出每页 `## Page N — name`。只读 pages 部件，忽略
/// `visio/media`、`visio/solutions`、`visio/validation.xml` 与 vbaProject.bin。
fn vsdx(path: &Path) -> Result<(String, usize), ExtError> {
  let pages_xml = zip_entry(path, "visio/pages/pages.xml")
    .map_err(|_| ExtError::Failed("vsdx has no visio/pages/pages.xml".into()))?;
  let mut page_names: Vec<String> = Vec::new();
  {
    let mut reader = quick_xml::Reader::from_str(&pages_xml);
    loop {
      match reader.read_event() {
        Ok(quick_xml::events::Event::Start(event)) | Ok(quick_xml::events::Event::Empty(event)) => {
          if local_name(event.name().as_ref()) == "Page" {
            let name = attribute(&event, "Name")
              .filter(|value| !value.trim().is_empty())
              .or_else(|| attribute(&event, "NameU"))
              .unwrap_or_default();
            page_names.push(name.trim().to_string());
            if page_names.len() >= 200 {
              break;
            }
          }
        }
        Ok(quick_xml::events::Event::Eof) => break,
        Err(error) => return Err(ExtError::Failed(format!("vsdx pages xml: {error}"))),
        _ => {}
      }
    }
  }
  if page_names.is_empty() {
    return Err(ExtError::Failed("vsdx has no pages".into()));
  }
  let mut out = String::new();
  for (index, name) in page_names.iter().enumerate() {
    let part = format!("visio/pages/page{}.xml", index + 1);
    let page_xml =
      zip_entry(path, &part).map_err(|_| ExtError::Failed(format!("missing vsdx part {part}")))?;
    let mut reader = quick_xml::Reader::from_str(&page_xml);
    let mut in_text = false;
    let mut current = String::new();
    let mut text = String::new();
    loop {
      match reader.read_event() {
        Ok(quick_xml::events::Event::Start(event))
          if local_name(event.name().as_ref()) == "Text" =>
        {
          in_text = true;
          current.clear();
        }
        Ok(quick_xml::events::Event::End(event))
          if in_text && local_name(event.name().as_ref()) == "Text" =>
        {
          in_text = false;
          let cleaned = normalize_vsdx_text(&current);
          if !cleaned.is_empty() {
            if !text.is_empty() {
              text.push('\n');
            }
            text.push_str(&cleaned);
          }
          current.clear();
        }
        Ok(quick_xml::events::Event::Text(event)) if in_text => {
          current.push_str(&event_text(&event));
        }
        Ok(quick_xml::events::Event::GeneralRef(event)) if in_text => {
          if event.is_char_ref() {
            if let Ok(Some(ch)) = event.resolve_char_ref() {
              current.push(ch);
            }
          } else {
            let name: &str = event.as_ref();
            let decoded = match name {
              "amp" => "&",
              "lt" => "<",
              "gt" => ">",
              "quot" => "\"",
              "apos" => "'",
              _ => "",
            };
            current.push_str(decoded);
          }
        }
        Ok(quick_xml::events::Event::CData(event)) if in_text => {
          current.push_str(event.as_ref());
        }
        Ok(quick_xml::events::Event::Eof) => break,
        Err(error) => return Err(ExtError::Failed(format!("vsdx page xml: {error}"))),
        _ => {}
      }
    }
    if !out.is_empty() {
      out.push('\n');
    }
    if name.is_empty() {
      out.push_str(&format!("## Page {}\n", index + 1));
    } else {
      out.push_str(&format!("## Page {} — {}\n", index + 1, name));
    }
    out.push_str(collapse_blank_lines(&text).trim());
    if !out.ends_with('\n') {
      out.push('\n');
    }
  }
  Ok((out.trim_end().to_string(), page_names.len()))
}

fn normalize_vsdx_text(raw: &str) -> String {
  let normalized = raw.replace("\r\n", "\n").replace('\r', "\n");
  let lines: Vec<&str> = normalized
    .split('\n')
    .map(|line| line.trim())
    .filter(|line| !line.is_empty())
    .collect();
  lines.join("\n")
}

// MARK: - FictionBook FB2 + 扁平 ODF (fodt/fods/fodp)

/// XML 文本解码：UTF-8/UTF-16 LE/BE BOM 与声明、windows-1251 等
/// encoding_rs label；UTF-8 非法字节时回退 windows-1251（FB2 常见）。
fn decode_xml_bytes(bytes: &[u8]) -> String {
  if bytes.starts_with(&[0xEF, 0xBB, 0xBF]) {
    return String::from_utf8_lossy(&bytes[3..]).into_owned();
  }
  if bytes.starts_with(&[0xFF, 0xFE]) {
    return decode_utf16_bytes(&bytes[2..], true);
  }
  if bytes.starts_with(&[0xFE, 0xFF]) {
    return decode_utf16_bytes(&bytes[2..], false);
  }
  if bytes.len() >= 2 && bytes[0] == b'<' && bytes[1] == 0 {
    return decode_utf16_bytes(bytes, true);
  }
  if bytes.len() >= 2 && bytes[0] == 0 && bytes[1] == b'<' {
    return decode_utf16_bytes(bytes, false);
  }
  if let Some(label) = xml_declared_encoding(bytes) {
    let lower = label.to_ascii_lowercase();
    if lower.starts_with("utf-16") {
      let little = lower.contains("le") || !lower.contains("be") && bytes.get(1) == Some(&0);
      return decode_utf16_bytes(bytes, little);
    }
    if lower == "utf-8" || lower == "utf8" || lower == "us-ascii" || lower == "ascii" {
      if let Ok(text) = std::str::from_utf8(bytes) {
        return text.trim_start_matches('\u{feff}').to_string();
      }
    } else if let Some(encoding) = encoding_rs::Encoding::for_label(lower.as_bytes()) {
      let (text, _, _) = encoding.decode(bytes);
      return text.trim_start_matches('\u{feff}').to_string();
    }
  }
  if let Ok(text) = std::str::from_utf8(bytes) {
    return text.trim_start_matches('\u{feff}').to_string();
  }
  let (text, _, _) = encoding_rs::WINDOWS_1251.decode(bytes);
  text.into_owned()
}

fn decode_utf16_bytes(bytes: &[u8], little_endian: bool) -> String {
  let units: Vec<u16> = bytes
    .as_chunks::<2>()
    .0
    .iter()
    .map(|pair| {
      if little_endian {
        u16::from_le_bytes([pair[0], pair[1]])
      } else {
        u16::from_be_bytes([pair[0], pair[1]])
      }
    })
    .collect();
  String::from_utf16_lossy(&units)
    .trim_start_matches('\u{feff}')
    .to_string()
}

fn xml_declared_encoding(bytes: &[u8]) -> Option<String> {
  let head = &bytes[..bytes.len().min(2048)];
  let text = String::from_utf8_lossy(head);
  let lower = text.to_ascii_lowercase();
  let index = lower.find("encoding")?;
  let rest = &text[index + "encoding".len()..];
  let eq = rest.find('=')?;
  let after = rest[eq + 1..].trim_start();
  let first = after.chars().next()?;
  if first == '"' || first == '\'' {
    let inner = &after[first.len_utf8()..];
    let end = inner.find(first).unwrap_or(inner.len());
    let label = inner[..end].trim();
    if label.is_empty() {
      None
    } else {
      Some(label.to_string())
    }
  } else {
    let end = after
      .find(|ch: char| ch.is_whitespace() || ch == '>' || ch == '?')
      .unwrap_or(after.len());
    let label = after[..end].trim();
    if label.is_empty() {
      None
    } else {
      Some(label.to_string())
    }
  }
}

/// 轻量 XML 良构检查：标签成对闭合，防 quick-xml 在 EOF 静默截断坏文件。
fn validate_xml(xml: &str, label: &str) -> Result<(), ExtError> {
  let mut reader = quick_xml::Reader::from_str(xml);
  let mut depth = 0usize;
  loop {
    match reader.read_event() {
      Ok(quick_xml::events::Event::Start(_)) => depth += 1,
      Ok(quick_xml::events::Event::End(_)) => {
        if depth == 0 {
          return Err(ExtError::Failed(format!(
            "{label} xml: unexpected closing tag"
          )));
        }
        depth -= 1;
      }
      Ok(quick_xml::events::Event::Eof) => {
        if depth != 0 {
          return Err(ExtError::Failed(format!(
            "{label} xml: unexpected end of document"
          )));
        }
        return Ok(());
      }
      Err(error) => return Err(ExtError::Failed(format!("{label} xml: {error}"))),
      _ => {}
    }
  }
}

fn general_ref_text(event: &quick_xml::events::BytesRef<'_>) -> String {
  if event.is_char_ref() {
    if let Ok(Some(ch)) = event.resolve_char_ref() {
      return ch.to_string();
    }
    return String::new();
  }
  let name: &str = event.as_ref();
  match name {
    "amp" => "&".into(),
    "lt" => "<".into(),
    "gt" => ">".into(),
    "quot" => "\"".into(),
    "apos" => "'".into(),
    _ => String::new(),
  }
}

/// FictionBook `.fb2` 取文（v0.9.28 ⑫-1）：标题/作者/递归 section 标题与
/// 段落（p/subtitle/cite）；跳过 binary/annotation/脚本；sectionCount 计数。
fn fb2(path: &Path) -> Result<(String, usize), ExtError> {
  let bytes = std::fs::read(path)
    .map_err(|error| ExtError::Failed(format!("could not read fb2: {error}")))?;
  let xml = decode_xml_bytes(&bytes);
  validate_xml(&xml, "fb2")?;
  let mut reader = quick_xml::Reader::from_str(&xml);
  let mut out = String::new();
  let mut book_title = String::new();
  let mut authors: Vec<String> = Vec::new();
  let mut in_title_info = false;
  let mut in_book_title = false;
  let mut book_title_buf = String::new();
  let mut in_author = false;
  let mut author_field: Option<&'static str> = None;
  let mut author_field_buf = String::new();
  let mut author_first = String::new();
  let mut author_middle = String::new();
  let mut author_last = String::new();
  let mut author_nickname = String::new();
  let mut in_body = false;
  let mut in_title = false;
  let mut title_buf = String::new();
  let mut section_depth = 0usize;
  let mut section_count = 0usize;
  let mut para_tag: Option<String> = None;
  let mut para_buf = String::new();
  let mut skip_depth = 0usize;

  loop {
    match reader.read_event() {
      Err(error) => return Err(ExtError::Failed(format!("fb2 xml: {error}"))),
      Ok(quick_xml::events::Event::Eof) => break,
      Ok(quick_xml::events::Event::Start(event)) => {
        let name = local_name(event.name().as_ref());
        if skip_depth > 0 {
          skip_depth += 1;
          continue;
        }
        if name == "binary" || name == "annotation" {
          skip_depth = 1;
          continue;
        }
        match name.as_str() {
          "title-info" => in_title_info = true,
          "book-title" if in_title_info => {
            in_book_title = true;
            book_title_buf.clear();
          }
          "author" if in_title_info => {
            in_author = true;
            author_first.clear();
            author_middle.clear();
            author_last.clear();
            author_nickname.clear();
          }
          "first-name" | "middle-name" | "last-name" | "nickname" if in_author => {
            author_field = Some(match name.as_str() {
              "first-name" => "first",
              "middle-name" => "middle",
              "last-name" => "last",
              _ => "nickname",
            });
            author_field_buf.clear();
          }
          "body" => in_body = true,
          "section" if in_body => {
            section_depth += 1;
            section_count += 1;
          }
          "title" if in_body && !in_title => {
            in_title = true;
            title_buf.clear();
          }
          "p" | "subtitle" | "cite" if in_body && !in_title && para_tag.is_none() => {
            para_tag = Some(name);
            para_buf.clear();
          }
          _ => {}
        }
      }
      Ok(quick_xml::events::Event::Empty(event)) => {
        if skip_depth > 0 {
          continue;
        }
        let name = local_name(event.name().as_ref());
        if name == "empty-line"
          && in_body
          && !in_title
          && para_tag.is_none()
          && !out.is_empty()
          && !out.ends_with('\n')
        {
          out.push('\n');
        }
      }
      Ok(quick_xml::events::Event::Text(event)) => {
        if skip_depth > 0 {
          continue;
        }
        let text = event_text(&event);
        if in_book_title {
          book_title_buf.push_str(&text);
        } else if in_author {
          if author_field.is_some() {
            author_field_buf.push_str(&text);
          }
        } else if in_body {
          if in_title {
            title_buf.push_str(&text);
          } else if para_tag.is_some() {
            para_buf.push_str(&text);
          }
        }
      }
      Ok(quick_xml::events::Event::CData(event)) => {
        if skip_depth > 0 {
          continue;
        }
        let text = event.as_ref();
        if in_book_title {
          book_title_buf.push_str(text);
        } else if in_author {
          if author_field.is_some() {
            author_field_buf.push_str(text);
          }
        } else if in_body {
          if in_title {
            title_buf.push_str(text);
          } else if para_tag.is_some() {
            para_buf.push_str(text);
          }
        }
      }
      Ok(quick_xml::events::Event::GeneralRef(event)) => {
        if skip_depth > 0 {
          continue;
        }
        let text = general_ref_text(&event);
        if in_book_title {
          book_title_buf.push_str(&text);
        } else if in_author {
          if author_field.is_some() {
            author_field_buf.push_str(&text);
          }
        } else if in_body {
          if in_title {
            title_buf.push_str(&text);
          } else if para_tag.is_some() {
            para_buf.push_str(&text);
          }
        }
      }
      Ok(quick_xml::events::Event::End(event)) => {
        let name = local_name(event.name().as_ref());
        if skip_depth > 0 {
          skip_depth -= 1;
          continue;
        }
        match name.as_str() {
          "title-info" => in_title_info = false,
          "book-title" if in_book_title => {
            book_title = book_title_buf.trim().to_string();
            in_book_title = false;
          }
          "first-name" | "middle-name" | "last-name" | "nickname" if in_author => {
            let value = author_field_buf.trim().to_string();
            match name.as_str() {
              "first-name" => author_first = value,
              "middle-name" => author_middle = value,
              "last-name" => author_last = value,
              _ => author_nickname = value,
            }
            author_field = None;
            author_field_buf.clear();
          }
          "author" if in_author => {
            let joined = [&author_first, &author_middle, &author_last]
              .into_iter()
              .filter(|part| !part.is_empty())
              .map(String::as_str)
              .collect::<Vec<_>>()
              .join(" ");
            let author = if joined.is_empty() {
              author_nickname.trim().to_string()
            } else {
              joined
            };
            if !author.is_empty() && !authors.contains(&author) {
              authors.push(author);
            }
            in_author = false;
          }
          "title" if in_title => {
            let trimmed = title_buf.trim();
            if !trimmed.is_empty() {
              let level = if section_depth <= 1 { 2 } else { 3 };
              if !out.is_empty() && !out.ends_with('\n') {
                out.push('\n');
              }
              out.push_str(&format!("{} {}\n\n", "#".repeat(level), trimmed));
            }
            in_title = false;
            title_buf.clear();
          }
          "p" | "subtitle" | "cite" if para_tag.as_deref() == Some(name.as_str()) => {
            let trimmed = para_buf.trim();
            if !trimmed.is_empty() {
              if !out.is_empty() && !out.ends_with('\n') {
                out.push('\n');
              }
              out.push_str(trimmed);
              out.push_str("\n\n");
            }
            para_tag = None;
            para_buf.clear();
          }
          "section" if in_body => section_depth = section_depth.saturating_sub(1),
          "body" => in_body = false,
          _ => {}
        }
      }
      _ => {}
    }
  }

  let body = collapse_blank_lines(&out);
  let mut header = String::new();
  let title = if book_title.is_empty() {
    "Untitled"
  } else {
    book_title.as_str()
  };
  header.push_str(&format!("## {title}\n"));
  for author in &authors {
    header.push_str(&format!("Author: {author}\n"));
  }
  if !authors.is_empty() {
    header.push('\n');
  }
  let combined = if body.is_empty() {
    header.trim_end().to_string()
  } else {
    format!("{header}{body}")
  };
  Ok((combined, section_count))
}

fn flat_odf_xml(path: &Path) -> Result<String, ExtError> {
  let bytes = std::fs::read(path)
    .map_err(|error| ExtError::Failed(format!("could not read flat ODF: {error}")))?;
  let xml = decode_xml_bytes(&bytes);
  validate_xml(&xml, "flat ODF")?;
  let mut reader = quick_xml::Reader::from_str(&xml);
  loop {
    match reader.read_event() {
      Ok(quick_xml::events::Event::Start(event)) | Ok(quick_xml::events::Event::Empty(event)) => {
        if local_name(event.name().as_ref()) != "document" {
          return Err(ExtError::Failed(
            "not a flat ODF document (missing office:document root)".into(),
          ));
        }
        break;
      }
      Ok(quick_xml::events::Event::Eof) => {
        return Err(ExtError::Failed("empty flat ODF document".into()));
      }
      Err(error) => return Err(ExtError::Failed(format!("flat ODF xml: {error}"))),
      _ => {}
    }
  }
  Ok(xml)
}

/// 扁平 ODF `.fodt`：单 XML 的 text:p/text:h 段落文本（跳过 binary/script）。
fn fodt(path: &Path) -> Result<String, ExtError> {
  let xml = flat_odf_xml(path)?;
  let mut reader = quick_xml::Reader::from_str(&xml);
  let mut out = String::new();
  let mut in_paragraph = false;
  let mut paragraph = String::new();
  let mut skip_depth = 0usize;
  loop {
    match reader.read_event() {
      Ok(quick_xml::events::Event::Start(event)) => {
        let name = local_name(event.name().as_ref());
        if skip_depth > 0 {
          skip_depth += 1;
          continue;
        }
        if matches!(
          name.as_str(),
          "binary-data" | "script" | "event-listener" | "annotation"
        ) {
          skip_depth = 1;
          continue;
        }
        if (name == "p" || name == "h") && !in_paragraph {
          in_paragraph = true;
          paragraph.clear();
        }
      }
      Ok(quick_xml::events::Event::Empty(event)) => {
        if skip_depth > 0 {
          continue;
        }
        match local_name(event.name().as_ref()).as_str() {
          "s" if in_paragraph => {
            let count = attribute(&event, "c")
              .and_then(|value| value.parse::<usize>().ok())
              .unwrap_or(1)
              .clamp(1, 20);
            paragraph.push_str(&" ".repeat(count));
          }
          "tab" if in_paragraph => paragraph.push('\t'),
          "line-break" if in_paragraph => paragraph.push('\n'),
          _ => {}
        }
      }
      Ok(quick_xml::events::Event::Text(event)) => {
        if skip_depth == 0 && in_paragraph {
          paragraph.push_str(&event_text(&event));
        }
      }
      Ok(quick_xml::events::Event::CData(event)) => {
        if skip_depth == 0 && in_paragraph {
          paragraph.push_str(event.as_ref());
        }
      }
      Ok(quick_xml::events::Event::GeneralRef(event)) => {
        if skip_depth == 0 && in_paragraph {
          paragraph.push_str(&general_ref_text(&event));
        }
      }
      Ok(quick_xml::events::Event::End(event)) => {
        let name = local_name(event.name().as_ref());
        if skip_depth > 0 {
          skip_depth -= 1;
          continue;
        }
        if (name == "p" || name == "h") && in_paragraph {
          let trimmed = paragraph.trim();
          if !trimmed.is_empty() {
            out.push_str(trimmed);
            out.push('\n');
          }
          in_paragraph = false;
          paragraph.clear();
        }
      }
      Ok(quick_xml::events::Event::Eof) => break,
      Err(error) => return Err(ExtError::Failed(format!("fodt xml: {error}"))),
      _ => {}
    }
  }
  Ok(collapse_blank_lines(&out))
}

fn fodp(path: &Path) -> Result<(String, usize), ExtError> {
  let xml = flat_odf_xml(path)?;
  odf_presentation_xml(&xml, true)
}

struct FlatSheet {
  name: String,
  rows: Vec<Vec<String>>,
  total_rows: usize,
  cols: usize,
}

/// 扁平 ODF `.fods`：单 XML 的 table:table-row/table-cell → Markdown 表格；
/// 支持 number-columns-repeated / number-rows-repeated、maxRows/maxCols。
fn fods(path: &Path, max_rows: usize, max_cols: usize) -> Result<(String, Vec<Value>), ExtError> {
  let xml = flat_odf_xml(path)?;
  let mut reader = quick_xml::Reader::from_str(&xml);
  let mut sheets: Vec<FlatSheet> = Vec::new();
  let mut current_sheet: Option<FlatSheet> = None;
  let mut current_row: Option<Vec<String>> = None;
  let mut cell: Option<String> = None;
  let mut cell_repeat = 1usize;
  let mut row_repeat = 1usize;
  let mut skip_depth = 0usize;

  loop {
    match reader.read_event() {
      Ok(quick_xml::events::Event::Start(event)) => {
        let name = local_name(event.name().as_ref());
        if skip_depth > 0 {
          skip_depth += 1;
          continue;
        }
        if matches!(name.as_str(), "binary-data" | "script" | "event-listener") {
          skip_depth = 1;
          continue;
        }
        match name.as_str() {
          "table" => {
            if let Some(sheet) = current_sheet.take() {
              sheets.push(sheet);
            }
            let name = attribute(&event, "name").unwrap_or_default();
            current_sheet = Some(FlatSheet {
              name: name.trim().to_string(),
              rows: Vec::new(),
              total_rows: 0,
              cols: 0,
            });
          }
          "table-row" if current_sheet.is_some() => {
            current_row = Some(Vec::new());
            row_repeat = attribute(&event, "number-rows-repeated")
              .and_then(|value| value.parse::<usize>().ok())
              .unwrap_or(1)
              .clamp(1, 1000);
          }
          "table-cell" if current_row.is_some() => {
            cell = Some(String::new());
            cell_repeat = attribute(&event, "number-columns-repeated")
              .and_then(|value| value.parse::<usize>().ok())
              .unwrap_or(1)
              .clamp(1, max_cols.max(1));
          }
          "p" | "h" if cell.is_some() => {
            if let Some(buffer) = cell.as_mut()
              && !buffer.is_empty()
              && !buffer.chars().last().is_some_and(char::is_whitespace)
            {
              buffer.push(' ');
            }
          }
          _ => {}
        }
      }
      Ok(quick_xml::events::Event::Empty(event)) => {
        if skip_depth > 0 {
          continue;
        }
        let name = local_name(event.name().as_ref());
        match name.as_str() {
          "table-cell" if current_row.is_some() => {
            let repeat = attribute(&event, "number-columns-repeated")
              .and_then(|value| value.parse::<usize>().ok())
              .unwrap_or(1)
              .clamp(1, max_cols.max(1));
            if let Some(row) = current_row.as_mut() {
              for _ in 0..repeat {
                if row.len() < max_cols {
                  row.push(String::new());
                }
              }
            }
          }
          "s" if cell.is_some() => {
            let count = attribute(&event, "c")
              .and_then(|value| value.parse::<usize>().ok())
              .unwrap_or(1)
              .clamp(1, 20);
            if let Some(buffer) = cell.as_mut() {
              buffer.push_str(&" ".repeat(count));
            }
          }
          _ => {}
        }
      }
      Ok(quick_xml::events::Event::Text(event)) => {
        if skip_depth == 0
          && let Some(buffer) = cell.as_mut()
        {
          buffer.push_str(&event_text(&event));
        }
      }
      Ok(quick_xml::events::Event::CData(event)) => {
        if skip_depth == 0
          && let Some(buffer) = cell.as_mut()
        {
          buffer.push_str(event.as_ref());
        }
      }
      Ok(quick_xml::events::Event::GeneralRef(event)) => {
        if skip_depth == 0
          && let Some(buffer) = cell.as_mut()
        {
          buffer.push_str(&general_ref_text(&event));
        }
      }
      Ok(quick_xml::events::Event::End(event)) => {
        let name = local_name(event.name().as_ref());
        if skip_depth > 0 {
          skip_depth -= 1;
          continue;
        }
        match name.as_str() {
          "table-cell" => {
            if let Some(text) = cell.take()
              && let Some(row) = current_row.as_mut()
            {
              let value = text.trim().to_string();
              for _ in 0..cell_repeat {
                if row.len() < max_cols {
                  row.push(value.clone());
                }
              }
            }
            cell_repeat = 1;
          }
          "table-row" => {
            if let Some(row) = current_row.take()
              && let Some(sheet) = current_sheet.as_mut()
            {
              sheet.cols = sheet.cols.max(row.len());
              for _ in 0..row_repeat {
                sheet.total_rows += 1;
                if sheet.rows.len() < max_rows {
                  sheet.rows.push(row.clone());
                }
              }
            }
            row_repeat = 1;
          }
          "table" => {
            if let Some(sheet) = current_sheet.take() {
              sheets.push(sheet);
            }
          }
          _ => {}
        }
      }
      Ok(quick_xml::events::Event::Eof) => break,
      Err(error) => return Err(ExtError::Failed(format!("fods xml: {error}"))),
      _ => {}
    }
  }
  if let Some(sheet) = current_sheet.take() {
    sheets.push(sheet);
  }

  let mut out = String::new();
  let mut sheet_values: Vec<Value> = Vec::new();
  for (index, sheet) in sheets.iter().enumerate() {
    if !out.is_empty() {
      out.push('\n');
    }
    if sheet.name.is_empty() {
      out.push_str(&format!("## Sheet {}\n", index + 1));
    } else {
      out.push_str(&format!("## Sheet {} — {}\n", index + 1, sheet.name));
    }
    if sheet.rows.is_empty() {
      out.push_str("(empty)\n");
    } else {
      out.push_str(&md_table(&sheet.rows));
    }
    if sheet.total_rows > sheet.rows.len() {
      out.push_str(&format!(
        "… {} more row(s)\n",
        sheet.total_rows - sheet.rows.len()
      ));
    }
    let name = if sheet.name.is_empty() {
      format!("Sheet {}", index + 1)
    } else {
      sheet.name.clone()
    };
    sheet_values.push(json!({
      "name": name,
      "rows": sheet.rows,
      "rowsTotal": sheet.total_rows,
      "cols": sheet.cols,
    }));
  }
  Ok((collapse_blank_lines(&out), sheet_values))
}

// MARK: - EPUB

fn epub(path: &Path) -> Result<String, ExtError> {
  let container = zip_entry(path, "META-INF/container.xml")?;
  let mut opf_path = String::new();
  let mut reader = quick_xml::Reader::from_str(&container);
  loop {
    match reader.read_event() {
      Ok(quick_xml::events::Event::Start(event)) | Ok(quick_xml::events::Event::Empty(event)) => {
        if local_name(event.name().as_ref()) == "rootfile"
          && let Some(full_path) = attribute(&event, "full-path")
        {
          opf_path = full_path;
          break;
        }
      }
      Ok(quick_xml::events::Event::Eof) | Err(_) => break,
      _ => {}
    }
  }
  if opf_path.is_empty() {
    return Err(ExtError::Failed(
      "epub has no rootfile in META-INF/container.xml".into(),
    ));
  }
  let opf = zip_entry(path, &opf_path)?;
  let mut items: HashMap<String, (String, String)> = HashMap::new();
  let mut spine: Vec<String> = Vec::new();
  let mut reader = quick_xml::Reader::from_str(&opf);
  loop {
    match reader.read_event() {
      Ok(quick_xml::events::Event::Start(event)) | Ok(quick_xml::events::Event::Empty(event)) => {
        match local_name(event.name().as_ref()).as_str() {
          "item" => {
            if let (Some(id), Some(href)) = (attribute(&event, "id"), attribute(&event, "href")) {
              let media = attribute(&event, "media-type").unwrap_or_default();
              items.insert(id, (href, media));
            }
          }
          "itemref" => {
            if let Some(idref) = attribute(&event, "idref") {
              spine.push(idref);
            }
          }
          _ => {}
        }
      }
      Ok(quick_xml::events::Event::Eof) => break,
      Err(error) => return Err(ExtError::Failed(format!("epub opf: {error}"))),
      _ => {}
    }
  }
  let base_dir = opf_path
    .rsplit_once('/')
    .map(|(dir, _)| dir.to_string())
    .unwrap_or_default();
  let mut out = String::new();
  for idref in spine {
    let Some((href, media)) = items.get(&idref) else {
      continue;
    };
    if !(media.contains("xhtml") || href.ends_with(".xhtml") || href.ends_with(".html")) {
      continue;
    }
    let full = resolve_href(&base_dir, href);
    if let Ok(chapter) = zip_entry(path, &full) {
      let text = xhtml_text(&chapter);
      if !text.trim().is_empty() {
        out.push_str(text.trim());
        out.push_str("\n\n");
      }
    }
  }
  if out.trim().is_empty() {
    // 没有 spine 信息时的兜底：按文件名顺序抓所有 XHTML。
    for name in zip_names(path).unwrap_or_default() {
      if (name.ends_with(".xhtml") || name.ends_with(".html"))
        && name != opf_path
        && let Ok(chapter) = zip_entry(path, &name)
      {
        let text = xhtml_text(&chapter);
        if !text.trim().is_empty() {
          out.push_str(text.trim());
          out.push_str("\n\n");
        }
      }
    }
  }
  if out.trim().is_empty() {
    return Err(ExtError::Failed(
      "epub contains no readable XHTML text".into(),
    ));
  }
  Ok(collapse_blank_lines(&out))
}

fn resolve_href(base_dir: &str, href: &str) -> String {
  let mut parts: Vec<&str> = if base_dir.is_empty() {
    Vec::new()
  } else {
    base_dir.split('/').collect()
  };
  for segment in href.split('/') {
    match segment {
      "" | "." => {}
      ".." => {
        parts.pop();
      }
      other => parts.push(other),
    }
  }
  parts.join("/")
}

fn xhtml_text(xml: &str) -> String {
  let mut reader = quick_xml::Reader::from_str(xml);
  let mut out = String::new();
  let mut skip_depth = 0usize;
  let mut heading = 0usize;
  loop {
    match reader.read_event() {
      Ok(quick_xml::events::Event::Start(event)) | Ok(quick_xml::events::Event::Empty(event)) => {
        match local_name(event.name().as_ref()).as_str() {
          "script" | "style" => skip_depth += 1,
          "p" | "div" | "section" | "article" | "tr" => out.push('\n'),
          "br" => out.push('\n'),
          "li" => {
            out.push_str("\n- ");
          }
          "td" | "th" => out.push_str(" | "),
          name if name.len() == 2 && name.starts_with('h') => {
            heading = name[1..].parse().unwrap_or(0).min(6);
            out.push('\n');
            out.push_str(&"#".repeat(heading.max(1)));
            out.push(' ');
          }
          _ => {}
        }
      }
      Ok(quick_xml::events::Event::End(event)) => {
        match local_name(event.name().as_ref()).as_str() {
          "script" | "style" => skip_depth = skip_depth.saturating_sub(1),
          name if name.len() == 2 && name.starts_with('h') => {
            heading = 0;
            out.push('\n');
          }
          "p" | "div" | "section" | "article" | "tr" => out.push('\n'),
          _ => {}
        }
      }
      Ok(quick_xml::events::Event::Text(event)) if skip_depth == 0 => {
        // 标题内文本也落在事件流里；heading 仅用于结束换行。
        let _ = heading;
        out.push_str(&event_text(&event));
      }
      Ok(quick_xml::events::Event::Eof) => break,
      _ => {}
    }
  }
  collapse_blank_lines(&out)
}

fn collapse_blank_lines(text: &str) -> String {
  let mut lines: Vec<String> = Vec::new();
  let mut last_blank = false;
  for raw in text.lines() {
    let trimmed = raw.trim_end();
    let blank = trimmed.trim().is_empty();
    if blank && last_blank {
      continue;
    }
    lines.push(trimmed.trim_start().to_string());
    last_blank = blank;
  }
  lines.join("\n").trim().to_string()
}

// MARK: - CSV / TSV

fn table(path: &Path, max_rows: usize, max_cols: usize) -> Result<String, ExtError> {
  let bytes = std::fs::read(path).map_err(|error| ExtError::Failed(format!("read: {error}")))?;
  let text = decode_text(&bytes);
  let delimiter = if path
    .extension()
    .and_then(|ext| ext.to_str())
    .map(|ext| ext.eq_ignore_ascii_case("tsv"))
    .unwrap_or(false)
  {
    b'\t'
  } else {
    b','
  };
  let mut reader = csv::ReaderBuilder::new()
    .delimiter(delimiter)
    .has_headers(false)
    .flexible(true)
    .from_reader(text.as_bytes());
  let mut rows: Vec<Vec<String>> = Vec::new();
  let mut total = 0usize;
  for record in reader.records() {
    let Ok(record) = record else { continue };
    total += 1;
    if rows.len() >= max_rows {
      continue;
    }
    rows.push(record.iter().take(max_cols).map(str::to_string).collect());
  }
  if rows.is_empty() {
    return Ok("(empty table)".to_string());
  }
  let mut out = md_table(&rows);
  if total > rows.len() {
    out.push_str(&format!("… {} more row(s)\n", total - rows.len()));
  }
  Ok(out)
}

fn decode_text(bytes: &[u8]) -> String {
  match std::str::from_utf8(bytes) {
    Ok(text) => text.trim_start_matches('\u{feff}').to_string(),
    Err(_) => {
      let (text, _, _) = encoding_rs::GB18030.decode(bytes);
      text.into_owned()
    }
  }
}

// MARK: - zip 容器

fn zip_entry(path: &Path, name: &str) -> Result<String, ExtError> {
  let file =
    std::fs::File::open(path).map_err(|error| ExtError::Failed(format!("open: {error}")))?;
  let mut archive =
    zip::ZipArchive::new(file).map_err(|error| ExtError::Failed(format!("zip: {error}")))?;
  let mut entry = archive
    .by_name(name)
    .map_err(|error| ExtError::Failed(format!("missing {name}: {error}")))?;
  let mut bytes = Vec::new();
  entry
    .read_to_end(&mut bytes)
    .map_err(|error| ExtError::Failed(format!("read {name}: {error}")))?;
  Ok(String::from_utf8_lossy(&bytes).into_owned())
}

fn zip_names(path: &Path) -> Result<Vec<String>, ExtError> {
  let file =
    std::fs::File::open(path).map_err(|error| ExtError::Failed(format!("open: {error}")))?;
  let archive =
    zip::ZipArchive::new(file).map_err(|error| ExtError::Failed(format!("zip: {error}")))?;
  let mut names = Vec::new();
  for name in archive.file_names().flatten() {
    names.push(name.to_string());
  }
  Ok(names)
}

fn local_name(name: impl AsRef<str>) -> String {
  let text = name.as_ref();
  text.rsplit(':').next().unwrap_or(text).to_string()
}

/// 文本事件的内容是**转义后**的原文（quick-xml 0.42 起不再有 `unescape` 方法）。
fn event_text(event: &quick_xml::events::BytesText<'_>) -> String {
  let raw: &str = event;
  quick_xml::escape::unescape(raw)
    .map(|text| text.into_owned())
    .unwrap_or_else(|_| raw.to_string())
}

fn attribute(event: &quick_xml::events::BytesStart<'_>, key: &str) -> Option<String> {
  for attr in event.attributes().flatten() {
    if local_name(attr.key.as_ref()) == key {
      // 属性值是转义后的原文（URL 里的 &amp; 必须还原）。
      let raw: &str = attr.value.as_ref();
      return Some(
        quick_xml::escape::unescape(raw)
          .map(|text| text.into_owned())
          .unwrap_or_else(|_| raw.to_string()),
      );
    }
  }
  None
}

// MARK: - docx

fn docx(path: &Path) -> Result<String, ExtError> {
  let xml = zip_entry(path, "word/document.xml")?;
  let rels = zip_entry(path, "word/_rels/document.xml.rels")
    .map(|raw| docx_rels(&raw))
    .unwrap_or_default();
  let mut out = docx_body(&xml, &rels)?;
  if let Ok(comments) = zip_entry(path, "word/comments.xml") {
    let list = docx_comments(&comments);
    if !list.is_empty() {
      out.push_str("\n## Comments\n");
      for (author, text) in list {
        out.push_str(&format!("- {author}: {text}\n"));
      }
    }
  }
  // v0.9.6 件 ⑫：脚注/尾注与正文一起给模型；坏 part 不致命。
  for (part, tag, title) in [
    ("word/footnotes.xml", "footnote", "Footnotes"),
    ("word/endnotes.xml", "endnote", "Endnotes"),
  ] {
    let Ok(raw) = zip_entry(path, part) else {
      continue;
    };
    let notes = docx_notes(&raw, tag);
    if notes.is_empty() {
      continue;
    }
    out.push_str(&format!("\n## {title}\n"));
    for (id, text) in notes {
      out.push_str(&format!("- [{id}] {text}\n"));
    }
  }
  // v0.9.7 可选轨道 ⑫：页眉/页脚（headerN.xml / footerN.xml，按数字后缀排序）。
  for (prefix, title) in [("header", "Headers"), ("footer", "Footers")] {
    let mut lines: Vec<String> = Vec::new();
    for (id, name) in docx_header_footer_parts(path, prefix) {
      let Ok(raw) = zip_entry(path, &name) else {
        continue;
      };
      let text = docx_part_text(&raw);
      if text.is_empty() {
        continue;
      }
      let clipped: String = text.chars().take(4000).collect();
      lines.push(format!("- [{id}] {}", clipped.replace('\n', " / ")));
      if lines.len() >= 200 {
        break;
      }
    }
    if !lines.is_empty() {
      out.push_str(&format!("\n## {title}\n"));
      for line in lines {
        out.push_str(&line);
        out.push('\n');
      }
    }
  }
  Ok(out)
}

/// 页眉/页脚 part 名（`word/header1.xml`…），按数字后缀升序。只认 `.xml`。
fn docx_header_footer_parts(path: &Path, prefix: &str) -> Vec<(String, String)> {
  let Ok(names) = zip_names(path) else {
    return Vec::new();
  };
  let stem = format!("word/{prefix}");
  let mut parts: Vec<(u32, String)> = names
    .into_iter()
    .filter_map(|name| {
      let lower = name.to_ascii_lowercase();
      let rest = lower.strip_prefix(&stem)?.strip_suffix(".xml")?;
      let digits: String = rest.chars().take_while(|c| c.is_ascii_digit()).collect();
      if digits.is_empty() || digits.len() != rest.len() {
        return None;
      }
      let index = digits.parse::<u32>().ok()?;
      Some((index, name))
    })
    .collect();
  parts.sort_by_key(|(index, _)| *index);
  parts
    .into_iter()
    .map(|(index, name)| (format!("{prefix}{index}"), name))
    .collect()
}

/// 页眉/页脚 part 的纯文本：逐段收 `<w:t>`，空段跳过（最多 200 段）。
fn docx_part_text(xml: &str) -> String {
  let mut reader = quick_xml::Reader::from_str(xml);
  reader.config_mut().trim_text(false);
  let mut paragraphs: Vec<String> = Vec::new();
  let mut current = String::new();
  let mut in_paragraph = false;
  let mut in_text = false;
  loop {
    match reader.read_event() {
      Ok(quick_xml::events::Event::Start(event)) => {
        match local_name(event.name().as_ref()).as_str() {
          "p" => {
            in_paragraph = true;
            current.clear();
          }
          "t" if in_paragraph => in_text = true,
          _ => {}
        }
      }
      Ok(quick_xml::events::Event::Text(event)) if in_text => {
        current.push_str(&event_text(&event));
      }
      Ok(quick_xml::events::Event::End(event)) => {
        match local_name(event.name().as_ref()).as_str() {
          "t" => in_text = false,
          "p" if in_paragraph => {
            let trimmed = current.trim();
            if !trimmed.is_empty() && paragraphs.len() < 200 {
              paragraphs.push(trimmed.to_string());
            }
            in_paragraph = false;
          }
          _ => {}
        }
      }
      Ok(quick_xml::events::Event::Eof) | Err(_) => break,
      Ok(_) => {}
    }
  }
  paragraphs.join("\n")
}

/// 外链关系：rId → target（只收 hyperlink + External）。
fn docx_rels(xml: &str) -> std::collections::HashMap<String, String> {
  let mut reader = quick_xml::Reader::from_str(xml);
  let mut out = std::collections::HashMap::new();
  loop {
    match reader.read_event() {
      Ok(quick_xml::events::Event::Start(event)) | Ok(quick_xml::events::Event::Empty(event)) => {
        if local_name(event.name().as_ref()) != "Relationship" {
          continue;
        }
        let kind = attribute(&event, "Type").unwrap_or_default();
        let external = attribute(&event, "TargetMode")
          .map(|mode| mode.eq_ignore_ascii_case("External"))
          .unwrap_or(false);
        if kind.ends_with("/hyperlink")
          && external
          && let (Some(id), Some(target)) = (attribute(&event, "Id"), attribute(&event, "Target"))
        {
          out.insert(id, target);
        }
      }
      Ok(quick_xml::events::Event::Eof) | Err(_) => break,
      Ok(_) => {}
    }
  }
  out
}

/// 脚注/尾注：跳过 separator / continuationSeparator 与 id ≤ 0。
fn docx_notes(xml: &str, tag: &str) -> Vec<(String, String)> {
  let mut reader = quick_xml::Reader::from_str(xml);
  let mut notes = Vec::new();
  let mut id = String::new();
  let mut kind = String::new();
  let mut text = String::new();
  let mut in_note = false;
  let mut in_text = false;
  loop {
    match reader.read_event() {
      Ok(quick_xml::events::Event::Start(event)) => {
        match local_name(event.name().as_ref()).as_str() {
          name if name == tag => {
            in_note = true;
            id = attribute(&event, "id").unwrap_or_default();
            kind = attribute(&event, "type").unwrap_or_default();
            text.clear();
          }
          "t" if in_note => in_text = true,
          _ => {}
        }
      }
      Ok(quick_xml::events::Event::Text(event)) if in_text => {
        text.push_str(&event_text(&event));
      }
      Ok(quick_xml::events::Event::End(event)) => {
        match local_name(event.name().as_ref()).as_str() {
          "t" => in_text = false,
          name if name == tag && in_note => {
            let trimmed = text.trim();
            let numeric = id.parse::<i64>().unwrap_or(0);
            let skip = kind == "separator"
              || kind == "continuationSeparator"
              || kind == "continuationNotice"
              || numeric <= 0;
            if !skip && !trimmed.is_empty() && notes.len() < 200 {
              notes.push((id.clone(), trimmed.to_string()));
            }
            in_note = false;
          }
          _ => {}
        }
      }
      Ok(quick_xml::events::Event::Eof) | Err(_) => break,
      Ok(_) => {}
    }
  }
  notes
}

fn docx_body(
  xml: &str,
  rels: &std::collections::HashMap<String, String>,
) -> Result<String, ExtError> {
  let mut reader = quick_xml::Reader::from_str(xml);
  reader.config_mut().trim_text(false);
  let mut out = String::new();
  let mut paragraph = String::new();
  let mut in_paragraph = false;
  let mut heading = 0usize;
  let mut in_text = false;
  let mut in_hyperlink = false;
  let mut hyperlink_target: Option<String> = None;
  let mut hyperlink_text = String::new();
  let mut in_table = false;
  let mut in_row = false;
  let mut in_cell = false;
  let mut cell = String::new();
  let mut cells: Vec<String> = Vec::new();
  loop {
    match reader.read_event() {
      Err(error) => return Err(ExtError::Failed(format!("docx xml: {error}"))),
      Ok(quick_xml::events::Event::Eof) => break,
      Ok(quick_xml::events::Event::Start(event)) => {
        match local_name(event.name().as_ref()).as_str() {
          "p" => {
            in_paragraph = true;
            paragraph.clear();
            heading = 0;
          }
          "pStyle" => {
            if let Some(style) = attribute(&event, "val")
              && let Some(level) = style.strip_prefix("Heading")
            {
              heading = level.parse().unwrap_or(0);
            }
          }
          "t" => in_text = true,
          "hyperlink" => {
            in_hyperlink = true;
            hyperlink_text.clear();
            hyperlink_target = attribute(&event, "id").and_then(|rid| rels.get(&rid).cloned());
          }
          "tab" if in_paragraph => paragraph.push('\t'),
          "br" if in_paragraph => paragraph.push('\n'),
          "tbl" => in_table = true,
          "tr" if in_table => {
            in_row = true;
            cells.clear();
          }
          "tc" if in_row => {
            in_cell = true;
            cell.clear();
          }
          _ => {}
        }
      }
      Ok(quick_xml::events::Event::Empty(event)) => {
        match local_name(event.name().as_ref()).as_str() {
          "pStyle" => {
            if let Some(style) = attribute(&event, "val")
              && let Some(level) = style.strip_prefix("Heading")
            {
              heading = level.parse().unwrap_or(0);
            }
          }
          "tab" if in_paragraph => paragraph.push('\t'),
          "br" if in_paragraph => paragraph.push('\n'),
          _ => {}
        }
      }
      Ok(quick_xml::events::Event::Text(event)) if in_text => {
        let text = event_text(&event);
        if in_hyperlink {
          hyperlink_text.push_str(&text);
        } else if in_cell {
          cell.push_str(&text);
        } else if in_paragraph {
          paragraph.push_str(&text);
        }
      }
      Ok(quick_xml::events::Event::End(event)) => {
        match local_name(event.name().as_ref()).as_str() {
          "t" => in_text = false,
          "hyperlink" if in_hyperlink => {
            let text = hyperlink_text.trim();
            if !text.is_empty() {
              let rendered = hyperlink_target
                .as_deref()
                .map(|url| format!("[{text}]({url})"))
                .unwrap_or_else(|| text.to_string());
              if in_cell {
                cell.push_str(&rendered);
              } else if in_paragraph {
                paragraph.push_str(&rendered);
              }
            }
            in_hyperlink = false;
            hyperlink_target = None;
            hyperlink_text.clear();
          }
          "p" => {
            if in_paragraph {
              let text = paragraph.trim();
              if !text.is_empty() {
                if heading > 0 && !in_table {
                  out.push_str(&format!("{} {}\n\n", "#".repeat(heading.min(6)), text));
                } else if !in_table {
                  out.push_str(text);
                  out.push_str("\n\n");
                }
              }
            }
            in_paragraph = false;
          }
          "tc" => {
            in_cell = false;
            cells.push(cell.clone());
          }
          "tr" => {
            in_row = false;
            if !cells.is_empty() {
              out.push_str(&md_row(&cells));
              out.push('\n');
            }
          }
          "tbl" => {
            in_table = false;
            out.push('\n');
          }
          _ => {}
        }
      }
      Ok(_) => {}
    }
  }
  Ok(out.trim().to_string())
}

fn docx_comments(xml: &str) -> Vec<(String, String)> {
  let mut reader = quick_xml::Reader::from_str(xml);
  let mut comments = Vec::new();
  let mut author = String::new();
  let mut text = String::new();
  let mut in_comment = false;
  let mut in_text = false;
  loop {
    match reader.read_event() {
      Ok(quick_xml::events::Event::Start(event)) => {
        match local_name(event.name().as_ref()).as_str() {
          "comment" => {
            in_comment = true;
            author = attribute(&event, "author").unwrap_or_default();
            text.clear();
          }
          "t" if in_comment => in_text = true,
          _ => {}
        }
      }
      Ok(quick_xml::events::Event::Text(event)) if in_text => {
        text.push_str(&event_text(&event));
      }
      Ok(quick_xml::events::Event::End(event)) => {
        match local_name(event.name().as_ref()).as_str() {
          "t" => in_text = false,
          "comment" if in_comment => {
            if !text.trim().is_empty() {
              comments.push((author.clone(), text.trim().to_string()));
            }
            in_comment = false;
          }
          _ => {}
        }
      }
      Ok(quick_xml::events::Event::Eof) => break,
      Err(_) => break,
      Ok(_) => {}
    }
  }
  comments
}

// MARK: - pptx

/// 放映顺序（v0.9.19 F10）：`presentation.xml` 的 `sldIdLst` + `presentation.xml.rels`。
/// PowerPoint 重排幻灯片不改部件文件名——按文件名编号的读者会读错页。
fn pptx_deck_order(path: &Path) -> Vec<u32> {
  let presentation = zip_entry(path, "ppt/presentation.xml").unwrap_or_default();
  let rels = zip_entry(path, "ppt/_rels/presentation.xml.rels").unwrap_or_default();
  let mut targets: std::collections::HashMap<String, u32> = std::collections::HashMap::new();
  for chunk in rels.split("<Relationship").skip(1) {
    let head = chunk.split('>').next().unwrap_or("");
    let id = head
      .split("Id=\"")
      .nth(1)
      .and_then(|s| s.split('"').next())
      .unwrap_or("");
    let target = head
      .split("Target=\"")
      .nth(1)
      .and_then(|s| s.split('"').next())
      .unwrap_or("");
    let number = target
      .split('/')
      .next_back()
      .and_then(|name| name.strip_prefix("slide"))
      .and_then(|name| name.strip_suffix(".xml"))
      .and_then(|number| number.parse::<u32>().ok());
    if let (true, Some(number)) = (!id.is_empty(), number) {
      targets.insert(id.to_string(), number);
    }
  }
  let mut order: Vec<u32> = Vec::new();
  for chunk in presentation.split("<p:sldId").skip(1) {
    let head = chunk.split('>').next().unwrap_or("");
    let rid = head
      .split("r:id=\"")
      .nth(1)
      .and_then(|s| s.split('"').next())
      .unwrap_or("");
    if let Some(number) = targets.get(rid)
      && !order.contains(number)
    {
      order.push(*number);
    }
  }
  order
}

fn pptx(path: &Path, max_slides: usize, include_notes: bool) -> Result<(String, usize), ExtError> {
  let names = zip_names(path)?;
  let mut slides: Vec<(u32, String)> = names
    .iter()
    .filter_map(|name| {
      let rest = name.strip_prefix("ppt/slides/slide")?;
      let number = rest.strip_suffix(".xml")?.parse::<u32>().ok()?;
      Some((number, name.clone()))
    })
    .collect();
  let deck_order = pptx_deck_order(path);
  if deck_order.is_empty() {
    slides.sort_by_key(|(number, _)| *number);
  } else {
    let mut by_number: std::collections::HashMap<u32, String> = slides.into_iter().collect();
    let mut ordered: Vec<(u32, String)> = deck_order
      .into_iter()
      .filter_map(|number| by_number.remove(&number).map(|name| (number, name)))
      .collect();
    let mut leftovers: Vec<(u32, String)> = by_number.into_iter().collect();
    leftovers.sort_by_key(|(number, _)| *number);
    ordered.extend(leftovers);
    slides = ordered;
  }
  let total = slides.len();
  let mut out = String::new();
  for (position, (number, name)) in slides.into_iter().take(max_slides).enumerate() {
    let xml = zip_entry(path, &name)?;
    let body = pptx_slide(&xml);
    // 标题里的页码是**放映位置**（v0.9.19 F10）。
    out.push_str(&format!("## Slide {}\n", position + 1));
    out.push_str(body.trim());
    out.push('\n');
    if include_notes && let Some(notes) = pptx_notes(path, number)? {
      let notes = notes.trim();
      if !notes.is_empty() {
        out.push_str("\nNotes: ");
        out.push_str(notes);
        out.push('\n');
      }
    }
    out.push('\n');
  }
  if out.is_empty() {
    return Err(ExtError::Failed("no slides found".into()));
  }
  if total > max_slides {
    out.push_str(&format!("… {} more slide(s)\n", total - max_slides));
  }
  Ok((out.trim().to_string(), total))
}

fn pptx_slide(xml: &str) -> String {
  let mut reader = quick_xml::Reader::from_str(xml);
  let mut out = String::new();
  let mut in_text = false;
  let mut in_table = false;
  let mut in_row = false;
  let mut in_cell = false;
  let mut cell = String::new();
  let mut cells: Vec<String> = Vec::new();
  loop {
    match reader.read_event() {
      Ok(quick_xml::events::Event::Start(event)) => {
        match local_name(event.name().as_ref()).as_str() {
          "t" => in_text = true,
          "tbl" => in_table = true,
          "tr" if in_table => {
            in_row = true;
            cells.clear();
          }
          "tc" if in_row => {
            in_cell = true;
            cell.clear();
          }
          _ => {}
        }
      }
      Ok(quick_xml::events::Event::Text(event)) if in_text => {
        let text = event_text(&event);
        if in_cell {
          cell.push_str(&text);
        } else {
          out.push_str(&text);
        }
      }
      Ok(quick_xml::events::Event::End(event)) => {
        match local_name(event.name().as_ref()).as_str() {
          "t" => in_text = false,
          "p" => {
            if !in_cell {
              out.push('\n');
            }
          }
          "tc" => {
            in_cell = false;
            cells.push(cell.clone());
          }
          "tr" => {
            in_row = false;
            if !cells.is_empty() {
              out.push_str(&md_row(&cells));
              out.push('\n');
            }
          }
          "tbl" => in_table = false,
          _ => {}
        }
      }
      Ok(quick_xml::events::Event::Eof) => break,
      Err(_) => break,
      Ok(_) => {}
    }
  }
  out
}

fn pptx_notes(path: &Path, slide: u32) -> Result<Option<String>, ExtError> {
  let rels =
    zip_entry(path, &format!("ppt/slides/_rels/slide{slide}.xml.rels")).unwrap_or_default();
  let target = rels_target(&rels, "notesSlide");
  let Some(target) = target else {
    return Ok(None);
  };
  let name = target
    .strip_prefix("../")
    .map(|rest| format!("ppt/{rest}"))
    .unwrap_or(target);
  let Ok(xml) = zip_entry(path, &name) else {
    return Ok(None);
  };
  Ok(Some(pptx_slide(&xml)))
}

fn rels_target(rels: &str, kind_suffix: &str) -> Option<String> {
  let mut reader = quick_xml::Reader::from_str(rels);
  loop {
    match reader.read_event() {
      Ok(quick_xml::events::Event::Empty(event)) | Ok(quick_xml::events::Event::Start(event)) => {
        if local_name(event.name().as_ref()) == "Relationship" {
          let kind = attribute(&event, "Type").unwrap_or_default();
          if kind.ends_with(kind_suffix) {
            return attribute(&event, "Target");
          }
        }
      }
      Ok(quick_xml::events::Event::Eof) => return None,
      Err(_) => return None,
      Ok(_) => {}
    }
  }
}

// MARK: - 邮件（EML / Outlook MSG）

fn email_markdown(subject: &str, from: &str, to: &str, date: &str, body: &str) -> String {
  let subject = if subject.trim().is_empty() {
    "(no subject)"
  } else {
    subject.trim()
  };
  let mut out = format!("# {subject}\n\n");
  if !from.trim().is_empty() {
    out.push_str(&format!("- From: {}\n", from.trim()));
  }
  if !to.trim().is_empty() {
    out.push_str(&format!("- To: {}\n", to.trim()));
  }
  if !date.trim().is_empty() {
    out.push_str(&format!("- Date: {}\n", date.trim()));
  }
  out.push('\n');
  let normalized = body.trim().replace("\r\n", "\n").replace('\r', "\n");
  out.push_str(&normalized);
  out.push('\n');
  out
}

fn decode_charset(bytes: &[u8], charset: &str) -> String {
  let encoding =
    encoding_rs::Encoding::for_label(charset.trim().as_bytes()).unwrap_or(encoding_rs::UTF_8);
  let (text, _, _) = encoding.decode(bytes);
  text.into_owned()
}

fn decode_quoted_printable(input: &str) -> Vec<u8> {
  let bytes = input.as_bytes();
  let mut out = Vec::with_capacity(bytes.len());
  let mut index = 0;
  while index < bytes.len() {
    match bytes[index] {
      b'=' if index + 2 < bytes.len() && bytes[index + 1] == b'\r' => {
        index += 3;
      }
      b'=' if index + 1 < bytes.len() && bytes[index + 1] == b'\n' => {
        index += 2;
      }
      b'=' if index + 2 < bytes.len() => {
        let hex = &bytes[index + 1..index + 3];
        if let Ok(text) = std::str::from_utf8(hex)
          && let Ok(value) = u8::from_str_radix(text, 16)
        {
          out.push(value);
          index += 3;
          continue;
        }
        out.push(b'=');
        index += 1;
      }
      byte => {
        out.push(byte);
        index += 1;
      }
    }
  }
  out
}

fn decode_transfer(body: &[u8], encoding: &str) -> Vec<u8> {
  match encoding.trim().to_ascii_lowercase().as_str() {
    "base64" => {
      let compact: String = String::from_utf8_lossy(body)
        .chars()
        .filter(|c| !c.is_whitespace())
        .collect();
      base64::engine::general_purpose::STANDARD
        .decode(compact.as_bytes())
        .or_else(|_| base64::engine::general_purpose::STANDARD_NO_PAD.decode(compact.as_bytes()))
        .unwrap_or_else(|_| body.to_vec())
    }
    "quoted-printable" => decode_quoted_printable(&String::from_utf8_lossy(body)),
    _ => body.to_vec(),
  }
}

/// RFC 2047 encoded-word（Subject/From 常见）：`=?utf-8?B?…?=` / `=?gbk?Q?…?=`。
fn decode_header(value: &str) -> String {
  let mut out = String::new();
  let mut rest = value;
  while let Some(start) = rest.find("=?") {
    out.push_str(&rest[..start]);
    let after = &rest[start + 2..];
    let Some(end) = after.find("?=") else {
      out.push_str(&rest[start..]);
      return out;
    };
    let token = &after[..end];
    let pieces: Vec<&str> = token.splitn(3, '?').collect();
    if pieces.len() == 3 {
      let charset = pieces[0];
      let encoding = pieces[1].to_ascii_uppercase();
      let payload = pieces[2];
      let decoded = match encoding.as_str() {
        "B" => base64::engine::general_purpose::STANDARD
          .decode(payload.as_bytes())
          .map(|bytes| decode_charset(&bytes, charset))
          .unwrap_or_else(|_| payload.to_string()),
        "Q" => {
          let raw = payload.replace('_', " ");
          let bytes = decode_quoted_printable(&raw);
          decode_charset(&bytes, charset)
        }
        _ => payload.to_string(),
      };
      out.push_str(&decoded);
    } else {
      out.push_str(&rest[start..start + 2 + end + 2]);
    }
    rest = &after[end + 2..];
  }
  out.push_str(rest);
  out.trim().to_string()
}

fn html_to_text(html: &str) -> String {
  let mut text = String::new();
  let mut in_tag = false;
  let mut tag = String::new();
  for character in html.chars() {
    if in_tag {
      if character == '>' {
        in_tag = false;
        let name = tag
          .trim_start_matches('/')
          .split_whitespace()
          .next()
          .unwrap_or("")
          .to_ascii_lowercase();
        if ["p", "div", "tr", "h1", "h2", "h3", "h4", "h5", "h6", "li"].contains(&name.as_str()) {
          text.push('\n');
          if name == "li" {
            text.push_str("- ");
          }
        } else if name == "br" {
          text.push('\n');
        }
        tag.clear();
      } else {
        tag.push(character);
      }
    } else if character == '<' {
      in_tag = true;
    } else {
      text.push(character);
    }
  }
  let decoded = text
    .replace("&nbsp;", " ")
    .replace("&amp;", "&")
    .replace("&lt;", "<")
    .replace("&gt;", ">")
    .replace("&quot;", "\"")
    .replace("&#39;", "'")
    .replace("&apos;", "'");
  decoded
    .lines()
    .map(str::trim)
    .filter(|line| !line.is_empty())
    .collect::<Vec<_>>()
    .join("\n")
}

fn split_headers_body(bytes: &[u8]) -> (&[u8], &[u8]) {
  if let Some(position) = bytes.windows(4).position(|window| window == b"\r\n\r\n") {
    return (&bytes[..position], &bytes[position + 4..]);
  }
  if let Some(position) = bytes.windows(2).position(|window| window == b"\n\n") {
    return (&bytes[..position], &bytes[position + 2..]);
  }
  (bytes, &[])
}

fn parse_headers(raw: &[u8]) -> Vec<(String, String)> {
  let text = String::from_utf8_lossy(raw);
  let mut headers: Vec<(String, String)> = Vec::new();
  for line in text.lines() {
    if line.starts_with(' ') || line.starts_with('\t') {
      if let Some(last) = headers.last_mut() {
        last.1.push(' ');
        last.1.push_str(line.trim());
      }
      continue;
    }
    if let Some((name, value)) = line.split_once(':') {
      headers.push((name.trim().to_ascii_lowercase(), value.trim().to_string()));
    }
  }
  headers
}

fn header_value<'a>(headers: &'a [(String, String)], name: &str) -> Option<&'a str> {
  headers
    .iter()
    .find(|(key, _)| key == name)
    .map(|(_, value)| value.as_str())
}

fn header_param(value: &str, name: &str) -> Option<String> {
  for part in value.split(';').skip(1) {
    let part = part.trim();
    if let Some((key, raw)) = part.split_once('=')
      && key.trim().eq_ignore_ascii_case(name)
    {
      return Some(raw.trim().trim_matches('"').to_string());
    }
  }
  None
}

/// 取 `filename` / `filename*` / `name` / `name*`：扩展形式（RFC 2231）优先。
fn header_param_any(value: &str, names: &[&str]) -> Option<String> {
  let mut plain: Option<String> = None;
  let mut extended: Option<String> = None;
  for part in value.split(';').skip(1) {
    let Some((key, raw)) = part.split_once('=') else {
      continue;
    };
    let key = key.trim().to_ascii_lowercase();
    let raw = raw.trim().trim_matches('"').to_string();
    if let Some(base) = key.strip_suffix('*') {
      if names.contains(&base) {
        extended = Some(raw);
      }
    } else if names.contains(&key.as_str()) {
      plain = Some(raw);
    }
  }
  extended.or(plain)
}

/// RFC 2231：`UTF-8''%E6%8A%A5%E5%91%8A.pdf` → 解码后的名字。
fn decode_rfc2231(raw: &str) -> String {
  let mut pieces = raw.splitn(3, '\'');
  let charset = pieces.next().unwrap_or("utf-8").to_ascii_lowercase();
  let _language = pieces.next();
  let encoded = pieces.next().unwrap_or(raw);
  let bytes = percent_decode(encoded);
  if charset.contains("utf-8") || charset.is_empty() {
    String::from_utf8_lossy(&bytes).to_string()
  } else {
    decode_charset(&bytes, &charset)
  }
}

fn percent_decode(raw: &str) -> Vec<u8> {
  let bytes = raw.as_bytes();
  let mut out = Vec::with_capacity(bytes.len());
  let mut index = 0;
  while index < bytes.len() {
    if bytes[index] == b'%'
      && index + 2 < bytes.len()
      && let (Some(high), Some(low)) = (hex_value(bytes[index + 1]), hex_value(bytes[index + 2]))
    {
      out.push(high * 16 + low);
      index += 3;
      continue;
    }
    out.push(bytes[index]);
    index += 1;
  }
  out
}

fn hex_value(byte: u8) -> Option<u8> {
  match byte {
    b'0'..=b'9' => Some(byte - b'0'),
    b'a'..=b'f' => Some(byte - b'a' + 10),
    b'A'..=b'F' => Some(byte - b'A' + 10),
    _ => None,
  }
}

/// 附件清单（上限 50）：只认 `Content-Disposition: attachment`。
fn collect_eml_attachments(
  headers: &[(String, String)],
  body: &[u8],
  depth: usize,
  out: &mut Vec<EmailAttachment>,
) {
  if depth > 6 || out.len() >= 50 {
    return;
  }
  let content_type = header_value(headers, "content-type").unwrap_or("text/plain");
  if content_type.to_ascii_lowercase().starts_with("multipart/") {
    let Some(boundary) = header_param(content_type, "boundary") else {
      return;
    };
    let text = String::from_utf8_lossy(body);
    let marker = format!("--{boundary}");
    let mut current: Vec<&str> = Vec::new();
    let mut in_part = false;
    let flush = |lines: &mut Vec<&str>, out: &mut Vec<EmailAttachment>| {
      if lines.is_empty() || out.len() >= 50 {
        lines.clear();
        return;
      }
      let joined = lines.join("\n");
      let part = joined.as_bytes();
      let (raw_headers, raw_body) = split_headers_body(part);
      let part_headers = parse_headers(raw_headers);
      collect_eml_attachments(&part_headers, raw_body, depth + 1, out);
      lines.clear();
    };
    for line in text.lines() {
      if line.starts_with(&marker) {
        if !in_part {
          in_part = true;
          current.clear();
          continue;
        }
        flush(&mut current, out);
        if line.starts_with(&format!("{marker}--")) {
          break;
        }
        continue;
      }
      if in_part {
        current.push(line);
      }
    }
    if in_part && !current.is_empty() {
      flush(&mut current, out);
    }
    return;
  }
  let disposition = header_value(headers, "content-disposition").unwrap_or("");
  if !disposition
    .trim_start()
    .to_ascii_lowercase()
    .starts_with("attachment")
  {
    return;
  }
  let raw_name = header_param_any(disposition, &["filename", "name"])
    .or_else(|| header_param_any(content_type, &["name"]));
  let name = raw_name
    .map(|raw| decode_header(&decode_rfc2231(&raw)))
    .filter(|name| !name.trim().is_empty())
    .unwrap_or_else(|| format!("attachment-{}", out.len() + 1));
  let transfer = header_value(headers, "content-transfer-encoding").unwrap_or("8bit");
  let decoded = decode_transfer(body, transfer);
  let size = decoded.len() as u64;
  out.push(EmailAttachment {
    name: name.trim().to_string(),
    size,
    path: None,
    data: decoded,
  });
}

/// 从 MIME 部件里挑正文：优先 text/plain，退而 text/html（去标签）。
fn email_body(headers: &[(String, String)], body: &[u8], depth: usize) -> Option<String> {
  if depth > 6 {
    return None;
  }
  let content_type = header_value(headers, "content-type").unwrap_or("text/plain");
  let lower = content_type.to_ascii_lowercase();
  if lower.starts_with("multipart/") {
    let boundary = header_param(content_type, "boundary")?;
    let text = String::from_utf8_lossy(body);
    let marker = format!("--{boundary}");
    let mut plain: Option<String> = None;
    let mut html: Option<String> = None;
    let mut current: Vec<&str> = Vec::new();
    let mut in_part = false;
    let flush = |lines: &mut Vec<&str>, plain: &mut Option<String>, html: &mut Option<String>| {
      if lines.is_empty() {
        return;
      }
      let joined = lines.join("\n");
      let part = joined.as_bytes();
      let (raw_headers, raw_body) = split_headers_body(part);
      let part_headers = parse_headers(raw_headers);
      let part_type = header_value(&part_headers, "content-type")
        .unwrap_or("text/plain")
        .to_ascii_lowercase();
      if part_type.starts_with("multipart/") {
        if let Some(nested) = email_body(&part_headers, raw_body, depth + 1) {
          if plain.is_none() {
            *plain = Some(nested.clone());
          }
          html.get_or_insert(nested);
        }
      } else if part_type.starts_with("text/plain") {
        if plain.is_none() {
          *plain = Some(email_part_text(&part_headers, raw_body));
        }
      } else if part_type.starts_with("text/html") && html.is_none() {
        *html = Some(email_part_text(&part_headers, raw_body));
      }
      lines.clear();
    };
    for line in text.lines() {
      if line.starts_with(&marker) {
        if !in_part {
          in_part = true;
          current.clear();
          continue;
        }
        flush(&mut current, &mut plain, &mut html);
        current.clear();
        if line.starts_with(&format!("{marker}--")) {
          break;
        }
        continue;
      }
      if in_part {
        current.push(line);
      }
    }
    if in_part && !current.is_empty() {
      flush(&mut current, &mut plain, &mut html);
    }
    return plain.or(html);
  }
  let text = email_part_text(headers, body);
  if lower.starts_with("text/html") {
    return Some(html_to_text(&text));
  }
  Some(text)
}

fn email_part_text(headers: &[(String, String)], body: &[u8]) -> String {
  let transfer = header_value(headers, "content-transfer-encoding").unwrap_or("8bit");
  let decoded = decode_transfer(body, transfer);
  let charset = header_param(
    header_value(headers, "content-type").unwrap_or("text/plain"),
    "charset",
  )
  .unwrap_or_else(|| "utf-8".to_string());
  decode_charset(&decoded, &charset)
}

fn eml_parts(path: &Path) -> Result<(String, Vec<EmailAttachment>), ExtError> {
  let bytes =
    std::fs::read(path).map_err(|error| ExtError::Failed(format!("read eml: {error}")))?;
  Ok(eml_message_parts(&bytes))
}

/// Apple Mail .emlx（v0.9.24 ⑫-1）：首行字节数 + RFC 822 邮件 + 尾部 plist；
/// 截出邮件主体后复用 eml 解析（头/正文/附件）。坏首行回退整文件按 eml 读。
fn emlx_parts(path: &Path) -> Result<(String, Vec<EmailAttachment>), ExtError> {
  let bytes =
    std::fs::read(path).map_err(|error| ExtError::Failed(format!("read emlx: {error}")))?;
  let message = emlx_message_bytes(&bytes);
  Ok(eml_message_parts(&message))
}

fn emlx_message_bytes(bytes: &[u8]) -> Vec<u8> {
  let Some(newline) = bytes.iter().position(|b| *b == b'\n') else {
    return bytes.to_vec();
  };
  let first = String::from_utf8_lossy(&bytes[..newline]);
  let length: usize = first.trim().parse().unwrap_or(0);
  let start = newline + 1;
  if length == 0 || start + length > bytes.len() {
    return bytes.to_vec();
  }
  bytes[start..start + length].to_vec()
}

fn eml_message_parts(bytes: &[u8]) -> (String, Vec<EmailAttachment>) {
  let (raw_headers, body) = split_headers_body(bytes);
  let headers = parse_headers(raw_headers);
  let subject = decode_header(header_value(&headers, "subject").unwrap_or(""));
  let from = decode_header(header_value(&headers, "from").unwrap_or(""));
  let to = decode_header(header_value(&headers, "to").unwrap_or(""));
  let date = decode_header(header_value(&headers, "date").unwrap_or(""));
  let body = email_body(&headers, body, 0).unwrap_or_default();
  let mut attachments = Vec::new();
  collect_eml_attachments(&headers, split_headers_body(bytes).1, 0, &mut attachments);
  (
    email_markdown(&subject, &from, &to, &date, &body),
    attachments,
  )
}

#[cfg(test)]
fn eml(path: &Path) -> Result<String, ExtError> {
  eml_parts(path).map(|(text, _)| text)
}

/// mbox 邮件归档（v0.9.22 ⑫）：按 mboxrd 的 `From ` 行切分消息（丢弃 envelope 行、
/// 还原 `>From ` 转义），每条复用 eml 的头/正文/附件解析。
fn mbox_parts(path: &Path) -> Result<(String, Vec<EmailAttachment>), ExtError> {
  let bytes =
    std::fs::read(path).map_err(|error| ExtError::Failed(format!("read mbox: {error}")))?;
  let text = match std::str::from_utf8(&bytes) {
    Ok(text) => text.to_string(),
    Err(_) => decode_charset(&bytes, "windows-1252"),
  };
  let raw_messages = split_mbox_messages(&text);
  if raw_messages.is_empty() {
    return Err(ExtError::Failed("no messages in mbox".into()));
  }
  let limit = 500;
  let mut out = String::new();
  let mut attachments = Vec::new();
  for (index, raw) in raw_messages.iter().take(limit).enumerate() {
    let message = unescape_mboxrd(raw);
    let message_bytes = message.as_bytes();
    let (raw_headers, body) = split_headers_body(message_bytes);
    let headers = parse_headers(raw_headers);
    let subject = decode_header(header_value(&headers, "subject").unwrap_or(""));
    let from = decode_header(header_value(&headers, "from").unwrap_or(""));
    let to = decode_header(header_value(&headers, "to").unwrap_or(""));
    let date = decode_header(header_value(&headers, "date").unwrap_or(""));
    let body_text = email_body(&headers, body, 0).unwrap_or_default();
    let subject = if subject.trim().is_empty() {
      "(no subject)"
    } else {
      subject.trim()
    };
    let date = if date.trim().is_empty() {
      "(no date)"
    } else {
      date.trim()
    };
    out.push_str(&format!(
      "## Message {} — {subject} — {date}\n\n",
      index + 1
    ));
    if !from.trim().is_empty() {
      out.push_str(&format!("- From: {}\n", from.trim()));
    }
    if !to.trim().is_empty() {
      out.push_str(&format!("- To: {}\n", to.trim()));
    }
    out.push('\n');
    out.push_str(body_text.trim());
    out.push_str("\n\n");
    collect_eml_attachments(&headers, body, 0, &mut attachments);
  }
  if raw_messages.len() > limit {
    out.push_str(&format!(
      "… truncated at {limit} messages ({} total)\n",
      raw_messages.len()
    ));
  }
  Ok((out, attachments))
}

fn split_mbox_messages(text: &str) -> Vec<String> {
  let mut messages = Vec::new();
  let mut current = String::new();
  let mut started = false;
  for line in text.split_inclusive('\n') {
    let separator = line.starts_with("From ") && !line.starts_with("From:");
    if separator {
      if started && !current.trim().is_empty() {
        messages.push(std::mem::take(&mut current));
      }
      started = true;
      continue;
    }
    if started {
      current.push_str(line);
    }
  }
  if started && !current.trim().is_empty() {
    messages.push(current);
  }
  if messages.is_empty() && !text.trim().is_empty() {
    messages.push(text.to_string());
  }
  messages
}

fn unescape_mboxrd(message: &str) -> String {
  let mut out = String::with_capacity(message.len());
  for line in message.split_inclusive('\n') {
    if let Some(rest) = line.strip_prefix(">From ") {
      out.push_str("From ");
      out.push_str(rest);
    } else {
      out.push_str(line);
    }
  }
  out
}

fn utf16_le(bytes: &[u8]) -> String {
  let units: Vec<u16> = bytes
    .as_chunks::<2>()
    .0
    .iter()
    .map(|pair| u16::from_le_bytes(*pair))
    .take_while(|unit| *unit != 0)
    .collect();
  String::from_utf16_lossy(&units)
}

fn msg_stream(compound: &mut cfb::CompoundFile<std::fs::File>, tag: &str) -> Option<Vec<u8>> {
  for suffix in ["001F", "001E"] {
    let name = format!("/__substg1.0_{tag}{suffix}");
    if let Ok(mut stream) = compound.open_stream(&name) {
      let mut bytes = Vec::new();
      if stream.read_to_end(&mut bytes).is_ok() {
        return Some(bytes);
      }
    }
  }
  None
}

fn msg_text(compound: &mut cfb::CompoundFile<std::fs::File>, tag: &str) -> String {
  let Some(bytes) = msg_stream(compound, tag) else {
    return String::new();
  };
  let unicode = compound
    .open_stream(format!("/__substg1.0_{tag}001F"))
    .is_ok();
  if unicode {
    utf16_le(&bytes)
  } else {
    decode_charset(&bytes, "windows-1252")
  }
}

fn outlook_msg_parts(path: &Path) -> Result<(String, Vec<EmailAttachment>), ExtError> {
  let file =
    std::fs::File::open(path).map_err(|error| ExtError::Failed(format!("open msg: {error}")))?;
  let mut compound = cfb::CompoundFile::open(file)
    .map_err(|error| ExtError::Failed(format!("read msg compound file: {error}")))?;
  let subject = msg_text(&mut compound, "0037");
  let sender = msg_text(&mut compound, "0C1A");
  let sender_email = msg_text(&mut compound, "0C1F");
  let to = msg_text(&mut compound, "0E04");
  let mut body = msg_text(&mut compound, "1000");
  if body.trim().is_empty() {
    let html = msg_text(&mut compound, "1013");
    if !html.trim().is_empty() {
      body = html_to_text(&html);
    }
  }
  let from = if sender_email.is_empty() {
    sender
  } else if sender.is_empty() {
    sender_email
  } else {
    format!("{sender} <{sender_email}>")
  };
  let date = msg_stream(&mut compound, "0039")
    .filter(|bytes| bytes.len() >= 8)
    .map(|bytes| {
      let ticks = u64::from_le_bytes(bytes[..8].try_into().unwrap());
      let seconds = (ticks / 10_000_000) as i64 - 11_644_473_600;
      chrono::DateTime::from_timestamp(seconds, 0)
        .map(|value| value.to_rfc3339())
        .unwrap_or_default()
    })
    .unwrap_or_default();
  let attachments = collect_msg_attachments(&mut compound);
  Ok((
    email_markdown(&subject, &from, &to, &date, &body),
    attachments,
  ))
}

#[cfg(test)]
fn outlook_msg(path: &Path) -> Result<String, ExtError> {
  outlook_msg_parts(path).map(|(text, _)| text)
}

/// MSG 附件（v0.9.5 件 ⑫）：附件属性存于 `__attach_version1.0_#…` 存储里。
/// 名字优先级 3707（长名）> 370E > 3001（显示名）> 3704（短名）；大小 0E20。
fn collect_msg_attachments(
  compound: &mut cfb::CompoundFile<std::fs::File>,
) -> Vec<EmailAttachment> {
  use std::collections::BTreeMap;
  struct Group {
    name: Option<(u8, String)>,
    size: Option<String>,
    data: Option<String>,
  }
  let paths: Vec<String> = compound
    .walk()
    .filter(|entry| entry.is_stream())
    .map(|entry| entry.path().to_string_lossy().into_owned())
    .collect();
  let mut groups: BTreeMap<String, Group> = BTreeMap::new();
  for path in &paths {
    let name = path.rsplit('/').next().unwrap_or("");
    if !name.starts_with("__substg1.0_") || name.len() < 20 {
      continue;
    }
    let tag = &name[12..16];
    let parent = path
      .rsplit_once('/')
      .map(|(head, _)| head)
      .unwrap_or("")
      .to_string();
    let group = groups.entry(parent).or_insert(Group {
      name: None,
      size: None,
      data: None,
    });
    let priority = match tag {
      "3707" => Some(0),
      "370E" => Some(1),
      "3001" => Some(2),
      "3704" => Some(3),
      _ => None,
    };
    if let Some(priority) = priority
      && group
        .name
        .as_ref()
        .is_none_or(|(existing, _)| priority < *existing)
    {
      group.name = Some((priority, path.clone()));
    }
    if tag.eq_ignore_ascii_case("0E20") {
      group.size = Some(path.clone());
    }
    // 附件字节（v0.9.23 ⑫-1）：PT_BINARY 3701 流（…37010102）。
    if tag.eq_ignore_ascii_case("3701") && name.ends_with("0102") {
      group.data = Some(path.clone());
    }
  }
  let mut out: Vec<EmailAttachment> = Vec::new();
  for group in groups.into_values() {
    if out.len() >= 50 {
      break;
    }
    let Some((_, name_path)) = group.name else {
      continue;
    };
    let name = msg_text_path(compound, &name_path);
    if name.trim().is_empty() {
      continue;
    }
    let size = group
      .size
      .as_deref()
      .and_then(|path| msg_stream_path(compound, path))
      .map(|bytes| {
        if bytes.len() >= 8 {
          u64::from_le_bytes(bytes[..8].try_into().unwrap())
        } else if bytes.len() >= 4 {
          u32::from_le_bytes(bytes[..4].try_into().unwrap()) as u64
        } else {
          0
        }
      })
      .unwrap_or(0);
    let data = group
      .data
      .as_deref()
      .and_then(|path| msg_stream_path(compound, path))
      .unwrap_or_default();
    let size = if size > 0 { size } else { data.len() as u64 };
    out.push(EmailAttachment {
      name: name.trim().to_string(),
      size,
      path: None,
      data,
    });
  }
  out
}

fn msg_stream_path(compound: &mut cfb::CompoundFile<std::fs::File>, path: &str) -> Option<Vec<u8>> {
  let mut stream = compound.open_stream(path).ok()?;
  let mut bytes = Vec::new();
  stream.read_to_end(&mut bytes).ok()?;
  Some(bytes)
}

fn msg_text_path(compound: &mut cfb::CompoundFile<std::fs::File>, path: &str) -> String {
  let Some(bytes) = msg_stream_path(compound, path) else {
    return String::new();
  };
  if path.ends_with("001F") {
    utf16_le(&bytes)
  } else {
    decode_charset(&bytes, "windows-1252")
  }
}

#[cfg(test)]
mod tests {
  use super::*;
  use std::io::Write;

  fn write_zip(path: &Path, entries: &[(&str, &str)]) {
    let file = std::fs::File::create(path).expect("create zip");
    let mut writer = zip::ZipWriter::new(file);
    for (name, body) in entries {
      writer
        .start_file(*name, zip::write::SimpleFileOptions::default())
        .expect("start file");
      writer.write_all(body.as_bytes()).expect("write entry");
    }
    writer.finish().expect("finish zip");
  }

  #[test]
  fn docx_keeps_headings_paragraphs_tables_and_comments() {
    let root = std::env::temp_dir().join(format!("desire-docx-{}", std::process::id()));
    std::fs::create_dir_all(&root).expect("temp dir");
    let path = root.join("sample.docx");
    let document = r#"<?xml version="1.0" encoding="UTF-8"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"
 xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><w:body>
<w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>标题一</w:t></w:r></w:p>
<w:p><w:r><w:t>第一段</w:t></w:r><w:r><w:t xml:space="preserve"> 续写</w:t></w:r></w:p>
<w:p><w:r><w:t>见 </w:t></w:r><w:hyperlink r:id="rId9"><w:r><w:t>文档</w:t></w:r></w:hyperlink><w:r><w:t>。</w:t></w:r></w:p>
<w:tbl><w:tr><w:tc><w:p><w:r><w:t>甲</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>乙</w:t></w:r></w:p></w:tc></w:tr>
<w:tr><w:tc><w:p><w:r><w:t>1</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>2</w:t></w:r></w:p></w:tc></w:tr></w:tbl>
<w:p><w:r><w:t>末尾段落</w:t></w:r></w:p>
</w:body></w:document>"#;
    let comments = r#"<?xml version="1.0" encoding="UTF-8"?>
<w:comments xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
<w:comment w:author="审阅人"><w:p><w:r><w:t>这里要改</w:t></w:r></w:p></w:comment>
</w:comments>"#;
    let rels = r#"<?xml version="1.0" encoding="UTF-8"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId9" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink"
 Target="https://example.com/a?x=1&amp;y=2" TargetMode="External"/>
</Relationships>"#;
    let footnotes = r#"<?xml version="1.0" encoding="UTF-8"?>
<w:footnotes xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
<w:footnote w:type="separator" w:id="0"><w:p><w:r><w:t>分隔</w:t></w:r></w:p></w:footnote>
<w:footnote w:id="1"><w:p><w:r><w:t>脚注一</w:t></w:r></w:p></w:footnote>
</w:footnotes>"#;
    let endnotes = r#"<?xml version="1.0" encoding="UTF-8"?>
<w:endnotes xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
<w:endnote w:id="1"><w:p><w:r><w:t>尾注一</w:t></w:r></w:p></w:endnote>
</w:endnotes>"#;
    let header1 = r#"<?xml version="1.0" encoding="UTF-8"?>
<w:hdr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
<w:p><w:r><w:t>机密页眉</w:t></w:r></w:p>
</w:hdr>"#;
    let header2 = r#"<?xml version="1.0" encoding="UTF-8"?>
<w:hdr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
<w:p><w:r><w:t>第二页眉</w:t></w:r></w:p>
</w:hdr>"#;
    let header3 = r#"<?xml version="1.0" encoding="UTF-8"?>
<w:hdr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
<w:p></w:p>
</w:hdr>"#;
    let footer1 = r#"<?xml version="1.0" encoding="UTF-8"?>
<w:ftr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
<w:p><w:r><w:t>页脚一</w:t></w:r></w:p>
</w:ftr>"#;
    write_zip(
      &path,
      &[
        ("word/document.xml", document),
        ("word/comments.xml", comments),
        ("word/_rels/document.xml.rels", rels),
        ("word/footnotes.xml", footnotes),
        ("word/endnotes.xml", endnotes),
        ("word/header2.xml", header2),
        ("word/header1.xml", header1),
        ("word/header3.xml", header3),
        ("word/footer1.xml", footer1),
      ],
    );
    let text = docx(&path).expect("docx");
    assert!(text.contains("# 标题一"), "{text}");
    assert!(text.contains("第一段 续写"), "{text}");
    assert!(text.contains("| 甲 | 乙 |"), "{text}");
    assert!(text.contains("末尾段落"), "{text}");
    assert!(text.contains("审阅人: 这里要改"), "{text}");
    assert!(
      text.contains("[文档](https://example.com/a?x=1&y=2)"),
      "{text}"
    );
    assert!(text.contains("## Footnotes"), "{text}");
    assert!(text.contains("[1] 脚注一"), "{text}");
    assert!(!text.contains("分隔"), "{text}");
    assert!(text.contains("## Endnotes"), "{text}");
    assert!(text.contains("[1] 尾注一"), "{text}");
    // v0.9.7 可选轨道 ⑫：页眉/页脚按数字排序、空 part 跳过。
    assert!(text.contains("## Headers"), "{text}");
    assert!(text.contains("[header1] 机密页眉"), "{text}");
    assert!(text.contains("[header2] 第二页眉"), "{text}");
    assert!(!text.contains("[header3]"), "{text}");
    assert!(
      text.find("[header1]").unwrap() < text.find("[header2]").unwrap(),
      "{text}"
    );
    assert!(text.contains("## Footers"), "{text}");
    assert!(text.contains("[footer1] 页脚一"), "{text}");
    let _ = std::fs::remove_dir_all(&root);
  }

  #[test]
  fn pptx_lists_slides_tables_and_notes() {
    let root = std::env::temp_dir().join(format!("desire-pptx-{}", std::process::id()));
    std::fs::create_dir_all(&root).expect("temp dir");
    let path = root.join("sample.pptx");
    let slide = r#"<?xml version="1.0" encoding="UTF-8"?>
<p:sld xmlns:p="p" xmlns:a="a"><p:cSld><p:spTree>
<p:sp><p:txBody><a:p><a:r><a:t>第一张标题</a:t></a:r></a:p><a:p><a:r><a:t>要点一</a:t></a:r></a:p></p:txBody></p:sp>
<p:graphicFrame><a:graphic><a:graphicData><a:tbl><a:tr><a:tc><a:txBody><a:p><a:r><a:t>格</a:t></a:r></a:p></a:txBody></a:tc></a:tr></a:tbl></a:graphicData></a:graphic></p:graphicFrame>
</p:spTree></p:cSld></p:sld>"#;
    let rels = r#"<?xml version="1.0" encoding="UTF-8"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/notesSlide" Target="../notesSlides/notesSlide7.xml"/>
</Relationships>"#;
    let notes = r#"<?xml version="1.0" encoding="UTF-8"?>
<p:sld xmlns:p="p" xmlns:a="a"><p:cSld><p:spTree><p:sp><p:txBody><a:p><a:r><a:t>讲稿备注</a:t></a:r></a:p></p:txBody></p:sp></p:spTree></p:cSld></p:sld>"#;
    write_zip(
      &path,
      &[
        ("ppt/slides/slide1.xml", slide),
        ("ppt/slides/_rels/slide1.xml.rels", rels),
        ("ppt/notesSlides/notesSlide7.xml", notes),
      ],
    );
    let (text, count) = pptx(&path, 60, true).expect("pptx");
    assert_eq!(count, 1);
    assert!(text.contains("## Slide 1"), "{text}");
    assert!(text.contains("第一张标题"), "{text}");
    assert!(text.contains("| 格 |"), "{text}");
    assert!(text.contains("Notes: 讲稿备注"), "{text}");
    let _ = std::fs::remove_dir_all(&root);
  }

  #[test]
  fn csv_and_tsv_render_markdown_tables() {
    let root = std::env::temp_dir().join(format!("desire-csv-{}", std::process::id()));
    std::fs::create_dir_all(&root).expect("temp dir");
    let csv = root.join("a.csv");
    std::fs::write(&csv, "name,note\n张三,\"含,逗号\"\n李四,普通\n").expect("write csv");
    let text = table(&csv, 200, 40).expect("csv");
    assert!(text.contains("| name | note |"), "{text}");
    assert!(text.contains("| 张三 | 含,逗号 |"), "{text}");
    let tsv = root.join("b.tsv");
    std::fs::write(&tsv, "a\tb\n1\t2\n").expect("write tsv");
    let text = table(&tsv, 200, 40).expect("tsv");
    assert!(text.contains("| a | b |"), "{text}");
    let _ = std::fs::remove_dir_all(&root);
  }

  #[test]
  fn gb18030_csv_is_decoded() {
    let root = std::env::temp_dir().join(format!("desire-gb-{}", std::process::id()));
    std::fs::create_dir_all(&root).expect("temp dir");
    let path = root.join("gb.csv");
    let (bytes, _, _) = encoding_rs::GB18030.encode("姓名,城市\n张三,北京\n");
    std::fs::write(&path, bytes.as_ref()).expect("write");
    let text = table(&path, 200, 40).expect("gb csv");
    assert!(text.contains("| 姓名 | 城市 |"), "{text}");
    assert!(text.contains("张三"), "{text}");
    let _ = std::fs::remove_dir_all(&root);
  }

  #[test]
  fn excel_dates_use_the_1900_system() {
    assert_eq!(excel_datetime(45_292.0), "2024-01-01");
    assert_eq!(excel_datetime(45_292.5), "2024-01-01 12:00:00");
  }

  #[test]
  fn markdown_cells_escape_pipes_and_newlines() {
    assert_eq!(md_cell("a|b\nc"), "a\\|b c");
    assert_eq!(
      md_table(&[vec!["x".into(), "y".into()], vec!["1".into(), "2".into()]]),
      "| x | y |\n| --- | --- |\n| 1 | 2 |\n"
    );
  }

  #[test]
  fn truncation_counts_characters() {
    let (text, truncated) = truncate_chars("中文中文", 2);
    assert_eq!(text, "中文");
    assert!(truncated);
  }
}

#[cfg(test)]
mod odt_epub_tests {
  use super::*;
  use std::io::Write;

  fn write_zip(files: &[(&str, &str)]) -> std::path::PathBuf {
    static COUNTER: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
    let sequence = COUNTER.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
    let path = std::env::temp_dir().join(format!(
      "desire-extract-test-{}-{}-{sequence}.zip",
      std::process::id(),
      std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_nanos()
    ));
    let file = std::fs::File::create(&path).unwrap();
    let mut writer = zip::ZipWriter::new(file);
    for (name, body) in files {
      writer
        .start_file(*name, zip::write::SimpleFileOptions::default())
        .unwrap();
      writer.write_all(body.as_bytes()).unwrap();
    }
    writer.finish().unwrap();
    path
  }

  #[test]
  fn odt_extracts_paragraphs_headings_and_table_cells() {
    let path = write_zip(&[(
      "content.xml",
      r#"<?xml version="1.0" encoding="UTF-8"?>
<office:document-content xmlns:office="urn:oasis" xmlns:text="urn:oasis:text" xmlns:table="urn:oasis:table">
  <office:body><office:text>
    <text:h text:outline-level="1">季度报告</text:h>
    <text:p>第一段 <text:s/>续写</text:p>
    <table:table><table:table-row>
      <table:table-cell><text:p>名称</text:p></table:table-cell>
      <table:table-cell><text:p>数值</text:p></table:table-cell>
    </table:table-row><table:table-row>
      <table:table-cell><text:p>收入</text:p></table:table-cell>
      <table:table-cell><text:p>42</text:p></table:table-cell>
    </table:table-row></table:table>
  </office:text></office:body>
</office:document-content>"#,
    )]);
    let text = odt(&path).unwrap();
    let _ = std::fs::remove_file(&path);
    assert!(text.contains("季度报告"), "{text}");
    assert!(text.contains("第一段 续写"), "{text}");
    assert!(text.contains("名称 | 数值"), "{text}");
    assert!(text.contains("收入 | 42"), "{text}");
  }

  #[test]
  fn epub_follows_spine_order_and_skips_scripts() {
    let path = write_zip(&[
      (
        "META-INF/container.xml",
        r#"<?xml version="1.0"?>
<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0">
 <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
</container>"#,
      ),
      (
        "OEBPS/content.opf",
        r#"<?xml version="1.0"?>
<package xmlns="http://www.idpf.org/2007/opf" version="2.0">
 <manifest>
  <item id="ch1" href="text/ch1.xhtml" media-type="application/xhtml+xml"/>
  <item id="ch2" href="text/ch2.xhtml" media-type="application/xhtml+xml"/>
  <item id="css" href="style.css" media-type="text/css"/>
 </manifest>
 <spine><itemref idref="ch2"/><itemref idref="ch1"/></spine>
</package>"#,
      ),
      (
        "OEBPS/text/ch1.xhtml",
        r#"<html><body><h2>第一章</h2><p>alpha</p><script>ignore()</script></body></html>"#,
      ),
      (
        "OEBPS/text/ch2.xhtml",
        r#"<html><body><h2>第二章</h2><p>beta</p><ul><li>item one</li><li>item two</li></ul></body></html>"#,
      ),
    ]);
    let text = epub(&path).unwrap();
    let _ = std::fs::remove_file(&path);
    let second = text.find("第二章").expect("chapter 2");
    let first = text.find("第一章").expect("chapter 1");
    assert!(second < first, "spine order should win: {text}");
    assert!(text.contains("## 第二章"), "{text}");
    assert!(text.contains("beta"), "{text}");
    assert!(text.contains("- item one"), "{text}");
    assert!(!text.contains("ignore()"), "{text}");
  }

  #[test]
  fn resolve_href_normalizes_dot_segments() {
    assert_eq!(
      resolve_href("OEBPS", "text/ch1.xhtml"),
      "OEBPS/text/ch1.xhtml"
    );
    assert_eq!(
      resolve_href("OEBPS/text", "../images/a.png"),
      "OEBPS/images/a.png"
    );
    assert_eq!(resolve_href("", "ch.xhtml"), "ch.xhtml");
  }
}

#[cfg(test)]
mod email_tests {
  use super::*;
  use std::io::Write;

  fn temp_path(extension: &str) -> std::path::PathBuf {
    // 并行测试共用 /tmp；只用纳秒时间戳在 macOS 上仍可能撞名（两个 EML 用例
    // 互相覆盖 fixture，v0.9.9 发版闸门实际踩到）。加上进程内原子序号。
    static COUNTER: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
    let sequence = COUNTER.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
    std::env::temp_dir().join(format!(
      "desire-email-test-{}-{}-{sequence}.{extension}",
      std::process::id(),
      std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_nanos()
    ))
  }

  #[test]
  fn eml_extracts_folded_encoded_headers_and_plain_body() {
    let path = temp_path("eml");
    let raw = "Subject: =?utf-8?B?5a2j5bqm5oql5ZGKLg==?=\r\n\
From: =?utf-8?Q?Ada_Lovelace?= <ada@example.com>\r\n\
To: bob@example.com\r\n\
Date: Tue, 8 Dec 2026 10:00:00 +0800\r\n\
MIME-Version: 1.0\r\n\
Content-Type: multipart/alternative; boundary=\"b1\"\r\n\
\r\n\
--b1\r\n\
Content-Type: text/plain; charset=utf-8\r\n\
Content-Transfer-Encoding: base64\r\n\
\r\n\
5L2g5aW977yM6L+Z5piv5q2j5paH44CC\r\n\
--b1\r\n\
Content-Type: text/html; charset=utf-8\r\n\
\r\n\
<p>HTML <b>body</b> ignored</p>\r\n\
--b1--\r\n";
    std::fs::write(&path, raw).unwrap();
    let text = eml(&path).unwrap();
    assert!(text.contains("# 季度报告"), "{text}");
    assert!(text.contains("Ada Lovelace <ada@example.com>"), "{text}");
    assert!(text.contains("你好，这是正文。"), "{text}");
    assert!(!text.contains("HTML body ignored"), "{text}");
    let _ = std::fs::remove_file(&path);
  }

  #[test]
  fn eml_falls_back_to_html_without_plain_part() {
    let path = temp_path("eml");
    let raw = "Subject: HTML only\r\nContent-Type: text/html; charset=utf-8\r\n\r\n\
<html><body><p>First&nbsp;line</p><p>Second</p></body></html>";
    std::fs::write(&path, raw).unwrap();
    let text = eml(&path).unwrap();
    assert!(text.contains("First line\nSecond"), "{text}");
    let _ = std::fs::remove_file(&path);
  }

  #[test]
  fn mbox_splits_messages_and_unescapes() {
    let path = temp_path("mbox");
    let raw = "From alice@example.com Sat Jan  1 00:00:00 2022\n\
Subject: First\n\
From: Alice <alice@example.com>\n\
To: Bob <bob@example.com>\n\
Date: Sat, 1 Jan 2022 00:00:00 +0000\n\
\n\
hello one\n\
>From escaped line\n\
\n\
From bob@example.com Sat Jan  1 00:01:00 2022\n\
Subject: Second\n\
From: Bob <bob@example.com>\n\
Date: Sat, 1 Jan 2022 00:01:00 +0000\n\
MIME-Version: 1.0\n\
Content-Type: multipart/mixed; boundary=\"mix\"\n\
\n\
--mix\n\
Content-Type: text/plain; charset=utf-8\n\
\n\
hello two\n\
--mix\n\
Content-Type: application/pdf; name=\"report.pdf\"\n\
Content-Disposition: attachment; filename=\"report.pdf\"\n\
Content-Transfer-Encoding: base64\n\
\n\
SEVMTE8=\n\
--mix--\n";
    std::fs::write(&path, raw).unwrap();
    let (text, attachments) = mbox_parts(&path).unwrap();
    assert!(text.contains("## Message 1 — First"), "{text}");
    assert!(text.contains("## Message 2 — Second"), "{text}");
    assert!(text.contains("hello one"), "{text}");
    assert!(text.contains("hello two"), "{text}");
    assert!(text.contains("From escaped line"), "{text}");
    assert_eq!(attachments.len(), 1, "{attachments:?}");
    assert_eq!(attachments[0].name, "report.pdf");
    let _ = std::fs::remove_file(&path);
  }

  #[test]
  fn eml_lists_attachments_names_and_sizes() {
    let path = temp_path("eml");
    let raw = "Subject: Files\r\n\
MIME-Version: 1.0\r\n\
Content-Type: multipart/mixed; boundary=\"mix\"\r\n\
\r\n\
--mix\r\n\
Content-Type: text/plain; charset=utf-8\r\n\
\r\n\
hello\r\n\
--mix\r\n\
Content-Type: application/pdf; name=\"fallback.pdf\"\r\n\
Content-Disposition: attachment; filename=\"report.pdf\"\r\n\
Content-Transfer-Encoding: base64\r\n\
\r\n\
SEVMTE8=\r\n\
--mix\r\n\
Content-Type: text/plain\r\n\
Content-Disposition: attachment; filename*=UTF-8''%E6%8A%A5%E5%91%8A.txt\r\n\
Content-Transfer-Encoding: quoted-printable\r\n\
\r\n\
abc=0Adef\r\n\
--mix--\r\n";
    std::fs::write(&path, raw).unwrap();
    let (text, attachments) = eml_parts(&path).unwrap();
    assert!(text.contains("hello"), "{text}");
    assert_eq!(attachments.len(), 2, "{attachments:?}");
    assert_eq!(attachments[0].name, "report.pdf");
    assert_eq!(attachments[0].size, 5);
    assert_eq!(attachments[1].name, "报告.txt");
    assert_eq!(attachments[1].size, 7);
    let _ = std::fs::remove_file(&path);
  }

  #[test]
  fn msg_extracts_unicode_streams() {
    let path = temp_path("msg");
    {
      let mut compound = cfb::create(&path).unwrap();
      compound
        .create_storage("/__attach_version1.0_#00000000")
        .unwrap();
      {
        let mut write = |name: &str, value: &str| {
          let mut stream = compound.create_stream(name).unwrap();
          let mut bytes: Vec<u8> = value
            .encode_utf16()
            .flat_map(|unit| unit.to_le_bytes())
            .collect();
          bytes.extend_from_slice(&[0, 0]);
          stream.write_all(&bytes).unwrap();
        };
        write("/__substg1.0_0037001F", "Outlook subject");
        write("/__substg1.0_0C1A001F", "Alice");
        write("/__substg1.0_0C1F001F", "alice@example.com");
        write("/__substg1.0_0E04001F", "bob@example.com");
        write("/__substg1.0_1000001F", "Body line one\r\nBody line two");
        write(
          "/__attach_version1.0_#00000000/__substg1.0_3707001F",
          "quarterly.xlsx",
        );
      }
      {
        let mut size = compound
          .create_stream("/__attach_version1.0_#00000000/__substg1.0_0E200003")
          .unwrap();
        size.write_all(&42u32.to_le_bytes()).unwrap();
      }
    }
    let text = outlook_msg(&path).unwrap();
    assert!(text.contains("# Outlook subject"), "{text}");
    assert!(text.contains("Alice <alice@example.com>"), "{text}");
    assert!(text.contains("bob@example.com"), "{text}");
    assert!(text.contains("Body line one\nBody line two"), "{text}");
    let (_, attachments) = outlook_msg_parts(&path).unwrap();
    assert_eq!(attachments.len(), 1, "{attachments:?}");
    assert_eq!(attachments[0].name, "quarterly.xlsx");
    assert_eq!(attachments[0].size, 42);
    let _ = std::fs::remove_file(&path);
  }
  #[test]
  fn html_and_mhtml_files() {
    let dir = std::env::temp_dir().join(format!("desire-extract-html-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let html_path = dir.join("page.html");
    std::fs::write(
      &html_path,
      "<html><head><title>Local</title></head><body><h1>Head</h1><p>See <a href=\"/x\">link</a></p></body></html>",
    )
    .unwrap();
    let text = html_document(&html_path).unwrap();
    assert!(text.starts_with("# Local"), "{text}");
    assert!(text.contains("# Head"), "{text}");
    assert!(text.contains("[link](/x)"), "{text}");

    let mhtml_path = dir.join("saved.mhtml");
    std::fs::write(
      &mhtml_path,
      "MIME-Version: 1.0\r\nContent-Type: multipart/related; boundary=\"BOUND\"\r\n\r\n--BOUND\r\nContent-Type: text/html; charset=utf-8\r\nContent-Transfer-Encoding: quoted-printable\r\n\r\n<html><head><title>Saved</title></head><body><h1>Title</h1><p>Hello =E4=B8=96=E7=95=8C</p></body></html>\r\n--BOUND--\r\n",
    )
    .unwrap();
    let text = mhtml_document(&mhtml_path).unwrap();
    assert!(text.starts_with("# Saved"), "{text}");
    assert!(text.contains("# Title"), "{text}");
    assert!(text.contains("Hello 世界"), "{text}");
    let _ = std::fs::remove_dir_all(&dir);
  }

  #[test]
  fn emlx_extracts_body_and_attachments() {
    let path = temp_path("emlx");
    let message = attachment_eml().replacen("Subject: files", "Subject: Emlx Report", 1);
    let emlx = format!(
      "{}\n{}{}",
      message.len(),
      message,
      "<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>flags</key><integer>1</integer></dict></plist>"
    );
    std::fs::write(&path, emlx).unwrap();
    let (text, attachments) = emlx_parts(&path).unwrap();
    assert!(text.contains("# Emlx Report"), "{text}");
    assert!(text.contains("body"), "{text}");
    assert!(!attachments.is_empty(), "{attachments:?}");
    let _ = std::fs::remove_file(&path);
  }

  fn attachment_eml() -> &'static str {
    "From: a@example.com\nSubject: files\nMIME-Version: 1.0\nContent-Type: multipart/mixed; boundary=\"b\"\n\n--b\nContent-Type: text/plain; charset=utf-8\n\nbody\n--b\nContent-Type: application/octet-stream; name=\"report.txt\"\nContent-Disposition: attachment; filename=\"../evil/report.txt\"\nContent-Transfer-Encoding: base64\n\naGVsbG8gYXR0YWNobWVudCE=\n--b\nContent-Type: text/plain; name=\"report.txt\"\nContent-Disposition: attachment; filename=\"report.txt\"\n\nsecond file\n--b--\n"
  }

  #[test]
  fn attachments_dir_writes_sanitized_unique_files_without_overwrite() {
    let root = std::env::temp_dir().join(format!("desire-extract-attach-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&root);
    std::fs::create_dir_all(&root).unwrap();
    let mail = root.join("mail.eml");
    std::fs::write(&mail, attachment_eml()).unwrap();
    let dir = root.join("out");
    let (_, mut attachments) = eml_parts(&mail).unwrap();
    assert_eq!(attachments.len(), 2);
    assert!(attachments[0].path.is_none());
    write_email_attachments(&dir, &mut attachments).unwrap();
    let first = PathBuf::from(attachments[0].path.clone().unwrap());
    assert_eq!(first.file_name().unwrap().to_str().unwrap(), "report.txt");
    assert_eq!(std::fs::read(&first).unwrap(), b"hello attachment!");
    let second = PathBuf::from(attachments[1].path.clone().unwrap());
    assert_eq!(
      second.file_name().unwrap().to_str().unwrap(),
      "report-1.txt"
    );
    assert_eq!(std::fs::read(&second).unwrap(), b"second file");
    // 第二次落盘：既有文件不覆盖，追加 -2 / -3。
    let (_, mut again) = eml_parts(&mail).unwrap();
    write_email_attachments(&dir, &mut again).unwrap();
    let again_first = PathBuf::from(again[0].path.clone().unwrap());
    assert_eq!(
      again_first.file_name().unwrap().to_str().unwrap(),
      "report-2.txt"
    );
    assert_eq!(std::fs::read(&first).unwrap(), b"hello attachment!");
    let _ = std::fs::remove_dir_all(&root);
  }

  #[test]
  fn attachment_name_sanitization_rejects_traversal_and_controls() {
    assert_eq!(sanitize_attachment_name("../../etc/passwd", 0), "passwd");
    assert_eq!(
      sanitize_attachment_name("bad\u{0007}name\n.txt", 0),
      "badname.txt"
    );
    assert_eq!(sanitize_attachment_name("..", 4), "attachment-5");
    assert_eq!(sanitize_attachment_name("a:b.txt", 0), "ab.txt");
    assert_eq!(sanitize_attachment_name("...", 1), "attachment-2");
    let long = "x".repeat(300);
    assert_eq!(sanitize_attachment_name(&long, 0).chars().count(), 120);
  }

  #[test]
  fn attachments_json_omits_path_and_data_without_dir() {
    let root =
      std::env::temp_dir().join(format!("desire-extract-attach-json-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&root);
    std::fs::create_dir_all(&root).unwrap();
    let mail = root.join("mail.eml");
    std::fs::write(&mail, attachment_eml()).unwrap();
    let (_, attachments) = eml_parts(&mail).unwrap();
    let value = serde_json::to_value(&attachments).unwrap();
    assert!(value[0].get("path").is_none());
    assert!(value[0].get("data").is_none());
    assert_eq!(value[0]["name"], "../evil/report.txt");
    assert_eq!(value[0]["size"], 17);
    let _ = std::fs::remove_dir_all(&root);
  }
}

#[cfg(test)]
mod odp_odg_tests {
  use super::*;
  use std::io::Write;

  fn write_zip(files: &[(&str, &str)]) -> std::path::PathBuf {
    static COUNTER: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
    let sequence = COUNTER.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
    let path = std::env::temp_dir().join(format!(
      "desire-extract-odp-test-{}-{}-{sequence}.zip",
      std::process::id(),
      std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_nanos()
    ));
    let file = std::fs::File::create(&path).unwrap();
    let mut writer = zip::ZipWriter::new(file);
    for (name, body) in files {
      writer
        .start_file(*name, zip::write::SimpleFileOptions::default())
        .unwrap();
      writer.write_all(body.as_bytes()).unwrap();
    }
    writer.finish().unwrap();
    path
  }

  #[test]
  fn odp_extracts_slides_and_skips_annotations_and_scripts() {
    let path = write_zip(&[(
      "content.xml",
      r#"<?xml version="1.0" encoding="UTF-8"?>
<office:document-content xmlns:office="urn:oasis" xmlns:text="urn:oasis:text" xmlns:draw="urn:oasis:draw" xmlns:table="urn:oasis:table" xmlns:script="urn:oasis:script">
  <office:body><office:presentation>
    <draw:page draw:name="封面">
      <text:h text:outline-level="1">季度汇报</text:h>
      <text:p>第一页 <text:s/>要点</text:p>
      <office:annotation><text:p>批注不应出现</text:p></office:annotation>
      <script:event-listener script:event-name="dom:click"><script:script>evil()</script:script></script:event-listener>
    </draw:page>
    <draw:page draw:name="数据">
      <text:p>第二页正文</text:p>
      <table:table><table:table-row>
        <table:table-cell><text:p>指标</text:p></table:table-cell>
        <table:table-cell><text:p>42</text:p></table:table-cell>
      </table:table-row></table:table>
    </draw:page>
  </office:presentation></office:body>
</office:document-content>"#,
    )]);
    let (text, slides) = odp(&path).unwrap();
    let _ = std::fs::remove_file(&path);
    assert_eq!(slides, 2, "{text}");
    assert!(text.contains("## Slide 1"), "{text}");
    assert!(text.contains("季度汇报"), "{text}");
    assert!(text.contains("第一页 要点"), "{text}");
    assert!(text.contains("## Slide 2"), "{text}");
    assert!(text.contains("第二页正文"), "{text}");
    assert!(text.contains("指标 | 42"), "{text}");
    assert!(!text.contains("批注不应出现"), "{text}");
    assert!(!text.contains("evil()"), "{text}");
  }

  #[test]
  fn odg_extracts_shape_text_and_skips_styles() {
    let path = write_zip(&[
      (
        "styles.xml",
        r#"<office:document-styles xmlns:text="urn:oasis:text"><text:p>STYLES-SECRET</text:p></office:document-styles>"#,
      ),
      (
        "content.xml",
        r#"<?xml version="1.0" encoding="UTF-8"?>
<office:document-content xmlns:office="urn:oasis" xmlns:text="urn:oasis:text" xmlns:draw="urn:oasis:draw">
  <office:body><office:drawing>
    <draw:page draw:name="Page 1">
      <draw:frame><draw:text-box><text:p>流程图标题</text:p></draw:text-box></draw:frame>
      <draw:frame><draw:text-box><text:p>节点 A → 节点 B</text:p></draw:text-box>
        <office:annotation><text:p>隐藏批注</text:p></office:annotation>
      </draw:frame>
    </draw:page>
  </office:drawing></office:body>
</office:document-content>"#,
      ),
    ]);
    let text = odg(&path).unwrap();
    let _ = std::fs::remove_file(&path);
    assert!(text.contains("流程图标题"), "{text}");
    assert!(text.contains("节点 A → 节点 B"), "{text}");
    assert!(!text.contains("隐藏批注"), "{text}");
    assert!(!text.contains("STYLES-SECRET"), "{text}");
  }
}

#[cfg(test)]
mod xps_tests {
  use super::*;
  use std::io::Write;

  fn write_zip(files: &[(&str, &str)]) -> std::path::PathBuf {
    static COUNTER: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
    let sequence = COUNTER.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
    let path = std::env::temp_dir().join(format!(
      "desire-extract-xps-test-{}-{}-{sequence}.zip",
      std::process::id(),
      std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_nanos()
    ));
    let file = std::fs::File::create(&path).unwrap();
    let mut writer = zip::ZipWriter::new(file);
    for (name, body) in files {
      writer
        .start_file(*name, zip::write::SimpleFileOptions::default())
        .unwrap();
      writer.write_all(body.as_bytes()).unwrap();
    }
    writer.finish().unwrap();
    path
  }

  #[test]
  fn xps_extracts_pages_and_glyphs_in_order() {
    let path = write_zip(&[
      (
        "FixedDocumentSequence.fdseq",
        r#"<FixedDocumentSequence xmlns="http://schemas.microsoft.com/xps/2005/06">
  <DocumentReference Source="/Documents/1/FixedDocument.fdoc"/>
</FixedDocumentSequence>"#,
      ),
      (
        "Documents/1/FixedDocument.fdoc",
        r#"<FixedDocument xmlns="http://schemas.microsoft.com/xps/2005/06">
  <PageContent Source="/Documents/1/Pages/1.fpage"/>
  <PageContent Source="/Documents/1/Pages/2.fpage"/>
</FixedDocument>"#,
      ),
      (
        "Documents/1/Pages/1.fpage",
        r#"<FixedPage xmlns="http://schemas.microsoft.com/xps/2005/06">
  <Glyphs UnicodeString="Quarterly "/><Glyphs UnicodeString="Report"/>
  <Path Data="M0,0"/>
</FixedPage>"#,
      ),
      (
        "Documents/1/Pages/2.fpage",
        r#"<FixedPage xmlns="http://schemas.microsoft.com/xps/2005/06">
  <Glyphs UnicodeString="Page two text"/>
</FixedPage>"#,
      ),
      ("Resources/Script.js", "evil()"),
    ]);
    let (text, pages) = xps(&path).unwrap();
    let _ = std::fs::remove_file(&path);
    assert_eq!(pages, 2, "{text}");
    assert!(text.contains("## Page 1"), "{text}");
    assert!(text.contains("Quarterly Report"), "{text}");
    assert!(text.contains("## Page 2"), "{text}");
    assert!(text.contains("Page two text"), "{text}");
    assert!(!text.contains("evil()"), "{text}");
  }

  #[test]
  fn xps_rejects_missing_or_empty_pages() {
    let missing = write_zip(&[("FixedDocumentSequence.fdseq", "<FixedDocumentSequence/>")]);
    assert!(xps(&missing).is_err());
    let _ = std::fs::remove_file(&missing);
    let no_pages = write_zip(&[
      (
        "FixedDocumentSequence.fdseq",
        r#"<FixedDocumentSequence><DocumentReference Source="/Documents/1/FixedDocument.fdoc"/></FixedDocumentSequence>"#,
      ),
      ("Documents/1/FixedDocument.fdoc", "<FixedDocument/>"),
    ]);
    assert!(xps(&no_pages).is_err());
    let _ = std::fs::remove_file(&no_pages);
  }
}

#[cfg(test)]
mod vsdx_tests {
  use super::*;
  use std::io::Write;

  fn write_zip(files: &[(&str, &str)]) -> std::path::PathBuf {
    static COUNTER: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
    let sequence = COUNTER.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
    let path = std::env::temp_dir().join(format!(
      "desire-extract-vsdx-test-{}-{}-{sequence}.zip",
      std::process::id(),
      std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_nanos()
    ));
    let file = std::fs::File::create(&path).unwrap();
    let mut writer = zip::ZipWriter::new(file);
    for (name, body) in files {
      writer
        .start_file(*name, zip::write::SimpleFileOptions::default())
        .unwrap();
      writer.write_all(body.as_bytes()).unwrap();
    }
    writer.finish().unwrap();
    path
  }

  #[test]
  fn vsdx_extracts_pages_in_order_and_skips_media_vba() {
    let path = write_zip(&[
      (
        "visio/pages/pages.xml",
        r#"<Pages xmlns="http://schemas.microsoft.com/office/visio/2012/main">
  <Page ID="0" NameU="Flow" Name="封面"/>
  <Page ID="1" NameU="Architecture" Name="过程图"/>
</Pages>"#,
      ),
      (
        "visio/pages/page1.xml",
        r#"<PageContents xmlns="http://schemas.microsoft.com/office/visio/2012/main">
  <Shapes><Shape ID="1"><Text>Start &amp; Init</Text></Shape>
  <Shape ID="2"><Text>Next step</Text></Shape></Shapes>
</PageContents>"#,
      ),
      (
        "visio/pages/page2.xml",
        r#"<PageContents><Shapes><Shape ID="3"><Text>Service A</Text></Shape>
  <Shape ID="4"><Text>Service B</Text></Shape></Shapes></PageContents>"#,
      ),
      ("visio/media/image1.png", "MEDIA-SECRET"),
      ("visio/solutions/solution.xml", "<sol>SOLUTION-SECRET</sol>"),
      ("visio/validation.xml", "<val>VALIDATION-SECRET</val>"),
      ("vbaProject.bin", "VBA-SECRET"),
    ]);
    let (text, pages) = vsdx(&path).unwrap();
    let _ = std::fs::remove_file(&path);
    assert_eq!(pages, 2, "{text}");
    assert!(text.contains("## Page 1 — 封面"), "{text}");
    assert!(text.contains("Start & Init"), "{text}");
    let next = text.find("Next step").unwrap();
    let page2 = text.find("## Page 2 — 过程图").unwrap();
    let service_a = text.find("Service A").unwrap();
    let service_b = text.find("Service B").unwrap();
    assert!(
      next < page2 && page2 < service_a && service_a < service_b,
      "{text}"
    );
    assert!(!text.contains("MEDIA-SECRET"), "{text}");
    assert!(!text.contains("SOLUTION-SECRET"), "{text}");
    assert!(!text.contains("VALIDATION-SECRET"), "{text}");
    assert!(!text.contains("VBA-SECRET"), "{text}");
  }

  #[test]
  fn vsdx_normalizes_text_and_handles_formatting_nodes() {
    let path = write_zip(&[
      (
        "visio/pages/pages.xml",
        r#"<Pages><Page ID="0" NameU="Page-1"/></Pages>"#,
      ),
      (
        "visio/pages/page1.xml",
        r#"<PageContents><Shapes>
  <Shape ID="1"><Text>
    Line one &lt;tag&gt;
    <cp IX="0"/>Line two
  </Text></Shape>
  <Shape ID="2"><Text>   </Text></Shape>
</Shapes></PageContents>"#,
      ),
    ]);
    let (text, pages) = vsdx(&path).unwrap();
    let _ = std::fs::remove_file(&path);
    assert_eq!(pages, 1);
    assert!(text.contains("## Page 1"), "{text}");
    assert!(text.contains("Line one <tag>"), "{text}");
    assert!(text.contains("Line two"), "{text}");
    assert!(text.lines().all(|line| line.trim() == line), "{text}");
    assert!(
      text.contains("## Page 1 — Page-1"),
      "NameU fallback: {text}"
    );
  }

  #[test]
  fn vsdx_rejects_bad_packages_or_missing_pages() {
    let missing = write_zip(&[("visio/pages/page1.xml", "<PageContents/>")]);
    assert!(vsdx(&missing).is_err());
    let _ = std::fs::remove_file(&missing);
    let empty = write_zip(&[(
      "visio/pages/pages.xml",
      "<Pages xmlns=\"http://schemas.microsoft.com/office/visio/2012/main\"></Pages>",
    )]);
    assert!(vsdx(&empty).is_err());
    let _ = std::fs::remove_file(&empty);
    let no_page_file = write_zip(&[(
      "visio/pages/pages.xml",
      "<Pages><Page ID=\"0\" Name=\"A\"/></Pages>",
    )]);
    assert!(vsdx(&no_page_file).is_err());
    let _ = std::fs::remove_file(&no_page_file);
  }

  fn write_temp_file(name: &str, bytes: &[u8]) -> std::path::PathBuf {
    let path = std::env::temp_dir().join(format!(
      "desire-extract-{name}-{}-{}.bin",
      std::process::id(),
      std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_nanos()
    ));
    std::fs::write(&path, bytes).unwrap();
    path
  }

  #[test]
  fn fb2_extracts_title_author_sections_and_ignores_binary() {
    let xml = r#"<?xml version="1.0" encoding="UTF-8"?>
<FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0">
<description><title-info>
<book-title>The &amp; Test Book</book-title>
<author><first-name>Alice</first-name><middle-name>Q</middle-name><last-name>Smith</last-name></author>
<annotation><p>ANNOTATION-SECRET</p></annotation>
</title-info></description>
<body>
<section><title><p>Chapter One</p></title>
<p>First paragraph &amp; more.</p><subtitle>Sub line</subtitle>
<section><title><p>Nested Two</p></title><p>Inner &lt;text&gt;.</p></section>
</section>
<section><title><p>Chapter Two</p></title><cite><p>Quoted bit</p></cite></section>
</body>
<binary id="img" content-type="image/png">QkFTRTY0U0VDUkVU</binary>
</FictionBook>"#;
    let path = write_temp_file("fb2", xml.as_bytes());
    let (text, sections) = fb2(&path).unwrap();
    let _ = std::fs::remove_file(&path);
    assert_eq!(sections, 3, "{text}");
    assert!(text.contains("## The & Test Book"), "{text}");
    assert!(text.contains("Author: Alice Q Smith"), "{text}");
    assert!(text.contains("## Chapter One"), "{text}");
    assert!(text.contains("### Nested Two"), "{text}");
    assert!(text.contains("First paragraph & more."), "{text}");
    assert!(text.contains("Inner <text>."), "{text}");
    assert!(text.contains("## Chapter Two"), "{text}");
    assert!(text.contains("Quoted bit"), "{text}");
    assert!(!text.contains("QkFTRTY0U0VDUkVU"), "{text}");
    assert!(!text.contains("ANNOTATION-SECRET"), "{text}");
  }

  #[test]
  fn fb2_decodes_windows_1251_and_utf16() {
    let cyrillic = r#"<?xml version="1.0" encoding="windows-1251"?>
<FictionBook><description><title-info><book-title>Книга &amp; тест</book-title>
<author><first-name>Иван</first-name><last-name>Петров</last-name></author>
</title-info></description><body><section><title><p>Глава</p></title>
<p>Привет мир</p></section></body></FictionBook>"#;
    let (encoded, _, _) = encoding_rs::WINDOWS_1251.encode(cyrillic);
    let path = write_temp_file("fb2-1251", &encoded);
    let (text, sections) = fb2(&path).unwrap();
    let _ = std::fs::remove_file(&path);
    assert_eq!(sections, 1);
    assert!(text.contains("## Книга & тест"), "{text}");
    assert!(text.contains("Author: Иван Петров"), "{text}");
    assert!(text.contains("Привет мир"), "{text}");

    let utf16_text = r#"<?xml version="1.0" encoding="UTF-16"?>
<FictionBook><description><title-info><book-title>UTF16 Book</book-title></title-info></description>
<body><section><title><p>UTF16 Chapter</p></title><p>Body text</p></section></body></FictionBook>"#;
    let mut utf16: Vec<u8> = vec![0xFF, 0xFE];
    for unit in utf16_text.encode_utf16() {
      utf16.extend_from_slice(&unit.to_le_bytes());
    }
    let path = write_temp_file("fb2-utf16", &utf16);
    let (text, sections) = fb2(&path).unwrap();
    let _ = std::fs::remove_file(&path);
    assert_eq!(sections, 1);
    assert!(text.contains("## UTF16 Book"), "{text}");
    assert!(text.contains("## UTF16 Chapter"), "{text}");
    assert!(text.contains("Body text"), "{text}");
  }

  #[test]
  fn fb2_rejects_malformed_xml() {
    let path = write_temp_file("fb2-bad", b"<FictionBook><body><section><p>broken");
    assert!(fb2(&path).is_err());
    let _ = std::fs::remove_file(&path);
    assert!(fb2(Path::new("/nonexistent/desire-fb2-missing.fb2")).is_err());
  }

  #[test]
  fn fodt_extracts_headings_paragraphs_and_skips_binary() {
    let xml = r#"<?xml version="1.0" encoding="UTF-8"?>
<office:document xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
 xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" office:version="1.3">
<office:body><office:text>
<text:h text:outline-level="1">Doc Heading</text:h>
<text:p>First paragraph &amp; <text:span>styled</text:span> tail.</text:p>
<office:binary-data>QkFTRTY0U0VDUkVU</office:binary-data>
<text:p>Second<text:s text:c="2"/>line<text:line-break/>next</text:p>
</office:text></office:body></office:document>"#;
    let path = write_temp_file("fodt", xml.as_bytes());
    let text = fodt(&path).unwrap();
    let _ = std::fs::remove_file(&path);
    assert!(text.contains("Doc Heading"), "{text}");
    assert!(text.contains("First paragraph & styled tail."), "{text}");
    assert!(text.contains("Second  line\nnext"), "{text}");
    assert!(!text.contains("QkFTRTY0U0VDUkVU"), "{text}");
  }

  #[test]
  fn fodp_extracts_pages_and_slide_count() {
    let xml = r#"<?xml version="1.0" encoding="UTF-8"?>
<office:document xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
 xmlns:draw="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0"
 xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" office:version="1.3">
<office:body><office:presentation>
<draw:page draw:name="One"><draw:frame><draw:text-box><text:p>Slide One Text</text:p></draw:text-box></draw:frame></draw:page>
<draw:page draw:name="Two"><draw:frame><draw:text-box><text:p>Slide Two Text</text:p></draw:text-box></draw:frame></draw:page>
</office:presentation></office:body></office:document>"#;
    let path = write_temp_file("fodp", xml.as_bytes());
    let (text, slides) = fodp(&path).unwrap();
    let _ = std::fs::remove_file(&path);
    assert_eq!(slides, 2, "{text}");
    assert!(text.contains("## Slide 1"), "{text}");
    assert!(text.contains("Slide One Text"), "{text}");
    assert!(text.contains("## Slide 2"), "{text}");
    assert!(text.contains("Slide Two Text"), "{text}");
  }

  #[test]
  fn fods_extracts_sheets_rows_and_respects_limits() {
    let xml = r#"<?xml version="1.0" encoding="UTF-8"?>
<office:document xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
 xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0"
 xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" office:version="1.3">
<office:body><office:spreadsheet>
<table:table table:name="Sales">
<table:table-row><table:table-cell><text:p>Item</text:p></table:table-cell><table:table-cell><text:p>Qty</text:p></table:table-cell></table:table-row>
<table:table-row><table:table-cell><text:p>Apples</text:p></table:table-cell><table:table-cell><text:p>12</text:p></table:table-cell></table:table-row>
<table:table-row><table:table-cell table:number-columns-repeated="2"><text:p>X</text:p></table:table-cell></table:table-row>
</table:table>
<table:table table:name="Costs">
<table:table-row><table:table-cell><text:p>Rent</text:p></table:table-cell><table:table-cell><text:p>1000</text:p></table:table-cell></table:table-row>
</table:table>
</office:spreadsheet></office:body></office:document>"#;
    let path = write_temp_file("fods", xml.as_bytes());
    let (text, sheets) = fods(&path, 10, 10).unwrap();
    assert_eq!(sheets.len(), 2, "{text}");
    assert_eq!(sheets[0]["name"], "Sales");
    assert_eq!(sheets[0]["rowsTotal"], 3);
    assert!(text.contains("## Sheet 1 — Sales"), "{text}");
    assert!(text.contains("| Item | Qty |"), "{text}");
    assert!(text.contains("| Apples | 12 |"), "{text}");
    assert!(text.contains("| X | X |"), "{text}");
    assert!(text.contains("## Sheet 2 — Costs"), "{text}");
    assert!(text.contains("| Rent | 1000 |"), "{text}");

    let (limited_text, limited_sheets) = fods(&path, 1, 1).unwrap();
    let _ = std::fs::remove_file(&path);
    assert_eq!(limited_sheets.len(), 2);
    assert_eq!(limited_sheets[0]["rows"].as_array().unwrap().len(), 1);
    assert_eq!(limited_sheets[0]["rows"][0].as_array().unwrap().len(), 1);
    assert!(limited_text.contains("more row(s)"), "{limited_text}");
  }

  #[test]
  fn flat_odf_rejects_non_document_or_malformed_xml() {
    let not_odf = write_temp_file("flat-not-odf", b"<root><x>hi</x></root>");
    assert!(fodt(&not_odf).is_err());
    assert!(fodp(&not_odf).is_err());
    assert!(fods(&not_odf, 10, 10).is_err());
    let _ = std::fs::remove_file(&not_odf);
    let broken = write_temp_file("flat-broken", b"<office:document><office:body>");
    assert!(fodt(&broken).is_err());
    assert!(fods(&broken, 10, 10).is_err());
    let _ = std::fs::remove_file(&broken);
  }
}
