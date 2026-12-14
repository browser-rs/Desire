#!/usr/bin/env python3
"""事件触发器 E2E（v0.9.19 ④-1）。

定时任务此前只能按时间触发；这一版加文件夹监控与 `desire://task/<name>` 深链。
用例：创建带触发的任务 → 深链触发 → 节流生效 → 文件夹写入触发（去抖后）。

用法：python3 tests/task-triggers-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import http.server
import json
import pathlib
import sys
import tempfile
import threading
import time
import urllib.parse
import urllib.request
import uuid
from datetime import datetime, timedelta, timezone

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []
SKIPPED = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def skip(label, why):
    SKIPPED.append((label, why))
    print(f"－ {label} —— {why}（不计失败，也不代表通过）")


def screen_locked():
    try:
        return (call("GET", "/state", timeout=5).get("focus") or {}).get("from") == "com.apple.loginwindow"
    except Exception:
        return True


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def task_row(name):
    for row in call("GET", "/agent/tasks").get("tasks") or []:
        if row.get("name") == name:
            return row
    return None


def last_triggered(name):
    row = task_row(name) or {}
    value = row.get("lastTriggeredAt")
    return value if isinstance(value, (int, float)) else None


def wait_triggered(name, after, timeout=12):
    deadline = time.time() + timeout
    while time.time() < deadline:
        value = last_triggered(name)
        if value is not None and (after is None or value >= after):
            return value
        time.sleep(0.3)
    return None


FEED_PORT = 8925
_feed_items: list[tuple[str, str]] = []


def _feed_xml() -> bytes:
    items = "".join(
        f"<item><title>{title}</title><link>http://127.0.0.1:{FEED_PORT}/{slug}</link>"
        f"<guid>{slug}</guid><description>body of {title}</description></item>"
        for title, slug in _feed_items)
    xml = ("<?xml version=\"1.0\" encoding=\"utf-8\"?><rss version=\"2.0\"><channel>"
           "<title>Trigger Feed</title><link>http://127.0.0.1:8925/</link>"
           f"<description>fixture</description>{items}</channel></rss>")
    return xml.encode()


class FeedHandler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_GET(self):
        if self.path.startswith("/add"):
            title = self.path.split("title=", 1)[-1]
            title = urllib.request.unquote(title) or "TRIGGER-FEED"
            _feed_items.append((title, f"item-{len(_feed_items)}"))
            body = b"ok"
        elif self.path.startswith("/feed.xml"):
            body = _feed_xml()
            self.send_response(200)
            self.send_header("Content-Type", "application/rss+xml")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        else:
            body = b"?"
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def latest_user_message():
    rows = call("GET", "/agent/messages").get("messages") or []
    for row in reversed(rows):
        if row.get("role") == "user":
            return row.get("content") or ""
    return ""


def check_monthly_once(tag):
    """v0.9.23 ④-1：每月 / 一次性节奏（桥创建 + 日历回显 + 模拟时钟到点判定）。"""
    monthly = f"trig-monthly-{tag}"
    once = f"trig-once-{tag}"
    bad_day_name = f"trig-badd-{tag}"
    bad_once_name = f"trig-bado-{tag}"

    def iso(dt):
        return dt.strftime("%Y-%m-%dT%H:%M:%SZ")

    try:
        bad_day = call("POST", "/agent/tasks/create", {
            "name": bad_day_name, "prompt": "x", "monthlyDay": 31, "hour": 9, "minute": 0})
        ok("每月：day 超出 1–28 被拒", bool(bad_day.get("error")), bad_day)
        bad_once = call("POST", "/agent/tasks/create", {
            "name": bad_once_name, "prompt": "x", "onceAt": "not-a-date"})
        ok("一次性：非法时间被拒", bool(bad_once.get("error")), bad_once)

        created = call("POST", "/agent/tasks/create", {
            "name": monthly, "prompt": "MONTHLY E2E", "monthlyDay": 15,
            "hour": 9, "minute": 0, "timeZone": "UTC"})
        ok("创建每月任务", created.get("ok") is True, created)
        now = datetime.now(timezone.utc).replace(microsecond=0)
        start = now + timedelta(days=1)
        cal = call("GET", "/agent/tasks/calendar?from=" + urllib.parse.quote(iso(start))
                   + "&to=" + urllib.parse.quote(iso(start + timedelta(days=100)))
                   + "&count=3")
        mine = next((t for t in (cal.get("tasks") or []) if t.get("name") == monthly), {})
        nexts = mine.get("next") or []
        ok("每月任务回显未来三次（15 日 09:00 UTC）",
           len(nexts) == 3
           and all(n[8:10] == "15" and n.endswith("T09:00:00Z") for n in nexts),
           nexts)
        if nexts:
            at = nexts[0]
            fired = call("POST", "/agent/tasks/evaluate", {"now": at.replace(":00Z", ":01Z")})
            ok("每月：到点触发", monthly in (fired.get("fired") or []), fired)
            again = call("POST", "/agent/tasks/evaluate", {"now": at.replace(":00Z", ":02Z")})
            ok("每月：同周期不再触发", monthly not in (again.get("fired") or []), again)
        else:
            ok("每月：到点触发", False, "日历无下一次")
            ok("每月：同周期不再触发", False, "日历无下一次")

        once_at = (now + timedelta(minutes=10)).replace(microsecond=0)
        created_once = call("POST", "/agent/tasks/create", {
            "name": once, "prompt": "ONCE E2E", "onceAt": iso(once_at)})
        ok("创建一次性任务", created_once.get("ok") is True, created_once)
        cal_once = call("GET", "/agent/tasks/calendar?from=" + urllib.parse.quote(iso(now))
                        + "&to=" + urllib.parse.quote(iso(once_at + timedelta(hours=1)))
                        + "&count=5")
        mine_once = next((t for t in (cal_once.get("tasks") or [])
                          if t.get("name") == once), {})
        ok("一次性：日历只有一个应跑时刻",
           len(mine_once.get("next") or []) == 1, mine_once)
        at_plus = iso(once_at + timedelta(seconds=30))
        fired_once = call("POST", "/agent/tasks/evaluate", {"now": at_plus})
        row = task_row(once) or {}
        ok("一次性：到点触发并自动禁用",
           once in (fired_once.get("fired") or []) and row.get("enabled") is False,
           (fired_once, row))
        fired_twice = call("POST", "/agent/tasks/evaluate", {"now": at_plus})
        ok("一次性：禁用后不再触发", once not in (fired_twice.get("fired") or []),
           fired_twice)
    finally:
        for name in (monthly, once, bad_day_name, bad_once_name):
            try:
                call("POST", "/agent/tasks/remove", {"name": name})
            except Exception:
                pass


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-trigger-"))
    tag = uuid.uuid4().hex[:6]
    check_monthly_once(tag)
    deeplink_name = f"trig-deeplink-{tag}"
    throttled_name = f"trig-throttle-{tag}"
    folder_name = f"trig-folder-{tag}"
    trigger_name = f"e2e-fire-{tag}"
    throttle_trigger = f"e2e-throttle-{tag}"
    try:
        created = call("POST", "/agent/tasks/create", {
            "name": deeplink_name, "prompt": "TRIGGER E2E", "minutes": 1440,
            "trigger": {"kind": "deeplink", "value": trigger_name,
                        "minIntervalSeconds": 0},
        })
        ok("创建深链触发任务", created.get("ok") is True, str(created)[:240])
        row = task_row(deeplink_name) or {}
        trigger = row.get("trigger") or {}
        ok("任务行带触发配置",
           trigger.get("kind") == "deeplink" and trigger.get("value") == trigger_name,
           str(trigger))
        triggers = call("GET", "/agent/tasks/triggers").get("triggers") or []
        ok("触发面可查",
           any(t.get("name") == deeplink_name and t.get("kind") == "deeplink"
               for t in triggers), str(triggers)[:300])

        before = last_triggered(deeplink_name)
        fired = call("POST", "/open-url", {"url": f"desire://task/{trigger_name}"})
        ok("desire:// 深链触发", fired.get("ok") is True and fired.get("triggered") is True,
           str(fired))
        ok("触发时间落盘", wait_triggered(deeplink_name, (before or 0) + 0.001) is not None,
           str(task_row(deeplink_name)))

        call("POST", "/agent/tasks/create", {
            "name": throttled_name, "prompt": "THROTTLE E2E", "minutes": 1440,
            "trigger": {"kind": "deeplink", "value": throttle_trigger,
                        "minIntervalSeconds": 600},
        })
        first = call("POST", "/open-url", {"url": f"desire://task/{throttle_trigger}"})
        second = call("POST", "/open-url", {"url": f"desire://task/{throttle_trigger}"})
        ok("节流：首次触发", first.get("triggered") is True, str(first))
        ok("节流：间隔内第二次拒绝", second.get("triggered") is False, str(second))

        folder_task = call("POST", "/agent/tasks/create", {
            "name": folder_name, "prompt": "FOLDER E2E", "minutes": 1440,
            "trigger": {"kind": "folder", "value": str(folder),
                        "debounceSeconds": 0, "minIntervalSeconds": 0},
        })
        ok("创建文件夹触发任务", folder_task.get("ok") is True, str(folder_task)[:240])
        armed = [t for t in call("GET", "/agent/tasks/triggers").get("triggers") or []
                 if t.get("name") == folder_name]
        ok("文件夹监控已武装", bool(armed) and armed[0].get("armed") is True, str(armed))
        (folder / "drop.txt").write_text("hello trigger", encoding="utf-8")
        ok("文件夹写入触发任务",
           wait_triggered(folder_name, None) is not None, str(task_row(folder_name))[:400])

        manual = call("POST", "/agent/tasks/trigger", {"name": deeplink_name})
        ok("手动触发入口", manual.get("ok") is True, str(manual))

        # 订阅源触发（v0.9.20 ④-1）：新文章 → 任务投递（上下文只带标题/链接/摘要）
        feed_name = f"trig-feed-{tag}"
        feed_url = f"http://127.0.0.1:{FEED_PORT}/feed.xml"
        _feed_items.clear()
        _feed_items.append(("TRIGGER-FEED-A", "item-0"))
        server = http.server.ThreadingHTTPServer(("127.0.0.1", FEED_PORT), FeedHandler)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            subscribed = call("POST", "/feeds/subscribe", {"url": feed_url})
            ok("订阅夹具源", subscribed.get("ok") is True, str(subscribed)[:200])
            created_feed = call("POST", "/agent/tasks/create", {
                "name": feed_name, "prompt": "FEED TRIGGER E2E", "minutes": 1440,
                "trigger": {"kind": "feed", "value": feed_url, "minIntervalSeconds": 0},
            })
            ok("创建订阅源触发任务", created_feed.get("ok") is True,
               str(created_feed)[:240])
            unsubscribed = call("POST", "/agent/tasks/create", {
                "name": f"trig-feed-bad-{tag}", "prompt": "X", "minutes": 1440,
                "trigger": {"kind": "feed", "value": "http://127.0.0.1:1/none.xml"},
            })
            ok("未订阅的源被拒绝", bool(unsubscribed.get("error")), str(unsubscribed)[:200])

            call("POST", "/feeds/refresh", {"url": feed_url})
            time.sleep(1.0)
            ok("首抓不触发（订阅边界）", last_triggered(feed_name) is None,
               str(task_row(feed_name))[:300])

            urllib.request.urlopen(
                f"http://127.0.0.1:{FEED_PORT}/add?title=TRIGGER-FEED-B", timeout=10).read()
            call("POST", "/feeds/refresh", {"url": feed_url})
            fired = wait_triggered(feed_name, None)
            ok("新文章触发任务", fired is not None, str(task_row(feed_name))[:300])
            if screen_locked():
                skip("触发上下文带标题且标注不可信", "锁屏：定时投递被 SessionGuard 挂起")
            else:
                prompt = latest_user_message()
                ok("触发上下文带标题且标注不可信",
                   "## Trigger context" in prompt and "TRIGGER-FEED-B" in prompt
                   and "untrusted" in prompt, prompt[:300])

            before_noop = last_triggered(feed_name)
            call("POST", "/feeds/refresh", {"url": feed_url})
            time.sleep(1.2)
            ok("无新文章不重复触发",
               last_triggered(feed_name) == before_noop, str(task_row(feed_name))[:200])

            urllib.request.urlopen(
                f"http://127.0.0.1:{FEED_PORT}/add?title=TRIGGER-FEED-C", timeout=10).read()
            call("POST", "/feeds/refresh", {"url": feed_url})
            ok("第二条新文章再触发",
               wait_triggered(feed_name, (before_noop or 0) + 0.001) is not None,
               str(task_row(feed_name))[:200])
            if screen_locked():
                skip("第二次上下文只带本轮新文章", "锁屏：定时投递被 SessionGuard 挂起")
            else:
                ok("第二次上下文只带本轮新文章",
                   "TRIGGER-FEED-C" in latest_user_message()
                   and "TRIGGER-FEED-B" not in latest_user_message(),
                   latest_user_message()[:300])

            # ---- v0.9.21 ④-2：订阅关键词 + 任务时区 ----
            keyword_name = f"trig-keywords-{tag}"
            call("POST", "/agent/tasks/create", {
                "name": keyword_name, "prompt": "KEYWORD TRIGGER E2E", "minutes": 1440,
                "trigger": {"kind": "feed", "value": feed_url, "minIntervalSeconds": 0,
                            "keywords": ["TRIGGER-KW"], "keywordMode": "any"},
            })
            row = task_row(keyword_name) or {}
            trigger = row.get("trigger") or {}
            ok("关键词触发任务：任务行带关键词",
               trigger.get("keywords") == ["TRIGGER-KW"] and trigger.get("keywordMode") == "any",
               str(trigger))
            before_kw = last_triggered(keyword_name)
            urllib.request.urlopen(
                f"http://127.0.0.1:{FEED_PORT}/add?title=TRIGGER-NOKW-D", timeout=10).read()
            call("POST", "/feeds/refresh", {"url": feed_url})
            time.sleep(1.2)
            row = task_row(f"{keyword_name}") or {}
            ok("关键词过滤：不含关键词的新文章不触发，任务行记滤掉篇数",
               last_triggered(keyword_name) == before_kw and row.get("feedDropped", 0) >= 1,
               str(row)[:300])
            urllib.request.urlopen(
                f"http://127.0.0.1:{FEED_PORT}/add?title=TRIGGER-KW-E", timeout=10).read()
            call("POST", "/feeds/refresh", {"url": feed_url})
            fired = wait_triggered(keyword_name, (before_kw or 0) + 0.001)
            if screen_locked():
                skip("关键词过滤：含关键词的新文章触发，上下文只带命中的那篇",
                     "锁屏：定时投递被 SessionGuard 挂起")
            else:
                prompt = latest_user_message()
                ok("关键词过滤：含关键词的新文章触发，上下文只带命中的那篇",
                   fired is not None and "TRIGGER-KW-E" in prompt
                   and "TRIGGER-NOKW-D" not in prompt, prompt[:300])

            call("POST", "/agent/tasks/timezone",
                 {"name": keyword_name, "timeZone": "Asia/Shanghai"})
            row = task_row(keyword_name) or {}
            invalid = call("POST", "/agent/tasks/timezone",
                           {"name": keyword_name, "timeZone": "Mars/Olympus"})
            ok("任务时区：合法标识落盘、非法回退本机并标出",
               row.get("timeZone") == "Asia/Shanghai" and row.get("timeZoneValid") is True
               and invalid.get("valid") is False
               and (task_row(keyword_name) or {}).get("timeZoneValid") is False,
               f"{row.get('timeZone')} {invalid}")
        finally:
            call("POST", "/agent/tasks/remove", {"name": f"trig-keywords-{tag}"})
            call("POST", "/agent/tasks/remove", {"name": feed_name})
            call("POST", "/agent/tasks/remove", {"name": f"trig-feed-bad-{tag}"})
            server.shutdown()
            server.server_close()
    finally:
        for name in (deeplink_name, throttled_name, folder_name):
            call("POST", "/agent/tasks/remove", {"name": name})
        import shutil
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\n事件触发器 E2E：{len(checks) - len(failed)}/{len(checks)} 通过"
          + (f"，跳过 {len(SKIPPED)} 项" if SKIPPED else ""))
    for label in failed:
        print("  ✗", label)
    if failed:
        return 1
    return 3 if SKIPPED else 0


if __name__ == "__main__":
    sys.exit(main())
