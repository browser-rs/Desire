#!/usr/bin/env python3
"""普通页面消费授权 E2E（v0.9.17 ③-1）。

覆盖：
  1) `/purchases/detect` 在本地购物页识别“立即支付 + 合计 ¥1,299.00”；
  2) 单笔限额 100 时，完全访问下点支付被直接拒绝（不弹审批）；
  3) 限额 5000 时强制弹审批，审批卡带商户/金额/币种；允许后写入账本；
  4) 关闭普通页面守卫或加入 allow-list 后，不再强制购买审批。

用法：python3 tests/ordinary-spend-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import http.server
import json
import pathlib
import sys
import tempfile
import threading
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
PAGE_PORT = 18882
MODEL_PORT = 8911
checks = []
state = {"tag": "", "tool_sent": False}


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def sse(handler, events):
    body = "".join("data: " + json.dumps(e) + "\n\n" for e in events).encode()
    handler.send_response(200)
    handler.send_header("Content-Type", "text/event-stream")
    handler.send_header("Content-Length", str(len(body)))
    handler.end_headers()
    handler.wfile.write(body)


class FakeModel(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        length = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(length)
        try:
            payload = json.loads(raw.decode("utf-8"))
        except Exception:
            payload = {}
        blob = json.dumps(payload, ensure_ascii=False)
        tag = state["tag"]
        if tag and tag in blob and not state["tool_sent"]:
            state["tool_sent"] = True
            sse(self, [
                {"id": "x", "model": "fake-ordinary",
                 "choices": [{"index": 0,
                              "delta": {"role": "assistant",
                                        "tool_calls": [{
                                            "index": 0, "id": "call_pay",
                                            "type": "function",
                                            "function": {
                                                "name": "click",
                                                "arguments": json.dumps({"selector": "#pay"}),
                                            }}]},
                              "finish_reason": "tool_calls"}]},
                {"id": "x", "model": "fake-ordinary", "choices": [],
                 "usage": {"prompt_tokens": 120, "completion_tokens": 8}},
            ])
            return
        sse(self, [
            {"id": "x", "model": "fake-ordinary",
             "choices": [{"index": 0,
                          "delta": {"role": "assistant",
                                    "content": "ORDINARY-SPEND-DONE"}}]},
            {"id": "x", "model": "fake-ordinary", "choices": [],
             "usage": {"prompt_tokens": 160, "completion_tokens": 6}},
        ])


class Fixture(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        html = """<html><head><meta charset="utf-8">
<meta property="og:site_name" content="Fixture Shop">
<title>Fixture Shop - Checkout</title></head>
<body><h1>Cart</h1>
<div class="summary"><span>Subtotal</span><span>¥1,199.00</span></div>
<div class="order-total" aria-label="order total">合计 ¥1,299.00</div>
<button id="pay">立即支付</button><button id="more">查看更多</button>
</body></html>"""
        body = html.encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def wait_turn(tag, timeout=60):
    deadline = time.time() + timeout
    while time.time() < deadline:
        body = call("GET", "/agent/messages")
        messages = body.get("messages") or []
        if not body.get("busy"):
            texts = [m.get("content") or "" for m in messages]
            if any(tag in t for t in texts) and any("ORDINARY-SPEND-DONE" in t for t in texts):
                return messages
        time.sleep(0.25)
    return call("GET", "/agent/messages").get("messages") or []


def wait_approval(timeout=30):
    deadline = time.time() + timeout
    while time.time() < deadline:
        body = call("GET", "/agent/approvals")
        if body.get("pending"):
            return body
        time.sleep(0.2)
    return {}


def purchase_records():
    return call("GET", "/purchases").get("records") or []


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-ordinary-spend-"))
    fixture = http.server.ThreadingHTTPServer(("127.0.0.1", PAGE_PORT), Fixture)
    model = http.server.ThreadingHTTPServer(("127.0.0.1", MODEL_PORT), FakeModel)
    threading.Thread(target=fixture.serve_forever, daemon=True).start()
    threading.Thread(target=model.serve_forever, daemon=True).start()

    original_profile = call("GET", "/ai/profiles").get("active")
    original_purchases = call("GET", "/purchases").get("policy") or {}
    original_ordinary = call("GET", "/purchases/ordinary")
    profile_id = None
    conversations = []
    tag_base = f"ordinary-spend-{int(time.time()) % 1000000}"
    try:
        call("POST", "/agent/send", {"text": "/access full"})
        created = call("POST", "/ai/profiles", {
            "name": f"ordinary-spend-{tag_base}",
            "endpoint": f"http://127.0.0.1:{MODEL_PORT}/v1/chat/completions",
            "model": "fake-ordinary",
            "key": "ordinary-spend-key-1234567890",
            "apiFormat": "openai",
        })
        profile_id = created.get("id")
        ok("临时模型档案创建", bool(profile_id), str(created))
        if profile_id:
            call("POST", "/ai/profiles/activate", {"id": profile_id})
        call("POST", "/agent/new", {})

        call("POST", "/navigate", {"url": f"http://127.0.0.1:{PAGE_PORT}/checkout.html"})
        deadline = time.time() + 12
        while time.time() < deadline:
            try:
                ready = call("POST", "/execute", {
                    "js": "document.readyState + '|' + location.href"})
                if "complete|" in (ready.get("result") or ""):
                    break
            except Exception:
                pass
            time.sleep(0.4)
        detected = {}
        deadline = time.time() + 12
        while time.time() < deadline:
            detected = call("POST", "/purchases/detect",
                            {"selector": "#pay", "debug": True})
            if detected.get("detected") is False and detected.get("candidate"):
                break
            if detected.get("candidate"):
                break
            time.sleep(0.5)
        candidate = detected.get("candidate") or {}
        ok("普通页面识别支付按钮与合计",
           candidate.get("detected") is True and candidate.get("amount") == "1299"
           and candidate.get("currency") == "CNY"
           and candidate.get("merchant") == "Fixture Shop", str(detected))

        # 1. 超单笔限额 → 直接拒绝，不弹审批
        call("POST", "/purchases/policy", {
            "enabled": True, "currency": "CNY", "perPurchaseLimit": 100,
            "dailyLimit": None, "monthlyLimit": None,
        })
        state["tag"] = f"{tag_base}-block"
        state["tool_sent"] = False
        call("POST", "/agent/send", {"text": state["tag"]})
        messages = wait_turn(state["tag"])
        blocked = [m.get("content") or "" for m in messages if m.get("role") == "tool"]
        ok("超限：购买被拒且不弹审批",
           any("Purchase blocked" in text and "per-purchase limit" in text for text in blocked)
           and not call("GET", "/agent/approvals").get("pending"),
           str(blocked)[-300:])

        # 2. 限额内 → 强制审批，带商户/金额/币种；允许后写账本
        call("POST", "/purchases/policy", {
            "enabled": True, "currency": "CNY", "perPurchaseLimit": 5000,
            "dailyLimit": None, "monthlyLimit": None,
        })
        state["tag"] = f"{tag_base}-approve"
        state["tool_sent"] = False
        call("POST", "/agent/send", {"text": state["tag"]})
        pending = wait_approval()
        purchase = pending.get("purchase") or {}
        ok("限额内：强制弹购买审批", pending.get("tool") == "click", str(pending)[:300])
        ok("审批卡带商户/金额/币种",
           purchase.get("merchant") == "Fixture Shop"
           and purchase.get("amount") == "1299"
           and purchase.get("currency") == "CNY", str(purchase))
        ok("审批理由说明普通页面识别",
           any("best effort" in note for note in (pending.get("purchaseNotes") or [])),
           str(pending.get("purchaseNotes")))
        resolved = call("POST", "/agent/approvals/resolve", {"decision": "allowOnce"})
        messages = wait_turn(state["tag"])
        ok("允许后回合结束", bool(messages) and not call("GET", "/agent/messages").get("busy"))
        records = purchase_records()
        completed = [r for r in records
                     if r.get("merchant") == "Fixture Shop" and r.get("status") == "completed"]
        ok("允许后账本写入 completed",
           any(r.get("amount") == "1299" and r.get("currency") == "CNY" for r in completed),
           str(completed)[:300])

        # 3. 关闭守卫 → 不再强制购买审批
        call("POST", "/purchases/ordinary", {"enabled": False})
        state["tag"] = f"{tag_base}-off"
        state["tool_sent"] = False
        call("POST", "/agent/send", {"text": state["tag"]})
        pending_off = wait_approval(timeout=10)
        ok("关闭购买守卫后不再弹购买审批（仍有破坏性确认）",
           pending_off.get("pending") is True
           and pending_off.get("purchase") is None
           and bool(pending_off.get("actionNotes")), str(pending_off)[:300])
        call("POST", "/agent/approvals/resolve", {"decision": "deny"})
        wait_turn(state["tag"])

        # 4. allow-list → 跳过识别
        call("POST", "/purchases/ordinary", {"enabled": True, "allowHosts": ["127.0.0.1"]})
        state["tag"] = f"{tag_base}-allow"
        state["tool_sent"] = False
        call("POST", "/agent/send", {"text": state["tag"]})
        pending_allow = wait_approval(timeout=10)
        ok("allow-list 站点跳过购买审批（仍有破坏性确认）",
           pending_allow.get("pending") is True
           and pending_allow.get("purchase") is None
           and bool(pending_allow.get("actionNotes")), str(pending_allow)[:300])
        call("POST", "/agent/approvals/resolve", {"decision": "deny"})
        wait_turn(state["tag"])

        trace = call("GET", "/agent/trace")
        if trace.get("conversation"):
            conversations.append(trace["conversation"])
    finally:
        try:
            call("POST", "/purchases/policy", {
                "enabled": bool(original_purchases.get("enabled")),
                "currency": original_purchases.get("currency") or "USD",
                "perPurchaseLimit": original_purchases.get("perPurchaseLimit"),
                "dailyLimit": original_purchases.get("dailyLimit"),
                "monthlyLimit": original_purchases.get("monthlyLimit"),
                "blockedMerchants": original_purchases.get("blockedMerchants") or [],
                "trustedMerchants": original_purchases.get("trustedMerchants") or [],
            })
        except Exception:
            pass
        try:
            call("POST", "/purchases/ordinary", {
                "enabled": bool(original_ordinary.get("enabled")),
                "allowHosts": original_ordinary.get("allowHosts") or [],
            })
        except Exception:
            pass
        if profile_id:
            try:
                if original_profile:
                    call("POST", "/ai/profiles/activate", {"id": original_profile})
                call("POST", "/ai/profiles/delete", {"id": profile_id})
            except Exception:
                pass
        try:
            call("POST", "/agent/new", {})
            if conversations:
                call("POST", "/conversations/delete", {"ids": conversations})
        except Exception:
            pass
        fixture.shutdown()
        model.shutdown()
        try:
            folder.rmdir()
        except Exception:
            pass

    failed = [label for label, passed in checks if not passed]
    print(f"\n普通页面消费授权 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
