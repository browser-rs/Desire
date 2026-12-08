#!/usr/bin/env python3
"""书签库内去重 E2E（v0.9.5 件 1）：预览 / 合并 / 墓碑 / 撤销 / 跨文件夹 / 标签并集。

前置：封闭实例（书签与墓碑写在 --data-dir/storage 下，清理不影响用户数据）。
用法：python3 tests/bookmark-dedupe-e2e.py
（或 bash tests/run-targeted.sh bookmark-dedupe）
"""

import json
import pathlib
import sys
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.urlopen(req, timeout=40) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def leaves(node):
    """树 → 叶子列表（附 folder 路径），与 bridge ?tree=1 的结构一致。"""
    out = []

    def walk(items, path):
        for item in items:
            if "children" in item:
                walk(item["children"], path + [item.get("title", "")])
            elif "url" in item:
                out.append({**item, "folder": " / ".join(["Bookmarks"] + path)})
    walk(node.get("tree", []), [])
    return out


def tree():
    return call("GET", "/bookmarks?tree=1")


def find_folder_id(items, title):
    for item in items:
        if "children" in item:
            if item.get("title") == title:
                return item.get("id")
            found = find_folder_id(item["children"], title)
            if found:
                return found
    return None


def tombstones():
    path = pathlib.Path(instance_data_dir()) / "storage" / "bookmarks.deletions.json"
    if not path.exists():
        return {}
    return json.loads(path.read_text())


def remove_fixtures(urls, folders):
    for url in urls:
        try:
            call("POST", "/bookmarks/remove", {"url": url})
        except Exception:
            pass
    for name in folders:
        folder_id = find_folder_id(tree().get("tree", []), name)
        if folder_id:
            try:
                call("POST", "/bookmarks/remove", {"id": folder_id})
            except Exception:
                pass


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）：本脚本会新增/删除书签")
        return 2

    suffix = pathlib.Path(instance_data_dir()).name[-6:]
    host = f"dedupe-{suffix}.test"
    root_url = f"https://{host}/page"
    keep_title = f"E2E-KEEP-{suffix}"
    dup_titles = [f"E2E-DUP1-{suffix}", f"E2E-DUP2-{suffix}"]
    distinct_title = f"E2E-SOLO-{suffix}"
    cross_host = f"cross-{suffix}.test"
    cross_url = f"https://{cross_host}/page"
    folder_a = f"E2E-CrossA-{suffix}"
    folder_b = f"E2E-CrossB-{suffix}"
    fixture_urls = [root_url + "/", "https://" + host.upper() + "/page#frag",
                    root_url, root_url + "/other", cross_url, cross_url + "/"]
    fixture_folders = [folder_a, folder_b]

    remove_fixtures(fixture_urls, fixture_folders)
    try:
        # 0) 根层同文件夹：三条结构等价的 URL（大小写 / 尾斜杠 / fragment）。
        for title, url in [(keep_title, root_url + "/"),
                           (dup_titles[0], "https://" + host.upper() + "/page#frag"),
                           (dup_titles[1], root_url)]:
            res = call("POST", "/bookmarks/add", {"title": title, "url": url})
            ok(f"新增书签 {title}", res.get("ok") is True, res)
        call("POST", "/bookmarks/add", {"title": distinct_title, "url": root_url + "/other"})
        before = leaves(tree())
        ok("保留项可定位", any(b.get("title") == keep_title for b in before))

        # 1) 预览：同组 3 条、保留首条、重复 2 条（不改变树）。
        preview = call("GET", "/bookmarks/duplicates")
        groups = [g for g in preview.get("groups", [])
                  if any(d.get("title") in dup_titles for d in g.get("duplicates", []))]
        ok("扫描出同夹重复组", len(groups) == 1, preview)
        group = groups[0] if groups else {}
        ok("保留首条", group.get("keep", {}).get("title") == keep_title, group.get("keep"))
        ok("重复两条", len(group.get("duplicates", [])) == 2, group.get("duplicates"))
        ok("根层路径", group.get("keep", {}).get("folder") == "Bookmarks", group.get("keep"))
        ok("预览不改变树", len(leaves(tree())) == len(before))

        # 2) apply=false 预览与扫描一致。
        dry = call("POST", "/bookmarks/dedupe", {"apply": False})
        ok("apply=false 只预览", dry.get("duplicateCount") == preview.get("duplicateCount"), dry)

        # 3) 合并：删 2 条、保留项留下、不同路径不动。
        applied = call("POST", "/bookmarks/dedupe", {"apply": True})
        ok("合并报告删除 2 条", applied.get("removed") == 2, applied)
        ok("合并后可撤销", applied.get("canUndo") is True, applied)
        titles = [b.get("title") for b in leaves(tree())]
        ok("保留项仍在", keep_title in titles, titles)
        ok("重复项已删除", not any(t in titles for t in dup_titles), titles)
        ok("不同路径未误删", distinct_title in titles, titles)

        # 4) 墓碑：被删 id 已落盘（同步删除痕迹）。
        removed_ids = [d.get("id") for d in group.get("duplicates", [])]
        time.sleep(1.0)
        tomb = tombstones()
        ok("墓碑已落盘", all(rid in tomb for rid in removed_ids),
           {"removed": removed_ids, "tombstones": list(tomb)[:10]})

        # 5) 撤销：树恢复、墓碑清掉、canUndo 复位。
        undone = call("POST", "/bookmarks/dedupe/undo", {})
        ok("撤销成功", undone.get("ok") is True, undone)
        ok("撤销后不可再撤销", undone.get("canUndo") is False, undone)
        titles = [b.get("title") for b in leaves(tree())]
        ok("撤销恢复重复项", all(t in titles for t in dup_titles), titles)
        time.sleep(1.0)
        tomb = tombstones()
        ok("撤销清掉墓碑", not any(rid in tomb for rid in removed_ids),
           {"removed": removed_ids, "tombstones": list(tomb)[:10]})

        # 收掉根层重复，保证下面 crossFolder 的删除计数只含跨夹组。
        call("POST", "/bookmarks/dedupe", {"apply": True})

        # 6) 跨文件夹：导入两个文件夹各一条同 URL（标签不同）。
        html = f"""<DL><p>
        <DT><H3>{folder_a}</H3>
        <DL><p><DT><A HREF="{cross_url}" TAGS="alpha">Cross A</A></DL><p>
        <DT><H3>{folder_b}</H3>
        <DL><p><DT><A HREF="{cross_url}/" TAGS="beta">Cross B</A></DL><p>
        </DL><p>"""
        imported = call("POST", "/bookmarks/import",
                        {"html": html, "strategy": "keepAll", "dryRun": False})
        ok("导入跨夹夹具", imported.get("imported") == 2, imported)

        same_only = [g for g in call("GET", "/bookmarks/duplicates").get("groups", [])
                     if g.get("keep", {}).get("title") in ("Cross A", "Cross B")
                     or any(d.get("title") in ("Cross A", "Cross B")
                            for d in g.get("duplicates", []))]
        ok("默认不跨夹合并", same_only == [], same_only)

        cross = call("GET", "/bookmarks/duplicates?crossFolder=1")
        cross_groups = [g for g in cross.get("groups", [])
                        if g.get("keep", {}).get("title") == "Cross A"]
        ok("crossFolder 扫出跨夹组", len(cross_groups) == 1, cross)
        cross_group = cross_groups[0] if cross_groups else {}
        ok("跨夹保留首条", cross_group.get("keep", {}).get("title") == "Cross A", cross_group)
        ok("跨夹标签并集", cross_group.get("mergedTags") == ["alpha", "beta"], cross_group)
        cross_dup_id = (cross_group.get("duplicates") or [{}])[0].get("id")

        applied = call("POST", "/bookmarks/dedupe", {"apply": True, "crossFolder": True})
        ok("跨夹合并删除 1 条", applied.get("removed") == 1, applied)
        after = leaves(tree())
        titles = [b.get("title") for b in after]
        ok("跨夹保留 A、删除 B", "Cross A" in titles and "Cross B" not in titles, titles)
        kept = next((b for b in after if b.get("title") == "Cross A"), {})
        ok("跨夹保留项仍在原文件夹", kept.get("folder") == f"Bookmarks / {folder_a}",
           kept.get("folder"))
        time.sleep(1.0)
        ok("跨夹墓碑已落盘", cross_dup_id in tombstones(), cross_dup_id)

        undone = call("POST", "/bookmarks/dedupe/undo", {})
        ok("跨夹撤销成功", undone.get("ok") is True, undone)
        titles = [b.get("title") for b in leaves(tree())]
        ok("跨夹撤销恢复 B", "Cross B" in titles, titles)
        time.sleep(1.0)
        ok("跨夹撤销清掉墓碑", cross_dup_id not in tombstones(), cross_dup_id)

        # 7) 清理：只按本次已知 URL / 文件夹名删除。
        remove_fixtures(fixture_urls, fixture_folders)
        remaining = [b.get("title") for b in leaves(tree())]
        ok("夹具已清理",
           not any(t in remaining for t in [keep_title, distinct_title, "Cross A", "Cross B"]),
           remaining)
    finally:
        remove_fixtures(fixture_urls, fixture_folders)

    passed = sum(1 for _, value in checks if value)
    print(f"\n书签库去重 E2E：{passed}/{len(checks)} 通过")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
