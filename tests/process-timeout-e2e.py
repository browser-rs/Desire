#!/usr/bin/env python3
"""子进程等待超时定向检查（v0.9.21 ⑧-1）。

纯逻辑段（不需要应用）：把 App/ProcessTimeout.swift 和一段测试程序编成可执行文件实测——
  • 吞掉 SIGTERM 的子进程：1 秒超时 → terminate → 2 秒宽限 → SIGKILL，标记 timedOut；
  • 子进程往 stderr / stdout 各写 200KB（超过 64KB 管道缓冲）后正常退出：不假超时、内容完整；
  • discardStderr 生效；非零退出的状态与 stderr 原样返回；启动失败不是 timedOut；
  • wait(for:)：自带读线程的调用方（端上扩展宿主）用的有界等待。
接线段（应用以 --automation 运行，Debug 构建；桥 /diag/tool-chain 仅 DEBUG）：
  • zipFiles → ditto（后台执行、120 秒上限）：打包成功、产物 unzip -t 通过；
  • exportPageAudio → afconvert（按输入时长给上限）：m4a 落盘；
  • analyzeMedia → ffprobe（30 秒上限）：探测到音频轨。
用法：python3 tests/process-timeout-e2e.py
"""
import glob
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.request

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
BASE = os.environ.get("DESIRE_BASE", "http://127.0.0.1:8799")
res = []


def check(name, ok, detail=""):
    res.append((name, bool(ok)))
    print(("PASS " if ok else "FAIL ") + name + (" — " + str(detail) if detail and not ok else ""))


def call(path, payload=None, timeout=90):
    data = json.dumps(payload).encode() if payload is not None else None
    req = urllib.request.Request(BASE + path, data=data,
                                 headers={"Content-Type": "application/json"}) if data else BASE + path
    with urllib.request.urlopen(req, timeout=timeout) as response:
        return json.load(response)


def chain(steps, on_error=None):
    payload = {"steps": steps}
    if on_error:
        payload["onError"] = on_error
    return call("/diag/tool-chain", payload)


SWIFT_MAIN = r'''
import Foundation

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print((ok ? "PASS " : "FAIL ") + name + (detail.isEmpty ? "" : " — " + detail))
    if !ok { failures += 1 }
}

let sh = URL(fileURLWithPath: "/bin/sh")
let big = "/usr/bin/head -c 200000 /dev/zero | /usr/bin/tr '\\0' x"

// 1) 超时：吞掉 SIGTERM 的进程 → terminate → 宽限 → SIGKILL
let timeoutStarted = Date()
do {
    let out = try ProcessTimeout.run(executable: sh, arguments: ["-c", "trap \"\" TERM; sleep 6"], timeout: 1)
    check("ProcessTimeout：超时应抛错", false, "没有抛错，status \(out.status)")
} catch let failure as ProcessTimeout.Failure {
    let elapsed = Date().timeIntervalSince(timeoutStarted)
    check("ProcessTimeout：超时标记 timedOut", failure.timedOut, failure.message)
    check("ProcessTimeout：消息含秒数", failure.message.contains("timed out after 1s"), failure.message)
    check("ProcessTimeout：SIGTERM 不退时约 3–4 秒内升级到 SIGKILL",
          elapsed >= 2.5 && elapsed < 6, String(format: "%.1fs", elapsed))
} catch {
    check("ProcessTimeout：超时抛出 Failure", false, "\(error)")
}

// 2) 管道排空：200KB 输出（超过管道缓冲）不假超时、内容完整
do {
    let out = try ProcessTimeout.run(executable: sh, arguments: ["-c", big + " >&2"], timeout: 30)
    check("ProcessTimeout：stderr 200KB 不假超时、内容完整",
          out.status == 0 && out.stderr.utf8.count == 200_000,
          "status \(out.status), \(out.stderr.utf8.count) bytes")
} catch {
    check("ProcessTimeout：stderr 200KB 不假超时、内容完整", false, "\(error)")
}
do {
    let out = try ProcessTimeout.run(executable: sh, arguments: ["-c", big], timeout: 30,
                                     captureStdout: true)
    check("ProcessTimeout：stdout 200KB 不假超时、内容完整",
          out.status == 0 && out.stdout.count == 200_000,
          "status \(out.status), \(out.stdout.count) bytes")
} catch {
    check("ProcessTimeout：stdout 200KB 不假超时、内容完整", false, "\(error)")
}
do {
    let out = try ProcessTimeout.run(executable: sh, arguments: ["-c", big + " >&2"], timeout: 30,
                                     discardStderr: true)
    check("ProcessTimeout：discardStderr 生效",
          out.status == 0 && out.stderr.isEmpty,
          "status \(out.status), \(out.stderr.utf8.count) bytes")
} catch {
    check("ProcessTimeout：discardStderr 生效", false, "\(error)")
}

// 3) 有界等待 wait(for:)：自带读线程的调用方用
let waitStarted = Date()
do {
    let process = Process()
    process.executableURL = sh
    process.arguments = ["-c", "trap \"\" TERM; sleep 4"]
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    let byItself = ProcessTimeout.wait(for: process, timeout: 1, grace: 1)
    let elapsed = Date().timeIntervalSince(waitStarted)
    check("ProcessTimeout.wait：吞 SIGTERM 的进程在宽限后被 SIGKILL",
          !byItself && elapsed < 4 && !process.isRunning, String(format: "%.1fs", elapsed))
} catch {
    check("ProcessTimeout.wait：吞 SIGTERM 的进程在宽限后被 SIGKILL", false, "\(error)")
}
do {
    let process = Process()
    process.executableURL = sh
    process.arguments = ["-c", "exit 0"]
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    check("ProcessTimeout.wait：自己退出返回 true", ProcessTimeout.wait(for: process, timeout: 5))
} catch {
    check("ProcessTimeout.wait：自己退出返回 true", false, "\(error)")
}

// 4) 非零退出：状态与 stderr 原样返回
do {
    let out = try ProcessTimeout.run(executable: sh, arguments: ["-c", "echo boom >&2; exit 3"], timeout: 10)
    check("ProcessTimeout：非零退出的状态与 stderr 原样返回",
          out.status == 3 && out.stderr.trimmingCharacters(in: .whitespacesAndNewlines) == "boom",
          "status \(out.status), stderr \(out.stderr.prefix(80))")
} catch {
    check("ProcessTimeout：非零退出的状态与 stderr 原样返回", false, "\(error)")
}

// 5) 启动失败：报 Failure，且不是 timedOut（调用方不会误删既有输出）
do {
    _ = try ProcessTimeout.run(executable: URL(fileURLWithPath: "/nonexistent/pt-tool"),
                               arguments: [], timeout: 1)
    check("ProcessTimeout：启动失败报 Failure 且不是 timedOut", false, "没有抛错")
} catch let failure as ProcessTimeout.Failure {
    check("ProcessTimeout：启动失败报 Failure 且不是 timedOut",
          !failure.timedOut && failure.message.hasPrefix("could not launch"), failure.message)
} catch {
    check("ProcessTimeout：启动失败报 Failure 且不是 timedOut", false, "\(error)")
}

exit(failures == 0 ? 0 : 1)
'''


def pure_part():
    work = tempfile.mkdtemp(prefix="process-timeout-")
    try:
        main = os.path.join(work, "main.swift")
        binary = os.path.join(work, "pt")
        with open(main, "w", encoding="utf-8") as handle:
            handle.write(SWIFT_MAIN)
        compiled = subprocess.run(
            ["swiftc", "-o", binary,
             os.path.join(ROOT, "apps/macos/Desire/App/ProcessTimeout.swift"), main],
            capture_output=True, text=True, timeout=300)
        check("纯逻辑：测试程序编译通过", compiled.returncode == 0, compiled.stderr[-400:])
        if compiled.returncode != 0:
            return
        ran = subprocess.run([binary], capture_output=True, text=True, timeout=120)
        for line in ran.stdout.splitlines():
            if line.startswith(("PASS ", "FAIL ")):
                res.append((line[5:], line.startswith("PASS ")))
            print(line)
        check("纯逻辑：测试程序退出码为 0", ran.returncode == 0, ran.stderr[-300:])
    finally:
        shutil.rmtree(work, ignore_errors=True)


def wiring_part():
    try:
        state = call("/state", timeout=5)
    except Exception as exc:
        print("app is not running with --automation:", exc)
        return 2
    data_dir = (state.get("startup") or {}).get("dataDir") or "/tmp"

    # zipFiles → ditto：先在工作区写一个小文件，再打包。
    result = chain([
        {"tool": "writeFile", "args": {"path": "pt-hello.txt", "content": "process-timeout beacon\n"}},
        {"tool": "zipFiles", "args": {"paths": ["pt-hello.txt"], "output": "pt-pack.zip"}},
    ], on_error="continue")
    text = result.get("text", "") or json.dumps(result, ensure_ascii=False)
    check("zipFiles：ditto 有界等待下打包成功",
          "[2] zipFiles ✓" in text and "2 succeeded" in text, text[:300])
    found = re.search(r"(/\S+pt-pack\.zip)", text)
    zips = [found.group(1)] if found else glob.glob(
        os.path.join(data_dir, "**", "pt-pack.zip"), recursive=True)
    check("zipFiles：产物存在", len(zips) >= 1 and os.path.exists(zips[0]), text[:300])
    if zips and os.path.exists(zips[0]):
        tested = subprocess.run(["unzip", "-t", zips[0]], capture_output=True, text=True, timeout=30)
        check("zipFiles：产物 unzip -t 通过", tested.returncode == 0, tested.stderr[-200:])

    # exportPageAudio → afconvert：页面要有可读段落。
    page = os.path.join(tempfile.mkdtemp(prefix="pt-page-"), "page.html")
    with open(page, "w", encoding="utf-8") as handle:
        handle.write("<html><body><p>First paragraph for the audio export.</p>"
                     "<p>Second paragraph follows here.</p><p>And a third one.</p></body></html>")
    call("/navigate", {"url": "file://" + page})
    import time
    time.sleep(1.5)
    result = chain([{"tool": "exportPageAudio", "args": {"maxParagraphs": 3}}])
    text = result.get("text", "") or json.dumps(result, ensure_ascii=False)
    match = re.search(r"Exported (\d+) paragraph\(s\) to ([^\n]+)", text)
    check("exportPageAudio：afconvert 有界等待下导出成功", match is not None, text[:300])
    if match:
        audio = match.group(2).strip()
        check("exportPageAudio：m4a 落盘", os.path.exists(audio), audio)
        result = chain([{"tool": "analyzeMedia", "args": {"path": audio}}])
        text = result.get("text", "") or json.dumps(result, ensure_ascii=False)
        check("analyzeMedia：ffprobe 有界等待下探测到音频轨",
              "[1] analyzeMedia ✓" in text and "audio" in text, text[:300])


def main():
    pure_part()
    wiring_part()
    failed = [name for name, ok in res if not ok]
    print(f"\nprocess-timeout：{len(res) - len(failed)}/{len(res)} 通过")
    for name in failed:
        print("  ✗", name)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
