#!/usr/bin/env python3
r"""技能版本历史 E2E（v0.9.25 ②-1）：多版快照 / diff / 恢复 / 保留上限 / 目录技能。"""
import json
import pathlib
import sys
import time
import urllib.parse
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def skill_content(name, version, note=""):
    return f"---\nname: {name}\ndescription: history test {version}\n---\nbody line {version}\n{note}\n"


def main() -> int:
    guard_single_dev_instance()
    startup = (call("GET", "/state").get("startup") or {})
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    ts = int(time.time())
    name = f"hist-e2e-{ts}"
    dirname = f"hist-dir-{ts}"
    try:
        # 三版写入 → 三份快照
        for v in (1, 2, 3):
            w = call("POST", "/skills/file/write",
                     {"path": f"{name}.md", "content": skill_content(name, v)})
            if not w.get("ok"):
                ok(f"写第 {v} 版技能", False, str(w))
        versions = call("GET", f"/skills/versions?name={name}").get("versions") or []
        ok("三版写入得到 3 份快照且最新在前",
           len(versions) == 3 and versions[0].get("current") is True
           and versions[-1].get("savedAt", 0) <= versions[0].get("savedAt", 0), str(versions[:2]))
        first_id = versions[-1]["id"]
        latest_id = versions[0]["id"]
        ok("最新快照 id 与当前内容匹配", latest_id.endswith(".md") and bool(latest_id))

        diff = call("GET", f"/skills/versions/diff?name={name}&id={urllib.parse.quote(first_id)}")
        lines = diff.get("diff") or []
        ok("diff 返回新增/删除行",
           diff.get("ok") is True and any(l.get("kind") == "delete" and "line 1" in l.get("text", "") for l in lines)
           and any(l.get("kind") == "insert" and "line 3" in l.get("text", "") for l in lines)
           and diff.get("added", 0) >= 1 and diff.get("removed", 0) >= 1, str(diff)[:300])

        # 恢复第一版
        restored = call("POST", "/skills/versions/restore", {"name": name, "id": first_id})
        body = call("GET", f"/skills/file?path={urllib.parse.quote(name + '.md')}").get("content", "")
        ok("恢复第一版成功且文件内容回到第一版",
           restored.get("ok") is True and "body line 1" in body and "body line 3" not in body,
           f"{restored} body={body[:80]}")
        versions2 = call("GET", f"/skills/versions?name={name}").get("versions") or []
        ok("恢复前后都写了快照（版本数增加）", len(versions2) >= 5, str(len(versions2)))
        ok("恢复后当前版本标记在新快照上", versions2 and versions2[0].get("current") is True,
           str(versions2[:1]))

        # 不合法恢复被拒
        bad1 = call("POST", "/skills/versions/restore", {"name": name, "id": "../x.md"})
        bad2 = call("POST", "/skills/versions/restore", {"name": name, "id": "nope.md"})
        ok("非法/不存在的版本恢复被拒",
           bad1.get("ok") is False and bad2.get("ok") is False, f"{bad1} {bad2}")
        empty_diff = call("GET", f"/skills/versions/diff?name={name}&id=nope.md")
        ok("不存在的版本 diff 返回错误", "error" in empty_diff, str(empty_diff))

        # 保留上限 10 份
        for v in range(4, 16):
            call("POST", "/skills/file/write",
                 {"path": f"{name}.md", "content": skill_content(name, v)})
        versions3 = call("GET", f"/skills/versions?name={name}").get("versions") or []
        ok("超过 10 版时只保留最新 10 份", len(versions3) == 10, str(len(versions3)))
        ok("被淘汰的最旧版本不再在列表",
           first_id not in [v.get("id") for v in versions3], str([v.get("id") for v in versions3[:2]]))

        # 目录技能：v0.9.38 A-09 起整树快照（含 companion 文件），恢复替换整目录
        dw = call("POST", "/skills/file/write",
                  {"path": f"{dirname}/SKILL.md", "content": skill_content(dirname, 1)})
        nw = call("POST", "/skills/file/write",
                  {"path": f"{dirname}/notes.txt", "content": "companion-notes"})
        dw2 = call("POST", "/skills/file/write",
                   {"path": f"{dirname}/SKILL.md", "content": skill_content(dirname, 2)})
        dv = call("GET", f"/skills/versions?name={dirname}").get("versions") or []
        ok("目录技能整树版本包含 SKILL.md 与 companion 变化",
           dw.get("ok") and nw.get("ok") and dw2.get("ok") and len(dv) == 3
           and all(v.get("kind") == "tree" for v in dv)
           and dv[0].get("fileCount") == 2 and dv[-1].get("fileCount") == 1, str(dv))
        old_id = dv[-1]["id"]
        rr = call("POST", "/skills/versions/restore", {"name": dirname, "id": old_id})
        dbody = call("GET", f"/skills/file?path={urllib.parse.quote(dirname + '/SKILL.md')}").get("content", "")
        notes_resp = call("GET", f"/skills/file?path={urllib.parse.quote(dirname + '/notes.txt')}")
        ok("目录技能恢复旧树：SKILL.md 回旧版、旧版不存在的 companion 被移除",
           rr.get("ok") is True and "body line 1" in dbody
           and "no such file" in (notes_resp.get("error") or ""),
           f"{rr} notes={notes_resp}")
        ok("旧版 SKILL.md 内容正确", "body line 2" not in dbody)

        # 清理（技能与运行；历史保留在隔离实例）
        call("POST", "/skills/delete", {"name": name})
        call("POST", "/skills/delete", {"name": dirname})
    finally:
        try:
            call("POST", "/skills/delete", {"name": name})
            call("POST", "/skills/delete", {"name": dirname})
        except Exception:
            pass
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    print("skill-history OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
