#!/usr/bin/env python3
"""过滤订阅更新历史与回滚 E2E（v0.9.42 B-13）。

loopback 假订阅源（可切换内容）：建自定义 URL 列表 → 连续刷新产生旧 raw 历史
（每列表≤3 代裁剪）→ GET history 脱敏/统计 → diff 摘要 → restore confirm/成功
+ before-rollback 快照 → clear confirm/删除但保留活动列表 → 错误/守卫/快照
filterlisthistory。封闭实例。
"""
import http.server
import json
import pathlib
import sys
import threading
import time
import urllib.parse

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from v0942_e2e_helpers import call, ok, require_hermetic, finish, snapshot_ok

CURRENT_RULES = {"text": ""}
HITS = []


class Feed(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        HITS.append(self.path)
        body = CURRENT_RULES["text"].encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def wait_idle(list_id, timeout=15):
    deadline = time.time() + timeout
    while time.time() < deadline:
        data = call("GET", "/filters")
        row = next((x for x in (data.get("lists") or []) if x.get("id") == list_id), None)
        if row and not row.get("updating"):
            return row
        time.sleep(0.2)
    return None


def wait_history(list_id, min_count, timeout=15):
    deadline = time.time() + timeout
    while time.time() < deadline:
        data = call("GET", f"/filters/history?id={urllib.parse.quote(list_id)}")
        if data.get("ok") and len(data.get("entries") or []) >= min_count:
            return data
        time.sleep(0.2)
    return None


def main():
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Feed)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    url = f"http://127.0.0.1:{server.server_port}/rules.txt"
    list_id = None
    try:
        v1 = "[Adblock Plus 2.0]\n||ads1.example^$script\n||ads2.example^$script\n"
        CURRENT_RULES["text"] = v1
        added = call("POST", "/filters/custom", {"name": "B13 History Rules", "url": url})
        list_id = added.get("id")
        ok("B-13 setup: custom URL list created/compiled",
           added.get("ok") is True and list_id and added.get("compiled") is True,
           added)
        if not list_id:
            return finish()
        row = wait_idle(list_id)
        ok("B-13 initial: no history before any update",
           row is not None and call(
               "GET", f"/filters/history?id={urllib.parse.quote(list_id)}"
           ).get("entries") == [], row)

        # Update #1: v1 -> v2 captures old v1.
        v2 = v1 + "||tracker.example^$third-party\n"
        CURRENT_RULES["text"] = v2
        call("POST", "/filters/refresh", {"id": list_id, "force": True})
        row = wait_idle(list_id)
        h1 = wait_history(list_id, 1)
        entries1 = (h1 or {}).get("entries") or []
        meta1 = entries1[0] if entries1 else {}
        ok("B-13 update #1: old raw captured as update history",
           h1 is not None and len(entries1) == 1 and meta1.get("reason") == "update"
           and meta1.get("valid") is True and meta1.get("sourceHost") == "127.0.0.1"
           and meta1.get("ruleLineCount") == 2 and meta1.get("bytes") == len(v1.encode()),
           h1)
        ok("B-13 history listing: no raw rule lines exposed",
           h1 is not None and "||ads1.example^" not in json.dumps(h1)
           and "||ads2.example^" not in json.dumps(h1), h1)
        ok("B-13 history current stats reflect new raw",
           h1 is not None and (h1.get("current") or {}).get("ruleLineCount") == 3
           and row is not None and row.get("ruleCount", 0) > 0, (h1, row))

        # Update #2 and #3: accumulate 3, then #4 prunes to 3 newest.
        current = v2
        for i in range(2, 5):
            before_ids = {e.get("id") for e in
                          (call("GET", f"/filters/history?id={urllib.parse.quote(list_id)}")
                           .get("entries") or [])}
            next_text = current + f"||extra{i}.example^$script\n"
            CURRENT_RULES["text"] = next_text
            call("POST", "/filters/refresh", {"id": list_id, "force": True})
            wait_idle(list_id)
            current = next_text
            # wait until a fresh capture id appears (or is pruned into the 3 newest).
            deadline = time.time() + 10
            while time.time() < deadline:
                h = call("GET", f"/filters/history?id={urllib.parse.quote(list_id)}")
                ids = {e.get("id") for e in (h.get("entries") or [])}
                if ids - before_ids:
                    break
                time.sleep(0.2)
        h4 = call("GET", f"/filters/history?id={urllib.parse.quote(list_id)}")
        entries4 = h4.get("entries") or []
        ok("B-13 pruning: max 3 valid versions retained",
           h4.get("ok") is True and len(entries4) == 3
           and all(e.get("valid") is True for e in entries4), h4)
        shas = {e.get("sha256") for e in entries4}
        ok("B-13 pruning: oldest capture dropped, newest three kept",
           len(shas) == 3 and meta1.get("sha256") not in shas, (shas, meta1.get("sha256")))
        # entries newest first; restored target = oldest of the kept 3.
        target_entry = entries4[-1]
        entry_id = target_entry.get("id")
        ok("B-13 history entry IDs valid and timestamps present",
           bool(entry_id) and entry_id.startswith("backup-")
           and all(e.get("capturedAtISO") for e in entries4), entries4)

        diff = call("GET", "/filters/history/diff?id=" + urllib.parse.quote(list_id)
                    + "&entryID=" + urllib.parse.quote(entry_id))
        ok("B-13 diff: summary counts/samples",
           diff.get("ok") is True and diff.get("entryID") == entry_id
           and (diff.get("summary") or {}).get("addedRules", 0) >= 1
           and (diff.get("summary") or {}).get("unchangedRules", 0) >= 1
           and isinstance((diff.get("summary") or {}).get("sampleAdded"), list), diff)
        bad_diff = call("GET", "/filters/history/diff?id=" + urllib.parse.quote(list_id)
                        + "&entryID=not-valid")
        ok("B-13 diff: invalid entryID invalid-input",
           bad_diff.get("ok") is False and bad_diff.get("code") == "invalid-input", bad_diff)

        no_confirm = call("POST", "/filters/history/restore",
                          {"id": list_id, "entryID": entry_id})
        ok("B-13 restore: confirm required",
           no_confirm.get("ok") is False and no_confirm.get("code") == "confirm-required",
           no_confirm)
        missing = call("POST", "/filters/history/restore", {
            "id": list_id, "entryID": "backup-20200101-000000-deadbeef", "confirm": True})
        ok("B-13 restore: unknown history entry history-not-found",
           missing.get("ok") is False and missing.get("code") == "history-not-found", missing)
        restored = call("POST", "/filters/history/restore", {
            "id": list_id, "entryID": entry_id, "confirm": True})
        ok("B-13 restore: succeeds with counts/receipt",
           restored.get("ok") is True and restored.get("entryID") == entry_id
           and restored.get("ruleCount") == target_entry.get("ruleCount"), restored)
        row_after = wait_idle(list_id)
        ok("B-13 restore: active list remains compiled after rollback",
           row_after is not None and row_after.get("ruleCount") == target_entry.get("ruleCount")
           and not row_after.get("error"), row_after)
        h_restore = wait_history(list_id, 1)
        # before-rollback snapshot should have been created and counted.
        deadline = time.time() + 10
        before_rollback = None
        while time.time() < deadline:
            h_restore = call("GET", f"/filters/history?id={urllib.parse.quote(list_id)}")
            before_rollback = next((e for e in (h_restore.get("entries") or [])
                                    if e.get("reason") == "before-rollback"), None)
            if before_rollback:
                break
            time.sleep(0.2)
        ok("B-13 restore: before-rollback snapshot retained within cap",
           h_restore.get("ok") is True and before_rollback is not None
           and len(h_restore.get("entries") or []) <= 3, h_restore)
        ok("B-13 restore: still valid/current raw stats match restored rules",
           (h_restore.get("current") or {}).get("ruleLineCount")
               == target_entry.get("ruleLineCount"), h_restore.get("current"))

        # Clear history: confirm + leaves active list/raw untouched.
        clear_no = call("POST", "/filters/history/clear", {"id": list_id})
        ok("B-13 clear: confirm required",
           clear_no.get("ok") is False and clear_no.get("code") == "confirm-required", clear_no)
        active_before = wait_idle(list_id)
        cleared = call("POST", "/filters/history/clear", {"id": list_id, "confirm": True})
        h_empty = call("GET", f"/filters/history?id={urllib.parse.quote(list_id)}")
        active_after = wait_idle(list_id)
        ok("B-13 clear: removes history, keeps active list/raw",
           cleared.get("ok") is True and cleared.get("removed", 0) >= 1
           and h_empty.get("entries") == []
           and active_after is not None
           and active_after.get("ruleCount") == (active_before or {}).get("ruleCount"), 
           (cleared, h_empty, active_after))
        ok("B-13 errors: list-not-found",
           call("GET", "/filters/history?id=custom-doesnotexist").get("code") == "list-not-found")

        snap, png = snapshot_ok("filterlisthistory")
        ok("B-13 snapshot filterlisthistory PNG", png, snap)
        return finish()
    finally:
        if list_id:
            try:
                call("POST", "/filters/custom/remove", {"id": list_id})
            except Exception:
                pass
        server.shutdown()
        server.server_close()


if __name__ == "__main__":
    sys.exit(main())
