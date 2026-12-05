#!/usr/bin/env python3
"""远程文件中转 E2E（v0.8.92 件 3，Mac 端接收）。

一个封闭实例当 Mac，脚本自己当"手机"——加密走 tools/remote-blob-fixture.swift（独立
实现线格式，不引用 app 代码）：Mac 能与它互通，才算证明两头对线格式的理解一致。

  1. 在线：手机上传 5MB 密文 + 推一帧 file → Mac 下载 / 解密 / 与清单核对 / 落
     workspace/RemoteUploads/ → 手机收到 file-saved 回执 → 服务器上的 blob 被删。
  2. 补投：只上传、不推帧（帧 24 小时就没了，blob 还在）→ Mac 补投一轮后落地。
  3. 密文被改（服务器磁盘上翻一个字节）→ 解不开 → file-error、不落地、blob 被删。
  4. 清单对不上（帧里的 SHA 是另一份文件的）→ file-error、不落地、blob 被删。
  5. 帧里声称的大小超出上限 → 不下载就拒绝。
  6. 清单不是这把密钥加密的 → 补投时直接删，不落地。
  7. 同一帧重放 → 不重复落地。
  8. 文件名带路径穿越 → 只留最后一段。

服务器侧断言（磁盘上是密文原样、库里没有文件名与内容、翻字节）需要
`DESIRE_REMOTE_BLOB_DIR` 与 `DATABASE_URL`（+ `mysql` 命令行）；没有时那几条明确跳过。

依赖：本地 API（默认 http://127.0.0.1:18090，迁移 0023 已跑）+ swiftc。只需要桥，
实例后台启动、不占前台，安装版开着也可以跑。测试账号是脚本刚建的，结尾按用户名删除。

用法：python3 tests/remote-blob-e2e.py [--server URL] [--keep]
"""

import argparse
import base64
import hashlib
import http.client
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.parse
import urllib.request
import uuid

ROOT = pathlib.Path(__file__).resolve().parents[1]
BRIDGE = "http://127.0.0.1:8799"
DEFAULT_SERVER = "http://127.0.0.1:18090"
DATABASE_URL = os.environ.get("DATABASE_URL", "")
BLOB_DIR = os.environ.get("DESIRE_REMOTE_BLOB_DIR", "")
MB = 1024 * 1024


# ---------- HTTP ----------

def fetch_json(method, url, body=None, timeout=30):
    """桥（JSON 进 JSON 出）。"""
    data = None
    headers = {}
    if body is not None:
        data = json.dumps(body).encode()
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def bridge(method, path, body=None, timeout=60):
    return fetch_json(method, BRIDGE + path, body, timeout)


class API:
    """手机的 API 客户端。http.client 直连：服务端在请求体没发完就拒绝时会断连接，
    urllib 只抛 Broken pipe 读不到那个响应。"""

    def __init__(self, base):
        split = urllib.parse.urlsplit(base)
        self.host, self.port = split.hostname or "127.0.0.1", split.port or 80

    def call(self, method, path, body=None, token=None, raw_body=None, timeout=60):
        conn = http.client.HTTPConnection(self.host, self.port, timeout=timeout)
        headers = {}
        if token:
            headers["Authorization"] = "Bearer " + token
        if body is not None:
            raw_body = json.dumps(body).encode()
        if raw_body is not None:
            headers["Content-Type"] = "application/json" if body is not None else "application/octet-stream"
        try:
            try:
                conn.request(method, path, body=raw_body, headers=headers)
                resp = conn.getresponse()
            except (BrokenPipeError, ConnectionError):
                resp = conn.getresponse()
            payload = resp.read()
            status = resp.status
        finally:
            conn.close()
        try:
            return status, json.loads(payload.decode())
        except ValueError:
            return status, {}


# ---------- 加密替身（手机侧，独立实现线格式） ----------

class Phone:
    def __init__(self, fixture, key, mac_device, token, api):
        self.fixture, self.key, self.device, self.token, self.api = fixture, key, mac_device, token, api

    def _run(self, *args, stdin=None):
        out = subprocess.run([self.fixture, *args], input=stdin, capture_output=True, timeout=120)
        if out.returncode != 0:
            raise RuntimeError(f"fixture {args[0]} failed: {out.stderr.decode(errors='replace').strip()}")
        return out.stdout

    def seal(self, plain):
        return self._run("seal", self.key, "-", "-", stdin=plain)

    def meta(self, name, mime, size, sha, key=None):
        return self._run("meta", key or self.key, name, mime, str(size), sha).decode().strip()

    def push(self, frame):
        """以手机身份推一帧内层帧（E2E 密文）进 Mac 的信箱。"""
        payload = self._run("seal-frame", self.key, json.dumps(frame, ensure_ascii=False)).decode().strip()
        return self.api.call("POST", f"/remote/push?role=controller&device={self.device}",
                             {"payload": payload, "replace": False}, token=self.token)

    def upload(self, ciphertext, meta, to="desktop"):
        query = f"device={self.device}&to={to}&meta={urllib.parse.quote(meta, safe='')}"
        status, data = self.api.call("POST", f"/remote/blobs?{query}", raw_body=ciphertext, token=self.token)
        return status, (data.get("data") or {}).get("id", "")

    def pending(self, to="desktop"):
        status, data = self.api.call("GET", f"/remote/blobs?device={self.device}&to={to}", token=self.token)
        return [row.get("id") for row in (data.get("data") or {}).get("blobs") or []]

    def receipts(self):
        """取走 Mac 发给手机的帧，解密成字典列表（快照等其它帧一并返回）。"""
        status, data = self.api.call("GET", f"/remote/pull?role=controller&device={self.device}",
                                     token=self.token)
        frames = []
        for item in (data.get("data") or {}).get("items") or []:
            try:
                plain = self._run("open-frame", self.key, item["payload"])
                frames.append(json.loads(plain.decode()))
            except Exception:
                continue
        return frames

    def wait_receipt(self, kind, blob_id, timeout=20):
        deadline = time.time() + timeout
        seen = []
        while time.time() < deadline:
            for frame in self.receipts():
                if frame.get("t") == kind and frame.get("id") == blob_id:
                    return frame
                seen.append(frame.get("t"))
            time.sleep(0.5)
        raise AssertionError(f"no {kind} receipt for {blob_id} (frames seen: {seen})")


# ---------- 实例 / 工具 ----------

def wait_bridge(data_dir, timeout=40):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            state = bridge("GET", "/state", timeout=2)
            if (state.get("startup") or {}).get("dataDir") == data_dir:
                return state
        except Exception:
            pass
        time.sleep(0.4)
    raise RuntimeError(f"bridge did not come up for {data_dir}")


def quit_app():
    try:
        bridge("POST", "/app/quit", {}, timeout=5)
    except Exception:
        pass
    deadline = time.time() + 15
    while time.time() < deadline:
        try:
            bridge("GET", "/state", timeout=1)
        except Exception:
            return
        time.sleep(0.3)
    raise RuntimeError("app did not quit")


def mysql(sql):
    rest = DATABASE_URL[len("mysql://"):]
    creds, hostpart = rest.split("@", 1)
    user, _, password = creds.partition(":")
    hostport, _, db = hostpart.partition("/")
    host, _, port = hostport.partition(":")
    # 密码走 MYSQL_PWD，不上命令行：subprocess 的超时 / 非零退出异常会把整条命令
    # （含密码）带进报错信息。失败时也只报一句不带命令行的话。
    env = dict(os.environ, MYSQL_PWD=password)
    try:
        out = subprocess.run(
            ["mysql", "-h", host, "-P", port or "3306", "-u", user, db,
             "--batch", "--skip-column-names", "-e", sql],
            capture_output=True, text=True, timeout=30, env=env)
    except subprocess.TimeoutExpired:
        raise RuntimeError("mysql timed out") from None
    if out.returncode != 0:
        raise RuntimeError(f"mysql exited with {out.returncode}: {out.stderr.strip()[:200]}")
    return out.stdout.strip()


def register(api, username, password):
    _, captcha = api.call("GET", "/auth/captcha")
    captcha = captcha.get("data") or {}
    status, payload = api.call("POST", "/auth/register", {
        "username": username, "password": password,
        "captcha_id": captcha.get("captcha_id"), "captcha_code": captcha.get("code"),
        "device": {"device_id": f"blob-e2e-{uuid.uuid4().hex[:8]}", "name": "Blob E2E Phone", "platform": "iOS"},
    })
    return status, (payload.get("data") or {}).get("access_token")


def user_id_of(token):
    part = token.split(".")[1]
    claims = json.loads(base64.urlsafe_b64decode(part + "=" * (-len(part) % 4)))
    return int(claims["sub"])


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--server", default=DEFAULT_SERVER)
    parser.add_argument("--keep", action="store_true", help="keep the data dir for debugging")
    args = parser.parse_args()

    try:
        health = fetch_json("GET", args.server + "/health", timeout=3)
        if not (health.get("data") or {}).get("db"):
            print(f"SKIP: sync API has no DB at {args.server}")
            return 0
    except Exception as exc:
        print(f"SKIP: sync API unavailable at {args.server} ({exc})")
        return 0

    tag = uuid.uuid4().hex[:8]
    username, password = f"BlobE2E{tag}", f"BlobE2E{tag}9"
    checks = []

    def ok(label, condition, detail=""):
        checks.append((label, bool(condition)))
        print(("✓ " if condition else "✗ ") + label + (f"  {detail}" if detail and not condition else ""))

    def skipped(label, why):
        checks.append((label, None))
        print(f"△ 跳过：{label}（{why}）")

    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-remote-blob-work-"))
    data_dir = tempfile.mkdtemp(prefix="desire-remote-blob-")
    fixture = work / "remote-blob-fixture"
    api = API(args.server)
    token = None
    # 在 finally 里只赋值、不 return：finally 里的 return 会吞掉 try 里的异常
    outcome = 1
    try:
        # 加密替身：swiftc 现编（独立实现线格式）
        subprocess.run(["swiftc", "-O", str(ROOT / "tools/remote-blob-fixture.swift"), "-o", str(fixture)],
                       check=True, capture_output=True, timeout=300)

        status, token = register(api, username, password)
        ok("手机：测试账号注册成功", status == 200 and bool(token), f"status={status}")
        if not token:
            return 1
        uid = user_id_of(token)

        subprocess.run([str(ROOT / "tools/launch-hermetic.sh"), data_dir],
                       check=True, stdout=subprocess.DEVNULL)
        state = wait_bridge(data_dir)
        startup = state.get("startup") or {}
        ok("Mac：封闭实例就绪（存储 / 偏好 / 密钥三项隔离）",
           startup.get("dataDir") == data_dir and startup.get("prefs") == "isolated"
           and startup.get("secrets") == "file", str(startup))
        bridge("POST", "/sync/server", {"baseURL": args.server})
        logged_in = bridge("POST", "/sync/login", {"username": username, "password": password}, timeout=90)
        ok("Mac：登录同一账号", not logged_in.get("error") and logged_in.get("auth") == username, str(logged_in))
        bridge("POST", "/remote/toggle", {"enabled": True})
        bridge("POST", "/remote/pair", {})
        # 配对码是异步签发的（先对齐已配对设备再向服务器要码）：等到状态里出现为止
        status_payload, pairing = {}, {}
        deadline = time.time() + 20
        while time.time() < deadline:
            status_payload = bridge("GET", "/remote/status")
            pairing = status_payload.get("pairing") or {}
            if pairing.get("code") and pairing.get("sessionKey"):
                break
            time.sleep(0.5)
        key, mac_device = pairing.get("sessionKey"), status_payload.get("deviceID")
        ok("Mac：开启远程并拿到配对码 + 会话密钥 + 设备 id",
           status_payload.get("enabled") and len(pairing.get("code", "")) >= 4 and bool(key) and bool(mac_device),
           str(status_payload)[:300])
        if not (key and mac_device and pairing.get("code")):
            return 1

        # 手机认领配对码（同一账号）
        claim = api.call("POST", "/remote/pairing/claim",
                         {"code": pairing.get("code"), "controller_name": "Blob E2E Phone"}, token=token)
        ok("手机：认领配对", claim[0] == 200, str(claim)[:200])

        phone = Phone(str(fixture), key, mac_device, token, api)

        def landed():
            return bridge("GET", "/remote/blobs").get("landed") or []

        def wait_landed(digest, timeout=20):
            deadline = time.time() + timeout
            while time.time() < deadline:
                for row in landed():
                    if row.get("id") == digest:
                        return row
                time.sleep(0.4)
            return None

        def server_file(blob_id):
            return pathlib.Path(BLOB_DIR) / str(uid) / blob_id[:2] / blob_id

        # ---------- 1. 在线：上传 + 帧 → 落地 + 回执 + 删 blob ----------
        name = "年度 报告 v2.pdf"
        plain = os.urandom(5 * MB)
        sha = hashlib.sha256(plain).hexdigest()
        cipher = phone.seal(plain)
        meta = phone.meta(name, "application/pdf", len(plain), sha)
        ok("手机：密文比明文长 28 字节（nonce + tag）", len(cipher) == len(plain) + 28, f"{len(cipher)}")
        status, blob1 = phone.upload(cipher, meta)
        ok("手机：上传 5MB → 200 + 32 位 id", status == 200 and len(blob1) == 32, f"status={status} {blob1}")
        if BLOB_DIR:
            disk = server_file(blob1)
            ok("服务器：磁盘上是密文原样（不是明文）",
               disk.is_file() and disk.read_bytes() == cipher and disk.read_bytes() != plain, str(disk))
        else:
            skipped("服务器：磁盘上是密文原样", "未设置 DESIRE_REMOTE_BLOB_DIR")
        if DATABASE_URL:
            row = mysql(f"SELECT size, LENGTH(meta) FROM remote_blobs WHERE id = '{blob1}'")
            ok("服务器：库里只有大小与清单密文（没有文件名 / 内容列）",
               row == f"{len(cipher)}\t{len(meta)}" and name not in row, row)
        else:
            skipped("服务器：库里只有大小与清单密文", "未设置 DATABASE_URL")

        phone.push({"t": "file", "id": blob1, "name": name, "mime": "application/pdf",
                    "size": len(plain), "sha256": sha})
        row = wait_landed(sha)
        ok("Mac：5MB 文件落到 RemoteUploads，SHA-256 与手机上的一致",
           row is not None and pathlib.Path(row["path"]).is_file() and sha256(row["path"]) == sha
           and row.get("size") == len(plain), str(row))
        if row:
            ok("Mac：落盘名 = <时间戳>-<原名>，目录是 RemoteUploads",
               pathlib.Path(row["path"]).name.endswith("-" + name)
               and pathlib.Path(row["path"]).parent.name == "RemoteUploads", row["path"])
        receipt = phone.wait_receipt("file-saved", blob1)
        ok("手机：收到 file-saved 回执（名 / 大小 / 路径）",
           receipt.get("name") == name and receipt.get("size") == len(plain)
           and receipt.get("path") == (row or {}).get("path"), str(receipt))
        ok("服务器：落地后 blob 被删", phone.pending() == [] and phone.pending("controller") == [],
           str(phone.pending()))
        if BLOB_DIR:
            ok("服务器：blob 文件一并删除", not server_file(blob1).exists())

        # ---------- 2. 补投：只上传、不推帧 ----------
        name2 = "notes.txt"
        plain2 = os.urandom(300_000)
        sha2 = hashlib.sha256(plain2).hexdigest()
        status, blob2 = phone.upload(phone.seal(plain2), phone.meta(name2, "text/plain", len(plain2), sha2))
        ok("补投：上传成功、没有推帧", status == 200 and len(blob2) == 32, f"status={status} {blob2}")
        bridge("POST", "/remote/blobs/poll", {})
        row = wait_landed(sha2, timeout=20)
        ok("补投：Mac 按服务器列表把漏掉的文件补回来（SHA-256 一致）",
           row is not None and sha256(row["path"]) == sha2, str(row))
        receipt = phone.wait_receipt("file-saved", blob2)
        ok("补投：手机照样收到回执", receipt.get("name") == name2, str(receipt))
        ok("补投：blob 被删", blob2 not in phone.pending())

        # ---------- 3. 密文被改 → 解不开 ----------
        if BLOB_DIR:
            plain3 = os.urandom(50_000)
            sha3 = hashlib.sha256(plain3).hexdigest()
            status, blob3 = phone.upload(phone.seal(plain3), phone.meta("a.bin", "application/octet-stream", len(plain3), sha3))
            disk = server_file(blob3)
            flipped = bytearray(disk.read_bytes())
            flipped[40] ^= 0xFF
            disk.write_bytes(bytes(flipped))
            phone.push({"t": "file", "id": blob3, "name": "a.bin", "mime": "application/octet-stream",
                        "size": len(plain3), "sha256": sha3})
            receipt = phone.wait_receipt("file-error", blob3)
            ok("篡改：密文在服务器上被改一个字节 → Mac 解不开、回执 file-error", bool(receipt.get("message")), str(receipt))
            time.sleep(2)
            ok("篡改：不落地", wait_landed(sha3, timeout=1) is None)
            ok("篡改：blob 被删（留着也没人能读）", blob3 not in phone.pending() and not disk.exists())
        else:
            skipped("篡改：密文被改 → 解不开", "未设置 DESIRE_REMOTE_BLOB_DIR")

        # ---------- 4. 清单对不上（帧里的 SHA 是另一份文件的） ----------
        plain4 = os.urandom(20_000)
        other_sha = hashlib.sha256(os.urandom(20_000)).hexdigest()
        status, blob4 = phone.upload(phone.seal(plain4), phone.meta("b.txt", "text/plain", len(plain4), hashlib.sha256(plain4).hexdigest()))
        phone.push({"t": "file", "id": blob4, "name": "b.txt", "mime": "text/plain",
                    "size": len(plain4), "sha256": other_sha})
        receipt = phone.wait_receipt("file-error", blob4)
        ok("清单不符：SHA 对不上 → file-error、blob 被删",
           bool(receipt.get("message")) and blob4 not in phone.pending(), str(receipt))

        # ---------- 5. 声称的大小超出上限 ----------
        plain5 = os.urandom(1024)
        status, blob5 = phone.upload(phone.seal(plain5), phone.meta("c.txt", "text/plain", len(plain5), hashlib.sha256(plain5).hexdigest()))
        phone.push({"t": "file", "id": blob5, "name": "c.txt", "mime": "text/plain",
                    "size": 300 * MB, "sha256": hashlib.sha256(plain5).hexdigest()})
        receipt = phone.wait_receipt("file-error", blob5)
        ok("超限：帧里声称 300MB → 不下载就拒绝、blob 被删",
           bool(receipt.get("message")) and blob5 not in phone.pending(), str(receipt))

        # ---------- 6. 清单不是这把密钥加密的 ----------
        foreign_key = base64.b64encode(os.urandom(32)).decode()
        status, blob6 = phone.upload(phone.seal(os.urandom(4096)), phone.meta("d.txt", "text/plain", 4096, "0" * 64, key=foreign_key))
        bridge("POST", "/remote/blobs/poll", {})
        deadline = time.time() + 15
        while time.time() < deadline and blob6 in phone.pending():
            time.sleep(0.5)
        ok("外来密钥：清单解不开 → 补投时直接删、不落地", blob6 not in phone.pending() and phone.pending() == [],
           str(phone.pending()))

        # ---------- 7. 重放同一帧 ----------
        before = len(landed())
        phone.push({"t": "file", "id": blob1, "name": name, "mime": "application/pdf",
                    "size": len(plain), "sha256": sha})
        time.sleep(3)
        ok("重放：同一帧再推一次不重复落地", len(landed()) == before, f"{before} → {len(landed())}")

        # ---------- 8. 路径穿越的文件名 ----------
        plain8 = os.urandom(2048)
        sha8 = hashlib.sha256(plain8).hexdigest()
        status, blob8 = phone.upload(phone.seal(plain8), phone.meta("evil.sh", "application/x-sh", len(plain8), sha8))
        phone.push({"t": "file", "id": blob8, "name": "../../../evil.sh", "mime": "application/x-sh",
                    "size": len(plain8), "sha256": sha8})
        row = wait_landed(sha8)
        ok("穿越：文件名只留最后一段，仍落在 RemoteUploads 里",
           row is not None and pathlib.Path(row["path"]).name.endswith("-evil.sh")
           and pathlib.Path(row["path"]).parent.name == "RemoteUploads", str(row))

        blob_state = bridge("GET", "/remote/blobs")
        ok("收尾：服务器上没有残留 blob", phone.pending() == [], str(phone.pending()))
        ok("收尾：桥状态里没有未处理的错误", not blob_state.get("lastError") or "rejected" in str(blob_state.get("lastError")),
           str(blob_state.get("lastError")))
    finally:
        try:
            bridge("POST", "/remote/toggle", {"enabled": False})
        except Exception:
            pass
        try:
            quit_app()
        except Exception:
            pass
        if args.keep:
            print(f"kept data dir: {data_dir}")
        else:
            shutil.rmtree(data_dir, ignore_errors=True)
        shutil.rmtree(work, ignore_errors=True)
        failed = [label for label, result in checks if result is False]
        passed = sum(1 for _, result in checks if result is True)
        skipped_n = sum(1 for _, result in checks if result is None)
        print(f"\n远程文件中转 E2E：{passed}/{len(checks) - skipped_n} 通过" + (f"，跳过 {skipped_n}" if skipped_n else ""))
        for label in failed:
            print("  ✗", label)
        if token and DATABASE_URL:
            try:
                mysql(f"DELETE FROM users WHERE username = '{username}'")
            except Exception as exc:
                print(f"△ 测试账号 {username} 没清掉：{exc}")
        outcome = 1 if failed else 0

    return outcome


if __name__ == "__main__":
    sys.exit(main())
