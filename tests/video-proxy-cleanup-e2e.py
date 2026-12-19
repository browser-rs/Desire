#!/usr/bin/env python3
"""VideoPro 代理缓存清理策略与安全清理计划 E2E（v0.9.43 V-15）。

覆盖：封闭 dataDir 下 seed VideoProProxies + manifest + 小源文件（稀疏大文件模拟超预算，
无需真实视频/网络）；preview 分类 stale（缺源/mtime/大小）、orphan、over-age、
protected（打开工程引用）、symlink/非普通/越界跳过、只读不写；policy 覆盖/非法拒绝；
apply 缺 confirm/并发 busy；确认清理逐项删除、失败回执保留 manifest、成功移除条目并
通知刷新、源媒体/工程/符号链接目标/目录不动；重试、预算淘汰、快照 videoproxycleanup。
前置：封闭实例（v0942 helpers）；不占前台、不联网。
"""
import hashlib
import json
import os
import pathlib
import shutil
import stat
import sys
import tempfile
import threading
import time
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from v0942_e2e_helpers import call, ok, require_hermetic, finish, snapshot_ok

DEFAULT_POLICY = {
    "maxBytes": 2 * 1024 * 1024 * 1024,
    "maxAgeDays": 30,
    "removeOrphans": True,
    "removeStale": True,
}
MIN_BUDGET = 64 * 1024 * 1024
MB = 1024 * 1024
REASON_RANK = {"stale": 0, "orphan": 1, "over-age": 2, "over-budget": 3}


def norm(path):
    return os.path.realpath(str(path))


def same_path(a, b):
    return norm(a) == norm(b)


def sha(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def fnv_proxy_path(root, source):
    h = 0xCBF29CE484222325
    for byte in str(source).encode("utf-8"):
        h ^= byte
        h = (h * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return root / f"{h:x}-{pathlib.Path(source).stem}.mp4"


def write_file(path, content, mtime=None):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(content)
    if mtime is not None:
        os.utime(path, (mtime, mtime))
    return path


def sparse_file(path, size, mtime):
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "wb") as fh:
        fh.truncate(size)
    os.utime(path, (mtime, mtime))
    return path


def manifest_has_source(manifest, source):
    target = norm(source)
    for key, entry in (manifest or {}).items():
        if not isinstance(entry, dict):
            continue
        if norm(key) == target or norm(entry.get("sourcePath", "")) == target:
            return True
    return False


def editor_state():
    return call("POST", "/video/edit", {"action": "state"})


def wait_state(predicate, timeout=8.0):
    end = time.time() + timeout
    last = {}
    while time.time() < end:
        last = editor_state()
        if predicate(last):
            return last
        time.sleep(0.15)
    return last


def preview(policy=None):
    body = {} if policy is None else {"policy": policy}
    return call("POST", "/video/proxies/cleanup/preview", body, timeout=90)


def apply_cleanup(policy=None, confirm=True):
    body = {}
    if policy is not None:
        body["policy"] = policy
    if confirm:
        body["confirm"] = True
    return call("POST", "/video/proxies/cleanup/apply", body, timeout=120)


def main() -> int:
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    data = pathlib.Path(data_dir)
    root = data / "VideoProProxies"
    root_existed = root.exists()
    root.mkdir(parents=True, exist_ok=True)
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-v15-", dir=data))
    tag = uuid.uuid4().hex[:8]
    manifest_path = root / "manifest.json"
    original_manifest = manifest_path.read_bytes() if manifest_path.is_file() else None
    created_roots = []
    created_busy = []
    source_stats = {}
    source_hashes = {}
    protected_source = None
    project_path = work / f"v15-{tag}-protect.dtl"
    project_bytes = b""
    now = time.time()
    try:
        sources = work / "sources"
        outside_dir = work / "outside"
        source_bytes = {
            "keep": b"keep-source",
            "stale_mtime": b"mtime-source-v2",
            "stale_size": b"size-source-v2",
            "over_age": b"over-age-source",
            "protected": b"protected-source",
            "large_old": b"large-old-source",
            "large_new": b"large-new-source",
            "outside": b"outside-source",
            "fail_stuck": b"fail-stuck-source",
            "fail_ok": b"fail-ok-source",
        }
        src = {}
        for key, content in source_bytes.items():
            path = write_file(sources / f"v15-{tag}-{key}.mp4", content, now - 4 * 86400)
            src[key] = path
        missing_source = sources / f"v15-{tag}-missing.mp4"
        protected_source = src["protected"]

        proxies = {
            "keep": fnv_proxy_path(root, src["keep"]),
            "stale_mtime": fnv_proxy_path(root, src["stale_mtime"]),
            "stale_size": fnv_proxy_path(root, src["stale_size"]),
            "stale_missing": fnv_proxy_path(root, missing_source),
            "orphan": root / f"v15-{tag}-orphan-old.mp4",
            "over_age": fnv_proxy_path(root, src["over_age"]),
            "protected": fnv_proxy_path(root, src["protected"]),
            "large_old": fnv_proxy_path(root, src["large_old"]),
            "large_new": fnv_proxy_path(root, src["large_new"]),
            "fail_stuck": fnv_proxy_path(root, src["fail_stuck"]),
            "fail_ok": fnv_proxy_path(root, src["fail_ok"]),
        }
        for key in ("keep", "stale_mtime", "stale_size", "stale_missing",
                    "fail_stuck", "fail_ok"):
            sparse_file(proxies[key], 4096, now - 10 * 86400)
            created_roots.append(proxies[key])
        sparse_file(proxies["orphan"], 4096, now - 40 * 86400)
        created_roots.append(proxies["orphan"])
        sparse_file(proxies["over_age"], 4096, now - 45 * 86400)
        created_roots.append(proxies["over_age"])
        sparse_file(proxies["protected"], 4096, now - 50 * 86400)
        created_roots.append(proxies["protected"])
        sparse_file(proxies["large_old"], 40 * MB, now - 3 * 86400)
        created_roots.append(proxies["large_old"])
        sparse_file(proxies["large_new"], 40 * MB, now - 1 * 86400)
        created_roots.append(proxies["large_new"])
        # keep 代理应是最近使用的有效缓存（新于大代理），预算淘汰只应命中最旧大文件
        os.utime(proxies["keep"], (now - 3600, now - 3600))

        outside_proxy = write_file(outside_dir / f"v15-{tag}-outside.mp4", b"outside-proxy", now - 60 * 86400)
        symlink_target = write_file(outside_dir / f"v15-{tag}-symlink-target.mp4", b"symlink-target", now - 60 * 86400)
        symlink_path = root / f"v15-{tag}-link.mp4"
        os.symlink(str(symlink_target), str(symlink_path))
        created_roots.append(symlink_path)
        nested_dir = root / f"v15-{tag}-nested"
        nested_dir.mkdir(parents=True, exist_ok=True)
        write_file(nested_dir / "inside.mp4", b"nested-inside")
        created_roots.append(nested_dir)

        manifest = {}
        if original_manifest is not None:
            try:
                parsed = json.loads(original_manifest.decode("utf-8"))
                if isinstance(parsed, dict):
                    manifest = parsed
            except Exception:
                manifest = {}

        def add_entry(source, proxy, baseline_mod=None, baseline_size=None):
            st = os.stat(source)
            manifest[str(source)] = {
                "sourcePath": str(source),
                "proxyPath": str(proxy),
                "sourceModified": st.st_mtime if baseline_mod is None else baseline_mod,
                "sourceSize": st.st_size if baseline_size is None else baseline_size,
            }

        add_entry(src["keep"], proxies["keep"])
        add_entry(src["stale_mtime"], proxies["stale_mtime"],
                  baseline_mod=os.stat(src["stale_mtime"]).st_mtime - 120)
        add_entry(src["stale_size"], proxies["stale_size"],
                  baseline_size=os.stat(src["stale_size"]).st_size + 9)
        manifest[str(missing_source)] = {
            "sourcePath": str(missing_source),
            "proxyPath": str(proxies["stale_missing"]),
            "sourceModified": now - 300,
            "sourceSize": 10,
        }
        add_entry(src["over_age"], proxies["over_age"])
        add_entry(src["protected"], proxies["protected"])
        add_entry(src["large_old"], proxies["large_old"])
        add_entry(src["large_new"], proxies["large_new"])
        add_entry(src["outside"], outside_proxy)
        add_entry(src["fail_stuck"], proxies["fail_stuck"],
                  baseline_mod=os.stat(src["fail_stuck"]).st_mtime - 600)
        add_entry(src["fail_ok"], proxies["fail_ok"],
                  baseline_size=os.stat(src["fail_ok"]).st_size + 7)
        manifest_path.write_text(json.dumps(manifest, sort_keys=True), encoding="utf-8")

        # 源媒体指纹（清理前后必须逐字节不变）
        for key, path in src.items():
            st = os.stat(path)
            source_stats[key] = (st.st_mtime_ns, st.st_size)
            source_hashes[key] = sha(path)

        project = {
            "title": f"V15 Protect {tag}",
            "sources": [{
                "path": str(protected_source),
                "displayName": protected_source.name,
                "duration": 1.0,
                "hasVideo": True,
                "width": 3840.0,
                "height": 2160.0,
            }],
            "tracks": [],
        }
        project_path.write_text(json.dumps(project), encoding="utf-8")
        project_bytes = project_path.read_bytes()

        call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
        deadline = time.time() + 20
        ready_state = {}
        while time.time() < deadline:
            ready_state = editor_state()
            if ready_state.get("ok") is True:
                break
            time.sleep(0.3)
        ok("V-15 setup: editor ready", ready_state.get("ok") is True, ready_state)
        if ready_state.get("ok") is not True:
            return finish()
        loaded = call("POST", "/video/edit", {"action": "load", "path": str(project_path)})
        ok("V-15 setup: open project referencing protected source",
           loaded.get("ok") is True, loaded)
        opened = editor_state()
        opened_paths = {norm(s.get("path", "")) for s in (opened.get("sources") or [])}
        ok("V-15 setup: opened session exposes protected source",
           norm(protected_source) in opened_paths, opened.get("sources"))
        before_state = opened
        issued_before = (opened.get("previewLifecycle") or {}).get("issued", 0)
        usage_before = opened.get("proxyUsageBytes", 0)

        # ---- preview default ----
        manifest_before = manifest_path.read_bytes()
        stats_before = {str(p): (os.stat(p).st_mtime_ns, os.stat(p).st_size)
                        for p in created_roots if p.is_file() and not p.is_symlink()}
        pv = preview(DEFAULT_POLICY)
        ok("V-15 preview: ok + read-only result", pv.get("ok") is True, pv)
        policy_echo = pv.get("policy") or {}
        ok("V-15 preview: default policy echoed",
           policy_echo.get("maxBytes") == DEFAULT_POLICY["maxBytes"]
           and policy_echo.get("maxAgeDays") == DEFAULT_POLICY["maxAgeDays"]
           and policy_echo.get("removeOrphans") is True
           and policy_echo.get("removeStale") is True, policy_echo)
        items = pv.get("items") or []
        by_proxy = {item.get("proxyPath"): item for item in items}

        def item_for(path):
            for proxy_path, item in by_proxy.items():
                if proxy_path and same_path(proxy_path, path):
                    return item
            return None

        ok("V-15 preview: valid recent proxy kept out of plan",
           item_for(proxies["keep"]) is None, item_for(proxies["keep"]))
        stale_missing_item = item_for(proxies["stale_missing"]) or {}
        ok("V-15 preview: missing source classified stale with sourcePath",
           stale_missing_item.get("reason") == "stale"
           and same_path(stale_missing_item.get("sourcePath", ""), missing_source)
           and stale_missing_item.get("bytes") == 4096, stale_missing_item)
        stale_mtime_item = item_for(proxies["stale_mtime"]) or {}
        ok("V-15 preview: changed source mtime classified stale",
           stale_mtime_item.get("reason") == "stale"
           and same_path(stale_mtime_item.get("sourcePath", ""), src["stale_mtime"]),
           stale_mtime_item)
        stale_size_item = item_for(proxies["stale_size"]) or {}
        ok("V-15 preview: changed source size classified stale",
           stale_size_item.get("reason") == "stale"
           and same_path(stale_size_item.get("sourcePath", ""), src["stale_size"]),
           stale_size_item)
        orphan_item = item_for(proxies["orphan"]) or {}
        ok("V-15 preview: unreferenced proxy classified orphan",
           orphan_item.get("reason") == "orphan"
           and "sourcePath" not in orphan_item, orphan_item)
        over_age_item = item_for(proxies["over_age"]) or {}
        ok("V-15 preview: old valid proxy classified over-age",
           over_age_item.get("reason") == "over-age"
           and same_path(over_age_item.get("sourcePath", ""), src["over_age"]),
           over_age_item)
        ok("V-15 preview: open-editor proxy protected",
           item_for(proxies["protected"]) is None
           and (pv.get("protectedCount") or 0) >= 1, pv.get("protectedCount"))
        skipped = [p for p in (pv.get("skippedSymlinks") or [])]
        ok("V-15 preview: symlink skipped without following",
           any(same_path(p, symlink_path) for p in skipped)
           and item_for(symlink_path) is None, pv.get("skippedSymlinks"))
        ok("V-15 preview: nested directory and outside proxy excluded",
           item_for(nested_dir) is None and item_for(outside_proxy) is None
           and nested_dir.is_dir() and outside_proxy.is_file(), items)
        order_keys = [(REASON_RANK.get(i.get("reason"), 99), i.get("modifiedAt", 0),
                       i.get("proxyPath", "")) for i in items]
        ok("V-15 preview: deterministic reason/mtime ordering",
           order_keys == sorted(order_keys), order_keys)
        expected_reclaim = sum(int(i.get("bytes") or 0) for i in items)
        expected_scanned_min = (4096 * 6 + 4096 + 4096 + 4096 + 80 * MB)
        ok("V-15 preview: reclaim/projected/scanned arithmetic",
           pv.get("reclaimBytes") == expected_reclaim
           and pv.get("projectedBytes") == (pv.get("scannedBytes") or 0) - expected_reclaim
           and (pv.get("scannedBytes") or 0) >= expected_scanned_min
           and pv.get("truncated") is False,
           (pv.get("scannedBytes"), pv.get("reclaimBytes"), pv.get("projectedBytes")))
        files_intact = all(
            p.is_file() and not p.is_symlink()
            and (os.stat(p).st_mtime_ns, os.stat(p).st_size) == stats_before[str(p)]
            for p in created_roots if str(p) in stats_before)
        ok("V-15 preview: read-only (manifest/files unchanged)",
           manifest_path.read_bytes() == manifest_before and files_intact)

        # ---- preview policy overrides ----
        budget_policy = dict(DEFAULT_POLICY, maxBytes=MIN_BUDGET)
        pv_budget = preview(budget_policy)
        b_items = pv_budget.get("items") or []
        b_old = next((i for i in b_items
                      if same_path(i.get("proxyPath", ""), proxies["large_old"])), {})
        b_new = next((i for i in b_items
                      if same_path(i.get("proxyPath", ""), proxies["large_new"])), None)
        ok("V-15 budget: oldest valid proxy evicted over-budget",
           pv_budget.get("ok") is True
           and (pv_budget.get("policy") or {}).get("maxBytes") == MIN_BUDGET
           and b_old.get("reason") == "over-budget"
           and b_new is None, (b_old, b_new))
        ok("V-15 budget: projected bytes within budget and reclaim arithmetic",
           pv_budget.get("reclaimBytes") == sum(int(i.get("bytes") or 0) for i in b_items)
           and (pv_budget.get("projectedBytes") or 0) <= MIN_BUDGET
           and (pv_budget.get("projectedBytes") or 0)
               == (pv_budget.get("scannedBytes") or 0) - (pv_budget.get("reclaimBytes") or 0),
           pv_budget.get("projectedBytes"))

        pv_age_off = preview(dict(DEFAULT_POLICY, maxAgeDays=0))
        ok("V-15 policy: maxAgeDays=0 disables over-age rule",
           pv_age_off.get("ok") is True
           and item_for_cmp(pv_age_off, proxies["over_age"]) is None
           and item_for_cmp(pv_age_off, proxies["orphan"]) is not None,
           pv_age_off.get("policy"))
        pv_toggles = preview(dict(DEFAULT_POLICY, removeOrphans=False, removeStale=False))
        ok("V-15 policy: removeStale/removeOrphans=false keep those files",
           pv_toggles.get("ok") is True
           and item_for_cmp(pv_toggles, proxies["orphan"]) is None
           and item_for_cmp(pv_toggles, proxies["stale_mtime"]) is None
           and item_for_cmp(pv_toggles, proxies["stale_size"]) is None
           and item_for_cmp(pv_toggles, proxies["over_age"]) is not None,
           pv_toggles.get("policy"))

        bad_low = preview({"maxBytes": 1024})
        ok("V-15 invalid policy: maxBytes below 64MB rejected",
           bad_low.get("ok") is False and bad_low.get("code") == "invalid-policy"
           and bad_low.get("error") == "Error: invalid-policy", bad_low)
        bad_high = preview({"maxBytes": 64 * 1024 * 1024 * 1024 + 1})
        ok("V-15 invalid policy: maxBytes above 64GB rejected",
           bad_high.get("code") == "invalid-policy", bad_high)
        bad_age = preview({"maxAgeDays": 366})
        bad_age_neg = preview({"maxAgeDays": -1})
        bad_type = preview({"maxBytes": "64"})
        ok("V-15 invalid policy: age/type range rejected",
           bad_age.get("code") == "invalid-policy"
           and bad_age_neg.get("code") == "invalid-policy"
           and bad_type.get("code") == "invalid-policy",
           (bad_age, bad_age_neg, bad_type))

        # ---- apply guards ----
        manifest_guard = manifest_path.read_bytes()
        no_confirm = apply_cleanup(DEFAULT_POLICY, confirm=False)
        ok("V-15 apply: missing confirm -> confirm-required and zero delete",
           no_confirm.get("ok") is False
           and no_confirm.get("code") == "confirm-required"
           and no_confirm.get("error") == "Error: confirm-required"
           and manifest_path.read_bytes() == manifest_guard
           and all(p.exists() or p.is_symlink() for p in created_roots),
           no_confirm)
        apply_bad = apply_cleanup({"maxBytes": 1024}, confirm=True)
        ok("V-15 apply: invalid policy rejected before cleanup",
           apply_bad.get("code") == "invalid-policy"
           and manifest_path.read_bytes() == manifest_guard, apply_bad)

        # ---- main apply with per-item immutable failure ----
        os.chflags(proxies["fail_stuck"], stat.UF_IMMUTABLE)
        try:
            applied = apply_cleanup(DEFAULT_POLICY, confirm=True)
        finally:
            pass
        ok("V-15 apply: confirmed cleanup succeeds with failure receipt",
           applied.get("ok") is True, applied)
        failed = applied.get("failed") or []
        ok("V-15 apply: immutable item fails alone with delete-failed",
           len(failed) == 1
           and same_path(failed[0].get("path", ""), proxies["fail_stuck"])
           and failed[0].get("code") == "delete-failed", failed)

        def item_in(payload, path):
            return any(same_path(i.get("proxyPath", ""), path)
                       for i in (payload.get("items") or []))

        pv_expected_delete = lambda: [
            i for i in items if not same_path(i.get("proxyPath", ""), proxies["fail_stuck"])
        ]
        expected_deleted = pv_expected_delete()
        expected_reclaimed = sum(int(i.get("bytes") or 0) for i in expected_deleted)
        ok("V-15 apply: deletedCount = successful plan items",
           applied.get("deletedCount") == len(expected_deleted)
           and applied.get("reclaimedBytes") == expected_reclaimed, applied)
        ok("V-15 apply: skippedProtected/projected/policy reported",
           (applied.get("skippedProtected") or 0) >= (pv.get("protectedCount") or 0)
           and applied.get("projectedBytes") == expected_scanned_after(applied, pv)
           and (applied.get("projectedBytes") or 0) == (pv.get("scannedBytes") or 0) - expected_reclaimed
           and (applied.get("policy") or {}).get("maxBytes") == DEFAULT_POLICY["maxBytes"],
           applied)
        expected_counts = {r: 0 for r in REASON_RANK}
        for item in items:
            expected_counts[item.get("reason", "")] = expected_counts.get(item.get("reason", ""), 0) + 1
        ok("V-15 apply: planReasonCounts match preview plan",
           applied.get("planReasonCounts") == expected_counts,
           (applied.get("planReasonCounts"), expected_counts))

        deleted_keys = ["stale_mtime", "stale_size", "stale_missing",
                        "orphan", "over_age", "fail_ok"]
        ok("V-15 apply: planned files removed",
           all(not proxies[key].exists() for key in deleted_keys),
           {key: proxies[key].exists() for key in deleted_keys})
        ok("V-15 apply: keep/protected/large/failed/symlink/dir/outside preserved",
           proxies["keep"].is_file() and proxies["protected"].is_file()
           and proxies["large_old"].is_file() and proxies["large_new"].is_file()
           and proxies["fail_stuck"].is_file()
           and symlink_path.is_symlink() and symlink_target.is_file()
           and nested_dir.is_dir() and (nested_dir / "inside.mp4").is_file()
           and outside_proxy.is_file(),
           [proxies["keep"].exists(), proxies["protected"].exists(),
            proxies["fail_stuck"].exists(), symlink_path.is_symlink()])
        sources_ok = all(
            src[key].is_file() and source_hashes[key] == sha(src[key])
            and (os.stat(src[key]).st_mtime_ns, os.stat(src[key]).st_size) == source_stats[key]
            for key in src)
        ok("V-15 apply: source media and project untouched",
           sources_ok and project_path.read_bytes() == project_bytes)

        manifest_after = json.loads(manifest_path.read_text(encoding="utf-8"))
        removed_sources = [missing_source, src["stale_mtime"], src["stale_size"],
                           src["over_age"], src["fail_ok"]]
        kept_sources = [src["keep"], src["protected"], src["large_old"],
                        src["large_new"], src["outside"], src["fail_stuck"]]
        ok("V-15 apply: manifest drops cleaned entries, keeps failed/protected/keep",
           manifest_path.is_file()
           and all(not manifest_has_source(manifest_after, s) for s in removed_sources)
           and all(manifest_has_source(manifest_after, s) for s in kept_sources),
           manifest_after)

        after_state = wait_state(
            lambda st: (st.get("previewLifecycle") or {}).get("issued", 0) > issued_before,
            timeout=10)
        protected_row = next(
            (s for s in (after_state.get("sources") or [])
             if same_path(s.get("path", ""), protected_source)), {})
        ok("V-15 apply: proxy usage drops and protected source stays ready after notify",
           (after_state.get("previewLifecycle") or {}).get("issued", 0) > issued_before
           and (after_state.get("proxyUsageBytes") or 0) < (usage_before or 0)
           and protected_row.get("proxyState") == "ready"
           and same_path(protected_row.get("proxy", ""), proxies["protected"]),
           (after_state.get("previewLifecycle"), after_state.get("proxyUsageBytes"), protected_row))

        # ---- retry failed item ----
        os.chflags(proxies["fail_stuck"], 0)
        retried = apply_cleanup(DEFAULT_POLICY, confirm=True)
        manifest_retry = json.loads(manifest_path.read_text(encoding="utf-8"))
        ok("V-15 retry: previously failed item cleaned and manifest entry removed",
           retried.get("ok") is True and retried.get("failed") == []
           and retried.get("deletedCount") == 1
           and not proxies["fail_stuck"].exists()
           and not manifest_has_source(manifest_retry, src["fail_stuck"]),
           retried)

        # ---- budget apply ----
        budget_applied = apply_cleanup(budget_policy, confirm=True)
        manifest_budget = json.loads(manifest_path.read_text(encoding="utf-8"))
        ok("V-15 budget apply: evicts oldest large proxy only",
           budget_applied.get("ok") is True and budget_applied.get("failed") == []
           and budget_applied.get("deletedCount") == 1
           and budget_applied.get("reclaimedBytes") == 40 * MB
           and not proxies["large_old"].exists()
           and proxies["large_new"].is_file()
           and proxies["keep"].is_file() and proxies["protected"].is_file()
           and not manifest_has_source(manifest_budget, src["large_old"])
           and manifest_has_source(manifest_budget, src["large_new"]),
           budget_applied)

        # ---- concurrent apply busy ----
        for i in range(4500):
            path = root / f"v15-{tag}-busy-{i:04d}.mp4"
            path.touch()
            created_busy.append(path)
        busy_policy = dict(DEFAULT_POLICY, removeOrphans=False)
        worker_count = 12
        results = []
        for _attempt in range(3):
            results = []
            barrier = threading.Barrier(worker_count)
            lock = threading.Lock()

            def worker():
                barrier.wait()
                res = apply_cleanup(busy_policy, confirm=True)
                with lock:
                    results.append(res)

            threads = [threading.Thread(target=worker) for _ in range(worker_count)]
            for t in threads:
                t.start()
            for t in threads:
                t.join(timeout=60)
            if any(r.get("code") == "apply-busy" for r in results):
                break
        busy_hits = [r for r in results if r.get("code") == "apply-busy"]
        ok_hits = [r for r in results if r.get("ok") is True]
        ok("V-15 apply: concurrent request rejected apply-busy; one succeeds with zero deletes",
           len(busy_hits) >= 1 and len(ok_hits) >= 1
           and all((r.get("ok") is True) or r.get("code") == "apply-busy" for r in results)
           and all((r.get("deletedCount") or 0) == 0 for r in ok_hits),
           results)
        ok("V-15 busy: orphan fixture files untouched under removeOrphans=false",
           all(p.is_file() for p in created_busy[:20])
           and proxies["keep"].is_file() and proxies["large_new"].is_file(),
           len(created_busy))

        # ---- snapshot ----
        snap, png = snapshot_ok("videoproxycleanup")
        ok("V-15 snapshot videoproxycleanup PNG", png, snap)
        return finish()
    finally:
        for path in list(created_roots) + list(created_busy):
            try:
                os.chflags(str(path), 0)
            except Exception:
                pass
        for path in list(created_busy) + list(created_roots):
            try:
                if path.is_symlink() or path.is_file():
                    path.unlink()
                elif path.is_dir():
                    shutil.rmtree(path, ignore_errors=True)
            except Exception:
                pass
        try:
            if original_manifest is not None:
                manifest_path.write_bytes(original_manifest)
            elif manifest_path.exists():
                manifest_path.unlink()
        except Exception:
            pass
        shutil.rmtree(work, ignore_errors=True)
        if not root_existed:
            try:
                root.rmdir()
            except Exception:
                pass


def expected_scanned_after(applied, pv):
    # service returns scannedBytes - reclaimedBytes; expected projection
    return (pv.get("scannedBytes") or 0) - int(applied.get("reclaimedBytes") or 0)


def item_for_cmp(payload, path):
    for item in payload.get("items") or []:
        if same_path(item.get("proxyPath", ""), path):
            return item
    return None


if __name__ == "__main__":
    sys.exit(main())
