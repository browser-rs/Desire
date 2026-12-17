#!/usr/bin/env python3
r"""作业链 E2E（v0.9.21 ④-1）：看得见 + 断了能续。

走桥起三条链，外加一段界面（无障碍树；锁屏 / 没有辅助功能权限时界面段自动跳过）：

链 A（三步）command（写 hello.html、自报产物目录）→ officeBatch(format=zzz，不支持) → command（列 {prev.artifactDir}）
  第 2 步启动失败 → 链停在第 2 步：每一步的状态、停因、续跑点 = 2；不带补丁续跑照样
  失败（原因照实回）；带补丁 {"2":{"format":"pdf"}} → 第 2、3 步跑完，第 3 步的占位符
  换成第 2 步的产物目录；已完成的链拒绝续跑。
链 B（两步）command（写文件、自报产物）→ command（exit 3）
  第 2 步是作业失败（状态 failed）；改到已成功步骤 / 未知参数 / 非数字键的补丁都被拒。
链 C（一步 sleep）运行中续跑被拒；取消链 → 当前作业一并取消；再续跑 → 新作业跑完。

重启：链 B 停着、链 D（sleep）跑着时经桥退出、同 dataDir 重启——链 B 原样还在且能续、
已成功步骤的文件没被重写；链 D 被标成"应用重启导致中断"并可续。随后在界面里打开作业
面板：链段出现、停住的链有「从第 N 步继续」、停因与桥一致、步骤状态对得上；改第 2 步的
参数点「继续」→ 链走完，第 1 步没有重跑。最后面板还开着时退出：sheet 挂着时 AppKit 曾在
问 delegate 之前就以 "modal sheet" 中止终止流程（菜单退出、SIGTERM、桥退出全部静默失败）。

会退出并重启开发实例（POST /app/quit + tools/launch-hermetic.sh <dataDir>），全程不占前台。
前置：封闭实例（run-targeted 起）。
用法：python3 tests/job-chain-e2e.py（bash tests/run-targeted.sh job-chain）
"""

import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import dev_pid, guard_single_dev_instance  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parents[1]
BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
AX_TOOL = "/tmp/desire-axfield"
AX_SOURCE = ROOT / "tools" / "axfield.swift"
MENU_TOOL = "/tmp/desire-menupress"
MENU_SOURCE = ROOT / "tools" / "menupress.swift"
CATALOG = json.loads((ROOT / "apps" / "macos" / "Desire" / "Localizable.xcstrings").read_text(
    encoding="utf-8"))["strings"]
SUSTAINED_SECONDS = 1.0
checks = []
skipped = []

# 步骤 1：建目录、写一个待转换的网页、一个带进程号的成绩文件（重跑会变）、自报产物目录。
# 用 .html：批量转换的扫描器只认 OfficeBatchStore.sourceExtensions 里的扩展名（不含 .md）。
STEP_WRITER = (
    "import json,os,sys\n"
    "root,sub,name=sys.argv[1],sys.argv[2],sys.argv[3]\n"
    "os.makedirs(os.path.join(root,sub),exist_ok=True)\n"
    "open(os.path.join(root,sub,'hello.html'),'w').write('<h1>Hello</h1><p>chain %s</p>'%os.getpid())\n"
    "open(os.path.join(root,name),'w').write(str(os.getpid()))\n"
    "print('@@desire:artifact '+json.dumps({'path':os.path.join(root,sub)}))\n"
)
# 链 A 第 3 步：把上一步产物目录里的文件名写进清单——占位符换对了才有内容。
STEP_LISTER = (
    "import os,sys\n"
    "open(os.path.join(sys.argv[2],'listing.txt'),'w').write('\\n'.join(sorted(os.listdir(sys.argv[1]))))\n"
)
# 链 B 第 2 步修好后的命令：写一个文件证明"改后的参数真的用上了"。
STEP_FIXED = (
    "import sys\n"
    "open(sys.argv[1],'w').write('fixed')\n"
)


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def skip(label, why):
    skipped.append(label)
    print(f"－ {label} —— {why}（不计失败，也不代表通过）")


def call(method, path, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def bridge_up(timeout=2):
    try:
        call("GET", "/state", timeout=timeout)
        return True
    except Exception:
        return False


def ensure_full_access():
    """确认档下起命令会弹白名单审批卡（没人批），用例自己把访问档设成完全访问；
    封闭实例的偏好是隔离域，不影响用户。"""
    if call("GET", "/agent/messages").get("accessLevel") == 2:
        return
    call("POST", "/agent/send", {"text": "/access full"})
    deadline = time.time() + 5
    while time.time() < deadline:
        if call("GET", "/agent/messages").get("accessLevel") == 2:
            return
        time.sleep(0.1)
    raise SystemExit("✗ 无法把访问档切到完全访问")


def command(args):
    """python3 -c <脚本> <参数…>；`args[0]` 是脚本正文。"""
    return {"kind": "command", "params": {"tool": "python3", "args": json.dumps(["-c", *args])}}


def save_template(name, steps):
    saved = call("POST", "/jobs/templates", {"name": name, "steps": steps})
    if not saved.get("ok"):
        raise SystemExit(f"✗ 模板存不下：{saved}")
    return saved.get("id")


def chain(chain_id):
    rows = call("GET", "/jobs/chains").get("chains") or []
    return next((row for row in rows if row.get("chainID") == chain_id), None)


def wait_chain(chain_id, predicate, timeout=30):
    deadline = time.time() + timeout
    row = None
    while time.time() < deadline:
        row = chain(chain_id)
        if row and predicate(row):
            return row
        time.sleep(0.25)
    return row


def resume(chain_id=None, patch=None, name=None):
    body = {}
    if chain_id is not None:
        body["chainID"] = chain_id
    if patch is not None:
        body["patch"] = patch
    if name is not None:
        body["name"] = name
    return call("POST", "/jobs/chains/resume", body)


def job(job_id):
    rows = call("GET", "/jobs?limit=300").get("jobs") or []
    return next((row for row in rows if str(row.get("id", "")).lower() == str(job_id).lower()), {})


def fingerprint(path):
    """文件内容 + 修改时间：判断"已成功的步骤有没有被重跑"。"""
    stat = os.stat(path)
    return pathlib.Path(path).read_bytes(), stat.st_mtime_ns


# ---- 界面段（无障碍树）----

def build_tool(source, target):
    if os.path.exists(target) and os.path.getmtime(target) >= os.path.getmtime(source):
        return
    result = subprocess.run(["xcrun", "swiftc", "-O", str(source), "-o", target],
                            capture_output=True, text=True, timeout=180)
    if result.returncode != 0 or not os.path.exists(target):
        raise SystemExit(f"✗ 编不出无障碍工具 {source.name}：{result.stderr[-400:]}")


def build_ax_tool():
    build_tool(AX_SOURCE, AX_TOOL)


def menu_press(pid, titles):
    """按标题完全相等找菜单项并按下；几种语言的文案一起给。"""
    result = subprocess.run([MENU_TOOL, str(pid), "press", "|".join(sorted(titles))],
                            capture_output=True, text=True, timeout=30)
    return result.returncode, (result.stdout.strip() or result.stderr.strip())


def process_gone(pid):
    try:
        os.kill(pid, 0)
        return False
    except OSError:
        return True


def wait_exit(pid, timeout=20):
    deadline = time.time() + timeout
    while time.time() < deadline:
        if process_gone(pid) and not bridge_up(timeout=1):
            return True
        time.sleep(0.3)
    return False


def ax(pid, *args):
    result = subprocess.run([AX_TOOL, str(pid), *args], capture_output=True, text=True, timeout=30)
    # 只去掉工具自己 print 的那一个换行：正文的结尾换行是内容。
    out = result.stdout[:-1] if result.stdout.endswith("\n") else result.stdout
    return result.returncode, out


def has(pid, identifier):
    return ax(pid, "get", identifier)[0] == 0


def wait_for(pid, identifier, timeout=15.0):
    deadline = time.time() + timeout
    while time.time() < deadline:
        if has(pid, identifier):
            return True
        time.sleep(0.2)
    return False


def label_in_any_language(key):
    """界面文案跟系统语言走：键本身（英文）+ 两种中文都算。"""
    values = {key}
    for unit in (CATALOG.get(key, {}).get("localizations") or {}).values():
        value = (unit.get("stringUnit") or {}).get("value")
        if value:
            values.add(value)
    return values


def screen_locked():
    """锁屏时最前面的应用是 loginwindow（桥 /state 的 focus.from 如实报出来）。"""
    try:
        return (call("GET", "/state", timeout=5).get("focus") or {}).get("from") == "com.apple.loginwindow"
    except Exception:
        return True


def ui_skip_reason(pid):
    if screen_locked():
        return "屏幕已锁定，读不到界面的无障碍树"
    code, out = ax(pid, "ping", "-")
    if code != 0:
        return f"读不到实例的窗口列表，多半是调用方没有「辅助功能」权限（{out}）"
    return None


def instance_active():
    try:
        return bool(call("GET", "/state", timeout=5).get("isActive"))
    except Exception:
        return False


def return_foreground():
    """实例自己没借却占住了前台：替它还给桥记着的"上一个应用"。"""
    try:
        target = (call("GET", "/state", timeout=5).get("focus") or {}).get("from")
    except Exception:
        return
    if target and target != "com.apple.loginwindow":
        subprocess.run(["open", "-b", target], capture_output=True, timeout=15)


# 不抢前台的闸：后台实例没借用就留不住前台（应用侧守卫）。经无障碍按下按钮、弹出 sheet 时
# AppKit 偶发会把实例带到前台——盯的不是"被激活过"，而是**占住**：连续超过 1 秒才算抢到了
# 用户的前台。兜底：真占住了就替它归还。
_activation = {"since": None, "sustained": None}


def watch_activation(stop):
    while not stop[0]:
        if instance_active():
            if _activation["since"] is None:
                _activation["since"] = time.time()
            elif _activation["sustained"] is None \
                    and time.time() - _activation["since"] > SUSTAINED_SECONDS:
                _activation["sustained"] = time.strftime("%H:%M:%S")
                return_foreground()
        else:
            _activation["since"] = None
        time.sleep(0.15)


def relaunch(data_dir):
    """经桥退出，再用同一个 dataDir 起回来（tools/launch-hermetic.sh）。"""
    try:
        call("POST", "/app/quit", {}, timeout=10)
    except Exception:
        pass
    deadline = time.time() + 20
    while time.time() < deadline and bridge_up(timeout=1):
        time.sleep(0.3)
    ok("旧实例已退出", not bridge_up(timeout=1))
    subprocess.run([str(ROOT / "tools" / "launch-hermetic.sh"), data_dir],
                   check=True, capture_output=True)
    deadline = time.time() + 40
    while time.time() < deadline:
        if bridge_up(timeout=1):
            break
        time.sleep(0.4)
    ok("新实例桥就绪", bridge_up())
    time.sleep(1.5)


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    data_dir = startup["dataDir"]
    ensure_full_access()

    tag = uuid.uuid4().hex[:6]
    work = tempfile.mkdtemp(prefix="desire-chain-e2e-")
    work_a = os.path.join(work, "a")
    work_b = os.path.join(work, "b")
    templates = []
    template_names = [f"CHAIN-E2E-{suffix}-{tag}" for suffix in ("A", "B", "C", "D")]
    id_a = id_b = id_c = id_d = ""
    watch_stop = [False]
    watcher = threading.Thread(target=watch_activation, args=(watch_stop,), daemon=True)
    watcher.start()
    try:
        # ---------------- 链 A：停在第 2 步 → 带补丁续跑 ----------------
        templates.append(save_template(template_names[0], [
            command(args=[STEP_WRITER, work_a, "in", "step1.txt"]),
            {"kind": "officeBatch", "params": {"folder": "{prev.artifactDir}", "format": "zzz"}},
            command(args=[STEP_LISTER, "{prev.artifactDir}", work_a]),
        ]))
        started = call("POST", "/jobs/templates",
                       {"action": "run", "name": template_names[0], "report": "none"})
        ok("链 A 启动回执带 chainID", started.get("ok") is True and bool(started.get("chainID"))
           and started.get("steps") == 3, started)
        id_a = started.get("chainID") or ""
        row = wait_chain(id_a, lambda c: c["state"] == "stopped", 30)
        reason = (row or {}).get("stopReason") or ""
        ok("第 2 步启动失败 → 链停住", bool(row) and row["state"] == "stopped", row)
        ok("每一步的状态：done / failed / pending（起不来的一步算失败）",
           [step["status"] for step in (row or {}).get("steps") or []] == ["done", "failed", "pending"],
           [step.get("status") for step in (row or {}).get("steps") or []])
        ok("停因点名第 2 步和原因（不支持的格式）", "2" in reason and reason.endswith("zzz"), reason)
        ok("续跑点 = 第 2 步", (row or {}).get("resumeFrom") == 2, (row or {}).get("resumeFrom"))
        artifacts = (row or {}).get("stepArtifacts") or []
        ok("第 1 步的产物路径已记下", bool(artifacts) and str(artifacts[0]).endswith("/in"), artifacts)
        ok("已启动的步骤留着作业 id", bool((row or {}).get("steps", [{}])[0].get("jobID")))
        before_a = fingerprint(os.path.join(work_a, "step1.txt"))

        again = resume(id_a)
        ok("不带补丁续跑：同样的原因再停一次，原因照实回",
           not again.get("ok") and (again.get("error") or "").endswith("zzz")
           and again.get("state") == "stopped" and again.get("resumeFrom") == 2, again)
        rejected = [
            ("补丁改到已成功的步骤", {"1": {"timeoutMinutes": "5"}}),
            ("补丁键不是那一步已有的参数", {"2": {"nope": "x"}}),
            ("补丁键不是步骤序号", {"two": {"format": "pdf"}}),
            ("补丁不是对象", "x"),
        ]
        for label, patch in rejected:
            outcome = resume(id_a, patch)
            after = chain(id_a) or {}
            ok(f"{label} → 拒绝，链原样停着", not outcome.get("ok") and bool(outcome.get("error"))
               and after.get("state") == "stopped" and after.get("resumeFrom") == 2, outcome)

        fixed = resume(id_a, {"2": {"format": "pdf"}})
        ok("带补丁续跑：从第 2 步继续", fixed.get("ok") is True and fixed.get("resumedFrom") == 2
           and fixed["steps"][1]["params"].get("format") == "pdf", fixed)
        row = wait_chain(id_a, lambda c: c["state"] in ("finished", "stopped"), 60)
        ok("第 2、3 步接着跑完，链完成", bool(row) and row["state"] == "finished"
           and [step["status"] for step in row["steps"]] == ["done", "done", "done"],
           [step.get("status") for step in (row or {}).get("steps") or []])
        try:
            listing = pathlib.Path(os.path.join(work_a, "listing.txt")).read_text()
        except OSError:
            listing = ""
        listed = [line for line in listing.splitlines() if line]
        ok("第 3 步的占位符换成了第 2 步的产物目录",
           "hello.pdf" in listed
           and set(listed) <= {"hello.pdf", "manifest.json", "manifest.json.bak"}
           and str(((row or {}).get("stepArtifacts") or [None, None])[1]).endswith("/Converted"),
           f"listing={listing!r}")
        ok("参数里留着占位符（每次启动时才解析）",
           "{prev.artifactDir}" in ((row or {}).get("steps") or [{}, {}, {}])[2]["params"]["args"])
        ok("已成功的第 1 步没有重跑", fingerprint(os.path.join(work_a, "step1.txt")) == before_a)
        ok("续跑后停因清掉、那一步不再是失败", bool(row) and row.get("stopReason") is None
           and row["steps"][1]["status"] == "done", row and [s["status"] for s in row["steps"]])
        done = resume(id_a)
        ok("已完成的链拒绝续跑", not done.get("ok") and done.get("state") == "finished", done)
        ok("续跑点那一步照旧带着作业 id",
           bool(((row or {}).get("steps") or [{}, {}])[1].get("jobID")))

        # ---------------- 链 C：运行中拒绝续跑、取消、再续 ----------------
        templates.append(save_template(template_names[2], [
            {"kind": "command", "params": {"tool": "sleep", "args": json.dumps(["6"])}}]))
        started = call("POST", "/jobs/templates",
                       {"action": "run", "name": template_names[2], "report": "none"})
        id_c = started.get("chainID") or ""
        row = wait_chain(id_c, lambda c: c["state"] == "running" and bool(c["steps"][0].get("jobID")), 10)
        ok("链 C 在运行中", bool(row) and row["state"] == "running", row)
        busy = resume(id_c)
        ok("运行中的链拒绝续跑", not busy.get("ok") and busy.get("state") == "running"
           and busy.get("resumeFrom") is None, busy)
        first_job = ((row or {}).get("steps") or [{}])[0].get("jobID")
        cancelled = call("POST", "/jobs/chains/cancel", {"chainID": id_c})
        # 链立刻停住；作业要等进程退出才落成 cancelled——以作业的终态为准再断言。
        row = wait_chain(id_c, lambda c: c["state"] == "stopped"
                         and c["steps"][0]["status"] == "cancelled", 15)
        ok("取消链：链停住、当前步骤的作业一并取消", cancelled.get("ok") is True and bool(row)
           and row["state"] == "stopped" and row["steps"][0]["status"] == "cancelled"
           and job(first_job).get("state") == "cancelled", (cancelled, row))
        ok("取消后的链还能从第 1 步续", bool(row) and row.get("resumeFrom") == 1
           and bool(row.get("stopReason")), row)
        stale = call("POST", "/jobs/chains/cancel", {"chainID": id_c})
        ok("没在运行的链拒绝取消", "error" in stale, stale)
        bad = resume(id_c, {"1": {"args": json.dumps(["{prev.artifact}"])}})
        ok("补丁给第 1 步塞占位符 → 拒绝", not bad.get("ok") and bool(bad.get("error"))
           and bad.get("resumeFrom") == 1, bad)
        rerun = resume(id_c)
        row = wait_chain(id_c, lambda c: c["state"] == "finished", 30)
        ok("续跑起新作业并跑完", rerun.get("ok") is True and bool(row) and row["state"] == "finished"
           and row["steps"][0].get("jobID") not in (None, first_job), row)

        # ---------------- 链 B：第 2 步作业失败；链 D：跑着 ----------------
        templates.append(save_template(template_names[1], [
            command(args=[STEP_WRITER, work_b, "in", "step1.txt"]),
            command(args=["raise SystemExit(3)"]),
        ]))
        started = call("POST", "/jobs/templates",
                       {"action": "run", "name": template_names[1], "report": "none"})
        id_b = started.get("chainID") or ""
        row = wait_chain(id_b, lambda c: c["state"] == "stopped", 30)
        ok("第 2 步作业失败 → 链停住，步骤状态 done / failed", bool(row) and row["state"] == "stopped"
           and [step["status"] for step in row["steps"]] == ["done", "failed"],
           [step.get("status") for step in (row or {}).get("steps") or []])
        reason_b = (row or {}).get("stopReason") or ""
        ok("停因带作业的报错", "2" in reason_b and len(reason_b) > len("Step 2 failed"), reason_b)
        before_b = fingerprint(os.path.join(work_b, "step1.txt"))

        templates.append(save_template(template_names[3], [
            {"kind": "command", "params": {"tool": "sleep", "args": json.dumps(["40"])}}]))
        started = call("POST", "/jobs/templates",
                       {"action": "run", "name": template_names[3], "report": "none"})
        id_d = started.get("chainID") or ""
        ok("链 D 在运行中时退出", bool(wait_chain(id_d, lambda c: c["state"] == "running", 10)))

        missing = resume(str(uuid.uuid4()))
        ok("不存在的链报错", not missing.get("ok") and bool(missing.get("error")), missing)
        time.sleep(1.5)  # 等 DiskStore 防抖落盘

        # ---------------- 重启：记录还在、停住的还能续 ----------------
        relaunch(data_dir)
        ensure_full_access()
        row = wait_chain(id_b, lambda c: True, 10)
        ok("重启后停住的链原样还在", bool(row) and row["state"] == "stopped"
           and [step["status"] for step in row["steps"]] == ["done", "failed"]
           and row.get("resumeFrom") == 2 and row.get("stopReason") == reason_b, row)
        row = chain(id_a)
        ok("重启后已完成的链和各步产物路径还在", bool(row) and row["state"] == "finished"
           and str((row.get("stepArtifacts") or [None, None])[1]).endswith("/Converted"), row)
        row = chain(id_c)
        ok("重启前已完成的链 C 不受影响", bool(row) and row["state"] == "finished", row)
        row = chain(id_d)
        interrupted = (row or {}).get("stopReason") or ""
        ok("退出时跑着的链标成重启中断、可续", bool(row) and row["state"] == "stopped"
           and row.get("resumeFrom") == 1 and bool(interrupted), row)
        ok("中断的步骤不显示成运行中", bool(row) and row["steps"][0]["status"] != "running",
           [step.get("status") for step in (row or {}).get("steps") or []])
        by_name = resume(patch={"1": {"args": json.dumps(["1"])}}, name=template_names[3])
        ok("按名字续跑 + 改这一步的参数", by_name.get("ok") is True and by_name.get("resumedFrom") == 1, by_name)
        ok("重启没有重跑任何已成功的步骤",
           fingerprint(os.path.join(work_a, "step1.txt")) == before_a
           and fingerprint(os.path.join(work_b, "step1.txt")) == before_b)
        row = wait_chain(id_d, lambda c: c["state"] == "finished", 20)
        ok("续跑的链 D 跑完", bool(row) and row["state"] == "finished", row)

        # ---------------- 界面：作业面板的链段 + 续跑确认 ----------------
        pid = dev_pid()
        why = ui_skip_reason(pid) if pid else "桥没有对上开发实例"
        if why:
            for label in ("面板里出现链段", "停住的链有「从第 N 步继续」", "停因与桥一致",
                          "步骤状态：完成 / 失败", "已完成的链没有续跑入口",
                          "续跑确认列出这一步的参数", "界面里改参数点「继续」→ 链走完",
                          "续跑后卡片变成已完成", "界面续跑没有重跑第 1 步"):
                skip(label, why)
        else:
            opened = call("POST", "/panel", {"name": "jobs", "show": True})
            ok("从桥打开作业面板", opened.get("ok") is True, opened)
            ok("面板里出现链段", wait_for(pid, "jobs.chains"))
            ok("停住的链有「从第 N 步继续」", has(pid, f"jobs.chain.resume.{id_b}"))
            code, shown = ax(pid, "get", f"jobs.chain.reason.{id_b}")
            ok("停因与桥一致", code == 0 and shown == reason_b, shown)
            code, state_text = ax(pid, "get", f"jobs.chain.state.{id_b}")
            ok("状态是「已中断」", code == 0 and state_text in label_in_any_language("Stopped"), state_text)
            ax(pid, "press", f"jobs.chain.steps.{id_b}")
            ok("步骤状态：完成 / 失败", wait_for(pid, f"jobs.chain.step.{id_b}.2")
               and ax(pid, "get", f"jobs.chain.step.{id_b}.1")[1] in label_in_any_language("Done")
               and ax(pid, "get", f"jobs.chain.step.{id_b}.2")[1] in label_in_any_language("Failed"),
               (ax(pid, "get", f"jobs.chain.step.{id_b}.1")[1], ax(pid, "get", f"jobs.chain.step.{id_b}.2")[1]))
            ok("已启动的步骤能点进作业", has(pid, f"jobs.chain.job.{id_b}.1"))
            code, state_text = ax(pid, "get", f"jobs.chain.state.{id_a}")
            ok("已完成的链没有续跑入口", code == 0 and state_text in label_in_any_language("Finished")
               and not has(pid, f"jobs.chain.resume.{id_a}"), state_text)
            ax(pid, "press", f"jobs.chain.resume.{id_b}")
            ok("续跑确认弹出、标题点名这条链", wait_for(pid, "jobs.chain.sheet.title")
               and template_names[1] in ax(pid, "get", "jobs.chain.sheet.title")[1],
               ax(pid, "get", "jobs.chain.sheet.title")[1])
            fixed_args = json.dumps(["-c", STEP_FIXED, os.path.join(work_b, "step2.txt")])
            ax(pid, "set", "jobs.chain.sheet.param.args", fixed_args)
            ok("续跑确认列出这一步的参数", ax(pid, "get", "jobs.chain.sheet.param.args")[1] == fixed_args,
               ax(pid, "get", "jobs.chain.sheet.param.args")[1])
            ax(pid, "press", "jobs.chain.sheet.continue")
            row = wait_chain(id_b, lambda c: c["state"] in ("finished", "stopped"), 30)
            ok("界面里改参数点「继续」→ 链走完", bool(row) and row["state"] == "finished"
               and row["steps"][1]["params"].get("args") == fixed_args
               and os.path.exists(os.path.join(work_b, "step2.txt")), row)
            ok("续跑后卡片变成已完成", not has(pid, f"jobs.chain.resume.{id_b}")
               and ax(pid, "get", f"jobs.chain.state.{id_b}")[1] in label_in_any_language("Finished"),
               ax(pid, "get", f"jobs.chain.state.{id_b}")[1])
            ok("界面续跑没有重跑第 1 步", fingerprint(os.path.join(work_b, "step1.txt")) == before_b)
        # ---------------- 面板开着时退出 ----------------
        # sheet 挂稳（开着不到 1.5 秒时本来就退得掉，验不到这条）。界面段没跑时面板还没开，
        # 经桥打开——这条路不需要无障碍树。
        if why:
            call("POST", "/panel", {"name": "jobs", "show": True})
        time.sleep(3)
        pid = dev_pid()
        if why:
            try:
                call("POST", "/app/quit", {}, timeout=10)
            except Exception:
                pass
            label, detail = "作业面板开着也能退出（桥）", "经桥 POST /app/quit"
        else:
            # 菜单里的「退出」与 ⌘Q 是同一项——走真实菜单项，不注入按键。
            build_tool(MENU_SOURCE, MENU_TOOL)
            code, detail = menu_press(pid, label_in_any_language("Quit Desire"))
            label = "作业面板开着也能退出（菜单「退出」，⌘Q 同一项）"
            if code != 0:
                detail = f"没按到菜单项：{detail}"
        gone = wait_exit(pid)
        ok(label, gone, "" if gone else detail)
        if not gone:
            # 退不掉也别把后面的检查卡死：兜底再经桥退一次。
            try:
                call("POST", "/app/quit", {}, timeout=10)
            except Exception:
                pass
            wait_exit(pid, timeout=10)
        relaunch(data_dir)
        ok("全程没有占住前台", _activation["sustained"] is None, _activation["sustained"])
    finally:
        watch_stop[0] = True
        watcher.join(timeout=3)
        if bridge_up(timeout=2):
            for chain_id in (id_c, id_d):
                if chain_id:
                    try:
                        call("POST", "/jobs/chains/cancel", {"chainID": chain_id})
                    except Exception:
                        pass
            for template_id in templates:
                try:
                    call("POST", "/jobs/templates", {"action": "delete", "id": template_id})
                except Exception:
                    pass
        shutil.rmtree(work, ignore_errors=True)

    failed = [label for label, good in checks if not good]
    print(f"\n作业链 E2E：{len(checks) - len(failed)}/{len(checks)} 通过"
          + (f"，跳过 {len(skipped)} 项（界面段）" if skipped else ""))
    for label in failed:
        print("  -", label)
    if failed:
        return 1
    return 3 if skipped else 0


if __name__ == "__main__":
    sys.exit(main())
