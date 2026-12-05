#!/usr/bin/env python3
"""远程 blob 中转的服务端冒烟（v0.8.92 件 3）：需要真实 API + MySQL + 已跑 0023。

覆盖：上传落盘（磁盘上是原样的密文字节）→ 下载字节一致 → 按账号隔离 → 未配对的设备 403
→ 单文件超限 413 且不留残件 → 账号存量上限 413 → 列表 / 删除 → 过期即不可见、清扫删行删文件
→ 非法 id 被拒。

前置（环境变量，见 run 命令）：`DESIRE_ENV=dev`（注册不卡验证码）、`DESIRE_REMOTE_BLOB_DIR`
指向一个临时目录、上限调小以便测试（MAX 6MB / QUOTA 8MB）。查库与改过期时间需要
`DATABASE_URL`（mysql://…）与 `mysql` 命令行；没有时这几条断言明确标跳过。
测试账号是本脚本刚建的（用户名带随机 tag），结尾按用户名删除。

用法（经本机 dev 栈）：
  DESIRE_REMOTE_BLOB_DIR=$(mktemp -d) DESIRE_REMOTE_BLOB_MAX_BYTES=6291456 \\
  DESIRE_REMOTE_BLOB_QUOTA_BYTES=8388608 python3 tools/api-remote-blob-smoke.py
"""

import base64
import http.client
import json
import os
import pathlib
import subprocess
import sys
import time
from urllib.parse import urlsplit

MB = 1024 * 1024
_split = urlsplit(os.environ.get("DESIRE_API_BASE", "http://127.0.0.1:18090"))
HOST, PORT = _split.hostname or "127.0.0.1", _split.port or 80
BLOB_DIR = os.environ.get("DESIRE_REMOTE_BLOB_DIR", "")
DATABASE_URL = os.environ.get("DATABASE_URL", "")

checks = []

# 本机回环显式禁代理：系统代理会拦 127.0.0.1，几 MB 的上传体直接被掐断（Broken pipe）。
META_B64 = "bWV0YS1jaXBoZXJ0ZXh0"        # 站在 E2E 元信息密文的位置（服务端不解读）


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def skipped(label, why):
    checks.append((label, None))
    print(f"△ 跳过：{label}（{why}）")


def raw(method, path, body=None, token=None, timeout=60, content_type="application/octet-stream"):
    """返回 (status, headers, 响应字节)。body 为原始 bytes（上传 blob 时是密文原样）。

    用 http.client 直连回环：一是不经系统代理，二是服务端在请求体没发完时就拒绝
    （超限 413、未配对 403）会断开连接——urllib 只抛 Broken pipe 读不到那个响应，
    http.client 发送失败后仍能把早到的响应读出来。headers 是 HTTPMessage（取头不分大小写）。
    """
    headers = {}
    if body is not None:
        headers["Content-Type"] = content_type
    if token:
        headers["Authorization"] = "Bearer " + token
    conn = http.client.HTTPConnection(HOST, PORT, timeout=timeout)
    try:
        try:
            conn.request(method, path, body=body, headers=headers)
            resp = conn.getresponse()
        except (BrokenPipeError, ConnectionError) as exc:
            try:
                resp = conn.getresponse()
            except Exception:
                return 0, {}, str(exc).encode()
        return resp.status, resp.headers, resp.read()
    except (OSError, http.client.HTTPException) as exc:
        return 0, {}, str(exc).encode()
    finally:
        conn.close()


def call(method, path, payload=None, token=None):
    body = json.dumps(payload).encode() if payload is not None else None
    status, _, raw_body = raw(method, path, body, token, content_type="application/json")
    try:
        parsed = json.loads(raw_body.decode())
    except ValueError:
        parsed = {}
    return status, parsed


def phone_list(token, device, recipient):
    status, payload = call("GET", f"/remote/blobs?device={device}&to={recipient}", None, token)
    return [row.get("id") for row in data_of(payload).get("blobs") or []]


def data_of(payload):
    return (payload or {}).get("data") or {}


def user_id_of(token):
    part = token.split(".")[1]
    claims = json.loads(base64.urlsafe_b64decode(part + "=" * (-len(part) % 4)))
    return int(claims["sub"])


def register(tag, name):
    _, captcha = call("GET", "/auth/captcha")
    captcha = data_of(captcha)
    status, payload = call("POST", "/auth/register", {
        "username": f"blob{tag}{name}", "password": "BlobPass12345",
        "captcha_id": captcha["captcha_id"], "captcha_code": captcha["code"],
        "device": {"device_id": f"blob-e2e-{tag}-{name}", "name": f"Blob E2E {name}", "platform": "macOS"},
    })
    tokens = data_of(payload)
    return tokens.get("access_token") if status == 200 else None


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


def upload(token, device, size, meta=META_B64, to=None):
    payload = os.urandom(size)          # 站在 E2E 密文的位置：服务端只当不透明字节
    query = f"device={device}&meta={meta}" + (f"&to={to}" if to else "")
    status, _, body = raw("POST", f"/remote/blobs?{query}", payload, token)
    # 服务端提前拒绝时连接会先断（Broken pipe）：此时读到的是那个早到的响应，照样解析。
    try:
        parsed = json.loads(body.decode()) if body else {}
    except ValueError:
        parsed = {}
    return status, data_of(parsed), payload, body[:160]


def main():
    status, health = call("GET", "/health")
    if status != 200 or not data_of(health).get("db"):
        print(f"△ 跳过：API 不可达或 health.db=false（status={status}）")
        return 2
    if not BLOB_DIR:
        print("△ 跳过：未设置 DESIRE_REMOTE_BLOB_DIR（磁盘断言需要知道落盘目录）")
        return 2

    tag = str(int(time.time()))[-7:]
    # 测试账号是本脚本刚建的（用户名带随机 tag）：结尾只按这两个用户名删除。
    usernames = (f"blob{tag}a", f"blob{tag}b")
    try:
        token_a = register(tag, "a")
        token_b = register(tag, "b")
        ok("两个测试账号注册成功", token_a and token_b)
        if not (token_a and token_b):
            print("  （注册失败：把上面两行的响应打出来看）", call("GET", "/auth/captcha")[0])
        if not (token_a and token_b):
            return 1
        uid_a = user_id_of(token_a)
        device = f"blob-e2e-{tag}-mac"

        # 配对（上传要求该桌面在本账号名下有在效配对）
        status, started = call("POST", "/remote/pairing/start",
                               {"desktop_device_id": device, "desktop_name": "Blob E2E Mac"}, token_a)
        code = data_of(started).get("code")
        status, claimed = call("POST", "/remote/pairing/claim",
                               {"code": code, "controller_name": "Blob E2E Phone"}, token_a)
        ok("配对完成（手机认领 Mac 的配对码）", status == 200 and data_of(claimed).get("desktopDeviceId") == device)

        status, _, _, why = upload(token_a, "not-paired-device", 1024)
        ok("未配对的设备上传 → 403", status == 403, f"status={status} {why}")
        status, sync_meta, _, why = upload(token_a, "not-paired-device", 512, to="sync")
        sync_blob = sync_meta.get("id", "")
        ok("to=sync 不需要配对（账号级）", status == 200 and len(sync_blob) == 32, f"status={status} {why}")
        ok("to=sync 不进任何设备的补投列表",
           sync_blob not in phone_list(token_a, device, "desktop")
           and sync_blob not in phone_list(token_a, device, "controller"))

        # 续命（v0.8.94 件 4）：白板图片引用到期前延长保留时间（只延未过期的）。
        status, renewed = call("POST", f"/remote/blobs/{sync_blob}/renew", None, token_a)
        expires = (data_of(renewed) or {}).get("expiresAt")
        ok("续命：未过期的 blob 返回新的过期时间",
           status == 200 and isinstance(expires, int), f"status={status} {renewed}")
        if DATABASE_URL:
            # 服务端 MySQL 的时区不一定是 UTC：一律用 UTC_TIMESTAMP() 比（同下方过期用例）。
            left = mysql(f"SELECT TIMESTAMPDIFF(SECOND, UTC_TIMESTAMP(), expires_at) "
                         f"FROM remote_blobs WHERE id = '{sync_blob}'")
            ok("续命：库里的过期时间约 7 天",
               left.isdigit() and 6 * 86400 < int(left) <= 7 * 86400 + 120, left)
        else:
            skipped("续命：库里的过期时间", "未设置 DATABASE_URL")
        status, _ = call("POST", f"/remote/blobs/{sync_blob}/renew", None, token_b)
        ok("续命：另一个账号 → 404", status == 404, f"status={status}")
        status, _ = call("POST", "/remote/blobs/0123456789abcdef0123456789abcdef/renew",
                         None, token_a)
        ok("续命：不存在的 id → 404", status == 404, f"status={status}")
        status, _ = call("POST", "/remote/blobs/not-a-blob/renew", None, token_a)
        ok("续命：非法 id → 422", status == 422, f"status={status}")
        if DATABASE_URL:
            mysql(f"UPDATE remote_blobs SET expires_at = '2000-01-01 00:00:00' "
                  f"WHERE id = '{sync_blob}'")
            status, _ = call("POST", f"/remote/blobs/{sync_blob}/renew", None, token_a)
            ok("续命：已过期的 blob 不复活 → 404", status == 404, f"status={status}")
            # 行已过期（take 查不到），按 id 精确删掉，不给收尾留脏数据。
            mysql(f"DELETE FROM remote_blobs WHERE id = '{sync_blob}'")
        else:
            call("DELETE", f"/remote/blobs/{sync_blob}", None, token_a)

        # 5MB 上传：库里一行、磁盘上一个文件、字节原样
        status, meta, payload, why = upload(token_a, device, 5 * MB)
        blob1 = meta.get("id", "")
        ok("5MB 上传成功，返回 32 位十六进制 id 与大小", status == 200 and len(blob1) == 32 and meta.get("size") == 5 * MB,
           f"status={status} {meta} {why}")
        path1 = pathlib.Path(BLOB_DIR) / str(uid_a) / blob1[:2] / blob1
        ok("磁盘：<根>/<user_id>/<id 前两位>/<id>，内容是上传的字节原样",
           path1.is_file() and path1.read_bytes() == payload, str(path1))
        if DATABASE_URL:
            row = mysql(f"SELECT size, LENGTH(meta) FROM remote_blobs WHERE id = '{blob1}'")
            ok("查库：只有大小与元信息密文（没有文件名 / 内容列）",
               row == f"{5 * MB}\t{len(META_B64)}", row)
        else:
            skipped("查库：行形状", "未设置 DATABASE_URL")

        status, headers, body = raw("GET", f"/remote/blobs/{blob1}", None, token_a)
        ok("下载：字节与上传一致、带 Content-Length", status == 200 and body == payload
           and headers.get("Content-Length") == str(len(payload)),
           f"status={status} len={len(body)} cl={headers.get('Content-Length')} {body[:120]!r}")

        status, _, _ = raw("GET", f"/remote/blobs/{blob1}", None, token_b)
        ok("按账号隔离：另一个账号下载 → 404", status == 404, f"status={status}")

        # 方向：Mac 上传给手机的产物（to=controller）不在"给 Mac 的"补投列表里
        status, meta3, _, why = upload(token_a, device, 2048, to="controller")
        blob3 = meta3.get("id", "")
        ok("to=controller 上传成功", status == 200 and len(blob3) == 32, f"status={status} {why}")
        status, listed_c = call("GET", f"/remote/blobs?device={device}&to=controller", None, token_a)
        status, listed_d = call("GET", f"/remote/blobs?device={device}", None, token_a)
        ok("to=controller 的列表里有它、给 Mac 的列表里没有",
           [row.get("id") for row in data_of(listed_c).get("blobs") or []] == [blob3]
           and [row.get("id") for row in data_of(listed_d).get("blobs") or []] == [blob1])
        call("DELETE", f"/remote/blobs/{blob3}", None, token_a)

        # 单文件超限：413，且目录里不留 .part 残件
        status, _, _, why = upload(token_a, device, 6 * MB + 1)
        ok("超过单文件上限 → 413", status == 413, f"status={status} {why}")
        leftovers = list(pathlib.Path(BLOB_DIR).rglob("*.part"))
        ok("超限后不留上传残件（.part）", not leftovers, str(leftovers))

        # 账号存量：5MB 已占，再传 3MB 到顶（8MB），多一个字节都不行
        status, meta2, _, why = upload(token_a, device, 3 * MB)
        blob2 = meta2.get("id", "")
        ok("存量未满：再传 3MB 成功（合计 8MB）", status == 200, f"status={status} {why}")
        status, _, _, why = upload(token_a, device, 1)
        ok("账号存量到顶后再传 → 413", status == 413, f"status={status} {why}")
        status, _, _, why = upload(token_a, device, 0)
        ok("空内容 → 422", status == 422, f"status={status} {why}")

        status, listed = call("GET", f"/remote/blobs?device={device}", None, token_a)
        ids = [row.get("id") for row in data_of(listed).get("blobs") or []]
        ok("列表：该桌面名下两条，旧的在前", ids == [blob1, blob2], str(ids))
        status, listed_b = call("GET", f"/remote/blobs?device={device}", None, token_b)
        ok("列表按账号隔离：另一个账号看到空", data_of(listed_b).get("blobs") == [])

        status, removed = call("DELETE", f"/remote/blobs/{blob2}", None, token_a)
        ok("删除：200 deleted=true、文件消失", data_of(removed).get("deleted") is True
           and not (pathlib.Path(BLOB_DIR) / str(uid_a) / blob2[:2] / blob2).exists())
        status, _, _ = raw("GET", f"/remote/blobs/{blob2}", None, token_a)
        ok("删除后再下载 → 404", status == 404, f"status={status}")
        status, removed_again = call("DELETE", f"/remote/blobs/{blob2}", None, token_a)
        ok("重复删除：200 deleted=false", data_of(removed_again).get("deleted") is False)

        # 过期：把 expires_at 拨到过去 → 立刻不可见 → 清扫删行删文件
        if DATABASE_URL:
            mysql(f"UPDATE remote_blobs SET expires_at = '2000-01-01 00:00:00' WHERE id = '{blob1}'")
            status, _, _ = raw("GET", f"/remote/blobs/{blob1}", None, token_a)
            ok("过期后下载 → 404", status == 404, f"status={status}")
            status, listed = call("GET", f"/remote/blobs?device={device}", None, token_a)
            ok("过期后不在列表里", data_of(listed).get("blobs") == [])
            status, cleaned = call("POST", "/remote/blobs/cleanup", {}, token_a)
            ok("清扫：删掉过期行", status == 200 and data_of(cleaned).get("deleted", 0) >= 1, str(cleaned))
            ok("清扫：文件一并删除", not path1.exists())
            rows = mysql(f"SELECT COUNT(*) FROM remote_blobs WHERE user_id = {uid_a}")
            ok("查库：该账号已无残留行", rows == "0", rows)
        else:
            skipped("过期与清扫", "未设置 DATABASE_URL（需要拨 expires_at）")

        status, _, _ = raw("GET", "/remote/blobs/not-an-id", None, token_a)
        ok("非法 id → 422", status == 422, f"status={status}")
        status, _, _ = raw("GET", "/remote/blobs", None, token_a)
        ok("列表缺 device → 422", status == 422, f"status={status}")
        status, _, _, why = upload(token_a, device, 16, meta="x" * 2000)
        ok("meta 超长 → 422", status == 422, f"status={status} {why}")
        status, _, _, why = upload(token_a, device, 16, to="phone")
        ok("非法收件方 → 422", status == 422, f"status={status} {why}")
        status, _ = call("GET", f"/remote/blobs?device={device}&to=phone", None, token_a)
        ok("列表的非法收件方 → 422", status == 422, f"status={status}")
    finally:
        if DATABASE_URL:
            try:
                mysql(f"DELETE FROM users WHERE username IN ('{usernames[0]}', '{usernames[1]}')")
            except Exception as exc:
                print(f"△ 测试账号没清掉（{', '.join(usernames)}）：{exc}")

    failed = [name for name, result in checks if result is False]
    passed = sum(1 for _, result in checks if result is True)
    skipped_n = sum(1 for _, result in checks if result is None)
    print(f"\nremote blob 冒烟：{passed}/{len(checks) - skipped_n} 通过"
          + (f"，跳过 {skipped_n}" if skipped_n else ""))
    for name in failed:
        print("  ✗", name)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
