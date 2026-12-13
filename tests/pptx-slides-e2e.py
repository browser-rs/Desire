#!/usr/bin/env python3
"""PPTX 幻灯片结构 E2E（v0.9.20 ⑦-1）：reorder/duplicate/hide/show/delete。

用法：python3 tests/pptx-slides-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import hashlib
import json
import pathlib
import sys
import time
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=180):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def deck_order(path):
    """POST /documents/presentation：按放映顺序的 markdown（含各页标题）。"""
    return call("POST", "/documents/presentation", {"path": path}).get("markdown") or ""


def structure(path, output, op, slides=None):
    return call("POST", "/documents/presentation/structure",
                {"path": path, "output": output, "op": op, "slides": slides or []})


def main() -> int:
    guard_single_dev_instance()
    data_dir = instance_data_dir()
    if not data_dir:
        print("✗ 需要封闭实例")
        return 2
    workspace = pathlib.Path(call("GET", "/state").get("agentWorkspace") or "")
    if not workspace.is_dir():
        print(f"✗ agentWorkspace 不可用：{workspace}")
        return 2
    folder = workspace / f"pptx-slides-{uuid.uuid4().hex[:8]}"
    folder.mkdir(parents=True, exist_ok=True)
    source = folder / "deck.pptx"
    markdown = ("# Structure Deck\n"
                "## Alpha\n- alpha body\n"
                "## Beta\n- beta body\n"
                "## Gamma\n- gamma body\n")
    try:
        exported = call("POST", "/documents/presentation/export",
                        {"outline": markdown, "path": str(source)})
        ok("导出三页夹具", exported.get("ok") is True and source.is_file(), str(exported)[:200])
        before_hash = hashlib.sha256(source.read_bytes()).hexdigest()

        same = structure(str(source), str(source), "reorder", [1, 3])
        ok("拒绝覆盖源文件", bool(same.get("error")), str(same)[:160])

        base_order = deck_order(str(source))
        base_slides = call("POST", "/documents/presentation",
                           {"path": str(source)}).get("slides")
        reordered = structure(str(source), str(folder / "reordered.pptx"), "reorder", [2, 3])
        ok("重排成功", reordered.get("ok") is True and reordered.get("slides") == 3,
           str(reordered)[:200])
        order = deck_order(str(folder / "reordered.pptx"))
        ok("重排后放映顺序变化", order != base_order
           and order.find("Gamma") < order.find("Beta"), f"before={base_order[:120]} after={order[:120]}")
        ok("源文件字节未变",
           hashlib.sha256(source.read_bytes()).hexdigest() == before_hash)

        duplicated = structure(str(source), str(folder / "duplicated.pptx"), "duplicate", [3])
        ok("复制后页数 +1", duplicated.get("ok") is True
           and duplicated.get("slides") == base_slides + 1, str(duplicated)[:240])
        dup_order = deck_order(str(folder / "duplicated.pptx"))
        ok("复制页与原页同内容",
           dup_order.count("gamma body") >= 2, dup_order[:240])

        hidden = structure(str(source), str(folder / "hidden.pptx"), "hide", [1])
        entries = hidden.get("entries") or []
        ok("隐藏写 show=0", hidden.get("ok") is True and entries and
           entries[0].get("hidden") is True, str(hidden)[:240])
        shown = structure(str(folder / "hidden.pptx"), str(folder / "shown.pptx"), "show", [1])
        shown_entries = (shown.get("entries") or [])
        ok("取消隐藏", shown.get("ok") is True and shown_entries
           and shown_entries[0].get("hidden") is False, str(shown)[:200])

        deleted = structure(str(source), str(folder / "deleted.pptx"), "delete",
                            [base_slides])
        ok("删除最后一页", deleted.get("ok") is True
           and deleted.get("slides") == base_slides - 1, str(deleted)[:240])
        gone_order = deck_order(str(folder / "deleted.pptx"))
        ok("删除后 gamma 不在放映顺序", "Gamma" not in gone_order, gone_order[:200])
        gone = structure(str(source), str(folder / "gone.pptx"), "delete", [9])
        ok("越界报错", bool(gone.get("error")) and "range" in str(gone.get("error")), str(gone)[:200])
    finally:
        import shutil
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\nPPTX 幻灯片结构 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
