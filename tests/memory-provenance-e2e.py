#!/usr/bin/env python3
"""记忆来源/档案/站点可追溯 E2E（v0.9.33 A-02）。

覆盖：/memory 输出来源/档案字段、add 接受显式 origin/source/sourceConversationID、
invalid-origin 拒绝、scope 显式纠正（global/site/unchanged/invalid/fact-not-found）、
旧行为保留（summaries 数字 / summaryRefs 数组）、站点记忆开关不删事实、
memoryprovenance 快照。

用法：python3 tests/memory-provenance-e2e.py（bash tests/run-targeted.sh memory-provenance）
前置：封闭实例（run-targeted 起）。不占前台。
"""
import json
import pathlib
import sys
import time
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []
created = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"))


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


def facts():
    return call("GET", "/memory").get("facts") or []


def row_for(content):
    return next((f for f in facts() if f.get("content") == content), None)


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    tag = str(int(time.time() * 1000))
    conv_id = "11111111-1111-4111-8111-111111111111"
    try:
        tagline = f"memory provenance e2e user {tag}"
        added = call("POST", "/memory/facts/add", {
            "content": tagline, "category": "preference", "origin": "user"})
        row = row_for(tagline)
        if row:
            created.append(row.get("id"))
        ok("手动添加：origin=user 且回显",
           added.get("ok") is True and added.get("origin") == "user"
           and row is not None and row.get("origin") == "user", (added, row))
        ok("快照字段含 profileName/scope/source/sourceConversationID/updatedAt",
           row is not None and row.get("profileName") == "Default"
           and row.get("scope") == "global" and row.get("source") == ""
           and row.get("sourceConversationID") == "" and row.get("updatedAt"),
           row)

        conv_line = f"memory provenance e2e conversation {tag}"
        added_conv = call("POST", "/memory/facts/add", {
            "content": conv_line, "category": "fact", "origin": "conversation",
            "source": "周报整理", "sourceConversationID": conv_id})
        conv_row = row_for(conv_line)
        if conv_row:
            created.append(conv_row.get("id"))
        ok("会话来源写入保留 origin/source/会话 ID",
           added_conv.get("ok") is True and conv_row is not None
           and conv_row.get("origin") == "conversation"
           and conv_row.get("source") == "周报整理"
           and conv_row.get("sourceConversationID") == conv_id, (added_conv, conv_row))

        bad_line = f"memory provenance e2e invalid origin {tag}"
        bad = call("POST", "/memory/facts/add", {
            "content": bad_line, "origin": "made-up"})
        ok("非法 origin 拒绝且不写入",
           bad.get("ok") is False and bad.get("code") == "invalid-origin"
           and row_for(bad_line) is None, bad)

        site_line = f"memory provenance e2e site {tag}"
        add_site = call("POST", "/memory/facts/add", {
            "content": site_line, "category": "fact", "scope": "Example.COM",
            "origin": "agent-tool", "source": "agent-tool"})
        site_row = row_for(site_line)
        if site_row:
            created.append(site_row.get("id"))
        ok("站点事实 scope 归一且来源码正确",
           add_site.get("ok") is True and site_row is not None
           and site_row.get("scope") == "example.com"
           and site_row.get("origin") == "agent-tool", (add_site, site_row))
        site_id = (site_row or {}).get("id") or ""

        moved = call("POST", "/memory/facts/scope", {
            "id": site_id, "scope": "global"})
        ok("显式范围纠正：site → global 成功",
           moved.get("ok") is True and moved.get("scope") == "global"
           and (row_for(site_line) or {}).get("scope") == "global", moved)
        unchanged = call("POST", "/memory/facts/scope", {
            "id": site_id, "scope": "global"})
        ok("范围未变返回 scope-unchanged",
           unchanged.get("ok") is False and unchanged.get("code") == "scope-unchanged",
           unchanged)
        invalid = call("POST", "/memory/facts/scope", {
            "id": site_id, "scope": "bad host/path"})
        ok("非法范围返回 invalid-scope 且原值不变",
           invalid.get("ok") is False and invalid.get("code") == "invalid-scope"
           and (row_for(site_line) or {}).get("scope") == "global", invalid)
        back_site = call("POST", "/memory/facts/scope", {
            "id": site_id, "scope": "docs.example.com"})
        ok("显式范围纠正：global → 站点成功",
           back_site.get("ok") is True and back_site.get("scope") == "docs.example.com"
           and (row_for(site_line) or {}).get("scope") == "docs.example.com",
           back_site)

        missing = call("POST", "/memory/facts/scope", {
            "id": "00000000-0000-4000-8000-000000000000", "scope": "example.com"})
        bad_id = call("POST", "/memory/facts/scope", {"id": "nope", "scope": "example.com"})
        ok("未知/坏事实 id 返回 fact-not-found",
           missing.get("ok") is False and missing.get("code") == "fact-not-found"
           and bad_id.get("ok") is False and bad_id.get("code") == "fact-not-found",
           (missing, bad_id))

        call("POST", "/memory/site", {"host": "example.com", "disabled": True})
        disabled_row = row_for(site_line)
        call("POST", "/memory/site", {"host": "example.com", "disabled": False})
        ok("站点记忆开关不改事实 scope/内容",
           disabled_row is not None and disabled_row.get("scope") == "docs.example.com"
           and disabled_row.get("content") == site_line, disabled_row)

        snap = call("GET", "/memory")
        ok("/memory 保留 summaries 数字并新增 summaryRefs 数组",
           isinstance(snap.get("summaries"), int)
           and isinstance(snap.get("summaryRefs"), list), snap)
        ok("/memory 仍可列出新事实",
           row_for(tagline) is not None and row_for(conv_line) is not None, tagline)

        panel = call("GET", "/panel/snapshot?name=memoryprovenance&width=560&height=220")
        ok("memoryprovenance 离屏快照可拍",
           bool(panel.get("path")) and pathlib.Path(panel.get("path", "")).is_file()
           and panel.get("origin") == "conversation"
           and panel.get("activation") == "site-disabled", panel)
    finally:
        for fid in created:
            if fid:
                call("POST", "/memory/facts/delete", {"id": fid})
        call("POST", "/memory/site", {"host": "example.com", "disabled": False})
    failed = [label for label, passed in checks if not passed]
    print(f"\n记忆来源追溯 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
