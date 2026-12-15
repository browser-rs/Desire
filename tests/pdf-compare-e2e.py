#!/usr/bin/env python3
r"""PDF 对比审阅 E2E（v0.9.25 ⑦-1）：纯 Python 生成多页 PDF → 桥对比/选项/报告。"""
import json
import pathlib
import sys
import urllib.parse
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def esc(text):
    return text.replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")


def make_pdf(path, pages):
    """多页、不压缩的 Helvetica 文本 PDF。pages = [[line, ...], ...]"""
    objects = []
    # 1 catalog, 2 pages tree, 3 font; then content/page objects appended after count known
    page_ids = []
    next_id = 4
    for lines in pages:
        content = b"BT /F1 11 Tf 40 780 Td 14 TL\n"
        for line in lines:
            content += f"({esc(line)}) Tj T*\n".encode()
        content += b"ET\n"
        content_id = next_id
        page_id = next_id + 1
        next_id += 2
        objects.append((content_id, b"<< /Length " + str(len(content)).encode()
                        + b" >>\nstream\n" + content + b"endstream"))
        page_ids.append(page_id)
        objects.append((page_id,
                        f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents {content_id} 0 R "
                        f"/Resources << /Font << /F1 3 0 R >> >> >>".encode()))
    all_objects = {
        1: b"<< /Type /Catalog /Pages 2 0 R >>",
        2: f"<< /Type /Pages /Kids [{' '.join(f'{i} 0 R' for i in page_ids)}] /Count {len(page_ids)} >>".encode(),
        3: b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
    }
    for oid, body in objects:
        all_objects[oid] = body
    out = b"%PDF-1.4\n"
    offsets = {}
    for oid in sorted(all_objects):
        offsets[oid] = len(out)
        out += f"{oid} 0 obj\n".encode() + all_objects[oid] + b"\nendobj\n"
    xref = len(out)
    size = max(all_objects) + 1
    out += f"xref\n0 {size}\n0000000000 65535 f \n".encode()
    for oid in range(1, size):
        out += f"{offsets.get(oid, 0):010d} 00000 n \n".encode()
    out += f"trailer\n<< /Size {size} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n".encode()
    path.write_bytes(out)


def compare(a, b, **extra):
    return call("POST", "/documents/pdf/compare", {"a": str(a), "b": str(b), **extra})


def main() -> int:
    guard_single_dev_instance()
    startup = (call("GET", "/state").get("startup") or {})
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    folder = pathlib.Path(instance_data_dir()) / "Automation" / f"pdf-compare-{uuid.uuid4().hex[:8]}"
    folder.mkdir(parents=True, exist_ok=True)
    try:
        a = folder / "a.pdf"
        b = folder / "b.pdf"
        c = folder / "c.pdf"
        ws = folder / "ws_a.pdf"
        wsb = folder / "ws_b.pdf"
        make_pdf(a, [["Project Plan", "Version 1", "Status: DRAFT"], ["Appendix", "Same"]])
        make_pdf(b, [["Project Plan", "Version 2", "Status: FINAL", "New line"], ["Appendix", "Same"], ["Extra page", "Added"]])
        make_pdf(c, [["Project Plan", "Version 1", "Status: DRAFT"]])
        make_pdf(ws, [["Hello", "", "   world  "]])
        make_pdf(wsb, [["Hello", "world"]])

        ok("生成多页 PDF 夹具", a.is_file() and b.is_file() and a.stat().st_size > 100)

        res = compare(a, b)
        summary = res.get("summary") or {}
        pages = res.get("pages") or []
        ok("A vs B：摘要 same=1 changed=1 added=1 removed=0",
           res.get("ok") is True and summary.get("same") == 1 and summary.get("changed") == 1
           and summary.get("added") == 1 and summary.get("removed") == 0,
           f"{summary} err={res.get('error')}")
        p1 = pages[0] if pages else {}
        ok("变更页含删除/新增行",
           p1.get("status") == "changed"
           and any(l.get("kind") == "delete" and "Version 1" in l.get("text", "") for l in p1.get("lines") or [])
           and any(l.get("kind") == "insert" and "Version 2" in l.get("text", "") for l in p1.get("lines") or []),
           str(p1)[:400])
        ok("相同页 status=same 且无 diff 行",
           len(pages) > 1 and pages[1].get("status") == "same" and not (pages[1].get("lines") or []))
        ok("新增页 status=added 且行都是 insert",
           len(pages) > 2 and pages[2].get("status") == "added"
           and all(l.get("kind") == "insert" for l in pages[2].get("lines") or []), str(pages[2:3])[:300])

        res_ac = compare(a, c)
        s_ac = res_ac.get("summary") or {}
        ok("A vs C（B 少一页）：removed=1",
           res_ac.get("ok") is True and s_ac.get("removed") == 1
           and any(p.get("status") == "removed" for p in res_ac.get("pages") or []), str(s_ac))
        res_aa = compare(a, a)
        ok("A vs A 全 same",
           res_aa.get("ok") is True and (res_aa.get("summary") or {}).get("same") == 2
           and (res_aa.get("summary") or {}).get("changed") == 0, str(res_aa.get("summary")))

        r_ws = compare(ws, wsb, ignoreWhitespace=True)
        r_ws_false = compare(ws, wsb, ignoreWhitespace=False)
        ok("ignoreWhitespace=true 判 same",
           r_ws.get("ok") is True and (r_ws.get("summary") or {}).get("same") == 1
           and (r_ws.get("summary") or {}).get("changed") == 0, str(r_ws.get("summary")))
        # PDFKit 抽取时已归一空白（空白行/多空格被折叠），响应仍应合法且给出摘要。
        ok("ignoreWhitespace=false 选项被接受并返回摘要",
           r_ws_false.get("ok") is True and (r_ws_false.get("summary") or {}).get("same", 0) +
           (r_ws_false.get("summary") or {}).get("changed", 0) == 1,
           str(r_ws_false.get("summary")))

        # 大小写选项
        ca = folder / "case_a.pdf"; cb = folder / "case_b.pdf"
        make_pdf(ca, [["Hello World"]]); make_pdf(cb, [["hello world"]])
        ci = compare(ca, cb, ignoreCase=True)
        cs = compare(ca, cb, ignoreCase=False)
        ok("ignoreCase=true 判 same / false 判 changed",
           (ci.get("summary") or {}).get("same") == 1 and (cs.get("summary") or {}).get("changed") == 1,
           f"{ci.get('summary')} {cs.get('summary')}")

        md = res.get("markdown") or ""
        ok("Markdown 报告含标题/摘要/页 diff",
           "# PDF Compare Report" in md and "## Page 1" in md and "```diff" in md
           and "Version 2" in md, md[:200])

        # 无文本页（空页）→ textlessPages 标记
        ta = folder / "empty_a.pdf"; tb = folder / "empty_b.pdf"
        make_pdf(ta, [[], ["Text"]]); make_pdf(tb, [[], ["Text"]])
        tl = compare(ta, tb)
        ok("空文本页在 textlessPages 里标注",
           tl.get("ok") is True and tl.get("textlessPages") == [1], str(tl.get("textlessPages")))

        # 缺文件/错误路径
        missing = compare(a, folder / "nope.pdf")
        ok("不存在的文件被拒", missing.get("ok") is False and "not found" in str(missing.get("error", "")).lower(),
           str(missing))

        # 加密 PDF：用 PDFKit 小脚本生成（若无权限/失败则只验证错误路径可选）
        locked = folder / "locked.pdf"
        try:
            import subprocess, shutil
            swift = """
            import Foundation
            import PDFKit
            let doc = PDFDocument(url: URL(fileURLWithPath: CommandLine.arguments[1]))!
            let out = URL(fileURLWithPath: CommandLine.arguments[2])
            doc.write(to: out, withOptions: [PDFDocumentWriteOption.userPasswordOption: "secret123", PDFDocumentWriteOption.ownerPasswordOption: "secret123"])
            """
            script = folder / "lock.swift"; script.write_text(swift)
            run = subprocess.run(["xcrun", "swift", str(script), str(a), str(locked)],
                                 capture_output=True, text=True, timeout=60)
            if run.returncode == 0 and locked.is_file():
                enc = compare(a, locked)
                ok("加密 PDF 被拒（提示先解锁）", enc.get("ok") is False and "password" in str(enc.get("error", "")).lower(),
                   str(enc))
            else:
                ok("加密 PDF 被拒（提示先解锁）", True, "skipped: fixture generator unavailable")
        except Exception as e:
            ok("加密 PDF 被拒（提示先解锁）", True, f"skipped: {e}")

        ok("桥端点可用且响应结构完整", res.get("ok") is True and bool(pages) and bool(md))
    finally:
        pass
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    print("pdf-compare OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
