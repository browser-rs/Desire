#!/usr/bin/env python3
"""Shared helpers for v0.9.42 targeted E2E scripts (hermetic bridge only)."""
import json
import pathlib
import sys
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append(bool(cond))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:1600]}"), flush=True)
    return bool(cond)


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(
        BASE + path, data=data, method=method,
        headers={"Content-Type": "application/json"} if data is not None else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def require_hermetic():
    if not guard_single_dev_instance():
        return None
    startup = call("GET", "/state").get("startup") or {}
    data_dir = instance_data_dir()
    if startup.get("prefs") != "isolated" or not data_dir:
        print("✗ 需要封闭实例（--dataDir）")
        return None
    return data_dir


def finish():
    passed = sum(1 for c in checks if c)
    print(f"\n{passed}/{len(checks)} checks passed")
    return 0 if checks and all(checks) else 1


def snapshot_ok(name):
    res = call("GET", f"/panel/snapshot?name={name}")
    path = res.get("path") or ""
    p = pathlib.Path(path)
    blob = p.read_bytes() if p.is_file() else b""
    return res, blob.startswith(b"\x89PNG\r\n\x1a\n") and len(blob) > 1000
