#!/usr/bin/env python3
"""界面尾巴 E2E（v0.9.21 ⑦-1）：三处"核心已发、界面没接"的入口，只经无障碍树驱动。

用法：python3 tests/ui-tails-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh --lang en，或 run-targeted.sh --no-activate）；
调用方终端有「辅助功能」权限；屏幕没有锁定。后两项不具备时**自动跳过**（退出码 3，不是产品
失败）——锁屏时窗口的无障碍子树不物化，读不到任何界面元素（2026-12-13 实测）。
不占前台、不动鼠标键盘、不碰剪贴板、不弹真实菜单，并且**自证**这一点：运行期间每 150ms 读一次
桥 /state，实例连续在前台超过 1 秒即判失败并替它归还前台（应用侧守卫本该让后台实例"没借用就
留不住前台"，偶发的自我激活零点几秒就会自己让出，见 focus-loan-e2e）；启动时实例已经在前台的
（上次带 --activate 起的、或同一 bundle id 的旧实例退出时交了棒）直接跳过——在那种实例上跑，
"没抢前台"无从证明。

覆盖：
- Markdown 工作台（⑦-1c）：状态栏字数；查找条（计数 / 上一个 / 下一个 / 区分大小写 /
  整词 / 选区落点）；替换单处与全部替换各是一步撤销；保存落盘留 .bak；编辑器改动进状态。
- PPTX 查看器（⑦-1a）：⋯ 菜单的无障碍子项做复制 / 隐藏 / 移动 / 删除（带确认）；原地
  保存留 .pptx.bak；隐藏标记进界面；导出的 Markdown 跳过隐藏页；禁用态不写文件。
- PDF 查看器（⑦-1b）：头部导出菜单的涂黑副本（只栅格化有矩形的页、文字真没了）、没有
  矩形时的提示、文字水印（画上了）、打开密码（两次不一致禁用、加密副本可解锁）。

驱动方式（2026-12-13 实测，细则见 docs/AGENT-TESTING.md）：
- SwiftUI 的 Menu / contextMenu 闭合时菜单项不在无障碍树里，打开真菜单又会在屏幕上弹
  东西；用 accessibilityChildren 把同一组按钮挂成子元素，不打开菜单即可按下。
- 输入框经"聚焦 → 全选 → 插入"赋值，界面状态会跟着变；安全输入框不支持，密码草稿由
  DEBUG 桥 /diag/pdf-lock 预设。
- 另存面板由 DEBUG 桥 /diag/save-panel 预设目标路径；撤销经 DEBUG 桥 /diag/undo。
- 断言落在数据层（文件内容、哈希、页数、像素），界面只用来驱动与读状态。
"""
import hashlib
import json
import os
import pathlib
import shutil
import subprocess
import sys
import threading
import time
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import dev_pid, guard_single_dev_instance, instance_data_dir  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent
BASE = "http://127.0.0.1:8799"
AX_TOOL = "/tmp/desire-axfield"
PDF_TOOL = "/tmp/desire-pdf-tails-fixture"
PASSWORD = "ui-tails-pw-42"
checks = []
# 界面文案跟着系统语言走：期望值从字符串目录按实例的实际语言取，断言不写死英文。
CATALOG = json.loads((ROOT / "apps/macos/Desire/Localizable.xcstrings").read_text(
    encoding="utf-8"))["strings"]
LANGUAGE = "en"


def catalog_value(key, language):
    unit = CATALOG.get(key, {}).get("localizations", {}).get(language, {})
    return (unit.get("stringUnit") or {}).get("value") or key


def detect_language(pid):
    """拿一个已知元素的对账判断界面语言（查找按钮的说明）。"""
    seen = ax(pid, "get", "md-find-toggle")[1]
    for language in ("zh-Hans", "zh-Hant"):
        if seen == catalog_value("Find (⌘F)", language):
            return language
    return "en"


def L(key):
    return catalog_value(key, LANGUAGE)


def fmt(key, *numbers):
    out = L(key)
    for number in numbers:
        out = out.replace("%lld", str(number), 1)
    return out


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


def build(source, target):
    """源码比二进制新就重编（改了工具不必手动清理）。"""
    if os.path.exists(target) and os.path.getmtime(target) >= os.path.getmtime(source):
        return True
    result = subprocess.run(["xcrun", "swiftc", "-O", source, "-o", target],
                            capture_output=True, text=True, timeout=180)
    return result.returncode == 0 and os.path.exists(target)


def ax(pid, *args):
    result = subprocess.run([AX_TOOL, str(pid), *args], capture_output=True, text=True, timeout=30)
    # 只去掉工具自己 print 的那一个换行：正文的结尾换行是内容，不能 strip。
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


def wait_until(predicate, timeout=20.0, interval=0.3):
    deadline = time.time() + timeout
    while time.time() < deadline:
        value = predicate()
        if value:
            return value
        time.sleep(interval)
    return predicate()


def press(pid, identifier, tolerant=False):
    """按下。`tolerant`：动作自己把元素关掉时（确认框 / 面板的按钮）无障碍会回一个
    错误码，但动作已经发生——这种情况以随后的数据层断言为准。"""
    code, out = ax(pid, "press", identifier)
    return code == 0 or (tolerant and "not found" not in out)


def set_text(pid, identifier, text):
    code, out = ax(pid, "set", identifier, text)
    return code == 0 and out.startswith("set "), out


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def screen_locked():
    """锁屏时最前面的应用是 loginwindow（桥 /state 的 focus.from 如实报出来）。"""
    return (call("GET", "/state", timeout=5).get("focus") or {}).get("from") == "com.apple.loginwindow"


def pdf(*args):
    result = subprocess.run([PDF_TOOL, *args], capture_output=True, text=True, timeout=60)
    return result.stdout.strip()


def deck_titles(path):
    """桥读回的放映顺序标题（含隐藏页）。"""
    markdown = call("POST", "/documents/presentation", {"path": str(path)}).get("markdown") or ""
    return [line[3:].split(" — ", 1)[-1] for line in markdown.split("\n") if line.startswith("## ")]


def slides_changed(path, expected, timeout=20.0):
    """结构操作要解包 / 重打包，等文件真的变了再断言。"""
    return bool(wait_until(lambda: deck_titles(path) == expected, timeout=timeout))


def editor_text(pid):
    return ax(pid, "get", "markdown-editor")[1]


def same_text(label, pid, expected):
    """编辑器正文与期望逐字相同；不同时把两边的开头原样打出来。"""
    actual = editor_text(pid)
    ok(label, actual == expected, f"实际 {actual[:70]!r} ≠ 期望 {expected[:70]!r}")


def open_file(path, marker=None):
    opened = call("POST", "/open-file", {"path": str(path)})
    if marker:
        return opened.get("routed") is True and wait_for(dev_pid(), marker, timeout=20)
    return opened.get("routed") is True


def markdown_section(pid, folder):
    note = folder / "notes.md"
    original = ("# Release notes\n\n"
                "TODO write the summary\n"
                "TODO check links\n"
                "Done first draft\n\n"
                "Some TODO items remain.\n")
    note.write_text(original, encoding="utf-8")
    ok("打开 .md 进工作台", open_file(note, "markdown-editor"))
    global LANGUAGE
    LANGUAGE = detect_language(pid)
    print(f"（界面语言：{LANGUAGE}）")
    stats = call("POST", "/markdown/stats", {"path": str(note)})
    ok("桥按 content 与按 path 统计一致（结尾换行不被裁）",
       call("POST", "/markdown/stats", {"content": original}) == stats)
    expected_stats = fmt("%lld words · %lld chars · %lld lines",
                         stats.get("words"), stats.get("characters"), stats.get("lines"))
    ok("状态栏字数·字符·行与核心一致", ax(pid, "get", "md-stats")[1] == expected_stats,
       f"实际 {ax(pid, 'get', 'md-stats')[1]!r} ≠ 期望 {expected_stats!r}")

    ok("⌘F 按钮打开查找条", press(pid, "md-find-toggle") and wait_for(pid, "md-find-query"))
    ok("查询为空时没有计数器", not has(pid, "md-find-counter"))
    typed, detail = set_text(pid, "md-find-query", "TODO")
    ok("给查找框赋值后计数 1/3", typed and ax(pid, "get", "md-find-counter")[1] == "1/3", detail)
    first = original.index("TODO")
    ok("第一个匹配在编辑器里被选中", ax(pid, "sel", "markdown-editor")[1] == f"{first}+4",
       ax(pid, "sel", "markdown-editor")[1])
    second = original.index("TODO", first + 1)
    ok("下一个 → 2/3 且选区跟着走",
       press(pid, "md-find-next") and ax(pid, "get", "md-find-counter")[1] == "2/3"
       and ax(pid, "sel", "markdown-editor")[1] == f"{second}+4")
    ok("上一个 → 回到 1/3",
       press(pid, "md-find-previous") and ax(pid, "get", "md-find-counter")[1] == "1/3")

    ok("区分大小写：todo 无匹配",
       press(pid, "md-find-case") and set_text(pid, "md-find-query", "todo")[0]
       and ax(pid, "get", "md-find-counter")[1] == L("No matches"))
    ok("区分大小写：TODO 仍是 3 处",
       set_text(pid, "md-find-query", "TODO")[0] and ax(pid, "get", "md-find-counter")[1] == "1/3")
    press(pid, "md-find-case")
    ok("整词开关不改变这里的计数", press(pid, "md-find-word")
       and set_text(pid, "md-find-query", "TODO")[0]
       and ax(pid, "get", "md-find-counter")[1] == "1/3")
    press(pid, "md-find-word")
    set_text(pid, "md-find-query", "TODO")

    ok("替换栏赋值", set_text(pid, "md-replace-text", "DONE")[0])
    # 经无障碍插进输入框的文字，撤销记录要到编辑会话结束才落栈，会排在正文替换的上面；
    # 先把焦点交回编辑器（相当于用户点回正文），撤销栈的顺序才与真实键入一致。
    ax(pid, "focus", "markdown-editor")
    ok("替换单处后计数 1/2",
       press(pid, "md-replace") and ax(pid, "get", "md-find-counter")[1] == "1/2")
    editor = ax(pid, "get", "markdown-editor")[1]
    ok("只替换了当前这一处", editor.count("DONE") == 1 and editor.count("TODO") == 2)
    next_offset = (original[:first] + "DONE" + original[first + 4:]).index("TODO")
    ok("当前匹配移到下一处", ax(pid, "sel", "markdown-editor")[1] == f"{next_offset}+4",
       ax(pid, "sel", "markdown-editor")[1])
    undone = call("POST", "/diag/undo", {})
    same_text("替换单处是一步撤销（回到原文）", pid, original)
    ok("撤销动作来自窗口的撤销管理器", undone.get("ok") is True, str(undone)[:120])

    ok("全部替换后无匹配", press(pid, "md-replace-all")
       and wait_until(lambda: ax(pid, "get", "md-find-counter")[1] == L("No matches"), timeout=5))
    replaced = original.replace("TODO", "DONE")
    same_text("全部匹配都替换了", pid, replaced)
    # 上一步已经撤销了"替换单处"，所以撤销全部撤销回去的是原文（撤销栈的正确行为）。
    call("POST", "/diag/undo", {})
    same_text("全部替换是一步撤销（一步回到替换前的原文）", pid, original)

    ok("关掉查找条", press(pid, "md-find-close") and not has(pid, "md-find-query"))
    # 重新打开后再全部替换一次，用于验证保存落盘
    press(pid, "md-find-toggle")
    wait_for(pid, "md-find-query")
    set_text(pid, "md-find-query", "TODO")
    set_text(pid, "md-replace-text", "DONE")
    ax(pid, "focus", "markdown-editor")
    press(pid, "md-replace-all")
    wait_until(lambda: editor_text(pid) == replaced, timeout=5)
    press(pid, "md-find-close")
    time.sleep(0.6)  # 关条时焦点是异步交回编辑器的
    ok("保存按钮可用", ax(pid, "enabled", "md-save")[1] == "1")
    press(pid, "md-save")
    saved = wait_until(lambda: note.read_text(encoding="utf-8") == replaced, timeout=5)
    ok("保存落盘", bool(saved))
    ok("保存留 .bak（= 原文）", sha(str(note) + ".bak") == hashlib.sha256(original.encode()).hexdigest())

    fresh = "TODO alpha\nTODO beta\n"
    typed, detail = set_text(pid, "markdown-editor", fresh)
    (folder / "fresh.md").write_text(fresh, encoding="utf-8")
    fresh_stats = call("POST", "/markdown/stats", {"path": str(folder / "fresh.md")})
    expected_stats = fmt("%lld words · %lld chars · %lld lines", fresh_stats.get("words"),
                         fresh_stats.get("characters"), fresh_stats.get("lines"))
    ok("编辑器里的改动进了编辑器本体", typed and wait_until(lambda: editor_text(pid) == fresh, timeout=5),
       f"{detail}；正文 {editor_text(pid)[:50]!r}")
    ok("编辑器里的改动进状态（字数跟着变）",
       wait_until(lambda: ax(pid, "get", "md-stats")[1] == expected_stats, timeout=5),
       f"实际 {ax(pid, 'get', 'md-stats')[1]!r} ≠ 期望 {expected_stats!r}")


def pptx_section(pid, folder):
    deck = folder / "deck.pptx"
    outline = ("# Tails Deck\n"
               "## Alpha\n- alpha body\n"
               "## Beta\n- beta body\n"
               "## Gamma\n- gamma body\n")
    exported = call("POST", "/documents/presentation/export", {"outline": outline, "path": str(deck)})
    ok("导出三页夹具", exported.get("ok") is True and deck.is_file(), str(exported)[:160])
    original_hash = sha(deck)
    ok("打开 .pptx 进查看器", open_file(deck, "slide-card-1"))
    menu_ids = ["slide-menu-2", "slide-duplicate-2", "slide-hide-2", "slide-show-2",
                "slide-up-2", "slide-down-2", "slide-delete-2"]
    ok("⋯ 菜单与六个操作是卡片的可按下的子元素",
       wait_for(pid, "slide-duplicate-2") and all(has(pid, i) for i in menu_ids))

    ok("复制第 2 页 → 4 页", press(pid, "slide-duplicate-2")
       and slides_changed(deck, ["Alpha", "Beta", "Beta", "Gamma"]))
    ok("原地保存留 .pptx.bak（= 原文件）",
       (folder / "deck.pptx.bak").is_file() and sha(str(deck) + ".bak") == original_hash)
    ok("界面重载为 4 张卡片", wait_for(pid, "slide-card-4", timeout=10) and not has(pid, "slide-card-5"))

    badge = L("Hidden slide")
    ok("隐藏第 3 页", press(pid, "slide-hide-3")
       and wait_until(lambda: badge in ax(pid, "tree", "slide-card-3", "1")[1], timeout=10))
    ok("隐藏标记只在被隐藏的卡片上", badge not in ax(pid, "tree", "slide-card-2", "1")[1])

    visible = folder / "visible.md"
    call("POST", "/diag/save-panel", {"path": str(visible)})
    ok("导出 Markdown（不弹另存面板）", press(pid, "pptx-export-markdown")
       and wait_until(visible.is_file, timeout=5))
    headings = [line for line in visible.read_text(encoding="utf-8").split("\n") if line.startswith("## ")]
    ok("导出的 Markdown 跳过隐藏页", len(headings) == 3 and sum("Beta" in h for h in headings) == 1,
       " | ".join(headings)[:160])

    before = sha(deck)
    press(pid, "slide-hide-3")
    time.sleep(1.2)
    ok("已隐藏的页再按「隐藏」不写文件（禁用态）", sha(deck) == before)

    ok("下移第 1 页", press(pid, "slide-down-1")
       and slides_changed(deck, ["Beta", "Alpha", "Beta", "Gamma"]))

    ok("删除前先出确认框", press(pid, "slide-delete-1") and wait_for(pid, "slide-delete-confirm"))
    ok("确认框写明要删的是幻灯片", ax(pid, "text", L("Delete this slide?"))[0] == 0,
       " | ".join(ax(pid, "texts", "-")[1].split("\n")[:6])[:200])
    before_delete = sha(deck)
    ok("确认后删除 → 3 页", press(pid, "slide-delete-confirm", tolerant=True)
       and slides_changed(deck, ["Alpha", "Beta", "Gamma"]))
    ok("删除前的文件留在 .pptx.bak", sha(str(deck) + ".bak") == before_delete)
    test = subprocess.run(["unzip", "-tq", str(deck)], capture_output=True, text=True, timeout=60)
    ok("原地保存后的包完整", test.returncode == 0, test.stdout.strip()[-120:])
    leftovers = [p.name for p in folder.iterdir() if p.name.startswith(".")]
    ok("没有残留的临时文件", not leftovers, str(leftovers))


def pdf_section(pid, folder):
    menu_ids = ["pdf-export-redacted", "pdf-export-flattened", "pdf-export-searchable",
                "pdf-export-watermark", "pdf-export-password"]

    # 先用没有矩形的 PDF：此时「导出涂黑副本」应当只提示、不写文件。
    plain = folder / "plain.pdf"
    subprocess.run(["xcrun", "swift", str(ROOT / "tests/tools/pdf-form-fixture.swift"),
                    str(plain), "--no-signature"], capture_output=True, text=True, timeout=120)
    untouched = folder / "untouched.pdf"
    ok("打开没有矩形的 PDF", plain.is_file() and open_file(plain, "pdf-export-menu"))
    ok("导出菜单的五项是可按下的子元素", all(has(pid, i) for i in menu_ids))
    call("POST", "/diag/save-panel", {"path": str(untouched)})
    press(pid, "pdf-export-redacted")
    time.sleep(1.2)
    ok("没有矩形时不弹确认、不写文件", not has(pid, "pdf-redact-confirm") and not untouched.exists())
    ok("提示先画矩形", ax(pid, "text", L("Draw rectangles over what to black out, then export again"))[0] == 0,
       " | ".join(ax(pid, "texts", "-")[1].split("\n")[-6:])[:240])

    secret = folder / "secret.pdf"
    pdf("make", str(secret))
    baseline = json.loads(pdf("ink", str(secret), "1"))
    ok("打开带矩形批注的 PDF", open_file(secret, "pdf-export-menu"))
    source_hash = sha(secret)

    redacted = folder / "redacted.pdf"
    call("POST", "/diag/save-panel", {"path": str(redacted)})
    ok("涂黑先出确认框", press(pid, "pdf-export-redacted") and wait_for(pid, "pdf-redact-confirm"))
    press(pid, "pdf-redact-confirm", tolerant=True)
    ok("涂黑副本写出（不弹另存面板）", wait_until(redacted.is_file, timeout=15))
    ok("源文件不变", sha(secret) == source_hash)
    ok("有矩形的页：文字真没了", pdf("text", str(redacted), "1").strip() == "")
    ok("没有矩形的页：文字原样保留", "page 2" in pdf("text", str(redacted), "2"))
    ink = json.loads(pdf("ink", str(redacted), "1"))
    ok("有矩形的页：黑块画上了", ink["black"] > baseline["black"] * 2,
       f"{baseline['black']:.4f} → {ink['black']:.4f}")

    watermarked = folder / "watermarked.pdf"
    call("POST", "/diag/save-panel", {"path": str(watermarked)})
    ok("打开水印面板", press(pid, "pdf-export-watermark") and wait_for(pid, "watermark-apply"))
    ok("水印文字默认 DRAFT", ax(pid, "get", "watermark-text")[1] == "DRAFT")
    ok("改水印文字", set_text(pid, "watermark-text", "INTERNAL")[0]
       and ax(pid, "get", "watermark-text")[1] == "INTERNAL")
    press(pid, "watermark-apply", tolerant=True)
    ok("水印副本写出", wait_until(watermarked.is_file, timeout=15))
    ok("水印副本页数不变", pdf("pages", str(watermarked)) == pdf("pages", str(secret)))
    ok("水印副本是重绘过的图片页（文字不再可选）", pdf("text", str(watermarked), "1").strip() == "")
    ink = json.loads(pdf("ink", str(watermarked), "1"))
    ok("水印画上了", ink["midGray"] > baseline["midGray"] + 0.002,
       f"{baseline['midGray']:.4f} → {ink['midGray']:.4f}")
    ok("应用后面板关闭", not has(pid, "watermark-text"))

    call("POST", "/diag/pdf-lock", {"password": PASSWORD, "mismatch": True})
    ok("打开密码面板", press(pid, "pdf-export-password") and wait_for(pid, "lock-apply"))
    ok("两次不一致时按钮禁用", ax(pid, "enabled", "lock-apply")[1] == "0")
    press(pid, "lock-cancel", tolerant=True)
    time.sleep(0.6)
    ok("取消后面板关闭", not has(pid, "lock-password"))

    preset = call("POST", "/diag/pdf-lock", {"password": PASSWORD})
    ok("预设密码的回执不含密码", PASSWORD not in json.dumps(preset))
    locked = folder / "locked.pdf"
    call("POST", "/diag/save-panel", {"path": str(locked)})
    ok("再次打开密码面板", press(pid, "pdf-export-password") and wait_for(pid, "lock-apply"))
    ok("两次一致时按钮可用", ax(pid, "enabled", "lock-apply")[1] == "1")
    press(pid, "lock-apply", tolerant=True)
    ok("加密副本写出", wait_until(locked.is_file, timeout=15))
    state = json.loads(pdf("lock", str(locked), PASSWORD))
    ok("加密副本：无密码打不开、有密码能开",
       state.get("lockedWithoutPassword") is True and state.get("unlockedWithPassword") is True, str(state))
    ok("源文件始终没变", sha(secret) == source_hash)


def skip_reason(pid, active_check=True):
    """环境不具备的原因（None = 可以跑）。`active_check`：实例此刻在前台也算——只在开跑前查；
    运行中途"占住前台"走失败（见 watch_activation），不算环境问题。"""
    if screen_locked():
        return "屏幕已锁定，读不到界面的无障碍树"
    code, out = ax(pid, "ping", "-")
    if code != 0:
        return f"读不到实例的窗口列表，多半是调用方没有「辅助功能」权限（{out}）"
    if active_check and instance_active():
        return "实例此刻是活动应用（启动时带了 --activate，或接了上一个实例的前台）"
    return None


# 不抢前台的闸。应用侧已有守卫：后台启动的实例没借用就**留不住**前台——成了活动应用会立刻
# 还给上一个应用（focus-loan-e2e 验证）。2026-12-13 实测，经无障碍按下按钮、弹出对话框时
# AppKit 会偶发地把后台实例自己带到前台，所以这里盯的不是"被激活过"，而是**占住**：
# 连续在前台超过 1 秒才算抢到了用户的前台（守卫失效，或根本没装）。兜底：真占住了就替它归还。
_activation = {"strays": 0, "since": None, "sustained": None}
SUSTAINED_SECONDS = 1.0


def instance_active():
    try:
        return bool(call("GET", "/state", timeout=5).get("isActive"))
    except Exception:
        return False


def return_foreground():
    """把前台还给桥记着的"上一个应用"。桥的 /app/focus release 只归还借来的前台，这里没借，
    所以直接激活那个应用（没有记录、或上一个就是锁屏时什么都不做）。"""
    try:
        target = (call("GET", "/state", timeout=5).get("focus") or {}).get("from")
    except Exception:
        return
    if target and target != "com.apple.loginwindow":
        subprocess.run(["open", "-b", target], capture_output=True, timeout=15)


def watch_activation(stop):
    while not stop[0]:
        if instance_active():
            if _activation["since"] is None:
                _activation["since"] = time.time()
                _activation["strays"] += 1
            elif _activation["sustained"] is None \
                    and time.time() - _activation["since"] > SUSTAINED_SECONDS:
                _activation["sustained"] = time.strftime("%H:%M:%S")
                return_foreground()
        else:
            _activation["since"] = None
        time.sleep(0.15)


def main() -> int:
    if not guard_single_dev_instance():
        return 2
    data_dir = instance_data_dir()
    if not data_dir:
        print("✗ 需要封闭实例（tools/launch-hermetic.sh --fresh --lang en）")
        return 2
    if not build(str(ROOT / "tools/axfield.swift"), AX_TOOL) \
            or not build(str(ROOT / "tests/tools/pdf-tails-fixture.swift"), PDF_TOOL):
        print("✗ 工具编译失败（需要 swiftc）")
        return 2
    pid = dev_pid()
    if not pid:
        print("✗ 找不到开发实例")
        return 2
    skip = skip_reason(pid)
    if skip:
        print(f"SKIP：{skip}——解锁 / 满足条件后重跑（不计失败，也不代表通过）")
        return 3

    folder = pathlib.Path(data_dir) / f"ui-tails-{uuid.uuid4().hex[:8]}"
    folder.mkdir(parents=True, exist_ok=True)
    interrupted = None
    stop = [False]
    threading.Thread(target=watch_activation, args=(stop,), daemon=True).start()
    try:
        for section in (markdown_section, pptx_section, pdf_section):
            # 运行中途实例占住了前台：后面的"后台驱动"不再成立，停下，末尾记一条失败。
            if _activation["sustained"]:
                break
            # 跑到一半屏幕锁了：后面读不到界面，如实停下并报跳过（已经失败的照常算失败）。
            if checks and (reason := skip_reason(pid, active_check=False)):
                interrupted = reason
                break
            section(pid, folder)
    finally:
        stop[0] = True
        shutil.rmtree(folder, ignore_errors=True)

    if interrupted:
        done = sum(1 for _, passed in checks if passed)
        print(f"\nSKIP：跑到一半{interrupted}（已跑 {done}/{len(checks)} 项通过）——解锁后重跑")
        return 3 if done == len(checks) else 1

    focus = call("GET", "/state").get("focus") or {}
    longest = focus.get("maxStrayMs") or 0
    unreturned = focus.get("strayUnreturned") or 0
    if _activation["strays"]:
        print(f"ℹ 运行中被激活 {_activation['strays']} 次，实例都自己让出了"
              f"（应用侧记的最长一次 {longest}ms）")
    ok("实例没有占住前台（意外被激活也会自己让出）",
       _activation["sustained"] is None and not instance_active() and longest < 1000 and unreturned == 0,
       f"{_activation['sustained'] or ''} 时实例占住前台超过 {SUSTAINED_SECONDS:g}s，已替它归还"
       f"（最长 {longest}ms、未还回 {unreturned} 次）——是应用侧守卫没生效，或某一步真的抢了前台")

    failed = [label for label, passed in checks if not passed]
    print(f"\n界面尾巴 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
