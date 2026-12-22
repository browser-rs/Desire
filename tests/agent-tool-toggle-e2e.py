#!/usr/bin/env python3
r"""工具逐个开关 E2E（v0.9.21 ②-1）：能力页每行的开关 + 规则落盘。

走桥：关（= 全局 deny 规则）→ 规则在 → 同一工具的站点级规则不受影响 → 开（= 删全局规则）
→ 站点级规则还在 → 关上后经桥退出、同 dataDir 重启，规则仍在。

界面（无障碍树；锁屏 / 没有辅助功能权限时整段自动跳过）：打开 `desire://capabilities` →
行尾开关的开合与规则一致 → 关掉后标题栏出现「已禁用 N」筛选片，点它只留已禁用的行 →
关 askUser 先出确认（取消 = 不写规则）→ 打开后恢复；原本「总是允许」的工具关掉再打开，
放行还在。

请求体那一侧（工具表 / 提示词索引不带它、硬调被拒、listTools 查不到）在 agent-eval 的 E83。

会退出并重启开发实例（POST /app/quit + tools/launch-hermetic.sh <dataDir>），全程不占前台。
前置：封闭实例（run-targeted 起）。
用法：python3 tests/agent-tool-toggle-e2e.py（bash tests/run-targeted.sh agent-tool-toggle）
"""

import json
import os
import pathlib
import subprocess
import sys
import threading
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import dev_pid, guard_single_dev_instance  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parents[1]
BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
AX_TOOL = "/tmp/desire-axfield"
AX_SOURCE = ROOT / "tools" / "axfield.swift"
CATALOG = json.loads((ROOT / "apps" / "macos" / "Desire" / "Localizable.xcstrings").read_text(
    encoding="utf-8"))["strings"]
# 常驻、只读的工具：能力页里一定有它的行，关掉也不影响别的检查。
TOOL = "listBackgroundTasks"
SITE_TOOL = "click"
HOST = "gate-e2e.test"
SUSTAINED_SECONDS = 1.0
checks = []
skipped = []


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


def rules():
    return call("GET", "/approvals/policy").get("rules") or []


def has_rule(tool, host=""):
    return any(r.get("tool") == tool and (r.get("host") or "") == host for r in rules())


def set_rule(add, tool, host=None, decision="deny"):
    if add:
        return call("POST", "/approvals/policy/add",
                    {"tool": tool, "decision": decision, **({"host": host} if host else {})})
    return call("POST", "/approvals/policy/remove", {"tool": tool, **({"host": host} if host else {})})


def rule_decision(tool, host=""):
    return next((r.get("decision") for r in rules()
                 if r.get("tool") == tool and (r.get("host") or "") == host), None)


def cleanup_rules():
    for tool, host in ((TOOL, None), (SITE_TOOL, HOST), ("askUser", None)):
        try:
            set_rule(False, tool, host)
        except Exception:
            pass


# ---- 界面段 ----

def build_tool(source, target):
    if os.path.exists(target) and os.path.getmtime(target) >= os.path.getmtime(source):
        return
    result = subprocess.run(["xcrun", "swiftc", "-O", str(source), "-o", target],
                            capture_output=True, text=True, timeout=180)
    if result.returncode != 0 or not os.path.exists(target):
        raise SystemExit(f"✗ 编不出无障碍工具 {source.name}：{result.stderr[-400:]}")


def ax(pid, *args):
    result = subprocess.run([AX_TOOL, str(pid), *args], capture_output=True, text=True, timeout=30)
    out = result.stdout[:-1] if result.stdout.endswith("\n") else result.stdout
    return result.returncode, out


def has(pid, identifier):
    return ax(pid, "get", identifier)[0] == 0


MODE_HELP_KEYS = {
    "allow": "The agent can call this tool without asking",
    "ask": "The agent asks before calling this tool",
    "deny": "The agent cannot call this tool",
}


def mode_value(pid, tool):
    """三态选择器当前的 AX 值（v0.9.22 起 Picker 把 accessibilityValue 设成
    模式说明文案；菜单标题不再暴露）。元素不在树里 = None。"""
    code, out = ax(pid, "get", f"agent.tool.mode.{tool}")
    return out.strip() if code == 0 else None


def mode_state(pid, tool):
    """把 AX 值映射回 allow/ask/deny；读不到 = None。"""
    value = mode_value(pid, tool)
    if value is None:
        return None
    for state, key in MODE_HELP_KEYS.items():
        if value in label_in_any_language(key):
            return state
    return None


def text_shown(pid, key):
    """界面上有一条静态文本**等于**这个 key 的某种语言文案。"""
    titles = label_in_any_language(key)
    return any(line.strip() in titles for line in ax(pid, "texts", "-")[1].splitlines())


def wait_for(pid, identifier, timeout=15.0):
    deadline = time.time() + timeout
    while time.time() < deadline:
        if has(pid, identifier):
            return True
        time.sleep(0.2)
    return False


def wait_mode(pid, tool, state, timeout=6.0):
    """选择器切到某个模式（allow / ask / deny）。"""
    deadline = time.time() + timeout
    while time.time() < deadline:
        if mode_state(pid, tool) == state:
            return True
        time.sleep(0.2)
    return False


def pick_mode_via_menu(pid, tool, mode_key):
    """从三态 Picker 的 AXMenu 里选一项（mode_key = Always Allow / Ask / Disabled）。
    返回按下的项标题或 None（菜单不暴露时由调用方跳过）。"""
    identifier = f"agent.tool.mode.{tool}"
    for title in sorted(label_in_any_language(mode_key)):
        if ax(pid, "menu", identifier, title)[0] == 0:
            return title
    return None


MENU_UNAVAILABLE_REASON = (
    "三态 Picker 的下拉菜单在没有鼠标事件的后台会话里不暴露 AXMenu"
    "（AXPress 后应用只有 AXMenuBar），无法从无障碍树选菜单项")


def wait_rule_decision(tool, wanted, timeout=6.0):
    deadline = time.time() + timeout
    while time.time() < deadline:
        if rule_decision(tool) == wanted:
            return True
        time.sleep(0.2)
    return False


def press_named(pid, titles):
    """按标题**完全相等**按下确认框里的按钮（「禁用」「取消」跟着界面语言变，几种都试）。
    不能按子串找：页面上「已禁用 N」筛选片的 help 里也有"禁用"。"""
    for title in sorted(titles):
        if ax(pid, "tap", title)[0] == 0:
            return title
    return None


def label_in_any_language(key):
    values = {key}
    for unit in (CATALOG.get(key, {}).get("localizations") or {}).values():
        value = (unit.get("stringUnit") or {}).get("value")
        if value:
            values.add(value)
    return values


def screen_locked():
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
    try:
        target = (call("GET", "/state", timeout=5).get("focus") or {}).get("from")
    except Exception:
        return
    if target and target != "com.apple.loginwindow":
        subprocess.run(["open", "-b", target], capture_output=True, timeout=15)


# 不抢前台的闸（口径同 ui-tails / job-chain）：盯的是**占住**——连续超过 1 秒才算。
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


UI_LABELS = ("能力页有这个工具的权限选择器", "规则 deny 时显示「禁用」",
             "无规则时显示「询问」", "规则 allow 时显示「总是允许」",
             "有禁用工具时标题栏出现「已禁用 N」", "筛选片只留已禁用的行",
             "筛选时收起常驻能力段", "取消筛选后整页回来",
             "界面选「禁用」写入 deny 规则", "界面选「询问」删掉全局规则",
             "禁用 askUser 先出确认：取消不写规则", "确认后写入 deny 规则、选择器显示「禁用」",
             "askUser 选回「询问」后规则删掉")


def main() -> int:
    guard_single_dev_instance()
    state = call("GET", "/state")
    startup = state.get("startup") or {}
    if startup.get("prefs") != "isolated" or not startup.get("dataDir"):
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    data_dir = startup["dataDir"]
    cleanup_rules()
    watch_stop = [False]
    watcher = threading.Thread(target=watch_activation, args=(watch_stop,), daemon=True)
    watcher.start()
    try:
        # ---------------- 桥：开关 = 全局规则 ----------------
        set_rule(True, TOOL)
        ok("关 = 一条全局 deny 规则", has_rule(TOOL), rules())
        set_rule(True, SITE_TOOL, HOST)
        ok("站点级规则写得上", has_rule(SITE_TOOL, HOST))
        set_rule(False, TOOL)
        ok("开 = 删掉全局规则", not has_rule(TOOL))
        ok("开关不动站点级规则", has_rule(SITE_TOOL, HOST))
        set_rule(True, TOOL)
        time.sleep(1.5)  # 等 DiskStore 防抖落盘
        relaunch(data_dir)
        ok("重启后规则仍在", has_rule(TOOL) and has_rule(SITE_TOOL, HOST), rules())

        # ---------------- 界面：能力页的开关 ----------------
        pid = dev_pid()
        build_tool(AX_SOURCE, AX_TOOL)  # 先编出来：跳没跳过界面段也要靠它读窗口列表
        why = ui_skip_reason(pid) if pid else "桥没有对上开发实例"
        if why:
            for label in UI_LABELS:
                skip(label, why)
        else:
            call("POST", "/navigate", {"url": "desire://capabilities"})
            # 能力页工具行是 LazyVStack（350 行只建视口附近）：先把目标行滚进树。
            ax(pid, "reveal", f"agent.tool.mode.{TOOL}")
            ok("能力页有这个工具的权限选择器", wait_for(pid, f"agent.tool.mode.{TOOL}"))
            # 规则 → 界面：桥改三态，选择器显示对应档。
            set_rule(True, TOOL, decision="deny")
            ok("规则 deny 时显示「禁用」", wait_mode(pid, TOOL, "deny"), mode_value(pid, TOOL))
            set_rule(False, TOOL)
            ok("无规则时显示「询问」", wait_mode(pid, TOOL, "ask"), mode_value(pid, TOOL))
            set_rule(True, TOOL, decision="allow")
            ok("规则 allow 时显示「总是允许」", wait_mode(pid, TOOL, "allow"),
               mode_value(pid, TOOL))
            set_rule(False, TOOL)
            time.sleep(0.5)

            # 界面 → 规则：从 Picker 菜单选「禁用」→ 写 deny；再选「询问」→ 删规则。
            picked = pick_mode_via_menu(pid, TOOL, "Disabled")
            if picked is None:
                skip("界面选「禁用」写入 deny 规则", MENU_UNAVAILABLE_REASON)
                skip("界面选「询问」删掉全局规则", MENU_UNAVAILABLE_REASON)
            else:
                ok("界面选「禁用」写入 deny 规则",
                   wait_rule_decision(TOOL, "deny"), (picked, rule_decision(TOOL)))
                picked = pick_mode_via_menu(pid, TOOL, "Ask")
                ok("界面选「询问」删掉全局规则",
                   bool(picked) and not has_rule(TOOL), (picked, rules()))

            # 已禁用筛选片（标识不变）：只留 deny 行，收起常驻能力段。
            set_rule(True, TOOL, decision="deny")
            time.sleep(0.8)
            chip = has(pid, "agent.tools.disabledChip")
            ok("有禁用工具时标题栏出现「已禁用 N」", chip)
            ax(pid, "press", "agent.tools.disabledChip")
            time.sleep(0.8)
            other_shown = has(pid, f"agent.tool.mode.{SITE_TOOL}")
            abilities_shown = text_shown(pid, "Always-on abilities")
            ok("筛选片只留已禁用的行", not other_shown and has(pid, f"agent.tool.mode.{TOOL}"),
               other_shown)
            ok("筛选时收起常驻能力段", not abilities_shown, abilities_shown)
            ax(pid, "press", "agent.tools.disabledChip")
            time.sleep(0.8)
            top_back = text_shown(pid, "Always-on abilities")
            ax(pid, "reveal", f"agent.tool.mode.{SITE_TOOL}")
            ok("取消筛选后整页回来", top_back and has(pid, f"agent.tool.mode.{SITE_TOOL}"))

            # 关键工具（askUser）切禁用：先确认；取消不写规则，确认才写。
            set_rule(False, TOOL)
            ax(pid, "reveal", "agent.tool.mode.askUser")
            picked = pick_mode_via_menu(pid, "askUser", "Disabled")
            if picked is None:
                skip("禁用 askUser 先出确认：取消不写规则", MENU_UNAVAILABLE_REASON)
                skip("确认后写入 deny 规则、选择器显示「禁用」", MENU_UNAVAILABLE_REASON)
                skip("askUser 选回「询问」后规则删掉", MENU_UNAVAILABLE_REASON)
            else:
                time.sleep(1.0)
                pressed = press_named(pid, label_in_any_language("Cancel"))
                time.sleep(0.6)
                ok("禁用 askUser 先出确认：取消不写规则",
                   bool(pressed) and not has_rule("askUser")
                   and mode_state(pid, "askUser") == "ask",
                   (pressed, has_rule("askUser"), mode_value(pid, "askUser")))

                pick_mode_via_menu(pid, "askUser", "Disabled")
                time.sleep(1.0)
                pressed = press_named(pid, label_in_any_language("Turn Off"))
                time.sleep(0.6)
                ok("确认后写入 deny 规则、选择器显示「禁用」",
                   bool(pressed) and has_rule("askUser")
                   and mode_state(pid, "askUser") == "deny",
                   (pressed, has_rule("askUser"), mode_value(pid, "askUser")))

                pick_mode_via_menu(pid, "askUser", "Ask")
                time.sleep(0.6)
                ok("askUser 选回「询问」后规则删掉", not has_rule("askUser"),
                   (mode_value(pid, "askUser"), rules()))
        ok("全程没有占住前台", _activation["sustained"] is None, _activation["sustained"])
    finally:
        watch_stop[0] = True
        watcher.join(timeout=3)
        if bridge_up(timeout=2):
            cleanup_rules()

    failed = [label for label, good in checks if not good]
    print(f"\n工具开关 E2E：{len(checks) - len(failed)}/{len(checks)} 通过"
          + (f"，跳过 {len(skipped)} 项（界面段）" if skipped else ""))
    for label in failed:
        print("  -", label)
    if failed:
        return 1
    return 3 if skipped else 0


if __name__ == "__main__":
    sys.exit(main())
