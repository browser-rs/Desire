#!/usr/bin/env python3
"""Clear Browsing Data 作用域 E2E（v0.9.45 B-16）。

封闭实例上验证：
- default / profile / container / webapp 作用域解析与相互隔离；
- `/privacy/clear` 可选 scope、默认 active scope、旧响应键保留 + 新回执键；
- profile 只清自己的 WebKit store 与 history.<id>，default 保留；
- container/webApp 不清任何历史并返回 historySkipped=not-applicable；
- shared-session WebApp 返回 shared-session warning 且确实清到 Default；
- deleted/unknown scope 返回 scope-unavailable / invalid-scope 零写；
- 无选择返回 nothing-selected；并发调用返回 clear-busy；
- 离屏快照 browsingdataclear 可拍且含固定 Scope picker/确认/警告字段。

前置：封闭实例（run-targeted 起）。不占前台。
用法：python3 tests/browsing-data-clear-scope-e2e.py
"""

import json
import pathlib
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


class FixtureHandler(BaseHTTPRequestHandler):
    def do_GET(self):  # noqa: N802
        parsed = urllib.parse.urlparse(self.path)
        query = urllib.parse.parse_qs(parsed.query)
        who = (query.get("who") or ["guest"])[0]
        safe_who = "".join(ch for ch in who if ch.isalnum() or ch in "-_") or "guest"
        page = f"""<!doctype html><html><head><meta charset="utf-8">
<title>b16-{safe_who}</title></head><body>
<script>
localStorage.setItem('b16', {json.dumps(safe_who)});
document.cookie = 'b16=' + {json.dumps(safe_who)} + '; path=/; max-age=86400';
</script>
b16-{safe_who}
</body></html>"""
        raw = page.encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def log_message(self, *args):
        pass


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:420]}"))


def call(method, path, body=None, timeout=90):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(
        BASE + path, data=data, method=method,
        headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def js(expr, index=None):
    body = {"js": expr}
    if index is not None:
        body["index"] = index
    return call("POST", "/execute", body).get("result")


def wait_title(index, title, timeout=20):
    deadline = time.time() + timeout
    info = {}
    while time.time() < deadline:
        info = call("GET", f"/page/url?index={index}")
        if info.get("title") == title and not info.get("isLoading"):
            return True
        time.sleep(0.25)
    return False


def open_seed(url, title, timeout=20):
    created = call("POST", "/new-tab", {"url": url})
    index = created.get("index")
    if index is None:
        state = call("GET", "/state")
        index = state.get("selected", 0)
    ready = wait_title(index, title, timeout)
    return index, ready


def switch_profile(name):
    return call("POST", "/profiles/active", {"name": name})


def history_urls_for(name):
    """Switch active profile and read persisted history URLs."""
    switch_profile(name)
    time.sleep(0.75)
    entries = call("GET", "/history?count=500").get("entries") or []
    return [str(entry.get("url") or "") for entry in entries]


def history_has(name, needle, present=True, timeout=12):
    deadline = time.time() + timeout
    last = []
    while time.time() < deadline:
        last = history_urls_for(name)
        found = any(needle in url for url in last)
        if found == present:
            return True
        time.sleep(0.35)
    print(f"    history check {name} needle={needle} present={present} last={last[:5]}")
    return False


def sitedata_records(scope):
    encoded = urllib.parse.quote(scope, safe=":")
    return call("GET", f"/sitedata?scope={encoded}").get("records") or []


def has_host(scope):
    return any("127.0.0.1" in str(row.get("displayName") or "")
               for row in sitedata_records(scope))


def wait_host(scope, present=True, timeout=8):
    deadline = time.time() + timeout
    while time.time() < deadline:
        if has_host(scope) == present:
            return True
        time.sleep(0.35)
    return False


def body_with_scope(scope, cookies=True, cache=False, storage=False,
                    history=True, range_value="allTime"):
    return {
        "scope": scope,
        "cookies": cookies,
        "cache": cache,
        "storage": storage,
        "history": history,
        "range": range_value,
    }


def seed_container(name, want_cookies=False):
    """Create/seed a container; retry briefly if the default cookie store has not flushed."""
    last = {}
    for _ in range(3):
        last = call("POST", "/cookies/seed", {"name": name})
        if last.get("containerId") and (not want_cookies or int(last.get("cookies") or 0) > 0):
            return last
        time.sleep(0.7)
    return last


def expect_error(label, response, code, extra=True):
    ok(label,
       bool(extra) and response.get("ok") is False and response.get("code") == code
       and response.get("error") == f"Error: {code}",
       response)


def clear_sentinel(index):
    return {
        "cookie": js("document.cookie", index),
        "storage": js("localStorage.getItem('b16')", index),
    }


def main() -> int:
    guard_single_dev_instance()
    startup = call("GET", "/state").get("startup") or {}
    if startup.get("prefs") != "isolated":
        print("✗ 需要封闭实例（--dataDir 启动，prefs=isolated）")
        return 2

    server = ThreadingHTTPServer(("127.0.0.1", 0), FixtureHandler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    port = server.server_address[1]
    base_url = f"http://127.0.0.1:{port}"
    tag = uuid.uuid4().hex[:8]
    work_name = f"B16Work-{tag}"
    container_name = f"B16Container-{tag}"
    shared_app_name = f"B16SharedApp-{tag}"
    normal_app_name = f"B16App-{tag}"
    temp_profile_name = f"B16TempProfile-{tag}"
    temp_container_name = f"B16TempContainer-{tag}"
    temp_webapp_name = f"B16TempWebApp-{tag}"
    busy_container_name = f"B16BusyContainer-{tag}"
    active_probe_name = f"B16ActiveProbe-{tag}"

    work_id = ""
    container_id = ""
    temp_profile_id = ""
    temp_container_id = ""
    shared_app_id = ""
    normal_app_id = ""
    temp_app_id = ""
    busy_container_id = ""
    created_container_names = []
    created_app_ids = []

    default_token = f"{tag}-default-p1"
    work_token_p1 = f"{tag}-work-p1"
    work_token_p2 = f"{tag}-work-p2"

    def seed_url(who, token):
        return f"{base_url}/seed?who={who}&t={token}"

    try:
        # ---- baseline + seeding ----
        call("POST", "/profiles/active", {"name": ""})
        time.sleep(0.4)
        default_index, ready = open_seed(seed_url("default", default_token), "b16-default")
        ok("default 标签加载本地夹具并写入 cookie/localStorage",
           ready and "b16=default" in (js("document.cookie", default_index) or "")
           and js("localStorage.getItem('b16')", default_index) == "default",
           clear_sentinel(default_index))
        ok("default 站点数据可见", wait_host("default", True))
        ok("default 历史写入", history_has("", default_token, True))

        time.sleep(0.5)
        seeded = seed_container(container_name, want_cookies=True)
        container_id = seeded.get("containerId") or ""
        created_container_names.append(container_name)
        container_scope = f"container:{container_id}" if container_id else ""
        ok("创建容器并拷贝默认 cookie",
           bool(container_id) and seeded.get("ok") is True
           and int(seeded.get("cookies") or 0) >= 1,
           seeded)
        ok("容器站点数据出现（独立 store）",
           bool(container_scope) and wait_host(container_scope, True))

        work_created = call("POST", "/profiles/add", {"name": work_name})
        work_id = work_created.get("id") or ""
        ok("创建 Work profile", work_created.get("ok") is True and bool(work_id), work_created)
        switch_profile(work_name)
        time.sleep(0.5)
        work_index, work_ready = open_seed(seed_url("work", work_token_p1), "b16-work")
        ok("Work 标签加载夹具并写入自己的 cookie/localStorage",
           work_ready and "b16=work" in (js("document.cookie", work_index) or "")
           and js("localStorage.getItem('b16')", work_index) == "work",
           clear_sentinel(work_index))
        work_scope = f"profile:{work_id}"
        ok("Work 站点数据可见（与 default 各自独立）", wait_host(work_scope, True))
        default_after_seed = clear_sentinel(default_index)
        ok("default 标签数据未被 Work 污染",
           "b16=default" in (default_after_seed["cookie"] or "")
           and default_after_seed["storage"] == "default",
           default_after_seed)
        ok("Work 历史写入", history_has(work_name, work_token_p1, True))

        # ---- clear Work profile: Work cleared, Default/container preserved ----
        work_clear = call("POST", "/privacy/clear",
                          body_with_scope(work_scope, cookies=True, cache=True,
                                          storage=True, history=True))
        ok("clear profile:<id> 保留旧响应键并返回新回执字段",
           work_clear.get("ok") is True
           and set(["ok", "range", "types", "historyRemoved"]).issubset(work_clear.keys())
           and set(["scope", "scopeTitle", "webDataCompleted", "historyCleared",
                    "historySkipped", "warnings"]).issubset(work_clear.keys()),
           work_clear)
        ok("clear profile:<id> 元数据/scopeTitle 正确",
           str(work_clear.get("scope") or "").lower() == work_scope.lower()
           and work_clear.get("scopeTitle") == work_name
           and work_clear.get("webDataCompleted") is True
           and work_clear.get("historyCleared") is True
           and work_clear.get("historySkipped") is None
           and work_clear.get("warnings") == []
           and int(work_clear.get("historyRemoved") or 0) >= 1,
           work_clear)
        ok("clear profile:<id> 清掉所选 WebKit 类型",
           "WKWebsiteDataTypeCookies" in (work_clear.get("types") or [])
           and "WKWebsiteDataTypeLocalStorage" in (work_clear.get("types") or [])
           and work_clear.get("webKitTypesCleared") == work_clear.get("types"),
           work_clear.get("webKitTypesCleared"))
        time.sleep(0.8)
        work_after_clear = clear_sentinel(work_index)
        ok("Work cookie/localStorage 已清",
           "b16=work" not in (work_after_clear["cookie"] or "")
           and work_after_clear["storage"] in (None, ""),
           work_after_clear)
        ok("Work 历史已清（history.<id>）",
           history_has(work_name, work_token_p1, False))
        default_still = clear_sentinel(default_index)
        ok("清 Work 后 Default cookie/localStorage 保留",
           "b16=default" in (default_still["cookie"] or "")
           and default_still["storage"] == "default",
           default_still)
        ok("清 Work 后 Default 历史保留",
           history_has("", default_token, True))
        ok("清 Work 后容器数据保留",
           bool(container_scope) and has_host(container_scope))

        # ---- reseed Work p2 for container/default isolation checks ----
        switch_profile(work_name)
        time.sleep(0.5)
        work_index2, work_ready2 = open_seed(seed_url("work", work_token_p2), "b16-work")
        ok("Work 再次写入夹具数据",
           work_ready2 and "b16=work" in (js("document.cookie", work_index2) or "")
           and js("localStorage.getItem('b16')", work_index2) == "work",
           clear_sentinel(work_index2))
        ok("Work 新历史写入", history_has(work_name, work_token_p2, True))

        # ---- container scope: history requested -> skip; no history touched ----
        container_clear = call("POST", "/privacy/clear",
                               body_with_scope(container_scope, cookies=True,
                                               cache=False, storage=False, history=True))
        ok("container clear 返回成功且 historySkipped=not-applicable",
           container_clear.get("ok") is True
           and str(container_clear.get("scope") or "").lower() == container_scope.lower()
           and container_clear.get("scopeTitle") == container_name
           and container_clear.get("webDataCompleted") is True
           and container_clear.get("historyCleared") is False
           and container_clear.get("historySkipped") == "not-applicable"
           and container_clear.get("historyRemoved") == 0
           and container_clear.get("warnings") == [],
           container_clear)
        ok("container 站点 cookie 已清",
           wait_host(container_scope, False, timeout=6))
        ok("容器 clear 不碰 Default 历史",
           history_has("", default_token, True))
        ok("容器 clear 不碰 Work 历史",
           history_has(work_name, work_token_p2, True))

        # ---- shared-session WebApp: warning + clears Default store, skips history ----
        shared_created = call("POST", "/webapps/add",
                              {"url": seed_url("default", tag), "name": shared_app_name,
                               "shareSession": True})
        shared_app_id = ((shared_created.get("app") or {}).get("id") or "")
        if shared_app_id:
            created_app_ids.append(shared_app_id)
        ok("创建 shareSession WebApp",
           shared_created.get("ok") is True and bool(shared_app_id)
           and (shared_created.get("app") or {}).get("shareSession") is True,
           shared_created)
        shared_scope = f"webapp:{shared_app_id}" if shared_app_id else "webapp:missing"
        shared_clear = call("POST", "/privacy/clear",
                            body_with_scope(shared_scope, cookies=True,
                                            cache=False, storage=False, history=True))
        ok("sharedSession WebApp clear 发出 shared-session warning 且跳过历史",
           shared_clear.get("ok") is True
           and str(shared_clear.get("scope") or "").lower() == shared_scope.lower()
           and shared_clear.get("scopeTitle") == shared_app_name
           and shared_clear.get("warnings") == ["shared-session"]
           and shared_clear.get("historyCleared") is False
           and shared_clear.get("historySkipped") == "not-applicable"
           and shared_clear.get("historyRemoved") == 0
           and shared_clear.get("webDataCompleted") is True,
           shared_clear)
        time.sleep(0.8)
        shared_after = clear_sentinel(default_index)
        ok("sharedSession WebApp 确实清掉 Default cookie（localStorage 未选保留）",
           "b16=default" not in (shared_after["cookie"] or "")
           and shared_after["storage"] == "default",
           shared_after)
        ok("sharedSession WebApp 不清 Default 历史",
           history_has("", default_token, True))
        ok("sharedSession WebApp 不清 Work 历史",
           history_has(work_name, work_token_p2, True))
        # Restore Default cookie for later default-scope clear.
        js("document.cookie = 'b16=default; path=/; max-age=86400'; document.cookie",
           default_index)
        time.sleep(0.3)
        ok("重新种下 Default cookie 供后续验证",
           "b16=default" in (js("document.cookie", default_index) or ""))

        # ---- normal WebApp: no warning, skips history, does not touch Default ----
        normal_created = call("POST", "/webapps/add",
                              {"url": seed_url("app", tag), "name": normal_app_name,
                               "shareSession": False})
        normal_app_id = ((normal_created.get("app") or {}).get("id") or "")
        if normal_app_id:
            created_app_ids.append(normal_app_id)
        ok("创建独立 WebApp",
           normal_created.get("ok") is True and bool(normal_app_id)
           and (normal_created.get("app") or {}).get("shareSession") is False,
           normal_created)
        normal_scope = f"webapp:{normal_app_id}" if normal_app_id else "webapp:missing"
        normal_clear = call("POST", "/privacy/clear",
                            body_with_scope(normal_scope, cookies=True,
                                            cache=True, storage=True, history=True))
        ok("普通 WebApp clear 无 warning、跳过历史、webDataCompleted",
           normal_clear.get("ok") is True
           and normal_clear.get("scopeTitle") == normal_app_name
           and normal_clear.get("warnings") == []
           and normal_clear.get("historyCleared") is False
           and normal_clear.get("historySkipped") == "not-applicable"
           and normal_clear.get("historyRemoved") == 0
           and normal_clear.get("webDataCompleted") is True,
           normal_clear)
        ok("普通 WebApp 不影响 Default/Work 数据与历史",
           "b16=default" in (js("document.cookie", default_index) or "")
           and history_has("", default_token, True)
           and history_has(work_name, work_token_p2, True))

        # ---- nothing-selected / invalid scope / deleted scopes fail closed ----
        nothing = call("POST", "/privacy/clear",
                       {"scope": "default", "cookies": False, "cache": False,
                        "storage": False, "history": False})
        expect_error("无选择返回 nothing-selected", nothing, "nothing-selected")
        ok("nothing-selected 零写（Default 数据/历史保留）",
           "b16=default" in (js("document.cookie", default_index) or "")
           and history_has("", default_token, True))

        bad1 = call("POST", "/privacy/clear", {"scope": "bogus"})
        expect_error("未知 scope 字符串返回 invalid-scope", bad1, "invalid-scope")
        bad2 = call("POST", "/privacy/clear", {"scope": "profile:not-a-uuid"})
        expect_error("非法 UUID 返回 invalid-scope", bad2, "invalid-scope")
        bad3 = call("POST", "/privacy/clear", {"scope": 123})
        expect_error("非字符串 scope 返回 invalid-scope", bad3, "invalid-scope")
        ok("invalid-scope 零写",
           "b16=default" in (js("document.cookie", default_index) or ""))

        unknown_id = str(uuid.uuid4()).upper()
        unknown = call("POST", "/privacy/clear",
                       body_with_scope(f"profile:{unknown_id}", cookies=True, history=True))
        expect_error("不存在的 profile 返回 scope-unavailable", unknown, "scope-unavailable")
        ok("未知 profile 零写（Default/Work 保留）",
           "b16=default" in (js("document.cookie", default_index) or "")
           and "b16=work" in (js("document.cookie", work_index2) or "")
           and history_has("", default_token, True))

        temp_profile = call("POST", "/profiles/add", {"name": temp_profile_name})
        temp_profile_id = temp_profile.get("id") or ""
        call("POST", "/profiles/remove", {"name": temp_profile_name})
        deleted_profile = call("POST", "/privacy/clear",
                               body_with_scope(f"profile:{temp_profile_id}",
                                               cookies=True, history=True))
        expect_error("已删除 profile 返回 scope-unavailable", deleted_profile,
                     "scope-unavailable", bool(temp_profile_id))
        ok("已删除 profile 零写（Default/Work 保留）",
           "b16=default" in (js("document.cookie", default_index) or "")
           and "b16=work" in (js("document.cookie", work_index2) or "")
           and history_has(work_name, work_token_p2, True))

        temp_container = seed_container(temp_container_name)
        temp_container_id = temp_container.get("containerId") or ""
        created_container_names.append(temp_container_name)
        call("POST", "/containers/remove", {"name": temp_container_name})
        deleted_container = call("POST", "/privacy/clear",
                                 body_with_scope(f"container:{temp_container_id}",
                                                 cookies=True, history=True))
        expect_error("已删除 container 返回 scope-unavailable", deleted_container,
                     "scope-unavailable", bool(temp_container_id))

        temp_web = call("POST", "/webapps/add",
                        {"url": seed_url("temp", tag), "name": temp_webapp_name,
                         "shareSession": False})
        temp_app_id = ((temp_web.get("app") or {}).get("id") or "")
        call("POST", "/webapps/delete", {"id": temp_app_id})
        deleted_web = call("POST", "/privacy/clear",
                           body_with_scope(f"webapp:{temp_app_id}",
                                           cookies=True, history=True))
        expect_error("已删除 webapp 返回 scope-unavailable", deleted_web,
                     "scope-unavailable", bool(temp_app_id))
        ok("已删除 scope 零写（Default/Work 数据与历史保留）",
           "b16=default" in (js("document.cookie", default_index) or "")
           and "b16=work" in (js("document.cookie", work_index2) or "")
           and history_has("", default_token, True)
           and history_has(work_name, work_token_p2, True))

        # ---- omitted scope defaults to active profile (not Default) ----
        probe_created = call("POST", "/profiles/add", {"name": active_probe_name})
        probe_id = probe_created.get("id") or ""
        switch_profile(active_probe_name)
        time.sleep(0.4)
        active_default = call("POST", "/privacy/clear",
                              {"cookies": False, "cache": False, "storage": False,
                               "history": True, "range": "allTime"})
        ok("省略 scope 默认 active profile（不会回落到 Default）",
           bool(probe_id) and active_default.get("ok") is True
           and str(active_default.get("scope") or "").lower() == f"profile:{probe_id}".lower()
           and active_default.get("scopeTitle") == active_probe_name
           and active_default.get("historyCleared") is True
           and active_default.get("historySkipped") is None,
           active_default)
        switch_profile("")
        time.sleep(0.4)
        call("POST", "/profiles/remove", {"name": active_probe_name})
        ok("省略 scope 的 active 清理不影响 Default/Work 数据与历史",
           "b16=default" in (js("document.cookie", default_index) or "")
           and "b16=work" in (js("document.cookie", work_index2) or "")
           and history_has("", default_token, True)
           and history_has(work_name, work_token_p2, True))

        # ---- default scope: only Default cleared, Work preserved ----
        default_clear = call("POST", "/privacy/clear",
                             {"scope": "default", "cookies": True, "cache": True,
                              "storage": True, "history": True, "range": "allTime"})
        ok("clear default 只清 Default 并返回完整回执",
           default_clear.get("ok") is True
           and default_clear.get("scope") == "default"
           and default_clear.get("scopeTitle") in ("Default", "默认", "預設")
           and default_clear.get("webDataCompleted") is True
           and default_clear.get("historyCleared") is True
           and default_clear.get("historySkipped") is None
           and default_clear.get("warnings") == []
           and int(default_clear.get("historyRemoved") or 0) >= 1
           and len(default_clear.get("types") or []) == 7,
           default_clear)
        time.sleep(0.8)
        default_after = clear_sentinel(default_index)
        ok("Default cookie/localStorage 已清",
           "b16=default" not in (default_after["cookie"] or "")
           and default_after["storage"] in (None, ""),
           default_after)
        ok("Default 历史已清", history_has("", default_token, False))
        work_preserved = clear_sentinel(work_index2)
        ok("清 Default 后 Work cookie/localStorage 保留",
           "b16=work" in (work_preserved["cookie"] or "")
           and work_preserved["storage"] == "work",
           work_preserved)
        ok("清 Default 后 Work 历史保留",
           history_has(work_name, work_token_p2, True))

        # ---- explicit legacy range + default scope omission => active scope ----
        switch_profile("")
        time.sleep(0.4)
        legacy = call("POST", "/privacy/clear",
                      {"range": "pastHour", "cookies": False, "cache": False,
                       "storage": False, "history": True})
        ok("省略 scope 默认 active scope（default）且接受旧 range 值",
           legacy.get("ok") is True
           and legacy.get("scope") == "default"
           and legacy.get("scopeTitle") in ("Default", "默认", "預設")
           and legacy.get("range") == "pastHour"
           and legacy.get("historyCleared") is True,
           legacy)

        # ---- concurrent calls -> clear-busy ----
        busy_seen = False
        busy_payload = None
        busy_created = seed_container(busy_container_name)
        busy_container_id = busy_created.get("containerId") or ""
        created_container_names.append(busy_container_name)
        if busy_container_id:
            busy_scope = f"container:{busy_container_id}"
            for attempt in range(3):
                barrier = threading.Barrier(10)
                responses = []
                lock = threading.Lock()

                def fire():
                    try:
                        barrier.wait(timeout=10)
                    except Exception:
                        pass
                    result = call("POST", "/privacy/clear",
                                  body_with_scope(busy_scope, cookies=True,
                                                  cache=True, storage=True,
                                                  history=False), timeout=40)
                    with lock:
                        responses.append(result)

                threads = [threading.Thread(target=fire) for _ in range(10)]
                for thread in threads:
                    thread.start()
                for thread in threads:
                    thread.join(timeout=45)
                busy = [r for r in responses
                        if r.get("ok") is False and r.get("code") == "clear-busy"]
                if busy:
                    busy_seen = True
                    busy_payload = busy[0]
                    ok("并发调用返回 clear-busy 错误形状",
                       busy_payload.get("error") == "Error: clear-busy",
                       busy_payload)
                    ok("并发调用其余要么成功要么 clear-busy",
                       all(r.get("ok") is True or r.get("code") == "clear-busy"
                           for r in responses),
                       responses[:3])
                    break
                time.sleep(0.2)
        if not busy_seen:
            ok("并发调用返回 clear-busy 错误形状", False,
               {"responses": "no overlapping call observed"})

        # ---- snapshot fixture ----
        snap = call("GET", "/panel/snapshot?name=browsingdataclear&w=760&h=600")
        snap_path = pathlib.Path(snap.get("path") or "")
        ok("browsingdataclear 离屏快照可拍",
           bool(snap.get("path")) and snap_path.is_file()
           and int(snap.get("width") or 0) > 0 and int(snap.get("height") or 0) > 0,
           snap)
        snapshot_fields_ok = True
        if "scope" in snap:
            snapshot_fields_ok = (
                str(snap.get("scope") or "").startswith("profile:")
                and snap.get("scopeTitle") == "Work profile"
                and snap.get("confirmationTitle") == "Clear Work profile"
                and "shared-session" in (snap.get("warnings") or [])
                and "web-data-timeout" in (snap.get("warnings") or [])
                and snap.get("historySkipped") == "not-applicable")
        weak_snap = bool(snap.get("path")) and snap_path.is_file()
        ok("browsingdataclear 快照无错误且固定 Scope/确认/警告字段一致",
           snap.get("error") is None and snapshot_fields_ok
           and (not weak_snap or snap_path.stat().st_size > 1000),
           snap)
    finally:
        try:
            call("POST", "/profiles/active", {"name": ""})
        except Exception:
            pass
        for app_id in created_app_ids:
            try:
                call("POST", "/webapps/delete", {"id": app_id})
            except Exception:
                pass
        if temp_app_id and temp_app_id not in created_app_ids:
            try:
                call("POST", "/webapps/delete", {"id": temp_app_id})
            except Exception:
                pass
        for pname in [work_name, active_probe_name]:
            try:
                call("POST", "/profiles/remove", {"name": pname})
            except Exception:
                pass
        for name in list(dict.fromkeys(created_container_names + [container_name,
                                                                   busy_container_name])):
            try:
                call("POST", "/containers/remove", {"name": name})
            except Exception:
                pass
        server.shutdown()
        server.server_close()

    passed = sum(1 for _, value in checks if value)
    print(f"\nBrowsing Data Clear 作用域 E2E：{passed}/{len(checks)} 通过")
    failed = [label for label, value in checks if not value]
    for label in failed:
        print("  -", label)
    return 0 if passed == len(checks) and len(checks) >= 18 else 1


if __name__ == "__main__":
    sys.exit(main())
