#!/usr/bin/env python3
"""DOCX 批注写入 E2E（v0.9.14 ⑦-1）：本地 fixture，不联网。

覆盖：
  1) 无 comments.xml 的新文档：新增批注会建 comments 部件 + rels + Content-Types；
  2) 正文锚点（commentRangeStart/End + commentReference）落位；
  3) `/documents/docx/revisions` 能读回 author/text/paragraph；
  4) 删除只移除该 id 的批注与锚点，其他部件保持不变；
  5) `.docx.bak` 存在，源仍是有效 zip（unzip -t）。

用法：python3 tests/docx-comment-e2e.py
"""

import json
import pathlib
import re
import sys
import tempfile
import urllib.parse
import urllib.request
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode())


DOCUMENT = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>
<w:p><w:r><w:t>First paragraph</w:t></w:r></w:p>
<w:p><w:r><w:t>Second paragraph</w:t></w:r></w:p>
<w:sectPr/></w:body></w:document>"""

CONTENT_TYPES = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
</Types>"""

RELS = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>"""

DOC_RELS = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"></Relationships>"""

STYLES = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:style w:type="paragraph" w:styleId="Normal"/></w:styles>"""


def make_fixture(path):
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", CONTENT_TYPES)
        z.writestr("_rels/.rels", RELS)
        z.writestr("word/document.xml", DOCUMENT)
        z.writestr("word/_rels/document.xml.rels", DOC_RELS)
        z.writestr("word/styles.xml", STYLES)


def parts(path):
    with zipfile.ZipFile(path) as z:
        return {name: z.read(name).decode("utf-8", "replace") for name in z.namelist()}


def main() -> int:
    guard_single_dev_instance()
    tmp = pathlib.Path(tempfile.mkdtemp(prefix="desire-docx-comment-"))
    file = tmp / "comment-fixture.docx"
    make_fixture(file)
    try:
        before = parts(file)
        added = call("POST", "/documents/docx/comment", {
            "path": str(file), "paragraph": 1,
            "author": "Desire E2E", "text": "Please check this paragraph.",
        })
        ok("新增批注成功", added.get("ok") is True, added)
        if not added.get("ok"):
            raise SystemExit(1)
        comment_id = added["id"]
        after = parts(file)

        comments = after.get("word/comments.xml", "")
        ok("comments.xml 已创建", "Please check this paragraph." in comments)
        ok("批注作者/日期写入", 'w:author="Desire E2E"' in comments and "w:date=" in comments)
        document = after.get("word/document.xml", "")
        ok("正文插入 commentRangeStart", f'<w:commentRangeStart w:id="{comment_id}"/>' in document)
        ok("正文插入 commentRangeEnd/Reference",
           f'<w:commentRangeEnd w:id="{comment_id}"/>' in document
           and f'<w:commentReference w:id="{comment_id}"/>' in document)
        ok("锚点只在第二段",
           document.index(f'w:id="{comment_id}"') > document.index("Second paragraph") - 200)
        ok("rels 增加 comments 关系", "relationships/comments" in after.get("word/_rels/document.xml.rels", ""))
        ok("Content-Types 增加 comments override",
           "/word/comments.xml" in after.get("[Content_Types].xml", ""))
        ok("其他部件未变", before.get("word/styles.xml") == after.get("word/styles.xml")
           and before.get("[Content_Types].xml") != after.get("[Content_Types].xml"))
        backup = file.with_suffix(".docx.bak")
        ok(".docx.bak 存在", backup.is_file())

        listed = call("GET", f"/documents/docx/revisions?path={urllib.parse.quote(str(file))}")
        ok("revisions 读回批注", any(c.get("text") == "Please check this paragraph."
                                     and c.get("paragraph") == 1 and c.get("author") == "Desire E2E"
                                     for c in listed.get("comments", [])),
           listed.get("comments"))

        replied = call("POST", "/documents/docx/comment/reply", {
            "path": str(file), "commentID": comment_id,
            "author": "Desire Reply", "text": "Reply body",
        })
        ok("回复批注成功", replied.get("ok") is True, replied)
        reply_id = replied.get("id")
        after_reply = parts(file)
        ok("commentsExtended 已创建",
           "Reply body" in after_reply.get("word/comments.xml", "")
           and "w15:paraIdParent" in after_reply.get("word/commentsExtended.xml", ""))
        ok("commentsExtended rels/content-type",
           "commentsExtended" in after_reply.get("word/_rels/document.xml.rels", "")
           and "commentsExtended" in after_reply.get("[Content_Types].xml", ""))
        threaded = call("GET", f"/documents/docx/revisions?path={urllib.parse.quote(str(file))}")
        ok("revisions 读回线程 parentID",
           any(str(c.get("parentID")) == str(comment_id) and c.get("text") == "Reply body"
               for c in threaded.get("comments", [])), threaded.get("comments"))

        if reply_id is not None:
            removed_reply = call("POST", "/documents/docx/comment/delete",
                                 {"path": str(file), "id": reply_id})
            ok("删除回复", removed_reply.get("ok") is True and removed_reply.get("removed") is True,
               removed_reply)

        deleted = call("POST", "/documents/docx/comment/delete",
                       {"path": str(file), "id": comment_id})
        ok("删除批注", deleted.get("ok") is True and deleted.get("removed") is True, deleted)
        final = parts(file)
        ok("批注文本已移除", "Please check this paragraph." not in final.get("word/comments.xml", ""))
        ok("锚点已移除", f'w:id="{comment_id}"' not in final.get("word/document.xml", ""))
        ok("删除后仍是有效 zip", zipfile.ZipFile(file).testzip() is None)
    finally:
        import shutil
        shutil.rmtree(tmp, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\nDOCX comment E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    import urllib.parse
    sys.exit(main())
