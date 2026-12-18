#!/usr/bin/env python3
"""DPP 适配包历史差异与回滚预检 E2E（v0.9.40 F-11）。全本地临时文件，不联网。"""
import hashlib
import json
import pathlib
import shutil
import sys
import tempfile
import urllib.error
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:380]}"), flush=True)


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


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def tree_hash(path):
    root = pathlib.Path(path)
    if not root.exists():
        return ""
    out = []
    for file in sorted(root.rglob("*")):
        if file.is_file():
            out.append(f"{file.relative_to(root)}:{sha(file)}")
    return "|".join(out)


def adapter_doc(name, version, ops_version, hosts, prefixes, ignore,
                profile, views, actions, notes, detail, source_suffix):
    return {
        "format": "desire/adapter-1",
        "name": name,
        "version": version,
        "opsVersion": ops_version,
        "hosts": hosts,
        "pathPrefixes": prefixes,
        "notes": notes,
        "sourceURL": f"https://example.com/{source_suffix}?token=SECRETPII-{name}",
        "protocolBody": {
            "protocolVersion": "desire/1",
            "profile": profile,
            "views": views,
            "actions": actions,
            "ignore": ignore,
            "signals": {"ready": ".ready"},
        },
        "download": {"detail": detail},
    }


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    data_dir = pathlib.Path(instance_data_dir())
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-f11-diff-", dir=data_dir))
    tag = uuid.uuid4().hex[:8]
    name = "diff-" + tag
    created = False
    try:
        view = lambda item: {"item": item, "fields": {"title": ".title"}}
        v1 = adapter_doc(name, 1, 1, ["demo.example"], ["/entry/"], [".ad"],
                         "ops", {"postList": view(".post")},
                         [{"name": "like", "description": "like old"}],
                         "old notes", "regex:a", "a")
        v2 = adapter_doc(name, 2, 2, ["demo.example", "www.demo.example"], [], [],
                         "ops2", {"postList": view(".postNew"), "newView": view(".card")},
                         [{"name": "like", "description": "like new"},
                          {"name": "follow", "description": "follow user"}],
                         "new notes", "regex:b", "b")
        v3 = dict(v2)
        v3["version"] = 3
        v3["notes"] = "newest notes"
        p1, p2, p3 = work / "v1.json", work / "v2.json", work / "v3.json"
        p1.write_text(json.dumps(v1))
        p2.write_text(json.dumps(v2))
        p3.write_text(json.dumps(v3))

        imp1 = call("POST", "/dpp/adapters/import", {"path": str(p1)})
        ok("导入 v1 成功", imp1.get("ok") is True, imp1)
        created = True
        imp2 = call("POST", "/dpp/adapters/import", {"path": str(p2), "confirmUpdate": True})
        ok("确认更新 v2（保存 v1 历史快照）", imp2.get("ok") is True and imp2.get("version") == 2, imp2)
        imp3 = call("POST", "/dpp/adapters/import", {"path": str(p3), "confirmUpdate": True})
        ok("确认更新 v3（保存 v2 历史快照）", imp3.get("ok") is True and imp3.get("version") == 3, imp3)

        hist = call("GET", "/dpp/adapters/history?name=" + name)
        entries = hist.get("entries") or []
        ok("历史含 v1/v2 两个有效版本",
           hist.get("ok") is True and len(entries) == 2
           and all(e.get("valid") is True for e in entries)
           and {e.get("version") for e in entries} == {1, 2}, hist)
        id1 = next((e["id"] for e in entries if e.get("version") == 1), None)
        id2 = next((e["id"] for e in entries if e.get("version") == 2), None)
        ok("找到 v1/v2 历史条目 ID", bool(id1 and id2 and id1 != id2))

        adapter_file = data_dir / "DPPAdapters" / (name + ".json")
        hist_dir = data_dir / "dpp-adapter-history" / name
        before_adapter = sha(adapter_file)
        before_history = tree_hash(hist_dir)

        # 默认当前 ↔ 历史 v1
        cur_diff = call("GET", "/dpp/adapters/history/diff?name=" + name + "&id=" + id1)
        ok("默认当前↔历史 v1 返回 ok/base=current",
           cur_diff.get("ok") is True and cur_diff.get("base") == "current"
           and cur_diff.get("baseVersion") == 3 and cur_diff.get("targetVersion") == 1,
           cur_diff)
        meta_fields = {m.get("field") for m in (cur_diff.get("metadata") or [])}
        ok("当前↔v1 metadata 含 version/opsVersion/notes",
           {"version", "opsVersion", "notes"}.issubset(meta_fields), meta_fields)

        # 历史 v1 → v2 差异和风险标记
        diff = call("GET", "/dpp/adapters/history/diff?name=" + name
                    + "&id=" + id2 + "&base=" + id1)
        ok("历史 v1→v2 比较 ok 且标签/版本正确",
           diff.get("ok") is True and diff.get("base") == id1
           and diff.get("targetID") == id2 and diff.get("baseVersion") == 1
           and diff.get("targetVersion") == 2, diff)
        ok("hosts/pathPrefixes/ignore 差异",
           diff.get("hosts", {}).get("added") == ["www.demo.example"]
           and diff.get("pathPrefixes", {}).get("removed") == ["/entry/"]
           and diff.get("protocol", {}).get("ignore", {}).get("removed") == [".ad"],
           diff.get("hosts"))
        proto = diff.get("protocol") or {}
        ok("views/actions 差异",
           proto.get("views", {}).get("added") == ["newView"]
           and proto.get("views", {}).get("changed") == ["postList"]
           and proto.get("actions", {}).get("added") == ["follow"]
           and proto.get("actions", {}).get("changed") == ["like"], proto)
        ok("protocol scalar profile 变化",
           any(s.get("field") == "profile" and s.get("before") == "ops"
               and s.get("after") == "ops2" for s in (proto.get("scalars") or [])),
           proto.get("scalars"))
        dl = diff.get("download") or {}
        ok("download 变化与字段",
           dl.get("changed") is True
           and any(f.get("field") == "detail" for f in (dl.get("fields") or [])), dl)
        flags = {f.get("code") for f in (diff.get("riskFlags") or [])}
        ok("风险 flags 完整",
           {"hosts-expanded", "path-prefix-removed", "new-actions", "actions-changed",
            "ignore-removed", "download-rules-changed", "ops-version-changed",
            "source-url-changed", "version-changed"}.issubset(flags), flags)
        ok("sourceURL 只标 changed，不泄漏 query 哨兵",
           diff.get("sourceURLChanged") is True
           and "SECRETPII" not in json.dumps(diff), diff.get("sourceURLChanged"))

        same = call("GET", "/dpp/adapters/history/diff?name=" + name
                    + "&id=" + id1 + "&base=" + id1)
        ok("同一历史快照自身比较无差异/无风险",
           same.get("ok") is True and same.get("metadata") == []
           and same.get("riskFlags") == []
           and same.get("hosts", {}).get("added") == []
           and same.get("download", {}).get("changed") is False, same)

        # 只读：适配器文件与历史目录全程不变
        ok("差异检查全程只读（适配器/历史字节不变）",
           sha(adapter_file) == before_adapter and tree_hash(hist_dir) == before_history)

        # 错误码
        missing_target = call("GET", "/dpp/adapters/history/diff?name=" + name
                              + "&id=backup-20260101-000000-000-1234abcd")
        ok("不存在目标历史 → history-not-found",
           missing_target.get("code") == "history-not-found", missing_target)
        bad_id = call("GET", "/dpp/adapters/history/diff?name=" + name + "&id=bad-id")
        ok("非法 id → invalid-input", bad_id.get("code") == "invalid-input", bad_id)
        bad_base = call("GET", "/dpp/adapters/history/diff?name=" + name
                        + "&id=" + id2 + "&base=bad-base")
        ok("非法 base → invalid-input", bad_base.get("code") == "invalid-input", bad_base)
        missing_base = call("GET", "/dpp/adapters/history/diff?name=" + name
                            + "&id=" + id2 + "&base=backup-20260101-000000-000-1234abcd")
        ok("不存在 base 历史 → history-not-found",
           missing_base.get("code") == "history-not-found", missing_base)
        missing_name = call("GET", "/dpp/adapters/history/diff?name=nope-" + tag + "&id=" + id1)
        ok("未知适配器/历史 → adapter-not-found 或 history-not-found",
           missing_name.get("code") in ("adapter-not-found", "history-not-found"), missing_name)

        # 损坏历史快照 → invalid-backup（目标与 base）
        v1_file = hist_dir / id1 / "adapter.json"
        if v1_file.exists():
            v1_file.write_bytes(v1_file.read_bytes() + b" ")
        corrupt_target = call("GET", "/dpp/adapters/history/diff?name=" + name + "&id=" + id1)
        ok("损坏目标快照 → invalid-backup",
           corrupt_target.get("code") == "invalid-backup", corrupt_target)
        corrupt_base = call("GET", "/dpp/adapters/history/diff?name=" + name
                            + "&id=" + id2 + "&base=" + id1)
        ok("损坏 base 快照 → invalid-backup",
           corrupt_base.get("code") == "invalid-backup", corrupt_base)

        snap = call("GET", "/panel/snapshot?name=dppadapterhistorydiff")
        ok("dppadapterhistorydiff 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100, snap)

        removed = call("POST", "/dpp/adapters/remove", {"name": name})
        ok("删除测试适配器并清历史",
           removed.get("ok") is True and not adapter_file.exists()
           and not hist_dir.exists(), removed)
        created = False
    finally:
        if created:
            try:
                call("POST", "/dpp/adapters/remove", {"name": name})
            except Exception:
                pass
        shutil.rmtree(work, ignore_errors=True)

    failed = [label for label, good in checks if not good]
    print(f"\nDPP 历史差异预检 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
