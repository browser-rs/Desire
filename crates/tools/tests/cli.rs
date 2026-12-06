//! `desire-tools` 的进程级测试：stdin 一行请求 → stdout 一行结果 → 退出码。

use std::io::Write;
use std::process::{Command, Stdio};

fn run(args: &[&str], stdin: &str) -> (i32, String, String) {
  let mut child = Command::new(env!("CARGO_BIN_EXE_desire-tools"))
    .args(args)
    .stdin(Stdio::piped())
    .stdout(Stdio::piped())
    .stderr(Stdio::piped())
    .spawn()
    .expect("spawn desire-tools");
  child
    .stdin
    .as_mut()
    .expect("stdin pipe")
    .write_all(stdin.as_bytes())
    .expect("write stdin");
  drop(child.stdin.take());
  let output = child.wait_with_output().expect("wait for desire-tools");
  (
    output.status.code().unwrap_or(-1),
    String::from_utf8_lossy(&output.stdout).into_owned(),
    String::from_utf8_lossy(&output.stderr).into_owned(),
  )
}

fn result_line(stdout: &str) -> serde_json::Value {
  let line = stdout
    .lines()
    .find(|line| !line.trim().is_empty())
    .expect("a result line on stdout");
  serde_json::from_str(line).expect("result line is JSON")
}

#[test]
fn info_reports_protocol_and_commands() {
  let (code, stdout, _) = run(&["info"], "");
  assert_eq!(code, 0);
  let info = result_line(&stdout);
  assert_eq!(info["protocol"], 1);
  assert_eq!(info["commands"][0]["name"], "ping");
  assert_eq!(info["commands"][0]["effect"], "readonly");
}

#[test]
fn ping_round_trips() {
  let (code, stdout, _) = run(&[], r#"{"protocol":1,"command":"ping","args":{"x":2}}"#);
  assert_eq!(code, 0);
  let result = result_line(&stdout);
  assert_eq!(result["type"], "result");
  assert_eq!(result["ok"], true);
  assert_eq!(result["result"]["pong"], true);
  assert_eq!(result["result"]["echo"]["x"], 2);
}

#[test]
fn unknown_fields_are_ignored() {
  let (code, stdout, _) = run(
    &[],
    r#"{"protocol":1,"command":"ping","args":{},"future":{"x":1}}"#,
  );
  assert_eq!(code, 0);
  assert_eq!(result_line(&stdout)["ok"], true);
}

#[test]
fn unknown_command_is_usage_error() {
  let (code, stdout, _) = run(&[], r#"{"protocol":1,"command":"nope"}"#);
  assert_eq!(code, 2);
  let result = result_line(&stdout);
  assert_eq!(result["ok"], false);
  assert_eq!(result["error"]["code"], "usage");
  assert!(
    result["error"]["message"]
      .as_str()
      .unwrap_or_default()
      .contains("ping")
  );
}

#[test]
fn protocol_mismatch_exits_5() {
  let (code, stdout, _) = run(&[], r#"{"protocol":99,"command":"ping"}"#);
  assert_eq!(code, 5);
  assert_eq!(result_line(&stdout)["error"]["code"], "protocol");
}

#[test]
fn garbage_stdin_is_usage_error() {
  let (code, stdout, _) = run(&[], "not json\n");
  assert_eq!(code, 2);
  assert_eq!(result_line(&stdout)["error"]["code"], "usage");
}

#[test]
fn empty_stdin_is_usage_error() {
  let (code, stdout, _) = run(&[], "");
  assert_eq!(code, 2);
  assert_eq!(result_line(&stdout)["error"]["code"], "usage");
}
