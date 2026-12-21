#!/usr/bin/env python3
"""P-18 实验决策证据快照与本地历史 E2E（v0.9.47）。

种子 2 个实验 + 多帖（就绪/未就绪）→ 记录决策冻结证据 → 列表/详情 →
追加帖子后旧快照不变 → 第二次决策 previousDecision 正确 → 同决策不新增 →
未就绪 confirm-required 零写入 → 错误码 → 篡改历史文件警告/跳过 →
快照 promotionexperimenthistory → 清理并恢复实例。不占前台。
"""
import json
import pathlib
import sys
import time
import urllib.error
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import (guard_single_dev_instance, instance_data_dir, dev_bundle,
                       quit_dev_instance, launch_dev_instance)  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
REF_EPOCH = 978307200.0
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:500]}"), flush=True)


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


def new_id():
    return str(uuid.uuid4()).upper()


def load_list(path, key=None):
    if not path.exists():
        return []
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except Exception:
        return []
    if isinstance(data, dict) and key:
        data = data.get(key, [])
    return data if isinstance(data, list) else []


def seed_post(post_id, variant, views, published=True):
    ref = time.time() - REF_EPOCH
    row = {
        "id": post_id, "platform": "X", "title": f"P18 post {post_id[-4:]}",
        "body": "seed", "status": "published" if published else "draft",
        "variantLabel": variant, "createdAt": ref - 600, "updatedAt": ref - 500,
    }
    if published:
        row["publishedAt"] = ref - 550
    if views is not None:
        row["metrics"] = {"views": views, "likes": 3, "comments": 1,
                          "collectedAt": ref - 100}
    return row


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    data_dir = instance_data_dir()
    if startup.get("prefs") != "isolated" or not data_dir:
        print("✗ 需要封闭实例")
        return 2
    storage = pathlib.Path(data_dir) / "storage"
    storage.mkdir(parents=True, exist_ok=True)
    exp_path = storage / "promotion.experiments.json"
    post_path = storage / "promotion.posts.json"
    history_dir = pathlib.Path(data_dir) / "promotion" / "experimentDecisionHistory"
    original_exps = load_list(exp_path)
    original_posts = load_list(post_path)
    bundle = dev_bundle()
    tag = uuid.uuid4().hex[:5]
    exp_ready, exp_small = new_id(), new_id()
    post_ids = [new_id() for _ in range(6)]
    new_post_id = None
    restarted = False
    try:
        if not quit_dev_instance(timeout=25):
            print("✗ 无法退出封闭实例")
            return 1
        ref = time.time() - REF_EPOCH
        exp_ready_row = {
            "id": exp_ready, "title": f"P18 Ready {tag}", "hypothesis": "Short titles lift views",
            "metric": "views", "variants": ["A", "B"], "plannedSamples": 1,
            "startedAt": ref - 900, "decision": "running", "notes": "seed",
            "createdAt": ref - 900, "updatedAt": ref - 800,
        }
        exp_small_row = {
            "id": exp_small, "title": f"P18 Small {tag}", "hypothesis": "Not enough",
            "metric": "views", "variants": ["C", "D"], "plannedSamples": 2,
            "startedAt": ref - 900, "decision": "running", "notes": "seed",
            "createdAt": ref - 900, "updatedAt": ref - 800,
        }
        exp_path.write_text(json.dumps(original_exps + [exp_ready_row, exp_small_row]),
                            encoding="utf-8")
        posts = [
            seed_post(post_ids[0], "A", 120), seed_post(post_ids[1], "A", 90),
            seed_post(post_ids[2], "B", 80), seed_post(post_ids[3], "B", 70),
            seed_post(post_ids[4], "C", 50), seed_post(post_ids[5], "D", 40),
            seed_post(new_id(), "A", 200, published=False),
        ]
        post_path.write_text(json.dumps(original_posts + posts), encoding="utf-8")
        ok("P-18 重启封闭实例", bool(bundle) and launch_dev_instance(bundle, data_dir, wait=35))
        restarted = True

        r = call("POST", "/promotion/experiment/decision",
                 {"experimentID": exp_ready, "decision": "adopted"})
        snapshot_id = r.get("snapshotID")
        ok("P-18 就绪实验无需 confirm 记录决策", r.get("ok") is True
           and r.get("recorded") is True and r.get("decision") == "adopted"
           and r.get("previousDecision") == "running"
           and bool(snapshot_id), r)
        ok("P-18 endedAt 非空", r.get("endedAt") is not None, r.get("endedAt"))
        listed = call("GET", f"/promotion/experiment/decisions?experimentID={exp_ready}")
        entries = listed.get("entries") or []
        ok("P-18 本地历史列表", listed.get("ok") is True and listed.get("count") == 1
           and entries and entries[0].get("id") == snapshot_id
           and entries[0].get("decision") == "adopted", listed)
        detail = call("GET", f"/promotion/experiment/decisions/detail?experimentID={exp_ready}&entryID={snapshot_id}")
        snap = detail.get("snapshot") or {}
        samples = snap.get("samples") or []
        ok("P-18 冻结证据详情", detail.get("ok") is True and snap.get("isReady") is True
           and snap.get("leader") == "A" and len(samples) == 4
           and len(snap.get("contentSHA256") or "") == 64
           and snap.get("metric") == "views"
           and sorted(s.get("value") for s in samples) == [70, 80, 90, 120], snap)
        frozen_hash = snap.get("contentSHA256")

        added = call("POST", "/promotion/post", {
            "platform": "X", "title": f"P18 added {tag}", "body": "new",
            "status": "published", "variant": "A"})
        # find added post id via export? response may include id; fetch via /promotion/post returns id
        new_post_id = added.get("id") or added.get("post", {}).get("id")
        if not new_post_id:
            rows = load_list(post_path)
            if not quit_dev_instance(timeout=10):
                pass
        detail2 = call("GET", f"/promotion/experiment/decisions/detail?experimentID={exp_ready}&entryID={snapshot_id}")
        snap2 = detail2.get("snapshot") or {}
        ok("P-18 追加帖子/指标后旧快照不变", snap2.get("contentSHA256") == frozen_hash
           and len(snap2.get("samples") or []) == 4, snap2.get("contentSHA256"))

        second = call("POST", "/promotion/experiment/decision",
                      {"experimentID": exp_ready, "decision": "inconclusive"})
        ok("P-18 第二次决策链路", second.get("ok") is True
           and second.get("recorded") is True
           and second.get("previousDecision") == "adopted", second)
        listed2 = call("GET", f"/promotion/experiment/decisions?experimentID={exp_ready}")
        entries2 = listed2.get("entries") or []
        ok("P-18 历史累积 newest first", listed2.get("count") == 2
           and entries2[0].get("decision") == "inconclusive"
           and entries2[0].get("previousDecision") == "adopted", entries2)
        same = call("POST", "/promotion/experiment/decision",
                    {"experimentID": exp_ready, "decision": "inconclusive"})
        ok("P-18 同决策不新增", same.get("ok") is True and same.get("recorded") is False
           and same.get("same") is True, same)
        listed3 = call("GET", f"/promotion/experiment/decisions?experimentID={exp_ready}")
        ok("P-18 同决策后条数不变", listed3.get("count") == 2, listed3.get("count"))

        # reopening -> running -> endedAt null
        reopen = call("POST", "/promotion/experiment/decision",
                      {"experimentID": exp_ready, "decision": "running"})
        ok("P-18 重开 running endedAt 为空", reopen.get("ok") is True
           and reopen.get("recorded") is True and reopen.get("endedAt") is None, reopen)

        no_confirm = call("POST", "/promotion/experiment/decision",
                          {"experimentID": exp_small, "decision": "adopted"})
        ok("P-18 未就绪需 confirm", no_confirm.get("ok") is False
           and no_confirm.get("code") == "confirm-required"
           and no_confirm.get("confirmRequired") is True, no_confirm)
        empty_small = call("GET", f"/promotion/experiment/decisions?experimentID={exp_small}")
        ok("P-18 confirm-required 零写入", empty_small.get("count") == 0, empty_small)
        confirmed = call("POST", "/promotion/experiment/decision",
                         {"experimentID": exp_small, "decision": "adopted", "confirm": True,
                          "note": "  forced  "})
        ok("P-18 confirm 记录未就绪决策", confirmed.get("ok") is True
           and confirmed.get("recorded") is True, confirmed)
        small_detail = call("GET", f"/promotion/experiment/decisions/detail?experimentID={exp_small}&entryID={confirmed.get('snapshotID')}")
        ssnap = small_detail.get("snapshot") or {}
        ok("P-18 未就绪快照标记与备注", ssnap.get("isReady") is False
           and ssnap.get("note") == "forced", ssnap)

        bad_exp = call("POST", "/promotion/experiment/decision",
                       {"experimentID": new_id(), "decision": "adopted"})
        ok("P-18 experiment-not-found", bad_exp.get("ok") is False
           and bad_exp.get("code") == "experiment-not-found", bad_exp)
        bad_decision = call("POST", "/promotion/experiment/decision",
                            {"experimentID": exp_ready, "decision": "nope"})
        ok("P-18 invalid-input", bad_decision.get("ok") is False
           and bad_decision.get("code") == "invalid-input", bad_decision)

        # tamper history file
        hist_file = history_dir / f"{exp_ready}.json"
        if not hist_file.exists():
            candidates = list(history_dir.glob("*.json"))
            hit = next((p for p in candidates if p.name.lower() == f"{exp_ready.lower()}.json"), None)
            if hit:
                hist_file = hit
        ok("P-18 历史文件存在", hist_file.is_file(), list(history_dir.glob("*")))
        if hist_file.is_file():
            original_hist = hist_file.read_text(encoding="utf-8")
            obj = json.loads(original_hist)
            obj.setdefault("entries", []).append({"bogus": True})
            hist_file.write_text(json.dumps(obj), encoding="utf-8")
            tampered = call("GET", f"/promotion/experiment/decisions?experimentID={exp_ready}")
            ok("P-18 坏条目宽容跳过+warning", tampered.get("ok") is True
               and tampered.get("count") == 3
               and "invalid-entries-skipped" in (tampered.get("warning") or ""), tampered)
            obj2 = json.loads(original_hist)
            target_id = obj2["entries"][1]["id"]
            obj2["entries"][1]["decision"] = "rejected"
            hist_file.write_text(json.dumps(obj2), encoding="utf-8")
            bad_entry = call("GET", f"/promotion/experiment/decisions/detail?experimentID={exp_ready}&entryID={target_id}")
            ok("P-18 篡改快照被检出/拒绝", bad_entry.get("ok") is False
               and bad_entry.get("code") in ("entry-not-found", "invalid-entry"), bad_entry)
            # restore clean history before cleanup (not required but tidy)
            hist_file.write_text(original_hist, encoding="utf-8")

        snap_img = call("GET", "/panel/snapshot?name=promotionexperimenthistory", timeout=60)
        ok("P-18 promotionexperimenthistory 快照", snap_img.get("path")
           and pathlib.Path(snap_img.get("path", "")).is_file()
           and snap_img.get("width", 0) >= 720 and snap_img.get("height", 0) >= 540, snap_img)
        passed = sum(1 for _, cond in checks if cond)
        print(f"\npromotion-experiment-decisions E2E: {passed}/{len(checks)} passed")
        return 0 if passed == len(checks) else 1
    finally:
        try:
            if quit_dev_instance(timeout=15):
                exp_path.write_text(json.dumps(original_exps), encoding="utf-8")
                post_path.write_text(json.dumps(original_posts), encoding="utf-8")
                for eid in (exp_ready, exp_small):
                    for name in (f"{eid}.json", f"{eid.lower()}.json"):
                        try:
                            (history_dir / name).unlink()
                        except FileNotFoundError:
                            pass
                if bundle:
                    launch_dev_instance(bundle, data_dir, wait=30)
        except Exception:
            pass


if __name__ == "__main__":
    sys.exit(main())
