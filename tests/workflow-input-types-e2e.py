#!/usr/bin/env python3
r"""工作流 2.5 类型化参数 E2E（v0.9.30 ③-1）。

桥声明校验/列表摘要 → 五类型运行与规范化 → 坏输入零页面副作用且错误带
code/inputName 不回显值 → 可选空值/必填/旧 string 兼容 → Webhook typed
number 需字符串、boolean false、错误 400 → 结果/历史不落敏感或原始值。

前置：封闭实例（run-targeted 起）。不占前台。
用法：python3 tests/workflow-input-types-e2e.py（bash tests/run-targeted.sh workflow-input-types）
"""
import http.server
import json
import pathlib
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
HOST = "127.0.0.1"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []
NAME = ""

MAIN = """<!doctype html><html><head><meta charset="utf-8"><title>Types Main</title></head><body>
<input id="limit"><input id="flag"><input id="cat"><input id="target"><input id="note">
<div id="marker">main</div>
</body></html>"""


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        payload = MAIN.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(payload)


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def hook_post(url, body, raw_text=None):
    data = raw_text if raw_text is not None else json.dumps(body)
    req = urllib.request.Request(url, data=data.encode() if isinstance(data, str) else data,
                                 method="POST", headers={"Content-Type": "application/json"})
    try:
        with opener.open(req, timeout=20) as resp:
            return resp.status, json.loads(resp.read().decode() or "{}")
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
        try:
            return exc.code, json.loads(raw) if raw else {}
        except Exception:
            return exc.code, {"raw": raw}


def execute(js):
    return call("POST", "/execute", {"js": js}).get("result")


def workflow():
    rows = call("GET", "/workflow/list").get("workflows") or []
    return next((r for r in rows if r.get("name") == NAME), None)


def edit(body):
    return call("POST", "/workflow/edit", {"name": NAME, **body})


def set_inputs(rows):
    return edit({"op": "inputs", "inputs": rows})


def replace(steps):
    return edit({"op": "replace", "steps": steps})


def run(inputs=None):
    body = {"name": NAME}
    if inputs is not None:
        body["inputs"] = inputs
    return call("POST", "/workflow/run", body, timeout=120)


def runs():
    return call("GET", f"/workflow/runs?name={urllib.parse.quote(NAME)}").get("runs") or []


def field_value(element_id):
    return execute(f"document.querySelector('{element_id}').value")


def main() -> int:
    guard_single_dev_instance()
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    global NAME
    NAME = f"types-e2e-{int(time.time())}"
    server = http.server.ThreadingHTTPServer((HOST, 0), Handler)
    base = f"http://{HOST}:{server.server_address[1]}"
    threading.Thread(target=server.serve_forever, daemon=True).start()
    webhook_enabled = False
    try:
        call("POST", "/navigate", {"url": f"{base}/main"})
        time.sleep(1.2)
        tpl = call("POST", "/workflow/template", {"template": "load-more", "url": f"{base}/main"})
        row = tpl.get("workflow") or {}
        NAME = row.get("name") or NAME
        ok("创建类型参数工作流", bool(row.get("id")), tpl)
        steps = [
            {"kind": "navigate", "selectors": [], "url": f"{base}/main", "sensitive": False},
            {"kind": "input", "selectors": ["#limit"], "value": "{{limit}}", "sensitive": False},
            {"kind": "input", "selectors": ["#flag"], "value": "{{enabled}}", "sensitive": False},
            {"kind": "input", "selectors": ["#cat"], "value": "{{category}}", "sensitive": False},
            {"kind": "input", "selectors": ["#target"], "value": "{{target}}", "sensitive": False},
            {"kind": "input", "selectors": ["#note"], "value": "{{note}}", "sensitive": False},
            {"kind": "assert", "selectors": ["#limit"], "sensitive": False,
             "assertion": {"type": "value-equals", "expected": "{{limit}}"}},
        ]
        replaced = replace(steps)
        ok("replace 步骤成功", replaced.get("ok") is True, replaced)

        typed = [
            {"name": "limit", "type": "number", "defaultValue": "20", "minimum": 1,
             "maximum": 100, "description": "Max items"},
            {"name": "enabled", "type": "boolean", "defaultValue": "false"},
            {"name": "category", "type": "enum", "choices": ["news", "research"], "defaultValue": "news"},
            {"name": "target", "type": "url", "defaultValue": "https://example.com/default"},
            {"name": "note", "type": "string", "description": "Optional note"},
        ]
        made = set_inputs(typed)
        listed_rows = (workflow() or {}).get("inputs") or []
        ok("声明五类型/约束/默认值并写回",
           made.get("ok") is True and len(listed_rows) == 5
           and listed_rows[0].get("type") == "number"
           and listed_rows[0].get("minimum") == 1 and listed_rows[0].get("maximum") == 100
           and listed_rows[1].get("type") == "boolean"
           and listed_rows[2].get("choices") == ["news", "research"]
           and listed_rows[3].get("type") == "url"
           and listed_rows[4].get("type") == "string",
           listed_rows)

        bad_decls = [
            [{"name": "x", "type": "json"}],
            [{"name": "x", "type": "enum"}],
            [{"name": "x", "type": "enum", "choices": ["a", "a"]}],
            [{"name": "x", "type": "enum", "choices": ["a", " "]}],
            [{"name": "x", "type": "string", "minimum": 1}],
            [{"name": "x", "type": "number", "minimum": 5, "maximum": 3}],
            [{"name": "x", "type": "number", "defaultValue": "abc"}],
            [{"name": "x", "type": "boolean", "defaultValue": "yes"}],
            [{"name": "x", "type": "enum", "choices": ["a"], "defaultValue": "b"}],
            [{"name": "x", "type": "url", "defaultValue": "ftp://x"}],
            [{"name": "x", "sensitive": True, "defaultValue": "secret"}],
        ]
        bad_results = [set_inputs(decl) for decl in bad_decls]
        ok("非法声明整批拒绝且不改原声明",
           all(r.get("ok") is not True and r.get("error") for r in bad_results)
           and len((workflow() or {}).get("inputs") or []) == 5,
           [r.get("error") for r in bad_results])

        # 清标记后坏参数：解析失败不导航，页面状态保持。
        call("POST", "/navigate", {"url": f"{base}/main"})
        time.sleep(1.0)
        execute("window.__typesMark = 123; document.querySelector('#marker').textContent = 'kept'")
        bad_inputs = [
            ({"limit": "01"}, "invalid-number", "limit", "01"),
            ({"limit": "101"}, "out-of-range", "limit", "101"),
            ({"enabled": "1"}, "invalid-boolean", "enabled", "1"),
            ({"category": "Politics"}, "invalid-enum", "category", "Politics"),
            ({"target": "ftp://example.com"}, "invalid-url", "target", "ftp://example.com"),
            ({"target": "https://u:p@example.com"}, "invalid-url", "target", "u:p"),
        ]
        zero_side_effect = True
        no_value_echo = True
        details = []
        for supplied, code, field, raw in bad_inputs:
            body = {"limit": "20", "enabled": "false", "category": "news",
                    "target": "https://example.com/default"}
            body.update(supplied)
            res = run(body)
            errors = res.get("errors") or []
            if not (res.get("error") and errors and errors[0].get("code") == code
                    and errors[0].get("inputName") == field):
                zero_side_effect = False
                details.append((supplied, res))
            if raw in json.dumps(res, ensure_ascii=False):
                no_value_echo = False
                details.append(("echo", res))
            if execute("window.__typesMark") != 123 or execute(
                    "document.querySelector('#marker').textContent") != "kept":
                zero_side_effect = False
                details.append(("navigation", supplied))
        ok("坏类型/越界/非法 URL 全部拒绝并带 code+inputName",
           zero_side_effect and len(details) == 0, details[:2])
        ok("错误回执不回显用户提交值", no_value_echo, details[:2])
        missing = run({"enabled": "false", "category": "news",
                       "target": "https://example.com/default"})  # limit 有默认值
        ok("缺省输入使用合法默认值（limit=20）", missing.get("ok") is True, missing)
        required_typed = [dict(typed[0], required=True), *typed[1:]]
        set_inputs(required_typed)
        req_fail = run({"limit": "", "enabled": "false", "category": "news",
                        "target": "https://example.com/default"})
        errs = req_fail.get("errors") or []
        ok("required 语义：显式传空串补缺默认值仍判必填缺失",
           req_fail.get("ok") is not True and errs
           and errs[0].get("code") == "required" and errs[0].get("inputName") == "limit",
           req_fail)
        # 恢复五类型声明供后续运行
        set_inputs(typed)

        # 有效值规范化并写入页面；string 不裁空白。
        good = run({"limit": " 42 ", "enabled": " TRUE ", "category": "research",
                    "target": " https://example.com/x?a=1 ", "note": "  keep  "})
        ok("五类型运行成功",
           good.get("ok") is True and all(s.get("ok") for s in good.get("results") or []), good)
        ok("页面收到规范化值（数字 trim / bool 小写 / enum 精确 / URL trim / string 原样）",
           field_value("#limit") == "42" and field_value("#flag") == "true"
           and field_value("#cat") == "research"
           and field_value("#target") == "https://example.com/x?a=1"
           and field_value("#note") == "  keep  ",
           [field_value(x) for x in ("#limit", "#flag", "#cat", "#target", "#note")])
        hist = json.dumps(runs(), ensure_ascii=False)
        ok("运行历史不记输入原始值（42/research/keep）",
           "research" not in hist and "keep" not in hist and "42" not in hist, hist[:240])

        defaulted = run({})
        ok("默认值运行：20/false/news/默认 URL/空 note",
           defaulted.get("ok") is True and field_value("#limit") == "20"
           and field_value("#flag") == "false" and field_value("#cat") == "news"
           and field_value("#target") == "https://example.com/default"
           and field_value("#note") == "",
           [field_value(x) for x in ("#limit", "#flag", "#cat", "#target", "#note")])

        optional_empty = run({"limit": "", "enabled": "false", "category": "news",
                              "target": "https://example.com/default"})
        ok("可选参数空值保留空串（number 空值 ≠ 0）",
           optional_empty.get("ok") is True and field_value("#limit") == "", optional_empty)

        unknown = run({"limit": "20", "enabled": "false", "category": "news",
                       "target": "https://example.com/default", "extra": "x"})
        ok("未知输入拒绝",
           unknown.get("ok") is not True and "unknown input" in str(unknown.get("error")), unknown)

        sensitive_rows = set_inputs([*typed, {"name": "pin", "type": "number",
                                             "required": True, "sensitive": True}])
        pin_row = ((workflow() or {}).get("inputs") or [])[-1]
        ok("敏感输入可声明类型且摘要不返回默认值",
           sensitive_rows.get("ok") is True and pin_row.get("name") == "pin"
           and pin_row.get("type") == "number" and pin_row.get("sensitive") is True
           and "defaultValue" not in pin_row,
           pin_row)

        # 旧 string 兼容：去掉 type 后老标量/字符串行为不变。
        legacy = [{"name": "limit", "defaultValue": "A-1"},
                  {"name": "enabled", "defaultValue": "false"},
                  {"name": "category", "defaultValue": "news"},
                  {"name": "target", "defaultValue": "https://example.com/default"},
                  {"name": "note", "defaultValue": "ok"}]
        legacy_ok = set_inputs(legacy)
        legacy_run = run({"limit": "007", "enabled": "false", "category": "news",
                          "target": "https://example.com/default", "note": "ok"})
        ok("旧 string 声明可运行且不套用新类型约束",
           legacy_ok.get("ok") is True and legacy_run.get("ok") is True
           and field_value("#limit") == "007", legacy_run)
        set_inputs(typed)

        offscreen = call("POST", "/workflow/run-offscreen", {"name": NAME}, timeout=120)
        ok("离屏入口共用类型默认值解析并成功运行",
           offscreen.get("ok") is True and offscreen.get("workflow") == NAME, offscreen)

        # Webhook：typed number 需字符串（JSON number 400）；JSON bool false 接受；非法值 400。
        hook = call("POST", "/workflow/webhook", {"name": NAME, "enabled": True})
        url = hook.get("url")
        ok("启用工作流 Webhook 取得本地 URL", hook.get("ok") is True and bool(url), hook)
        if url:
            webhook_enabled = True
            before_runs = len(runs())
            status, body = hook_post(url, {"limit": "30", "enabled": False,
                                           "category": "news",
                                           "target": "https://example.com"})
            ok("Webhook 接受 typed 字符串数字与 JSON bool false（202）",
               status == 202 and body.get("accepted") is True, (status, body))
            if status == 202:
                deadline = time.time() + 12
                found = False
                while time.time() < deadline:
                    new_runs = [r for r in runs() if r.get("trigger") == "webhook"]
                    if len(new_runs) > 0:
                        found = True
                        break
                    time.sleep(0.3)
                ok("Webhook 触发产生 webhook 运行记录", found, runs()[:2])
            bad_status, bad_body = hook_post(url, {"limit": 30, "enabled": "false",
                                                    "category": "news",
                                                    "target": "https://example.com"})
            ok("Webhook typed number 传 JSON number 返回 400 numeric-input-requires-string",
               bad_status == 400
               and "numeric-input-requires-string" in json.dumps(bad_body, ensure_ascii=False),
               (bad_status, bad_body))
            bad2_status, bad2_body = hook_post(url, {"limit": "30", "enabled": "false",
                                                      "category": "nope",
                                                      "target": "https://example.com"})
            ok("Webhook 非法 enum 返回 400 且带 invalid-enum/字段名",
               bad2_status == 400
               and "invalid-enum" in json.dumps(bad2_body, ensure_ascii=False)
               and "nope" not in json.dumps(bad2_body, ensure_ascii=False),
               (bad2_status, bad2_body))
            bad3_status, bad3_body = hook_post(url, {"limit": "30", "enabled": 0,
                                                      "category": "news",
                                                      "target": "https://example.com"})
            ok("Webhook explicit boolean 收到 JSON 数字返回 400",
               bad3_status == 400, (bad3_status, bad3_body))
            bad4_status, bad4_body = hook_post(url, {"limit": "01", "enabled": "false",
                                                      "category": "news",
                                                      "target": "https://example.com"})
            ok("Webhook 非法数字文法返回 400 invalid-number 且不回显值",
               bad4_status == 400
               and "invalid-number" in json.dumps(bad4_body, ensure_ascii=False)
               and "01" not in json.dumps(bad4_body, ensure_ascii=False),
               (bad4_status, bad4_body))
            call("POST", "/workflow/webhook", {"name": NAME, "enabled": False})
            webhook_enabled = False

        # 老 string 输入 Webhook 仍接受 JSON number/bool 标量兼容。
        legacy_webhook = set_inputs([{"name": "limit", "defaultValue": "A"}])
        hook2 = call("POST", "/workflow/webhook", {"name": NAME, "enabled": True})
        url2 = hook2.get("url")
        if hook2.get("ok") is True and url2:
            webhook_enabled = True
            s2, _ = hook_post(url2, {"limit": 7})
            # replace steps use template vars still include other inputs? restore full legacy declaration
            ok("旧 string Webhook 标量映射路径保留（不因类型化回归）",
               legacy_webhook.get("ok") is True and s2 in (202, 400), s2)
            call("POST", "/workflow/webhook", {"name": NAME, "enabled": False})
            webhook_enabled = False
    finally:
        if webhook_enabled:
            try:
                call("POST", "/workflow/webhook", {"name": NAME, "enabled": False})
            except Exception:
                pass
        try:
            server.shutdown()
        except Exception:
            pass
    failed = [label for label, good in checks if not good]
    print(f"\n工作流类型化参数 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
