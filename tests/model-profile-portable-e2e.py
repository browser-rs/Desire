#!/usr/bin/env python3
"""模型服务档案迁移包 E2E（v0.9.39 A-10）。仅本机封闭实例与临时文件。"""
import json
import os
import pathlib
import shutil
import sys
import tempfile
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

import urllib.error
import urllib.request

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"), flush=True)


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


def profiles():
    return call("GET", "/ai/profiles")


def profile_by_id(pid):
    return next((p for p in profiles().get("profiles", []) if p.get("id") == pid), None)


def main():
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-modelpack-", dir=instance_data_dir()))
    created = []
    prefix = "modelpack-" + uuid.uuid4().hex[:8]
    key_sentinel = "sk-modelpack-sentinel-" + uuid.uuid4().hex
    header_sentinel = "Bearer pack-auth-" + uuid.uuid4().hex
    try:
        ok("四项封闭门", startup.get("dataDir") and startup.get("prefs") == "isolated"
           and startup.get("secrets") == "file" and startup.get("windowFrames") == "blocked")
        active_before = profiles().get("active")
        created_profile = call("POST", "/ai/profiles", {
            "name": prefix,
            "endpoint": "https://gateway.example/v1/chat/completions",
            "model": "gpt-4o",
            "models": ["gpt-4o", "gpt-4o-mini"],
            "headers": {
                "Authorization": header_sentinel,
                "X-Api-Key": "api-key-sentinel",
                "Cookie": "sid=secret",
                "X-Route": "team-alpha",
            },
            "apiFormat": "anthropic",
            "key": key_sentinel,
        })
        ok("夹具：创建带密钥与敏感 header 的自定义档案",
           created_profile.get("ok") is True and created_profile.get("id"), created_profile)
        original_id = created_profile.get("id")
        created.append(original_id)
        row = profile_by_id(original_id)
        ok("原档案有 Key 且敏感头存在", row and row.get("hasKey") is True
           and row.get("headers", {}).get("X-Route") == "team-alpha"
           and row.get("headers", {}).get("Authorization") == header_sentinel, row)

        pack_path = work / "model-profiles.json"
        exported = call("POST", "/ai/profiles/export", {"path": str(pack_path)})
        ok("导出成功返回计数/剥离数/字节/摘要",
           exported.get("ok") is True and exported.get("profileCount", 0) >= 1
           and exported.get("strippedHeaderCount", 0) >= 3
           and exported.get("bytes", 0) > 50 and len(exported.get("sha256", "")) == 64
           and pack_path.is_file(), exported)
        raw_text = pack_path.read_text() if pack_path.is_file() else ""
        pack = json.loads(raw_text) if raw_text else {}
        mine = next((p for p in pack.get("profiles", []) if p.get("name") == prefix), None)
        ok("导出包 schema/白名单字段正确", pack.get("schema") == "desire-model-profiles/1"
           and mine is not None and mine.get("endpoint") == "https://gateway.example/v1/chat/completions"
           and mine.get("modelList") == ["gpt-4o", "gpt-4o-mini"]
           and mine.get("apiFormat") == "anthropic", pack)
        ok("导出包绝不含密钥/敏感头/内部字段",
           key_sentinel not in raw_text and header_sentinel not in raw_text
           and "api-key-sentinel" not in raw_text and "sid=secret" not in raw_text
           and "Authorization" not in raw_text and "X-Api-Key" not in raw_text
           and "Cookie" not in raw_text and "keychainAccount" not in raw_text
           and '"id"' not in raw_text, raw_text[:500])
        ok("导出包保留非敏感 header", (mine or {}).get("headers") == {"X-Route": "team-alpha"}, mine)

        exists = call("POST", "/ai/profiles/export", {"path": str(pack_path)})
        ok("目标已存在且 overwrite=false → output-exists",
           exists.get("ok") is False and exists.get("code") == "output-exists", exists)
        overwritten = call("POST", "/ai/profiles/export",
                           {"path": str(pack_path), "overwrite": True})
        ok("overwrite=true 可覆盖导出", overwritten.get("ok") is True, overwritten)
        no_headers = call("POST", "/ai/profiles/export", {
            "path": str(work / "no-headers.json"), "includeHeaders": False})
        nh = json.loads((work / "no-headers.json").read_text()) if no_headers.get("ok") else {}
        nh_mine = next((p for p in nh.get("profiles", []) if p.get("name") == prefix), None)
        ok("includeHeaders=false 导出不含自定义 header",
           no_headers.get("ok") is True and nh_mine is not None
           and nh_mine.get("headers") == {}, (no_headers, nh_mine))

        before_count = len(profiles().get("profiles", []))
        preview = call("POST", "/ai/profiles/import/preview", {"path": str(pack_path)})
        item = next((i for i in preview.get("items", []) if i.get("name") == prefix), None)
        ok("preview 识别同名/同端点冲突且不修改档案",
           preview.get("ok") is True and item is not None
           and item.get("nameConflict") is True and item.get("endpointConflict") is True
           and len(profiles().get("profiles", [])) == before_count
           and profiles().get("active") == active_before, preview)

        skipped = call("POST", "/ai/profiles/import/apply",
                       {"path": str(pack_path), "conflictPolicy": "skip"})
        ok("apply skip 跳过同名且不新增/不激活",
           skipped.get("ok") is True and skipped.get("importedCount") == 0
           and skipped.get("skippedCount", 0) >= 1
           and len(profiles().get("profiles", [])) == before_count
           and profiles().get("active") == active_before, skipped)

        renamed = call("POST", "/ai/profiles/import/apply",
                       {"path": str(pack_path), "conflictPolicy": "rename"})
        imported_row = renamed.get("imported") or []
        ok("apply rename 新增档案且名称带 Imported",
           renamed.get("ok") is True and len(imported_row) >= 1
           and imported_row[0].get("name") == prefix + " (Imported)"
           and len(profiles().get("profiles", [])) == before_count + len(imported_row), renamed)
        if imported_row:
            created.append(imported_row[0]["id"])
            new_row = profile_by_id(imported_row[0]["id"])
            ok("导入档案为全新 id/keychainAccount 且无 Key/无敏感头",
               new_row is not None and new_row.get("id") != original_id
               and new_row.get("hasKey") is False
               and new_row.get("headers") == {"X-Route": "team-alpha"}
               and new_row.get("models") == ["gpt-4o", "gpt-4o-mini"]
               and new_row.get("apiFormat") == "anthropic"
               and profiles().get("active") == active_before, new_row)
            ok("原档案和活性未受影响", profile_by_id(original_id).get("hasKey") is True
               and profiles().get("active") == active_before)

        # malicious/manual pack: sensitive header + injected id/keychainAccount
        injected = {
            "schema": "desire-model-profiles/1",
            "exportedAt": "2026-12-18T00:00:00Z",
            "strippedHeaderCount": 99,
            "profiles": [{
                "id": "11111111-1111-4111-8111-111111111111",
                "keychainAccount": "ai-key-profile-should-not-be-used",
                "name": prefix + "-manual",
                "endpoint": "https://manual.example/v1/chat/completions",
                "model": "manual-model",
                "modelList": ["manual-model"],
                "headers": {"Authorization": "Bearer manual-secret", "X-Team": "ops"},
                "apiFormat": "openai",
                "contextWindowTokens": 64000,
            }],
        }
        manual_path = work / "manual-pack.json"
        manual_path.write_text(json.dumps(injected))
        manual_preview = call("POST", "/ai/profiles/import/preview", {"path": str(manual_path)})
        mitem = (manual_preview.get("items") or [{}])[0]
        ok("手工包 preview 剥离敏感头并计数 1",
           manual_preview.get("ok") is True and manual_preview.get("strippedHeaderCount") == 1,
           manual_preview)
        manual_apply = call("POST", "/ai/profiles/import/apply", {"path": str(manual_path)})
        mrow = (manual_apply.get("imported") or [{}])[0]
        if mrow.get("id"):
            created.append(mrow["id"])
            imported_manual = profile_by_id(mrow["id"])
            ok("导入忽略注入 id/keychainAccount、敏感头被剥离、无 Key",
               mrow.get("id") != "11111111-1111-4111-8111-111111111111"
               and imported_manual is not None and imported_manual.get("hasKey") is False
               and imported_manual.get("headers") == {"X-Team": "ops"}, imported_manual)
        else:
            ok("导入忽略注入 id/keychainAccount、敏感头被剥离、无 Key", False, manual_apply)

        invalid_json = work / "bad.json"
        invalid_json.write_text("{not-json")
        bad_schema = work / "schema.json"
        bad_schema.write_text(json.dumps({"schema": "other/1", "profiles": [{"name": "A", "endpoint": "https://a.com"}]}))
        empty_pack = work / "empty.json"
        empty_pack.write_text(json.dumps({"schema": "desire-model-profiles/1", "profiles": []}))
        bad_endpoint = work / "endpoint.json"
        bad_endpoint.write_text(json.dumps({"schema": "desire-model-profiles/1", "profiles": [
            {"name": "A", "endpoint": "ftp://example.com"}]}))
        oversized = work / "large.json"
        oversized.write_bytes(b" " * 1_048_577)
        codes = {
            "json": call("POST", "/ai/profiles/import/preview", {"path": str(invalid_json)}).get("code"),
            "schema": call("POST", "/ai/profiles/import/preview", {"path": str(bad_schema)}).get("code"),
            "empty": call("POST", "/ai/profiles/import/preview", {"path": str(empty_pack)}).get("code"),
            "endpoint": call("POST", "/ai/profiles/import/preview", {"path": str(bad_endpoint)}).get("code"),
            "large": call("POST", "/ai/profiles/import/preview", {"path": str(oversized)}).get("code"),
            "missing": call("POST", "/ai/profiles/import/preview", {"path": str(work / "nope.json")}).get("code"),
            "policy": call("POST", "/ai/profiles/import/apply",
                           {"path": str(pack_path), "conflictPolicy": "overwrite"}).get("code"),
        }
        ok("非法 JSON/schema/空/端点/超大/缺失/policy 返回稳定错误码",
           codes == {"json": "invalid-json", "schema": "unsupported-schema",
                     "empty": "empty-pack", "endpoint": "invalid-endpoint",
                     "large": "too-large", "missing": "read-failed",
                     "policy": "invalid-input"}, codes)

        snap = call("GET", "/panel/snapshot?name=modelprofileimport")
        ok("modelprofileimport 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and pathlib.Path(snap.get("path", "")).exists(), snap)
    finally:
        for pid in created:
            if pid:
                try:
                    call("POST", "/ai/profiles/delete", {"id": pid})
                except Exception:
                    pass
        shutil.rmtree(work, ignore_errors=True)
    passed = sum(1 for _, cond in checks if cond)
    print(f"{passed}/{len(checks)} passed")
    return 0 if all(cond for _, cond in checks) else 1


if __name__ == "__main__":
    sys.exit(main())
