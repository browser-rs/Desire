#!/usr/bin/env python3
"""PPTX 幻灯片结构 E2E（v0.9.20 ⑦-1；v0.9.21 ⑦-1a 补隐藏标记的文件级检查）：
reorder/duplicate/hide/show/delete。

用法：python3 tests/pptx-slides-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import hashlib
import json
import pathlib
import re
import sys
import urllib.request
import uuid
import zipfile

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


def hidden_flags(path):
    """读回（POST /documents/presentation）每页的隐藏状态，放映顺序。响应的 `hidden` 是隐藏页的页号（1 起）。"""
    result = call("POST", "/documents/presentation", {"path": str(path)})
    hidden = result.get("hidden") or []
    return [number in hidden for number in range(1, int(result.get("slides") or 0) + 1)]


def structure(path, output, op, slides=None):
    return call("POST", "/documents/presentation/structure",
                {"path": path, "output": output, "op": op, "slides": slides or []})


# ---- 直接看文件（不经过应用）：标记到底写在了哪里 ----

def zip_bytes(path, entry):
    with zipfile.ZipFile(path) as archive:
        return archive.read(entry)


def slide_parts(path):
    """放映顺序上的幻灯片部件路径（顺着 presentation.xml 的 r:id 查 rels）。"""
    presentation = zip_bytes(path, "ppt/presentation.xml").decode("utf-8")
    targets = {}
    for tag in re.findall(r"<Relationship\b[^>]*>",
                          zip_bytes(path, "ppt/_rels/presentation.xml.rels").decode("utf-8")):
        rid = re.search(r'\bId="([^"]+)"', tag)
        target = re.search(r'\bTarget="([^"]+)"', tag)
        if rid and target:
            targets[rid.group(1)] = (target.group(1) if target.group(1).startswith("/")
                                     else "ppt/" + target.group(1))
    return [targets.get(rid) or f"ppt/slides/slide{offset}.xml"
            for offset, rid in enumerate(re.findall(r'<p:sldId\b[^>]*\br:id="([^"]+)"', presentation))]


def root_tags(path):
    """每页部件根元素的起始标签 `<p:sld …>`（隐藏标记的规范位置）。"""
    return [re.search(r"<p:sld(?=[\s/>])[^>]*>", zip_bytes(path, part).decode("utf-8")).group(0)
            for part in slide_parts(path)]


def sldid_show(path):
    """`<p:sldIdLst>` 每个条目上有没有 show（v0.9.20 的旧写法，规范里这个元素只有 id 与 r:id）。"""
    presentation = zip_bytes(path, "ppt/presentation.xml").decode("utf-8")
    return [re.search(r"\sshow\s*=", tag) is not None
            for tag in re.findall(r"<p:sldId\b[^>]*/>", presentation)]


def rebuild(source, output, editor):
    """逐条目改包（顺序与压缩方式不变）写出新文件。"""
    with zipfile.ZipFile(source) as src, zipfile.ZipFile(output, "w") as dst:
        for item in src.infolist():
            dst.writestr(item, editor(item.filename, src.read(item.filename)))


def mark_slide_root(data):
    """PowerPoint / Keynote 的写法：`show="0"` 在幻灯片部件的根元素上。"""
    return re.sub(r"(<p:sld\b[^>]*?)>", r'\1 show="0">', data.decode("utf-8"), count=1).encode("utf-8")


def mark_sldid(data, index):
    """v0.9.20 的写法：`show="0"` 在第 index 个 `<p:sldId>` 上（0 起）。"""
    seen = [0]

    def add(match):
        seen[0] += 1
        if seen[0] != index + 1:
            return match.group(0)
        tag = match.group(0)
        return tag[:-2] + ' show="0"/>'
    return re.sub(r"<p:sldId\b[^>]*/>", add, data.decode("utf-8")).encode("utf-8")


def root_show(path):
    return [re.search(r"\sshow\s*=", tag) is not None for tag in root_tags(path)]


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
        ok("隐藏：第 1 页标记为隐藏", hidden.get("ok") is True and entries and
           entries[0].get("hidden") is True, str(hidden)[:240])
        hidden_path = folder / "hidden.pptx"
        source_parts = slide_parts(str(source))
        ok("隐藏：标记落在幻灯片部件的根元素上（规范位置）",
           root_show(hidden_path) == [True, False, False], " | ".join(root_tags(hidden_path))[:240])
        ok("隐藏：p:sldId 上不带 show", sldid_show(hidden_path) == [False, False, False])
        ok("隐藏：读回时只有第 1 页隐藏", hidden_flags(hidden_path) == [True, False, False])
        ok("隐藏：其余页的部件一个字节没动",
           [zip_bytes(hidden_path, part) for part in source_parts[1:]]
           == [zip_bytes(str(source), part) for part in source_parts[1:]])

        shown = structure(str(hidden_path), str(folder / "shown.pptx"), "show", [1])
        shown_entries = (shown.get("entries") or [])
        ok("取消隐藏", shown.get("ok") is True and shown_entries
           and shown_entries[0].get("hidden") is False, str(shown)[:200])
        shown_path = folder / "shown.pptx"
        ok("取消隐藏：部件上的标记去掉，读回不再隐藏",
           shown_path.is_file() and root_show(shown_path) == [False, False, False]
           and hidden_flags(shown_path) == [False, False, False])

        # PowerPoint / Keynote 把隐藏写在部件根元素上：以前读不出来（整份都当可见页）。
        ps_hidden = folder / "ps-hidden.pptx"
        rebuild(source, ps_hidden, lambda name, data: mark_slide_root(data)
                if name == source_parts[1] else data)
        ok("认出 PowerPoint 隐藏的页", hidden_flags(ps_hidden) == [False, True, False],
           str(root_tags(ps_hidden)[1])[:200])
        ps_part = zip_bytes(str(ps_hidden), source_parts[1])
        ps_moved = structure(str(ps_hidden), str(folder / "ps-moved.pptx"), "reorder", [2, 3])
        ps_moved_path = folder / "ps-moved.pptx"
        ok("重排后隐藏状态跟着那一页走",
           ps_moved.get("ok") is True and hidden_flags(ps_moved_path) == [False, False, True]
           and root_show(ps_moved_path) == [False, False, True]
           and zip_bytes(ps_moved_path, source_parts[1]) == ps_part, str(ps_moved)[:200])

        # v0.9.20 写出的文件：show="0" 落在 <p:sldId> 上（规范里没有这个属性）。
        legacy = folder / "legacy.pptx"
        rebuild(source, legacy, lambda name, data: mark_sldid(data, 1)
                if name == "ppt/presentation.xml" else data)
        ok("v0.9.20 写的旧文件仍认得出隐藏页", hidden_flags(legacy) == [False, True, False]
           and sldid_show(legacy) == [False, True, False])
        moved = structure(str(legacy), str(folder / "legacy-moved.pptx"), "reorder", [2, 3])
        moved_path = folder / "legacy-moved.pptx"
        ok("动过的文件：旧标记迁到部件上、p:sldId 不再带 show",
           moved.get("ok") is True and sldid_show(moved_path) == [False, False, False]
           and root_show(moved_path) == [False, False, True]
           and hidden_flags(moved_path) == [False, False, True], str(moved)[:200])
        legacy_shown = structure(str(legacy), str(folder / "legacy-shown.pptx"), "show", [2])
        legacy_shown_path = folder / "legacy-shown.pptx"
        ok("旧文件取消隐藏：两处都不留标记",
           legacy_shown.get("ok") is True
           and sldid_show(legacy_shown_path) == [False, False, False]
           and root_show(legacy_shown_path) == [False, False, False]
           and hidden_flags(legacy_shown_path) == [False, False, False], str(legacy_shown)[:200])
        legacy_dup = structure(str(legacy), str(folder / "legacy-dup.pptx"), "duplicate", [2])
        legacy_dup_path = folder / "legacy-dup.pptx"
        ok("旧文件的隐藏页复制后副本也隐藏",
           legacy_dup.get("ok") is True
           and hidden_flags(legacy_dup_path) == [False, True, True, False]
           and sldid_show(legacy_dup_path) == [False] * 4
           and root_show(legacy_dup_path) == [False, True, True, False], str(legacy_dup)[:200])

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
