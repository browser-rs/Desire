#!/usr/bin/env python3
"""工作流配置版本历史与安全回滚 E2E（v0.9.44 W-16）。

经 /workflow/template、/workflow/edit、/workflow/webhook、/backup/export|import
等既有路由制造配置版本，验证：创建记录 create、变更前捕获/哈希去重、仅运行记录
与 token/签名轮换不产版本、diff 字段顺序/步骤位置/输入/输入名/webhook 标志且不含
步骤值、confirm/未知工作流/未知条目/跨工作流/名称冲突/非法步骤拒绝且零改动、
恢复保留 id/createdAt/当前 webhook 密钥与运行记录、缺密钥警告并禁用、
5 版裁剪、256KB 超限跳过不阻塞保存、敏感步骤值不落历史、删除清历史、清历史、
重启持久化、损坏历史回退 + 夹具快照 workflowconfighistory。只用封闭实例
loopback 桥，不联网。清理只按脚本自己创建的 workflow id 删除。
"""
import base64
import hashlib
import http.server
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import urllib.parse
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from v0942_e2e_helpers import call, ok, require_hermetic, finish, snapshot_ok  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent
CREATED_IDS = []

PAGE = """<!doctype html><html><head><meta charset="utf-8"><title>W16 Workflow</title></head>
<body><button id="more">Load more</button><input id="out"><div id="done">idle</div>
<script>
document.getElementById('more').addEventListener('click', function () {
  document.getElementById('done').textContent = 'loaded';
});
</script></body></html>"""


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        payload = PAGE.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(payload)


def history_file(data_dir):
    return pathlib.Path(data_dir) / "storage" / "agent.workflowConfigHistory.json"


def step(kind, **extra):
    row = {"kind": kind, "selectors": [], "sensitive": False}
    row.update(extra)
    return row


def history(wf_id, limit=None):
    query = {"id": str(wf_id)}
    if limit is not None:
        query["limit"] = str(limit)
    return call("GET", "/workflows/config-history?" + urllib.parse.urlencode(query))


def detail(wf_id, entry_id):
    query = urllib.parse.urlencode({"id": str(wf_id), "entryID": str(entry_id)})
    return call("GET", "/workflows/config-history/detail?" + query)


def restore(wf_id, entry_id, confirm=True):
    body = {"id": str(wf_id), "entryID": str(entry_id)}
    if confirm is not None:
        body["confirm"] = confirm
    return call("POST", "/workflows/config-history/restore", body)


def clear_history(wf_id, confirm=True):
    body = {"id": str(wf_id)}
    if confirm is not None:
        body["confirm"] = confirm
    return call("POST", "/workflows/config-history/clear", body)


def entry_ids(payload):
    return [row.get("id") for row in (payload.get("entries") or [])
            if isinstance(row, dict)]


def is_error(payload, code):
    return (payload.get("ok") is False
            and payload.get("code") == code
            and payload.get("error") == f"Error: {code}")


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


def workflow_row(wf_id):
    for row in call("GET", "/workflow/list").get("workflows") or []:
        if isinstance(row, dict) and str(row.get("id", "")).lower() == str(wf_id).lower():
            return row
    return {}


def webhook_status(wf_id):
    return call("GET", f"/workflow/webhook?id={urllib.parse.quote(str(wf_id))}")


def wait_url(wf_id, timeout=6.0):
    deadline = time.time() + timeout
    last = {}
    while time.time() < deadline:
        last = webhook_status(wf_id)
        if last.get("url"):
            return last
        time.sleep(0.15)
    return last


def url_token(url):
    return url.rsplit("/", 1)[-1] if "/workflow-hook/" in url else ""


def swift_config_hash(config_dict):
    """Swift JSONEncoder(.sortedKeys/.withoutEscapingSlashes) canonical JSON 的 SHA-256。"""
    raw = json.dumps(config_dict, sort_keys=True, separators=(",", ":"),
                     ensure_ascii=False)
    return hashlib.sha256(raw.encode("utf-8")).hexdigest()


def main():
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    tag = uuid.uuid4().hex[:8]
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    base = f"http://127.0.0.1:{server.server_address[1]}"
    threading.Thread(target=server.serve_forever, daemon=True).start()
    work = None

    def create_workflow(path="/main"):
        res = call("POST", "/workflow/template",
                   {"template": "load-more", "url": f"{base}{path}"})
        row = res.get("workflow") or {}
        wf_id = str(row.get("id") or "")
        if wf_id:
            CREATED_IDS.append(wf_id)
        return res, wf_id, str(row.get("name") or "")

    def delete_workflow(wf_id):
        try:
            call("POST", "/workflow/delete", {"id": wf_id}, timeout=20)
        except Exception:
            pass

    try:
        work = pathlib.Path(tempfile.mkdtemp(prefix="desire-w16-", dir=data_dir))
        cp = history_file(data_dir)

        # ---------------- 创建 → create 版本 ----------------
        res, main_id, main_name = create_workflow("/main")
        ok("W-16 夹具：模板创建工作流", res.get("ok") is True and bool(main_id), res)
        h0 = history(main_id)
        e0 = h0.get("entries") or []
        create_entry_id = e0[0].get("id") if e0 else None
        ok("W-16 创建后记录 create 版本且 current=true",
           h0.get("ok") is True and len(e0) == 1
           and e0[0].get("reason") == "create"
           and e0[0].get("current") is True
           and e0[0].get("stepCount") == 1
           and e0[0].get("name") == main_name,
           e0)
        ok("W-16 列表摘要字段齐全（id/capturedAt/reason/name/host/stepCount/configHash/current）",
           bool(e0) and all(k in e0[0] for k in (
               "id", "capturedAt", "capturedAtISO", "reason", "name", "host",
               "stepCount", "summary", "configHash", "current"))
           and isinstance(h0.get("current"), dict)
           and h0["current"].get("stepCount") == 1,
           h0)

        # 种子运行：验证运行记录不变且不产配置版本。
        seed = call("POST", "/workflow/run-offscreen", {"id": main_id}, timeout=90)
        seed_run_id = str(seed.get("runId") or "")
        runs0 = call("GET", f"/workflow/runs?id={main_id}").get("runs") or []
        ok("W-16 seed 运行记录成功且不产配置版本",
           seed.get("ok") is True and bool(seed_run_id)
           and any(r.get("id") == seed_run_id for r in runs0)
           and entry_ids(history(main_id)) == entry_ids(h0),
           seed)

        # ---------------- 编辑 1：replace 三步 → 捕获前移去重 ----------------
        step_value_sentinel = f"W16_STEP_VALUE_{tag}"
        step_value_sentinel2 = f"W16_STEP_VALUE_2_{tag}"
        flow = [
            step("navigate", url=f"{base}/main"),
            step("input", selectors=["#out"], value=step_value_sentinel, note="type"),
            step("click", selectors=["text:Load more", "#more"], note="click"),
        ]
        edit1 = call("POST", "/workflow/edit",
                     {"id": main_id, "op": "replace", "steps": flow})
        row = workflow_row(main_id)
        ok("W-16 编辑步骤成功（3 步）",
           edit1.get("ok") is True and row.get("steps") == 3, edit1)
        h1 = history(main_id)
        ok("W-16 首次变更同 hash 去重（仍 1 版，current=false）",
           entry_ids(h1) == entry_ids(h0)
           and (h1.get("entries") or [{}])[0].get("current") is False,
           h1)
        d1 = detail(main_id, create_entry_id)
        diff1 = d1.get("diff") or {}
        ok("W-16 详情 diff：changedFields=[steps]、步数变化/变化步位置类型、不含步骤值",
           d1.get("ok") is True
           and diff1.get("changedFields") == ["steps"]
           and diff1.get("stepCountBefore") == 1
           and diff1.get("stepCountAfter") == 3
           and diff1.get("changedStepCount") == 3
           and diff1.get("changedStepIndices") == [0, 1, 2]
           and len(diff1.get("changedSteps") or []) == 3
           and (diff1.get("changedSteps") or [{}])[0].get("beforeKind") == "click"
           and (diff1.get("changedSteps") or [{}])[0].get("afterKind") == "navigate"
           and step_value_sentinel not in json.dumps(d1)
           and step_value_sentinel not in json.dumps(h1)
           and d1.get("current") is False
           and d1.get("restoreAllowed") is True,
           {"diff": diff1, "ok": d1.get("ok")})

        # ---------------- 编辑 2：改值 → 捕获旧配置成第 2 版 ----------------
        input_step_id = next((s.get("id") for s in row.get("stepDetails") or []
                              if s.get("kind") == "input"), None)
        edit2 = call("POST", "/workflow/edit",
                     {"id": main_id, "op": "update", "step": input_step_id,
                      "value": step_value_sentinel2})
        h2 = history(main_id)
        e2 = h2.get("entries") or []
        ok("W-16 第二次编辑前捕获旧配置为新版本（reason=change, stepCount=3）",
           edit2.get("ok") is True and len(e2) == 2
           and e2[0].get("reason") == "change"
           and e2[0].get("stepCount") == 3
           and e2[1].get("id") == create_entry_id
           and e2[0].get("id") != create_entry_id,
           e2)
        change1_id = e2[0].get("id")

        # ---------------- 编辑 3：输入声明 → diff inputs ----------------
        edit3 = call("POST", "/workflow/edit",
                     {"id": main_id, "op": "inputs",
                      "inputs": [{"name": "order", "required": True},
                                 {"name": "note"}]})
        h3 = history(main_id)
        ok("W-16 输入声明编辑前捕获第三版",
           edit3.get("ok") is True and len(h3.get("entries") or []) == 3
           and (h3.get("entries") or [{}])[0].get("reason") == "change",
           h3)
        d3 = detail(main_id, create_entry_id)
        diff3 = d3.get("diff") or {}
        ok("W-16 diff：changedFields 固定顺序 [steps,inputs]、inputsAdded 仅名称、无值",
           diff3.get("changedFields") == ["steps", "inputs"]
           and diff3.get("inputsAdded") == ["order", "note"]
           and diff3.get("inputsRemoved") == []
           and diff3.get("inputsEdited") == []
           and step_value_sentinel not in json.dumps(d3)
           and step_value_sentinel2 not in json.dumps(d3)
           and "secretRef" not in json.dumps(d3),
           diff3)

        # ---------------- Webhook 启用 / token 轮换 / set+rotate 签名 ----------------
        enable = call("POST", "/workflow/webhook", {"id": main_id, "enabled": True})
        status1 = wait_url(main_id)
        url1 = status1.get("url") or ""
        token1 = url_token(url1)
        ok("W-16 启用 webhook 成功并返回本地 URL",
           enable.get("ok") is True and enable.get("enabled") is True and bool(token1),
           enable)
        h4 = history(main_id)
        ids4 = entry_ids(h4)
        ok("W-16 启用 webhook 前捕获新版本（4 版）",
           len(ids4) == 4 and (h4.get("entries") or [{}])[0].get("reason") == "change",
           h4)

        rot_token = call("POST", "/workflow/webhook", {"id": main_id, "rotate": True})
        status2 = wait_url(main_id)
        token2 = url_token(status2.get("url") or "")
        ok("W-16 仅轮换 webhook token 不产生配置版本",
           rot_token.get("ok") is True and bool(token2) and token2 != token1
           and entry_ids(history(main_id)) == ids4,
           {"rotate": rot_token.get("ok"), "tokenChanged": token2 != token1,
            "ids": entry_ids(history(main_id)), "before": ids4})

        secret_sentinel = "a" * 64
        set_signing = call("POST", "/workflow/webhook",
                           {"id": main_id, "action": "set", "secret": secret_sentinel})
        status3 = webhook_status(main_id)
        ok("W-16 set 签名密钥成功（只回显指纹、不返回明文）",
           set_signing.get("ok") is True
           and status3.get("signingEnabled") is True
           and status3.get("authMode") == "signature"
           and bool(status3.get("secretHint"))
           and secret_sentinel not in json.dumps(set_signing)
           and secret_sentinel not in json.dumps(status3),
           {"setOk": set_signing.get("ok"), "status": status3})
        h5 = history(main_id)
        ids5 = entry_ids(h5)
        ok("W-16 signing 开关变更前捕获新版本（5 版）",
           len(ids5) == 5 and (h5.get("entries") or [{}])[0].get("reason") == "change",
           h5)

        rotate_signing = call("POST", "/workflow/webhook",
                              {"id": main_id, "action": "rotate", "graceHours": 24})
        rotated_secret = str(rotate_signing.get("secret") or "")
        status4 = webhook_status(main_id)
        ok("W-16 仅轮换 signing 密钥不产生配置版本",
           rotate_signing.get("ok") is True and bool(rotated_secret)
           and rotate_signing.get("generatedSecret") is True
           and status4.get("signingEnabled") is True
           and bool(status4.get("previousSecretHint"))
           and status4.get("secretHint") != status3.get("secretHint")
           and entry_ids(history(main_id)) == ids5,
           {"ok": rotate_signing.get("ok"), "status": status4,
            "ids": entry_ids(history(main_id)), "before": ids5})

        # 编辑 4：捕获已签名配置（第 6 条触发 5 版裁剪）
        edit4 = call("POST", "/workflow/edit",
                     {"id": main_id, "op": "update", "step": input_step_id,
                      "note": "after-sign"})
        h6 = history(main_id)
        e6 = h6.get("entries") or []
        ids6 = entry_ids(h6)
        ok("W-16 捕获已签名版本并裁剪到每工作流 5 版",
           edit4.get("ok") is True and len(e6) == 5
           and e6[0].get("reason") == "change"
           and create_entry_id not in ids6
           and len(set(ids6)) == 5,
           {"count": len(e6), "ids": ids6})
        target_id = e6[0].get("id")

        # 历史文件安全检查
        time.sleep(0.25)
        hpath = history_file(data_dir)
        htext = hpath.read_text(encoding="utf-8", errors="ignore") if hpath.is_file() else ""
        ok("W-16 历史文件存在且不含 token/签名密钥/secretRef/previousSecretExpiresAt/运行态",
           bool(htext) and main_id.lower() in htext.lower()
           and token1 not in htext and token2 not in htext
           and secret_sentinel not in htext and rotated_secret not in htext
           and '"secretRef"' not in htext and "previousSecretExpiresAt" not in htext
           and '"token"' not in htext
           and "isRecording" not in htext and "pendingSteps" not in htext
           and '"runs"' not in htext and "createdAt" not in htext
           and "updatedAt" not in htext,
           {"fileExists": bool(htext), "bytes": len(htext)})
        ok("W-16 历史文件不落 webhook 签名明文/步骤敏感值字段",
           rotated_secret not in htext and secret_sentinel not in htext
           and "secretState" not in htext)

        # 详情目标版本：仅步骤 note 变化、保留密钥预览
        dtarget = detail(main_id, target_id)
        dtarget_diff = dtarget.get("diff") or {}
        ok("W-16 目标版本详情：diff=[steps]、webhookSecretPreserved=true、无密钥/步骤值",
           dtarget.get("ok") is True and dtarget.get("restoreAllowed") is True
           and dtarget_diff.get("changedFields") == ["steps"]
           and dtarget_diff.get("changedStepCount") == 1
           and dtarget.get("webhookSecretPreserved") is True
           and dtarget.get("warnings") == []
           and token1 not in json.dumps(dtarget)
           and token2 not in json.dumps(dtarget)
           and secret_sentinel not in json.dumps(dtarget)
           and rotated_secret not in json.dumps(dtarget)
           and step_value_sentinel2 not in json.dumps(dtarget)
           and "secretRef" not in json.dumps(dtarget),
           {"diff": dtarget_diff, "warnings": dtarget.get("warnings")})

        # 旧版本详情：webhook 标志 diff
        dold = detail(main_id, change1_id)
        dold_diff = dold.get("diff") or {}
        flags_old = {row.get("field"): row for row in (dold_diff.get("webhookFlagChanges") or [])}
        ok("W-16 旧版本 diff：steps/inputs/webhook 顺序与 webhook 标志变化",
           dold.get("ok") is True
           and dold_diff.get("changedFields") == ["steps", "inputs", "webhook"]
           and dold_diff.get("inputsAdded") == ["order", "note"]
           and dold_diff.get("webhookChanged") is True
           and [r.get("field") for r in (dold_diff.get("webhookFlagChanges") or [])]
               == ["enabled", "signingEnabled", "requireTimestamp"]
           and flags_old.get("enabled", {}).get("before") is False
           and flags_old.get("enabled", {}).get("after") is True
           and flags_old.get("signingEnabled", {}).get("before") is None
           and flags_old.get("signingEnabled", {}).get("after") is True
           and step_value_sentinel2 not in json.dumps(dold)
           and token2 not in json.dumps(dold)
           and secret_sentinel not in json.dumps(dold),
           dold_diff)

        # ---------------- 辅助工作流：跨工作流 / 清历史 / 删历史 ----------------
        _, helper_id, _ = create_workflow("/helper")
        helper_hist = history(helper_id)
        helper_entry = (helper_hist.get("entries") or [{}])[0].get("id")
        ok("W-16 夹具：辅助工作流有历史",
           bool(helper_id) and bool(helper_entry), helper_hist)

        before_ids = entry_ids(history(main_id))
        before_row_main = json.dumps(workflow_row(main_id), sort_keys=True)
        missing_confirm = restore(main_id, target_id, confirm=None)
        ok("W-16 恢复缺 confirm → confirm-required",
           is_error(missing_confirm, "confirm-required"), missing_confirm)
        clear_confirm = clear_history(main_id, confirm=None)
        ok("W-16 清历史缺 confirm → confirm-required",
           is_error(clear_confirm, "confirm-required"), clear_confirm)
        bad_list_id = call("GET", "/workflows/config-history?id=not-a-uuid")
        ok("W-16 列表非法 id → invalid-input",
           is_error(bad_list_id, "invalid-input"), bad_list_id)
        unknown_wf = str(uuid.uuid4()).upper()
        unknown_list = history(unknown_wf)
        unknown_restore = restore(unknown_wf, target_id)
        ok("W-16 未知工作流 → workflow-not-found",
           is_error(unknown_list, "workflow-not-found")
           and is_error(unknown_restore, "workflow-not-found"),
           (unknown_list, unknown_restore))
        unknown_entry = str(uuid.uuid4()).upper()
        unknown_detail = detail(main_id, unknown_entry)
        unknown_restore_entry = restore(main_id, unknown_entry)
        ok("W-16 未知条目 → snapshot-not-found",
           is_error(unknown_detail, "snapshot-not-found")
           and is_error(unknown_restore_entry, "snapshot-not-found"),
           (unknown_detail, unknown_restore_entry))
        missing_entry_query = call("GET", f"/workflows/config-history/detail?id={main_id}")
        ok("W-16 详情缺 entryID → invalid-input",
           is_error(missing_entry_query, "invalid-input"), missing_entry_query)
        cross_detail = detail(main_id, helper_entry)
        cross_restore = restore(main_id, helper_entry)
        ok("W-16 跨工作流条目 → invalid-snapshot",
           is_error(cross_detail, "invalid-snapshot")
           and is_error(cross_restore, "invalid-snapshot"),
           (cross_detail, cross_restore))
        ok("W-16 拒绝路径零改动（历史/当前工作流不变）",
           entry_ids(history(main_id)) == before_ids
           and json.dumps(workflow_row(main_id), sort_keys=True) == before_row_main)
        bad_limit = call("GET", f"/workflows/config-history?id={main_id}&limit=0")
        bad_confirm_type = call("POST", "/workflows/config-history/restore",
                                {"id": main_id, "entryID": target_id,
                                 "confirm": "yes"})
        ok("W-16 limit=0 / 非布尔 confirm 拒绝（invalid-input / confirm-required）",
           is_error(bad_limit, "invalid-input")
           and is_error(bad_confirm_type, "confirm-required"),
           (bad_limit, bad_confirm_type))

        # 清历史保留工作流
        clear_no = clear_history(helper_id, confirm=None)
        helper_before = json.dumps(workflow_row(helper_id), sort_keys=True)
        clear_yes = clear_history(helper_id, confirm=True)
        ok("W-16 清历史缺 confirm → confirm-required，确认后仅删条目保留工作流",
           is_error(clear_no, "confirm-required")
           and clear_yes.get("ok") is True
           and (clear_yes.get("removed") or 0) >= 1
           and (history(helper_id).get("entries") or []) == []
           and json.dumps(workflow_row(helper_id), sort_keys=True) == helper_before,
           clear_yes)
        clear_again = clear_history(helper_id, confirm=True)
        ok("W-16 空历史再清 → removed=0", clear_again.get("ok") is True
           and clear_again.get("removed") == 0, clear_again)
        delete_workflow(helper_id)

        # 删除工作流清历史
        _, rm_id, _ = create_workflow("/remove")
        rm_hist = history(rm_id)
        ok("W-16 夹具：待删工作流有历史",
           bool(rm_id) and bool(rm_hist.get("entries")), rm_hist)
        deleted = call("POST", "/workflow/delete", {"id": rm_id})
        gone = history(rm_id)
        time.sleep(0.2)
        rm_text = hpath.read_text(encoding="utf-8", errors="ignore") if hpath.is_file() else ""
        ok("W-16 删除工作流清历史且不可再访问",
           deleted.get("ok") is True and is_error(gone, "workflow-not-found")
           and rm_id.lower() not in rm_text.lower() and not workflow_row(rm_id),
           {"deleted": deleted, "gone": gone})

        # ---------------- 5 版上限 ----------------
        _, cap_id, _ = create_workflow("/cap")
        cap_row = workflow_row(cap_id)
        cap_step_id = (cap_row.get("stepDetails") or [{}])[0].get("id")
        cap_create_hist = history(cap_id)
        cap_create_id = (cap_create_hist.get("entries") or [{}])[0].get("id")
        cap_edit_ok = True
        for index in range(1, 7):
            cap_res = call("POST", "/workflow/edit",
                           {"id": cap_id, "op": "update", "step": cap_step_id,
                            "note": f"cap-{tag}-{index}"})
            cap_edit_ok = cap_edit_ok and cap_res.get("ok") is True
        cap_hist = history(cap_id)
        cap_ids = entry_ids(cap_hist)
        ok("W-16 每工作流最多保留 5 版（6 次编辑后裁剪最旧 create）",
           cap_edit_ok and len(cap_ids) == 5
           and len(set(cap_ids)) == 5
           and cap_create_id not in cap_ids
           and all(e.get("reason") == "change" for e in (cap_hist.get("entries") or [])),
           {"count": len(cap_ids), "create": cap_create_id, "ids": cap_ids})

        # ---------------- 超 256KB 跳过捕获但不阻塞保存 ----------------
        _, big_id, _ = create_workflow("/big")
        big_row = workflow_row(big_id)
        big_step_id = (big_row.get("stepDetails") or [{}])[0].get("id")
        big_value = "X" * 300_000
        big_replace_step = step("input", selectors=["#out"], value=big_value, note="big")
        big_replace_step["id"] = big_step_id
        big_replace = call("POST", "/workflow/edit",
                           {"id": big_id, "op": "replace",
                            "steps": [big_replace_step]},
                           timeout=120)
        big_hist1 = history(big_id)
        big_edit2 = call("POST", "/workflow/edit",
                         {"id": big_id, "op": "update", "step": big_step_id,
                          "note": "big-note"})
        big_hist2 = history(big_id)
        big_row_after = workflow_row(big_id)
        ok("W-16 超 256KB 快照跳过捕获但不阻塞保存（仍 1 版、编辑成功）",
           big_replace.get("ok") is True and big_edit2.get("ok") is True
           and big_row_after.get("steps") == 1
           and len(big_hist1.get("entries") or []) == 1
           and entry_ids(big_hist2) == entry_ids(big_hist1),
           {"replace": big_replace.get("ok"), "edit2": big_edit2.get("ok"),
            "counts": [len(big_hist1.get("entries") or []),
                       len(big_hist2.get("entries") or [])]})
        time.sleep(0.15)
        big_file_text = hpath.read_text(encoding="utf-8", errors="ignore") if hpath.is_file() else ""
        ok("W-16 超限大步值未落盘到历史文件",
           ("X" * 1000) not in big_file_text, {"bytes": len(big_file_text)})
        delete_workflow(big_id)

        # ---------------- 敏感步骤值不落历史 ----------------
        _, sec_id, _ = create_workflow("/sec")
        sensitive_sentinel = f"W16_SENSITIVE_STEP_{tag}"
        sec_replace = call("POST", "/workflow/edit",
                           {"id": sec_id, "op": "replace",
                            "steps": [step("input", selectors=["#password"],
                                           value=sensitive_sentinel, sensitive=True,
                                           note="pw")]})
        sec_row = workflow_row(sec_id)
        sec_step_id = (sec_row.get("stepDetails") or [{}])[0].get("id")
        sec_edit = call("POST", "/workflow/edit",
                        {"id": sec_id, "op": "update", "step": sec_step_id,
                         "sensitive": True, "note": "pw-note"})
        sec_hist = history(sec_id)
        sec_detail = detail(sec_id, (sec_hist.get("entries") or [{}])[0].get("id"))
        time.sleep(0.15)
        sec_file_text = hpath.read_text(encoding="utf-8", errors="ignore") if hpath.is_file() else ""
        ok("W-16 敏感步骤值不进入历史文件/桥响应",
           sec_replace.get("ok") is True and sec_edit.get("ok") is True
           and sensitive_sentinel not in json.dumps(sec_hist)
           and sensitive_sentinel not in json.dumps(sec_detail)
           and sensitive_sentinel not in sec_file_text,
           {"replace": sec_replace.get("ok"), "edit": sec_edit.get("ok")})
        delete_workflow(sec_id)

        # ---------------- 恢复成功：保留密钥/运行记录/新增 before-restore+restore ----------------
        pre_webhook = webhook_status(main_id)
        pre_runs = call("GET", f"/workflow/runs?id={main_id}").get("runs") or []
        restored = restore(main_id, target_id, confirm=True)
        restored_ids = entry_ids(history(main_id))
        ok("W-16 恢复成功回执（fields=[steps]、保留密钥、before-restore/restore 记录）",
           restored.get("ok") is True
           and str(restored.get("workflowID", "")).lower() == main_id.lower()
           and restored.get("entryID") == target_id
           and isinstance(restored.get("restoredAt"), (int, float))
           and restored.get("restoredConfigHash") == dtarget.get("configHash")
           and restored.get("webhookSecretPreserved") is True
           and restored.get("warnings") == []
           and restored.get("fields") == ["steps"]
           and str(restored.get("beforeRestoreEntryID") or "") in restored_ids
           and str(restored.get("restoreEntryID") or "") in restored_ids
           and token2 not in json.dumps(restored)
           and secret_sentinel not in json.dumps(restored)
           and rotated_secret not in json.dumps(restored),
           restored)
        row_after = workflow_row(main_id)
        restored_input_step = next((s for s in (row_after.get("stepDetails") or [])
                                    if s.get("id") == input_step_id), {})
        post_hist = history(main_id)
        post_entries = post_hist.get("entries") or []
        restore_entry = next((e for e in post_entries
                              if e.get("id") == restored.get("restoreEntryID")), {})
        before_entry = next((e for e in post_entries
                             if e.get("id") == restored.get("beforeRestoreEntryID")), {})
        ok("W-16 恢复后的配置字段（steps note 回退、inputs/name 保持）",
           row_after.get("name") == main_name
           and row_after.get("steps") == 3
           and row_after.get("inputCount") == 2
           and restored_input_step.get("note") == "type"
           and row_after.get("webhookEnabled") is True
           and row_after.get("webhookSigned") is True,
           {"row": {k: row_after.get(k) for k in
                    ("name", "steps", "inputCount", "webhookEnabled", "webhookSigned")},
            "note": restored_input_step.get("note")})
        post_webhook = webhook_status(main_id)
        ok("W-16 恢复保留当前 webhook token/signing/previous 密钥",
           post_webhook.get("enabled") is True
           and post_webhook.get("signingEnabled") is True
           and post_webhook.get("authMode") == "signature"
           and post_webhook.get("url") == pre_webhook.get("url")
           and post_webhook.get("secretHint") == pre_webhook.get("secretHint")
           and post_webhook.get("previousSecretHint") == pre_webhook.get("previousSecretHint")
           and post_webhook.get("requireTimestamp") == pre_webhook.get("requireTimestamp"),
           {"before": pre_webhook, "after": post_webhook})
        post_runs = call("GET", f"/workflow/runs?id={main_id}").get("runs") or []
        ok("W-16 恢复不改运行记录",
           any(r.get("id") == seed_run_id for r in post_runs)
           and [r.get("id") for r in post_runs] == [r.get("id") for r in pre_runs],
           {"before": len(pre_runs), "after": len(post_runs)})
        ok("W-16 恢复后历史含 restore/before-restore 且 restore 为 current",
           len(post_entries) <= 5
           and restore_entry.get("reason") == "restore"
           and restore_entry.get("current") is True
           and before_entry.get("reason") == "before-restore"
           and before_entry.get("current") is False
           and len(set(entry_ids(post_hist))) == len(post_entries),
           post_entries)
        restore_current_detail = detail(main_id, restored.get("restoreEntryID"))
        ok("W-16 恢复后当前版本 diff 为空",
           restore_current_detail.get("ok") is True
           and (restore_current_detail.get("diff") or {}).get("changedFields") == [],
           restore_current_detail.get("diff"))

        # ---------------- 重启持久化 ----------------
        time.sleep(0.3)
        main_ids_before_restart = entry_ids(history(main_id))
        ok("W-16 旧实例退出（重启持久化）", quit_and_wait())
        ok("W-16 同 dataDir 重启桥就绪", launch_same(data_dir))
        main_after_restart = workflow_row(main_id)
        history_after_restart = history(main_id)
        restart_reasons = [e.get("reason") for e in
                           (history_after_restart.get("entries") or [])]
        ok("W-16 重启后工作流配置与配置历史保留",
           main_after_restart.get("name") == main_name
           and main_after_restart.get("steps") == 3
           and main_after_restart.get("inputCount") == 2
           and entry_ids(history_after_restart) == main_ids_before_restart
           and "restore" in restart_reasons
           and "before-restore" in restart_reasons,
           {"ids": entry_ids(history_after_restart),
            "before": main_ids_before_restart, "reasons": restart_reasons})

        # ---------------- 备份导入：名称冲突 + 缺密钥警告 ----------------
        _, nc_id, nc_old_name = create_workflow("/nc")
        nc_hist_before = history(nc_id)
        nc_target = (nc_hist_before.get("entries") or [{}])[0].get("id")
        _, warn_id, _ = create_workflow("/warn")
        warn_enable = call("POST", "/workflow/webhook", {"id": warn_id, "enabled": True})
        warn_secret = "b" * 64
        warn_set = call("POST", "/workflow/webhook",
                        {"id": warn_id, "action": "set", "secret": warn_secret})
        warn_row = workflow_row(warn_id)
        warn_step_id = (warn_row.get("stepDetails") or [{}])[0].get("id")
        warn_edit = call("POST", "/workflow/edit",
                         {"id": warn_id, "op": "update", "step": warn_step_id,
                          "note": "signed-note"})
        ok("W-16 夹具：名称冲突/缺密钥工作流就绪",
           bool(nc_target) and warn_enable.get("ok") is True
           and warn_set.get("ok") is True and warn_edit.get("ok") is True,
           {"nc": nc_hist_before, "enable": warn_enable.get("ok"),
            "set": warn_set.get("ok"), "edit": warn_edit.get("ok")})

        backup_path = work / "w16-backup.json"
        exported = call("POST", "/backup/export", {"path": str(backup_path)})
        backup = json.loads(backup_path.read_text(encoding="utf-8"))
        payloads = backup.get("payloads") or {}
        wf_list = json.loads(base64.b64decode(payloads.get("workflows") or "").decode("utf-8"))
        nc_item = next((w for w in wf_list
                        if str(w.get("id", "")).lower() == nc_id.lower()), None)
        copy_id = str(uuid.uuid4()).upper()
        conflict_item = dict(nc_item) if nc_item else None
        nc_new_name = f"W16 renamed {tag}"
        if isinstance(nc_item, dict):
            nc_item["name"] = nc_new_name
        if isinstance(conflict_item, dict):
            conflict_item["id"] = copy_id
        if conflict_item:
            wf_list.append(conflict_item)
        payloads["workflows"] = base64.b64encode(
            json.dumps(wf_list, separators=(",", ":"), ensure_ascii=False).encode("utf-8")
        ).decode("ascii")
        backup["payloads"] = payloads
        counts = backup.get("counts") or {}
        counts["workflows"] = len(wf_list)
        backup["counts"] = counts
        backup_path.write_text(json.dumps(backup), encoding="utf-8")
        imported = call("POST", "/backup/import",
                        {"path": str(backup_path), "mode": "replace",
                         "domains": ["workflows"]})
        CREATED_IDS.append(copy_id)
        ok("W-16 备份导入（重命名 nc + 新增同名副本）",
           exported.get("ok") is True and nc_item is not None
           and imported.get("ok") is True
           and workflow_row(nc_id).get("name") == nc_new_name
           and workflow_row(copy_id).get("name") == nc_old_name,
           {"export": exported.get("ok"), "imported": imported,
            "nc": workflow_row(nc_id).get("name"),
            "copy": workflow_row(copy_id).get("name")})

        nc_ids_before = entry_ids(history(nc_id))
        nc_conflict = restore(nc_id, nc_target, confirm=True)
        ok("W-16 恢复名称冲突 → name-conflict 且零改动",
           is_error(nc_conflict, "name-conflict")
           and workflow_row(nc_id).get("name") == nc_new_name
           and workflow_row(copy_id).get("name") == nc_old_name
           and entry_ids(history(nc_id)) == nc_ids_before,
           nc_conflict)

        # 缺密钥：备份导入清洗了 warn 的 secretRef 并禁用；恢复签名版本应警告+禁用
        warn_hist_after_import = history(warn_id)
        warn_target = None
        for entry in warn_hist_after_import.get("entries") or []:
            probe = detail(warn_id, entry.get("id"))
            wh = (probe.get("config") or {}).get("webhook") or {}
            if wh.get("enabled") is True and wh.get("signingEnabled") is True:
                warn_target = entry.get("id")
                break
        warn_pre_status = webhook_status(warn_id)
        warn_restore = restore(warn_id, warn_target, confirm=True) if warn_target else {}
        warn_post_status = webhook_status(warn_id)
        ok("W-16 缺当前签名密钥恢复 → webhook-secret-missing 警告 + 禁用 webhook",
           bool(warn_target)
           and warn_restore.get("ok") is True
           and "webhook-secret-missing" in (warn_restore.get("warnings") or [])
           and warn_restore.get("webhookSecretPreserved") is False
           and warn_post_status.get("enabled") is False
           and warn_post_status.get("signingEnabled") is True
           and warn_post_status.get("secretState") == "unavailable"
           and warn_secret not in json.dumps(warn_restore)
           and warn_restore.get("restoreEntryID")
           and warn_restore.get("beforeRestoreEntryID"),
           {"restore": warn_restore, "pre": warn_pre_status, "post": warn_post_status})

        # ---------------- 篡改历史快照（无效步骤）→ invalid-steps 拒绝 ----------------
        ok("W-16 旧实例退出（篡改历史夹具）", quit_and_wait())
        file_obj = json.loads(hpath.read_text(encoding="utf-8"))
        entries_obj = file_obj.get("entries") or []
        tampered = None
        for item in entries_obj:
            if str(item.get("workflowID", "")).lower() == main_id.lower():
                tampered = item
                break
        if tampered is None and entries_obj:
            tampered = entries_obj[0]
        tampered_id = tampered.get("id") if isinstance(tampered, dict) else None
        if isinstance(tampered, dict):
            config = tampered.get("config") or {}
            config["steps"] = [{
                "id": str(uuid.uuid4()).upper(),
                "kind": "click",
                "selectors": [],
                "sensitive": False,
            }]
            tampered["config"] = config
            tampered["stepCount"] = 1
            summary = tampered.get("summary") or {}
            summary["name"] = config.get("name", "")
            summary["host"] = config.get("host", "")
            summary["stepCount"] = 1
            tampered["summary"] = summary
            tampered["configHash"] = swift_config_hash(config)
        hpath.write_text(json.dumps(file_obj), encoding="utf-8")
        ok("W-16 同 dataDir 重启桥就绪（篡改历史）", launch_same(data_dir))
        tampered_list = history(main_id)
        tampered_present = tampered_id in entry_ids(tampered_list)
        tampered_row_before = json.dumps(workflow_row(main_id), sort_keys=True)
        tampered_error = restore(main_id, tampered_id, confirm=True) if tampered_id else {}
        ok("W-16 篡改快照非法步骤 → invalid-steps 且零改动",
           bool(tampered_id) and tampered_present
           and is_error(tampered_error, "invalid-steps")
           and json.dumps(workflow_row(main_id), sort_keys=True) == tampered_row_before
           and entry_ids(history(main_id)) == entry_ids(tampered_list),
           {"tamperedID": tampered_id, "present": tampered_present,
            "response": tampered_error, "entries": len(tampered_list.get("entries") or [])})

        # ---------------- 夹具快照 ----------------
        snap, png = snapshot_ok("workflowconfighistory")
        ok("W-16 夹具快照 workflowconfighistory PNG", png, snap)

        # ---------------- 损坏历史回退 ----------------
        ok("W-16 旧实例退出（损坏历史夹具）", quit_and_wait())
        hpath.parent.mkdir(parents=True, exist_ok=True)
        hpath.write_text("{not-valid-json", encoding="utf-8")
        ok("W-16 同 dataDir 重启桥就绪（损坏历史）", launch_same(data_dir))
        corrupt_list = history(main_id)
        corrupt_row = workflow_row(main_id)
        ok("W-16 坏历史回退空列表 + loadWarning，工作流不受影响",
           corrupt_list.get("ok") is True
           and (corrupt_list.get("entries") or []) == []
           and corrupt_list.get("loadWarning") == "corrupt-history"
           and corrupt_list.get("warning") == "corrupt-history"
           and corrupt_row.get("name") == main_name
           and corrupt_row.get("steps") == 3
           and corrupt_row.get("inputCount") == 2,
           {"list": {k: corrupt_list.get(k) for k in
                     ("ok", "count", "loadWarning")},
            "name": corrupt_row.get("name"), "steps": corrupt_row.get("steps")})
        corrupt_restore = restore(main_id, target_id, confirm=True)
        ok("W-16 坏历史后恢复旧条目 → snapshot-not-found",
           is_error(corrupt_restore, "snapshot-not-found"), corrupt_restore)
    finally:
        seen = []
        for wf_id in CREATED_IDS:
            if wf_id and wf_id not in seen:
                seen.append(wf_id)
                delete_workflow(wf_id)
        try:
            server.shutdown()
        except Exception:
            pass
        if work is not None:
            shutil.rmtree(work, ignore_errors=True)
    return finish()


if __name__ == "__main__":
    sys.exit(main())
