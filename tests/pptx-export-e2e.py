#!/usr/bin/env python3
"""PPTX 写出 E2E（v0.9.3 件 7-2）：outline → .pptx → 自家 reader 回读。

覆盖三层：桥端点 `/documents/presentation/export`、Agent 工具
`exportPresentation`（DEBUG 桥 tool-chain，不经模型）、白板 mixed board →
`/whiteboard/export {format:pptx}`（note/table 文本页 + 图表逐块图片页）。
包结构用 unzip 核对，内容用 `/documents/presentation` 同源回读。

前置：封闭实例在跑（run-targeted 默认起；本脚本不抢前台）。
用法：python3 tests/pptx-export-e2e.py
      （或 bash tests/run-targeted.sh pptx-export）
"""

import json
import pathlib
import shutil
import subprocess
import sys
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []

OUTLINE = """# 季度汇报
## 概览
- 收入 +12%
  - 新客 300
> 先讲增长
## 趋势
- 曲线向上
## 风险
- 供应链
## 下一步
- 扩招
## 结束
- 谢谢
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


def zip_entries(path):
    out = subprocess.run(["/usr/bin/unzip", "-Z1", str(path)],
                         capture_output=True, text=True, check=False)
    return out.stdout.splitlines()


def zip_text(path, member):
    out = subprocess.run(["/usr/bin/unzip", "-p", str(path), member],
                         capture_output=True, check=False)
    return out.stdout.decode("utf-8", "replace")


def read_back(path):
    return call("POST", "/documents/presentation", {"path": str(path), "notes": True})


def main() -> int:
    guard_single_dev_instance()
    data_dir = instance_data_dir()
    if not data_dir:
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    state = call("GET", "/state")
    workspace = pathlib.Path(state.get("agentWorkspace") or "")
    if not workspace.is_dir():
        print(f"✗ agent workspace 不可用：{workspace}")
        return 2

    run = uuid.uuid4().hex[:8]
    out_dir = pathlib.Path(data_dir) / "Automation" / f"pptx-e2e-{run}"
    out_dir.mkdir(parents=True, exist_ok=True)
    bridge_deck = out_dir / "bridge.pptx"
    tool_deck = out_dir / "tool.pptx"
    conversation = str(uuid.uuid4())
    try:
        # 1) 桥端点：5 页 + 备注 + 中文。
        resp = call("POST", "/documents/presentation/export", {
            "outline": OUTLINE, "path": str(bridge_deck),
        })
        ok("桥导出成功", resp.get("ok") is True, resp)
        ok("导出 5 页", resp.get("slides") == 5, resp)
        ok("文件已落地", bridge_deck.is_file() and bridge_deck.stat().st_size > 1000, resp)

        entries = zip_entries(bridge_deck)
        ok("包内有 presentation.xml", "ppt/presentation.xml" in entries)
        ok("包内有 5 页 slideN.xml",
           all(f"ppt/slides/slide{n}.xml" in entries for n in range(1, 6)))
        ok("包内有备注页与母版",
           "ppt/notesSlides/notesSlide1.xml" in entries
           and "ppt/slideMasters/slideMaster1.xml" in entries)
        ok("第一页备注写入 XML", "先讲增长" in zip_text(bridge_deck, "ppt/notesSlides/notesSlide1.xml"))

        back = read_back(bridge_deck)
        ok("回读成功", back.get("ok") is True, back)
        ok("回读 5 页", back.get("slides") == 5, back)
        markdown = back.get("markdown") or ""
        positions = [markdown.find(title) for title in ["概览", "趋势", "风险", "下一步", "结束"]]
        ok("页序一致", all(p >= 0 for p in positions) and positions == sorted(positions), positions)
        ok("要点层级回读", "新客 300" in markdown, markdown[:300])
        ok("备注回读", "先讲增长" in markdown, markdown[:300])

        # 2) 同名不覆盖 / 扩展名守卫。
        again = call("POST", "/documents/presentation/export", {
            "outline": OUTLINE, "path": str(bridge_deck),
        })
        ok("同名不覆盖", again.get("ok") is not True and "exists" in (again.get("error") or ""), again)
        wrong = call("POST", "/documents/presentation/export", {
            "outline": OUTLINE, "path": str(out_dir / "deck.zip"),
        })
        ok("扩展名守卫", wrong.get("ok") is not True and ".pptx" in (wrong.get("error") or ""), wrong)

        # 3) Agent 工具（tool-chain，不经模型）：路径相对 agent workspace。
        rel = f"pptx-e2e-{run}.pptx"
        chain = call("POST", "/diag/tool-chain", {"steps": [{
            "tool": "exportPresentation",
            "args": {"outline": OUTLINE, "path": rel},
        }]})
        text = chain.get("text") or ""
        ok("工具调用成功", chain.get("ok") is True and "Exported 5 slide(s)" in text, text[:300])
        workspace_deck = workspace / rel
        ok("工具产物落地", workspace_deck.is_file(), text[:300])
        if workspace_deck.is_file():
            ok("工具产物可回读", read_back(workspace_deck).get("slides") == 5)

        # 4) 白板 mixed board → pptx（note/table 文本页 + 三种图逐块图片页）。
        board = call("POST", "/whiteboard", {
            "action": "render", "conversationId": conversation, "title": "周报板",
            "blocks": [
                {"type": "note", "title": "便签", "content": "## 本周重点\n- 发版\n- 复盘"},
                {"type": "table", "title": "指标", "content": "| 指标 | 值 |\n| --- | --- |\n| 用户 | 100 |"},
                {"type": "mindmap", "title": "导图", "content": "主题\n  分支 A\n  分支 B"},
                {"type": "flow", "title": "流程",
                 "content": json.dumps({"direction": "LR", "nodes": [
                     {"id": "a", "label": "开始", "shape": "start"},
                     {"id": "b", "label": "发布"}],
                     "edges": [{"from": "a", "to": "b"}]})},
                {"type": "mermaid", "title": "柱状图", "content": "graph TD; A-->B"},
            ],
        })
        ok("白板渲染成功", board.get("ok") is True, board)
        exported = call("POST", "/whiteboard/export", {
            "format": "pptx", "dir": str(out_dir), "conversationId": conversation,
        }, timeout=300)
        ok("白板导出 pptx", exported.get("ok") is True and exported.get("slides") == 5, exported)
        board_path = pathlib.Path((exported.get("files") or [{}])[0].get("path") or "")
        ok("白板产物落地", board_path.is_file(), exported)
        if board_path.is_file():
            entries = zip_entries(board_path)
            ok("白板包内 5 页", all(f"ppt/slides/slide{n}.xml" in entries for n in range(1, 6)))
            media = [e for e in entries if e.startswith("ppt/media/")]
            ok("图表块逐页成图（≥3 张）", len(media) >= 3, media)
            back = read_back(board_path)
            md = back.get("markdown") or ""
            order = [md.find(t) for t in ["便签", "指标", "导图", "流程", "柱状图"]]
            ok("白板页序一致", all(p >= 0 for p in order) and order == sorted(order), order)
            ok("白板文本页回读", "发版" in md and "用户 · 100" in md, md[:400])

        # 清理本脚本创建的白板会话与产物。
        call("POST", "/whiteboard", {"action": "clear", "conversationId": conversation})
    finally:
        shutil.rmtree(out_dir, ignore_errors=True)
        workspace_deck = workspace / f"pptx-e2e-{run}.pptx"
        if workspace_deck.is_file():
            workspace_deck.unlink()

    passed = sum(1 for _, value in checks if value)
    print(f"\nPPTX 写出 E2E：{passed}/{len(checks)} 通过")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
