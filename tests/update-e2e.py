#!/usr/bin/env python3
"""更新链路 E2E（v0.8.94 件 1/3）：假 Release feed + 隔离副本，绝不动 /Applications。

验证的是"应用内更新"这条最容易出事的链路：版本判定、架构选包、下载校验、
**代码签名校验**、替换与带参数重启。此前这条链路没有任何自动化测试。

做法：把当前的 Debug 构建复制一份到临时目录当"已安装的旧版"（bundle 路径不在
/Applications，按 tests/e2e_guard 的口径算开发实例），再改出"新版 9.9.9"的副本
（改版本号 + 加一个标记文件 + 重签名）打成 zip，由一个本地 HTTP 服务冒充
GitHub Releases。应用侧用既有两个钩子指过去：`update.apiURL`（feed）与
`update.allowAnyPath`（放行非 /Applications 的自更新），都写进封闭偏好域。

用例（每个都在同一个实例上跑，失败可重试）：

  1. 假 feed 给同版 → 不提示更新；`/update/install` 拒绝安装（"已是最新"）。
  2. 给旧版 → 不提示降级。
  3. 给新版 → `updateAvailable` 为真、选中的资产名带本机架构。
  4. 哈希对不上（SHASUMS 给全 0）→ 安装失败、原有 app 不动、临时目录不残留。
  5. 哈希对、但 app 包里有一个资源在签名后被改过 → **验签失败**、原有 app 不动。
  6. 正常的新版 → 替换成功、重签名校验通过、标记文件到位、重启后的实例仍带
     `--data-dir` / `--automation`（封闭实例更新后仍是封闭实例）、版本变 9.9.9。

依赖：当前 Debug 构建产物（`~/Library/Developer/Xcode/DerivedData/Desire-*/Build/
Products/Debug/Desire.app`）；ditto / codesign / plutil。实例后台启动、不占前台，
安装版开着也可以跑。

用法：python3 tests/update-e2e.py [--keep] [--verbose]
"""

import argparse
import glob
import http.server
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

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tests"))
import e2e_guard as guard  # noqa: E402

MB = 1024 * 1024

NEW_VERSION = "9.9.9"
NEW_TAG = f"v{NEW_VERSION}"
ARCH_TOKEN = "macos-arm64"
ZIP_NAME = f"Desire-{NEW_TAG}-{ARCH_TOKEN}.zip"

_opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def bridge_json(path: str, body: dict | None = None, timeout: float = 6):
    data = json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request(guard.BASE + path, data=data,
                                     headers={"Content-Type": "application/json"})
    with _opener.open(request, timeout=timeout) as response:
        raw = response.read().decode()
    return json.loads(raw) if raw else {}


# ---------- 小工具 ----------

def run(cmd, check=True, timeout=300):
    out = subprocess.run([str(c) for c in cmd], capture_output=True, text=True, timeout=timeout)
    if check and out.returncode != 0:
        raise RuntimeError(f"{' '.join(map(str, cmd))} → {out.returncode}\n{out.stderr[-800:]}")
    return out


def debug_app_path():
    hits = sorted(glob.glob(os.path.expanduser(
        "~/Library/Developer/Xcode/DerivedData/Desire-*/Build/Products/Debug/Desire.app")))
    return pathlib.Path(hits[0]) if hits else None


def app_arch_token(app: pathlib.Path) -> str:
    """按产物架构选资产名（与 UpdateChecker.assetArchToken 的编译期口径一致）。"""
    out = run(["lipo", "-archs", str(app / "Contents/MacOS/Desire")], check=False)
    archs = out.stdout.split()
    return "macos-arm64" if "arm64" in archs or not archs else "macos-x86_64"


def clone_tree(src: pathlib.Path, dst: pathlib.Path):
    dst.parent.mkdir(parents=True, exist_ok=True)
    run(["ditto", str(src), str(dst)])


def plist_value(app: pathlib.Path, key: str) -> str:
    out = run(["plutil", "-extract", key, "raw", "-o", "-", str(app / "Contents/Info.plist")])
    return out.stdout.strip()


def set_plist(app: pathlib.Path, key: str, value: str):
    run(["plutil", "-replace", key, "-string", value, str(app / "Contents/Info.plist")])


def sha256(path: pathlib.Path) -> str:
    out = run(["shasum", "-a", "256", str(path)])
    return out.stdout.split()[0]


def zip_app(app: pathlib.Path, out: pathlib.Path) -> str:
    run(["ditto", "-c", "-k", "--keepParent", str(app), str(out)])
    return sha256(out)


def adhoc_sign(app: pathlib.Path):
    """夹具统一 adhoc 签名：本机 Debug 产物带 Apple Development 证书，
    直接克隆会让"运行中 app 的身份"变成证书口径，与 adhoc 新包对不上。"""
    run(["codesign", "--force", "--deep", "-s", "-", str(app)])


def make_app(src: pathlib.Path, parent: pathlib.Path, version: str, marker: str,
             sign: bool, identity: dict | None = None,
             tamper_after_sign: bool = False) -> pathlib.Path:
    app = parent / "Desire.app"
    clone_tree(src, app)
    set_plist(app, "CFBundleShortVersionString", version)
    marker_path = app / "Contents/Resources/update-e2e-marker.txt"
    marker_path.write_text(marker + "\n")
    if sign:
        if identity is None:
            # adhoc 重签：本机开发构建没有签名身份。
            run(["codesign", "--force", "--deep", "-s", "-", str(app)])
        else:
            sign_app(app, identity)
    if tamper_after_sign:
        # 签名之后改一个资源：CodeResources 对不上 → codesign --verify 必失败。
        with marker_path.open("a") as handle:
            handle.write("tampered after signing\n")
    return app


# ---------- 临时签名身份（自签证书 + 临时钥匙串）----------
# 发布包用自签身份（Desire Local Signing），验签的身份绑定只能这样模拟：
# 运行中的 app 有证书 → 新包必须由**同一张证书**签；两张不同证书 → 拒绝。

def make_identity(work: pathlib.Path, name: str) -> dict:
    keychain = work / f"{name}.keychain-db"
    run(["security", "create-keychain", "-p", "e2e", str(keychain)])
    run(["security", "set-keychain-settings", "-lut", "21600", str(keychain)])
    run(["security", "unlock-keychain", "-p", "e2e", str(keychain)])
    key, crt, p12 = work / f"{name}.key", work / f"{name}.crt", work / f"{name}.p12"
    run(["/usr/bin/openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes",
         "-keyout", key, "-out", crt, "-days", "2", "-subj", f"/CN={name}",
         "-addext", "keyUsage=critical,digitalSignature",
         "-addext", "extendedKeyUsage=critical,codeSigning",
         "-addext", "basicConstraints=critical,CA:FALSE"])
    run(["/usr/bin/openssl", "pkcs12", "-export", "-inkey", key, "-in", crt,
         "-out", p12, "-passout", "pass:e2e", "-name", name])
    run(["security", "import", p12, "-k", keychain, "-P", "e2e",
         "-T", "/usr/bin/codesign", "-T", "/usr/bin/security"])
    run(["security", "set-key-partition-list", "-S", "apple-tool:,apple:,codesign",
         "-s", "-k", "e2e", keychain])
    return {"keychain": keychain, "name": name}


def sign_app(app: pathlib.Path, identity: dict):
    run(["codesign", "--force", "--deep", "--keychain", str(identity["keychain"]),
         "-s", identity["name"], str(app)])


def drop_identity(identity: dict):
    subprocess.run(["security", "delete-keychain", str(identity["keychain"])],
                   capture_output=True)


# ---------- 假 Release feed ----------

class Feed:
    """一个目录 + 一个线程里的 HTTP 服务，冒充 api.github.com 与资产下载。"""

    def __init__(self, root: pathlib.Path):
        self.root = root
        self.root.mkdir(parents=True, exist_ok=True)
        self.tag = ""
        self.release: dict = {}
        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), self._handler())
        self.port = self.server.server_address[1]
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)

    def start(self):
        self.thread.start()
        return self

    def stop(self):
        self.server.shutdown()

    def _asset_names(self):
        return [path.name for path in sorted(self.root.iterdir())
                if path.is_file() and path.name not in ("latest.json", "SHASUMS256.txt")]

    def publish(self, tag: str):
        self.tag = tag
        assets = [{"name": name, "size": (self.root / name).stat().st_size,
                   "browser_download_url": f"http://127.0.0.1:{self.port}/files/{name}"}
                  for name in self._asset_names()]
        assets.append({"name": "SHASUMS256.txt", "size": 0,
                       "browser_download_url": f"http://127.0.0.1:{self.port}/files/SHASUMS256.txt"})
        self.release = {"tag_name": tag,
                        "html_url": f"http://127.0.0.1:{self.port}/release-notes",
                        "assets": assets}
        (self.root / "latest.json").write_text(json.dumps(self.release))

    def reset_assets(self):
        for name in self._asset_names():
            (self.root / name).unlink()

    def add_asset(self, source: pathlib.Path, name: str | None = None) -> str:
        name = name or source.name
        shutil.copyfile(source, self.root / name)
        return name

    def write_shasums(self, overrides: dict | None = None):
        lines = []
        for name in self._asset_names():
            digest = (overrides or {}).get(name) or sha256(self.root / name)
            lines.append(f"{digest}  {name}\n")
        (self.root / "SHASUMS256.txt").write_text("".join(lines))

    def serve_zip(self, zip_path: pathlib.Path, sums_text: str | None = None):
        self.reset_assets()
        self.add_asset(zip_path, ZIP_NAME)
        self.write_shasums({ZIP_NAME: sums_text} if sums_text else None)

    def url(self) -> str:
        return f"http://127.0.0.1:{self.port}/latest"

    def _handler(self):
        root = self.root

        class Handler(http.server.BaseHTTPRequestHandler):
            def do_GET(self):  # noqa: N802
                if self.path.startswith("/latest"):
                    body = (root / "latest.json").read_bytes()
                    self.send_response(200)
                elif self.path.startswith("/files/"):
                    name = self.path[len("/files/"):].split("?")[0]
                    file = (root / name)
                    if not file.is_file():
                        self.send_response(404)
                        self.end_headers()
                        return
                    body = file.read_bytes()
                    self.send_response(200)
                else:
                    self.send_response(404)
                    self.end_headers()
                    return
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *args):
                pass

        return Handler


def build_bsdiff_tools(work: pathlib.Path) -> tuple[pathlib.Path, pathlib.Path]:
    """从 tools/third_party 现编 bsdiff / bspatch（macOS 只自带 bspatch）。"""
    bsdiff, bspatch = work / "bsdiff", work / "bspatch"
    common = ["-O2", "-include", "sys/types.h"]
    run(["cc", *common, ROOT / "tools/third_party/bsdiff/bsdiff.c", "-o", bsdiff, "-lbz2"])
    run(["cc", *common, ROOT / "tools/third_party/bsdiff/bspatch.c", "-o", bspatch, "-lbz2"])
    return bsdiff, bspatch


def corrupt_delta_manifest(delta_zip: pathlib.Path, out: pathlib.Path):
    """把一个补丁条目的基线哈希改坏：差量包自身哈希仍对得上，回放到一半才失败 →
    验证"差量失败回退全量"。"""
    import zipfile
    with zipfile.ZipFile(delta_zip) as source, zipfile.ZipFile(out, "w") as target:
        for info in source.infolist():
            data = source.read(info)
            if info.filename == "manifest.json":
                manifest = json.loads(data)
                for entry in manifest["files"]:
                    if entry["kind"] == "patch":
                        entry["oldSha256"] = "0" * 64
                        break
                data = json.dumps(manifest, separators=(",", ":")).encode()
            target.writestr(info, data)


# ---------- 偏好（封闭域）----------

def write_prefs(api_url: str):
    run(["defaults", "write", "me.siwi.Desire.automation", "update.apiURL", "-string", api_url])
    run(["defaults", "write", "me.siwi.Desire.automation", "update.allowAnyPath", "-bool", "true"])
    # 预先把目标标签记成"已通知"，避免测试触发系统通知授权弹窗（通知本身不属于
    # 这条链路的断言面；seenTag 只防重复通知，不影响"有没有更新"）。
    run(["defaults", "write", "me.siwi.Desire.automation", "update.seenTag", "-string", NEW_TAG])
    # v0.8.95 件 3：常开定时复查——测试把间隔调到 2 秒，验证"不点检查也能发现新版本"。
    run(["defaults", "write", "me.siwi.Desire.automation", "update.recheckSeconds", "-int", "2"])


def clear_prefs():
    # 整个隔离域删掉（与 tools/launch-hermetic.sh --fresh 同口径）：实例运行期间会往
    # 域里写自己的偏好（标签、窗口位置被守卫拦下、各类 last* 计数），只删我们写的
    # 三个键会把这些带进下一套测试。
    subprocess.run(["defaults", "delete", "me.siwi.Desire.automation"], capture_output=True)


# ---------- 桥 ----------

def update_state():
    try:
        return bridge_json("/update", timeout=4)
    except Exception:
        return None


def post(path: str, body: dict):
    return bridge_json(path, body, timeout=10)


def wait_until(fn, timeout: float, interval: float = 0.4):
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        try:
            last = fn()
            if last:
                return last
        except Exception:
            pass
        time.sleep(interval)
    return None


def recheck(tag: str, timeout: float = 30):
    """让应用重新检查一次，并等它读完假 feed。"""
    post("/update/check", {})
    return wait_until(lambda: (lambda s: s if s and not s.get("checking")
                               and s.get("latestTag") == tag else None)(update_state()), timeout)


def install_and_wait(timeout: float = 180):
    """触发安装并等到"失败"或"已替换"。

    装成功时旧进程可能在被轮询到 readyToRelaunch 之前就退出、新进程已经在报
    新版本——按 installed 变化也算"已替换"，否则每次成功都要空等满超时。
    """
    post("/update/install", {})

    def probe():
        state = update_state()
        if not state:
            return None
        if state.get("installState") == "failed" or state.get("installState") == "readyToRelaunch":
            return state
        if state.get("installed") == NEW_VERSION:
            return state
        return None

    return wait_until(probe, timeout)


def temp_update_dirs():
    return set(glob.glob(os.path.join(tempfile.gettempdir(), "desire-update-*")))


# ---------- 主流程 ----------

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--keep", action="store_true")
    parser.add_argument("--verbose", action="store_true")
    args = parser.parse_args()

    global ARCH_TOKEN, ZIP_NAME
    app_src = debug_app_path()
    if app_src is None:
        print("找不到 Debug 构建产物——先 xcodebuild -project apps/macos/Desire.xcodeproj "
              "-scheme Desire -configuration Debug build")
        return 2
    ARCH_TOKEN = app_arch_token(app_src)
    ZIP_NAME = f"Desire-{NEW_TAG}-{ARCH_TOKEN}.zip"
    if not guard.guard_single_dev_instance():
        return 2
    guard.kill_dev_instances()
    time.sleep(1)

    checks = []

    def ok(label, condition, detail=""):
        checks.append((label, bool(condition)))
        print(("✓ " if condition else "✗ ") + label + (f"  {detail}" if detail and not condition else ""))

    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-update-e2e-"))
    data_dir = str(work / "data")
    identities: list[dict] = []
    feed = Feed(work / "feed")
    feed.start()
    installed_version = plist_value(app_src, "CFBundleShortVersionString")
    old_app = None
    outcome = 1
    try:
        # 夹具：A（旧版，= 当前构建）与 B（新版 9.9.9，签过名）。
        old_root = work / "installed"
        old_app = old_root / "Desire.app"
        clone_tree(app_src, old_app)
        adhoc_sign(old_app)
        new_root = work / "new"
        new_app = make_app(old_app, new_root, NEW_VERSION, "update-e2e new build", sign=True)
        good_zip = work / "good.zip"
        digest = zip_app(new_app, good_zip)
        tampered_root = work / "tampered"
        tampered_app = make_app(old_app, tampered_root, NEW_VERSION,
                                "update-e2e tampered build", sign=True,
                                tamper_after_sign=True)
        tampered_zip = work / "tampered.zip"
        zip_app(tampered_app, tampered_zip)
        ok("夹具：旧版 = 当前构建、新版 9.9.9 与篡改版都打好了包",
           installed_version and NEW_VERSION != installed_version
           and good_zip.stat().st_size > 10 * MB and tampered_zip.stat().st_size > 10 * MB,
           f"installed={installed_version} good={good_zip.stat().st_size}")

        # 启动"已安装的旧版"（隔离副本 + 封闭实例）。
        write_prefs(feed.url())
        feed.publish(f"v{installed_version}")
        state = guard.launch_dev_instance(str(old_app), data_dir)
        ok("旧版实例就绪（后台启动、封闭存储）",
           bool(state) and guard.instance_data_dir() == state.get("startup", {}).get("dataDir"),
           str(state)[:200] if state else "no bridge")

        # 1) 同版：不提示更新，也不允许安装。
        seen = wait_until(lambda: (lambda s: s if s and not s.get("checking")
                                   and s.get("latestTag") else None)(update_state()), 30)
        ok("同版：检查完成且不提示更新",
           seen and seen.get("updateAvailable") is False and seen.get("latestTag") == f"v{installed_version}",
           str(seen))
        post("/update/install", {})
        refused = wait_until(lambda: (lambda s: s if s and s.get("installState") == "failed" else None)(
            update_state()), 15)
        ok("同版：安装被拒绝（不会重装同版）",
           refused and "up to date" in (refused.get("installError") or "").lower(),
           str(refused))
        ok("同版：app 未被替换", plist_value(old_app, "CFBundleShortVersionString") == installed_version)

        # 2) 旧版标签：不提示降级。
        feed.publish("v0.8.90")
        down = recheck("v0.8.90")
        ok("降级：不提示更新", down and down.get("updateAvailable") is False, str(down))

        # 3) 有新版：更新可用、资产按架构匹配。
        feed.serve_zip(good_zip)
        feed.publish(NEW_TAG)
        avail = recheck(NEW_TAG)
        ok("新版：updateAvailable 为真且标签正确",
           avail and avail.get("updateAvailable") is True and avail.get("availableTag") == NEW_TAG,
           str(avail))
        ok("新版：资产名带本机架构", avail and avail.get("arch") == ARCH_TOKEN, str(avail))
        ok("新版：预估下载大小 = 全量包大小",
           avail and avail.get("estimatedBytes") == good_zip.stat().st_size,
           f"{avail and avail.get('estimatedBytes')} vs {good_zip.stat().st_size}")

        # 3.5) 关闭横幅跨重启（v0.8.95 件 3）：dismiss 落偏好，重启后仍记住；
        #      更新本身仍然可用（只是横幅不再弹）。
        post("/update/dismiss", {})
        dismissed = update_state()
        ok("关闭横幅：记下当前标签", dismissed.get("dismissedTag") == NEW_TAG, str(dismissed))
        guard.quit_dev_instance()
        # 刚退出的实例在 LaunchServices 里可能还没"消失"，open 会把它当成仍在
        # 运行而不重启——退避重试几次（并核对 dataDir，避免认错实例）。
        state = None
        for _ in range(4):
            time.sleep(1.0)
            candidate = guard.launch_dev_instance(str(old_app), data_dir)
            if candidate and (candidate.get("startup") or {}).get("dataDir") == data_dir:
                state = candidate
                break
        ok("关闭横幅：重启实例就绪", bool(state))
        again = recheck(NEW_TAG)
        ok("关闭横幅：重启后仍记住", bool(again) and again.get("dismissedTag") == NEW_TAG, str(again))
        ok("关闭横幅：更新仍可用（只是横幅不弹）",
           bool(again) and again.get("updateAvailable") is True, str(again))

        # 4) 哈希对不上：拒绝安装、不改动原 app、不留临时目录。
        before_tmp = temp_update_dirs()
        feed.serve_zip(good_zip, sums_text="0" * 64)
        failed = install_and_wait()
        ok("坏哈希：安装失败且给出校验错误",
           failed and failed.get("installState") == "failed"
           and "sha256" in (failed.get("installError") or "").lower(), str(failed))
        ok("坏哈希：原 app 未动",
           plist_value(old_app, "CFBundleShortVersionString") == installed_version)
        ok("坏哈希：没有残留临时目录", temp_update_dirs() == before_tmp,
           str(temp_update_dirs() - before_tmp))

        # 5) 哈希对、签名被破坏：验签失败、原 app 不动。
        feed.serve_zip(tampered_zip)
        bad_sig = install_and_wait()
        ok("坏签名：安装失败且给出签名错误",
           bad_sig and bad_sig.get("installState") == "failed"
           and "signature" in (bad_sig.get("installError") or "").lower(), str(bad_sig))
        ok("坏签名：原 app 未动",
           plist_value(old_app, "CFBundleShortVersionString") == installed_version)
        ok("坏签名：原 app 的签名仍然有效",
           run(["codesign", "--verify", "--deep", "--strict", str(old_app)],
               check=False).returncode == 0)

        # 6) 正常新版：替换、验签通过、带参数重启。
        before_tmp = temp_update_dirs()
        feed.serve_zip(good_zip)
        done = install_and_wait()
        ok("正常更新：安装没有失败（已替换或进程已进入重启）",
           done is not None and done.get("installState") != "failed", str(done))
        relaunched = wait_until(lambda: (lambda s: s if s and s.get("installed") == NEW_VERSION else None)(
            update_state()), 90)
        ok("正常更新：重启后的实例报告新版本 9.9.9", bool(relaunched), str(relaunched))
        ok("正常更新：磁盘上的 app 已是 9.9.9",
           plist_value(old_app, "CFBundleShortVersionString") == NEW_VERSION)
        ok("正常更新：新版带标记文件",
           (old_app / "Contents/Resources/update-e2e-marker.txt").is_file())
        ok("正常更新：替换后的 app 签名有效",
           run(["codesign", "--verify", "--deep", "--strict", str(old_app)],
               check=False).returncode == 0)
        fresh = guard.state()
        ok("正常更新：重启仍是封闭实例（--data-dir 保留）",
           (fresh.get("startup") or {}).get("dataDir") == data_dir, str((fresh.get("startup") or {})))
        ok("正常更新：找不到该实例的进程命令行说明 --data-dir 丢了",
           len(guard.pids_with_data_dir(data_dir)) == 1,
           str(guard.pids_with_data_dir(data_dir)))
        ok("正常更新：没有残留临时目录", temp_update_dirs() == before_tmp,
           str(temp_update_dirs() - before_tmp))

        # 6.5) 回滚保险（v0.9.7 件 R2）：更新前的版本整包留了一份；dryRun 只验签。
        rollback = (update_state() or {}).get("rollback") or {}
        backup_app = pathlib.Path(rollback.get("path") or "")
        ok("回滚：更新后保留上一版备份",
           rollback.get("available") is True and backup_app.is_dir(), str(rollback))
        ok("回滚：备份版本 = 更新前版本",
           rollback.get("version") == installed_version
           and plist_value(backup_app, "CFBundleShortVersionString") == installed_version,
           str(rollback))
        ok("回滚：备份目录签名有效",
           run(["codesign", "--verify", "--deep", "--strict", str(backup_app)],
               check=False).returncode == 0)
        dry_restore = bridge_json("/update/rollback", {"dryRun": True}, timeout=120)
        ok("回滚：dryRun 验签通过且不替换",
           dry_restore.get("ok") is True
           and dry_restore.get("version") == installed_version
           and plist_value(old_app, "CFBundleShortVersionString") == NEW_VERSION,
           str(dry_restore))

        # 7) adhoc 口径：运行中的是开发构建 → 只做完整性校验（重启后的新进程
        #    从偏好里读回上一次的口径）。
        after = update_state() or {}
        ok("adhoc 口径：验签只做完整性", after.get("identityBinding") == "adhoc", str(after))
        guard.quit_dev_instance()

        # 8) 差量更新：现编 bsdiff/bspatch，从"已装版本 → 新版"产出真补丁。
        bsdiff, bspatch = build_bsdiff_tools(work)
        delta_old = work / "delta-old" / "Desire.app"
        clone_tree(app_src, delta_old)
        adhoc_sign(delta_old)
        old_zip = work / f"Desire-v{installed_version}-{ARCH_TOKEN}.zip"
        zip_app(delta_old, old_zip)
        delta_name = f"Desire-v{installed_version}-to-{NEW_TAG}-{ARCH_TOKEN}.delta.zip"
        delta_zip = work / delta_name
        run(["python3", str(ROOT / "scripts/build-update-delta.py"),
             "--from-zip", old_zip, "--to-zip", good_zip, "--arch", ARCH_TOKEN,
             "--from-version", installed_version, "--to-version", NEW_VERSION,
             "--bsdiff", bsdiff, "--bspatch", bspatch, "--out", delta_zip], timeout=900)
        ok("差量：补丁包明显小于全量包",
           delta_zip.stat().st_size < good_zip.stat().st_size * 0.7,
           f"delta={delta_zip.stat().st_size} full={good_zip.stat().st_size}")

        feed.reset_assets()
        feed.add_asset(delta_zip)
        feed.add_asset(good_zip, f"Desire-v{installed_version}-{ARCH_TOKEN}.zip")
        feed.write_shasums()
        feed.publish(NEW_TAG)
        state = guard.launch_dev_instance(str(delta_old), data_dir)
        ok("差量：实例就绪", bool(state))
        delta_avail = recheck(NEW_TAG)
        ok("差量：预估下载大小按差量包算（不是全量）",
           delta_avail and delta_avail.get("estimatedBytes") == delta_zip.stat().st_size,
           f"{delta_avail and delta_avail.get('estimatedBytes')} vs {delta_zip.stat().st_size}")
        install_and_wait()
        rel = wait_until(lambda: (lambda s: s if s and s.get("installed") == NEW_VERSION else None)(
            update_state()), 120)
        ok("差量：装上了且走的是差量通道",
           bool(rel) and rel.get("installMethod") == "delta", str(rel))
        guard.quit_dev_instance()

        # 9) 差量坏掉：清单基线改坏（差量包自身哈希仍有效）→ 回退全量。
        broken_zip = work / "broken.delta.zip"
        corrupt_delta_manifest(delta_zip, broken_zip)
        fallback_old = work / "fallback-old" / "Desire.app"
        clone_tree(app_src, fallback_old)
        adhoc_sign(fallback_old)
        feed.reset_assets()
        feed.add_asset(broken_zip, delta_name)
        feed.add_asset(good_zip, f"Desire-v{installed_version}-{ARCH_TOKEN}.zip")
        feed.write_shasums()
        feed.publish(NEW_TAG)
        state = guard.launch_dev_instance(str(fallback_old), data_dir)
        ok("差量回退：实例就绪", bool(state))
        recheck(NEW_TAG)
        install_and_wait()
        rel = wait_until(lambda: (lambda s: s if s and s.get("installed") == NEW_VERSION else None)(
            update_state()), 120)
        ok("差量回退：坏差量回退全量且装成功",
           bool(rel) and rel.get("installMethod") == "full", str(rel))
        guard.quit_dev_instance()

        # 10) 身份绑定（自签证书，模拟发布包的 "Desire Local Signing"）：
        #    同一张证书签的新版 → 装得上；换一张证书 → 拒绝。
        tag8 = work.name[-6:]
        id_a = make_identity(work, f"DesireUpdateE2E-A-{tag8}")
        id_b = make_identity(work, f"DesireUpdateE2E-B-{tag8}")
        identities.extend([id_a, id_b])
        same_old = make_app(app_src, work / "cert-old", installed_version,
                            "cert signed old", sign=True, identity=id_a)
        same_new = make_app(same_old, work / "cert-new", NEW_VERSION,
                            "cert signed new", sign=True, identity=id_a)
        other_old = make_app(app_src, work / "cert-old2", installed_version,
                             "cert signed old 2", sign=True, identity=id_a)
        other_new = make_app(other_old, work / "cert-new2", NEW_VERSION,
                             "signed by another identity", sign=True, identity=id_b)
        same_zip, other_zip = work / "cert-same.zip", work / "cert-other.zip"
        zip_app(same_new, same_zip)
        zip_app(other_new, other_zip)

        state = guard.launch_dev_instance(str(same_old), data_dir)
        ok("身份绑定：证书签名的旧版实例就绪", bool(state), str(state)[:160])
        feed.serve_zip(same_zip)
        feed.publish(NEW_TAG)
        avail = recheck(NEW_TAG)
        ok("身份绑定：同一证书的新版可见",
           bool(avail) and avail.get("updateAvailable") is True, str(avail))
        done = install_and_wait()
        ok("身份绑定：同一证书的新版装上了（验签没有误伤）",
           done is not None and done.get("installState") != "failed", str(done))
        rel = wait_until(lambda: (lambda s: s if s and s.get("installed") == NEW_VERSION else None)(
            update_state()), 90)
        ok("身份绑定：重启后是新版且口径为 cert",
           bool(rel) and rel.get("identityBinding") == "cert", str(rel))

        guard.quit_dev_instance()
        state = guard.launch_dev_instance(str(other_old), data_dir)
        ok("身份绑定：第二个实例就绪", bool(state), str(state)[:160])
        feed.serve_zip(other_zip)
        feed.publish(NEW_TAG)
        recheck(NEW_TAG)
        bad = install_and_wait()
        ok("身份绑定：不同证书签的新包被拒",
           bad and bad.get("installState") == "failed"
           and "different identity" in (bad.get("installError") or "").lower(), str(bad))
        ok("身份绑定：拒绝后原 app 未动",
           plist_value(other_old, "CFBundleShortVersionString") == installed_version)

        # 11) 常开定时复查（v0.8.95 件 3）：不调 /update/check，feed 换新标签后
        #     应用自己发现（prefs 里 update.recheckSeconds = 2）。
        feed.serve_zip(good_zip)
        feed.publish("v9.9.10")
        periodic = wait_until(lambda: (lambda s: s if s and s.get("latestTag") == "v9.9.10" else None)(
            update_state()), 30)
        ok("定时复查：不手动检查也能发现新版本", bool(periodic), str(update_state()))
        ok("定时复查：发现后提示可用",
           bool(periodic) and periodic.get("updateAvailable") is True, str(periodic))

        outcome = 1 if any(result is False for _, result in checks) else 0
    finally:
        try:
            guard.quit_dev_instance()
        except Exception:
            pass
        guard.kill_dev_instances()
        for identity in identities:
            drop_identity(identity)
        clear_prefs()
        feed.stop()
        if args.keep:
            print(f"kept work dir: {work}")
        else:
            shutil.rmtree(work, ignore_errors=True)
        failed = [label for label, result in checks if result is False]
        passed = sum(1 for _, result in checks if result is True)
        print(f"\n更新链路 E2E：{passed}/{len(checks)} 通过")
        for label in failed:
            print("  ✗", label)
    return outcome


if __name__ == "__main__":
    sys.exit(main())
