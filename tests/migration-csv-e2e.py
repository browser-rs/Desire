#!/usr/bin/env python3
"""迁移 CSV E2E（v0.9.15 ①-1）：地址档案/支付卡导入，不联网。

覆盖：
  1) 合法 CSV 导入并可在现有列表读回；
  2) 非法 Luhn/过期/重复/CVV 列按计数跳过，CVV 不落盘；
  3) 桥响应不含完整卡号；
  4) 只清理本脚本导入的条目。

用法：python3 tests/migration-csv-e2e.py
"""

import json
import pathlib
import shutil
import sys
import tempfile
import urllib.request
import time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []
TAG = f"Migration-{int(time.time())}"
added_card_ids = []
added_profile_ids = []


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


def profile_ids():
    profiles = call("GET", "/autofill/profiles").get("saved") or []
    return {p.get("id") for p in profiles if p.get("id")}


def main() -> int:
    guard_single_dev_instance()
    data_dir = instance_data_dir()
    if not data_dir:
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-migration-"))
    cards = folder / "cards.csv"
    addresses = folder / "addresses.csv"
    cards.write_text(
        "Number,Cardholder,Expiry,CVV,Label\n"
        "4242424242424242,Ada Lovelace,12/30,123,Migration\n"
        "4242424242424241,Grace Hopper,12/30,456,Bad Luhn\n"
        "4111111111111111,Alan Turing,01/20,789,Expired\n"
        "4242424242424242,Ada Lovelace,12/30,123,Duplicate\n",
        encoding="utf-8")
    addresses.write_text(
        "Label,First Name,Last Name,Email,Address,City,Zip,Country\n"
        f"{TAG} Home,Ada,Lovelace,ada@example.com,1 Engine Way,London,SW1A 1AA,UK\n"
        f"{TAG} Bad,Grace,Hopper,bad-email,2 Compiler Rd,Arlington,22201,US\n",
        encoding="utf-8")
    before_cards = {c.get("id") for c in call("GET", "/payment-cards").get("cards") or []}
    before_profiles = profile_ids()
    try:
        report = call("POST", "/payment-cards/import-csv", {"path": str(cards)})
        ok("支付卡导入成功", report.get("ok") is True, report)
        ok("支付卡计数", report.get("added") == 1 and report.get("duplicates") == 1
           and report.get("ignoredCVV") == 1, report)
        ok("支付卡响应不含完整卡号", "4242424242424242" not in json.dumps(report))
        cards_now = call("GET", "/payment-cards").get("cards") or []
        added = [c for c in cards_now if c.get("id") not in before_cards]
        added_card_ids.extend(c["id"] for c in added)
        ok("支付卡列表读回", any(c.get("last4") == "4242" and c.get("label") == "Migration"
                                for c in added), added)

        profiles = call("POST", "/autofill/import-csv", {"path": str(addresses)})
        ok("地址导入成功", profiles.get("ok") is True and profiles.get("added") == 1, profiles)
        ok("地址非法行跳过", profiles.get("skipped") == 1, profiles)
        after_profiles = profile_ids()
        added_profiles = [p for p in after_profiles - before_profiles if p]
        added_profile_ids.extend(added_profiles)
        listed = call("GET", "/autofill/profiles").get("saved") or []
        ok("地址列表读回", any(p.get("label") == f"{TAG} Home" for p in listed), listed)
    finally:
        for card_id in added_card_ids:
            try:
                call("POST", "/payment-cards/delete", {"id": card_id})
            except OSError:
                pass
        for profile_id in added_profile_ids:
            try:
                call("POST", "/autofill/delete", {"id": profile_id})
            except OSError:
                pass
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\n迁移 CSV E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
