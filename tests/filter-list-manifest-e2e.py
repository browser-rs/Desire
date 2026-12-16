#!/usr/bin/env python3
r"""过滤订阅清单迁移 E2E（v0.9.30 ①-1）。

导出清单只含 URL 来源的 name/url/enabled（无缓存/时间/id/路径），本地列表计入
omittedLocalCount；preview 不落盘不联网且按规范化 URL 分类新增/已有/文件内重复/
无效；默认 apply 仅导入选中新条目为禁用定义、零网络请求、元数据/自定义文件落盘；
重复 apply 返回 plan-already-applied 不增殖；导出→再导入幂等；配置变化/摘要不符
返回 stale-plan 且无部分写；enableImported 仅启用新增且源 enabled=true 的项并
触发拉取，源 enabled=false 的保持禁用零请求；filtermanifest 离屏快照核对计数。

前置：封闭实例（run-targeted 起）。不占前台。
用法：python3 tests/filter-list-manifest-e2e.py（bash tests/run-targeted.sh filter-list-manifest）
"""
import json
import pathlib
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from collections import Counter
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []
requests = Counter()
requests_lock = threading.Lock()


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):  # noqa: N802
        path = urllib.parse.urlparse(self.path).path
        with requests_lock:
            requests[path] += 1
        body = "! manifest fixture rules\n##.manifest-ad\n"
        payload = body.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(payload)


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=90):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def call_raw(method, path, body=None, timeout=90):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            return resp.read().decode()
    except urllib.error.HTTPError as exc:
        return exc.read().decode()


def lists():
    return call("GET", "/filters").get("lists") or []


def row(fid):
    return next((r for r in lists() if r.get("id") == fid), None)


def row_by_source(url):
    return next((r for r in lists() if r.get("source") == url), None)


def wait_list(fid, pred, timeout=12):
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        last = row(fid)
        if last is not None and pred(last):
            return last
        time.sleep(0.2)
    return last or {}


def request_total():
    with requests_lock:
        return sum(requests.values())


def preview(manifest=None, text=None):
    body = {"op": "preview"}
    if manifest is not None:
        body["manifest"] = manifest
    if text is not None:
        body["text"] = text
    return call("POST", "/filters/manifest", body)


def apply_plan(plan_id, selected, enable=False, digest=None):
    body = {"op": "apply", "planID": plan_id, "selectedEntryIDs": selected,
            "enableImported": enable}
    if digest is not None:
        body["digest"] = digest
    return call("POST", "/filters/manifest", body, timeout=120)


def entry(plan, idx):
    return next((e for e in plan.get("entries") or [] if e.get("entryID") == str(idx)), {})


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    data_dir = pathlib.Path(startup["dataDir"])
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-manifest-"))
    local_file = folder / "local-rules.txt"
    local_file.write_text("! local rules\n##.local-ad\n")
    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    base = f"http://127.0.0.1:{server.server_address[1]}"
    threading.Thread(target=server.serve_forever, daemon=True).start()
    created_ids = []
    try:
        initial_manifest = call("GET", "/filters/manifest")
        initial_lists = lists()
        builtin_subs = initial_manifest.get("subscriptions") or []
        ok("导出清单 schemaVersion=1、包含内置 URL 订阅且只有 name/url/enabled",
           initial_manifest.get("ok") is True
           and initial_manifest.get("schemaVersion") == 1
           and len(builtin_subs) >= 4
           and all(set(s.keys()) == {"name", "url", "enabled"} for s in builtin_subs)
           and initial_manifest.get("omittedLocalCount") == 0, initial_manifest)
        builtin_ids = {r.get("id") for r in initial_lists}
        ok("初始列表为 4 张内置列表",
           {"easylist-china", "easylist", "adguard-annoyances", "ublock-quick-fixes"} <= builtin_ids)

        # 创建本地 + URL 自定义列表，验证导出遗漏本地与不含本机字段。
        local_added = call("POST", "/filters/custom",
                           {"name": "Local Manifest Rules", "path": str(local_file)})
        local_id = local_added.get("id") or ""
        if local_id:
            created_ids.append(local_id)
        url_added = call("POST", "/filters/custom",
                         {"name": "Manifest URL Rules", "url": f"{base}/rules.txt"})
        url_id = url_added.get("id") or ""
        if url_id:
            created_ids.append(url_id)
        ok("创建本地与 URL 自定义列表成功",
           local_added.get("ok") is True and url_added.get("ok") is True
           and local_id and url_id, (local_added, url_added))
        wait_list(local_id, lambda r: r.get("ruleCount", 0) > 0)
        wait_list(url_id, lambda r: r.get("ruleCount", 0) > 0)

        with requests_lock:
            requests.clear()
        exported = call("GET", "/filters/manifest")
        exported_raw = call_raw("GET", "/filters/manifest")
        subs = exported.get("subscriptions") or []
        ok("导出包含 URL 订阅、本地列表只计数且不含路径/缓存/本机 id",
           exported.get("omittedLocalCount") == 1
           and any(s.get("url") == f"{base}/rules.txt" and s.get("name") == "Manifest URL Rules"
                   for s in subs)
           and all(set(s.keys()) == {"name", "url", "enabled"} for s in subs)
           and "Local Manifest Rules" not in exported_raw
           and str(local_file) not in exported_raw
           and "lastUpdated" not in exported_raw and "ruleCount" not in exported_raw
           and "custom-" not in exported_raw, exported)
        ok("导出清单不请求订阅网络", request_total() == 0, request_total())

        # 结构错误整份拒绝。
        bad_version = preview({"schemaVersion": 2, "subscriptions": []})
        bad_structure = preview({"schemaVersion": 1})
        bad_json = preview(text="not-json")
        too_many = preview({"schemaVersion": 1,
                            "subscriptions": [{"name": "A", "url": f"{base}/x.txt",
                                               "enabled": True}] * 101})
        ok("版本/结构/畸形 JSON/超 100 条均整份拒绝并带错误码",
           bad_version.get("ok") is False and bad_version.get("code") == "unsupported-version"
           and bad_structure.get("ok") is False and bad_structure.get("code") == "invalid-structure"
           and bad_json.get("ok") is False and bad_json.get("code") == "invalid-json"
           and too_many.get("ok") is False and too_many.get("code") == "too-many-subscriptions",
           (bad_version, bad_structure, bad_json, too_many))

        # 预览分类 + 零写零网络。
        manifest = {
            "schemaVersion": 1,
            "subscriptions": [
                {"name": "Builtin Variant",
                 "url": "HTTPS://EASYLIST-DOWNLOADS.ADBLOCKPLUS.ORG:443/easylist.txt#dup",
                 "enabled": False},
                {"name": "New Rules", "url": f"{base}/new.txt", "enabled": True},
                {"name": "Manifest URL Rules Copy", "url": f"{base}/rules.txt", "enabled": True},
                {"name": "Duplicate New", "url": f"{base}/new.txt#x", "enabled": True},
                {"name": "   ", "url": f"{base}/badname.txt", "enabled": True},
                {"name": "Bad URL", "url": "ftp://example.com/rules.txt", "enabled": True},
                {"name": "Creds URL", "url": f"http://u:p@127.0.0.1:{server.server_address[1]}/cred.txt",
                 "enabled": True},
                {"name": "Query One", "url": f"{base}/q.txt?a=1&b=2", "enabled": False},
                {"name": "Query Two", "url": f"{base}/q.txt?b=2&a=1", "enabled": True},
                {"name": "Path Upper", "url": f"{base}/Path/", "enabled": False},
                {"name": "Path Lower", "url": f"{base}/path", "enabled": True},
            ],
        }
        before_count = len(lists())
        before_req = request_total()
        prev = preview(manifest)
        ok("预览返回 planID/digest/expiresAt/baseRevision 与四类计数",
           prev.get("ok") is True and bool(prev.get("planID"))
           and len(prev.get("digest") or "") == 16 and prev.get("expiresAt")
           and prev.get("baseRevision") is not None
           and prev.get("new") == 5 and prev.get("duplicateExisting") == 2
           and prev.get("duplicateInFile") == 1 and prev.get("invalid") == 3
           and prev.get("omittedLocalCount") == 1, prev)
        ok("预览分类准确：内置规范化重复/已有 URL/文件内重复/非法名/非法 URL/凭据/query 与 path 不合并",
           entry(prev, 0).get("classification") == "duplicate-existing"
           and entry(prev, 0).get("existingName") == "EasyList"
           and entry(prev, 0).get("selectable") is False
           and entry(prev, 1).get("classification") == "new"
           and entry(prev, 1).get("selectable") is True
           and entry(prev, 2).get("classification") == "duplicate-existing"
           and entry(prev, 2).get("existingName") == "Manifest URL Rules"
           and entry(prev, 3).get("classification") == "duplicate-in-file"
           and entry(prev, 4).get("classification") == "invalid"
           and entry(prev, 4).get("code") == "invalid-name"
           and entry(prev, 5).get("code") == "invalid-url"
           and entry(prev, 6).get("code") == "credentials-forbidden"
           and entry(prev, 7).get("classification") == "new"
           and entry(prev, 8).get("classification") == "new"
           and entry(prev, 9).get("classification") == "new"
           and entry(prev, 10).get("classification") == "new", prev)
        ok("预览不落盘不改列表不请求网络",
           len(lists()) == before_count and request_total() == before_req, (before_count, len(lists())))

        # 非法选择整批拒绝。
        bad_mixed = apply_plan(prev.get("planID") or "", ["1", "3"], digest=prev.get("digest"))
        bad_existing = apply_plan(prev.get("planID") or "", ["1", "2"], digest=prev.get("digest"))
        bad_empty = apply_plan(prev.get("planID") or "", [], digest=prev.get("digest"))
        bad_digest = apply_plan(prev.get("planID") or "", ["1"], digest="deadbeef")
        ok("选择含文件内重复/已有项/空选择/摘要不符整批拒绝且无部分写",
           bad_mixed.get("ok") is False and bad_mixed.get("code") == "invalid-selection"
           and bad_existing.get("ok") is False and bad_existing.get("code") == "invalid-selection"
           and bad_empty.get("ok") is False and bad_empty.get("code") == "no-selection"
           and bad_digest.get("ok") is False and bad_digest.get("code") == "stale-plan"
           and len(lists()) == before_count and request_total() == before_req,
           (bad_mixed, bad_existing, bad_empty, bad_digest))

        # 默认 apply（保持关闭）：单次落盘、零网络、行禁用定义存在。
        applied = apply_plan(prev.get("planID") or "", ["1", "7", "8", "9", "10"],
                             enable=False, digest=prev.get("digest"))
        new_ids = applied.get("newIDs") or []
        ok("默认导入 5 个新订阅：保持禁用、零网络请求、回报 applied/enabled",
           applied.get("ok") is True and applied.get("applied") == 5
           and applied.get("enabled") == 0 and len(new_ids) == 5
           and request_total() == before_req and len(lists()) == before_count + 5,
           (applied, request_total(), len(lists())))
        created_ids.extend(new_ids)
        rows = [row(fid) for fid in new_ids]
        ok("导入后的 URL 自定义行全部禁用且未编译",
           all(r is not None and r.get("custom") is True and r.get("kind") == "url"
               and r.get("enabled") is False and not r.get("updating")
               and not r.get("ruleCount") for r in rows), rows)
        ok("既有订阅开关不变（Manifest URL Rules 仍开启）",
           (row(url_id) or {}).get("enabled") is True)
        # definitions/meta 落盘（apply 内 flushSync 后返回）。
        custom_path = data_dir / "storage" / "filterLists.custom.json"
        meta_path = data_dir / "storage" / "filterLists.meta.json"
        disk_custom = custom_path.read_text(encoding="utf-8") if custom_path.is_file() else ""
        disk_meta = json.loads(meta_path.read_text(encoding="utf-8")) if meta_path.is_file() else {}
        ok("导入定义与 meta 原子落盘可重开恢复",
           all(fid in disk_custom for fid in new_ids)
           and all((disk_meta.get(fid) or {}).get("enabled") is False for fid in new_ids),
           (str(custom_path), sorted(disk_meta.keys())[-6:]))

        again = apply_plan(prev.get("planID") or "", ["1"], enable=False, digest=prev.get("digest"))
        ok("重复 apply 返回 plan-already-applied 且不增殖",
           again.get("ok") is False and again.get("code") == "plan-already-applied"
           and len(lists()) == before_count + 5, again)

        # 再预览同一清单：新增项变成已有，不再新增；导出→再导入幂等。
        prev2 = preview(manifest)
        ok("再次预览同一清单：原新增项变 duplicate-existing、new=0 不增殖",
           prev2.get("ok") is True and prev2.get("new") == 0
           and prev2.get("duplicateExisting") == 7
           and entry(prev2, 1).get("classification") == "duplicate-existing"
           and entry(prev2, 1).get("existingName") == "New Rules", prev2)
        exported2 = call("GET", "/filters/manifest")
        subs2 = exported2.get("subscriptions") or []
        roundtrip = preview(exported2)
        ok("导出后再导入幂等：全部已有、无新增、本地仍遗漏计数",
           exported2.get("omittedLocalCount") == 1
           and any(s.get("url") == f"{base}/new.txt" and s.get("enabled") is False
                   for s in subs2)
           and roundtrip.get("ok") is True and roundtrip.get("new") == 0
           and roundtrip.get("duplicateExisting") == len(subs2)
           ,
           (exported2, roundtrip))

        # 配置变化让旧计划 stale。
        stale_manifest = {"schemaVersion": 1, "subscriptions": [
            {"name": "Stale New", "url": f"{base}/stale.txt", "enabled": True},
        ]}
        stale_prev = preview(stale_manifest)
        call("POST", "/filters/toggle", {"id": url_id, "enabled": False})
        stale_apply = apply_plan(stale_prev.get("planID") or "", ["0"],
                                 digest=stale_prev.get("digest"))
        ok("预览后配置变化：apply 返回 stale-plan 且无部分写",
           stale_apply.get("ok") is False and stale_apply.get("code") == "stale-plan"
           and row_by_source(f"{base}/stale.txt") is None, stale_apply)

        # enableImported：只启用新增且源 enabled=true 的项并触发拉取；新增且
        # 源 enabled=false 的保持禁用零请求；不改既有订阅开关。
        with requests_lock:
            requests.clear()
        enable_manifest = {"schemaVersion": 1, "subscriptions": [
            {"name": "Enabled New", "url": f"{base}/enabled.txt", "enabled": True},
            {"name": "Disabled New", "url": f"{base}/disabled-new.txt", "enabled": False},
        ]}
        enable_prev = preview(enable_manifest)
        ok("enableImported 预览：两项均 new",
           enable_prev.get("ok") is True and enable_prev.get("new") == 2
           and entry(enable_prev, 0).get("sourceEnabled") is True
           and entry(enable_prev, 1).get("sourceEnabled") is False, enable_prev)
        enabled_apply = apply_plan(enable_prev.get("planID") or "", ["0", "1"],
                                   enable=True, digest=enable_prev.get("digest"))
        enabled_ids = enabled_apply.get("enabledIDs") or []
        enabled_new_ids = enabled_apply.get("newIDs") or []
        created_ids.extend(enabled_new_ids)
        ok("按清单启用只启用新增 enabled=true 项（回报 applied=2/enabled=1）",
           enabled_apply.get("ok") is True and enabled_apply.get("applied") == 2
           and enabled_apply.get("enabled") == 1 and len(enabled_ids) == 1
           and len(enabled_new_ids) == 2, enabled_apply)
        if enabled_ids:
            enabled_row = wait_list(enabled_ids[0],
                                    lambda r: r.get("enabled") is True
                                    and r.get("updating") is False
                                    and (r.get("ruleCount") or 0) > 0, timeout=15)
            ok("源 enabled=true 的新增项拉取编译成功",
               enabled_row.get("enabled") is True and (enabled_row.get("ruleCount") or 0) > 0
               and requests.get("/enabled.txt", 0) > 0, (enabled_row, dict(requests)))
        else:
            ok("源 enabled=true 的新增项拉取编译成功", False)
        disabled_new = next((r for fid, r in ((fid, row(fid)) for fid in enabled_new_ids)
                             if r is not None and r.get("source") == f"{base}/disabled-new.txt"),
                            None)
        time.sleep(0.8)
        ok("源 enabled=false 的新增项保持禁用且从未请求网络",
           disabled_new is not None and disabled_new.get("enabled") is False
           and not disabled_new.get("updating") and not disabled_new.get("ruleCount")
           and requests.get("/disabled-new.txt", 0) == 0, (disabled_new, dict(requests)))
        ok("enableImported 不改变既有订阅开关（Manifest URL Rules 仍关闭）",
           (row(url_id) or {}).get("enabled") is False)

        shot = call("GET", "/panel/snapshot?name=filtermanifest", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("filtermanifest 导入预览离屏快照拍得出来且计数正确",
           shot_path.is_file() and shot_path.stat().st_size > 1500
           and shot.get("new") == 2 and shot.get("duplicateExisting") == 1
           and shot.get("duplicateInFile") == 1 and shot.get("invalid") == 1
           and shot.get("omittedLocal") == 1, shot)
    finally:
        try:
            for fid in sorted(set(created_ids)):
                if fid:
                    call("POST", "/filters/custom/remove", {"id": fid})
        except Exception:
            pass
        try:
            server.shutdown()
        except Exception:
            pass
        try:
            for item in folder.glob("*"):
                item.unlink()
            folder.rmdir()
        except Exception:
            pass
    failed = [label for label, good in checks if not good]
    print(f"\n过滤订阅清单迁移 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
