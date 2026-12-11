//! 最小 RTF 取文（v0.9.17 ⑫）。
//!
//! 只做只读文本提取：跳过 fonttbl/colortbl/stylesheet/info/pict 等目标组，
//! 处理 `\par`/`\line`/`\tab`、`\uN`、`\'hh`（按 `\ansicpgN` 解码）、常用转义；
//! 不支持图片/表结构/域结果的高级还原。输出纯文本，由 Swift 侧展示。

use encoding_rs::{BIG5, EUC_KR, Encoding, GBK, SHIFT_JIS, UTF_8, WINDOWS_1251, WINDOWS_1252};

pub(crate) fn extract(bytes: &[u8]) -> String {
  let source = String::from_utf8_lossy(bytes);
  let chars: Vec<char> = source.chars().collect();
  let mut out = String::new();
  let mut skip_depth = 0usize;
  let mut group_stack: Vec<(usize, bool)> = Vec::new();
  let mut force_skip = false;
  let mut codepage: &'static Encoding = WINDOWS_1252;
  let mut hex_bytes: Vec<u8> = Vec::new();
  let mut skip_chars = 0usize;
  let mut skip_fallback = false;
  let mut i = 0usize;

  fn flush(out: &mut String, bytes: &mut Vec<u8>, encoding: &'static Encoding) {
    if bytes.is_empty() {
      return;
    }
    let (text, _, _) = encoding.decode(bytes);
    out.push_str(&text);
    bytes.clear();
  }

  fn destination(word: &str) -> bool {
    matches!(
      word,
      "fonttbl"
        | "colortbl"
        | "stylesheet"
        | "info"
        | "pict"
        | "header"
        | "headerl"
        | "headerr"
        | "footer"
        | "footerl"
        | "footerr"
        | "object"
        | "theme"
        | "fldinst"
        | "datafield"
        | "listtable"
        | "listoverridetable"
        | "rsidtbl"
        | "generator"
        | "xmlnstbl"
        | "mmathPr"
        | "docvar"
        | "xe"
        | "tc"
        | "bkmkstart"
        | "bkmkend"
    )
  }

  fn codepage_for(number: u32) -> &'static Encoding {
    match number {
      936 => GBK,
      950 => BIG5,
      932 => SHIFT_JIS,
      949 => EUC_KR,
      1251 => WINDOWS_1251,
      65001 => UTF_8,
      _ => WINDOWS_1252,
    }
  }

  while i < chars.len() {
    if skip_chars > 0 {
      skip_chars -= 1;
      i += 1;
      continue;
    }
    let ch = chars[i];
    i += 1;
    match ch {
      '{' => {
        group_stack.push((skip_depth, false));
        // `{\*` = 忽略下一个目标组。
        if i + 1 < chars.len() && chars[i] == '\\' && chars[i + 1] == '*' {
          force_skip = true;
        }
      }
      '}' => {
        if let Some((before, added)) = group_stack.pop() {
          skip_depth = before;
          if added && skip_depth > 0 {
            // 子组里新增的跳过状态随组结束复位。
            skip_depth = skip_depth.saturating_sub(1);
          }
        }
        force_skip = false;
      }
      '\\' => {
        if i >= chars.len() {
          break;
        }
        let next = chars[i];
        if next == '*' {
          i += 1;
          force_skip = true;
          continue;
        }
        if !next.is_ascii_alphabetic() {
          i += 1;
          if skip_depth > 0 {
            continue;
          }
          match next {
            '\\' | '{' | '}' => {
              flush(&mut out, &mut hex_bytes, codepage);
              out.push(next);
            }
            '~' => {
              flush(&mut out, &mut hex_bytes, codepage);
              out.push('\u{00a0}');
            }
            '\'' => {
              let mut value = 0u8;
              let mut taken = 0;
              while taken < 2 && i < chars.len() {
                if let Some(digit) = chars[i].to_digit(16) {
                  value = value * 16 + digit as u8;
                  i += 1;
                  taken += 1;
                } else {
                  break;
                }
              }
              hex_bytes.push(value);
            }
            '-' | '_' => {}
            '\n' | '\r' => {}
            _ => {}
          }
          continue;
        }
        // 控制词。
        let start = i;
        while i < chars.len() && chars[i].is_ascii_alphabetic() {
          i += 1;
        }
        let word: String = chars[start..i].iter().collect();
        let mut param: Option<i64> = None;
        let mut sign = 1i64;
        let mut has_digits = false;
        if i < chars.len() && chars[i] == '-' {
          sign = -1;
          i += 1;
        }
        let mut value = 0i64;
        while i < chars.len() && chars[i].is_ascii_digit() {
          value = value
            .saturating_mul(10)
            .saturating_add(chars[i] as i64 - '0' as i64);
          i += 1;
          has_digits = true;
        }
        if has_digits {
          param = Some(value * sign);
        }
        if i < chars.len() && chars[i] == ' ' {
          i += 1;
        }
        if force_skip {
          force_skip = false;
          skip_depth += 1;
          if let Some(last) = group_stack.last_mut() {
            last.1 = true;
          }
          continue;
        }
        if skip_depth > 0 {
          continue;
        }
        if destination(&word) {
          skip_depth += 1;
          if let Some(last) = group_stack.last_mut() {
            last.1 = true;
          }
          continue;
        }
        match word.as_str() {
          "par" | "line" => {
            flush(&mut out, &mut hex_bytes, codepage);
            if !out.ends_with('\n') {
              out.push('\n');
            }
          }
          "tab" => {
            flush(&mut out, &mut hex_bytes, codepage);
            out.push('\t');
          }
          "u" => {
            flush(&mut out, &mut hex_bytes, codepage);
            if let Some(number) = param {
              let scalar = if number < 0 { number + 65536 } else { number };
              if let Some(character) = char::from_u32(scalar as u32) {
                out.push(character);
                skip_fallback = true;
              }
            }
          }
          "ansicpg" => {
            if let Some(number) = param {
              codepage = codepage_for(number as u32);
            }
          }
          "bin" => {
            if let Some(number) = param {
              skip_chars = number.max(0) as usize;
            }
          }
          "emdash" => out.push('\u{2014}'),
          "endash" => out.push('\u{2013}'),
          "lquote" => out.push('\u{2018}'),
          "rquote" => out.push('\u{2019}'),
          "ldblquote" => out.push('\u{201c}'),
          "rdblquote" => out.push('\u{201d}'),
          "bullet" => out.push('\u{2022}'),
          _ => {}
        }
      }
      '\r' | '\n' => {}
      _ => {
        if skip_depth > 0 {
          continue;
        }
        if skip_fallback {
          skip_fallback = false;
          if ch == '?' {
            continue;
          }
        }
        if ch.is_control() {
          continue;
        }
        flush(&mut out, &mut hex_bytes, codepage);
        out.push(ch);
      }
    }
  }
  flush(&mut out, &mut hex_bytes, codepage);

  // 压缩连续空行并整体 trim。
  let mut cleaned = String::new();
  let mut newlines = 0;
  for character in out.chars() {
    if character == '\n' {
      newlines += 1;
      if newlines <= 2 {
        cleaned.push(character);
      }
    } else {
      newlines = 0;
      cleaned.push(character);
    }
  }
  cleaned.trim().to_string()
}

#[cfg(test)]
mod tests {
  use super::*;

  #[test]
  fn plain_text_and_paragraphs() {
    assert_eq!(extract(b"Hello\\par World"), "Hello\nWorld");
  }

  #[test]
  fn skips_font_table_and_info() {
    let source = b"{\\fonttbl{\\f0 Arial;}}{\\info{\\title X}}Visible";
    assert_eq!(extract(source), "Visible");
  }

  #[test]
  fn unicode_and_fallback() {
    assert_eq!(extract(b"\\u20320?\\u22909?"), "你好");
  }

  #[test]
  fn escapes_and_hex_codepage() {
    assert_eq!(extract(b"a\\'41\\{b\\}\\\\c"), "aA{b}\\c");
    let gbk = b"\\ansicpg936 \\'c4\\'e3\\'ba\\'c3";
    assert_eq!(extract(gbk), "你好");
  }

  #[test]
  fn tabs_and_ignored_groups() {
    assert_eq!(extract(b"a\\tab b{\\*\\unknown hidden} c"), "a\tb c");
  }
}
