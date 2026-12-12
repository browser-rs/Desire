#!/usr/bin/env python3
"""Markdown 工作台 E2E（v0.9.3 件 7-3）：打开 → 保存（.bak）→ 重开 → 转 docx 回读。

桥 `/open-file` 走与拖入一致的查看器路由（.md 进工作台而不是只读阅读器）；
保存走 `/markdown/save`（与编辑器 Save 同一 `MarkdownDocumentIO`）；转 docx 走
`convertDocument` 工具（表格由 MarkdownHTMLCore 保留结构）。10k 行保存与桥
往返做时延探针。

前置：封闭实例在跑（run-targeted 起；不抢前台）。
用法：python3 tests/markdown-workspace-e2e.py
      （或 bash tests/run-targeted.sh markdown）
"""

import base64
import json
import pathlib
import shutil
import sys
import time
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []
PNG = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")

OLD = """# 发布说明

| 名称 | 值 |
| --- | --- |
| 稳定性 | 高 |
| 性能 | 快 |

![示意图](image.png)
"""

NEW = """# 发布说明（编辑后）

| 名称 | 值 |
| --- | --- |
| 稳定性 | 很高 |
| 性能 | 很快 |

新加一段说明。

![示意图](image.png)
"""


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=180):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def main() -> int:
    guard_single_dev_instance()
    workspace = pathlib.Path(call("GET", "/state").get("agentWorkspace") or "")
    if not workspace.is_dir():
        print(f"✗ agent workspace 不可用：{workspace}")
        return 2
    folder = workspace / f"md-e2e-{uuid.uuid4().hex[:6]}"
    folder.mkdir(parents=True, exist_ok=True)
    note = folder / "note.md"
    image = folder / "image.png"
    note.write_text(OLD, encoding="utf-8")
    image.write_bytes(PNG)
    rel_note = str(note.relative_to(workspace))
    rel_docx = str((folder / "note.docx").relative_to(workspace))
    try:
        opened = call("POST", "/open-file", {"path": str(note)})
        ok("打开 .md 进工作台路由", opened.get("ok") is True and opened.get("routed") is True, opened)

        saved = call("POST", "/markdown/save", {"path": str(note), "content": NEW})
        ok("保存成功", saved.get("ok") is True, saved)
        ok("保存带回 .bak 路径", str(saved.get("backup") or "").endswith(".md.bak"), saved)
        ok("文件内容已更新", note.read_text(encoding="utf-8") == NEW)
        backup = pathlib.Path(saved.get("backup") or "")
        ok(".bak 保留旧内容", backup.is_file() and backup.read_text(encoding="utf-8") == OLD)

        reopened = call("POST", "/open-file", {"path": str(note)})
        ok("重开 .md 正常", reopened.get("ok") is True and reopened.get("routed") is True, reopened)

        converted = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "convertDocument",
            "args": {"src": rel_note, "format": "docx", "path": rel_docx},
        }]})
        text = converted.get("text") or ""
        ok("md→docx 转换成功", converted.get("ok") is True and "1 succeeded" in text, text[:240])
        read = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "readDocument", "args": {"path": rel_docx},
        }]})
        doc = read.get("text") or ""
        ok("docx 回读标题", "发布说明" in doc, doc[:240])
        ok("docx 回读表格内容", "稳定性" in doc and "很高" in doc, doc[:300])

        # v0.9.20 H1：没有表格的 Markdown 也走真渲染器——`**粗体**`、链接与列表
        # 不能原样留在 Word 里（此前只有含表格的文档走渲染器，其余按行拼 <p>）。
        rich = folder / "richtext.md"
        rich.write_text("# 富文本\n\n这是**粗体**与[链接](https://example.com)，还有：\n\n"
                        "- 条目甲\n- 条目乙\n", encoding="utf-8")
        rel_rich = str(rich.relative_to(workspace))
        rel_rich_docx = str((folder / "richtext.docx").relative_to(workspace))
        converted2 = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "convertDocument",
            "args": {"src": rel_rich, "format": "docx", "path": rel_rich_docx},
        }]})
        ok("H1 无表格 Markdown 也能转换", converted2.get("ok") is True, str(converted2)[:200])
        read2 = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "readDocument", "args": {"path": rel_rich_docx},
        }]})
        doc2 = read2.get("text") or ""
        ok("H1 Word 里没有 Markdown 标记残留",
           "粗体" in doc2 and "条目甲" in doc2 and "**" not in doc2 and "](" not in doc2,
           doc2[:300])

        # 大纲/TOC（v0.9.7 件 ⑦-1）：围栏内 # 跳过、同名锚点去重、行内标记去掉。
        outline_source = ("# 标题\n\n## Duplicate\n```\n# fence\n```\n"
                          "## Duplicate\n### **粗体** [链接](https://x)\n")
        outline = call("POST", "/markdown/outline", {"markdown": outline_source})
        headings = outline.get("headings") or []
        ok("大纲解析成功", outline.get("ok") is True and outline.get("count") == 4, outline)
        ok("大纲层级与标题",
           [h.get("level") for h in headings] == [1, 2, 2, 3]
           and [h.get("title") for h in headings] == ["标题", "Duplicate", "Duplicate", "粗体 链接"],
           headings)
        ok("大纲锚点去重",
           [h.get("anchor") for h in headings] == ["标题", "duplicate", "duplicate-1", "粗体-链接"],
           headings)
        ok("大纲行号", [h.get("line") for h in headings] == [0, 2, 6, 7], headings)

        # 10k 行保存与桥往返时延（主线程探针：桥还能及时响应）。
        big = folder / "big.md"
        big.write_text("\n".join(f"line {n}" for n in range(10_000)) + "\n", encoding="utf-8")
        started = time.time()
        big_saved = call("POST", "/markdown/save", {"path": str(big), "content": big.read_text(encoding="utf-8") + "\nend\n"})
        save_seconds = time.time() - started
        ok("10k 行保存成功", big_saved.get("ok") is True, big_saved)
        ok("10k 行保存 <2s", save_seconds < 2.0, f"{save_seconds:.2f}s")
        started = time.time()
        call("GET", "/state", timeout=10)
        ok("保存后桥往返 <1s", time.time() - started < 1.0)
    finally:
        shutil.rmtree(folder, ignore_errors=True)

    passed = sum(1 for _, value in checks if value)
    print(f"\nMarkdown 工作台 E2E：{passed}/{len(checks)} 通过")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
