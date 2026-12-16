//! Kindle e-book text extraction（v0.9.29 ⑫-1）：MOBI / AZW / AZW3（未加密）。
//!
//! 只支持 PalmDOC（无压缩 / LZ77）与常见 KF8 文本段；HUFF/CDIC 与加密/DRM
//! 明确报错。取文复用 `html::to_markdown`。纯只读，不写文件。

use std::path::Path;

use desire_ext::ExtError;

const MAX_RECORDS: usize = 10_000;
const MAX_TEXT_BYTES: usize = 16 * 1024 * 1024;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MobiBook {
  pub text: String,
  pub title: String,
  pub author: String,
  pub format: String,
}

fn read_u16(bytes: &[u8], offset: usize) -> Option<u16> {
  let slice = bytes.get(offset..offset.checked_add(2)?)?;
  Some(u16::from_be_bytes([slice[0], slice[1]]))
}

fn read_u32(bytes: &[u8], offset: usize) -> Option<u32> {
  let slice = bytes.get(offset..offset.checked_add(4)?)?;
  Some(u32::from_be_bytes([slice[0], slice[1], slice[2], slice[3]]))
}

/// PalmDOC LZ77 解压（记录级）。越界/截断返回错误，输出受 `limit` 约束。
fn decompress_palmdoc(input: &[u8], limit: usize) -> Result<Vec<u8>, ExtError> {
  let mut out: Vec<u8> = Vec::new();
  let mut index = 0usize;
  while index < input.len() {
    let byte = input[index];
    index += 1;
    match byte {
      0x00 => out.push(0x00),
      0x01..=0x08 => {
        let count = byte as usize;
        if index + count > input.len() {
          return Err(ExtError::Failed("truncated PalmDOC literal run".into()));
        }
        for _ in 0..count {
          out.push(input[index]);
          index += 1;
        }
      }
      0x09..=0x7f => out.push(byte),
      0x80..=0xbf => {
        if index >= input.len() {
          return Err(ExtError::Failed("truncated PalmDOC backreference".into()));
        }
        let pair = ((byte as usize) << 8) | input[index] as usize;
        index += 1;
        let distance = (pair >> 3) & 0x07ff;
        let length = (pair & 0x07) + 3;
        if distance == 0 || distance > out.len() {
          return Err(ExtError::Failed(
            "PalmDOC backreference out of range".into(),
          ));
        }
        for _ in 0..length {
          let copied = out[out.len() - distance];
          out.push(copied);
          if out.len() > limit {
            return Err(ExtError::Failed(format!(
              "MOBI text exceeds {} MB limit",
              MAX_TEXT_BYTES / (1024 * 1024)
            )));
          }
        }
      }
      0xc0..=0xff => {
        out.push(b' ');
        out.push(byte ^ 0x80);
      }
    }
    if out.len() > limit {
      return Err(ExtError::Failed(format!(
        "MOBI text exceeds {} MB limit",
        MAX_TEXT_BYTES / (1024 * 1024)
      )));
    }
  }
  Ok(out)
}

fn decode_text(bytes: &[u8], encoding: u32) -> String {
  let text = if encoding == 65001 {
    encoding_rs::UTF_8.decode(bytes).0.into_owned()
  } else {
    encoding_rs::WINDOWS_1252.decode(bytes).0.into_owned()
  };
  text.trim_start_matches('\u{feff}').to_string()
}

/// 去掉 `<mbp:pagebreak ...>` 标签（保留分页换行），大小写不敏感。
fn strip_pagebreaks(input: &str) -> String {
  let lowered = input.to_ascii_lowercase();
  let mut out = String::with_capacity(input.len());
  let mut index = 0usize;
  let needle = "<mbp:pagebreak";
  while index < input.len() {
    if lowered[index..].starts_with(needle)
      && let Some(rel) = input[index..].find('>')
    {
      out.push_str("\n\n");
      index += rel + 1;
      continue;
    }
    let ch = input[index..].chars().next().unwrap_or(' ');
    out.push(ch);
    index += ch.len_utf8();
  }
  out
}

fn palm_record<'a>(file: &'a [u8], offsets: &[usize], index: usize) -> Result<&'a [u8], ExtError> {
  let start = *offsets
    .get(index)
    .ok_or_else(|| ExtError::Failed("MOBI record index out of range".into()))?;
  let end = offsets.get(index + 1).copied().unwrap_or(file.len());
  if start > end || end > file.len() {
    return Err(ExtError::Failed("MOBI record offsets are invalid".into()));
  }
  Ok(&file[start..end])
}

fn parse_exth(
  record0: &[u8],
  search_start: usize,
  encoding: u32,
) -> (Option<String>, Vec<String>, bool) {
  let Some(relative) = record0
    .get(search_start..)
    .and_then(|slice| slice.windows(4).position(|window| window == b"EXTH"))
  else {
    return (None, Vec::new(), false);
  };
  let start = search_start + relative;
  let Some(_header_len) = read_u32(record0, start + 4) else {
    return (None, Vec::new(), false);
  };
  let Some(count) = read_u32(record0, start + 8) else {
    return (None, Vec::new(), false);
  };
  let mut offset = start + 12;
  let mut title: Option<String> = None;
  let mut authors: Vec<String> = Vec::new();
  let mut boundary = false;
  for _ in 0..count.min(10_000) {
    let Some(kind) = read_u32(record0, offset) else {
      break;
    };
    let Some(length) = read_u32(record0, offset + 4) else {
      break;
    };
    if length < 8 {
      break;
    }
    let data_start = offset + 8;
    let data_end = offset.saturating_add(length as usize);
    if data_end > record0.len() || data_end < data_start {
      break;
    }
    let data = &record0[data_start..data_end];
    match kind {
      503 => title = Some(decode_text(data, encoding)),
      100 => {
        let author = decode_text(data, encoding);
        if !author.trim().is_empty() {
          authors.push(author.trim().to_string());
        }
      }
      121 => boundary = true,
      _ => {}
    }
    offset = data_end;
  }
  (title, authors, boundary)
}

pub fn extract(path: &Path) -> Result<MobiBook, ExtError> {
  let bytes =
    std::fs::read(path).map_err(|error| ExtError::Failed(format!("read MOBI: {error}")))?;
  if bytes.len() < 78 {
    return Err(ExtError::Failed(
      "not a valid MOBI file (truncated PalmDB header)".into(),
    ));
  }
  let num_records = read_u16(&bytes, 76).unwrap_or(0) as usize;
  if num_records == 0 || num_records > MAX_RECORDS {
    return Err(ExtError::Failed(format!(
      "invalid MOBI record count ({num_records})"
    )));
  }
  let table_end = 78 + num_records * 8;
  if bytes.len() < table_end {
    return Err(ExtError::Failed(
      "not a valid MOBI file (truncated record table)".into(),
    ));
  }
  let mut offsets: Vec<usize> = Vec::with_capacity(num_records);
  for index in 0..num_records {
    let offset = read_u32(&bytes, 78 + index * 8).unwrap_or(0) as usize;
    if offset > bytes.len() {
      return Err(ExtError::Failed("MOBI record offset out of range".into()));
    }
    offsets.push(offset);
  }
  let record0 = palm_record(&bytes, &offsets, 0)?;
  if record0.len() < 16 {
    return Err(ExtError::Failed("truncated PalmDOC header".into()));
  }
  let compression = read_u16(record0, 0).unwrap_or(0);
  let text_length = read_u32(record0, 4).unwrap_or(0) as usize;
  let text_record_count = read_u16(record0, 8).unwrap_or(0) as usize;
  let encryption = read_u16(record0, 12).unwrap_or(0);
  if encryption != 0 {
    return Err(ExtError::Failed(
      "encrypted/DRM-protected MOBI/AZW3 is not supported".into(),
    ));
  }
  if text_length > MAX_TEXT_BYTES {
    return Err(ExtError::Failed(format!(
      "MOBI text exceeds {} MB limit",
      MAX_TEXT_BYTES / (1024 * 1024)
    )));
  }
  match compression {
    1 | 2 => {}
    17480 => {
      return Err(ExtError::Failed(
        "HUFF/CDIC compression is not supported".into(),
      ));
    }
    other => {
      return Err(ExtError::Failed(format!(
        "unsupported MOBI compression ({other})"
      )));
    }
  }

  // MOBI header（可选）：读编码/full name/EXTH/版本与 KF8 标志。
  let mut encoding: u32 = 1252;
  let mut version: u32 = 6;
  let mut full_name = String::new();
  let mut title: Option<String> = None;
  let mut authors: Vec<String> = Vec::new();
  let mut has_boundary = false;
  if record0.len() >= 24 && &record0[16..20] == b"MOBI" {
    let header_len = read_u32(record0, 20).unwrap_or(0) as usize;
    encoding = read_u32(record0, 28).unwrap_or(1252);
    version = read_u32(record0, 36).unwrap_or(6);
    if record0.len() >= 16 + 76 {
      let name_offset = read_u32(record0, 16 + 68).unwrap_or(0) as usize;
      let name_length = read_u32(record0, 16 + 72).unwrap_or(0) as usize;
      if name_length > 0
        && let Some(end) = name_offset.checked_add(name_length)
        && let Some(slice) = record0.get(name_offset..end)
      {
        full_name = decode_text(slice, encoding).trim().to_string();
      }
    }
    let exth_flags = read_u32(record0, 16 + 112).unwrap_or(0);
    if exth_flags & 0x40 != 0 {
      let search_start = (16 + header_len).min(record0.len());
      let (parsed_title, parsed_authors, boundary) = parse_exth(record0, search_start, encoding);
      title = parsed_title;
      authors = parsed_authors;
      has_boundary = boundary;
    }
  }
  if text_record_count == 0 || text_record_count >= num_records {
    if version >= 8 || has_boundary {
      return Err(ExtError::Failed(
        "KF8 text section not found or unsupported".into(),
      ));
    }
    return Err(ExtError::Failed("MOBI has no text records".into()));
  }

  let mut raw_text: Vec<u8> = Vec::new();
  for index in 0..text_record_count {
    let record = palm_record(&bytes, &offsets, index + 1)?;
    let remaining = text_length.saturating_sub(raw_text.len());
    if remaining == 0 {
      break;
    }
    let chunk = match compression {
      1 => record.to_vec(),
      2 => decompress_palmdoc(record, MAX_TEXT_BYTES)?,
      _ => Vec::new(),
    };
    let take = chunk.len().min(remaining);
    raw_text.extend_from_slice(&chunk[..take]);
  }
  if raw_text.is_empty() {
    return Err(ExtError::Failed("MOBI has no text".into()));
  }
  let html = decode_text(&raw_text, encoding);
  let cleaned = strip_pagebreaks(&html);
  let markdown = crate::html::to_markdown(&cleaned);
  if markdown.trim().is_empty() {
    return Err(ExtError::Failed("MOBI has no text".into()));
  }
  let author = authors.join("; ");
  let title = title
    .filter(|value| !value.trim().is_empty())
    .unwrap_or_else(|| {
      if full_name.is_empty() {
        "Untitled".to_string()
      } else {
        full_name
      }
    });
  let format = if version >= 8 || has_boundary {
    "kf8".to_string()
  } else {
    "mobi".to_string()
  };
  Ok(MobiBook {
    text: markdown,
    title,
    author,
    format,
  })
}

#[cfg(test)]
mod tests {
  use super::*;
  use std::path::PathBuf;

  fn temp_path(name: &str) -> PathBuf {
    std::env::temp_dir().join(format!("desire-mobi-test-{}-{}", std::process::id(), name))
  }

  fn exth_record(kind: u32, data: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    out.extend_from_slice(&kind.to_be_bytes());
    out.extend_from_slice(&((8 + data.len()) as u32).to_be_bytes());
    out.extend_from_slice(data);
    out
  }

  #[allow(clippy::too_many_arguments)]
  fn build_mobi(
    text_records: &[Vec<u8>],
    compression: u16,
    encoding: u32,
    version: u32,
    encryption: u16,
    title: &str,
    author: &str,
    text_length: Option<usize>,
  ) -> Vec<u8> {
    let text_len = text_length.unwrap_or_else(|| {
      if compression == 1 {
        text_records.iter().map(Vec::len).sum()
      } else {
        0
      }
    });
    let mut record0 = vec![0u8; 16 + 232];
    record0[0..2].copy_from_slice(&compression.to_be_bytes());
    record0[4..8].copy_from_slice(&(text_len as u32).to_be_bytes());
    record0[8..10].copy_from_slice(&(text_records.len() as u16).to_be_bytes());
    record0[10..12].copy_from_slice(&4096u16.to_be_bytes());
    record0[12..14].copy_from_slice(&encryption.to_be_bytes());
    record0[16..20].copy_from_slice(b"MOBI");
    record0[20..24].copy_from_slice(&232u32.to_be_bytes());
    record0[24..28].copy_from_slice(&2u32.to_be_bytes());
    record0[28..32].copy_from_slice(&encoding.to_be_bytes());
    record0[36..40].copy_from_slice(&version.to_be_bytes());
    record0[16 + 112..16 + 116].copy_from_slice(&0x40u32.to_be_bytes());
    let mut records: Vec<Vec<u8>> = vec![Vec::new()];
    records.extend(text_records.iter().cloned());
    let mut exth = Vec::new();
    exth.extend_from_slice(b"EXTH");
    let title_bytes = if encoding == 65001 {
      title.as_bytes().to_vec()
    } else {
      encoding_rs::WINDOWS_1252.encode(title).0.into_owned()
    };
    let author_bytes = if encoding == 65001 {
      author.as_bytes().to_vec()
    } else {
      encoding_rs::WINDOWS_1252.encode(author).0.into_owned()
    };
    let mut body = Vec::new();
    if !title.is_empty() {
      body.extend_from_slice(&exth_record(503, &title_bytes));
    }
    if !author.is_empty() {
      body.extend_from_slice(&exth_record(100, &author_bytes));
    }
    let header_len = (12 + body.len()) as u32;
    exth.extend_from_slice(&header_len.to_be_bytes());
    exth.extend_from_slice(
      &(if title.is_empty() && author.is_empty() {
        0u32
      } else {
        u32::from(!title.is_empty()) + u32::from(!author.is_empty())
      })
      .to_be_bytes(),
    );
    exth.extend_from_slice(&body);
    record0.extend_from_slice(&exth);
    let full_name = title_bytes.clone();
    let name_offset = record0.len() as u32;
    record0.extend_from_slice(&full_name);
    record0[16 + 68..16 + 72].copy_from_slice(&name_offset.to_be_bytes());
    record0[16 + 72..16 + 76].copy_from_slice(&(full_name.len() as u32).to_be_bytes());
    records[0] = record0;

    let num_records = records.len();
    let table_end = 78 + num_records * 8;
    let mut file = vec![0u8; 78];
    file[76..78].copy_from_slice(&(num_records as u16).to_be_bytes());
    let mut offset = table_end;
    let mut table = Vec::new();
    for (index, record) in records.iter().enumerate() {
      table.extend_from_slice(&(offset as u32).to_be_bytes());
      table.push(0);
      table.extend_from_slice(&[0, 0, (index & 0xff) as u8]);
      offset += record.len();
    }
    file.extend_from_slice(&table);
    for record in &records {
      file.extend_from_slice(record);
    }
    file
  }

  #[test]
  fn extracts_uncompressed_utf8_mobi_with_exth() {
    let html = b"<html><body><h1>Chapter One</h1><p>Hello &amp; world</p></body></html>".to_vec();
    let bytes = build_mobi(&[html], 1, 65001, 6, 0, "My Book", "Ada Lovelace", None);
    let path = temp_path("uncompressed.mobi");
    std::fs::write(&path, &bytes).unwrap();
    let book = extract(&path).unwrap();
    let _ = std::fs::remove_file(&path);
    assert_eq!(book.title, "My Book");
    assert_eq!(book.author, "Ada Lovelace");
    assert_eq!(book.format, "mobi");
    assert!(book.text.contains("Chapter One"), "{}", book.text);
    assert!(book.text.contains("Hello & world"), "{}", book.text);
  }

  #[test]
  fn decompresses_literals_backrefs_and_space_pairs() {
    let compressed = vec![0x48, 0x69, 0x80, 0x11, 0xc1];
    let out = decompress_palmdoc(&compressed, 1024).unwrap();
    assert_eq!(out, b"HiHiHi A");
    assert!(decompress_palmdoc(&[0x80, 0x00], 1024).is_err());

    let html = b"<p>HiHiHi A</p>".to_vec();
    // literal run 0x09? Encode via 0x01..=0x08 literal run for "HiHiHi A".
    let mut payload = vec![0x08];
    payload.extend_from_slice(b"HiHiHi A");
    let bytes = build_mobi(
      &[payload],
      2,
      1252,
      6,
      0,
      "Comp",
      "Author",
      Some(html.len()),
    );
    let path = temp_path("compressed.mobi");
    std::fs::write(&path, &bytes).unwrap();
    let book = extract(&path).unwrap();
    let _ = std::fs::remove_file(&path);
    assert!(book.text.contains("HiHiHi A"), "{}", book.text);
  }

  #[test]
  fn decodes_windows_1252_text_and_metadata() {
    let html = "<p>Café résumé</p>";
    let (encoded, _, _) = encoding_rs::WINDOWS_1252.encode(html);
    let bytes = build_mobi(
      &[encoded.into_owned()],
      1,
      1252,
      6,
      0,
      "Café Book",
      "René",
      None,
    );
    let path = temp_path("cp1252.azw");
    std::fs::write(&path, &bytes).unwrap();
    let book = extract(&path).unwrap();
    let _ = std::fs::remove_file(&path);
    assert!(book.text.contains("Café résumé"), "{}", book.text);
    assert_eq!(book.title, "Café Book");
    assert_eq!(book.author, "René");
  }

  #[test]
  fn joins_records_respects_text_length_and_detects_kf8() {
    let records = vec![b"<p>Part One</p>".to_vec(), b"<p>Part Two</p>".to_vec()];
    let full_len = records.iter().map(Vec::len).sum::<usize>();
    let first_len = records[0].len();
    let bytes = build_mobi(&records, 1, 65001, 8, 0, "KF8", "A; B", Some(first_len));
    let path = temp_path("kf8.azw3");
    std::fs::write(&path, &bytes).unwrap();
    let book = extract(&path).unwrap();
    let _ = std::fs::remove_file(&path);
    assert_eq!(book.format, "kf8");
    assert!(book.text.contains("Part One"), "{}", book.text);
    assert!(!book.text.contains("Part Two"), "{}", book.text);
    assert!(full_len > first_len);

    // 未截断时跨记录拼接。
    let bytes = build_mobi(&records, 1, 65001, 8, 0, "KF8", "", Some(full_len));
    let path = temp_path("kf8-joined.azw3");
    std::fs::write(&path, &bytes).unwrap();
    let book = extract(&path).unwrap();
    let _ = std::fs::remove_file(&path);
    assert!(book.text.contains("Part One") && book.text.contains("Part Two"));
  }

  #[test]
  fn strips_pagebreaks() {
    let html = b"<p>First</p><mbp:pagebreak/><p>Second</p>".to_vec();
    let bytes = build_mobi(&[html], 1, 65001, 6, 0, "Pages", "", None);
    let path = temp_path("pagebreak.mobi");
    std::fs::write(&path, &bytes).unwrap();
    let book = extract(&path).unwrap();
    let _ = std::fs::remove_file(&path);
    assert!(book.text.contains("First"));
    assert!(book.text.contains("Second"));
    assert!(!book.text.contains("pagebreak"));
  }

  #[test]
  fn rejects_encrypted_and_huff_books() {
    let html = b"<p>secret</p>".to_vec();
    let encrypted = build_mobi(
      std::slice::from_ref(&html),
      1,
      65001,
      6,
      1,
      "Locked",
      "",
      None,
    );
    let path = temp_path("encrypted.azw");
    std::fs::write(&path, &encrypted).unwrap();
    let error = format!("{:?}", extract(&path).unwrap_err());
    let _ = std::fs::remove_file(&path);
    assert!(
      error.contains("encrypted") || error.contains("DRM"),
      "{error}"
    );

    let huff = build_mobi(&[html], 17480, 65001, 6, 0, "Huff", "", None);
    let path = temp_path("huff.mobi");
    std::fs::write(&path, &huff).unwrap();
    let error = format!("{:?}", extract(&path).unwrap_err());
    let _ = std::fs::remove_file(&path);
    assert!(error.contains("HUFF/CDIC"), "{error}");
  }

  #[test]
  fn rejects_malformed_empty_and_missing_files() {
    let path = temp_path("bad.mobi");
    std::fs::write(&path, b"not a mobi").unwrap();
    assert!(extract(&path).is_err());
    let _ = std::fs::remove_file(&path);
    assert!(extract(Path::new("/nonexistent/desire-missing.mobi")).is_err());

    let empty_text = build_mobi(&[Vec::new()], 1, 65001, 6, 0, "Empty", "", Some(0));
    let path = temp_path("empty.mobi");
    std::fs::write(&path, &empty_text).unwrap();
    assert!(extract(&path).is_err());
    let _ = std::fs::remove_file(&path);
  }
}
