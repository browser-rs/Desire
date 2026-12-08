//! `document`：表格 / 文档 / 演示文稿取文。
//!
//! 现状（2026-12-06）：xlsx / pptx 是 `/usr/bin/unzip -p` + 手写 XML 解析，docx 走
//! `textutil`。这里用成熟库做同一件事：calamine（xlsx/xlsb/xls/ods）+ quick-xml
//! （docx/pptx，含标题、表格、批注、备注）。输出 Markdown，Swift 侧按原格式展示。
//!
//! 只读：不写任何文件。

use std::collections::HashMap;
use std::io::Read;
use std::path::Path;

use desire_ext::{Context, Effect, ExtError, Extension, Spec};
use serde_json::{Value, json};

pub struct Document;

impl Extension for Document {
  fn spec(&self) -> Spec {
    Spec {
      name: "document",
      summary: "Extract text from a spreadsheet (xlsx/xlsb/xls/ods), Word (docx), PowerPoint (pptx), OpenDocument text (odt), EPUB (epub) or CSV/TSV file as Markdown.",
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
    let file = Path::new(path);
    if !file.is_file() {
      return Err(ExtError::Failed(format!("file not found: {path}")));
    }
    let extension = file
      .extension()
      .and_then(|ext| ext.to_str())
      .unwrap_or("")
      .to_ascii_lowercase();
    let (kind, text, sheets, slide_count) = match extension.as_str() {
      "xlsx" | "xlsm" | "xlsb" | "xls" | "ods" => {
        let (text, sheets) = spreadsheet(file, max_rows, max_cols)?;
        ("spreadsheet", text, Some(sheets), 0)
      }
      "docx" => ("docx", docx(file)?, None, 0),
      "pptx" => {
        let (text, count) = pptx(file, max_slides, include_notes)?;
        ("pptx", text, None, count)
      }
      "csv" | "tsv" => ("table", table(file, max_rows, max_cols)?, None, 0),
      "odt" => ("odt", odt(file)?, None, 0),
      "epub" => ("epub", epub(file)?, None, 0),
      other => {
        return Err(ExtError::Usage(format!(
          "unsupported document type '{other}' (xlsx/xlsb/xls/ods, docx, pptx, odt, epub, csv, tsv)"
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
    Ok(result)
  }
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
      return Some(attr.value.to_string());
    }
  }
  None
}

// MARK: - docx

fn docx(path: &Path) -> Result<String, ExtError> {
  let xml = zip_entry(path, "word/document.xml")?;
  let mut out = docx_body(&xml)?;
  if let Ok(comments) = zip_entry(path, "word/comments.xml") {
    let list = docx_comments(&comments);
    if !list.is_empty() {
      out.push_str("\n## Comments\n");
      for (author, text) in list {
        out.push_str(&format!("- {author}: {text}\n"));
      }
    }
  }
  Ok(out)
}

fn docx_body(xml: &str) -> Result<String, ExtError> {
  let mut reader = quick_xml::Reader::from_str(xml);
  reader.config_mut().trim_text(false);
  let mut out = String::new();
  let mut paragraph = String::new();
  let mut in_paragraph = false;
  let mut heading = 0usize;
  let mut in_text = false;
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
        if in_cell {
          cell.push_str(&text);
        } else if in_paragraph {
          paragraph.push_str(&text);
        }
      }
      Ok(quick_xml::events::Event::End(event)) => {
        match local_name(event.name().as_ref()).as_str() {
          "t" => in_text = false,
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
  slides.sort_by_key(|(number, _)| *number);
  let total = slides.len();
  let mut out = String::new();
  for (number, name) in slides.into_iter().take(max_slides) {
    let xml = zip_entry(path, &name)?;
    let body = pptx_slide(&xml);
    out.push_str(&format!("## Slide {number}\n"));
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
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>
<w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>标题一</w:t></w:r></w:p>
<w:p><w:r><w:t>第一段</w:t></w:r><w:r><w:t xml:space="preserve"> 续写</w:t></w:r></w:p>
<w:tbl><w:tr><w:tc><w:p><w:r><w:t>甲</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>乙</w:t></w:r></w:p></w:tc></w:tr>
<w:tr><w:tc><w:p><w:r><w:t>1</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>2</w:t></w:r></w:p></w:tc></w:tr></w:tbl>
<w:p><w:r><w:t>末尾段落</w:t></w:r></w:p>
</w:body></w:document>"#;
    let comments = r#"<?xml version="1.0" encoding="UTF-8"?>
<w:comments xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
<w:comment w:author="审阅人"><w:p><w:r><w:t>这里要改</w:t></w:r></w:p></w:comment>
</w:comments>"#;
    write_zip(
      &path,
      &[
        ("word/document.xml", document),
        ("word/comments.xml", comments),
      ],
    );
    let text = docx(&path).expect("docx");
    assert!(text.contains("# 标题一"), "{text}");
    assert!(text.contains("第一段 续写"), "{text}");
    assert!(text.contains("| 甲 | 乙 |"), "{text}");
    assert!(text.contains("末尾段落"), "{text}");
    assert!(text.contains("审阅人: 这里要改"), "{text}");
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
    let path = std::env::temp_dir().join(format!(
      "desire-extract-test-{}.zip",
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
