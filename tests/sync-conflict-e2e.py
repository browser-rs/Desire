#!/usr/bin/env python3
"""双设备同步 E2E：书签域的冲突闭环 + 凭据 / 技能域的跨设备同步（v0.8.92 件 1、2）。

用两个独立 data-dir 的 Desire 实例（同一台机器、顺序启动）模拟两台设备：

  bookmarks（默认）：A 建两条书签 → B 拉取后改标题 → A 再推（LWW 输掉）→ 冲突卡出现 →
      一条"采用本地"、一条"采用远端" → A 重推 / B 再拉，两端收敛；检查冲突审计记录。

  passwords / payment_cards：A 新增两条 → B 出现且**秘密本体一致** → B 改一条 → A 采纳 →
      A 删一条 → B 消失 → 两端各改同一条 → A 输掉 LWW、冲突记录可见且**标签不含秘密** →
      两端收敛。每个落库点直接查库：条数、墓碑形状、库里只有密文。

  agent_skills：同一套流程跑在技能目录的文件上（相对路径是身份、正文比对的
      是文件内容）；另一端还要"技能加载命中"。

  agent_prefs：A 建带请求头与 Key 的档案 + 自定义搜索引擎 → B 收到"没有 Key、
      没有请求头的档案" → B 改 → A 采纳 → A 删 → B 消失；库里找不到请求头、Key、名字。

依赖：本机 MySQL/Redis + 本地 API（默认 http://127.0.0.1:18090）。无 API 时明确 SKIP
（退出码 0，不假绿）。查库断言需要 `mysql` 命令行与 `DATABASE_URL`——没有时这些断言
单独计为"跳过"并在结尾列出，不算通过。

用法：
  python3 tests/sync-conflict-e2e.py [--server URL]
      [--domain bookmarks|passwords|payment_cards|agent_skills|agent_prefs[,…]] [--keep]

只需要桥，不需要前台：实例在后台启动（不 `--activate`），安装版开着也可以跑。
测试账号建在本地库上，用户名唯一；脚本只按 DerivedData 路径启动/退出开发实例，不碰安装版。
"""

import argparse
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

ROOT = pathlib.Path(__file__).resolve().parents[1]
BRIDGE = "http://127.0.0.1:8799"
DEFAULT_SERVER = "http://127.0.0.1:18090"
## 封闭实例的隔离偏好域（AGENTS.md：`--data-dir` 启动时偏好落在独立的 automation 域）
ISOLATED_PREFS = "me.siwi.Desire.automation"

DATABASE_URL = os.environ.get("DATABASE_URL", "")
## 调试：置 1 时结尾不删测试账号（它的同步行随之保留，方便事后查库）。
KEEP_USER = os.environ.get("SYNC_E2E_KEEP_USER", "") == "1"


def http(method, url, body=None, timeout=30):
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
    return http(method, BRIDGE + path, body, timeout)


def wait_bridge(data_dir, timeout=40):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            state = bridge("GET", "/state", timeout=2)
            startup = state.get("startup") or {}
            if startup.get("dataDir") == data_dir:
                return state
        except Exception:
            pass
        time.sleep(0.4)
    raise RuntimeError(f"bridge did not come up for {data_dir}")


def launch(data_dir):
    # 后台启动：这套流程只走桥，不需要实例在前台。
    subprocess.run([str(ROOT / "tools/launch-hermetic.sh"), data_dir],
                   check=True, stdout=subprocess.DEVNULL)
    return wait_bridge(data_dir)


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


def wait_condition(label, fn, timeout=20, interval=0.5):
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        last = fn()
        if last:
            return last
        time.sleep(interval)
    raise AssertionError(f"{label} timed out (last={last!r})")


def sync_now(label):
    """显式同步两轮：第一轮可能被自动同步挡回（guard 返回时并不报错），
    等它落地后再推一次，确保本轮本地改动已经上送。"""
    status = {}
    for attempt in range(2):
        deadline = time.time() + 60
        while time.time() < deadline:
            result = bridge("POST", "/sync/now", {})
            if not result.get("error"):
                break
            time.sleep(0.8)
        else:
            raise AssertionError(f"{label}: /sync/now did not start")
        while time.time() < deadline:
            status = bridge("GET", "/sync/status")
            if not status.get("syncing"):
                break
            time.sleep(0.5)
        if attempt == 0:
            time.sleep(1.0)
    return status


def reset_cursors():
    """游标存在共享的隔离偏好里：清掉，让下一个实例启动后从头拉取（幂等）。"""
    bridge("POST", "/sync/cursors/reset", {})


# ---------- 查库（需要 mysql 命令行；没有就明确跳过） ----------

def mysql_query(sql: str) -> str:
    assert DATABASE_URL.startswith("mysql://"), "DATABASE_URL 需为 mysql:// 形式"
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


def db_rows(username: str, domain: str):
    """该用户在某域的全部行：[(client_id, payload 文本, 是否墓碑)]；无库返回 None。"""
    if not DATABASE_URL:
        return None
    user_id = mysql_query(f"SELECT id FROM users WHERE username = '{username}'").strip()
    if not user_id:
        return []
    text = mysql_query(
        f"SELECT client_id, CAST(payload AS CHAR), deleted_at IS NOT NULL FROM sync_items "
        f"WHERE user_id = {user_id} AND domain = '{domain}' ORDER BY client_id")
    rows = []
    for line in text.splitlines():
        client_id, payload, deleted = line.split("\t")
        rows.append((client_id, payload, deleted == "1"))
    return rows


def db_rows_detail(username: str, domain: str):
    """调试用：每行的 client_id 前缀 / 创建 / 更新时间 / 是否墓碑。"""
    if not DATABASE_URL:
        return "（未设置 DATABASE_URL）"
    user_id = mysql_query(f"SELECT id FROM users WHERE username = '{username}'").strip()
    if not user_id:
        return "（账号已不存在）"
    return mysql_query(
        f"SELECT CONCAT(LEFT(client_id, 8)), created_at, updated_at, deleted_at IS NOT NULL "
        f"FROM sync_items WHERE user_id = {user_id} AND domain = '{domain}' ORDER BY created_at, client_id")


def db_check_ciphertext(flow, rows, label, check):
    """库里只有密文：秘密与明文身份都不出现；活条目的 payload 是 {v, ct}，墓碑没有 payload。"""
    if rows is None:
        return
    text = "\n".join("\t".join(str(field) for field in row) for row in rows)
    for needle in flow.plaintext_needles():
        check(f"{label}：库里找不到明文 {needle[:4]}…", needle not in text)
    for client_id, payload, deleted in rows:
        check(f"{label}：client_id 是 HMAC（43 字符的 base64URL，不是明文身份）",
              len(client_id) == 43 and client_id.isascii())
        if deleted:
            check(f"{label}：墓碑行没有 payload", payload == "NULL")
        else:
            try:
                envelope = json.loads(payload)
            except Exception:
                envelope = None
            check(f"{label}：活条目的 payload 是 {{v, ct}} 信封",
                  isinstance(envelope, dict) and set(envelope) == {"v", "ct"})


# ---------- 凭据域的桥适配 ----------

class PasswordFlow:
    """密码域：一条凭据 = (域名, 用户名)；秘密 = 密码本体。"""
    domain = "passwords"
    noun = "凭据"

    def __init__(self, tag):
        self.site = f"cred-{tag}.example"
        self.key1, self.key2 = "alice", "bob"
        self.secret1, self.secret2 = "W3ak-Pass-1", "Str0ng-Pass-2"
        self.secret1_newer = "B-Newer-Pass-3"
        self.secret1_a, self.secret1_b = "A-Stale-Pass-4", "B-Wins-Pass-5"

    def _entry(self, username):
        return {"domain": self.site, "username": username}

    def seed(self):
        for username, secret in ((self.key1, self.secret1), (self.key2, self.secret2)):
            bridge("POST", "/passwords/add", {**self._entry(username), "password": secret})

    def names(self):
        return sorted(e["username"] for e in bridge("GET", "/passwords").get("entries", [])
                      if e["domain"] == self.site)

    def update(self, name, secret):
        bridge("POST", "/passwords/update", {**self._entry(name), "newPassword": secret})

    def delete(self, name):
        bridge("POST", "/passwords/delete", self._entry(name))

    def verify(self, name, secret):
        return bridge("POST", "/passwords/verify",
                      {**self._entry(name), "password": secret}).get("matches") is True

    def expected_rows(self, stage):
        """库里该有的行（按"是否墓碑"排序）：凭据域只有这两条。stage = initial / after_delete。"""
        return [False, False] if stage == "initial" else [False, True]

    def label_token(self):
        return self.key1

    def plaintext_needles(self):
        # 密码本体 + 明文身份（线上 client_id 是身份的 HMAC）
        return [self.secret1, self.secret2, self.secret1_newer, self.secret1_a, self.secret1_b,
                f"{self.site}{self.key1}", f"{self.site}{self.key2}"]


class CardFlow:
    """支付卡域：身份 = 卡片 UUID（随载荷走）；秘密 = 卡号。标签用来在另一台设备上认回卡片。"""
    domain = "payment_cards"
    noun = "凭据"

    def __init__(self, tag):
        self.tag = tag
        self.key1, self.key2 = f"visa-{tag}", f"mc-{tag}"
        self.secret1, self.secret2 = "4111111111111111", "5500005555555559"
        self.secret1_newer = "5555555555554444"
        self.secret1_a, self.secret1_b = "4222222222222", "378282246310005"

    def _id(self, label):
        cards = bridge("GET", "/payment-cards").get("cards") or []
        return next((c["id"] for c in cards if c["label"] == label), None)

    def seed(self):
        for label, number, month, year in ((self.key1, self.secret1, 12, 2028),
                                           (self.key2, self.secret2, 6, 2030)):
            bridge("POST", "/payment-cards/add", {"label": label, "holder": f"Holder {label}",
                                                  "number": number, "month": month, "year": year})

    def names(self):
        return sorted(c["label"] for c in bridge("GET", "/payment-cards").get("cards") or []
                      if c["label"].endswith(f"-{self.tag}"))

    def update(self, name, number):
        bridge("POST", "/payment-cards/update", {"id": self._id(name), "number": number})

    def delete(self, name):
        bridge("POST", "/payment-cards/delete", {"id": self._id(name)})

    def verify(self, name, number):
        card_id = self._id(name)
        return bool(card_id) and bridge("POST", "/payment-cards/verify",
                                        {"id": card_id, "number": number}).get("matches") is True

    def expected_rows(self, stage):
        return [False, False] if stage == "initial" else [False, True]

    def label_token(self):
        return self.key1

    def plaintext_needles(self):
        return [self.secret1, self.secret2, self.secret1_newer, self.secret1_a, self.secret1_b]


class SkillFlow:
    """技能域：一条记录 = 技能目录下的一个文件（相对路径）；"秘密" = 文件正文。
    测试文件都放在自己的子目录里——新实例可能已经带着别的技能（站点下载技能等），不参与断言。"""
    domain = "agent_skills"
    noun = "技能文件"

    def __init__(self, tag):
        self.tag = tag
        self.site = f"e2e-sync-{tag}"
        self.key1, self.key2 = f"{self.site}/SKILL.md", f"{self.site}/notes.txt"
        self.secret1 = (f"---\nname: {self.site}\ndescription: E2E 同步用技能 {tag}\n---\n"
                        f"# E2E 技能\n正文 BODY-ONE-{tag}\n")
        self.secret2 = f"附属文件 BODY-TWO-{tag}\n"
        self.secret1_newer = self.secret1.replace("BODY-ONE", "BODY-ONE-BNEW")
        self.secret1_a = self.secret1.replace("BODY-ONE", "BODY-ONE-ASTALE")
        self.secret1_b = self.secret1.replace("BODY-ONE", "BODY-ONE-BWINS")

    def seed(self):
        for path, content in ((self.key1, self.secret1), (self.key2, self.secret2)):
            bridge("POST", "/skills/file/write", {"path": path, "content": content})

    def names(self):
        files = bridge("GET", "/skills/files").get("files") or []
        return sorted(p for p in files if p.startswith(self.site + "/"))

    def update(self, name, content):
        bridge("POST", "/skills/file/write", {"path": name, "content": content})

    def delete(self, name):
        bridge("POST", "/skills/file/delete", {"path": name})

    def verify(self, name, content):
        return bridge("GET", f"/skills/file?path={urllib.parse.quote(name, safe='')}").get("content") == content

    def expected_rows(self, stage):
        """技能域：目录里每个文件一条记录（新实例自带二十来个内置技能，线上的 client_id
        是 HMAC、认不出是哪条），所以行形状跟当时的目录走；删掉的那条多出一行墓碑。"""
        live = [False] * len(bridge("GET", "/skills/files").get("files") or [])
        return live if stage == "initial" else live + [True]

    def debug_dump(self):
        status = bridge("GET", "/sync/status")
        files = bridge("GET", "/skills/files").get("files") or []
        return json.dumps({"files_count": len(files), "files_tail": files[-6:],
                           "lastError": status.get("lastError"), "auth": status.get("auth"),
                           "domain": (status.get("domains") or {}).get("agent_skills"),
                           "cursor": (status.get("cursors") or {}).get("agent_skills")},
                          ensure_ascii=False) + "\n" + db_rows_detail(status.get("auth") or "", "agent_skills")

    def after_pull(self, check):
        # 计划里的验收口径：另一台设备上技能不只是文件到了，还要"技能加载命中"。
        names = [s.get("name") for s in bridge("GET", "/skills").get("skills") or []]
        check("B：同步来的技能已加载（GET /skills 里有它）", self.site in names, str(names))

    def label_token(self):
        return self.site

    def plaintext_needles(self):
        # 只比正文：相对路径是身份，冲突标签按设计就是它。
        return [self.secret1, self.secret2, self.secret1_newer, self.secret1_a, self.secret1_b]


FLOWS = {"passwords": PasswordFlow, "payment_cards": CardFlow, "agent_skills": SkillFlow}
## 需要查库断言的域（agent_prefs 的流程单独写，见 run_agent_prefs）
DB_DOMAINS = set(FLOWS) | {"agent_prefs"}


# ---------- 书签域：冲突闭环（v0.8.83） ----------

def bookmark_tree():
    return bridge("GET", "/bookmarks?tree=1").get("tree") or []


def flatten(nodes):
    out = []
    for node in nodes:
        out.append(node)
        out.extend(flatten(node.get("children") or []))
    return out


def bookmark_by_url(url):
    return next((b for b in flatten(bookmark_tree()) if b.get("url") == url), None)


def bookmark_title(url):
    node = bookmark_by_url(url)
    return (node or {}).get("title")


def run_bookmarks(args, username, password, dir_a, dir_b, check):
    url_a = f"https://sync-e2e.example/{username}/a"
    url_b = f"https://sync-e2e.example/{username}/b"

    # ---------- 设备 A：建两条书签并同步 ----------
    launch(dir_a)
    # 同一份隔离偏好会被历史运行留下冲突/审计记录——先清干净，
    # 否则本次的条数断言会把上一轮的记录算进来。
    bridge("POST", "/sync/conflicts/clear", {})
    bridge("POST", "/sync/conflicts/audit/clear", {})
    bridge("POST", "/sync/server", {"baseURL": args.server})
    registered = bridge("POST", "/sync/register",
                        {"username": username, "password": password}, timeout=90)
    check("A 注册成功", not registered.get("error")
          and registered.get("auth") == username, str(registered))
    if registered.get("error"):
        return 1
    bridge("POST", "/sync/domain", {"domain": "bookmarks", "enabled": True})
    bridge("POST", "/bookmarks/add", {"title": "Sync A1", "url": url_a})
    bridge("POST", "/bookmarks/add", {"title": "Sync A2", "url": url_b})
    first_sync = sync_now("A initial")
    check("A 首轮同步无错误", not first_sync.get("lastError"), str(first_sync.get("lastError") or ""))
    reset_cursors()
    quit_app()

    # ---------- 设备 B：拉取后改标题并推 ----------
    launch(dir_b)
    bridge("POST", "/sync/server", {"baseURL": args.server})
    logged_in = bridge("POST", "/sync/login",
                       {"username": username, "password": password}, timeout=90)
    check("B 登录成功", not logged_in.get("error")
          and logged_in.get("auth") == username, str(logged_in))
    if logged_in.get("error"):
        return 1
    bridge("POST", "/sync/domain", {"domain": "bookmarks", "enabled": True})
    sync_now("B pull")
    try:
        wait_condition("B 收到 A 的书签",
                       lambda: bookmark_title(url_a) == "Sync A1"
                       and bookmark_title(url_b) == "Sync A2")
    except AssertionError:
        print("[debug] B sync status:", bridge("GET", "/sync/status"))
        print("[debug] B bookmarks:", [b.get("title") for b in flatten(bookmark_tree())])
        raise
    check("B 拉到 A 的书签", True)

    for url, title in ((url_a, "Sync B1"), (url_b, "Sync B2")):
        node = bookmark_by_url(url)
        bridge("POST", "/bookmarks/update", {"id": node["id"], "title": title})
    pushed = sync_now("B push")
    check("B 推送无错误", not pushed.get("lastError"), str(pushed.get("lastError") or ""))
    # 同一份隔离偏好被两个实例继承：清游标让 A 启动时从头对账（推本地旧版）。
    reset_cursors()
    quit_app()

    # ---------- A 再推：输掉 LWW，出现两条冲突 ----------
    launch(dir_a)
    # 封闭实例的密钥异步就绪，"启动首轮全脏"可能没跑到；显式补脏标记，
    # 模拟离线设备带着旧内容上线（这是冲突产生的前提）。
    bridge("POST", "/sync/dirty/mark-all", {})
    sync_now("A conflict")

    def bookmark_conflicts():
        return [c for c in bridge("GET", "/sync/conflicts").get("conflicts") or []
                if c.get("domain") == "bookmarks"]

    conflicts = wait_condition(
        "A 冲突卡出现",
        lambda: bookmark_conflicts() if len(bookmark_conflicts()) >= 2 else None,
        timeout=25)
    check("A 出现两条书签冲突", len(conflicts) == 2, str(conflicts))
    check("冲突记录带本地快照",
          all(c.get("hasLocal") for c in conflicts), str(conflicts))
    labels = sorted(c.get("label") or "" for c in conflicts)
    check("冲突标签可读",
          len(labels) == 2 and "Sync B1" in labels[0] and "Sync B2" in labels[1],
          str(labels))

    note_local = next(c for c in conflicts if "Sync B1" in (c.get("label") or ""))
    note_remote = next(c for c in conflicts if "Sync B2" in (c.get("label") or ""))

    # 手机走 remote 帧（与 iPhone 同步健康页同一处理函数），不是桥的直连动作。
    bad = bridge("POST", "/remote/dispatch", {"json": json.dumps(
        {"t": "syncConflict", "id": "not-a-uuid", "flag": True})})
    check("Remote 非法 id 不改变冲突", len(bookmark_conflicts()) == 2, str(bad))

    resolved = bridge("POST", "/remote/dispatch", {"json": json.dumps(
        {"t": "syncConflict", "id": note_local["id"], "flag": True})})
    frames = resolved.get("frames") or []
    check("Remote 采用本地被接受", resolved.get("ok") is True
          and any(f.get("t") == "syncHealth" for f in frames), str(resolved))
    resolved = bridge("POST", "/remote/dispatch", {"json": json.dumps(
        {"t": "syncConflict", "id": note_remote["id"], "flag": False})})
    frames = resolved.get("frames") or []
    check("Remote 采用远端被接受", resolved.get("ok") is True
          and any(f.get("t") == "syncHealth" for f in frames), str(resolved))

    wait_condition("A 采用本地后标题恢复",
                   lambda: bookmark_title(url_a) == "Sync A1")
    check("A 采用本地恢复原内容", bookmark_title(url_a) == "Sync A1")
    check("A 采用远端保留服务端内容", bookmark_title(url_b) == "Sync B2")
    audit = bridge("GET", "/sync/conflicts/audit")
    entries = audit.get("audit") or []
    check("审计记录两条", len(entries) == 2, str(entries))
    check("审计含本地/远端与结果",
          {(e.get("resolution"), e.get("result")) for e in entries}
          == {("local", "applied"), ("remote", "kept-remote")}, str(entries))
    sync_now("A resolve push")
    # 游标在共享隔离偏好里：清掉让 B 启动后从头拉取（否则继承 A 的游标会漏）。
    reset_cursors()
    quit_app()

    # ---------- B 再拉：两端收敛 ----------
    launch(dir_b)
    sync_now("B converge")
    wait_condition("B 收敛到 A",
                   lambda: bookmark_title(url_a) == "Sync A1"
                   and bookmark_title(url_b) == "Sync B2")
    check("B 拉取后采用本地的条目已更新", bookmark_title(url_a) == "Sync A1")
    check("B 采用远端的条目保持不变", bookmark_title(url_b) == "Sync B2")

    # ---------- v0.9.0 件 2：档案远端清理（墓碑路径；只动 @<profileID> 后缀域） ----------
    quit_app()
    launch(dir_a)
    bridge("POST", "/sync/server", {"baseURL": args.server})
    bridge("POST", "/sync/login",
           {"username": username, "password": password}, timeout=90)
    bridge("POST", "/profiles/add", {"name": "PurgeProbe"})
    bridge("POST", "/profiles/active", {"name": "PurgeProbe"})
    scoped_url = f"https://sync-e2e.example/{username}/scoped"
    bridge("POST", "/bookmarks/add", {"title": "Scoped One", "url": scoped_url})
    sync_now("A scoped push")
    profiles = bridge("GET", "/profiles")
    probe = next((p for p in profiles.get("profiles") or []
                  if p.get("name") == "PurgeProbe"), None)
    check("清理：临时档案已创建", probe is not None, str(profiles))
    if probe is not None:
        dry = bridge("POST", "/sync/purge-profile",
                     {"profileID": probe["id"], "dryRun": True}, timeout=90)
        check("清理：干跑发现远端条目",
              dry.get("ok") is True and (dry.get("total") or 0) >= 1, str(dry))
        purged = bridge("POST", "/sync/purge-profile",
                        {"profileID": probe["id"]}, timeout=90)
        check("清理：墓碑推送成功", purged.get("ok") is True, str(purged))
        again = bridge("POST", "/sync/purge-profile",
                       {"profileID": probe["id"], "dryRun": True}, timeout=90)
        check("清理：清理后远端无存活条目",
              again.get("ok") is True and (again.get("total") or 0) == 0, str(again))
        # 默认档案的数据必须完好（清理只按后缀匹配域）。
        bridge("POST", "/profiles/active", {"name": ""})
        wait_condition("清理后默认档案书签仍在",
                       lambda: bookmark_title(url_a) == "Sync A1")
        check("清理：默认档案书签不受影响", bookmark_title(url_a) == "Sync A1")
    bridge("POST", "/profiles/remove", {"name": "PurgeProbe"})
    quit_app()
    return 0


# ---------- 推广位域：删除与修改跨设备（v0.8.95 件 1） ----------

def promotion_goals():
    return bridge("GET", "/promotion/state").get("goals") or []


def promotion_goal(goal_id):
    return next((g for g in promotion_goals() if g.get("id") == goal_id), None)


def run_promotion(args, username, password, dir_a, dir_b, check):
    # ---------- A：建目标并同步 ----------
    launch(dir_a)
    bridge("POST", "/sync/conflicts/clear", {})
    bridge("POST", "/sync/conflicts/audit/clear", {})
    bridge("POST", "/sync/server", {"baseURL": args.server})
    registered = bridge("POST", "/sync/register",
                        {"username": username, "password": password}, timeout=90)
    check("A 注册成功", not registered.get("error")
          and registered.get("auth") == username, str(registered))
    if registered.get("error"):
        return 1
    bridge("POST", "/sync/domain", {"domain": "promotion", "enabled": True})
    created = bridge("POST", "/promotion/goal", {"title": "Sync goal"})
    goal_id = (created.get("goal") or {}).get("id")
    check("A 建目标成功", bool(goal_id), str(created))
    if not goal_id:
        return 1
    first = sync_now("A initial")
    check("A 首轮同步无错误", not first.get("lastError"), str(first.get("lastError") or ""))
    reset_cursors()
    quit_app()

    # ---------- B：拉取，改目标状态并推 ----------
    launch(dir_b)
    bridge("POST", "/sync/server", {"baseURL": args.server})
    logged_in = bridge("POST", "/sync/login",
                       {"username": username, "password": password}, timeout=90)
    check("B 登录成功", not logged_in.get("error")
          and logged_in.get("auth") == username, str(logged_in))
    if logged_in.get("error"):
        return 1
    bridge("POST", "/sync/domain", {"domain": "promotion", "enabled": True})
    sync_now("B pull")
    wait_condition("B 收到 A 的目标", lambda: promotion_goal(goal_id))
    check("B 拉到 A 的目标", promotion_goal(goal_id) is not None)
    edited = bridge("POST", "/promotion/goal/active", {"id": goal_id, "active": False})
    check("B 改目标状态成功", edited.get("ok") is True, str(edited))
    pushed = sync_now("B push edit")
    check("B 推送修改无错误", not pushed.get("lastError"), str(pushed.get("lastError") or ""))
    reset_cursors()
    quit_app()

    # ---------- A：拉到修改（旧实现拿 createdAt 当戳，这里永远拉不到） ----------
    launch(dir_a)
    sync_now("A pull edit")
    try:
        wait_condition("A 收到目标修改",
                       lambda: (promotion_goal(goal_id) or {}).get("isActive") is False)
    except AssertionError:
        print("[debug] A promotion:", promotion_goals())
        print("[debug] A sync status:", bridge("GET", "/sync/status"))
        raise
    check("A 目标状态跟随 B 的修改", (promotion_goal(goal_id) or {}).get("isActive") is False)

    # A 删除 → 墓碑上送 → 服务端确认后清账
    removed = bridge("POST", "/promotion/goal/remove", {"id": goal_id})
    check("A 删除目标", removed.get("ok") is True, str(removed))
    deleted = sync_now("A push delete")
    check("A 删除推送无错误", not deleted.get("lastError"), str(deleted.get("lastError") or ""))
    pending = (deleted.get("pendingDeletions") or {}).get("promotion")
    check("A 推完待删归零（清账对得上）", pending == 0, f"pending={pending}")
    reset_cursors()
    quit_app()

    # ---------- B：收到墓碑并删除；重启后不复活 ----------
    launch(dir_b)
    sync_now("B pull delete")
    wait_condition("B 收到删除", lambda: promotion_goal(goal_id) is None)
    check("B 删除目标", promotion_goal(goal_id) is None)
    b_pending = (bridge("GET", "/sync/status").get("pendingDeletions") or {}).get("promotion")
    check("B 应用远端删除不记本地墓碑", b_pending == 0, f"pending={b_pending}")
    quit_app()

    launch(dir_b)
    sync_now("B restart")
    check("B 重启后目标不复活", promotion_goal(goal_id) is None)
    check("B 重启后待删仍为零",
          (bridge("GET", "/sync/status").get("pendingDeletions") or {}).get("promotion") == 0)
    quit_app()
    return 0


# ---------- 凭据域：跨设备同步（v0.8.92 件 1） ----------

def run_credentials(flow, args, username, password, dir_a, dir_b, check):
    domain = flow.domain
    k1, k2 = flow.key1, flow.key2

    # ---------- A：默认关闭 → 打开 → 新增两条 → 上送 ----------
    launch(dir_a)
    bridge("POST", "/sync/conflicts/clear", {})
    bridge("POST", "/sync/conflicts/audit/clear", {})
    bridge("POST", "/sync/server", {"baseURL": args.server})
    registered = bridge("POST", "/sync/register",
                        {"username": username, "password": password}, timeout=90)
    if "already registered" in str(registered.get("error")):
        # 多域同账号：账号是前一个域建的，这里改成登录。
        registered = bridge("POST", "/sync/login",
                            {"username": username, "password": password}, timeout=90)
    check("A 注册成功（同账号续跑时为登录）", not registered.get("error")
          and registered.get("auth") == username, str(registered))
    if registered.get("error"):
        return 1
    check(f"A：{domain} 域默认关闭", bridge("GET", "/sync/status").get("enabled", {}).get(domain) is False)
    bridge("POST", "/sync/domain", {"domain": domain, "enabled": True})
    check("A：打开后 /sync/status 报已启用", bridge("GET", "/sync/status").get("enabled", {}).get(domain) is True)
    flow.seed()
    check(f"A：两条{flow.noun}在本地", flow.names() == sorted([k1, k2]), str(flow.names()))
    check("A：本机的秘密与写入时一致", flow.verify(k1, flow.secret1) and flow.verify(k2, flow.secret2))
    status = sync_now("A initial")
    check("A 首轮同步无错误", not status.get("lastError"), str(status.get("lastError") or ""))
    rows = db_rows(username, domain)
    if rows is not None:
        check(f"查库：A 上送后每条{flow.noun}一行活条目、没有墓碑",
              sorted(r[2] for r in rows) == flow.expected_rows("initial"),
              f"库里 {len(rows)} 行，目录/本地应有 {len(flow.expected_rows('initial'))} 行")
    db_check_ciphertext(flow, rows, "查库 A", check)
    reset_cursors()
    quit_app()

    # ---------- B：拉取 → 元数据与秘密本体都到 ----------
    launch(dir_b)
    bridge("POST", "/sync/server", {"baseURL": args.server})
    logged_in = bridge("POST", "/sync/login",
                       {"username": username, "password": password}, timeout=90)
    check("B 登录成功", not logged_in.get("error")
          and logged_in.get("auth") == username, str(logged_in))
    if logged_in.get("error"):
        return 1
    bridge("POST", "/sync/domain", {"domain": domain, "enabled": True})
    sync_now("B pull")
    try:
        wait_condition(f"B 收到两条{flow.noun}", lambda: flow.names() == sorted([k1, k2]))
    except AssertionError:
        if hasattr(flow, "debug_dump"):
            print("△ 诊断（B 端现场）：", flow.debug_dump())
        raise
    check(f"B 拉到两条{flow.noun}", flow.names() == sorted([k1, k2]))
    if hasattr(flow, "after_pull"):
        flow.after_pull(check)
    check("B：第一条的秘密本体与 A 一致", flow.verify(k1, flow.secret1))
    check("B：第二条的秘密本体与 A 一致", flow.verify(k2, flow.secret2))
    flow.update(k1, flow.secret1_newer)
    check("B：本地改完是新值", flow.verify(k1, flow.secret1_newer))
    sync_now("B push")
    reset_cursors()
    quit_app()

    # ---------- A：采纳 B 的修改 → 删除第二条 → 再做一次不上送的本地修改 ----------
    launch(dir_a)
    bridge("POST", "/sync/dirty/mark-all", {})
    sync_now("A pull update")
    check("A：采纳 B 的新版本", flow.verify(k1, flow.secret1_newer))
    flow.delete(k2)
    check("A：删除后本地只剩一条", flow.names() == [k1], str(flow.names()))
    sync_now("A delete")
    rows = db_rows(username, domain)
    if rows is not None:
        check(f"查库：删除后少一行活条目、多一行墓碑",
              sorted(r[2] for r in rows) == flow.expected_rows("after_delete"),
              f"库里 {len(rows)} 行，目录/本地应有 {len(flow.expected_rows('after_delete'))} 行")
    db_check_ciphertext(flow, rows, "查库 A 删除后", check)
    flow.update(k1, flow.secret1_a)   # 改完立刻退出：不上送，留给后面的冲突
    reset_cursors()
    quit_app()

    # ---------- B：看到删除；再改同一条（时间戳更新）并上送 ----------
    launch(dir_b)
    sync_now("B sees delete")
    wait_condition("B 上被删的那条消失", lambda: flow.names() == [k1])
    check("B：被删的那条消失", flow.names() == [k1], str(flow.names()))
    flow.update(k1, flow.secret1_b)
    sync_now("B conflict push")
    reset_cursors()
    quit_app()

    # ---------- A：带着旧修改上线 → 输掉 LWW；冲突记录可见且不含秘密 ----------
    launch(dir_a)
    bridge("POST", "/sync/dirty/mark-all", {})
    sync_now("A conflict")
    check("A 输掉 LWW：本地变成 B 的版本", flow.verify(k1, flow.secret1_b))
    conflicts = [c for c in bridge("GET", "/sync/conflicts").get("conflicts") or []
                 if c.get("domain") == domain]
    check("A：冲突记录里出现该域的条目", len(conflicts) >= 1, str(conflicts))
    dumped = json.dumps(conflicts, ensure_ascii=False)
    labels = [c.get("label") or "" for c in conflicts]
    # 记录里可能还有别的条目（例如 B 启动时的首轮全量上送把已被删的旧条目又推了一遍，
    # 输给墓碑）——那是正确的 LWW。这里要求：认得出 k1 的那条在，且没有哪条退化成
    # 提取失败时的 client_id 短码。
    check("冲突标签可读（认得出是哪一条）",
          any(flow.label_token() in label for label in labels) and all(len(label) != 8 for label in labels),
          str(labels))
    check("冲突记录不含任何秘密（本地的与服务端的都不出现）",
          not any(secret in dumped for secret in flow.plaintext_needles()))
    reset_cursors()
    quit_app()

    # ---------- B：收敛 ----------
    launch(dir_b)
    sync_now("B converge")
    check("B 收敛：与 A 一致，只剩一条", flow.names() == [k1] and flow.verify(k1, flow.secret1_b))
    return 0


# ---------- agent_prefs 域：模型档案 + 自定义搜索引擎（v0.8.92 件 2） ----------

def run_agent_prefs(args, tag, username, password, dir_a, dir_b, check):
    """A 建一个带请求头与 Key 的档案、一个自定义搜索引擎 → B 收到"没有 Key、没有请求头
    的档案" → B 改档案名、新增引擎 → A 采纳（本机的请求头与 Key 不动）→ A 删 → B 消失。
    查库：agent_prefs 行里找不到请求头的值、Key、档案名、引擎名（都只在密文里）。"""
    name = f"Gateway-{tag}"
    endpoint = f"https://{tag}.invalid/v1/chat/completions"
    header_value = f"sk-HEADER-{tag}"
    api_key = f"sk-KEY-{tag}"
    engine = {"name": f"Engine-{tag}", "searchURL": f"https://{tag}.invalid/search?q=%s",
              "keyword": f"kw{tag}"}
    only_b = f"Only-B-{tag}"
    needles = [header_value, api_key, name, engine["name"], only_b]

    def profiles():
        return {p["id"]: p for p in bridge("GET", "/ai/profiles").get("profiles") or []
                if not p.get("builtin")}

    def engines():
        return {e["id"]: e for e in bridge("GET", "/search-engines").get("engines") or []}

    def stamp(profile_id):
        return (profiles().get(profile_id) or {}).get("updatedAt")

    def db_clean(label):
        rows = db_rows(username, "agent_prefs")
        if rows is None:
            return None
        text = "\n".join(str(field) for row in rows for field in row)
        for needle in needles:
            check(f"{label}：库里找不到明文 {needle[:12]}…", needle not in text)
        for client_id, _payload, deleted in rows:
            check(f"{label}：client_id 是 HMAC（43 字符的 base64URL，不是记录键）",
                  len(client_id) == 43 and client_id.isascii())
        return rows

    def sign_in():
        result = bridge("POST", "/sync/register", {"username": username, "password": password}, timeout=90)
        if "already registered" in str(result.get("error")):
            result = bridge("POST", "/sync/login", {"username": username, "password": password}, timeout=90)
        return result

    # ---------- A：建档案（带请求头 + Key）与引擎 → 上送 ----------
    launch(dir_a)
    bridge("POST", "/sync/conflicts/clear", {})
    bridge("POST", "/sync/conflicts/audit/clear", {})
    bridge("POST", "/sync/server", {"baseURL": args.server})
    signed = sign_in()
    check("A 注册成功（同账号续跑时为登录）", not signed.get("error")
          and signed.get("auth") == username, str(signed))
    if signed.get("error"):
        return 1
    check("A：agent_prefs 域默认开启",
          bridge("GET", "/sync/status").get("enabled", {}).get("agent_prefs") is True)
    pid = bridge("POST", "/ai/profiles", {"name": name, "endpoint": endpoint, "model": "m-e2e-1",
                                          "models": ["m-e2e-1", "m-e2e-2"],
                                          "headers": {"X-Api-Key": header_value}, "key": api_key})["id"]
    eid = bridge("POST", "/search-engines/add", engine)["id"]
    own = profiles().get(pid) or {}
    check("A：档案带着请求头与 Key",
          own.get("headers") == {"X-Api-Key": header_value} and own.get("hasKey") is True, str(own))
    status = sync_now("A initial")
    check("A 首轮同步无错误", not status.get("lastError"), str(status.get("lastError") or ""))
    rows = db_clean("查库 A")
    if rows is not None:
        # 提示词记录按"上次已知值"去重，那份快照在共享的隔离偏好里——这里不断言它。
        check("查库：A 上送后至少两行活条目（档案 + 引擎）",
              sum(1 for r in rows if not r[2]) >= 2, str([(r[0][:6], r[2]) for r in rows]))
    reset_cursors()
    quit_app()

    # ---------- B：收到没有 Key / 请求头的档案 → 改名、新增引擎 → 上送 ----------
    launch(dir_b)
    bridge("POST", "/sync/server", {"baseURL": args.server})
    logged_in = bridge("POST", "/sync/login", {"username": username, "password": password}, timeout=90)
    check("B 登录成功", not logged_in.get("error")
          and logged_in.get("auth") == username, str(logged_in))
    if logged_in.get("error"):
        return 1
    sync_now("B pull")
    got = wait_condition("B 收到档案", lambda: profiles().get(pid)) or {}
    check("B：收到同一个档案（id / 端点 / 模型清单一致）",
          got.get("endpoint") == endpoint and got.get("models") == ["m-e2e-1", "m-e2e-2"], str(got))
    check("B：档案没有 Key（Key 永不出本机）", got.get("hasKey") is False)
    check("B：档案没有请求头（整个字段不同步）", got.get("headers") == {}, str(got.get("headers")))
    check("B：收到自定义搜索引擎", engines().get(eid, {}).get("keyword") == engine["keyword"])
    bridge("POST", "/ai/profiles", {"id": pid, "name": name + "-B"})
    bridge("POST", "/search-engines/add", {"name": only_b, "searchURL": "https://b.invalid/?q=%s"})
    sync_now("B push")
    b_stamp = stamp(pid)
    check("B：改名后档案的修改戳更新了", isinstance(b_stamp, float), str(b_stamp))
    reset_cursors()
    quit_app()

    # ---------- A：采纳 B 的修改；本机的请求头与 Key 不动 → 删除档案与引擎 ----------
    launch(dir_a)
    a_stamp_before = stamp(pid)
    bridge("POST", "/sync/dirty/mark-all", {})
    sync_now("A pull update")
    got = profiles().get(pid) or {}
    check("A：采纳 B 改的档案名", got.get("name") == name + "-B",
          f"A 重启后同步前的戳 {a_stamp_before}、B 改名后的戳 {b_stamp}、A 同步后的名字 {got.get('name')!r}")
    check("A：本机的请求头与 Key 没被动",
          got.get("headers") == {"X-Api-Key": header_value} and got.get("hasKey") is True, str(got))
    check("A：收到 B 新增的引擎", any(e.get("name") == only_b for e in engines().values()))
    bridge("POST", "/ai/profiles/delete", {"id": pid})
    bridge("POST", "/search-engines/remove", {"id": eid})
    sync_now("A delete")
    rows = db_clean("查库 A 删除后")
    if rows is not None:
        check("查库：档案与引擎各留一行墓碑", sum(1 for r in rows if r[2]) == 2,
              str([(r[0][:6], r[2]) for r in rows]))
    reset_cursors()
    quit_app()

    # ---------- B：看到删除 ----------
    launch(dir_b)
    sync_now("B sees delete")
    wait_condition("B 上档案与引擎消失", lambda: pid not in profiles() and eid not in engines())
    check("B：被删的档案消失", pid not in profiles(), str(profiles()))
    check("B：被删的引擎消失", eid not in engines(), str(engines()))
    check("B：自己新增的引擎还在", any(e.get("name") == only_b for e in engines().values()))
    return 0


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--server", default=DEFAULT_SERVER)
    parser.add_argument("--domain", default="bookmarks",
                        help="bookmarks（默认）| promotion | passwords | payment_cards | agent_skills | agent_prefs，逗号分隔")
    parser.add_argument("--keep", action="store_true", help="keep data dirs for debugging")
    args = parser.parse_args()
    wanted = [d.strip() for d in args.domain.split(",") if d.strip()]
    unknown = [d for d in wanted if d not in FLOWS and d not in ("bookmarks", "agent_prefs", "promotion")]
    if unknown:
        print(f"未知域：{unknown}（可选 bookmarks / promotion / passwords / payment_cards / agent_skills / agent_prefs）")
        return 2

    try:
        health = http("GET", args.server + "/health", timeout=3)
        if not (health.get("data") or {}).get("db"):
            print(f"SKIP: sync API has no DB at {args.server}")
            return 0
    except Exception as exc:
        print(f"SKIP: sync API unavailable at {args.server} ({exc})")
        return 0

    tag = uuid.uuid4().hex[:8]
    username = f"SyncE2E{tag}"
    password = f"SyncE2E{tag}9"
    checks = []

    def check(name, condition, detail=""):
        checks.append((name, bool(condition)))
        print(("✓ " if condition else "✗ ") + name + (f"  {detail}" if detail and not condition else ""))

    def run_domain(domain):
        dir_a = tempfile.mkdtemp(prefix=f"desire-sync-{domain}-a-")
        dir_b = tempfile.mkdtemp(prefix=f"desire-sync-{domain}-b-")
        try:
            if domain == "bookmarks":
                return run_bookmarks(args, username, password, dir_a, dir_b, check)
            if domain == "agent_prefs":
                return run_agent_prefs(args, tag, username, password, dir_a, dir_b, check)
            if domain == "promotion":
                return run_promotion(args, username, password, dir_a, dir_b, check)
            return run_credentials(FLOWS[domain](tag), args, username, password, dir_a, dir_b, check)
        finally:
            try:
                quit_app()
            except Exception:
                pass
            if not args.keep:
                shutil.rmtree(dir_a, ignore_errors=True)
                shutil.rmtree(dir_b, ignore_errors=True)
            else:
                print(f"kept data dirs: {dir_a} {dir_b}")

    # 凭据域的开关存在共享的隔离偏好里：先删掉，"默认关闭"才断言得了。
    for domain in wanted:
        if domain in FLOWS:
            subprocess.run(["defaults", "delete", ISOLATED_PREFS, f"sync.enabled.{domain}"],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if not DATABASE_URL and any(d in DB_DOMAINS for d in wanted):
        print("△ 未设置 DATABASE_URL：查库断言（只有密文 / 墓碑形状）全部跳过，不计入通过")

    try:
        for domain in wanted:
            print(f"\n===== 域：{domain} =====")
            rc = run_domain(domain)
            if rc:
                return rc
    finally:
        failed = [name for name, ok in checks if not ok]
        print(f"\n同步 E2E（{', '.join(wanted)}）：{len(checks) - len(failed)}/{len(checks)} 通过"
              + ("" if DATABASE_URL or not any(d in DB_DOMAINS for d in wanted) else "（未查库）"))
        for name in failed:
            print("  ✗", name)
        outcome = 1 if failed else 0
        if DATABASE_URL and not KEEP_USER:
            # 测试账号是本脚本刚建的（用户名带随机 tag）；级联清掉它的同步行。
            try:
                mysql_query(f"DELETE FROM users WHERE username = '{username}'")
            except Exception as exc:
                print(f"△ 测试账号 {username} 没清掉：{exc}")

    return outcome


if __name__ == "__main__":
    sys.exit(main())
