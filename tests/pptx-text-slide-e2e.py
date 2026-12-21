#!/usr/bin/env python3
"""O-20 PPTX 插入纯文字页 E2E（v0.9.47）。

Markdown 生成基准 .pptx → 末尾插入/指定页后插入（标题+要点）→ 独立回读验证
页数/标题/要点/隐藏状态/源文件不变/其他部件保留 → 错误码 → 快照 pptxtextslide。
不占前台/不联网。
"""
import hashlib
import json
import pathlib
import shutil
import sys
import tempfile
import urllib.error
import urllib.request
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:500]}"), flush=True)


def call(method, path, body=None, timeout=120):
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


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="pptx-text-slide-e2e-"))
    source = folder / "source.pptx"
    end_out = folder / "end.pptx"
    after_out = folder / "after.pptx"
    try:
        made = call("POST", "/documents/presentation/export", {
            "outline": "# Source Deck\n## Opening\n- point one\n- point two",
            "path": str(source), "title": "Source Deck"})
        ok("O-20 生成基准 pptx", made.get("ok") is True and source.is_file(), made)
        if not source.is_file():
            return 1
        source_hash = sha(source)
        read0 = call("POST", "/documents/presentation", {"path": str(source)})
        ok("O-20 基准回读 1 页", read0.get("slides") == 1, read0)

        added = call("POST", "/documents/presentation/text-slide", {
            "path": str(source), "output": str(end_out),
            "title": "Summary & Next", "bodyLines": ["One & two", "Three"]})
        ok("O-20 末尾插入文字页", added.get("ok") is True and added.get("slides") == 2
           and added.get("position") == 2 and end_out.is_file(), added)
        if end_out.is_file():
            with zipfile.ZipFile(end_out) as z:
                bad = z.testzip()
                names = z.namelist()
                slide_xml = z.read("ppt/slides/slide2.xml").decode("utf-8")
            ok("O-20 zip 校验 + 部件", bad is None
               and "ppt/slides/slide2.xml" in names
               and "ppt/slides/_rels/slide2.xml.rels" in names
               and "Summary &amp; Next" in slide_xml
               and "One &amp; two" in slide_xml, bad)
            read1 = call("POST", "/documents/presentation", {"path": str(end_out)})
            md1 = read1.get("markdown") or ""
            ok("O-20 独立回读标题+要点", read1.get("slides") == 2
               and "Summary & Next" in md1 and "- One & two" in md1 and "- Three" in md1
               and "show=\"0\"" not in slide_xml
               and 2 not in (read1.get("hidden") or []), read1)

        after = call("POST", "/documents/presentation/text-slide", {
            "path": str(source), "output": str(after_out), "after": 1,
            "title": "Inserted", "body": "A\nB"})
        ok("O-20 指定页后插入", after.get("ok") is True and after.get("slides") == 2
           and after.get("position") == 2, after)
        if after_out.is_file():
            read2 = call("POST", "/documents/presentation", {"path": str(after_out)})
            md2 = read2.get("markdown") or ""
            first = md2.find("Opening")
            inserted_at = md2.find("Inserted")
            ok("O-20 插入位置正确", read2.get("slides") == 2
               and first >= 0 and inserted_at > first
               and "- A" in md2 and "- B" in md2, read2)
        same = call("POST", "/documents/presentation/text-slide", {
            "path": str(source), "output": str(source), "title": "X"})
        ok("O-20 same-path 拒绝", same.get("ok") is False and same.get("code") == "same-path", same)
        exists = call("POST", "/documents/presentation/text-slide", {
            "path": str(source), "output": str(end_out), "title": "X"})
        ok("O-20 output-exists 拒绝", exists.get("ok") is False
           and exists.get("code") == "output-exists", exists)
        out_of_range = call("POST", "/documents/presentation/text-slide", {
            "path": str(source), "output": str(folder / "range.pptx"),
            "after": 5, "title": "X"})
        ok("O-20 after 越界拒绝", out_of_range.get("ok") is False
           and out_of_range.get("code") == "invalid-input", out_of_range)
        empty = call("POST", "/documents/presentation/text-slide", {
            "path": str(source), "output": str(folder / "empty.pptx"),
            "title": " ", "bodyLines": [" " ]})
        ok("O-20 空内容拒绝", empty.get("ok") is False
           and empty.get("code") == "invalid-input", empty)
        both = call("POST", "/documents/presentation/text-slide", {
            "path": str(source), "output": str(folder / "both.pptx"),
            "title": "T", "body": "a", "bodyLines": ["a"]})
        ok("O-20 body/bodyLines 互斥", both.get("ok") is False
           and both.get("code") == "invalid-input", both)
        missing = call("POST", "/documents/presentation/text-slide", {
            "path": str(folder / "nope.pptx"), "output": str(folder / "nope-out.pptx"),
            "title": "T"})
        ok("O-20 坏源拒绝", missing.get("ok") is False
           and missing.get("code") in ("malformed-package", "io-failed"), missing)
        ok("O-20 源文件未修改", sha(source) == source_hash)
        snap = call("GET", "/panel/snapshot?name=pptxtextslide", timeout=60)
        ok("O-20 pptxtextslide 快照", snap.get("path")
           and pathlib.Path(snap.get("path", "")).is_file()
           and snap.get("width", 0) >= 540 and snap.get("height", 0) >= 520, snap)
        passed = sum(1 for _, cond in checks if cond)
        print(f"\npptx-text-slide E2E: {passed}/{len(checks)} passed")
        return 0 if passed == len(checks) else 1
    finally:
        shutil.rmtree(folder, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
