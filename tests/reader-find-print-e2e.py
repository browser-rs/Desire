#!/usr/bin/env python3
"""Reader 视图内查找与打印目标 E2E（v0.9.46 B-17）。

覆盖：阅读模式共享 controller、/reader readerReady + printTarget、/reader/find
命中正文而非隐藏原页、计数/片段/下一处/上一处/整词/大小写、invalid-query、
clear、退出阅读模式后 not-reading/printTarget=page、快照 readerfindprint。
前置：封闭实例（run-targeted 起）+ 可借用前台（借不到 exit 3 跳过，不冒充通过）。
用法：python3 tests/reader-find-print-e2e.py（bash tests/run-targeted.sh reader-find-print）
"""
import http.server
import json
import pathlib
import sys
import threading
import time
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, with_foreground  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
HOST = "127.0.0.1"
checks = []

ARTICLE = """<!doctype html><html><head><meta charset="utf-8"><title>Reader Find Fixture</title></head><body>
<nav>Site menu ad-only-word navigation outside article</nav>
<article>
<h1>Readable Article</h1>
<p>Find reader-target-word here in the article body.</p>
<p>Another reader-target-word appears in the second paragraph.</p>
<p>Upper READER-TARGET-WORD appears once for case sensitivity.</p>
<p>Plain alpha word and alphas nearby for whole word checks.</p>
""" + "".join(
    f"<p>Filler paragraph {i} with enough content for reader extraction to work cleanly. " * 3 + "</p>"
    for i in range(6)) + """
</article>
<aside>ad-only-word sidebar noise</aside>
</body></html>"""


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        body = ARTICLE.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:1000]}"), flush=True)
    return bool(cond)


def call(method, path, body=None, timeout=45):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def reader_state():
    return call("GET", "/reader")


def reader_find(query=None, action=None, **extra):
    body = {}
    if query is not None:
        body["query"] = query
    if action is not None:
        body["action"] = action
    body.update(extra)
    return call("POST", "/reader/find", body)


def wait_reader(predicate, timeout=20.0):
    deadline = time.time() + timeout
    last = {}
    while time.time() < deadline:
        try:
            last = reader_state()
            if predicate(last):
                return last
        except Exception:
            pass
        time.sleep(0.3)
    return last


def main():
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated":
        print("✗ 需要封闭实例（--dataDir）")
        return 3
    server = http.server.ThreadingHTTPServer((HOST, 0), Handler)
    url = f"http://{HOST}:{server.server_address[1]}/article"
    threading.Thread(target=server.serve_forever, daemon=True).start()
    index = None
    try:
        ok("B-17 hermetic gates: dataDir/prefs/secrets/windowFrames",
           bool(startup.get("dataDir")) and startup.get("prefs") == "isolated"
           and startup.get("secrets") == "file"
           and startup.get("windowFrames") == "blocked", startup)
        with with_foreground() as borrowed:
            if not borrowed:
                print("reader-find-print：借不到前台（锁屏/无人在场）— 跳过（exit 3）")
                return 3
            call("POST", "/new-tab", {"url": url})
            time.sleep(1.3)
            index = call("GET", "/state").get("selected", 0)
            pre = reader_state()
            ok("B-17 before reader mode: printTarget page, /reader/find not-reading",
               pre.get("isReadingMode") is False
               and pre.get("printTarget") == "page"
               and reader_find("reader-target-word").get("code") == "not-reading",
               pre)
            call("POST", "/command", {"name": "toggleReader", "index": index})
            st = wait_reader(lambda s: s.get("isReadingMode") is True and s.get("readerReady") is True)
            ok("B-17 enter reader: readingMode + readerReady + printTarget reader",
               st.get("isReadingMode") is True and st.get("readerReady") is True
               and st.get("printTarget") == "reader" and (st.get("contentChars") or 0) > 100, st)
            if st.get("isReadingMode") is not True or st.get("readerReady") is not True:
                return 1
            zero = st.get("find") or {}
            ok("B-17 initial find state zeroed",
               zero.get("count") == 0 and zero.get("currentIndex") == -1
               and zero.get("hasMatch") is False and zero.get("snippet") == "", zero)

            all_hit = reader_find("reader-target-word", "all")
            ok("B-17 find all in reader content: count 3 (case-insensitive)",
               all_hit.get("ok") is True and all_hit.get("target") == "reader"
               and all_hit.get("count") == 3 and all_hit.get("currentIndex") == 0
               and all_hit.get("hasMatch") is True
               and "reader-target-word" in (all_hit.get("snippet") or ""), all_hit)
            state_after = (reader_state().get("find") or {})
            ok("B-17 /reader find summary mirrors last result",
               state_after.get("count") == 3 and state_after.get("hasMatch") is True
               and "reader-target-word" in (state_after.get("snippet") or ""), state_after)

            nxt = reader_find("reader-target-word", "next")
            nxt2 = reader_find("reader-target-word", "next")
            prev = reader_find("reader-target-word", "previous")
            ok("B-17 next/previous wrap indices 0->1->2->1",
               nxt.get("currentIndex") == 1 and nxt2.get("currentIndex") == 2
               and prev.get("currentIndex") == 1
               and nxt.get("count") == 3 and prev.get("count") == 3,
               (nxt, nxt2, prev))

            hidden = reader_find("ad-only-word", "all")
            ok("B-17 hidden original page text is NOT searched (ad-only-word count 0)",
               hidden.get("ok") is True and hidden.get("count") == 0
               and hidden.get("currentIndex") == -1 and hidden.get("hasMatch") is False
               and hidden.get("snippet") == "", hidden)

            cs = reader_find("reader-target-word", "all", caseSensitive=True)
            ok("B-17 caseSensitive narrows matches 3 -> 2",
               cs.get("ok") is True and cs.get("count") == 2
               and cs.get("hasMatch") is True, cs)

            ww = reader_find("alpha", "all", wholeWord=True)
            normal = reader_find("alpha", "all", wholeWord=False)
            ok("B-17 wholeWord excludes 'alphas' (1 vs 2) and reports wholeWord",
               ww.get("ok") is True and ww.get("wholeWord") is True
               and ww.get("count") == 1 and normal.get("count") == 2, (ww, normal))

            bad_empty = reader_find("   ", "all")
            bad_missing = reader_find(None, "all")
            bad_long = reader_find("x" * 201, "all")
            ok("B-17 invalid query rejected: blank / missing / >200",
               bad_empty.get("code") == "invalid-query"
               and bad_missing.get("code") == "invalid-query"
               and bad_long.get("code") == "invalid-query", (bad_empty, bad_missing, bad_long))

            cleared = reader_find("reader-target-word", "clear")
            after_clear = reader_state().get("find") or {}
            ok("B-17 find clear resets count/index/hasMatch",
               cleared.get("ok") is True and cleared.get("count") == 0
               and cleared.get("currentIndex") == -1
               and after_clear.get("count") == 0
               and after_clear.get("currentIndex") == -1, (cleared, after_clear))

            snap = call("GET", "/panel/snapshot?name=readerfindprint")
            snap_path = pathlib.Path(snap.get("path") or "")
            blob = snap_path.read_bytes() if snap_path.is_file() else b""
            ok("B-17 snapshot readerfindprint PNG",
               blob.startswith(b"\x89PNG\r\n\x1a\n") and len(blob) > 1000, snap)

            call("POST", "/command", {"name": "toggleReader", "index": index})
            off = wait_reader(lambda s: s.get("isReadingMode") is False, 10)
            ok("B-17 exit reader: printTarget page and /reader/find not-reading",
               off.get("isReadingMode") is False and off.get("printTarget") == "page"
               and reader_find("reader-target-word").get("code") == "not-reading", off)
            try:
                call("POST", "/close-tab", {"index": index})
            except Exception:
                pass
    finally:
        server.shutdown()
        try:
            if index is not None:
                call("POST", "/close-tab", {"index": index})
        except Exception:
            pass
    return finish()


def finish():
    passed = sum(1 for _, cond in checks if cond)
    print(f"\n{passed}/{len(checks)} checks passed")
    return 0 if checks and all(cond for _, cond in checks) else 1


if __name__ == "__main__":
    sys.exit(main())
