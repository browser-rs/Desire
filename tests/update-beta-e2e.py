#!/usr/bin/env python3
"""更新 beta 渠道 E2E（v0.9.9 件 R1）。

假 release feed → stable 忽略 prerelease；beta 看到 beta.2（单 release 与列表两种
feed）；切回 stable 不再提示；渠道偏好跨重启保留；非法渠道拒绝。

前置：封闭实例在跑（run-targeted 默认起）；测试会 quit/重启同一实例。
用法：python3 tests/update-beta-e2e.py
（或 bash tests/run-targeted.sh update-beta）
"""

import json
import pathlib
import subprocess
import sys
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import e2e_guard as guard  # noqa: E402

BASE = guard.BASE
checks = []
MODE = {"value": "beta"}
INSTALLED = "0.9.9"
BETA_TAG = "v99.0.0-beta.2"


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def wait_until(fn, timeout=25):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            value = fn()
            if value:
                return value
        except Exception:
            pass
        time.sleep(0.25)
    return None


def release(tag, prerelease=True, draft=False):
    return {"tag_name": tag, "prerelease": prerelease, "draft": draft,
            "html_url": f"https://example.invalid/{tag}", "assets": []}


class Feed(BaseHTTPRequestHandler):
    def do_GET(self):
        mode = MODE["value"]
        if mode == "list":
            payload = [
                release(BETA_TAG.replace("beta.2", "beta.1")),
                release(BETA_TAG),
                release("v99.0.0-beta.9", draft=True),
                release("v98.0.0", prerelease=False),
            ]
        elif mode == "beta":
            payload = release(BETA_TAG)
        else:
            payload = release(BETA_TAG, prerelease=False)
        body = json.dumps(payload).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def set_pref(key, value):
    subprocess.run(["defaults", "write", "me.siwi.Desire.automation", key,
                    "-string", value], check=False, capture_output=True)


def delete_pref(key):
    subprocess.run(["defaults", "delete", "me.siwi.Desire.automation", key],
                   check=False, capture_output=True)


def update_state():
    return call("GET", "/update")


def checked(tag=None, channel=None):
    wanted = tag or BETA_TAG

    def probe():
        state = update_state()
        if not state or state.get("checking") or state.get("latestTag") != wanted:
            return None
        if channel and state.get("channel") != channel:
            return None
        return state
    return wait_until(probe)


def main() -> int:
    global INSTALLED
    if not guard.guard_single_dev_instance():
        return 2
    data_dir = guard.instance_data_dir()
    bundle = guard.dev_bundle()
    if not data_dir or not bundle:
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    server = ThreadingHTTPServer(("127.0.0.1", 0), Feed)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    url = f"http://127.0.0.1:{server.server_address[1]}/feed"
    try:
        initial = update_state()
        INSTALLED = initial.get("installed") or INSTALLED
        # 用一个比已装版本高一档的 beta 标签（beta.1 < beta.2 < 同版正式）。
        major = int(INSTALLED.split(".")[0]) + 1
        global BETA_TAG
        BETA_TAG = f"v{major}.0.0-beta.2"

        ok("退出旧实例", guard.quit_dev_instance())
        set_pref("update.apiURL", url)
        set_pref("update.seenTag", BETA_TAG)
        delete_pref("update.channel")
        relaunched = guard.launch_dev_instance(bundle, data_dir)
        ok("带假 feed 重启", bool(relaunched), relaunched)
        if not relaunched:
            return 1

        ok("默认渠道 stable", update_state().get("channel") == "stable",
           update_state())
        MODE["value"] = "beta"
        call("POST", "/update/check", {})
        state = checked()
        ok("stable 忽略 prerelease",
           state is not None and state.get("updateAvailable") is False
           and state.get("lastCheckChannel") == "stable", state)

        switched = call("POST", "/update/channel", {"channel": "beta"})
        state = checked(channel="beta")
        ok("切 beta 并立即检查",
           switched.get("ok") is True and switched.get("channel") == "beta"
           and state is not None and state.get("updateAvailable") is True
           and state.get("availableTag") == BETA_TAG
           and state.get("betaAvailable") is True, state)
        ok("beta 渠道回报 lastCheckChannel",
           state is not None and state.get("lastCheckChannel") == "beta", state)

        MODE["value"] = "list"
        call("POST", "/update/check", {})
        listed = checked(channel="beta")
        ok("beta 数组 feed 选最高的非 draft prerelease",
           listed is not None and listed.get("availableTag") == BETA_TAG,
           listed)

        MODE["value"] = "beta"
        call("POST", "/update/channel", {"channel": "stable"})
        stable = checked(channel="stable")
        ok("切回 stable 不再提示 beta",
           stable is not None and stable.get("updateAvailable") is False
           and stable.get("channel") == "stable", stable)

        bad = call("POST", "/update/channel", {"channel": "nightly"})
        ok("非法渠道拒绝", bad.get("ok") is not True, bad)

        call("POST", "/update/channel", {"channel": "beta"})
        checked(channel="beta")
        ok("渠道偏好跨重启保留",
           guard.quit_dev_instance()
           and bool(guard.launch_dev_instance(bundle, data_dir))
           and update_state().get("channel") == "beta",
           update_state().get("channel"))
    finally:
        try:
            call("POST", "/update/channel", {"channel": "stable"})
        except Exception:
            pass
        server.shutdown()
        server.server_close()
        for key in ("update.apiURL", "update.seenTag"):
            delete_pref(key)

    failed = [name for name, good in checks if not good]
    print(f"\n更新 beta 渠道 E2E：{len(checks)-len(failed)}/{len(checks)} 通过")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
