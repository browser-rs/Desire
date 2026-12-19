#!/usr/bin/env python3
"""定时任务配置版本历史与安全回滚 E2E（v0.9.43 W-15）。

经 /agent/tasks/create、budget、timezone、dependencies、chain、conditions、
webhook rotate/signing、enable、runs/seed 等现有路由制造多版本配置，验证：
快照不含 prompt/运行态/webhook 密钥、5 版裁剪、运行态/密钥保存不产版本、
detail/diff、缺 confirm/未知任务/未知条目/跨任务/名称冲突/图环拒绝且零改动、
确认恢复保留运行态与当前 webhook 密钥、清历史、删任务清历史、重启持久化、
损坏历史回退 + 夹具快照 taskconfighistory。只用封闭实例 loopback 桥，不联网。
清理只按脚本自己创建的任务名删除。
"""
import base64
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.parse
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from v0942_e2e_helpers import call, ok, require_hermetic, finish, snapshot_ok  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent


def task_file(data_dir):
    return pathlib.Path(data_dir) / "storage" / "agent-scheduled-tasks.json"


def history_file(data_dir):
    return pathlib.Path(data_dir) / "storage" / "agent.taskConfigHistory.json"


def read_task_ids(data_dir):
    path = task_file(data_dir)
    try:
        rows = json.loads(path.read_text(encoding="utf-8"))
    except Exception:
        return {}
    result = {}
    if isinstance(rows, list):
        for row in rows:
            if isinstance(row, dict) and row.get("name") and row.get("id"):
                result[str(row["name"])] = str(row["id"]).lower()
    return result


def wait_task_id(data_dir, name, timeout=10.0):
    deadline = time.time() + timeout
    while time.time() < deadline:
        ids = read_task_ids(data_dir)
        if name in ids:
            return ids[name]
        time.sleep(0.15)
    return None


def task_row(name):
    for row in call("GET", "/agent/tasks").get("tasks") or []:
        if isinstance(row, dict) and row.get("name") == name:
            return row
    return {}


def trigger_row(name):
    for row in call("GET", "/agent/tasks/triggers").get("triggers") or []:
        if isinstance(row, dict) and row.get("name") == name:
            return row
    return {}


def history(task_id, limit=None):
    path = f"/agent/tasks/config-history?id={urllib.parse.quote(str(task_id))}"
    if limit is not None:
        path += f"&limit={limit}"
    return call("GET", path)


def entry_ids(payload):
    return [row.get("id") for row in (payload.get("entries") or [])
            if isinstance(row, dict)]


def first_entry_id(payload):
    entries = payload.get("entries") or []
    if entries and isinstance(entries[0], dict):
        return entries[0].get("id")
    return None


def bridge_up(timeout=2):
    try:
        call("GET", "/state", timeout=timeout)
        return True
    except Exception:
        return False


def quit_and_wait():
    try:
        call("POST", "/app/quit", {}, timeout=10)
    except Exception:
        pass
    deadline = time.time() + 20
    while time.time() < deadline and bridge_up(1):
        time.sleep(0.3)
    return not bridge_up(1)


def launch_same(data_dir):
    try:
        subprocess.run([str(ROOT / "tools" / "launch-hermetic.sh"), data_dir],
                       check=True, capture_output=True)
    except Exception:
        return False
    deadline = time.time() + 40
    while time.time() < deadline:
        if bridge_up(1):
            time.sleep(1.0)
            return True
        time.sleep(0.4)
    return False


def main():
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    tag = uuid.uuid4().hex[:8]
    dep_name = f"w15-dep-{tag}"
    chain_a = f"w15-ch1-{tag}"
    chain_b = f"w15-ch2-{tag}"
    main_name = f"w15-main-{tag}"
    enable_name = f"w15-enable-{tag}"
    chain_task = f"w15-chain-{tag}"
    graph_a = f"w15-graph-a-{tag}"
    graph_b = f"w15-graph-b-{tag}"
    nc_old = f"w15-nc-old-{tag}"
    nc_new = f"w15-nc-new-{tag}"
    big_name = f"w15-big-{tag}"
    remove_name = f"w15-remove-{tag}"
    cleanup_names = {
        dep_name, chain_a, chain_b, main_name, enable_name, chain_task,
        graph_a, graph_b, nc_old, nc_new, big_name, remove_name,
    }
    main_prompt = f"W15 MAIN PROMPT {tag}"
    main_id = None
    nc_id = None
    work = None
    try:
        work = pathlib.Path(tempfile.mkdtemp(prefix="desire-w15-", dir=data_dir))
        # Helpers
        for name in (dep_name, chain_a, chain_b):
            created = call("POST", "/agent/tasks/create", {
                "name": name, "prompt": f"helper prompt {name}", "minutes": 30})
            ok(f"W-15 夹具：创建辅助任务 {name.split('-')[-1]}",
               created.get("ok") is True, created)
        dep_id = wait_task_id(data_dir, dep_name)
        ok("W-15 夹具：辅助任务 id 可读", bool(dep_id), dep_id)

        # Main task with webhook trigger (create + setTrigger => 2 versions).
        created_main = call("POST", "/agent/tasks/create", {
            "name": main_name, "prompt": main_prompt, "minutes": 30,
            "trigger": {"kind": "webhook", "requireTimestamp": True},
        })
        ok("W-15 创建主任务（webhook + requireTimestamp）",
           created_main.get("ok") is True, {"ok": created_main.get("ok")})
        create_secret = str(created_main.get("signingSecret") or "")
        main_id = wait_task_id(data_dir, main_name)
        ok("W-15 主任务 id 可读", bool(main_id), main_id)

        initial = history(main_id) if main_id else {}
        initial_entries = initial.get("entries") or []
        initial_ids = entry_ids(initial)
        target_id = None
        ok("W-15 初始捕获 create/change 两版且最新为 current",
           initial.get("ok") is True
           and len(initial_entries) >= 2
           and {"create", "change"}.issubset(
               {e.get("reason") for e in initial_entries if isinstance(e, dict)})
           and initial_entries[0].get("current") is True,
           {"ok": initial.get("ok"), "entries": [
               {"reason": e.get("reason"), "current": e.get("current")}
               for e in initial_entries if isinstance(e, dict)]})
        ok("W-15 列表不回显 prompt 正文或密钥",
           main_prompt not in json.dumps(initial)
           and (not create_secret or create_secret not in json.dumps(initial)),
           {"ok": initial.get("ok")})

        # Runtime / secret-only saves do not create versions.
        rotated = call("POST", "/agent/tasks/webhook/rotate", {"name": main_name})
        rotated_token = str(rotated.get("token") or "")
        ok("W-15 webhook token 轮换成功（非新版本）",
           rotated.get("ok") is True and bool(rotated_token))
        signing = call("POST", "/agent/tasks/webhook/signing", {
            "name": main_name, "action": "rotate", "graceHours": 24})
        rotated_secret = str(signing.get("signingSecret") or "")
        ok("W-15 signing 密钥轮换成功（带旧密钥宽限）",
           signing.get("ok") is True and bool(rotated_secret)
           and signing.get("signingRequired") is True)
        after_secret_saves = history(main_id)
        ok("W-15 仅密钥/运行态保存不产生新版本",
           entry_ids(after_secret_saves) == initial_ids,
           {"before": initial_ids, "after": entry_ids(after_secret_saves)})

        seed = call("POST", "/agent/tasks/runs/seed", {
            "name": main_name, "success": True, "status": "success",
            "output": "w15 seeded output"})
        seed_id = seed.get("id")
        ok("W-15 seed 运行记录成功且不产生新版本",
           bool(seed_id) and entry_ids(history(main_id)) == initial_ids, seed)

        pre_trigger = trigger_row(main_name)
        ok("W-15 恢复前 webhook 触发器含当前与旧密钥提示",
           pre_trigger.get("signingRequired") is True
           and bool(pre_trigger.get("signingSecretHint"))
           and bool(pre_trigger.get("previousSecretHint")),
           {k: pre_trigger.get(k) for k in
            ("signingRequired", "requireTimestamp", "signingSecretHint",
             "previousSecretHint")})

        # v3 target version: trigger conditions + exclude keyword.
        cond_set = call("POST", "/agent/tasks/conditions", {
            "name": main_name,
            "conditions": [{"path": "event", "op": "equals", "value": "deploy"}],
            "excludeKeywords": ["skipme"],
        })
        ok("W-15 设置触发条件生成目标版本", cond_set.get("ok") is True, cond_set)
        at_target = history(main_id)
        target_id = first_entry_id(at_target)
        ok("W-15 目标版本已记录且 current",
           bool(target_id) and (at_target.get("entries") or [{}])[0].get("current") is True,
           {"ids": entry_ids(at_target)})

        # Subsequent config changes (4 versions total after target => cap 5 keeps target).
        budget_set = call("POST", "/agent/tasks/budget",
                          {"name": main_name, "tokens": 12345})
        ok("W-15 修改日预算", budget_set.get("ok") is True, budget_set)
        tz_set = call("POST", "/agent/tasks/timezone",
                      {"name": main_name, "timeZone": "Asia/Shanghai"})
        ok("W-15 修改时区", tz_set.get("ok") is True, tz_set)
        deps_set = call("POST", "/agent/tasks/dependencies", {
            "name": main_name, "dependsOn": [dep_name]})
        ok("W-15 设置依赖", deps_set.get("ok") is True, deps_set)
        clear_conditions = call("POST", "/agent/tasks/conditions", {
            "name": main_name, "conditions": []})
        ok("W-15 清空触发条件（造成 trigger diff）",
           clear_conditions.get("ok") is True, clear_conditions)

        capped = history(main_id)
        capped_entries = capped.get("entries") or []
        remaining_ids = entry_ids(capped)
        ok("W-15 每任务最多保留 5 版且目标版本仍在",
           len(capped_entries) == 5 and target_id in remaining_ids
           and target_id == remaining_ids[-1]
           and initial_ids[-1] not in remaining_ids,
           {"count": len(capped_entries), "ids": remaining_ids,
            "target": target_id, "initial": initial_ids})

        # Sanity: history file has no webhook secrets/token.
        time.sleep(0.9)
        hpath = history_file(data_dir)
        htext = hpath.read_text(encoding="utf-8", errors="ignore") if hpath.is_file() else ""
        ok("W-15 历史文件不落 webhook 密钥/token",
           bool(htext) and "lastFiredAt" not in htext
           and "lastResult" not in htext and "lastSkipReason" not in htext
           and (not rotated_secret or rotated_secret not in htext)
           and (not create_secret or create_secret not in htext)
           and (not rotated_token or rotated_token not in htext),
           {"fileExists": bool(htext)})

        row = task_row(main_name)
        ok("W-15 修改后任务当前配置生效",
           row.get("dailyTokenBudget") == 12345
           and row.get("timeZone") == "Asia/Shanghai"
           and dep_name in (row.get("dependsOn") or [])
           and not ((row.get("trigger") or {}).get("conditions") or []),
           {"budget": row.get("dailyTokenBudget"),
            "timeZone": row.get("timeZone"),
            "dependsOn": row.get("dependsOn")})

        detail = call("GET", f"/agent/tasks/config-history/detail?id={main_id}"
                             f"&entryID={target_id}")
        diff = detail.get("diff") or {}
        config_summary = detail.get("config") or {}
        detail_text = json.dumps(detail)
        ok("W-15 详情返回摘要/diff 且不含正文与密钥",
           detail.get("ok") is True and detail.get("entryID") == target_id
           and detail.get("restoreAllowed") is True
           and "prompt" not in config_summary
           and main_prompt not in detail_text
           and (not rotated_secret or rotated_secret not in detail_text)
           and (not rotated_token or rotated_token not in detail_text),
           {"ok": detail.get("ok"), "keys": sorted(config_summary.keys())})
        changed = set(diff.get("changedFields") or [])
        ok("W-15 diff 字段/触发/依赖变化与 prompt 字符差",
           {"dailyTokenBudget", "timeZone", "dependsOn", "trigger"}.issubset(changed)
           and diff.get("promptCharDelta") == 0
           and diff.get("triggerChanged") is True
           and diff.get("dependenciesChanged") is True
           and diff.get("chainChanged") is False,
           diff)

        # Error paths: zero modifications.
        before_ids = entry_ids(history(main_id))
        missing_confirm = call("POST", "/agent/tasks/config-history/restore", {
            "id": main_id, "entryID": target_id})
        ok("W-15 恢复缺 confirm → confirm-required",
           missing_confirm.get("ok") is False
           and missing_confirm.get("code") == "confirm-required", missing_confirm)
        unknown_task = call("POST", "/agent/tasks/config-history/restore", {
            "id": str(uuid.uuid4()).upper(), "entryID": target_id, "confirm": True})
        ok("W-15 未知任务 → task-not-found",
           unknown_task.get("ok") is False
           and unknown_task.get("code") == "task-not-found", unknown_task)
        unknown_entry = call("POST", "/agent/tasks/config-history/restore", {
            "id": main_id, "entryID": str(uuid.uuid4()).upper(), "confirm": True})
        ok("W-15 未知条目 → revision-not-found",
           unknown_entry.get("ok") is False
           and unknown_entry.get("code") == "revision-not-found", unknown_entry)
        bad_id = call("GET", "/agent/tasks/config-history?id=not-a-uuid")
        ok("W-15 列表非法 id → invalid-input",
           bad_id.get("ok") is False and bad_id.get("code") == "invalid-input", bad_id)
        unknown_list = call("GET", f"/agent/tasks/config-history?id={uuid.uuid4()}")
        ok("W-15 列表未知任务 → task-not-found",
           unknown_list.get("ok") is False
           and unknown_list.get("code") == "task-not-found", unknown_list)
        bad_detail = call("GET", f"/agent/tasks/config-history/detail?id={main_id}")
        ok("W-15 详情缺 entryID → invalid-input",
           bad_detail.get("ok") is False
           and bad_detail.get("code") == "invalid-input", bad_detail)
        dep_entry = first_entry_id(history(dep_id)) if dep_id else None
        foreign_detail = call("GET", f"/agent/tasks/config-history/detail?id={main_id}"
                                     f"&entryID={dep_entry}")
        foreign_restore = call("POST", "/agent/tasks/config-history/restore", {
            "id": main_id, "entryID": dep_entry, "confirm": True})
        ok("W-15 跨任务条目 → invalid-revision",
           foreign_detail.get("ok") is False
           and foreign_detail.get("code") == "invalid-revision"
           and foreign_restore.get("ok") is False
           and foreign_restore.get("code") == "invalid-revision",
           (foreign_detail, foreign_restore))
        ok("W-15 拒绝路径零改动（版本/当前配置不变）",
           entry_ids(history(main_id)) == before_ids
           and task_row(main_name).get("dailyTokenBudget") == 12345
           and dep_name in (task_row(main_name).get("dependsOn") or []))

        # Successful restore.
        restored = call("POST", "/agent/tasks/config-history/restore", {
            "id": main_id, "entryID": target_id, "confirm": True})
        ok("W-15 恢复成功回执（保留 webhook 密钥、fields）",
           restored.get("ok") is True
           and str(restored.get("taskID") or "").lower() == main_id
           and restored.get("entryID") == target_id
           and isinstance(restored.get("restoredAt"), (int, float))
           and restored.get("webhookSecretPreserved") is True
           and restored.get("warnings") == []
           and {"dailyTokenBudget", "timeZone", "dependsOn", "trigger"}.issubset(
               set(restored.get("fields") or [])),
           restored)
        row = task_row(main_name)
        conds = (row.get("trigger") or {}).get("conditions") or []
        ok("W-15 恢复配置字段（预算/时区/依赖/触发条件清回旧版）",
           row.get("dailyTokenBudget") is None
           and row.get("timeZone") is None
           and not (row.get("dependsOn") or [])
           and any(c.get("path") == "event" and c.get("op") == "equals"
                   and c.get("value") == "deploy" for c in conds)
           and "skipme" in ((row.get("trigger") or {}).get("excludeKeywords") or [])
           and row.get("prompt") == main_prompt
           and row.get("enabled") is True,
           {"trigger": row.get("trigger"), "budget": row.get("dailyTokenBudget"),
            "timeZone": row.get("timeZone"), "dependsOn": row.get("dependsOn")})
        post_trigger = trigger_row(main_name)
        ok("W-15 恢复保留当前 webhook token/signing/previous 密钥",
           post_trigger.get("signingRequired") is True
           and post_trigger.get("signingSecretHint") == pre_trigger.get("signingSecretHint")
           and post_trigger.get("previousSecretHint") == pre_trigger.get("previousSecretHint")
           and post_trigger.get("webhookURL") == pre_trigger.get("webhookURL")
           and post_trigger.get("requireTimestamp") == pre_trigger.get("requireTimestamp"),
           {k: post_trigger.get(k) for k in
            ("signingRequired", "requireTimestamp", "signingSecretHint", "previousSecretHint")})
        runs = call("GET", f"/agent/tasks/runs?name={urllib.parse.quote(main_name)}"
                           f"&limit=100").get("runs") or []
        ok("W-15 恢复不改运行记录且新增 restore/before-restore 版本",
           any(r.get("id") == seed_id for r in runs)
           and (lambda es: "restore" in [e.get("reason") for e in es]
                and "before-restore" in [e.get("reason") for e in es]
                and len(es) <= 5 and es[0].get("reason") == "restore"
                and es[0].get("current") is True)(
                    history(main_id).get("entries") or []),
           history(main_id))

        # isEnabled restored from snapshot.
        en_created = call("POST", "/agent/tasks/create", {
            "name": enable_name, "prompt": f"enable prompt {tag}", "minutes": 30})
        en_id = wait_task_id(data_dir, enable_name)
        en_initial = history(en_id) if en_id else {}
        en_target = first_entry_id(en_initial)
        en_disabled = call("POST", "/agent/tasks/enable",
                           {"name": enable_name, "enabled": False})
        ok("W-15 禁用任务生成新版本",
           en_created.get("ok") is True and en_disabled.get("ok") is True
           and task_row(enable_name).get("enabled") is False,
           {"create": en_created.get("ok"), "disable": en_disabled})
        en_restored = call("POST", "/agent/tasks/config-history/restore", {
            "id": en_id, "entryID": en_target, "confirm": True})
        ok("W-15 恢复按快照还原启用状态",
           en_restored.get("ok") is True
           and task_row(enable_name).get("enabled") is True, en_restored)

        # Chain restore.
        ch_created = call("POST", "/agent/tasks/create", {
            "name": chain_task, "prompt": f"chain prompt {tag}", "minutes": 30})
        ch_id = wait_task_id(data_dir, chain_task)
        set1 = call("POST", "/agent/tasks/chain",
                    {"name": chain_task, "chainTo": chain_a})
        ch_target = first_entry_id(history(ch_id)) if ch_id else None
        set2 = call("POST", "/agent/tasks/chain",
                    {"name": chain_task, "chainTo": chain_b})
        ch_detail = call("GET", f"/agent/tasks/config-history/detail?id={ch_id}"
                               f"&entryID={ch_target}")
        ok("W-15 链变更 diff 与恢复链路",
           ch_created.get("ok") is True and set1.get("ok") is True
           and set2.get("ok") is True
           and (ch_detail.get("diff") or {}).get("chainChanged") is True
           and task_row(chain_task).get("chainTo") == chain_b,
           {"detail": ch_detail.get("diff")})
        ch_restored = call("POST", "/agent/tasks/config-history/restore", {
            "id": ch_id, "entryID": ch_target, "confirm": True})
        ok("W-15 恢复链回旧目标",
           ch_restored.get("ok") is True
           and task_row(chain_task).get("chainTo") == chain_a, ch_restored)

        # Invalid graph (chain cycle) rejected with zero change.
        call("POST", "/agent/tasks/create", {
            "name": graph_a, "prompt": f"graph a {tag}", "minutes": 30})
        call("POST", "/agent/tasks/create", {
            "name": graph_b, "prompt": f"graph b {tag}", "minutes": 30})
        ga_id = wait_task_id(data_dir, graph_a)
        call("POST", "/agent/tasks/chain", {"name": graph_a, "chainTo": graph_b})
        ga_target = first_entry_id(history(ga_id)) if ga_id else None
        call("POST", "/agent/tasks/chain", {"name": graph_a, "chainTo": ""})
        gb_chain = call("POST", "/agent/tasks/chain",
                        {"name": graph_b, "chainTo": graph_a})
        ga_ids_before = entry_ids(history(ga_id)) if ga_id else []
        ga_restore = call("POST", "/agent/tasks/config-history/restore", {
            "id": ga_id, "entryID": ga_target, "confirm": True})
        ok("W-15 恢复引入链环 → invalid-graph 且零改动",
           gb_chain.get("ok") is True
           and ga_restore.get("ok") is False
           and ga_restore.get("code") == "invalid-graph"
           and task_row(graph_a).get("chainTo") is None
           and task_row(graph_b).get("chainTo") == graph_a
           and entry_ids(history(ga_id)) == ga_ids_before,
           ga_restore)

        # >64KB prompt capture skipped without blocking the task save.
        big_prompt = "B" * (64 * 1024 + 100)
        big_created = call("POST", "/agent/tasks/create", {
            "name": big_name, "prompt": big_prompt, "minutes": 30})
        big_id = wait_task_id(data_dir, big_name)
        big_hist = history(big_id) if big_id else {}
        ok("W-15 超 64KB prompt 跳过捕获但不阻塞保存",
           big_created.get("ok") is True and bool(big_id)
           and big_hist.get("ok") is True and (big_hist.get("entries") or []) == [],
           {"create": big_created.get("ok"), "count": len(big_hist.get("entries") or [])})

        # Name conflict via backup rename of the same task id.
        nc_created = call("POST", "/agent/tasks/create", {
            "name": nc_old, "prompt": f"name conflict prompt {tag}", "minutes": 30})
        nc_id = wait_task_id(data_dir, nc_old)
        nc_target = first_entry_id(history(nc_id)) if nc_id else None
        backup_path = work / "w15-nc-backup.json"
        exported = call("POST", "/backup/export", {"path": str(backup_path)})
        changed_backup = False
        if exported.get("ok") is True and backup_path.is_file():
            try:
                backup = json.loads(backup_path.read_text(encoding="utf-8"))
                payloads = backup.get("payloads") or {}
                raw_schedules = base64.b64decode(payloads.get("schedules") or "")
                schedules = json.loads(raw_schedules.decode("utf-8"))
                for task in schedules.get("tasks") or []:
                    if isinstance(task, dict) and str(task.get("id", "")).lower() == str(nc_id).lower():
                        task["name"] = nc_new
                        changed_backup = True
                if changed_backup:
                    payloads["schedules"] = base64.b64encode(
                        json.dumps(schedules, separators=(",", ":"), sort_keys=True).encode("utf-8")
                    ).decode("ascii")
                    backup["payloads"] = payloads
                    backup_path.write_text(json.dumps(backup), encoding="utf-8")
            except Exception:
                changed_backup = False
        imported = {}
        if changed_backup:
            imported = call("POST", "/backup/import", {
                "path": str(backup_path), "mode": "replace", "domains": ["schedules"]})
        ok("W-15 夹具：备份改名同 id 任务",
           nc_created.get("ok") is True and bool(nc_id) and bool(nc_target)
           and changed_backup and imported.get("ok") is True
           and task_row(nc_new).get("name") == nc_new
           and not task_row(nc_old),
           {"export": exported.get("ok"), "changed": changed_backup,
            "imported": imported.get("ok")})
        conflict_created = call("POST", "/agent/tasks/create", {
            "name": nc_old, "prompt": f"conflicting task {tag}", "minutes": 30})
        nc_restore = call("POST", "/agent/tasks/config-history/restore", {
            "id": nc_id, "entryID": nc_target, "confirm": True})
        ok("W-15 恢复名称冲突 → name-conflict 且零改动",
           conflict_created.get("ok") is True
           and nc_restore.get("ok") is False
           and nc_restore.get("code") == "name-conflict"
           and task_row(nc_new).get("name") == nc_new
           and task_row(nc_old).get("name") == nc_old,
           nc_restore)

        # Remove task clears its history.
        rm_created = call("POST", "/agent/tasks/create", {
            "name": remove_name, "prompt": f"removable {tag}", "minutes": 30})
        rm_id = wait_task_id(data_dir, remove_name)
        ok("W-15 夹具：待删任务有历史",
           rm_created.get("ok") is True and bool(rm_id)
           and bool(history(rm_id).get("entries")))
        removed = call("POST", "/agent/tasks/remove", {"name": remove_name})
        gone = call("GET", f"/agent/tasks/config-history?id={rm_id}")
        ok("W-15 删除任务后历史不可再访问",
           removed.get("ok") is True and gone.get("ok") is False
           and gone.get("code") == "task-not-found", gone)
        deadline = time.time() + 5
        rm_in_file = True
        while time.time() < deadline:
            if hpath.is_file():
                rm_in_file = str(rm_id) in hpath.read_text(encoding="utf-8", errors="ignore").lower()
                if not rm_in_file:
                    break
            time.sleep(0.2)
        ok("W-15 删除任务后落盘历史被裁剪", not rm_in_file)

        # Clear history.
        clear_no = call("POST", "/agent/tasks/config-history/clear", {"id": dep_id})
        ok("W-15 清历史缺 confirm → confirm-required",
           clear_no.get("ok") is False and clear_no.get("code") == "confirm-required",
           clear_no)
        clear_unknown = call("POST", "/agent/tasks/config-history/clear", {
            "id": str(uuid.uuid4()), "confirm": True})
        ok("W-15 清未知任务 → task-not-found",
           clear_unknown.get("ok") is False
           and clear_unknown.get("code") == "task-not-found", clear_unknown)
        dep_before = task_row(dep_name)
        cleared = call("POST", "/agent/tasks/config-history/clear", {
            "id": dep_id, "confirm": True})
        dep_after = task_row(dep_name)
        ok("W-15 清历史仅删条目并保留任务配置",
           cleared.get("ok") is True and (cleared.get("removed") or 0) >= 1
           and (history(dep_id).get("entries") or []) == []
           and dep_after.get("name") == dep_before.get("name")
           and dep_after.get("prompt") == dep_before.get("prompt"),
           cleared)

        # Snapshot fixture.
        snap, png = snapshot_ok("taskconfighistory")
        ok("W-15 夹具快照 taskconfighistory PNG", png, snap)

        # Restart persistence.
        time.sleep(1.0)
        ok("W-15 旧实例退出（重启持久化）", quit_and_wait())
        ok("W-15 同 dataDir 重启桥就绪", launch_same(data_dir))
        main_row_after = task_row(main_name)
        main_hist_after = history(main_id)
        after_reasons = [e.get("reason") for e in
                         (main_hist_after.get("entries") or []) if isinstance(e, dict)]
        ok("W-15 重启后配置与历史保留",
           main_row_after.get("prompt") == main_prompt
           and main_row_after.get("dailyTokenBudget") is None
           and not (main_row_after.get("dependsOn") or [])
           and "restore" in after_reasons and "before-restore" in after_reasons
           and entry_ids(main_hist_after) != [],
           {"budget": main_row_after.get("dailyTokenBudget"),
            "reasons": after_reasons})

        # Corrupt history file fallback (restart needed to reload Store).
        ok("W-15 旧实例退出（损坏历史夹具）", quit_and_wait())
        hpath.parent.mkdir(parents=True, exist_ok=True)
        hpath.write_text("{not-valid-json", encoding="utf-8")
        ok("W-15 同 dataDir 重启桥就绪（损坏历史）", launch_same(data_dir))
        corrupt_list = history(main_id)
        ok("W-15 坏历史回退空列表 + 警告，任务不受影响",
           corrupt_list.get("ok") is True
           and (corrupt_list.get("entries") or []) == []
           and bool(corrupt_list.get("loadWarning"))
           and task_row(main_name).get("prompt") == main_prompt,
           {"ok": corrupt_list.get("ok"),
            "entries": len(corrupt_list.get("entries") or []),
            "warning": corrupt_list.get("loadWarning")})
    finally:
        try:
            for name in sorted(cleanup_names):
                try:
                    call("POST", "/agent/tasks/remove", {"name": name}, timeout=10)
                except Exception:
                    pass
        finally:
            if work is not None:
                shutil.rmtree(work, ignore_errors=True)
    return finish()


if __name__ == "__main__":
    sys.exit(main())
