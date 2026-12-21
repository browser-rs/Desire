#!/usr/bin/env python3
"""desire CLI E2E（v0.9.47 B-21）。

封闭实例 + Debug bundle helper：离线命令（open/search/internal）、status/tabs/
navigate、opt-in local control（0700/0600、token rotate、disable 清理）、
install-cli 软链接冲突/force。不触碰 /Applications；不依赖前台。
用法：python3 tests/desire-cli-e2e.py
"""
import http.server
import json
import os
import pathlib
import shutil
import socket
import stat
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import dev_bundle, guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []

PAGE_ONE = b"<!doctype html><html><head><meta charset='utf-8'><title>CLI Fixture One</title></head><body><h1>one</h1></body></html>"
PAGE_TWO = b"<!doctype html><html><head><meta charset='utf-8'><title>CLI Fixture Two</title></head><body><h1>two</h1></body></html>"
PAGE_THREE = b"<!doctype html><html><head><meta charset='utf-8'><title>CLI Offline Open</title></head><body><h1>three</h1></body></html>"


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:600]}"), flush=True)


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


class FixtureHandler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        body = PAGE_ONE
        if self.path.startswith("/two"):
            body = PAGE_TWO
        elif self.path.startswith("/three"):
            body = PAGE_THREE
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def run_cli(cli, data_dir, args, timeout=20):
    cmd = [str(cli), "--data-dir", data_dir] + list(args)
    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    parsed = None
    if "--json" in args:
        text = proc.stdout.strip() or proc.stderr.strip()
        try:
            parsed = json.loads(text.splitlines()[-1]) if text else None
        except Exception:
            parsed = None
    return proc.returncode, parsed, proc.stdout, proc.stderr


def wait_for(predicate, timeout=8):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            if predicate(call("GET", "/state")):
                return True
        except Exception:
            pass
        time.sleep(0.2)
    return False


def raw_socket_request(sock_path, payload):
    client = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    client.settimeout(3)
    try:
        client.connect(sock_path)
        client.sendall(json.dumps(payload).encode() + b"\n")
        chunks = []
        while True:
            data = client.recv(4096)
            if not data:
                break
            chunks.append(data)
            if b"\n" in data:
                break
        raw = b"".join(chunks).decode().strip()
        return json.loads(raw) if raw else {}
    finally:
        client.close()


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    data_dir = instance_data_dir()
    if startup.get("prefs") != "isolated" or not data_dir:
        print("✗ 需要封闭实例（--dataDir / isolated prefs）")
        return 2
    bundle = dev_bundle()
    if not bundle or "/Applications/" in bundle:
        print(f"✗ 目标不是开发构建：{bundle}")
        return 2
    cli = pathlib.Path(bundle) / "Contents/Helpers/desire"
    if not cli.is_file() or not os.access(cli, os.X_OK):
        print(f"✗ 缺少 CLI helper：{cli}")
        return 1
    ok("B-21 helper 位于 Debug bundle", "/DerivedData/" in str(cli) or "/private/tmp/" in str(cli) or "/tmp/" in str(cli), str(cli))

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), FixtureHandler)
    port = server.server_address[1]
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    temp_root = pathlib.Path(tempfile.mkdtemp(prefix="desire-cli-e2e-"))
    token_path = pathlib.Path(data_dir) / "cli"
    try:
        # --help / version / default disabled state
        proc = subprocess.run([str(cli), "--help"], capture_output=True, text=True, timeout=10)
        ok("B-21 --help 无需 app 即可用", proc.returncode == 0 and "desire open" in proc.stdout)
        code, parsed, out, err = run_cli(cli, data_dir, ["version", "--json"])
        ok("B-21 version --json", code == 0 and parsed and parsed.get("ok") is True
           and parsed.get("appVersion") and parsed.get("bundleID", "").startswith("me.siwi.Desire"), out + err)
        code, parsed, out, err = run_cli(cli, data_dir, ["status", "--json"])
        ok("B-21 默认 status disabled", code == 0 and parsed
           and (parsed.get("control") or {}).get("state") == "disabled", out + err)
        code, parsed, out, err = run_cli(cli, data_dir, ["tabs", "--json"])
        ok("B-21 控制关闭时 tabs exit 4", code == 4 and parsed
           and parsed.get("code") == "control-disabled", f"{code} {out} {err}")

        # enable via bridge (isolated prefs only)
        enabled = call("POST", "/cli/control", {"enabled": True})
        ok("B-21 桥开启本地控制", enabled.get("ok") is True and enabled.get("enabled") is True
           and enabled.get("running") is True, enabled)
        ok("B-21 桥不返回 token", "token" not in enabled and "tokenValue" not in enabled, enabled)
        token_file = pathlib.Path(enabled.get("tokenPath") or "")
        sock_path = pathlib.Path(enabled.get("socketPath") or "")
        ok("B-21 token/socket 0755/0600 权限", token_file.is_file() and sock_path.exists()
           and stat.S_IMODE(token_file.stat().st_mode) == 0o600
           and stat.S_IMODE(sock_path.stat().st_mode) == 0o600
           and stat.S_IMODE(sock_path.parent.stat().st_mode) == 0o700,
           f"{token_file} {sock_path}")
        token_value = token_file.read_text(encoding="utf-8").strip() if token_file.is_file() else ""

        # create fixture tab via bridge
        call("POST", "/navigate", {"url": f"http://127.0.0.1:{port}/one"})
        ok("B-21 fixture 页就绪", wait_for(lambda st: any(f":{port}/one" in (t.get("url") or "")
                                                        for t in st.get("tabs") or [])), call("GET", "/state"))

        code, status, out, err = run_cli(cli, data_dir, ["status", "--json"])
        ok("B-21 status ready", code == 0 and status and (status.get("control") or {}).get("state") == "ready", out + err)
        code, tabs, out, err = run_cli(cli, data_dir, ["tabs", "--json"])
        rows = [t for w in (tabs or {}).get("windows", []) for t in w.get("tabs", [])]
        fixture = next((t for t in rows if f":{port}/one" in (t.get("url") or "")), None)
        state_tabs = call("GET", "/state").get("tabs") or []
        ok("B-21 tabs 与 /state 一致且含 fixture", code == 0 and tabs and tabs.get("ok") is True
           and len(rows) >= len(state_tabs) and fixture is not None, f"{code} {out} {err}")

        # navigate by tab id
        if fixture:
            code, nav, out, err = run_cli(cli, data_dir, [
                "navigate", f"http://127.0.0.1:{port}/two", "--tab", fixture["id"], "--json"])
            ok("B-21 navigate --tab 成功", code == 0 and nav and nav.get("ok") is True
               and nav.get("tabID") == fixture["id"], out + err)
            ok("B-21 navigate 后页面更新", wait_for(
                lambda st: any(f":{port}/two" in (t.get("url") or "")
                               for t in st.get("tabs") or [])), call("GET", "/state"))
        code, parsed, out, err = run_cli(cli, data_dir, ["navigate", f"http://127.0.0.1:{port}/two",
                                                         "--tab", str(uuid.uuid4()), "--json"])
        ok("B-21 navigate 不存在 tab exit 5", code == 5 and parsed and parsed.get("code") == "tab-not-found", f"{code} {out} {err}")
        code, parsed, _, _ = run_cli(cli, data_dir, ["navigate", "", "--json"])
        ok("B-21 navigate 空 URL usage exit 2", code == 2 and parsed and parsed.get("code") == "usage", f"{code} {parsed}")

        # rotate token: old token rejected, CLI uses new token
        old_token = token_value
        rotated = call("POST", "/cli/control", {"rotate": True})
        new_token = token_file.read_text(encoding="utf-8").strip()
        ok("B-21 rotate token 换新", rotated.get("ok") is True and new_token and new_token != old_token)
        bad = raw_socket_request(str(sock_path), {"v": 1, "token": old_token, "command": "status"})
        ok("B-21 旧 token 被拒绝", bad.get("ok") is False and bad.get("code") == "unauthorized", repr(bad))
        good = raw_socket_request(str(sock_path), {"v": 1, "token": new_token, "command": "status"})
        ok("B-21 新 token 可用", good.get("ok") is True and good.get("windows", 0) >= 1, good)
        code, tabs2, _, _ = run_cli(cli, data_dir, ["tabs", "--json"])
        ok("B-21 rotate 后 CLI 仍可用", code == 0 and tabs2 and tabs2.get("ok") is True)

        # offline commands target the running Debug instance
        before = len(call("GET", "/state").get("tabs") or [])
        code, internal, out, err = run_cli(cli, data_dir, ["internal", "apidebug", "--json"])
        ok("B-21 offline internal 投递", code == 0 and internal and internal.get("ok") is True, out + err)
        ok("B-21 internal 打开 apidebug 新标签", wait_for(
            lambda st: len(st.get("tabs") or []) > before
            and any((t.get("internalPage") or "") == "apidebug" for t in st.get("tabs") or [])),
            call("GET", "/state"))
        before = len(call("GET", "/state").get("tabs") or [])
        code, opened, out, err = run_cli(cli, data_dir, ["open", f"http://127.0.0.1:{port}/three", "--json"])
        ok("B-21 offline open 投递", code == 0 and opened and opened.get("ok") is True, out + err)
        ok("B-21 open 打开新标签", wait_for(
            lambda st: len(st.get("tabs") or []) > before
            and any(f":{port}/three" in (t.get("url") or "") for t in st.get("tabs") or [])),
            call("GET", "/state"))
        before = len(call("GET", "/state").get("tabs") or [])
        query = "desire cli fixture"
        code, searched, out, err = run_cli(cli, data_dir, ["search", query, "--json"])
        ok("B-21 offline search 投递", code == 0 and searched and searched.get("ok") is True, out + err)
        ok("B-21 search 打开新标签", wait_for(
            lambda st: len(st.get("tabs") or []) > before
            and any(("desire" in urllib.parse.unquote(t.get("url") or "").lower()
                     or "cli" in urllib.parse.unquote(t.get("url") or "").lower())
                    for t in (st.get("tabs") or [])[before:])),
            call("GET", "/state"))

        # install-cli in temp dir only
        home = temp_root / "home"
        home.mkdir()
        code, inst, out, err = run_cli(cli, data_dir, ["install-cli", "--dir", str(home), "--json"])
        link = home / "desire"
        ok("B-21 install-cli 创建软链接", code == 0 and inst and inst.get("ok") is True
           and link.is_symlink(), out + err)
        code, inst2, out, err = run_cli(cli, data_dir, ["install-cli", "--dir", str(home), "--json"])
        ok("B-21 install-cli 幂等", code == 0 and inst2 and inst2.get("ok") is True, out + err)
        conflict = home / "desire"
        conflict.unlink()
        conflict.write_text("not a symlink\n")
        code, parsed, out, err = run_cli(cli, data_dir, ["install-cli", "--dir", str(home), "--json"])
        ok("B-21 install-cli 冲突 exit 5", code == 5 and parsed and parsed.get("code") == "install-conflict", f"{code} {out} {err}")
        code, parsed, out, err = run_cli(cli, data_dir, ["install-cli", "--dir", str(home), "--force", "--json"])
        ok("B-21 install-cli --force 替换", code == 0 and conflict.is_symlink(), out + err)

        # disable cleans socket/token
        disabled = call("POST", "/cli/control", {"enabled": False})
        ok("B-21 关闭控制清理 socket/token", disabled.get("ok") is True
           and not token_file.exists() and not sock_path.exists(), disabled)
        code, parsed, out, err = run_cli(cli, data_dir, ["tabs", "--json"])
        ok("B-21 关闭后 tabs exit 4", code == 4 and parsed and parsed.get("code") == "control-disabled", f"{code} {out} {err}")

        passed = sum(1 for _, cond in checks if cond)
        print(f"\ndesire-cli E2E: {passed}/{len(checks)} passed")
        return 0 if passed == len(checks) else 1
    finally:
        try:
            call("POST", "/cli/control", {"enabled": False})
        except Exception:
            pass
        server.shutdown()
        server.server_close()
        shutil.rmtree(temp_root, ignore_errors=True)
        # cleanup test-created tabs by URL marker where possible; leave instance data cleanup to runner
        try:
            st = call("GET", "/state")
            for t in st.get("tabs") or []:
                if f":{port}/" in (t.get("url") or ""):
                    call("POST", "/close-tab", {"index": t.get("index")})
        except Exception:
            pass


if __name__ == "__main__":
    sys.exit(main())
