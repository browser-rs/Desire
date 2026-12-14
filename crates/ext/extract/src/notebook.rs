//! Jupyter Notebook 取文（v0.9.21 ⑫）：`.ipynb`（JSON）→ 单元格的 Markdown / 代码 / 文本输出。
//!
//! 一个笔记本 = 文档 + 程序 + 结果，全丢给模型看原文既超长又难读。这里按单元格展开：
//! markdown 单元格原样、代码单元格套围栏、文本类输出跟在后面；图片输出（base64）
//! 一律跳过——12 万字符的 base64 对读代码没有帮助。
//!
//! 只读，不写任何文件；不引新依赖（serde_json 已在）。

use std::path::Path;

use desire_ext::ExtError;
use serde_json::Value;

/// 最多展开多少个单元格（多出来的记一笔）。
const MAX_CELLS: usize = 200;
/// 单个单元格正文上限。
const MAX_CELL_CHARS: usize = 4_000;
/// 每个单元格最多几个输出块、每块上限。
const MAX_OUTPUTS: usize = 3;
const MAX_OUTPUT_CHARS: usize = 2_000;

/// 读一个 `.ipynb`：返回（成文的稿子、单元格总数）。
pub(crate) fn notebook(path: &Path) -> Result<(String, usize), ExtError> {
  let bytes = std::fs::read(path).map_err(|error| ExtError::Failed(format!("open: {error}")))?;
  let json = decode_json(&bytes)?;
  let language = notebook_language(&json);
  // nbformat 4：顶层 cells；nbformat 3：worksheets[0].cells（代码在 input）。
  let cells = json
    .get("cells")
    .and_then(Value::as_array)
    .or_else(|| {
      json
        .get("worksheets")
        .and_then(Value::as_array)
        .and_then(|sheets| sheets.first())
        .and_then(|sheet| sheet.get("cells"))
        .and_then(Value::as_array)
    })
    .cloned()
    .unwrap_or_default();
  let total = cells.len();
  let mut text = format!("# Notebook ({total} cell(s), {language})\n");
  for (index, cell) in cells.iter().take(MAX_CELLS).enumerate() {
    let kind = cell
      .get("cell_type")
      .and_then(Value::as_str)
      .unwrap_or("unknown");
    let source = cell
      .get("source")
      .or_else(|| cell.get("input"))
      .map(joined_text)
      .unwrap_or_default();
    let source = source.trim_end();
    text.push_str(&format!("\n## Cell {} · {kind}\n", index + 1));
    match kind {
      "code" => {
        text.push_str(&format!("```{language}\n"));
        text.push_str(&clip(source, MAX_CELL_CHARS));
        text.push_str("\n```\n");
        for output in cell
          .get("outputs")
          .and_then(Value::as_array)
          .map(Vec::as_slice)
          .unwrap_or_default()
          .iter()
          .filter_map(output_text)
          .take(MAX_OUTPUTS)
        {
          text.push_str("Output:\n```\n");
          text.push_str(&clip(output.trim_end(), MAX_OUTPUT_CHARS));
          text.push_str("\n```\n");
        }
      }
      _ => {
        if !source.is_empty() {
          text.push_str(&clip(source, MAX_CELL_CHARS));
          text.push('\n');
        }
      }
    }
  }
  if total > MAX_CELLS {
    text.push_str(&format!("\n… {} more cell(s)\n", total - MAX_CELLS));
  }
  Ok((text, total))
}

fn decode_json(bytes: &[u8]) -> Result<Value, ExtError> {
  let bytes = bytes.strip_prefix(&[0xef, 0xbb, 0xbf]).unwrap_or(bytes);
  serde_json::from_slice(bytes)
    .map_err(|error| ExtError::Failed(format!("not a valid .ipynb (JSON): {error}")))
}

fn notebook_language(json: &Value) -> String {
  json
    .pointer("/metadata/language_info/name")
    .and_then(Value::as_str)
    .or_else(|| {
      json
        .pointer("/metadata/kernelspec/language")
        .and_then(Value::as_str)
    })
    .map(|name| name.to_ascii_lowercase())
    .filter(|name| !name.is_empty())
    .unwrap_or_else(|| "python".to_string())
}

/// `source` / `text` 在 nbformat 里可以是字符串，也可以是字符串数组。
fn joined_text(value: &Value) -> String {
  match value {
    Value::String(text) => text.clone(),
    Value::Array(parts) => parts.iter().filter_map(Value::as_str).collect::<String>(),
    _ => String::new(),
  }
}

/// 一个输出块的可读文本（stream / execute_result / display_data / error）。
fn output_text(output: &Value) -> Option<String> {
  let kind = output
    .get("output_type")
    .and_then(Value::as_str)
    .unwrap_or("");
  match kind {
    "stream" => output
      .get("text")
      .map(joined_text)
      .filter(|text| !text.trim().is_empty()),
    "execute_result" | "display_data" => output
      .pointer("/data/text~1plain")
      .map(joined_text)
      .filter(|text| !text.trim().is_empty()),
    "error" => {
      let name = output
        .get("ename")
        .and_then(Value::as_str)
        .unwrap_or("error");
      let value = output.get("evalue").and_then(Value::as_str).unwrap_or("");
      Some(if value.is_empty() {
        name.to_string()
      } else {
        format!("{name}: {value}")
      })
    }
    // nbformat 3 的输出类型里，提示符是 pyout。
    "pyout" => output
      .get("text")
      .map(joined_text)
      .filter(|text| !text.trim().is_empty()),
    "pyerr" => {
      let name = output
        .get("ename")
        .and_then(Value::as_str)
        .unwrap_or("error");
      Some(name.to_string())
    }
    _ => None,
  }
}

fn clip(text: &str, limit: usize) -> String {
  if text.chars().count() <= limit {
    return text.to_string();
  }
  let mut clipped: String = text.chars().take(limit).collect();
  clipped.push('…');
  clipped
}

#[cfg(test)]
mod tests {
  use super::*;

  fn write(body: &str) -> std::path::PathBuf {
    let dir = std::env::temp_dir().join(format!(
      "desire-ipynb-{}-{}",
      std::process::id(),
      std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_nanos()
    ));
    std::fs::create_dir_all(&dir).unwrap();
    let path = dir.join("sample.ipynb");
    std::fs::write(&path, body).unwrap();
    path
  }

  #[test]
  fn notebook_expands_markdown_code_and_text_outputs() {
    let path = write(
      r##"{
        "nbformat": 4,
        "metadata": {"kernelspec": {"language": "python", "name": "python3"}},
        "cells": [
          {"cell_type": "markdown", "source": ["# 分析\n", "说明文字"]},
          {"cell_type": "code", "source": "print(1 + 1)", "outputs": [
            {"output_type": "stream", "name": "stdout", "text": ["2\n"]},
            {"output_type": "execute_result", "data": {"text/plain": ["3"]}},
            {"output_type": "display_data", "data": {"image/png": "iVBORw0KGgo="}},
            {"output_type": "error", "ename": "ValueError", "evalue": "坏值"}
          ]},
          {"cell_type": "raw", "source": "raw notes"}
        ]
      }"##,
    );
    let (text, cells) = notebook(&path).unwrap();
    let _ = std::fs::remove_dir_all(path.parent().unwrap());
    assert_eq!(cells, 3);
    assert!(text.starts_with("# Notebook (3 cell(s), python)"), "{text}");
    assert!(text.contains("## Cell 1 · markdown"), "{text}");
    assert!(text.contains("# 分析\n说明文字"), "{text}");
    assert!(text.contains("```python\nprint(1 + 1)\n```"), "{text}");
    assert!(text.contains("Output:\n```\n2\n```"), "{text}");
    assert!(text.contains("Output:\n```\n3\n```"), "{text}");
    assert!(text.contains("ValueError: 坏值"), "{text}");
    assert!(text.contains("## Cell 3 · raw"), "{text}");
    assert!(!text.contains("iVBORw0KGgo"), "{text}");
  }

  #[test]
  fn nbformat3_worksheets_and_input_are_read() {
    let path = write(
      r#"{"nbformat": 3, "metadata": {}, "worksheets": [
        {"cells": [
          {"cell_type": "code", "input": ["x = 1"], "outputs": [{"output_type": "pyout", "text": ["1"]}]}
        ]}
      ]}"#,
    );
    let (text, cells) = notebook(&path).unwrap();
    let _ = std::fs::remove_dir_all(path.parent().unwrap());
    assert_eq!(cells, 1);
    assert!(text.contains("```python\nx = 1\n```"), "{text}");
    assert!(text.contains("Output:\n```\n1\n```"), "{text}");
  }

  #[test]
  fn broken_json_reports_a_clear_error() {
    let path = write("{not json");
    let error = notebook(&path).unwrap_err();
    let _ = std::fs::remove_dir_all(path.parent().unwrap());
    assert!(
      format!("{error:?}").contains("not a valid .ipynb"),
      "{error:?}"
    );
  }
}
