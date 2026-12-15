#!/usr/bin/env python3
r"""工作区全文搜索 E2E（v0.9.26 ②-1）：`POST /workspace/search` 字面量/正则/glob/上下文/限制。

在隔离实例的 agent 工作区下建唯一测试目录 → 写入嵌套文本 / 忽略目录 / 二进制 /
超 2MB 文件 → 桥查询各选项并核对命中路径/行号/列号/上下文/计数/截断 → 不存在路径与
工作区外路径报错 → 源文件内容与 mtime 不变。

前置：封闭实例（run-targeted 起）。不占前台。
用法：python3 tests/workspace-search-e2e.py（bash tests/run-targeted.sh workspace-search）
"""
import hashlib
import json
import os
import pathlib
import shutil
import sys
import time
import urllib.error
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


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


def search(body):
    return call("POST", "/workspace/search", body)


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    workspace = pathlib.Path(state.get("agentWorkspace") or "")
    if not workspace.is_dir():
        workspace = pathlib.Path(startup["dataDir"]) / "agent-workspace"
        workspace.mkdir(parents=True, exist_ok=True)
    rel = f"search-e2e-{uuid.uuid4().hex[:8]}"
    root = workspace / rel
    previous_access = None

    def set_access(level):
        names = {0: "confirm", 1: "auto", 2: "full"}
        if level not in names:
            return
        call("POST", "/agent/send", {"text": "/access " + names[level]})
        deadline = time.time() + 3
        while time.time() < deadline:
            if call("GET", "/agent/messages").get("accessLevel") == level:
                return
            time.sleep(0.1)

    try:
        (root / "sub").mkdir(parents=True)
        (root / ".git").mkdir()
        (root / "node_modules" / "pkg").mkdir(parents=True)
        (root / "a.txt").write_text(
            "Hello World\nNeedle one\nneedle two\nsecond needle word\nneedles plural\nneedle42\n",
            encoding="utf-8")
        (root / "root.md").write_text("Title root\nNeedle here\n", encoding="utf-8")
        (root / "sub" / "b.md").write_text("# Title\nNeedle Needle\n", encoding="utf-8")
        (root / ".git" / "config").write_text("needle git secret\n", encoding="utf-8")
        (root / "node_modules" / "pkg" / "x.js").write_text("needle dependency\n", encoding="utf-8")
        (root / "image.bin").write_bytes(b"needle\x00\xff\xfe\x00")
        big = b"needle\n" + b"a" * (2 * 1024 * 1024 + 32)
        (root / "big.txt").write_bytes(big)
        tracked = [root / "a.txt", root / "root.md", root / "sub" / "b.md"]
        before = {str(p): (sha(p), p.stat().st_mtime_ns) for p in tracked}

        page = search({"query": "needle", "path": rel, "context": 1})
        matches = page.get("matches") or []
        a_matches = [m for m in matches if m.get("path") == "a.txt"]
        md_matches = [m for m in matches if m.get("path", "").endswith(".md")]
        ok("字面量搜索命中并返回相对路径/行号/列号/上下文",
           page.get("ok") is True and page.get("root") == str(root)
           and [m.get("line") for m in a_matches] == [2, 3, 4, 5, 6]
           and a_matches[1].get("column") == 1 and a_matches[2].get("column") == 8
           and a_matches[0].get("before") == ["Hello World"]
           and a_matches[0].get("after") == ["needle two"]
           and len(md_matches) >= 2,
           f"a={[(m.get('line'), m.get('column')) for m in a_matches]} md={len(md_matches)}")
        ok("匹配按相对路径排序且文件内按行号升序",
           [m.get("path") for m in matches] == sorted(m.get("path") for m in matches)
           and all([x.get("line") for x in a_matches] ==
                   sorted(x.get("line") for x in a_matches) for _ in [0]),
           [m.get("path") for m in matches][:8])

        case = search({"query": "Needle", "path": rel, "glob": "a.txt", "caseSensitive": True})
        ok("caseSensitive 区分大小写",
           case.get("ok") is True
           and [m.get("line") for m in case.get("matches") or []] == [2],
           case.get("matches"))

        whole = search({"query": "needle", "path": rel, "glob": "a.txt", "wholeWord": True})
        ok("wholeWord 排除 needles",
           whole.get("ok") is True
           and [m.get("line") for m in whole.get("matches") or []] == [2, 3, 4],
           whole.get("matches"))

        regex = search({"query": "needle\\d+", "path": rel, "mode": "regex", "glob": "a.txt"})
        bad_regex = search({"query": "(", "path": rel, "mode": "regex"})
        unsafe = search({"query": "(a+)+", "path": rel, "mode": "regex"})
        ok("regex 命中且非法/嵌套量词被拒",
           regex.get("ok") is True
           and [m.get("line") for m in regex.get("matches") or []] == [6]
           and bool(bad_regex.get("error")) and bool(unsafe.get("error")),
           f"{regex.get('matches')} {bad_regex} {unsafe}")

        glob = search({"query": "needle", "path": rel, "glob": "**/*.md"})
        ok("glob 只搜匹配文件（**/*.md）",
           glob.get("ok") is True
           and {m.get("path") for m in glob.get("matches") or []} == {"root.md", "sub/b.md"}
           and all(not str(m.get("path")).endswith(".txt")
                   for m in glob.get("matches") or []),
           glob.get("matches"))

        js = search({"query": "needle", "path": rel, "glob": "*.js"})
        git = search({"query": "needle", "path": rel, "glob": "config"})
        ok("跳过 .git / node_modules 并计入 filesSkipped",
           js.get("ok") is True and js.get("matches") == []
           and git.get("ok") is True and git.get("matches") == []
           and (js.get("filesSkipped") or 0) >= 1,
           f"js={js} git={git}")

        binary = search({"query": "needle", "path": rel, "glob": "*.bin"})
        big_res = search({"query": "needle", "path": rel, "glob": "big.txt"})
        ok("跳过二进制与超 2MB 文件并计数",
           binary.get("matches") == [] and (binary.get("binarySkipped") or 0) >= 1
           and big_res.get("matches") == [] and (big_res.get("filesSkipped") or 0) >= 1,
           f"bin={binary} big={big_res}")

        trunc = search({"query": "Needle", "path": rel, "glob": "**/*.md", "maxResults": 1})
        exact = search({"query": "Needle", "path": rel, "glob": "**/*.md", "maxResults": 3})
        ok("maxResults 截断标记正确",
           trunc.get("ok") is True and len(trunc.get("matches") or []) == 1
           and trunc.get("matchesTruncated") is True and trunc.get("truncated") is True
           and exact.get("ok") is True and len(exact.get("matches") or []) == 3
           and exact.get("matchesTruncated") is not True and exact.get("truncated") is not True,
           f"trunc={trunc} exact={exact}")

        empty = search({"query": "definitely-absent-token", "path": rel})
        ok("无命中返回空 matches 且 ok",
           empty.get("ok") is True and empty.get("matches") == []
           and empty.get("truncated") is False, empty)

        missing = search({"query": "needle", "path": rel + "/does-not-exist"})
        empty_q = search({"query": "   ", "path": rel})
        ok("不存在路径与空查询报错",
           bool(missing.get("error")) and missing.get("ok") is False
           and bool(empty_q.get("error")) and empty_q.get("ok") is False,
           f"{missing} {empty_q}")

        # 工作区外路径：非完全访问时被访问闸门拒绝；结束后恢复原访问档。
        previous_access = call("GET", "/agent/messages").get("accessLevel", 0)
        if previous_access == 2:
            set_access(0)
        outside = search({"query": "needle", "path": "/etc"})
        ok("工作区外路径在非完全访问时被拒（Path … outside）",
           bool(outside.get("error")) and "outside the workspace" in str(outside.get("error"))
           and outside.get("ok") is False, outside)

        default_root = search({"query": "needle", "glob": "a.txt"})
        default_paths = [m.get("path") for m in default_root.get("matches") or []]
        ok("path 缺省搜索整个 agent 工作区（相对路径含子目录名）",
           default_root.get("ok") is True
           and default_root.get("root") == str(workspace)
           and any(p == f"{rel}/a.txt" for p in default_paths),
           f"root={default_root.get('root')} paths={default_paths[:5]}")

        after = {str(p): (sha(p), p.stat().st_mtime_ns) for p in tracked}
        ok("搜索为只读：源文件内容与 mtime 未变", before == after,
           f"before={before} after={after}")
    finally:
        if previous_access == 2:
            set_access(2)
        shutil.rmtree(root, ignore_errors=True)
    failed = [label for label, passed in checks if not passed]
    print(f"\n工作区搜索 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
