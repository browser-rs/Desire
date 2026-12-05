#!/usr/bin/env python3
"""统一备份 E2E（v0.8.96 件 6）。

封闭实例 A：播种 8 个新域（权限 / 站点设置 / 标签组 / 表单档案 / 技能 / 定时任务 /
RSS 订阅 / 白板）→ 导出（归档 v2）→ 预览。
新数据目录实例 B：导入（replace）→ 逐域断言恢复 → 再导出看计数。
另验 v1 归档仍能导入（老版本备份兼容）。

用法：python3 tests/backup-e2e.py [--keep]
"""

import json
import pathlib
import shutil
import subprocess
import sys
import time
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parents[1]
BRIDGE = "http://127.0.0.1:8799"
ISOLATED_PREFS = "me.siwi.Desire.automation"


def http(method, url, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def bridge(method, path, body=None, timeout=60):
    return http(method, BRIDGE + path, body, timeout)


def wait_bridge(data_dir, timeout=60):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            state = bridge("GET", "/state", timeout=2)
            if (state.get("startup") or {}).get("dataDir") == data_dir:
                return state
        except Exception:  # noqa: BLE001
            pass
        time.sleep(0.4)
    raise RuntimeError(f"bridge did not come up for {data_dir}")


def quit_app():
    try:
        bridge("POST", "/app/quit", {}, timeout=5)
    except Exception:  # noqa: BLE001
        pass
    deadline = time.time() + 20
    while time.time() < deadline:
        try:
            bridge("GET", "/state", timeout=1)
        except Exception:  # noqa: BLE001
            return
        time.sleep(0.3)


def launch_fresh():
    out = subprocess.run([str(ROOT / "tools/launch-hermetic.sh"), "--fresh"],
                         capture_output=True, text=True, check=True).stdout
    data_dir = next(line.split(":", 1)[1].strip() for line in out.splitlines()
                    if line.startswith("dataDir:"))
    wait_bridge(data_dir)
    return data_dir


def main():
    keep = "--keep" in sys.argv
    checks = []

    def ok(name, condition, detail=""):
        checks.append((name, bool(condition)))
        print(("✓ " if condition else "✗ ") + name + (f"  {detail}" if detail and not condition else ""))

    data_a = launch_fresh()
    backup = pathlib.Path(data_a) / "backup-e2e.json"
    try:
        state = bridge("GET", "/state")
        startup = state.get("startup") or {}
        ok("封闭实例四项齐全",
           startup.get("dataDir") == data_a and startup.get("prefs") == "isolated"
           and startup.get("secrets") == "file" and startup.get("windowFrames") == "blocked",
           str(startup))

        # 播种 8 个新域。
        bridge("POST", "/permissions",
               {"host": "backup-e2e.example", "type": "microphone", "decision": "deny"})
        bridge("POST", "/site-settings/darkmode", {"host": "backup-e2e.example", "enabled": True})
        bridge("POST", "/tabgroups/create", {"name": "Backup E2E"})
        bridge("POST", "/autofill/update",
               {"label": "Backup E2E", "email": "backup@example.com"})
        bridge("POST", "/autofill/save-current", {})
        bridge("POST", "/skills/file/write", {
            "path": "backup-e2e-skill/SKILL.md",
            "content": "---\nname: backup-e2e-skill\ndescription: Backup E2E skill\n---\n\nBody.\n",
        })
        tasks_json = json.dumps({"tasks": [
            {"name": "Backup E2E Task", "prompt": "say hi", "everyMinutes": 120},
        ]})
        bridge("POST", "/agent/tasks/import", {"json": tasks_json})
        bridge("POST", "/feeds/subscribe",
               {"url": "https://backup-e2e.example/feed.xml", "title": "Backup Feed"})
        whiteboard = bridge("POST", "/whiteboard", {
            "action": "append",
            "blocks": [{"type": "note", "title": "Backup", "content": "hello"}],
        })
        ok("白板播种", whiteboard.get("ok") is True, str(whiteboard)[:300])

        exported = bridge("POST", "/backup/export", {"path": str(backup)}, timeout=120)
        counts = exported.get("counts") or {}
        ok("导出成功", exported.get("ok") is True and backup.is_file(), str(exported)[:300])
        for domain in ("permissions", "siteSettings", "tabGroups", "formProfiles",
                       "skills", "schedules", "feeds"):
            ok(f"导出含 {domain}", (counts.get(domain) or 0) >= 1, str(counts))
        ok("导出含 whiteboards", (counts.get("whiteboards") or 0) >= 1, str(counts))
        preview = bridge("POST", "/backup/preview", {"path": str(backup)})
        ok("预览为 v2", preview.get("version") == 2 and preview.get("supported") is True,
           str(preview)[:300])
    finally:
        quit_app()

    data_b = launch_fresh()
    try:
        imported = bridge("POST", "/backup/import",
                          {"path": str(backup), "mode": "replace"}, timeout=120)
        applied = imported.get("applied") or {}
        ok("导入成功", imported.get("ok") is True, str(imported)[:300])
        for domain in ("permissions", "siteSettings", "tabGroups", "formProfiles",
                       "skills", "schedules", "feeds", "whiteboards"):
            ok(f"导入应用 {domain}", (applied.get(domain) or 0) >= 1, str(applied))

        perms = bridge("GET", "/permissions")
        ok("权限规则恢复",
           any(r.get("host") == "backup-e2e.example" for r in perms.get("rules") or []),
           str(perms)[:300])
        site = bridge("GET", "/site-settings?host=backup-e2e.example")
        ok("站点设置恢复", site.get("darkMode") is True, str(site)[:300])
        groups = bridge("GET", "/tabgroups").get("groups") or []
        ok("标签组恢复", any(g.get("name") == "Backup E2E" for g in groups), str(groups)[:300])
        profiles = bridge("GET", "/autofill/profiles")
        ok("表单档案恢复", "backup@example.com" in json.dumps(profiles), str(profiles)[:300])
        files = bridge("GET", "/skills/files").get("files") or []
        ok("技能恢复", any("backup-e2e-skill" in f for f in files), str(files)[:300])
        tasks = bridge("GET", "/agent/tasks/export").get("json") or ""
        ok("定时任务恢复", "Backup E2E Task" in tasks, tasks[:200])
        feeds = bridge("GET", "/feeds").get("feeds") or []
        ok("RSS 订阅恢复",
           any(f.get("url") == "https://backup-e2e.example/feed.xml" for f in feeds),
           str(feeds)[:300])
        board = bridge("POST", "/whiteboard", {"action": "get", "includeContent": True})
        ok("白板恢复", any(b.get("content") == "hello" for b in board.get("blocks") or []),
           str(board)[:300])

        again = bridge("POST", "/backup/export",
                       {"path": str(pathlib.Path(data_b) / "reexport.json")}, timeout=120)
        counts2 = again.get("counts") or {}
        ok("再导出计数保持",
           (counts2.get("feeds") or 0) >= 1 and (counts2.get("skills") or 0) >= 1,
           str(counts2))

        # v1 兼容：老版本归档（单域、空书签）仍能导入。
        v1 = pathlib.Path(data_b) / "v1.json"
        v1.write_text(json.dumps({
            "version": 1,
            "exportedAt": 0,
            "appVersion": "0.8.95",
            "payloads": {"bookmarks": "W10="},  # base64("[]")
            "counts": {"bookmarks": 0},
        }), encoding="utf-8")
        legacy = bridge("POST", "/backup/import", {"path": str(v1), "mode": "merge"})
        ok("v1 归档仍可导入", legacy.get("ok") is True, str(legacy)[:300])
        return 0
    finally:
        quit_app()
        for _ in range(2):
            subprocess.run(["defaults", "delete", ISOLATED_PREFS],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if keep:
            print(f"kept data dirs: {data_a} {data_b}")
        else:
            shutil.rmtree(data_a, ignore_errors=True)
            shutil.rmtree(data_b, ignore_errors=True)
        failed = [name for name, good in checks if not good]
        print(f"\n统一备份 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
        for name in failed:
            print(f"  ✗ {name}")
        if failed:
            sys.exit(1)


if __name__ == "__main__":
    sys.exit(main())
