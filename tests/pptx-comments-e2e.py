#!/usr/bin/env python3
r"""PPTX 批注读写 E2E（v0.9.27 ⑦-1）。

PresentationWriter 生成 3 页 deck → add 批注（新作者 / 已有作者 / 第二页新作者）→
检查 commentN.xml / commentAuthors.xml / slide rels / Content_Types、其它部件
字节不变、.pptx.bak、unzip -t、readPresentation 回读作者/文本/日期、markdown 含
Comments；追加第二条、删除首条；inPlace=false 写新文件源不变；非法参数/越界拒绝；
现代 threaded 批注只读标记 + 写入被拒且原字节不变；pptxcomments 快照。

用法：python3 tests/pptx-comments-e2e.py（bash tests/run-targeted.sh pptx-comments）
前置：封闭实例（run-targeted 起）。不占前台。
"""
import hashlib
import json
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.error
import urllib.request
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {detail}"))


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


def entries(path):
    with zipfile.ZipFile(path) as archive:
        return {name: archive.read(name) for name in archive.namelist()
                if not name.endswith("/")}


def unzip_text(path, member):
    with zipfile.ZipFile(path) as archive:
        return archive.read(member).decode("utf-8", "replace")


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def read_deck(path):
    return call("POST", "/documents/presentation", {"path": str(path)})


def add_comment(path, slide, text, author, in_place=True, output=None):
    body = {"path": str(path), "slide": slide, "op": "add", "text": text,
            "author": author, "inPlace": in_place}
    if output is not None:
        body["output"] = str(output)
    return call("POST", "/documents/pptx/comments", body)


def delete_comment(path, slide, idx, in_place=True, output=None):
    body = {"path": str(path), "slide": slide, "op": "delete", "idx": idx,
            "inPlace": in_place}
    if output is not None:
        body["output"] = str(output)
    return call("POST", "/documents/pptx/comments", body)


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    if (state.get("startup") or {}).get("prefs") != "isolated":
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-pptx-comments-"))
    deck = folder / "deck.pptx"
    copy_deck = folder / "commented-copy.pptx"
    modern_deck = folder / "modern.pptx"
    try:
        exported = call("POST", "/documents/presentation/export", {
            "outline": "# Comments Deck\n## First\n- one\n## Second\n- two\n## Third\n- three",
            "path": str(deck)})
        ok("生成 3 页 deck", exported.get("ok") is True and deck.is_file(), exported)
        if not deck.is_file():
            return 1
        original = entries(deck)
        original_hash = sha(deck)

        added = add_comment(deck, 1, "First <note> & review", "Alice")
        comments1 = added.get("comments") or []
        backup = pathlib.Path(added.get("backup") or "")
        text1 = unzip_text(deck, "ppt/comments/comment1.xml") if "ppt/comments/comment1.xml" in entries(deck) else ""
        authors1 = unzip_text(deck, "ppt/commentAuthors.xml") if "ppt/commentAuthors.xml" in entries(deck) else ""
        rels1 = unzip_text(deck, "ppt/slides/_rels/slide1.xml.rels") if "ppt/slides/_rels/slide1.xml.rels" in entries(deck) else ""
        types = unzip_text(deck, "[Content_Types].xml")
        ok("新增第一条批注：返回作者/文本，写 comment1.xml + authors + rels + Content_Types",
           added.get("ok") is True and len(comments1) == 1
           and comments1[0].get("author") == "Alice"
           and comments1[0].get("text") == "First <note> & review"
           and bool(comments1[0].get("date"))
           and 'idx="1"' in text1 and 'authorId="0"' in text1
           and "First &lt;note&gt; &amp; review" in text1
           and 'name="Alice"' in authors1 and 'id="0"' in authors1
           and "../comments/comment1.xml" in rels1
           and 'PartName="/ppt/commentAuthors.xml"' in types
           and 'PartName="/ppt/comments/comment1.xml"' in types,
           (added, text1[:200], authors1[:200], rels1[-200:]))
        ok("原地保存留 .pptx.bak（等于修改前 deck）且 unzip -t 通过",
           backup.is_file() and backup.name == "deck.pptx.bak"
           and sha(backup) == original_hash
           and subprocess.run(["/usr/bin/unzip", "-t", "-q", str(deck)],
                              capture_output=True).returncode == 0,
           (str(backup), backup.is_file()))
        after1 = entries(deck)
        allowed_changes = {"ppt/slides/_rels/slide1.xml.rels", "[Content_Types].xml"}
        new_entries = set(after1) - set(original)
        others_same = all(after1[n] == original[n] for n in original
                          if n not in allowed_changes)
        ok("其它部件字节不变、只新增批注相关部件",
           others_same
           and new_entries == {"ppt/comments/comment1.xml", "ppt/commentAuthors.xml"}
           and {n for n in original if n in after1 and after1[n] != original[n]}
               <= allowed_changes,
           (new_entries, [n for n in original if n in after1 and after1[n] != original[n]]))

        read1 = read_deck(deck)
        comments_read = read1.get("comments") or []
        ok("readPresentation 回读批注与 markdown Comments",
           read1.get("ok") is True and read1.get("commentCount") == 1
           and len(comments_read) == 1
           and comments_read[0].get("slide") == 1
           and comments_read[0].get("author") == "Alice"
           and comments_read[0].get("text") == "First <note> & review"
           and "Comments: Alice: First <note> & review" in (read1.get("markdown") or ""),
           (comments_read, (read1.get("markdown") or "")[-200:]))

        before_second = sha(deck)
        added2 = add_comment(deck, 1, "Second comment", "Alice")
        comments2 = added2.get("comments") or []
        text1b = unzip_text(deck, "ppt/comments/comment1.xml")
        authors1b = unzip_text(deck, "ppt/commentAuthors.xml")
        bak2 = pathlib.Path(added2.get("backup") or "")
        ok("同一作者追加第二条：复用作者、idx 递增、不重复作者表",
           added2.get("ok") is True and len(comments2) == 2
           and comments2[0].get("text") == "First <note> & review"
           and comments2[1].get("text") == "Second comment"
           and comments2[1].get("id") == 2
           and text1b.count("<p:cm ") == 2 and 'idx="2"' in text1b
           and authors1b.count("<p:cmAuthor ") == 1
           and bak2.is_file() and sha(bak2) == before_second,
           (added2, authors1b[:200]))

        added3 = add_comment(deck, 2, "Slide two note", "Bob")
        after3 = entries(deck)
        authors3 = unzip_text(deck, "ppt/commentAuthors.xml")
        ok("第二页新作者：新开 comment2.xml，authors 增补 Bob(id=1)",
           added3.get("ok") is True
           and len(added3.get("comments") or []) == 1
           and (added3.get("comments") or [{}])[0].get("author") == "Bob"
           and "ppt/comments/comment2.xml" in after3
           and "../comments/comment2.xml" in unzip_text(deck, "ppt/slides/_rels/slide2.xml.rels")
           and authors3.count("<p:cmAuthor ") == 2
           and 'name="Bob"' in authors3 and 'id="1"' in authors3
           and 'PartName="/ppt/comments/comment2.xml"' in unzip_text(deck, "[Content_Types].xml"),
           (added3, authors3[:260]))
        read3 = read_deck(deck)
        by_slide = {}
        for c in read3.get("comments") or []:
            by_slide.setdefault(c.get("slide"), []).append(c)
        ok("readPresentation 跨页汇总 3 条批注（slide1 2 条、slide2 1 条）",
           read3.get("commentCount") == 3
           and len(by_slide.get(1) or []) == 2 and len(by_slide.get(2) or []) == 1
           and (by_slide.get(2) or [{}])[0].get("author") == "Bob"
           and "Comments: Bob: Slide two note" in (read3.get("markdown") or ""),
           (by_slide, read3.get("commentCount")))

        before_delete = sha(deck)
        deleted = delete_comment(deck, 1, 1)
        remaining = deleted.get("comments") or []
        read_del = read_deck(deck)
        slide1_after = [c for c in read_del.get("comments") or [] if c.get("slide") == 1]
        ok("删除 slide1 首条批注：仅剩 idx=2，备份为删除前 deck",
           deleted.get("ok") is True and len(remaining) == 1
           and remaining[0].get("id") == 2
           and len(slide1_after) == 1 and slide1_after[0].get("id") == 2
           and 'idx="1"' not in unzip_text(deck, "ppt/comments/comment1.xml")
           and pathlib.Path(deleted.get("backup") or "").is_file()
           and sha(deleted.get("backup")) == before_delete,
           (deleted, slide1_after))

        before_bad_ops = sha(deck)
        bad_delete = delete_comment(deck, 1, 99)
        bad_text = add_comment(deck, 1, "   ", "Alice")
        bad_long = add_comment(deck, 1, "x" * 2001, "Alice")
        bad_author = add_comment(deck, 1, "ok", "a" * 81)
        bad_slide = add_comment(deck, 99, "ok", "Alice")
        bad_op = call("POST", "/documents/pptx/comments",
                      {"path": str(deck), "slide": 1, "op": "bogus"})
        ok("删除不存在 idx / 空文本 / 超长文本/作者 / 越界页 / 非法 op 被拒",
           all(r.get("ok") is False and bool(r.get("error"))
               for r in (bad_delete, bad_text, bad_long, bad_author, bad_slide, bad_op)),
           [r.get("error") for r in (bad_delete, bad_text, bad_long, bad_author, bad_slide, bad_op)])
        ok("被拒操作不改文件", sha(deck) == before_bad_ops, (sha(deck), before_bad_ops))

        source_before_copy = sha(deck)
        copied = add_comment(deck, 3, "Third slide comment", "Carol",
                             in_place=False, output=copy_deck)
        read_copy = read_deck(copy_deck) if copy_deck.is_file() else {}
        copy_comments = read_copy.get("comments") or []
        ok("inPlace=false 写新文件：源 deck 不变、新文件含第三页批注",
           copied.get("ok") is True and copy_deck.is_file()
           and sha(deck) == source_before_copy
           and "backup" not in copied
           and any(c.get("slide") == 3 and c.get("author") == "Carol"
                   and c.get("text") == "Third slide comment" for c in copy_comments),
           (copied, copy_comments))

        # 现代 threaded 批注 fixture：保留原字节，add/delete 被拒，读取标记 unsupported。
        modern_entries = entries(deck)
        rels = modern_entries.get("ppt/slides/_rels/slide1.xml.rels", b"").decode("utf-8")
        rel = ('<Relationship Id="rId99" '
               'Type="http://schemas.microsoft.com/office/2018/10/relationships/comments" '
               'Target="../comments/modernComment1.xml"/>')
        if "</Relationships>" in rels:
            rels = rels.replace("</Relationships>", rel + "</Relationships>", 1)
        modern_entries["ppt/slides/_rels/slide1.xml.rels"] = rels.encode()
        modern_entries["ppt/comments/modernComment1.xml"] = (
            b'<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            b'<p188:cmLst xmlns:p188="http://schemas.microsoft.com/office/powerpoint/2018/8/main">'
            b'<p188:cm id="1"><p188:txBody><a:p xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">'
            b'<a:r><a:t>Threaded note</a:t></a:r></a:p></p188:txBody></p188:cm></p188:cmLst>')
        with zipfile.ZipFile(modern_deck, "w", zipfile.ZIP_DEFLATED) as archive:
            for name, blob in modern_entries.items():
                archive.writestr(name, blob)
        modern_hash = sha(modern_deck)
        modern_read = read_deck(modern_deck)
        modern_add = add_comment(modern_deck, 1, "Should fail", "Alice")
        modern_del = delete_comment(modern_deck, 1, 2)
        ok("现代 threaded 批注：read 标记 commentsUnsupported，add/delete 被拒且原字节不变",
           modern_read.get("ok") is True
           and 1 in (modern_read.get("commentsUnsupported") or [])
           and modern_add.get("ok") is False
           and "modern" in str(modern_add.get("error", "")).lower()
           and modern_del.get("ok") is False
           and sha(modern_deck) == modern_hash
           and entries(modern_deck).get("ppt/comments/modernComment1.xml")
               == modern_entries["ppt/comments/modernComment1.xml"],
           (modern_read.get("commentsUnsupported"), modern_add, modern_del))

        shot = call("GET", "/panel/snapshot?name=pptxcomments", timeout=60)
        shot_path = pathlib.Path(shot.get("path") or "")
        ok("pptxcomments 离屏快照拍得出来",
           shot_path.is_file() and shot_path.stat().st_size > 1000,
           json.dumps({k: v for k, v in shot.items() if k != "path"}, ensure_ascii=False))
    finally:
        shutil.rmtree(folder, ignore_errors=True)
    failed = [label for label, good in checks if not good]
    print(f"\nPPTX 批注读写 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
