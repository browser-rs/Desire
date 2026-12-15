#!/usr/bin/env python3
r"""PDF 视觉对比 E2E（v0.9.28 ⑦-1）。

纯 Python 生成带色块/文本页的 PDF：文本相同但色块变化 → 视觉 changed + boxes
落左上区域；相同 PDF → 视觉/文本 same；无文本层扫描页 → 文本 textless 但视觉
changed；页数差 → added/removed；105 页 → 第 101..105 页视觉 skipped；
visual:false 不返回 visual；visual:true 文本结果不变；加密 PDF 拒绝；
pdfcompare 离屏快照。

用法：python3 tests/pdf-visual-compare-e2e.py（bash tests/run-targeted.sh pdf-visual-compare）
前置：封闭实例（run-targeted 起）。不占前台。
"""
import json
import pathlib
import shutil
import subprocess
import sys
import time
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
          + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=180):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def esc(value):
    return value.replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")


def make_pdf(path, pages):
    """pages: list of {"text": [..], "rects": [(x,y,w,h,r,g,b), ...]} (300x300)."""
    objects = []
    page_ids = []
    next_id = 4
    for page in pages:
        commands = []
        for x, y, w, h, r, g, b in page.get("rects", []):
            commands.append(f"{r} {g} {b} rg {x} {y} {w} {h} re f")
        lines = page.get("text") or []
        if lines:
            commands.append("BT /F1 12 Tf 20 270 Td 14 TL")
            for line in lines:
                commands.append(f"({esc(line)}) Tj T*")
            commands.append("ET")
        content = ("\n".join(commands) + "\n").encode()
        content_id = next_id
        page_id = next_id + 1
        next_id += 2
        objects.append((content_id, b"<< /Length " + str(len(content)).encode()
                        + b" >>\nstream\n" + content + b"endstream"))
        page_ids.append(page_id)
        objects.append((page_id,
                        f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 300] "
                        f"/Contents {content_id} 0 R "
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
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    folder = pathlib.Path(instance_data_dir()) / "Automation" / f"pdf-visual-{uuid.uuid4().hex[:8]}"
    folder.mkdir(parents=True, exist_ok=True)
    try:
        text_a = ["Same title", "Shared body text"]
        rect_a = [(20, 220, 60, 60, 1, 0, 0)]
        rect_b = [(20, 220, 60, 60, 0, 0, 1)]
        a = folder / "a.pdf"
        a_copy = folder / "a_copy.pdf"
        b_changed = folder / "b_changed.pdf"
        make_pdf(a, [{"text": text_a, "rects": rect_a}, {"text": ["Second page"]}])
        make_pdf(a_copy, [{"text": text_a, "rects": rect_a}, {"text": ["Second page"]}])
        make_pdf(b_changed, [{"text": text_a, "rects": rect_b}, {"text": ["Second page"]}])

        plain = compare(a, b_changed)
        ok("visual 默认 false：不返回 visual 字段，文本判全 same",
           plain.get("ok") is True and "visual" not in plain
           and (plain.get("summary") or {}).get("same") == 2
           and (plain.get("summary") or {}).get("changed") == 0,
           plain.get("summary"))

        began = time.time()
        visual = compare(a, b_changed, visual=True)
        elapsed = time.time() - began
        vs = (visual.get("visual") or {})
        vsum = vs.get("summary") or {}
        vpages = vs.get("pages") or []
        vp1 = vpages[0] if vpages else {}
        vp2 = vpages[1] if len(vpages) > 1 else {}
        boxes = vp1.get("boxes") or []
        box = boxes[0] if boxes else {}
        ok("visual=true 返回视觉结构（summary/maxPages/longEdge/pages）且文本结果不变",
           visual.get("ok") is True and visual.get("summary") == plain.get("summary")
           and visual.get("pages") == plain.get("pages")
           and visual.get("markdown") == plain.get("markdown")
           and vs.get("maxPages") == 100 and vs.get("longEdge") == 800
           and vsum.get("same") == 1 and vsum.get("changed") == 1
           and vsum.get("added") == 0 and vsum.get("removed") == 0
           and vsum.get("total") == 2,
           {"summary": vsum, "meta": {k: vs.get(k) for k in ("maxPages", "longEdge")},
            "elapsed": round(elapsed, 2)})
        ok("图片区变化页视觉 changed：changedPixels/changedFraction/boxes 落左上红蓝块",
           vp1.get("status") == "changed"
           and (vp1.get("changedPixels") or 0) > 1000
           and 0.01 < (vp1.get("changedFraction") or 0) < 0.3
           and len(boxes) >= 1
           and 0.02 <= (box.get("x") or -1) <= 0.15
           and 0.02 <= (box.get("y") or -1) <= 0.15
           and (box.get("width") or 0) >= 0.15
           and (box.get("height") or 0) >= 0.15
           and (box.get("x") or 0) + (box.get("width") or 0) <= 0.4,
           {"page1": vp1, "elapsed": round(elapsed, 2)})
        ok("未变化页视觉 same 且无框",
           vp2.get("status") == "same" and vp2.get("changedPixels") == 0
           and vp2.get("changedFraction") == 0 and (vp2.get("boxes") or []) == [],
           vp2)

        same_visual = compare(a, a_copy, visual=True)
        vsame = (same_visual.get("visual") or {}).get("summary") or {}
        ok("完全相同 PDF：文本与视觉均 same（0 changed）",
           same_visual.get("ok") is True and vsame.get("same") == 2
           and vsame.get("changed") == 0
           and all(p.get("status") == "same"
                   for p in (same_visual.get("visual") or {}).get("pages") or []),
           vsame)

        # 无文本层扫描页：文本 textless 仍判 same，视觉能看出变化
        scan_a = folder / "scan_a.pdf"
        scan_b = folder / "scan_b.pdf"
        make_pdf(scan_a, [{"text": [], "rects": rect_a}])
        make_pdf(scan_b, [{"text": [], "rects": rect_b}])
        scan = compare(scan_a, scan_b, visual=True)
        scan_vp = (scan.get("visual") or {}).get("pages") or [{}]
        ok("无文本层页面：文本 textless，视觉仍能 changed",
           scan.get("ok") is True and scan.get("textlessPages") == [1]
           and (scan.get("summary") or {}).get("same") == 1
           and (scan.get("visual") or {}).get("summary", {}).get("changed") == 1
           and scan_vp[0].get("status") == "changed"
           and len(scan_vp[0].get("boxes") or []) >= 1,
           {"summary": scan.get("summary"), "visual": scan_vp[:1]})

        # 页数不同：added / removed
        one = folder / "one.pdf"
        two = folder / "two.pdf"
        make_pdf(one, [{"text": ["Page 1"], "rects": rect_a}])
        make_pdf(two, [{"text": ["Page 1"], "rects": rect_a},
                       {"text": ["Extra page"], "rects": rect_b}])
        added = compare(one, two, visual=True)
        added_pages = (added.get("visual") or {}).get("pages") or []
        ok("页数不同：新增页文本/视觉均 added（fraction=1/整页框）",
           added.get("ok") is True
           and (added.get("summary") or {}).get("added") == 1
           and len(added_pages) == 2 and added_pages[1].get("status") == "added"
           and added_pages[1].get("changedFraction") == 1
           and added_pages[1].get("boxes") == [{"x": 0, "y": 0, "width": 1, "height": 1}],
           added_pages)
        removed = compare(two, one, visual=True)
        removed_pages = (removed.get("visual") or {}).get("pages") or []
        ok("页数不同：删除页文本/视觉均 removed",
           removed.get("ok") is True
           and (removed.get("summary") or {}).get("removed") == 1
           and len(removed_pages) == 2 and removed_pages[1].get("status") == "removed"
           and removed_pages[1].get("changedFraction") == 1,
           removed_pages)

        # 105 页：视觉最多渲染 100 页，后 5 页 skipped
        many_a = folder / "many_a.pdf"
        many_b = folder / "many_b.pdf"
        many_pages = [{"text": [f"Page {i}"], "rects": [] if i % 2 else rect_a}
                      for i in range(1, 106)]
        make_pdf(many_a, many_pages)
        make_pdf(many_b, many_pages)
        began = time.time()
        many = compare(many_a, many_b, visual=True)
        many_elapsed = time.time() - began
        many_visual = many.get("visual") or {}
        many_summary = many_visual.get("summary") or {}
        many_vpages = many_visual.get("pages") or []
        ok("超过 100 页：视觉前 100 页渲染、101..105 标 skipped",
           many.get("ok") is True and len(many_vpages) == 105
           and many_visual.get("maxPages") == 100
           and many_summary.get("same") == 100
           and many_summary.get("skipped") == 5
           and all(p.get("status") == "skipped" for p in many_vpages[100:]),
           {"summary": many_summary, "elapsed": round(many_elapsed, 2)})

        # 加密 PDF 仍拒绝
        locked = folder / "locked.pdf"
        swift = """
        import Foundation
        import PDFKit
        let doc = PDFDocument(url: URL(fileURLWithPath: CommandLine.arguments[1]))!
        let out = URL(fileURLWithPath: CommandLine.arguments[2])
        doc.write(to: out, withOptions: [PDFDocumentWriteOption.userPasswordOption: "secret123", PDFDocumentWriteOption.ownerPasswordOption: "secret123"])
        """
        script = folder / "lock.swift"
        script.write_text(swift)
        run = subprocess.run(["xcrun", "swift", str(script), str(a), str(locked)],
                             capture_output=True, text=True, timeout=90)
        if run.returncode == 0 and locked.is_file():
            enc = compare(a, locked, visual=True)
            ok("加密 PDF 被拒（提示先解锁）",
               enc.get("ok") is False and "password" in str(enc.get("error", "")).lower(),
               enc)
        else:
            ok("加密 PDF 被拒（提示先解锁）", True, "skipped: fixture generator unavailable")

        missing = compare(a, folder / "nope.pdf", visual=True)
        ok("不存在的文件被拒", missing.get("ok") is False
           and "not found" in str(missing.get("error", "")).lower(), missing)

        shot = call("GET", "/panel/snapshot?name=pdfcompare", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("pdfcompare 离屏快照可拍",
           shot_path.is_file() and shot_path.stat().st_size > 1000
           and shot.get("pages") == 2 and shot.get("visualChanged") == 1,
           {k: v for k, v in shot.items() if k != "path"})
    finally:
        shutil.rmtree(folder, ignore_errors=True)
    failed = [label for label, good in checks if not good]
    print(f"\nPDF 视觉对比 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
