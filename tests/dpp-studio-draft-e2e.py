#!/usr/bin/env python3
"""DPP Studio 本地草稿恢复与保存前差异/风险审查 E2E（v0.9.45 F-16）。

覆盖：/dpp/studio/drafts|detail|save|discard|diff（本地草稿 upsert/列表元数据/
详情/部分字段更新/大小与字段校验/错误码/confirm 门禁/损坏草稿跳过+loadWarning/
20 条上限裁旧）；diff 复用历史 diff 输出 hosts/pathPrefixes/actions/download/riskFlags，
baseChanged 警告、新适配器 validation、protocol-unreadable；草稿操作全程不改
DPPAdapters/启停/历史；快照 `dppstudiodraft`。封闭实例，本地文件仅自建临时夹具，
不联网/不占前台。

用法：python3 tests/dpp-studio-draft-e2e.py
（bash tests/run-targeted.sh dpp-studio-draft）
"""
import hashlib
import json
import pathlib
import shutil
import sys
import tempfile
import time
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from v0942_e2e_helpers import call, finish, ok, require_hermetic, snapshot_ok  # noqa: E402

INSTALLED_PROTOCOL = {
    "views": {"list": {"item": ".card", "fields": {"title": ".title"}}},
    "signals": {"ready": ".ready"},
    "actions": [
        {"name": "refresh", "effects": "local", "run": "[{\"click\":\".refresh\"}]"}
    ],
}
DRAFT_PROTOCOL = {
    "views": {"list": {"item": ".card", "fields": {"title": ".headline"}}},
    "signals": {"ready": ".ready"},
    "actions": [
        {"name": "refresh", "effects": "local",
         "run": "[{\"click\":\".refresh\"},{\"fill\":{\"#x\":\"a\"}}]"},
        {"name": "opsCompose", "effects": "local", "run": "[{\"click\":\".compose\"}]"},
    ],
}


def draft_key(base_name, initial_host):
    base = (base_name or "").strip().lower()
    host = (initial_host or "").strip().lower()
    raw = "new" if (not base and not host) else f"{base}|{host}"
    return hashlib.sha256(raw.encode()).hexdigest()


def file_sha(path):
    p = pathlib.Path(path)
    return hashlib.sha256(p.read_bytes()).hexdigest() if p.is_file() else ""


def draft_dir(data_dir):
    return pathlib.Path(data_dir) / "dpp-studio-drafts"


def list_drafts():
    return call("GET", "/dpp/studio/drafts")


def main() -> int:
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    data_path = pathlib.Path(data_dir)
    tag = uuid.uuid4().hex[:8]
    name = "studiodraft-" + tag
    host = "demo-" + tag + ".example"
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-f16-", dir=data_path))
    created_keys = set()
    corrupt_file = None
    adapter_created = False
    adapter_file = data_path / "DPPAdapters" / (name + ".json")
    history_dir = data_path / "dpp-adapter-history" / name
    before_adapters = json.dumps(call("GET", "/dpp/adapters"), sort_keys=True)
    before_hist = json.dumps(call("GET", "/dpp/adapters/history?name=" + name),
                             sort_keys=True)
    baseline = list_drafts()
    baseline_count = baseline.get("count") if baseline.get("ok") is True else None
    ok("F-16 setup：封闭实例就绪，草稿列表可读且记录基线",
       baseline.get("ok") is True and isinstance(baseline_count, int)
       and isinstance(baseline.get("drafts"), list), baseline)

    try:
        # ---- seed installed adapter (disabled) ----
        adapter_doc = {
            "format": "desire/adapter-1",
            "name": name,
            "version": 1,
            "hosts": [host],
            "pathPrefixes": ["/demo/"],
            "notes": "installed notes",
            "protocolBody": INSTALLED_PROTOCOL,
            "download": {"detail": "regex:a", "perPage": "one"},
        }
        seed = work / "installed.json"
        seed.write_text(json.dumps(adapter_doc))
        imported = call("POST", "/dpp/adapters/import", {"path": str(seed)})
        adapter_created = imported.get("ok") is True
        adapter_file = data_path / "DPPAdapters" / (name + ".json")
        if imported.get("ok") is True and imported.get("enabled") is not False:
            toggled = call("POST", "/dpp/adapters/toggle",
                           {"name": name, "enabled": False})
            if toggled.get("ok") is True and toggled.get("enabled") is False:
                imported["enabled"] = False
        adapter_sha = file_sha(adapter_file)
        ok("F-16 seed：导入并禁用测试适配器",
           imported.get("ok") is True and imported.get("enabled") is False
           and adapter_file.is_file(), imported)
        installed_before = json.dumps(call("GET", "/dpp/adapters"), sort_keys=True)

        # ---- save draft ----
        sentinel = "SENTINEL-" + tag
        payload = {
            "baseName": name,
            "initialHost": host,
            "name": name,
            "hostsRaw": f"{host}, www.{host}",
            "pathPrefixesRaw": "/new/",
            "notes": f"draft notes {sentinel}",
            "protocolText": json.dumps(DRAFT_PROTOCOL),
            "downloadEnabled": True,
            "downloadText": json.dumps({"detail": "regex:b", "perPage": "one"}),
        }
        saved = call("POST", "/dpp/studio/drafts/save", payload)
        key = saved.get("key")
        if isinstance(key, str):
            created_keys.add(key)
        ok("F-16 save：保存草稿返回元数据（key/key baseName/baseChanged=false/bytes/contentHash）",
           saved.get("ok") is True and isinstance(key, str) and len(key) == 64
           and saved.get("baseName") == name
           and saved.get("initialHost") == host
           and saved.get("baseChanged") is False
           and isinstance(saved.get("bytes"), int) and saved.get("bytes", 0) > 0
           and isinstance(saved.get("contentHash"), str)
           and len(saved.get("contentHash", "")) == 64
           and saved.get("updatedAtISO", "").find(".") > 0, saved)
        ok("F-16 save：key 为规范化 baseName|initialHost 哈希",
           key == draft_key(name, host), (key, draft_key(name, host)))

        # ---- list metadata only ----
        listed = list_drafts()
        rows = listed.get("drafts") or []
        row = next((r for r in rows if r.get("key") == key), {})
        ok("F-16 list：新增草稿出现在列表且基线+1",
           listed.get("ok") is True and listed.get("count") == baseline_count + 1
           and row.get("name") == name and row.get("hosts") == [host, "www." + host]
           and row.get("baseChanged") is False
           and isinstance(row.get("updatedAt"), (int, float))
           and row.get("updatedAtISO", "").find(".") > 0, listed)
        ok("F-16 list：元数据不含敏感正文/notes/protocol",
           "SENTINEL" not in json.dumps(listed)
           and not ({"notes", "protocolText", "downloadText"} & set(row.keys()))
           and "protocolText" not in json.dumps(listed), row)

        # ---- detail ----
        detail = call("GET", "/dpp/studio/drafts/detail?key=" + key)
        ok("F-16 detail：返回草稿全部可编辑字段",
           detail.get("ok") is True and detail.get("schema") == "dpp-studio-draft/1"
           and detail.get("key") == key and detail.get("baseName") == name
           and detail.get("initialHost") == host
           and detail.get("name") == name
           and detail.get("hostsRaw") == payload["hostsRaw"]
           and detail.get("pathPrefixesRaw") == "/new/"
           and detail.get("notes") == payload["notes"]
           and detail.get("protocolText") == payload["protocolText"]
           and detail.get("downloadEnabled") is True
           and detail.get("downloadText") == payload["downloadText"]
           and detail.get("contentHash") == saved.get("contentHash")
           and detail.get("baseFingerprint"), detail)
        fp = detail.get("baseFingerprint")

        # ---- zero adapter side effects ----
        after_adapters = json.dumps(call("GET", "/dpp/adapters"), sort_keys=True)
        ok("F-16 边界：草稿保存不改适配器文件/列表/启停/历史",
           file_sha(adapter_file) == adapter_sha
           and after_adapters == installed_before
           and not history_dir.exists(), (after_adapters[:120],))

        # ---- diff installed ----
        diff = call("POST", "/dpp/studio/drafts/diff", {"key": key})
        proto = diff.get("protocol") or {}
        flags = {f.get("code") for f in (diff.get("riskFlags") or [])}
        ok("F-16 diff：复用历史 diff 基本字段/baseChanged=false/newAdapter=false",
           diff.get("ok") is True and diff.get("baseChanged") is False
           and diff.get("newAdapter") is False
           and diff.get("installedName") == name
           and diff.get("protocolUnreadable") is False, diff)
        ok("F-16 diff：hosts 新增 / pathPrefixes 移除与新增",
           (diff.get("hosts") or {}).get("added") == ["www." + host]
           and (diff.get("pathPrefixes") or {}).get("removed") == ["/demo/"]
           and (diff.get("pathPrefixes") or {}).get("added") == ["/new/"],
           (diff.get("hosts"), diff.get("pathPrefixes")))
        ok("F-16 diff：views 变更 / actions 新增与变更",
           (proto.get("views") or {}).get("changed") == ["list"]
           and (proto.get("actions") or {}).get("added") == ["opsCompose"]
           and (proto.get("actions") or {}).get("changed") == ["refresh"], proto)
        ok("F-16 diff：下载变化与 riskFlags 完整",
           (diff.get("download") or {}).get("changed") is True
           and any(f.get("field") == "detail"
                   for f in ((diff.get("download") or {}).get("fields") or []))
           and {"hosts-expanded", "path-prefix-removed", "new-actions",
                "actions-changed", "download-rules-changed"}.issubset(flags), flags)
        ok("F-16 diff：摘要 tokens 存在且只读（列表/适配器不变）",
           isinstance(diff.get("summary"), list)
           and "+1 host" in diff.get("summary")
           and "+1 action" in diff.get("summary")
           and file_sha(adapter_file) == adapter_sha
           and list_drafts().get("count") == baseline_count + 1, diff.get("summary"))

        # diff with explicit installedName
        diff_explicit = call("POST", "/dpp/studio/drafts/diff",
                             {"key": key, "installedName": name})
        ok("F-16 diff：显式 installedName 结果一致",
           diff_explicit.get("ok") is True
           and diff_explicit.get("installedName") == name
           and diff_explicit.get("hosts", {}).get("added") == ["www." + host],
           diff_explicit)

        # ---- baseChanged via explicit stale baseFingerprint (no adapter mutation) ----
        saved_stale = call("POST", "/dpp/studio/drafts/save", {
            **payload, "key": key, "baseFingerprint": "stale-fingerprint-" + tag})
        created_keys.add(key)
        base_changed = call("POST", "/dpp/studio/drafts/diff", {"key": key})
        bc_flags = {f.get("code") for f in (base_changed.get("riskFlags") or [])}
        ok("F-16 baseChanged：底稿指纹不符 → baseChanged + base-changed warning",
           saved_stale.get("ok") is True and saved_stale.get("baseChanged") is True
           and base_changed.get("ok") is True
           and base_changed.get("baseChanged") is True
           and "base-changed" in bc_flags, (saved_stale, base_changed))
        # restore fingerprint for other checks
        call("POST", "/dpp/studio/drafts/save", {
            **payload, "key": key, "baseFingerprint": fp})

        # ---- partial update by key merges fields ----
        partial = call("POST", "/dpp/studio/drafts/save",
                       {"key": key, "notes": "updated notes", "downloadText": "{}"})
        partial_detail = call("GET", "/dpp/studio/drafts/detail?key=" + key)
        ok("F-16 save 部分更新：按 key 合并字段且保留其它字段",
           partial.get("ok") is True
           and partial.get("contentHash") != saved.get("contentHash")
           and partial_detail.get("notes") == "updated notes"
           and partial_detail.get("hostsRaw") == payload["hostsRaw"]
           and partial_detail.get("protocolText") == payload["protocolText"]
           and partial_detail.get("downloadText") == "{}"
           and partial_detail.get("baseFingerprint") == fp, partial_detail)
        mismatched = call("POST", "/dpp/studio/drafts/save", {
            **payload, "key": key, "baseName": "other-" + tag,
            "initialHost": "other.example", "name": "other"})
        ok("F-16 save：key 与上下文哈希不符 → invalid-key 且不覆盖",
           mismatched.get("ok") is False and mismatched.get("code") == "invalid-key"
           and mismatched.get("error") == "Error: invalid-key"
           and call("GET", "/dpp/studio/drafts/detail?key=" + key).get("notes")
           == "updated notes", mismatched)

        # ---- new adapter diff ----
        new_host = "new-" + tag + ".example"
        new_saved = call("POST", "/dpp/studio/drafts/save", {
            "initialHost": new_host,
            "name": "new-adapter-" + tag,
            "hostsRaw": new_host,
            "pathPrefixesRaw": "missing-slash",
            "notes": "",
            "protocolText": json.dumps(INSTALLED_PROTOCOL),
            "downloadEnabled": False,
            "downloadText": "{}",
        })
        new_key = new_saved.get("key")
        if isinstance(new_key, str):
            created_keys.add(new_key)
        new_diff = call("POST", "/dpp/studio/drafts/diff", {"key": new_key})
        ok("F-16 新适配器：newAdapter=true、validation 摘要、无历史 report",
           new_saved.get("ok") is True and new_key == draft_key("", new_host)
           and new_diff.get("ok") is True and new_diff.get("newAdapter") is True
           and new_diff.get("baseChanged") is False
           and "metadata" not in new_diff
           and isinstance(new_diff.get("validation"), dict)
           and new_diff.get("validation", {}).get("valid") is False
           and any(d.get("code") == "path-prefix-invalid"
                   for d in (new_diff.get("validation", {}).get("diagnostics") or []))
           and any(f.get("code") == "path-prefix-invalid"
                   for f in (new_diff.get("riskFlags") or [])), new_diff)

        # ---- protocol-unreadable ----
        bad_host = "bad-" + tag + ".example"
        bad_saved = call("POST", "/dpp/studio/drafts/save", {
            "initialHost": bad_host, "name": "bad-" + tag,
            "hostsRaw": bad_host, "pathPrefixesRaw": "/",
            "protocolText": "{\"views\":", "downloadEnabled": False,
            "downloadText": "{}",
        })
        bad_key = bad_saved.get("key")
        if isinstance(bad_key, str):
            created_keys.add(bad_key)
        bad_diff = call("POST", "/dpp/studio/drafts/diff", {"key": bad_key})
        ok("F-16 半截协议：草稿可保存，diff → protocol-unreadable + issues/diagnostics",
           bad_saved.get("ok") is True and bad_diff.get("ok") is False
           and bad_diff.get("code") == "protocol-unreadable"
           and bad_diff.get("error") == "Error: protocol-unreadable"
           and bad_diff.get("protocolUnreadable") is True
           and isinstance(bad_diff.get("issues"), list) and bad_diff.get("issues")
           and any(d.get("code") == "protocol-unreadable"
                   for d in (bad_diff.get("diagnostics") or [])), bad_diff)

        # ---- discard ----
        discard_key = draft_key("discard-" + tag, "discard.example")
        curated = call("POST", "/dpp/studio/drafts/save", {
            "baseName": "discard-" + tag, "initialHost": "discard.example",
            "name": "discard-" + tag, "hostsRaw": "discard.example",
            "pathPrefixesRaw": "/", "protocolText": json.dumps(INSTALLED_PROTOCOL),
            "downloadEnabled": False, "downloadText": "{}"})
        created_keys.add(discard_key)
        no_confirm = call("POST", "/dpp/studio/drafts/discard", {"key": discard_key})
        false_confirm = call("POST", "/dpp/studio/drafts/discard",
                             {"key": discard_key, "confirm": False})
        discarded = call("POST", "/dpp/studio/drafts/discard",
                         {"key": discard_key, "confirm": True})
        gone_detail = call("GET", "/dpp/studio/drafts/detail?key=" + discard_key)
        discarded_again = call("POST", "/dpp/studio/drafts/discard",
                               {"key": discard_key, "confirm": True})
        ok("F-16 discard：缺/假 confirm 拒绝，confirm=true 删除，再读/再删 draft-not-found",
           curated.get("ok") is True and curated.get("key") == discard_key
           and no_confirm.get("ok") is False and no_confirm.get("code") == "invalid-input"
           and false_confirm.get("ok") is False
           and false_confirm.get("code") == "invalid-input"
           and discarded.get("ok") is True and discarded.get("discarded") is True
           and gone_detail.get("ok") is False
           and gone_detail.get("code") == "draft-not-found"
           and discarded_again.get("ok") is False
           and discarded_again.get("code") == "draft-not-found",
           (no_confirm, false_confirm, discarded, gone_detail, discarded_again))

        # ---- validation / error codes ----
        bad_key_detail = call("GET", "/dpp/studio/drafts/detail?key=abc")
        bad_key_diff = call("POST", "/dpp/studio/drafts/diff", {"key": "bad-key"})
        bad_key_discard = call("POST", "/dpp/studio/drafts/discard",
                               {"key": "bad-key", "confirm": True})
        missing_detail = call("GET", "/dpp/studio/drafts/detail?key=" + draft_key("nope", "x"))
        ok("F-16 错误码：非法 key → invalid-key；缺失草稿 → draft-not-found",
           bad_key_detail.get("code") == "invalid-key"
           and bad_key_diff.get("code") == "invalid-key"
           and bad_key_discard.get("code") == "invalid-key"
           and missing_detail.get("ok") is False
           and missing_detail.get("code") == "draft-not-found", (bad_key_detail, missing_detail))
        wrong_type = call("POST", "/dpp/studio/drafts/save", {"name": 123})
        big_notes = call("POST", "/dpp/studio/drafts/save", {
            "baseName": "too-large-" + tag, "initialHost": "x.example",
            "name": "too-large", "hostsRaw": "x.example",
            "notes": "a" * 8193, "protocolText": "{}",
            "downloadEnabled": False, "downloadText": "{}"})
        big_proto = call("POST", "/dpp/studio/drafts/save", {
            "baseName": "too-proto-" + tag, "initialHost": "x.example",
            "name": "too-proto", "hostsRaw": "x.example",
            "protocolText": "x" * 409601,
            "downloadEnabled": False, "downloadText": "{}"})
        long_name = call("POST", "/dpp/studio/drafts/save", {
            "baseName": "long-name-" + tag, "initialHost": "x.example",
            "name": "n" * 81, "hostsRaw": "x.example",
            "protocolText": "{}", "downloadEnabled": False, "downloadText": "{}"})
        ok("F-16 校验：类型非法 invalid-input；超限 draft-too-large；名过长 draft-invalid",
           wrong_type.get("ok") is False and wrong_type.get("code") == "invalid-input"
           and big_notes.get("code") == "draft-too-large"
           and big_proto.get("code") == "draft-too-large"
           and long_name.get("code") == "draft-invalid",
           (wrong_type, big_notes, big_proto, long_name))

        # ---- corrupt draft skipped + loadWarning, not deleted ----
        corrupt_key = draft_key("corrupt-" + tag, "corrupt.example")
        corrupt_file = draft_dir(data_dir) / (corrupt_key + ".json")
        corrupt_file.parent.mkdir(parents=True, exist_ok=True)
        corrupt_file.write_text("{bad-json")
        with_corrupt = list_drafts()
        corrupt_detail = call("GET", "/dpp/studio/drafts/detail?key=" + corrupt_key)
        ok("F-16 损坏草稿：列表跳过并给 loadWarning，不删坏文件，其它草稿仍可读",
           with_corrupt.get("ok") is True
           and with_corrupt.get("loadWarning") == "partial-draft-store"
           and with_corrupt.get("skipped", 0) >= 1
           and any(r.get("key") == key for r in (with_corrupt.get("drafts") or []))
           and corrupt_file.is_file()
           and corrupt_detail.get("ok") is False
           and corrupt_detail.get("code") == "draft-invalid",
           (with_corrupt, corrupt_detail))
        corrupt_file.unlink(missing_ok=True)
        corrupt_file = None

        # ---- 20 cap / prune oldest (only when store starts clean) ----
        if baseline_count == 0:
            cap_keys = []
            for i in range(21):
                key_i = draft_key(f"cap-{tag}-{i}", "cap.example")
                created_keys.add(key_i)
                res = call("POST", "/dpp/studio/drafts/save", {
                    "baseName": f"cap-{tag}-{i}", "initialHost": "cap.example",
                    "name": f"cap-{i}", "hostsRaw": "cap.example",
                    "protocolText": "{}", "downloadEnabled": False,
                    "downloadText": "{}"})
                if res.get("ok") is True:
                    cap_keys.append(key_i)
                time.sleep(0.01)
            cap_list = list_drafts()
            cap_keys_in = {r.get("key") for r in (cap_list.get("drafts") or [])}
            ok("F-16 上限：21 个草稿保留 20 条并裁掉最旧",
               len(cap_keys) == 21 and cap_list.get("count") == 20
               and cap_keys[0] not in cap_keys_in
               and cap_keys[-1] in cap_keys_in, (cap_list.get("count"), len(cap_keys)))
            for key_i in cap_keys:
                call("POST", "/dpp/studio/drafts/discard",
                     {"key": key_i, "confirm": True})
        else:
            ok("F-16 上限：实例已有草稿，跳过 21 条裁旧检查（避免误删）", True)

        # ---- final zero side effects on adapters ----
        ok("F-16 收尾：全程适配器文件/列表/启停/历史未变",
           file_sha(adapter_file) == adapter_sha
           and json.dumps(call("GET", "/dpp/adapters"), sort_keys=True) == installed_before
           and json.dumps(call("GET", "/dpp/adapters/history?name=" + name),
                          sort_keys=True) == before_hist,
           (file_sha(adapter_file) == adapter_sha, before_hist[:120]))

        # ---- snapshot fixture ----
        snap, snap_ok = snapshot_ok("dppstudiodraft")
        ok("F-16 快照 dppstudiodraft 产出 PNG",
           snap_ok and snap.get("width", 0) > 100 and snap.get("height", 0) > 100, snap)

        return finish()
    finally:
        if corrupt_file is not None:
            try:
                corrupt_file.unlink(missing_ok=True)
            except Exception:
                pass
        for key in list(created_keys):
            try:
                call("POST", "/dpp/studio/drafts/discard", {"key": key, "confirm": True})
            except Exception:
                pass
            try:
                target = draft_dir(data_dir) / (key + ".json")
                if target.is_file():
                    target.unlink()
            except Exception:
                pass
        if adapter_created:
            try:
                call("POST", "/dpp/adapters/remove", {"name": name})
            except Exception:
                pass
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
