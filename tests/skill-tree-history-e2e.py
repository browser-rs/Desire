#!/usr/bin/env python3
"""技能目录整树版本历史 E2E（v0.9.38 A-09）。

覆盖：companion 文件变化触发 tree 快照、版本 kind/fileCount/current、文件级 diff、
整目录恢复（恢复前快照当前树、恢复旧版删除新增 companion/恢复旧 companion）、
legacy 单 md 历史兼容、损坏 tree manifest 被列表跳过、非法 id、快照 PNG。
用法：python3 tests/skill-tree-history-e2e.py（run-targeted skill-tree-history）
前置：封闭实例。不占前台、不联网。
"""
import json
import os
import pathlib
import shutil
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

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


def skill_md(name, version):
    return f"---\nname: {name}\ndescription: tree history {version}\n---\nbody line {version}\n"


def read_file(path):
    return call("GET", "/skills/file?path=" + urllib.parse.quote(path)).get("content")


def versions(name):
    return call("GET", f"/skills/versions?name={urllib.parse.quote(name)}").get("versions") or []


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    data_dir = instance_data_dir()
    if startup.get("prefs") != "isolated" or not data_dir:
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    ts = int(time.time())
    name = f"tree-e2e-{ts}"
    legacy = f"tree-legacy-{ts}"
    corrupt_dir = None
    try:
        for path, content in [
            (f"{name}/SKILL.md", skill_md(name, 1)),
            (f"{name}/reference.md", "ref one\n"),
            (f"{name}/notes.txt", "companion-notes\n"),
            (f"{name}/SKILL.md", skill_md(name, 2)),
        ]:
            w = call("POST", "/skills/file/write", {"path": path, "content": content})
            ok(f"写 {path}", w.get("ok") is True, w)

        dv = versions(name)
        tree_rows = [v for v in dv if v.get("kind") == "tree"]
        ok("目录技能写 SKILL/companion 每一步产生 tree 版本且最新在前",
           len(tree_rows) == 4 and len(dv) == 4
           and all(v.get("kind") == "tree" for v in dv)
           and dv[0].get("current") is True
           and dv[0].get("fileCount") == 3
           and dv[-1].get("fileCount") == 1
           and all(v.get("id", "").startswith("tree-") for v in dv), dv)
        ids = [v["id"] for v in dv]
        ok("tree 版本列表各版本 fileCount 正确",
           [v.get("fileCount") for v in dv] == [3, 3, 2, 1]
           and len(set(ids)) == 4, [(v.get("id"), v.get("fileCount")) for v in dv])

        oldest_id = dv[-1]["id"]
        diff = call("GET", "/skills/versions/diff?name=" + urllib.parse.quote(name)
                    + "&id=" + urllib.parse.quote(oldest_id))
        changes = {c.get("path"): c for c in (diff.get("files") or [])}
        lines = diff.get("diff") or []
        ok("tree diff 报告文件级新增/修改与 SKILL.md 行级 diff",
           diff.get("ok") is True and diff.get("kind") == "tree"
           and len(diff.get("files") or []) == 3
           and changes.get("SKILL.md", {}).get("kind") == "changed"
           and changes.get("reference.md", {}).get("kind") == "added"
           and changes.get("notes.txt", {}).get("kind") == "added"
           and any(l.get("kind") == "delete" and "line 1" in l.get("text", "") for l in lines)
           and any(l.get("kind") == "insert" and "line 2" in l.get("text", "") for l in lines),
           diff)

        # 记录当前（含两个 companion）的版本 id，之后恢复最旧版本再校验完整替换与可恢复。
        full_id = dv[0]["id"]
        restored = call("POST", "/skills/versions/restore", {"name": name, "id": oldest_id})
        ok("恢复最旧 tree 版本成功：返回 kind/version",
           restored.get("ok") is True and restored.get("kind") == "tree"
           and (restored.get("version") or {}).get("id") == oldest_id
           and (restored.get("version") or {}).get("fileCount") == 1, restored)
        body = read_file(f"{name}/SKILL.md")
        notes_resp = call("GET", "/skills/file?path=" + urllib.parse.quote(f"{name}/notes.txt"))
        ref_resp = call("GET", "/skills/file?path=" + urllib.parse.quote(f"{name}/reference.md"))
        ok("树恢复替换整个目录：SKILL.md 回旧版、旧版不存在的 companion 被移除",
           "body line 1" in (body or "") and "body line 2" not in (body or "")
           and "no such file" in (notes_resp.get("error") or "")
           and "no such file" in (ref_resp.get("error") or ""),
           (body, notes_resp, ref_resp))
        dv2 = versions(name)
        current_rows = [v for v in dv2 if v.get("current") is True]
        ok("恢复后选中旧版本标 current；恢复前当前树已保存为新快照",
           len(dv2) == 5 and len(current_rows) == 1
           and current_rows[0].get("id") == oldest_id, dv2)
        ok("恢复前完整树快照仍在（id 保留）", any(v.get("id") == full_id for v in dv2))

        regained = call("POST", "/skills/versions/restore", {"name": name, "id": full_id})
        ok("可恢复回含 companion 的版本（目录完整回来）",
           regained.get("ok") is True
           and "body line 2" in (read_file(f"{name}/SKILL.md") or "")
           and read_file(f"{name}/reference.md") == "ref one\n"
           and read_file(f"{name}/notes.txt") == "companion-notes\n", regained)

        # 删除 companion 后自动快照：此时旧版本仍可恢复
        d = call("POST", "/skills/file/delete", {"path": f"{name}/notes.txt"})
        missing_notes = call("GET", "/skills/file?path=" + urllib.parse.quote(f"{name}/notes.txt"))
        ok("删除 companion 后 reload 且 tree 快照更新（无 notes）",
           d.get("ok") is True and "no such file" in (missing_notes.get("error") or "")
           and versions(name)[0].get("fileCount") == 2, (d, missing_notes))

        # 损坏一个 tree manifest → 列表跳过该版本，不崩溃
        corrupt_dir = pathlib.Path(data_dir) / "skill-backups" / "tree-history" / name / oldest_id
        if (corrupt_dir / "manifest.json").is_file():
            (corrupt_dir / "manifest.json").write_text("{broken")
            dv3 = versions(name)
            ok("损坏 tree manifest 被列表跳过且其它版本可用",
               all(v.get("id") != oldest_id for v in dv3)
               and any(v.get("id") == full_id for v in dv3), dv3[:3])
        else:
            ok("找到 tree 版本目录用于损坏夹具", False, str(corrupt_dir))

        # legacy 单 md 仍是 legacy 快照且可恢复
        call("POST", "/skills/file/write", {"path": f"{legacy}.md", "content": skill_md(legacy, 1)})
        call("POST", "/skills/file/write", {"path": f"{legacy}.md", "content": skill_md(legacy, 2)})
        lv = versions(legacy)
        ok("单 md 技能保持 legacy 快照/kind=legacy/fileCount=1",
           len(lv) == 2 and all(v.get("kind") == "legacy" and v.get("fileCount") == 1 for v in lv)
           and lv[0].get("id", "").endswith(".md") and lv[0].get("current") is True, lv)
        lr = call("POST", "/skills/versions/restore", {"name": legacy, "id": lv[-1]["id"]})
        ok("legacy 版本恢复仍工作",
           lr.get("ok") is True and "body line 1" in (read_file(f"{legacy}.md") or ""), lr)

        bad_id = call("POST", "/skills/versions/restore",
                      {"name": name, "id": "tree-20261218-000000-000-deadbeef"})
        bad_path = call("POST", "/skills/versions/restore", {"name": name, "id": "../x.md"})
        ok("不存在/非法 versionID 恢复被拒",
           bad_id.get("ok") is False and bad_path.get("ok") is False, (bad_id, bad_path))

        snap = call("GET", "/panel/snapshot?name=skillhistory")
        ok("skillhistory 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", ""))
           and os.path.getsize(snap.get("path", "")) > 1000, snap)
    finally:
        try:
            call("POST", "/skills/delete", {"name": name})
            call("POST", "/skills/delete", {"name": legacy})
        except Exception:
            pass
        if corrupt_dir:
            shutil.rmtree(corrupt_dir.parents[1] / "tree-history" / name, ignore_errors=True)
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
