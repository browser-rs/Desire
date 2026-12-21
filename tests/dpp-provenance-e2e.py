#!/usr/bin/env python3
"""F-17 DPP 生效声明来源/优先级检查器 E2E（v0.9.47）。

封闭实例：安装同 host 适配包 + L2 页面；/protocol/inspect 返回 provenance
（page:L2 / adapter / shadowed / candidates / verified），不泄漏内部键；DevTools
DPP 快照；清理适配包/标签。不占前台。
"""
import http.server
import json
import pathlib
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []

PROTOCOL = {
    "protocol": "desire/1",
    "profile": "prov-fixture",
    "views": {
        "items": {"item": "#item", "fields": {"title": {"selector": "#title"}}},
        "shared": {"item": "#shared", "fields": {"v": "#v"}},
    },
    "actions": [{"name": "ping", "description": "page ping", "effects": "local",
                 "run": [{"click": "#go"}]}],
}
PAGE = """<!doctype html><html><head><meta charset="utf-8"><title>Provenance Fixture</title>
<script type="application/x-desire+json">%s</script></head>
<body><div id="item"><span id="title">Hello</span></div><div id="shared"><span id="v">1</span></div>
<button id="go">Go</button></body></html>""" % json.dumps(PROTOCOL, ensure_ascii=False)


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:600]}"), flush=True)


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        body = PAGE.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def wait_for(fn, timeout=10):
    end = time.time() + timeout
    while time.time() < end:
        try:
            value = fn()
            if value:
                return value
        except Exception:
            pass
        time.sleep(0.25)
    return None


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例")
        return 2
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    port = server.server_address[1]
    threading.Thread(target=server.serve_forever, daemon=True).start()
    tag = uuid.uuid4().hex[:6]
    adapter_name = f"prov-adapter-{tag}"
    adapter_path = pathlib.Path(tempfile.mkdtemp(prefix="dpp-prov-")) / "adapter.json"
    adapter = {
        "format": "desire/adapter-1",
        "name": adapter_name,
        "hosts": ["127.0.0.1"],
        "pathPrefixes": [f"/{tag}"],
        "notes": "provenance fixture",
        "protocolBody": {
            "protocolVersion": "desire/1",
            "views": {
                "shared": {"item": "#other", "fields": {"v": "#other-v"}},
                "adapterOnly": {"item": "#adapter", "fields": {"a": "#a"}},
            },
            "actions": [
                {"name": "ping", "description": "adapter ping", "effects": "local",
                 "run": [{"click": "#adapt"}]},
                {"name": "adapterAct", "description": "adapter only", "effects": "local",
                 "run": [{"click": "#adapt"}]},
            ],
            "signals": {"adapterSignal": "#sig"},
            "contentMain": "main.adapter",
        },
    }
    adapter_path.write_text(json.dumps(adapter, ensure_ascii=False, indent=2), encoding="utf-8")
    installed = False
    navigated = False
    try:
        imp = call("POST", "/dpp/adapters/import", {"path": str(adapter_path)})
        ok("F-17 适配包导入", imp.get("ok") is True, imp)
        installed = imp.get("ok") is True
        url = f"http://127.0.0.1:{port}/{tag}/page?x=1"
        nav = call("POST", "/navigate", {"url": url})
        navigated = nav.get("ok") is True or "error" not in nav
        inspected = wait_for(lambda: (lambda r: r if r.get("declared") else None)(
            call("GET", "/protocol/inspect")), 12)
        ok("F-17 fixture 页协议可读", inspected is not None, call("GET", "/protocol/inspect"))
        if not inspected:
            return 1
        prov = inspected.get("provenance") or {}
        ok("F-17 provenance verified", prov.get("verified") is True, prov)
        ok("F-17 pageLayer L2", prov.get("pageLayer") == "L2", prov.get("pageLayer"))
        ok("F-17 adapter applied/current", prov.get("adapterApplied") == adapter_name
           and prov.get("adapterCurrent") == adapter_name, prov)
        cands = prov.get("adapterCandidates") or []
        ok("F-17 adapter candidate selected", any(c.get("name") == adapter_name and c.get("selected") is True
                                                for c in cands), cands)
        views = (prov.get("collections") or {}).get("views") or {}
        actions = (prov.get("collections") or {}).get("actions") or {}
        ok("F-17 views 来源 page:L2 / adapter", views.get("items") == "page:L2"
           and views.get("shared") == "page:L2"
           and views.get("adapterOnly") == f"adapter:{adapter_name}", views)
        ok("F-17 actions 来源/遮盖", actions.get("ping") == "page:L2"
           and actions.get("adapterAct") == f"adapter:{adapter_name}", actions)
        shadows = prov.get("shadowed") or []
        ok("F-17 shadowed 记录", any(s.get("collection") == "views" and s.get("key") == "shared"
                                   and s.get("winner") == "page:L2"
                                   and s.get("loser") == f"adapter:{adapter_name}" for s in shadows)
           and any(s.get("collection") == "actions" and s.get("key") == "ping" for s in shadows), shadows)
        ok("F-17 provenance 不含内部键", "__declaredSource" not in json.dumps(inspected, ensure_ascii=False))
        raw = call("GET", "/protocol/inspect")
        ok("F-17 既有 inspect 字段不变", raw.get("declared") is True
           and raw.get("adapter") == adapter_name and isinstance(raw.get("views"), dict)
           and isinstance(raw.get("actions"), list), raw.keys())
        snap = call("GET", "/panel/snapshot?name=devtools&tab=dpp", timeout=60)
        ok("F-17 DevTools DPP 快照", snap.get("panel") == "DPP" and pathlib.Path(snap.get("path", "")).is_file(),
           snap)
        # 局部兜底：禁用适配器后候选状态改变但不改页面已解析结果；恢复启用
        call("POST", "/dpp/adapters/toggle", {"name": adapter_name, "enabled": False})
        ok("F-17 toggle adapter 不影响已解析协议", call("GET", "/protocol/inspect").get("declared") is True)
        call("POST", "/dpp/adapters/toggle", {"name": adapter_name, "enabled": True})
        passed = sum(1 for _, cond in checks if cond)
        print(f"\ndpp-provenance E2E: {passed}/{len(checks)} passed")
        return 0 if passed == len(checks) else 1
    finally:
        if installed:
            try:
                call("POST", "/dpp/adapters/remove", {"name": adapter_name})
            except Exception:
                pass
        try:
            adapter_path.unlink(missing_ok=True)
            adapter_path.parent.rmdir()
        except Exception:
            pass
        server.shutdown()
        server.server_close()


if __name__ == "__main__":
    sys.exit(main())
