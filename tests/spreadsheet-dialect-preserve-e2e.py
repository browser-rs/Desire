#!/usr/bin/env python3
"""CSV/TSV 方言（分隔符/编码/BOM/换行）保存保留 E2E（v0.9.46 O-21）。

覆盖：分号+CRLF、UTF-8 BOM+CRLF、GB18030 中文、GB18030 不可编码拒绝且零写、
TSV tab+LF、逗号 LF；真实 Viewer 打开/编辑/保存路径、备份 .bak 原始字节、
GET /spreadsheet textDialect、保存响应 dialect、源文件不改直到保存。
不占前台、不联网。
用法：python3 tests/spreadsheet-dialect-preserve-e2e.py（run-targeted spreadsheet-dialect-preserve）
前置：封闭实例（run-targeted 起）。
"""
import hashlib
import json
import pathlib
import shutil
import sys
import tempfile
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
          + ("" if cond or not detail else f" — {str(detail)[:600]}"), flush=True)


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


def read_sheet(path, **query):
    qs = urllib.parse.urlencode({"path": str(path), **query})
    return call("GET", "/spreadsheet?" + qs)


def panes(path):
    return call("GET", "/spreadsheet/panes?" + urllib.parse.urlencode(
        {"path": str(path), "sheet": 1, "viewportWidth": 700, "viewportHeight": 420,
         "scrollX": 0, "scrollY": 0}))


def open_viewer(path, min_rows=2):
    call("POST", "/open-file", {"path": str(path)})
    deadline = time.time() + 12
    while time.time() < deadline:
        p = panes(path)
        if p.get("ok") is True and (p.get("rowCount") or 0) >= min_rows:
            return True
        time.sleep(0.2)
    return False


def edit(action, path, row, col, value):
    return call("POST", "/spreadsheet/panes/action", {
        "path": str(path), "sheet": 1, "action": "edit",
        "row": row, "col": col, "value": value})


def save(path):
    return call("POST", "/spreadsheet/panes/action", {
        "path": str(path), "sheet": 1, "action": "save"})


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not instance_data_dir():
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-o21-"))
    tabs_before = {t.get("id") for t in (call("GET", "/state").get("tabs") or [])}
    try:
        # 1) 分号 + CRLF + UTF-8 无 BOM
        semi = work / "semi.csv"
        original_semi = "name;note\r\nAlice;hi\r\n".encode("utf-8")
        semi.write_bytes(original_semi)
        ok("分号 CSV Viewer 打开", open_viewer(semi))
        read = read_sheet(semi)
        d = read.get("textDialect") or {}
        ok("GET /spreadsheet 回显分号/CRLF/无 BOM",
           d.get("delimiter") == ";" and d.get("newline") == "crlf"
           and d.get("encoding") == "utf8" and d.get("hasUTF8BOM") is False, read)
        ok("编辑前文件字节不变", semi.read_bytes() == original_semi)
        edited = edit("edit", semi, 1, 1, "Bob")
        saved = save(semi)
        b = semi.read_bytes()
        bak = pathlib.Path(str(semi) + ".bak")
        ok("分号+CRLF 保存写回分号、CRLF、无 BOM、值更新",
           edited.get("ok") is True and saved.get("ok") is True
           and saved.get("saved") is True
           and (saved.get("dialect") or {}).get("delimiter") == ";"
           and (saved.get("dialect") or {}).get("newline") == "crlf"
           and b == "name;note\r\nAlice;Bob\r\n".encode("utf-8"),
           (edited, saved, b[:80]))
        ok("分号保存生成 .bak 原始字节", bak.is_file() and bak.read_bytes() == original_semi,
           bak)

        # 2) UTF-8 BOM + CRLF
        bom = work / "bom.csv"
        original_bom = b"\xef\xbb\xbf" + "a,b\r\n1,2\r\n".encode("utf-8")
        bom.write_bytes(original_bom)
        ok("BOM CSV Viewer 打开", open_viewer(bom))
        d = read_sheet(bom).get("textDialect") or {}
        ok("BOM/CRLF 检测", d.get("hasUTF8BOM") is True
           and d.get("delimiter") == "," and d.get("newline") == "crlf", d)
        edit("edit", bom, 1, 1, "9")
        saved_bom = save(bom)
        b = bom.read_bytes()
        text_after = b[3:].decode("utf-8")
        ok("BOM 保存保留 BOM 前缀且首格无重复 BOM、CRLF",
           saved_bom.get("ok") is True and b[:3] == b"\xef\xbb\xbf"
           and text_after == "a,b\r\n1,9\r\n"
           and "\ufeff" not in text_after, (saved_bom, b[:40]))
        bak = pathlib.Path(str(bom) + ".bak")
        ok("BOM 保存 .bak 原始字节", bak.is_file() and bak.read_bytes() == original_bom)

        # 3) GB18030 中文
        gb = work / "gb.csv"
        original_gb = "标题,数值\n你好,42\n".encode("gb18030")
        gb.write_bytes(original_gb)
        ok("GB18030 CSV Viewer 打开", open_viewer(gb))
        read_gb = read_sheet(gb)
        d = read_gb.get("textDialect") or {}
        rows = read_gb.get("rows") or []
        ok("GB18030 检测并正确解码中文",
           d.get("encoding") == "gb18030" and d.get("newline") == "lf"
           and rows and rows[0] and rows[0][0] == "标题", (d, rows[:2]))
        edit("edit", gb, 1, 1, "世界")
        saved_gb = save(gb)
        b = gb.read_bytes()
        utf8_ok = True
        try:
            b.decode("utf-8")
        except UnicodeDecodeError:
            utf8_ok = False
        ok("GB18030 保存按原编码写回中文",
           saved_gb.get("ok") is True
           and (saved_gb.get("dialect") or {}).get("encoding") == "gb18030"
           and b.decode("gb18030") == "标题,数值\n你好,世界\n"
           and not utf8_ok, (saved_gb, b[:40]))
        bak = pathlib.Path(str(gb) + ".bak")
        ok("GB18030 保存 .bak 原始字节", bak.is_file() and bak.read_bytes() == original_gb)

        # 4) GB18030 不可表示字符：拒绝保存且零写/无新 .bak
        bak.unlink()
        before_hash = sha(gb)
        bad_edit = edit("edit", gb, 0, 0, "\ufffe")
        refused = save(gb)
        ok("不可编码内容保存被拒 code=encoding-unsupported",
           bad_edit.get("ok") is True
           and refused.get("ok") is False and refused.get("code") == "encoding-unsupported",
           (bad_edit, refused))
        ok("拒绝时源文件 SHA 不变且不创建 .bak",
           sha(gb) == before_hash and not bak.exists(), (sha(gb), before_hash, bak.exists()))
        edit("edit", gb, 0, 0, "标题")
        recovered = save(gb)
        ok("移除不可编码字符后可正常保存且创建 .bak",
           recovered.get("ok") is True and recovered.get("saved") is True
           and bak.is_file() and gb.read_bytes().decode("gb18030") == "标题,数值\n你好,世界\n",
           recovered)

        # 5) TSV tab + LF
        tsv = work / "data.tsv"
        original_tsv = "a\tb\n1\t2\n".encode("utf-8")
        tsv.write_bytes(original_tsv)
        ok("TSV Viewer 打开", open_viewer(tsv))
        d = read_sheet(tsv).get("textDialect") or {}
        ok("TSV 检测 tab/LF", d.get("delimiter") == "\t" and d.get("newline") == "lf", d)
        edit("edit", tsv, 1, 1, "3")
        saved_tsv = save(tsv)
        ok("TSV 保存保持 tab/LF 且不写逗号",
           saved_tsv.get("ok") is True
           and (saved_tsv.get("dialect") or {}).get("delimiter") == "\t"
           and tsv.read_bytes() == "a\tb\n1\t3\n".encode("utf-8"),
           (saved_tsv, tsv.read_bytes()))

        # 6) 普通逗号 LF
        comma = work / "plain.csv"
        original_comma = "a,b\n1,2\n".encode("utf-8")
        comma.write_bytes(original_comma)
        ok("逗号 CSV Viewer 打开", open_viewer(comma))
        edit("edit", comma, 1, 1, "5")
        saved_comma = save(comma)
        ok("逗号 LF 保存保持逗号/LF/无 BOM",
           saved_comma.get("ok") is True
           and comma.read_bytes() == "a,b\n1,5\n".encode("utf-8"),
           (saved_comma, comma.read_bytes()))
        saved_d = saved_comma.get("dialect") or {}
        ok("保存响应带完整 dialect 字段",
           saved_d.get("encoding") == "utf8" and saved_d.get("delimiter") == ","
           and saved_d.get("hasUTF8BOM") is False and saved_d.get("newline") == "lf"
           and bool(saved_d.get("summary")), saved_d)
    finally:
        try:
            st = call("GET", "/state")
            for idx in sorted([i for i, t in enumerate(st.get("tabs") or [])
                               if t.get("id") not in tabs_before], reverse=True):
                call("POST", "/close-tab", {"index": idx})
        except Exception:
            pass
        shutil.rmtree(work, ignore_errors=True)
    failed = [label for label, value in checks if not value]
    print(f"\nCSV/TSV 方言保留 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  -", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
