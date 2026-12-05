#!/usr/bin/env python3
"""白板图片跨设备 E2E（v0.8.93 件 2）：两台顺序启动的封闭实例模拟两台 Mac。

A：建一块带图片（PNG data URI）的白板 → 开启白板同步 → 推送。图片应以上传成
`to=sync` 的 blob（账号级），载荷里是 `__blob:<id>:<sha>:<mime>` 占位符。
B：登录同一账号、开启白板同步、拉取 → 白板到本地，图片由 B 自己下载/解密/校验后
回填成**同一张 data URI**。
再做一张 >2MB 的图片：超出单图上限，两端都保持旧占位符（`__unsynced-image__`），
不会新增 blob。

依赖：本地 API（127.0.0.1:18090，迁移 0023 已跑）。实例后台启动、不占前台。
查库断言需要 DATABASE_URL（mysql 命令行）；没有时跳过。测试账号是脚本刚建的，结尾删除。

用法：python3 tests/whiteboard-image-e2e.py [--server URL] [--keep]
"""

import argparse
import base64
import hashlib
import importlib.util
import json
import os
import pathlib
import random
import shutil
import struct
import subprocess
import sys
import tempfile
import time
import uuid
import zlib

ROOT = pathlib.Path(__file__).resolve().parents[1]
DEFAULT_SERVER = "http://127.0.0.1:18090"
DATABASE_URL = os.environ.get("DATABASE_URL", "")

_spec = importlib.util.spec_from_file_location("remote_blob_e2e", ROOT / "tests/remote-blob-e2e.py")
blob_e2e = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(blob_e2e)
bridge, quit_app, wait_bridge = blob_e2e.bridge, blob_e2e.quit_app, blob_e2e.wait_bridge
API, register, user_id_of = blob_e2e.API, blob_e2e.register, blob_e2e.user_id_of
mysql = blob_e2e.mysql


def make_png(width, height, seed):
    random.seed(seed)
    raw = b"".join(b"\x00" + bytes(random.getrandbits(8) for _ in range(width * 3))
                   for _ in range(height))

    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9))
            + chunk(b"IEND", b""))


def sync_now(label):
    for attempt in range(2):
        deadline = time.time() + 60
        while time.time() < deadline:
            if not bridge("POST", "/sync/now", {}).get("error"):
                break
            time.sleep(0.8)
        while time.time() < deadline:
            if not bridge("GET", "/sync/status").get("syncing"):
                break
            time.sleep(0.5)
        if attempt == 0:
            time.sleep(1.0)


def board(conversation_id, action="get"):
    return bridge("POST", "/whiteboard", {"action": action, "conversationId": conversation_id,
                                          "includeContent": True})


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--server", default=DEFAULT_SERVER)
    parser.add_argument("--keep", action="store_true")
    args = parser.parse_args()
    try:
        health = blob_e2e.fetch_json("GET", args.server + "/health", timeout=3)
        if not (health.get("data") or {}).get("db"):
            print(f"SKIP: sync API has no DB at {args.server}")
            return 0
    except Exception as exc:
        print(f"SKIP: sync API unavailable at {args.server} ({exc})")
        return 0

    tag = uuid.uuid4().hex[:8]
    username, password = f"BoardE2E{tag}", f"BoardE2E{tag}9"
    checks = []

    def ok(label, condition, detail=""):
        checks.append((label, bool(condition)))
        print(("✓ " if condition else "✗ ") + label + (f"  {detail}" if detail and not condition else ""))

    def skipped(label, why):
        checks.append((label, None))
        print(f"△ 跳过：{label}（{why}）")

    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-board-e2e-work-"))
    dir_a = tempfile.mkdtemp(prefix="desire-board-e2e-a-")
    dir_b = tempfile.mkdtemp(prefix="desire-board-e2e-b-")
    api = API(args.server)
    token = None
    outcome = 1
    image_conversation, big_conversation = f"board-e2e-{tag}", f"board-big-{tag}"
    try:
        png = make_png(64, 64, 3)                    # 约 12KB
        uri = "data:image/png;base64," + base64.b64encode(png).decode()
        big_png = make_png(1200, 800, 5)             # 随机像素 → 约 2.9MB，超过 2MB 单图上限
        big_uri = "data:image/png;base64," + base64.b64encode(big_png).decode()
        ok("夹具：小图可上传、大图超过 2MB 单图上限",
           len(png) > 1_000 and len(big_png) > 2 * 1024 * 1024,
           f"small={len(png)} bytes big={len(big_png)}")

        status, token = register(api, username, password)
        ok("测试账号注册成功", status == 200 and bool(token), f"status={status}")
        if not token:
            return 1
        uid = user_id_of(token)

        # ---------- 设备 A：建板 + 推送 ----------
        subprocess.run([str(ROOT / "tools/launch-hermetic.sh"), dir_a],
                       check=True, stdout=subprocess.DEVNULL)
        state = wait_bridge(dir_a)
        ok("A：封闭实例就绪", (state.get("startup") or {}).get("prefs") == "isolated")
        bridge("POST", "/sync/server", {"baseURL": args.server})
        logged = bridge("POST", "/sync/login", {"username": username, "password": password}, timeout=90)
        ok("A：登录", not logged.get("error"), str(logged))
        bridge("POST", "/sync/domain", {"domain": "whiteboard", "enabled": True})
        # 两台实例共享隔离偏好域：游标会从 A 继承到 B（上一台的状态），先重置
        bridge("POST", "/sync/cursors/reset", {})
        rendered = bridge("POST", "/whiteboard", {
            "action": "render", "conversationId": image_conversation, "title": "图片板",
            "blocks": [{"type": "image", "content": uri}],
        })
        ok("A：建带图片的白板", not rendered.get("error"), str(rendered)[:200])
        bridge("POST", "/whiteboard", {
            "action": "render", "conversationId": big_conversation, "title": "大图板",
            "blocks": [{"type": "image", "content": big_uri}],
        })
        sync_now("A 推送")
        status = bridge("GET", "/sync/status")
        ok("A：推送无错误", not status.get("lastError"), str(status.get("lastError")))
        if DATABASE_URL:
            row = mysql(f"SELECT recipient, COUNT(*) FROM remote_blobs WHERE user_id = {uid} GROUP BY recipient")
            ok("服务端：A 上传了且只有一张 to=sync 的图片 blob", row.strip() == "sync\t1", row)
        else:
            skipped("服务端：to=sync 的图片 blob", "未设置 DATABASE_URL")

        # ---- 引用落盘：重启后不重传（v0.8.94 件 4）----
        quit_app()
        time.sleep(1)
        subprocess.run([str(ROOT / "tools/launch-hermetic.sh"), dir_a],
                       check=True, stdout=subprocess.DEVNULL)
        wait_bridge(dir_a)
        sync_now("A 重启后")
        if DATABASE_URL:
            row = mysql(f"SELECT COUNT(*) FROM remote_blobs WHERE user_id = {uid} AND recipient = 'sync'")
            ok("A 重启后不重传（仍只有 1 条 blob）", row.strip() == "1", row)
        else:
            skipped("A 重启后不重传", "未设置 DATABASE_URL")

        refs_path = pathlib.Path(dir_a) / "storage" / "sync.whiteboard.blobs.json"
        ok("引用表已落盘（重启直接复用）", refs_path.is_file(), str(refs_path))

        def age_refs(days):
            """把落盘的引用改老（模拟开了几天）：重启后应走续命而不是重传。"""
            refs = json.loads(refs_path.read_text())
            for ref in refs.values():
                ref["uploadedAt"] = float(ref["uploadedAt"]) - days * 86_400
            refs_path.write_text(json.dumps(refs))

        if DATABASE_URL and refs_path.is_file():
            def expires_left():
                raw = mysql(f"SELECT TIMESTAMPDIFF(SECOND, UTC_TIMESTAMP(), expires_at) "
                            f"FROM remote_blobs WHERE user_id = {uid} AND recipient = 'sync'")
                return int(raw) if raw.strip().isdigit() else 0

            # 到期前续命：把服务端剩余寿命拨到 2 天、把客户端引用改老 5 天 →
            # 客户端应 POST renew（把窗口重置回 ~7 天）而不是重传。
            mysql(f"UPDATE remote_blobs SET expires_at = UTC_TIMESTAMP() + INTERVAL 2 DAY "
                  f"WHERE user_id = {uid} AND recipient = 'sync'")
            before = expires_left()
            quit_app()
            time.sleep(1)
            age_refs(5)
            subprocess.run([str(ROOT / "tools/launch-hermetic.sh"), dir_a],
                           check=True, stdout=subprocess.DEVNULL)
            wait_bridge(dir_a)
            sync_now("A 续命")
            after = expires_left()
            ok("到期前续命：剩余寿命从 ~2 天推回 ~7 天",
               after >= 6.9 * 86400 and after > before + 3 * 86400,
               f"{before} → {after}")
            row = mysql(f"SELECT COUNT(*) FROM remote_blobs WHERE user_id = {uid} AND recipient = 'sync'")
            ok("续命不新增 blob", row.strip() == "1", row)

            # 过期 → renew 404 → 持有原图的设备重传换新引用 → 新设备仍能拿到图。
            old_id = mysql(f"SELECT id FROM remote_blobs WHERE user_id = {uid} AND recipient = 'sync'").strip()
            mysql(f"UPDATE remote_blobs SET expires_at = '2000-01-01 00:00:00' WHERE id = '{old_id}'")
            quit_app()
            time.sleep(1)
            age_refs(5)
            subprocess.run([str(ROOT / "tools/launch-hermetic.sh"), dir_a],
                           check=True, stdout=subprocess.DEVNULL)
            wait_bridge(dir_a)
            sync_now("A 过期重传")
            new_id = mysql(f"SELECT id FROM remote_blobs WHERE user_id = {uid} AND recipient = 'sync'").strip()
            ok("过期后重传：换了新 blob id", bool(new_id) and new_id != old_id, f"{old_id} → {new_id}")
            row = mysql(f"SELECT COUNT(*) FROM remote_blobs WHERE user_id = {uid} AND recipient = 'sync'")
            ok("过期行被惰性清扫，仍只有 1 条", row.strip() == "1", row)
        else:
            skipped("到期前续命 / 过期重传", "未设置 DATABASE_URL")
        quit_app()

        # ---------- 设备 B：拉取 + 补图 ----------
        subprocess.run([str(ROOT / "tools/launch-hermetic.sh"), dir_b],
                       check=True, stdout=subprocess.DEVNULL)
        wait_bridge(dir_b)
        bridge("POST", "/sync/server", {"baseURL": args.server})
        logged = bridge("POST", "/sync/login", {"username": username, "password": password}, timeout=90)
        ok("B：登录", not logged.get("error"), str(logged))
        bridge("POST", "/sync/domain", {"domain": "whiteboard", "enabled": True})
        bridge("POST", "/sync/cursors/reset", {})
        sync_now("B 拉取")
        deadline = time.time() + 30
        content = ""
        while time.time() < deadline:
            payload = board(image_conversation)
            board_payload = payload.get("data") or payload.get("board") or payload
            blocks = (board_payload or {}).get("blocks") or []
            if blocks and blocks[0].get("content", "").startswith("data:"):
                content = blocks[0]["content"]
                break
            time.sleep(0.5)
        ok("B：收到白板且图片已回填成同一张（字节一致）",
           content == uri, f"prefix={content[:40]!r} len={len(content)}")
        big_payload = board(big_conversation)
        big_blocks = ((big_payload.get("data") or big_payload.get("board") or big_payload) or {}).get("blocks") or []
        ok("B：超 2MB 的图片两端都保持旧占位符",
           big_blocks and big_blocks[0].get("content") == "__unsynced-image__",
           str(big_blocks)[:160])
        if DATABASE_URL:
            row = mysql(f"SELECT COUNT(*) FROM remote_blobs WHERE user_id = {uid}")
            ok("服务端：没有因为大图多出 blob", row.strip() == "1", row)
        ok("收尾：B 的同步没有把白板标脏重推", not bridge("GET", "/sync/status").get("lastError"))
        outcome = 1 if any(result is False for _, result in checks) else 0
    finally:
        try:
            quit_app()
        except Exception:
            pass
        if args.keep:
            print(f"kept data dirs: {dir_a} {dir_b}")
        else:
            shutil.rmtree(dir_a, ignore_errors=True)
            shutil.rmtree(dir_b, ignore_errors=True)
        shutil.rmtree(work, ignore_errors=True)
        failed = [label for label, result in checks if result is False]
        passed = sum(1 for _, result in checks if result is True)
        skipped_n = sum(1 for _, result in checks if result is None)
        print(f"\n白板图片 E2E：{passed}/{len(checks) - skipped_n} 通过" + (f"，跳过 {skipped_n}" if skipped_n else ""))
        for label in failed:
            print("  ✗", label)
        if token and DATABASE_URL:
            try:
                mysql(f"DELETE FROM users WHERE username = '{username}'")
            except Exception as exc:
                print(f"△ 测试账号 {username} 没清掉：{exc}")
    return outcome


if __name__ == "__main__":
    sys.exit(main())
