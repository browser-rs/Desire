#!/usr/bin/env python3
"""DPP Studio 校验修复建议与安全草稿补丁 E2E（v0.9.43 F-14）。

覆盖：/dpp/studio/repair/suggest 诊断→建议映射（缺前导 `/`/空项/空白/坏 JSON/
占位符/重复动作/ops）、确定性顺序与幂等、detail 截断/不外泄协议正文；/repair/apply
仅接受 autoFix id、只改 name/hosts/pathPrefixes 并重新校验、重复应用幂等、旧 id/
manual/未知 id 拒绝、错误码；`/dpp/adapters` 与 DPPAdapters 目录前后只读核对；快照
`dppstudiorepair`。封闭实例，无页面数据、不联网、不占前台。

用法：python3 tests/dpp-studio-repair-e2e.py
"""
import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from v0942_e2e_helpers import call, ok, require_hermetic, finish, snapshot_ok  # noqa: E402

GOOD_PROTOCOL = {
    "views": {
        "list": {
            "item": ".job-card",
            "fields": {"title": ".job-title"},
        }
    },
    "signals": {"ready": ".ready"},
    "actions": [
        {"name": "refresh", "effects": "local", "run": "[{\"click\":\".refresh\"}]"}
    ],
}

ALL_SUGGESTIONS = []


def good_payload(**overrides):
    payload = {
        "protocol": GOOD_PROTOCOL,
        "name": "demo",
        "hosts": ["example.com"],
        "pathPrefixes": ["/"],
    }
    payload.update(overrides)
    return payload


def suggest(payload):
    res = call("POST", "/dpp/studio/repair/suggest", payload)
    for item in res.get("suggestions") or []:
        ALL_SUGGESTIONS.append(item)
    return res


def apply(payload, suggestion_id):
    body = dict(payload)
    body["suggestionID"] = suggestion_id
    return call("POST", "/dpp/studio/repair/apply", body)


def by_id(suggestions, suggestion_id):
    for item in suggestions or []:
        if item.get("id") == suggestion_id:
            return item
    return {}


def adapters_snapshot():
    return json.dumps(call("GET", "/dpp/adapters"), sort_keys=True, ensure_ascii=False)


def adapter_files_snapshot(data_dir):
    folder = pathlib.Path(data_dir) / "DPPAdapters"
    if not folder.is_dir():
        return []
    rows = []
    for path in sorted(folder.glob("*.json")):
        st = path.stat()
        rows.append((path.name, st.st_size, st.st_mtime_ns))
    return rows


def main():
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    before_adapters = adapters_snapshot()
    before_files = adapter_files_snapshot(data_dir)
    ok("F-14 setup: 封闭实例就绪，记录 /dpp/adapters 与适配器文件基线",
       bool(data_dir) and before_adapters.startswith("{"), before_adapters[:200])

    # ---- suggest: good / deterministic ----
    good = suggest(good_payload())
    ok("suggest 合法草稿：ok/valid、errors=0、suggestions=[]",
       good.get("ok") is True and good.get("valid") is True
       and good.get("errors") == 0 and good.get("warnings") == 0
       and good.get("suggestions") == [], good)

    slash_payload = good_payload(pathPrefixes=["compose"])
    slash = suggest(slash_payload)
    slash_items = slash.get("suggestions") or []
    slash_id = "path-prefix-invalid:adapter.pathPrefixes[0]:normalizePathPrefixes"
    slash_sug = by_id(slash_items, slash_id)
    ok("suggest 缺前导 /：映射 autoFix normalizePathPrefixes（kind/action/path/autoFixable）",
       slash.get("ok") is True and slash.get("valid") is False
       and slash.get("errors", 0) >= 1
       and slash_sug.get("diagnosticCode") == "path-prefix-invalid"
       and slash_sug.get("path") == "adapter.pathPrefixes[0]"
       and slash_sug.get("severity") == "error"
       and slash_sug.get("kind") == "auto-fix"
       and slash_sug.get("action") == "normalizePathPrefixes"
       and slash_sug.get("autoFixable") is True
       and "compose" in slash_sug.get("detail", "")
       and "/compose" in slash_sug.get("detail", ""), slash_items)
    slash_again = suggest(slash_payload)
    ok("suggest 确定性：重复请求建议列表一致",
       slash_again.get("suggestions") == slash_items, slash_again)
    ok("suggest 建议字段完整且数量/长度预算内",
       len(slash_items) <= 64
       and all(
           {"id", "path", "severity", "kind", "title", "detail", "action", "autoFixable"} <= set(s)
           and len(s.get("detail", "")) <= 240
           and s.get("severity") in ("error", "warning", "info")
           and s.get("kind") in ("auto-fix", "manual")
           and s.get("autoFixable") == (s.get("kind") == "auto-fix")
           for s in slash_items), slash_items)

    # ---- apply: safe patch + revalidation + idempotence ----
    applied = apply(slash_payload, slash_id)
    applied_draft = applied.get("draft") or {}
    applied_report = applied.get("report") or {}
    ok("apply autoFix：返回 patched draft 三字段且重新校验通过",
       applied.get("ok") is True and applied.get("applied") is True
       and applied.get("suggestionID") == slash_id
       and applied_draft == {"name": "demo", "hosts": ["example.com"],
                             "pathPrefixes": ["/compose"]}
       and set(applied_draft.keys()) == {"name", "hosts", "pathPrefixes"}
       and applied_report.get("valid") is True
       and applied_report.get("errors") == 0
       and applied_report.get("diagnostics") == [], applied)
    applied_twice = apply(slash_payload, slash_id)
    ok("apply 同一请求重复调用幂等（draft/report 不变）",
       applied_twice == applied, (applied, applied_twice))
    patched_slash = suggest(good_payload(pathPrefixes=["/compose"]))
    ok("apply 后重校验：原建议消失",
       patched_slash.get("valid") is True
       and patched_slash.get("suggestions") == [], patched_slash)
    stale = apply(good_payload(pathPrefixes=["/compose"]), slash_id)
    ok("apply 已解决/过期 id：拒绝 suggestion-not-found 且零改",
       stale.get("ok") is False and stale.get("code") == "suggestion-not-found"
       and stale.get("error") == "Error: suggestion-not-found"
       and "draft" not in stale, stale)

    # ---- empty path prefixes: remove only bound index ----
    empty_payload = good_payload(pathPrefixes=["", "   ", "/ok"])
    empty = suggest(empty_payload)
    empty_items = empty.get("suggestions") or []
    id0 = "path-prefix-invalid:adapter.pathPrefixes[0]:removeEmptyPathPrefixes"
    id1 = "path-prefix-invalid:adapter.pathPrefixes[1]:removeEmptyPathPrefixes"
    ok("suggest 空白/空 pathPrefixes：映射 autoFix removeEmptyPathPrefixes（按索引顺序）",
       empty.get("ok") is True
       and [s.get("id") for s in empty_items] == [id0, id1]
       and all(s.get("action") == "removeEmptyPathPrefixes"
               and s.get("kind") == "auto-fix" and s.get("autoFixable") is True
               for s in empty_items), empty_items)
    removed0 = apply(empty_payload, id0)
    ok("apply removeEmptyPathPrefixes：只删绑定索引项，其它项与顺序不动",
       removed0.get("ok") is True
       and (removed0.get("draft") or {}).get("pathPrefixes") == ["   ", "/ok"]
       and (removed0.get("report") or {}).get("valid") is False, removed0)
    patched_empty = good_payload(pathPrefixes=["   ", "/ok"])
    stale1 = apply(patched_empty, id1)
    ok("pathPrefixes 多索引 id 绑定：索引左移后旧 id 失效 suggestion-not-found",
       stale1.get("ok") is False and stale1.get("code") == "suggestion-not-found", stale1)
    new_removed = apply(patched_empty,
                        "path-prefix-invalid:adapter.pathPrefixes[0]:removeEmptyPathPrefixes")
    ok("apply 重新生成的建议：删除剩余空白项后 /ok 保留且校验通过",
       new_removed.get("ok") is True
       and (new_removed.get("draft") or {}).get("pathPrefixes") == ["/ok"]
       and (new_removed.get("report") or {}).get("valid") is True, new_removed)

    # ---- multi-index normalize: only bound index changes ----
    multi_payload = good_payload(pathPrefixes=["compose", "/ok", "other"])
    multi = suggest(multi_payload)
    multi_items = multi.get("suggestions") or []
    ok("suggest 多 pathPrefixes：按路径顺序生成 index 0/2 两条 autoFix",
       [s.get("id") for s in multi_items] == [
           "path-prefix-invalid:adapter.pathPrefixes[0]:normalizePathPrefixes",
           "path-prefix-invalid:adapter.pathPrefixes[2]:normalizePathPrefixes",
       ], multi_items)
    id2 = "path-prefix-invalid:adapter.pathPrefixes[2]:normalizePathPrefixes"
    applied2 = apply(multi_payload, id2)
    ok("apply normalizePathPrefixes 仅改绑定 index（其它前缀原样保留）",
       applied2.get("ok") is True
       and (applied2.get("draft") or {}).get("pathPrefixes") == ["compose", "/ok", "/other"],
       applied2)

    # ---- name whitespace normalization ----
    name_payload = good_payload(name=" demo ")
    name_res = suggest(name_payload)
    name_id = "draft:adapter.name:trimName"
    name_sug = by_id(name_res.get("suggestions"), name_id)
    ok("suggest name 首尾空白：独立草稿规范化 autoFix trimName（diagnosticCode=null）",
       name_res.get("valid") is True
       and name_sug.get("diagnosticCode") is None
       and name_sug.get("path") == "adapter.name"
       and name_sug.get("severity") == "info"
       and name_sug.get("kind") == "auto-fix"
       and name_sug.get("action") == "trimName"
       and name_sug.get("autoFixable") is True, name_res)
    name_applied = apply(name_payload, name_id)
    ok("apply trimName：name 去空白、其它字段不动、重校验通过且建议消失",
       name_applied.get("ok") is True
       and (name_applied.get("draft") or {}) == {
           "name": "demo", "hosts": ["example.com"], "pathPrefixes": ["/"]}
       and (name_applied.get("report") or {}).get("valid") is True
       and suggest(good_payload()).get("suggestions") == [], name_applied)

    # ---- hosts whitespace normalization / all-blank manual ----
    host_payload = good_payload(hosts=[" example.com ", "", "  "])
    host_res = suggest(host_payload)
    host_id = "draft:adapter.hosts:normalizeHosts"
    host_sug = by_id(host_res.get("suggestions"), host_id)
    ok("suggest hosts 空白/空项：独立草稿规范化 autoFix normalizeHosts",
       host_res.get("valid") is True
       and host_sug.get("diagnosticCode") is None
       and host_sug.get("path") == "adapter.hosts"
       and host_sug.get("action") == "normalizeHosts"
       and host_sug.get("kind") == "auto-fix"
       and host_sug.get("autoFixable") is True, host_res)
    host_applied = apply(host_payload, host_id)
    ok("apply normalizeHosts：trim+去空项保持顺序并重新校验",
       host_applied.get("ok") is True
       and (host_applied.get("draft") or {}).get("hosts") == ["example.com"]
       and (host_applied.get("report") or {}).get("valid") is True, host_applied)

    blank_host_payload = good_payload(hosts=["", "   "])
    blank_host = suggest(blank_host_payload)
    blank_items = blank_host.get("suggestions") or []
    host_manual = next((s for s in blank_items
                        if s.get("diagnosticCode") == "adapter-host-invalid"), {})
    ok("suggest hosts 全空白：manual 提示 + 独立 normalizeHosts（不猜真实主机）",
       blank_host.get("valid") is False
       and host_manual.get("kind") == "manual"
       and host_manual.get("autoFixable") is False
       and host_manual.get("action") == "manual"
       and by_id(blank_items, host_id).get("kind") == "auto-fix", blank_items)
    manual_apply = apply(blank_host_payload, host_manual.get("id", ""))
    ok("apply manual 建议：not-auto-fixable 且不返回草稿",
       manual_apply.get("ok") is False
       and manual_apply.get("code") == "not-auto-fixable"
       and manual_apply.get("error") == "Error: not-auto-fixable"
       and "draft" not in manual_apply, manual_apply)
    blank_applied = apply(blank_host_payload, host_id)
    ok("apply normalizeHosts 全空白：去空后仍报 adapter-host-invalid（不自动造主机）",
       blank_applied.get("ok") is True
       and (blank_applied.get("draft") or {}).get("hosts") == []
       and (blank_applied.get("report") or {}).get("errors", 0) >= 1
       and any(d.get("code") == "adapter-host-invalid"
               for d in (blank_applied.get("report") or {}).get("diagnostics") or []),
       blank_applied)

    # ---- manual mappings: selector / placeholder / duplicate actions / run / ops ----
    bad_protocol = {
        "views": {"list": {"item": "", "fields": {"title": ""}}},
        "signals": {"ready": "REPLACE_ME"},
        "actions": [
            {"name": "dup", "effects": "local", "run": "[{\"bogus\":\"x\"}]"},
            {"name": "dup", "effects": "local", "run": "not-json"},
            {"name": "", "effects": "local", "run": "[]"},
        ],
    }
    bad_payload = good_payload(protocol=bad_protocol)
    bad = suggest(bad_payload)
    bad_items = bad.get("suggestions") or []
    bad_codes = {s.get("diagnosticCode") for s in bad_items}
    expected_manual = {
        "view-item-empty", "field-selector-empty", "signal-placeholder",
        "action-name-duplicate", "action-name-empty", "action-run-not-array",
        "step-plan-invalid", "action-run-empty",
    }
    ok("suggest 选择器空/占位符/重复动作/坏步骤：全部 manual 不自动猜/改",
       bad.get("ok") is True and bad.get("valid") is False
       and expected_manual <= bad_codes
       and all(s.get("kind") == "manual" and s.get("action") == "manual"
               and s.get("autoFixable") is False
               for s in bad_items if s.get("diagnosticCode") in expected_manual),
       bad_items)

    field_manual = next((s for s in bad_items
                         if s.get("diagnosticCode") == "field-selector-empty"), {})
    field_applied = apply(bad_payload, field_manual.get("id", ""))
    ok("apply 选择器 manual id：拒绝 not-auto-fixable",
       field_manual.get("kind") == "manual"
       and field_applied.get("ok") is False
       and field_applied.get("code") == "not-auto-fixable", field_applied)

    ops_protocol = {
        "profile": "ops",
        "views": {"opsComposer": {"item": ".form", "fields": {"title": ".t"}}},
        "actions": [
            {"name": "opsCompose", "effects": "outbound", "danger": True,
             "run": "[{\"fill\":{\".t\":\"x\"}}]"},
        ],
    }
    ops_res = suggest(good_payload(protocol=ops_protocol))
    ops_items = ops_res.get("suggestions") or []
    ops_codes = {s.get("diagnosticCode") for s in ops_items}
    ok("suggest ops 契约映射 manual（ops-compose-effect/danger）",
       ops_res.get("ok") is True
       and {"ops-compose-effect", "ops-compose-danger"} <= ops_codes
       and all(s.get("kind") == "manual" and s.get("autoFixable") is False
               for s in ops_items if str(s.get("diagnosticCode", "")).startswith("ops-")),
       ops_items)

    # ---- protocol unreadable: report + manual, no crash, no protocol body leak ----
    sentinel = "PROTOCOL-BODY-SENTINEL-F14-DO-NOT-ECHO"
    broken_payload = {
        "protocolText": "{not json " + sentinel,
        "name": "demo", "hosts": ["example.com"], "pathPrefixes": ["/"],
    }
    broken = suggest(broken_payload)
    broken_items = broken.get("suggestions") or []
    broken_sug = next((s for s in broken_items
                       if s.get("diagnosticCode") == "protocol-unreadable"), {})
    ok("suggest 坏协议 JSON：protocol-unreadable 报告 + manual 建议、不崩溃",
       broken.get("ok") is True and broken.get("valid") is False
       and broken_sug.get("kind") == "manual"
       and broken_sug.get("autoFixable") is False
       and len(broken_sug.get("detail", "")) <= 240, broken)
    ok("建议详情不输出协议正文（坏 JSON 哨兵不出现）",
       sentinel not in json.dumps(broken, ensure_ascii=False), broken)
    broken_apply = apply(broken_payload, broken_sug.get("id", ""))
    ok("apply 坏协议上的 manual id：not-auto-fixable",
       broken_apply.get("ok") is False
       and broken_apply.get("code") == "not-auto-fixable", broken_apply)

    # ---- error codes / invalid input ----
    unknown = apply(slash_payload, "unknown:path:action")
    ok("apply 未知 id：suggestion-not-found + 统一 Error 前缀",
       unknown.get("ok") is False and unknown.get("code") == "suggestion-not-found"
       and unknown.get("error") == "Error: suggestion-not-found", unknown)
    missing = call("POST", "/dpp/studio/repair/apply", slash_payload)
    ok("apply 缺少 suggestionID：invalid-input",
       missing.get("ok") is False and missing.get("code") == "invalid-input"
       and missing.get("error") == "Error: invalid-input", missing)
    wrong_type_id = call("POST", "/dpp/studio/repair/apply", {
        **slash_payload, "suggestionID": 123})
    ok("apply suggestionID 非字符串：invalid-input",
       wrong_type_id.get("ok") is False and wrong_type_id.get("code") == "invalid-input",
       wrong_type_id)
    bad_name = suggest(good_payload(name=123))
    bad_hosts = suggest(good_payload(hosts="example.com"))
    ok("suggest 字段类型非法：invalid-input（name/hosts）",
       bad_name.get("ok") is False and bad_name.get("code") == "invalid-input"
       and bad_name.get("error") == "Error: invalid-input"
       and bad_hosts.get("ok") is False and bad_hosts.get("code") == "invalid-input",
       (bad_name, bad_hosts))
    empty_name_hosts = suggest(good_payload(name="", hosts=[]))
    ok("suggest 空名称/空主机：报告错误并给 manual 建议",
       empty_name_hosts.get("ok") is True and empty_name_hosts.get("valid") is False
       and any(s.get("diagnosticCode") == "adapter-name-empty"
               and s.get("kind") == "manual"
               for s in empty_name_hosts.get("suggestions") or [])
       and any(s.get("diagnosticCode") == "adapter-host-invalid"
               and s.get("kind") == "manual"
               for s in empty_name_hosts.get("suggestions") or []), empty_name_hosts)

    # ---- suggestions budget across all collected responses ----
    ok("全部响应建议：detail ≤240、kind/action 合法、id 非空",
       len(ALL_SUGGESTIONS) >= 8
       and all(s.get("id") and len(s.get("detail", "")) <= 240
               and s.get("kind") in ("auto-fix", "manual")
               for s in ALL_SUGGESTIONS), len(ALL_SUGGESTIONS))

    # ---- read-only: adapters / files unchanged ----
    after_adapters = adapters_snapshot()
    after_files = adapter_files_snapshot(data_dir)
    ok("只读核对：/dpp/adapters 前后完全一致",
       after_adapters == before_adapters, (before_adapters[:200], after_adapters[:200]))
    ok("只读核对：DPPAdapters 目录文件（名称/大小/mtime）未被写",
       after_files == before_files, (before_files, after_files))

    # ---- snapshot fixture ----
    snap, snap_ok = snapshot_ok("dppstudiorepair")
    ok("快照 dppstudiorepair 产出 PNG",
       snap_ok and snap.get("width", 0) > 100 and snap.get("height", 0) > 100, snap)

    return finish()


if __name__ == "__main__":
    sys.exit(main())
