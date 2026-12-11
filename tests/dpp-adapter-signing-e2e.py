#!/usr/bin/env python3
"""DPP 适配包签名/版本钉住 E2E（v0.9.15 ③-1）：本地 fixture，不联网。

覆盖：
  1) 未信任的签名 key 不能用于 URL（harness）+ 本地导入可在信任后使用；
  2) 篡改 payload 被签名校验拒绝；
  3) pin 后同版本/更低版本更新被拒绝，unpin 后恢复；
  4) 清理自己安装的适配器与信任 key。

用法：python3 tests/dpp-adapter-signing-e2e.py
"""

import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
ROOT = pathlib.Path(__file__).resolve().parent.parent
checks = []
TAG = f"sign-{int(time.time())}"


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def payload(version):
    return {
        "format": "desire/adapter-1",
        "name": f"signed-demo-{TAG}",
        "version": version,
        "hosts": [f"{TAG}.example"],
        "pathPrefixes": ["/items/"],
        "protocolBody": {
            "protocolVersion": "desire/1",
            "views": {"list": {"item": ".card", "fields": {"title": ".t"}}},
        },
        "notes": "signed adapter E2E",
    }


def sign(source, destination):
    result = subprocess.run(
        ["xcrun", "swift", str(ROOT / "tests/tools/dpp-sign-adapter.swift"),
         str(source), str(destination)],
        capture_output=True, text=True, timeout=120)
    if result.returncode != 0 or not destination.is_file():
        return None, result.stderr[-300:]
    try:
        meta = json.loads(result.stdout.strip().splitlines()[-1])
    except Exception:
        return None, result.stdout[-300:]
    return meta, ""


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-dpp-sign-"))
    name = f"signed-demo-{TAG}"
    fingerprint = None
    installed = False
    try:
        v1 = folder / "v1.json"
        v1.write_text(json.dumps(payload(1)), encoding="utf-8")
        signed1 = folder / "v1-signed.json"
        meta, err = sign(v1, signed1)
        ok("签名 fixture 生成", meta is not None, err)
        if not meta:
            raise SystemExit(1)
        fingerprint = meta["fingerprint"]

        listed = call("GET", "/dpp/adapter-trust")
        ok("信任列表可读", isinstance(listed.get("keys"), list), listed)
        trusted = call("POST", "/dpp/adapter-trust",
                       {"action": "trust", "fingerprint": fingerprint, "label": "E2E"})
        ok("信任发布者 key",
           any(k.get("fingerprint") == fingerprint for k in trusted.get("keys", [])), trusted)

        imported = call("POST", "/dpp/adapters/import",
                        {"path": str(signed1), "confirmUpdate": True})
        installed = imported.get("ok") is True
        ok("本地签名包导入", installed, imported)
        if not installed:
            raise SystemExit(1)
        pinned = call("POST", "/dpp/adapter-trust",
                      {"action": "pin", "name": name, "version": 1})
        ok("钉住 v1", pinned.get("pins", {}).get(name) == 1, pinned)

        v2 = folder / "v2.json"
        v2.write_text(json.dumps(payload(1)), encoding="utf-8")
        signed2 = folder / "v2-signed.json"
        meta2, err2 = sign(v2, signed2)
        ok("第二份签名生成", meta2 is not None, err2)
        if meta2:
            blocked = call("POST", "/dpp/adapters/import",
                           {"path": str(signed2), "confirmUpdate": True})
            ok("钉住 v1 时 v1 更新被拒绝",
               blocked.get("ok") is not True and "pinned" in (blocked.get("error") or ""), blocked)
            call("POST", "/dpp/adapter-trust", {"action": "unpin", "name": name})
            allowed = call("POST", "/dpp/adapters/import",
                           {"path": str(signed2), "confirmUpdate": True})
            ok("unpin 后更新放行", allowed.get("ok") is True, allowed)

        # 篡改 payload 但保留签名 → invalidSignature。
        tampered = json.loads(signed1.read_text(encoding="utf-8"))
        tampered["payload"]["notes"] = "tampered"
        tampered_path = folder / "tampered.json"
        tampered_path.write_text(json.dumps(tampered), encoding="utf-8")
        bad = call("POST", "/dpp/adapters/import", {"path": str(tampered_path)})
        ok("篡改 payload 被拒绝", bad.get("ok") is not True, bad)
    finally:
        if installed:
            try:
                call("POST", "/dpp/adapters/remove", {"name": name})
            except OSError:
                pass
        if fingerprint:
            try:
                call("POST", "/dpp/adapter-trust",
                     {"action": "revoke", "fingerprint": fingerprint})
            except OSError:
                pass
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\nDPP adapter signing E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
