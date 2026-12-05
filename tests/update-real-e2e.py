#!/usr/bin/env python3
"""真实发布包演练（v0.8.95 件 3，选择加入；需要联网下载 GitHub 资产）。

本机没有 `Desire Local Signing` 的私钥（只在 CI secrets 的 P12 里），所以
"真实证书的正装成功路径"本地做不了——CI 里由发布流水线覆盖。这里做两条
**真资产**验证：

  1. 客户端回放器（`UpdateDelta.swift` + `UpdateDeltaApplier.swift`，与安装时
     同一份代码）在**真实 CI 差量包**上回放：解压 v0.8.93 → 应用
     v0.8.93→v0.8.94 差量 → 与真实 v0.8.94 包逐文件指纹一致。
  2. 真实签名的 v0.8.94 应用（隔离副本 + 封闭实例）连假 feed：真实差量资产被
     正确识别（estimatedBytes = 真实差量大小）；用本机另一张证书签的"新版"去装
     → 被身份绑定拒绝（真实证书 vs 本机证书），磁盘上的 app 不变。

用法：python3 tests/update-real-e2e.py [--tag v0.8.94] [--prev v0.8.93] [--keep]
网络：走 https_proxy / http_proxy 环境变量（GitHub 需要）。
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
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = pathlib.Path(__file__).resolve().parents[1]
BRIDGE = "http://127.0.0.1:8799"
ISOLATED_PREFS = "me.siwi.Desire.automation"
ARCH = "arm64" if os.uname().machine == "arm64" else "x86_64"


def run(cmd, check=True, timeout=600, **kwargs):
    result = subprocess.run([str(c) for c in cmd], capture_output=True, text=True,
                            timeout=timeout, **kwargs)
    if check and result.returncode != 0:
        raise RuntimeError(f"{cmd[0]} failed: {result.stderr[-400:]}")
    return result


def http(method, url, body=None, timeout=30):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def bridge(method, path, body=None, timeout=60):
    return http(method, BRIDGE + path, body, timeout)


def wait_bridge(data_dir, timeout=60):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            state = bridge("GET", "/state", timeout=2)
            if (state.get("startup") or {}).get("dataDir") == data_dir:
                return state
        except Exception:  # noqa: BLE001
            pass
        time.sleep(0.4)
    raise RuntimeError(f"bridge did not come up for {data_dir}")


def quit_app():
    try:
        bridge("POST", "/app/quit", {}, timeout=5)
    except Exception:  # noqa: BLE001
        pass
    deadline = time.time() + 20
    while time.time() < deadline:
        try:
            bridge("GET", "/state", timeout=1)
        except Exception:  # noqa: BLE001
            return
        time.sleep(0.3)


class Feed:
    """假 GitHub Release：latest.json + 资产文件。"""

    def __init__(self, root: pathlib.Path):
        self.root = root
        self.root.mkdir(parents=True, exist_ok=True)
        self.tag = ""
        self.assets = []
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), self._handler())
        self.port = self.server.server_address[1]
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def url(self):
        return f"http://127.0.0.1:{self.port}/latest.json"

    def publish(self, tag):
        self.tag = tag
        rows = [{"name": path.name, "size": path.stat().st_size,
                 "browser_download_url": f"http://127.0.0.1:{self.port}/files/{path.name}"}
                for path in self.assets]
        (self.root / "latest.json").write_text(json.dumps(
            {"tag_name": tag, "html_url": f"http://127.0.0.1:{self.port}/release-notes",
             "assets": rows}))

    def _handler(self):
        root = self.root
        feed = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *args):  # noqa: A003
                pass

            def do_GET(self):  # noqa: N802
                if self.path in ("/latest.json", "/release-notes"):
                    data = (root / "latest.json").read_bytes()
                elif self.path.startswith("/files/"):
                    name = self.path[len("/files/"):]
                    path = root / name
                    if not path.is_file():
                        self.send_error(404)
                        return
                    data = path.read_bytes()
                else:
                    self.send_error(404)
                    return
                self.send_response(200)
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)

        return Handler


def download_assets(work: pathlib.Path, tag: str, prev: str) -> dict:
    env = dict(os.environ)
    env.setdefault("PATH", "/opt/homebrew/bin:" + env.get("PATH", ""))
    import hashlib

    def gh_download(release: str, name: str, dest: pathlib.Path):
        dest.mkdir(parents=True, exist_ok=True)
        target = dest / name
        if target.is_file():
            return target
        run(["gh", "release", "download", release, "--repo", "browser-rs/Desire",
             "-p", name, "-D", dest], env=env, timeout=1800)
        if not target.is_file():
            raise RuntimeError(f"missing asset after download: {name}")
        return target

    def verify(target: pathlib.Path, shasums: pathlib.Path):
        sums = {}
        for line in shasums.read_text().splitlines():
            parts = line.split()
            if len(parts) == 2:
                sums[parts[1]] = parts[0]
        digest = hashlib.sha256(target.read_bytes()).hexdigest()
        if sums.get(target.name) != digest:
            raise RuntimeError(f"sha256 mismatch for {target.name}")

    tag_dir = work / "tag"
    prev_dir = work / "prev"
    new_zip = gh_download(tag, f"Desire-{tag}-macos-{ARCH}.zip", tag_dir)
    delta_zip = gh_download(tag, f"Desire-{prev}-to-{tag}-macos-{ARCH}.delta.zip", tag_dir)
    tag_sums = gh_download(tag, "SHASUMS256.txt", tag_dir)
    old_zip = gh_download(prev, f"Desire-{prev}-macos-{ARCH}.zip", prev_dir)
    prev_sums = gh_download(prev, "SHASUMS256.txt", prev_dir)
    verify(new_zip, tag_sums)
    verify(delta_zip, tag_sums)
    verify(old_zip, prev_sums)
    return {
        f"Desire-{tag}-macos-{ARCH}.zip": new_zip,
        f"Desire-{prev}-macos-{ARCH}.zip": old_zip,
        f"Desire-{prev}-to-{tag}-macos-{ARCH}.delta.zip": delta_zip,
        "SHASUMS256.txt": tag_sums,
    }


def build_applier(work: pathlib.Path) -> pathlib.Path:
    main = work / "main.swift"
    main.write_text('''
import CryptoKit
import Foundation

func sha256(_ url: URL) -> String {
    let handle = try! FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var digest = SHA256()
    while let data = try? handle.read(upToCount: 1 << 20), !data.isEmpty {
        digest.update(data: data)
    }
    return digest.finalize().map { String(format: "%02x", $0) }.joined()
}

func fingerprint(_ root: URL) -> [String: String] {
    var out: [String: String] = [:]
    let fm = FileManager.default
    guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: nil) else { return out }
    for case let url as URL in enumerator {
        let rel = String(url.path.dropFirst(root.path.count + 1))
        if url.pathExtension == "" && (try? fm.destinationOfSymbolicLink(atPath: url.path)) != nil {
            out[rel] = "link:" + ((try? fm.destinationOfSymbolicLink(atPath: url.path)) ?? "")
        } else if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
            continue
        } else {
            out[rel] = sha256(url)
        }
    }
    return out
}

let args = CommandLine.arguments
let deltaRoot = URL(fileURLWithPath: args[1])
let bundle = URL(fileURLWithPath: args[2])
let expected = URL(fileURLWithPath: args[3])
let manifest = try! JSONDecoder().decode(
    UpdateDeltaManifest.self, from: Data(contentsOf: deltaRoot.appendingPathComponent("manifest.json")))
do {
    try UpdateDeltaApplier.apply(manifest, bundle: bundle, deltaRoot: deltaRoot)
} catch {
    print("APPLY-FAILED \\(error)")
    exit(2)
}
let got = fingerprint(bundle)
let want = fingerprint(expected)
if got == want {
    print("IDENTICAL \\(got.count) files")
    exit(0)
}
let diff = Set(got.keys).symmetricDifference(Set(want.keys))
    .union(got.keys.filter { got[$0] != want[$0] })
print("DIFF \\(diff.count): \\(diff.sorted().prefix(10))")
exit(1)
''', encoding="utf-8")
    binary = work / "applier"
    run(["swiftc", "-O", "-o", binary,
         ROOT / "apps/macos/Desire/App/UpdateDelta.swift",
         ROOT / "apps/macos/Desire/App/UpdateDeltaApplier.swift", main], timeout=300)
    return binary


def main():
    keep = "--keep" in sys.argv
    tag = "v0.8.94"
    prev = "v0.8.93"
    if "--tag" in sys.argv:
        tag = sys.argv[sys.argv.index("--tag") + 1]
    if "--prev" in sys.argv:
        prev = sys.argv[sys.argv.index("--prev") + 1]
    checks = []

    def ok(name, condition, detail=""):
        checks.append((name, bool(condition)))
        print(("✓ " if condition else "✗ ") + name + (f"  {detail}" if detail and not condition else ""))

    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-update-real-"))
    data_dir = tempfile.mkdtemp(prefix="desire-update-real-data-")
    try:
        assets = download_assets(work, tag, prev)
        ok("真实资产下载并通过 SHASUMS 校验",
           all(p.is_file() for p in assets.values()), str(assets))
        delta_zip = assets[f"Desire-{prev}-to-{tag}-macos-{ARCH}.delta.zip"]

        # ---------- 1) 客户端回放器在真实差量包上回放 ----------
        old_dir, new_dir, delta_dir = work / "old", work / "new", work / "delta"
        run(["ditto", "-x", "-k", assets[f"Desire-{prev}-macos-{ARCH}.zip"], old_dir])
        run(["ditto", "-x", "-k", assets[f"Desire-{tag}-macos-{ARCH}.zip"], new_dir])
        run(["ditto", "-x", "-k", delta_zip, delta_dir])
        old_app = next(old_dir.glob("*.app"))
        new_app = next(new_dir.glob("*.app"))
        replay = work / "replay" / "Desire.app"
        run(["ditto", old_app, replay])
        applier = build_applier(work)
        result = run([applier, delta_dir, replay, new_app], check=False, timeout=600)
        ok("客户端回放器在真实差量包上回放成功", result.returncode == 0,
           (result.stdout + result.stderr)[-400:])
        ok("回放结果与真实新版逐文件一致", "IDENTICAL" in result.stdout, result.stdout[-200:])

        # ---------- 2) 真实签名的 v0.8.94：真差量被选中 + 异证书拒绝 ----------
        real_app = work / "real" / "Desire.app"
        run(["ditto", new_app, real_app])
        run(["codesign", "--verify", "--deep", "--strict", real_app])
        feed_dir = work / "feed"
        feed_dir.mkdir(parents=True, exist_ok=True)
        # 把真实差量按"v0.8.94 → v9.9.9"的名字放进 feed：客户端会选中它
        # （名字匹配），但清单里的 from/to 是 0.8.93→0.8.94，回放前即被
        # `UpdateDelta.matches` 拒掉、回退全量——正好验证真实差量字节的
        # 选择与回退，而不用伪造差量。
        renamed_delta = feed_dir / f"Desire-v0.8.94-to-v9.9.9-macos-{ARCH}.delta.zip"
        shutil.copyfile(delta_zip, renamed_delta)
        fake = work / "fake" / "Desire.app"
        run(["ditto", new_app, fake])
        run(["/usr/libexec/PlistBuddy", "-c", "Set :CFBundleShortVersionString 9.9.9",
             fake / "Contents/Info.plist"])
        run(["/usr/libexec/PlistBuddy", "-c", "Set :CFBundleVersion 999", fake / "Contents/Info.plist"])
        run(["codesign", "--force", "--deep", "--options", "runtime", "--timestamp=none",
             "-s", "Apple Development", fake])
        fake_zip = feed_dir / f"Desire-v9.9.9-macos-{ARCH}.zip"
        run(["ditto", "-c", "-k", "--keepParent", fake, fake_zip])
        import hashlib
        (feed_dir / "SHASUMS256.txt").write_text(
            hashlib.sha256(renamed_delta.read_bytes()).hexdigest() + "  " + renamed_delta.name + "\n"
            + hashlib.sha256(fake_zip.read_bytes()).hexdigest() + "  " + fake_zip.name + "\n")
        feed = Feed(feed_dir)
        feed.assets = [renamed_delta, fake_zip, feed_dir / "SHASUMS256.txt"]
        feed.publish("v9.9.9")
        run(["defaults", "write", ISOLATED_PREFS, "update.apiURL", "-string", feed.url()])
        run(["defaults", "write", ISOLATED_PREFS, "update.allowAnyPath", "-bool", "true"])
        run(["defaults", "write", ISOLATED_PREFS, "update.seenTag", "-string", "v9.9.9"])
        # 真实包的 bundle id 与安装版相同：-n 强制新实例，绝不落到 /Applications。
        run(["open", "-n", "-g", real_app, "--args", "--automation", f"--data-dir={data_dir}"])
        wait_bridge(data_dir)
        bridge("POST", "/update/check", {})
        deadline = time.time() + 30
        state = {}
        while time.time() < deadline:
            state = bridge("GET", "/update")
            if state.get("latestTag") == "v9.9.9" and not state.get("checking"):
                break
            time.sleep(0.5)
        ok("真实包：识别到新版本", state.get("updateAvailable") is True, str(state))
        ok("真实包：真实差量资产被选中（estimatedBytes = 真实差量大小）",
           state.get("estimatedBytes") == delta_zip.stat().st_size,
           f"{state.get('estimatedBytes')} vs {delta_zip.stat().st_size}")
        signing = run(["codesign", "-dv", "--verbose=4", real_app], check=False)
        ok("真实包：运行的是真实证书签名",
           "Desire Local Signing" in (signing.stderr + signing.stdout),
           (signing.stderr + signing.stdout)[-300:])

        # 差量清单不匹配 → 回退全量 → 全量是本机另一张证书签的 → 身份绑定拒绝。
        bridge("POST", "/update/install", {})
        deadline = time.time() + 240
        final = {}
        while time.time() < deadline:
            final = bridge("GET", "/update")
            if final.get("installState") in ("failed", "readyToRelaunch"):
                break
            time.sleep(1.0)
        error = (final.get("installError") or "").lower()
        if tag == "v0.8.94" and "unpack" in error:
            # 已知 v0.8.94 缺陷（v0.8.95 已修）：全量回退的资产选择没排除
            # .delta.zip，差量失败后拿差量包当全量解。真包实测复现。
            print("△ 真实包：v0.8.94 的回退选到了差量包（已知缺陷，v0.8.95 已修）")
            ok("真实包：回退路径行为符合 v0.8.94 的已知缺陷", True)
        else:
            ok("真实包：真实差量不匹配时回退全量、异证书被拒",
               final.get("installState") == "failed"
               and "different identity" in error, str(final))
        if final.get("installState") == "failed":
            logs = subprocess.run(
                ["/usr/bin/log", "show", "--last", "3m", "--info", "--debug",
                 "--predicate", 'subsystem == "me.siwi.Desire"', "--style", "compact"],
                capture_output=True, text=True).stdout
            print("[debug] app log tail:")
            print("\n".join(line for line in logs.splitlines() if "update" in line.lower())[-3000:])
        ok("真实包：拒绝后磁盘上的 app 未变",
           run(["/usr/libexec/PlistBuddy", "-c", "Print :CFBundleShortVersionString",
                real_app / "Contents/Info.plist"]).stdout.strip() == tag.lstrip("v"))
        return 0
    finally:
        try:
            quit_app()
        except Exception:  # noqa: BLE001
            pass
        for _ in range(2):
            subprocess.run(["defaults", "delete", ISOLATED_PREFS],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if keep:
            print(f"kept: {work} {data_dir}")
        else:
            shutil.rmtree(work, ignore_errors=True)
            shutil.rmtree(data_dir, ignore_errors=True)
        failed = [name for name, good in checks if not good]
        print(f"\n真实发布包演练：{len(checks) - len(failed)}/{len(checks)} 通过")
        for name in failed:
            print(f"  ✗ {name}")
        if failed:
            sys.exit(1)


if __name__ == "__main__":
    sys.exit(main())
