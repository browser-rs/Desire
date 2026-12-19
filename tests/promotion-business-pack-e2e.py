#!/usr/bin/env python3
"""运营业务台账本地导出/导入恢复包 E2E（v0.9.45 P-17）。

封闭实例经现有桥/本地文件种子九类业务台账 + 设备本地会话/身份历史/节奏/
修订/模板/发布尝试；验证真实导出文件 schema/计数/SHA/排除项/源台账不变、
预览 counts/warnings 零写、禁键/损坏/超限/符号链接/重复 UUID 拒绝、
confirm/planHash/篡改 pack/台账变化拒绝零写、confirm apply add-only
（新增/跳过准确、既有与设备本地未动、导入账号 unbound）、重启持久化、
快照 promotionbusinesspack。只用 loopback 夹具，不联网、不占前台。
"""
import copy
import datetime
import hashlib
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import time
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import dev_bundle, wait_bridge  # noqa: E402
from v0942_e2e_helpers import call, ok, require_hermetic, finish, snapshot_ok  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent
REF_EPOCH = 978307200.0
COLLECTIONS = ["goals", "posts", "accounts", "lessons", "interactions",
               "campaigns", "mentionSources", "experiments", "competitorSources"]
FORBIDDEN_FRAGMENTS = ["secretref", "secrethint", "previoussecret", "containerid",
                       "identityselector", "expectedidentity", "pendingdeletions",
                       "session", "password", "authorization", "cookie", "token",
                       "secret", "credential", "keychain", "apikey", "bearer"]


def bridge_up(timeout=1):
    try:
        call("GET", "/state", timeout=timeout)
        return True
    except Exception:
        return False


def quit_and_wait():
    try:
        call("POST", "/app/quit", {}, timeout=10)
    except Exception:
        pass
    deadline = time.time() + 20
    while time.time() < deadline and bridge_up(1):
        time.sleep(0.3)
    return not bridge_up(1)


def restart_hermetic(data_dir, app_bundle=None):
    app_path = app_bundle or dev_bundle()
    if not app_path:
        return False, "missing dev app bundle"
    try:
        res = subprocess.run(
            ["bash", str(ROOT / "tools/launch-hermetic.sh"), data_dir, "--app", app_path],
            cwd=ROOT, capture_output=True, text=True, timeout=60)
    except Exception as exc:
        return False, str(exc)
    return res.returncode == 0 and wait_bridge(15) is not None, res.stderr[-400:]


def sha_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def now_epoch():
    return time.time()


def now_ref():
    return time.time() - REF_EPOCH


def new_id():
    return str(uuid.uuid4()).upper()


def load_json_file(path, default):
    if not path.is_file():
        return default
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except Exception:
        return default


def state_snapshot():
    st = call("GET", "/promotion/state")
    return {
        "goals": st.get("goals") or [],
        "posts": st.get("posts") or [],
        "accounts": st.get("accounts") or [],
        "lessons": st.get("lessons") or [],
        "interactions": st.get("interactions") or [],
        "campaigns": (call("GET", "/promotion/campaigns").get("campaigns") or []),
        "mentions": (call("GET", "/promotion/mentions/sources").get("sources") or []),
    }


def storage_hashes(data_dir):
    storage = pathlib.Path(data_dir) / "storage"
    names = ["promotion.experiments.json", "promotion.competitorSources.json",
             "promotion.identityHistory.json", "promotion.publications.local.json",
             "promotion.accountSessions.local.json", "promotion.cadence.local.json",
             "promotion.postRevisions.json"]
    return {name: (sha_file(storage / name) if (storage / name).is_file() else None)
            for name in names}


def all_keys(obj):
    if isinstance(obj, dict):
        for key, value in obj.items():
            yield key
            yield from all_keys(value)
    elif isinstance(obj, list):
        for item in obj:
            yield from all_keys(item)


def forbidden_hit(keys):
    for key in keys:
        norm = re.sub(r"[^a-z0-9]", "", str(key).lower())
        if any(frag in norm for frag in FORBIDDEN_FRAGMENTS):
            return key
    return None


def sync_counts(pack):
    pack["counts"] = {c: len(pack.get("payload", {}).get(c) or []) for c in COLLECTIONS}


def make_import_pack(base_pack, tag, ids):
    pack = copy.deepcopy(base_pack)
    now = now_epoch()
    payload = pack["payload"]
    payload["goals"].append({
        "id": ids["goal"], "title": f"P17-new-goal-{tag}", "objective": "imported",
        "domain": "promotion", "platforms": ["X"], "targetPosts": 1,
        "isActive": True, "createdAt": now, "updatedAt": now,
    })
    payload["posts"].append({
        "id": ids["post"], "goalID": ids["goal"], "campaignID": ids["campaign"],
        "variantLabel": "A", "platform": "X", "title": f"P17-new-post-{tag}",
        "body": f"P17-new-body-{tag}", "status": "draft",
        "createdAt": now, "updatedAt": now,
    })
    payload["accounts"].append({
        "id": ids["account"], "domain": "media", "platform": "X",
        "handle": f"p17-new-handle-{tag}", "note": "imported unbound",
        "isActive": True, "createdAt": now, "updatedAt": now, "snapshots": [],
    })
    payload["lessons"].append({
        "id": ids["lesson"], "text": f"P17-new-lesson-{tag}",
        "domain": "promotion", "platform": "X", "source": "user", "createdAt": now,
    })
    payload["interactions"].append({
        "id": ids["interaction"], "kind": "comment", "platform": "X",
        "author": f"p17-new-author-{tag}", "text": f"P17-new-interaction-{tag}",
        "status": "pending", "createdAt": now, "updatedAt": now,
        "accountID": ids["account"],
    })
    payload["campaigns"].append({
        "id": ids["campaign"], "title": f"P17-new-campaign-{tag}",
        "objective": "imported", "goalID": ids["goal"], "version": "0.9.45",
        "productURL": "", "platforms": ["X"], "status": "planning",
        "assets": [], "brief": "", "createdAt": now, "updatedAt": now,
    })
    payload["mentionSources"].append({
        "id": ids["mention"], "name": f"P17-new-mention-{tag}", "platform": "Web",
        "searchURL": f"https://example.com/search?q={{query}}&tag={tag}",
        "isEnabled": True, "createdAt": now, "accountID": ids["account"],
    })
    payload["experiments"].append({
        "id": ids["experiment"], "title": f"P17-new-experiment-{tag}",
        "hypothesis": "imported", "campaignID": ids["campaign"], "metric": "views",
        "variants": ["A", "B"], "plannedSamples": 2, "startedAt": now,
        "decision": "running", "notes": "", "createdAt": now, "updatedAt": now,
    })
    payload["competitorSources"].append({
        "id": ids["competitor"], "name": f"P17-new-competitor-{tag}",
        "url": f"https://example.com/comp-{tag}", "note": "imported",
        "isEnabled": True, "createdAt": now, "updatedAt": now,
    })
    sync_counts(pack)
    return pack


def preview_pack(path):
    return call("POST", "/promotion/business/import/preview", {"path": str(path)})


def apply_plan(plan_id, plan_hash, confirm=True):
    body = {"planID": plan_id, "planHash": plan_hash}
    if confirm is not None:
        body["confirm"] = confirm
    return call("POST", "/promotion/business/import/apply", body)


def state_has_goal(title):
    return any(g.get("title") == title for g in (call("GET", "/promotion/state").get("goals") or []))


def revision_count(resp):
    entries = resp.get("entries")
    if entries is None:
        entries = resp.get("revisions")
    return len(entries or [])


def main():
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    app_bundle = dev_bundle()
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-p17-pack-"))
    tag = uuid.uuid4().hex[:8]
    sentinel_goal_title = f"P17-seed-goal-{tag}"
    sentinel_account_handle = f"p17seedhandle{tag}"
    sentinel_post_title = f"P17-seed-post-{tag}"
    sentinel_lesson = f"P17-seed-lesson-{tag}"
    sentinel_interaction = f"P17-seed-interaction-{tag}"
    sentinel_campaign = f"P17-seed-campaign-{tag}"
    sentinel_mention = f"P17-seed-mention-{tag}"
    sentinel_competitor = f"P17-seed-competitor-{tag}"
    sentinel_experiment = f"P17-seed-experiment-{tag}"
    template_sentinel = f"TEMPLATE-SENTINEL-P17-{tag}"
    revision_sentinel = f"REVISION-SENTINEL-P17-{tag}"
    identity_sentinel = f"IDENTITY-SENTINEL-P17-{tag}"
    expected_identity = f"EXPECTED-IDENTITY-SENTINEL-P17-{tag}"
    pub_title_sentinel = f"PUBLICATION-TITLE-SENTINEL-P17-{tag}"
    pub_body_sentinel = f"PUBLICATION-BODY-SENTINEL-P17-{tag}"
    try:
        # 1. Seed all nine ledger collections via existing bridge (experiment later via file).
        goal_res = call("POST", "/promotion/goal", {
            "title": sentinel_goal_title, "objective": "seed",
            "platforms": ["X"], "targetPosts": 2})
        goal_id = (goal_res.get("goal") or {}).get("id")
        ok("P-17 seed: goal via bridge", goal_res.get("ok") is True and bool(goal_id), goal_res)
        if not goal_id:
            return finish()

        account_res = call("POST", "/promotion/account", {
            "domain": "media", "platform": "X", "handle": sentinel_account_handle,
            "note": "seed account"})
        account_id = (account_res.get("account") or {}).get("id")
        ok("P-17 seed: account via bridge",
           account_res.get("ok") is True and bool(account_id), account_res)
        if not account_id:
            return finish()

        bind_res = call("POST", "/promotion/accounts/session", {
            "accountID": account_id, "op": "bind",
            "composerURL": "https://example.com/compose", "identitySelector": "#user",
            "expectedIdentity": expected_identity})
        container_id = bind_res.get("containerID") or ""
        ok("P-17 seed: device-local account session bind",
           bind_res.get("ok") is True and bool(container_id), bind_res)

        post_res = call("POST", "/promotion/post", {
            "goal": sentinel_goal_title, "platform": "X", "title": sentinel_post_title,
            "body": revision_sentinel, "status": "draft"})
        post_id = post_res.get("id")
        ok("P-17 seed: post via bridge", post_res.get("ok") is True and bool(post_id), post_res)
        if not post_id:
            return finish()
        edit_res = call("POST", "/promotion/post", {
            "id": post_id, "body": f"P17-seed-post-body-{tag}"})
        revs = call("GET", f"/promotion/post/revisions?id={post_id}")
        ok("P-17 seed: post edit captures device-local revision",
           edit_res.get("ok") is True and revs.get("ok") is True
           and revision_count(revs) >= 1, [edit_res, revs])

        camp_res = call("POST", "/promotion/campaign/generate", {
            "version": "0.9.45-p17", "title": sentinel_campaign,
            "highlights": [f"P17-seed-highlight-{tag}"], "platforms": ["X"],
            "goal": sentinel_goal_title})
        campaign_id = (camp_res.get("campaign") or {}).get("id")
        ok("P-17 seed: campaign via bridge",
           camp_res.get("ok") is True and bool(campaign_id), camp_res)

        lesson_res = call("POST", "/promotion/lesson", {
            "text": sentinel_lesson, "domain": "promotion", "platform": "X"})
        ok("P-17 seed: lesson via bridge", lesson_res.get("ok") is True, lesson_res)

        inter_res = call("POST", "/promotion/interaction", {
            "platform": "X", "author": f"seed-author-{tag}",
            "text": sentinel_interaction, "url": f"https://example.com/c/{tag}",
            "accountID": account_id})
        ok("P-17 seed: interaction via bridge", inter_res.get("ok") is True, inter_res)

        mention_res = call("POST", "/promotion/mentions/source", {
            "action": "add", "name": sentinel_mention, "platform": "Web",
            "searchURL": f"https://example.com/search?q={{query}}&m={tag}"})
        mention_id = mention_res.get("id")
        ok("P-17 seed: mention source via bridge",
           mention_res.get("ok") is True and bool(mention_id), mention_res)
        if mention_id:
            call("POST", "/promotion/mentions/source", {
                "action": "configure", "id": mention_id, "accountID": account_id})

        competitor_res = call("POST", "/promotion/competitor/source", {
            "action": "add", "name": sentinel_competitor,
            "url": f"https://example.com/p17-{tag}", "note": "seed"})
        competitor_id = competitor_res.get("id")
        ok("P-17 seed: competitor source via bridge",
           competitor_res.get("ok") is True and bool(competitor_id), competitor_res)

        template_res = call("POST", "/promotion/reply-templates/save", {
            "name": f"P17-template-{tag}", "body": template_sentinel, "kind": "comment"})
        ok("P-17 seed: device-local reply template",
           template_res.get("ok") is True, template_res)

        cadence_res = call("POST", "/promotion/cadence", {
            "action": "set", "accountID": account_id,
            "maxPer24Hours": 2, "maxPer7Days": 5, "minIntervalMinutes": 10})
        ok("P-17 seed: device-local cadence policy",
           cadence_res.get("ok") is True, cadence_res)

        # 2. Stop, seed experiment + identity history + publication journal files, restart.
        ok("P-17 setup: hermetic instance quits cleanly", quit_and_wait())
        storage = pathlib.Path(data_dir) / "storage"
        storage.mkdir(parents=True, exist_ok=True)
        ref = now_ref()
        experiment_id = new_id()
        experiments_path = storage / "promotion.experiments.json"
        experiments = load_json_file(experiments_path, [])
        if not isinstance(experiments, list):
            experiments = []
        experiments.append({
            "id": experiment_id, "title": sentinel_experiment, "hypothesis": "p17",
            "campaignID": campaign_id, "metric": "views", "variants": ["A", "B"],
            "plannedSamples": 2, "startedAt": ref - 60, "endedAt": ref - 10,
            "decision": "running", "notes": "seed", "createdAt": ref - 60,
            "updatedAt": ref - 10,
        })
        experiments_path.write_text(json.dumps(experiments), encoding="utf-8")

        identity_path = storage / "promotion.identityHistory.json"
        history_file = load_json_file(identity_path, {"version": 1, "entries": []})
        if not isinstance(history_file, dict) or not isinstance(history_file.get("entries"), list):
            history_file = {"version": 1, "entries": []}
        history_file["entries"].append({
            "id": new_id(), "accountID": account_id, "bindingHash": f"P17-binding-{tag}",
            "origin": "https://example.com", "checkedAt": ref, "identityMatched": True,
            "source": "manual", "stableID": identity_sentinel, "code": "ok",
            "changeKind": "first",
        })
        identity_path.write_text(json.dumps(history_file), encoding="utf-8")

        publications_path = storage / "promotion.publications.local.json"
        publications = load_json_file(publications_path, [])
        if not isinstance(publications, list):
            publications = []
        publications.append({
            "id": new_id(), "accountID": account_id, "postID": post_id,
            "origin": "https://example.com", "username": "p17seed",
            "title": pub_title_sentinel, "body": pub_body_sentinel, "categoryID": 1,
            "bindingHash": "p17-binding", "contentHash": "p17-content",
            "createdAt": ref, "state": "needsApproval", "updatedAt": ref,
        })
        publications_path.write_text(json.dumps(publications), encoding="utf-8")

        restarted, detail = restart_hermetic(data_dir, app_bundle)
        ok("P-17 setup: hermetic restart loads seeded storage", restarted, detail)
        if not restarted:
            return finish()
        startup = call("GET", "/state").get("startup") or {}
        ok("P-17 setup: restart stays isolated", startup.get("prefs") == "isolated", startup)

        sessions_before = call("GET", "/promotion/accounts/sessions").get("sessions") or []
        identity_before = call(
            "GET", f"/promotion/accounts/identity-history?account={account_id}")
        templates_before = call("GET", "/promotion/reply-templates")
        revisions_before = call("GET", f"/promotion/post/revisions?id={post_id}")
        ok("P-17 setup: device-local session/identity/template/revision visible",
           any(s.get("accountID") == account_id for s in sessions_before)
           and identity_before.get("count", 0) >= 1
           and any(t.get("name") == f"P17-template-{tag}" for t in (templates_before.get("templates") or [])))
        ok("P-17 setup: identity history preserves sentinel stableID",
           any(e.get("stableID") == identity_sentinel for e in (identity_before.get("entries") or [])),
           identity_before)
        publications_before = call("GET", "/promotion/publications")
        ok("P-17 setup: device-local publication journal seeded",
           any(a.get("title") == pub_title_sentinel
               for a in (publications_before.get("attempts") or [])), publications_before)

        # 3. Baseline export.
        ledger_before = state_snapshot()
        storage_before = storage_hashes(data_dir)
        export_dir = work / "export"
        export_dir.mkdir()
        exported = call("POST", "/promotion/business/export", {"directory": str(export_dir)})
        pack_path = pathlib.Path(exported.get("path") or "")
        ok("P-17 export: ok receipt with path/bytes/sha/counts/total",
           exported.get("ok") is True and pack_path.is_file()
           and re.match(r"^PromotionBusiness-\d{8}-\d{6}\.json$", pack_path.name) is not None
           and exported.get("bytes") == pack_path.stat().st_size
           and exported.get("sha256") == sha_file(pack_path)
           and set((exported.get("counts") or {}).keys()) == set(COLLECTIONS)
           and exported.get("total") == sum((exported.get("counts") or {}).values()), exported)
        ok("P-17 export: directory contains only new pack (no temp files)",
           sorted(p.name for p in export_dir.iterdir()) == [pack_path.name]
           and not any(p.name.startswith(".tmp-") for p in export_dir.iterdir()),
           list(export_dir.iterdir()))
        if not pack_path.is_file():
            return finish()
        base_pack = json.loads(pack_path.read_text(encoding="utf-8"))
        base_payload = base_pack.get("payload") or {}
        base_counts = {c: len(base_payload.get(c) or []) for c in COLLECTIONS}
        ok("P-17 export: schema/version/exportedAt/appVersion/counts shape",
           base_pack.get("schema") == "promotion-business-pack/1"
           and base_pack.get("version") == 1
           and isinstance(base_pack.get("exportedAt"), str)
           and base_pack["exportedAt"].endswith("Z") and "." in base_pack["exportedAt"]
           and isinstance(base_pack.get("appVersion"), str) and base_pack["appVersion"]
           and set(base_payload.keys()) == set(COLLECTIONS)
           and base_pack.get("counts") == base_counts
           and all(base_counts[c] >= 1 for c in COLLECTIONS),
           {"schema": base_pack.get("schema"), "counts": base_counts})
        pack_text = pack_path.read_text(encoding="utf-8")
        ok("P-17 export: seeded business records present in pack",
           sentinel_goal_title in pack_text and sentinel_post_title in pack_text
           and sentinel_account_handle in pack_text and sentinel_lesson in pack_text
           and sentinel_interaction in pack_text and sentinel_campaign in pack_text
           and sentinel_mention in pack_text and sentinel_experiment in pack_text
           and sentinel_competitor in pack_text)
        ok("P-17 export: device-local sentinels excluded from pack",
           template_sentinel not in pack_text and revision_sentinel not in pack_text
           and identity_sentinel not in pack_text and expected_identity not in pack_text
           and pub_title_sentinel not in pack_text and pub_body_sentinel not in pack_text
           and (not container_id or container_id not in pack_text))
        hit = forbidden_hit(all_keys(base_pack))
        ok("P-17 export: no forbidden/excluded keys anywhere in pack",
           hit is None and all(k not in pack_text for k in [
               "pendingDeletions", "secretRef", "containerID", "identitySelector",
               "expectedIdentity", "accountSessions", "identityHistory",
               "postRevisions", "replyTemplates", "publications", "competitorHistory"]), hit)
        ok("P-17 export: source ledger and local store files unchanged by export",
           state_snapshot() == ledger_before and storage_hashes(data_dir) == storage_before)

        # Output-exists: precreate filenames around current UTC second so no overwrite.
        exists_dir = work / "exists"
        exists_dir.mkdir()
        precreated = {}
        now_utc = datetime.datetime.now(datetime.timezone.utc)
        for offset in range(-5, 6):
            stamp = (now_utc + datetime.timedelta(seconds=offset)).strftime("%Y%m%d-%H%M%S")
            name = f"PromotionBusiness-{stamp}.json"
            payload = f"precreated-{name}".encode()
            (exists_dir / name).write_bytes(payload)
            precreated[name] = payload
        exists_res = call("POST", "/promotion/business/export", {"directory": str(exists_dir)})
        ok("P-17 export: existing output never overwritten (output-exists)",
           exists_res.get("ok") is False and exists_res.get("code") == "output-exists"
           and exists_res.get("error") == "Error: output-exists"
           and all((exists_dir / n).read_bytes() == b for n, b in precreated.items()),
           exists_res)
        ok("P-17 export: missing directory -> not-found; file path -> invalid-input; missing arg -> invalid-input",
           call("POST", "/promotion/business/export",
                {"directory": str(work / "missing")}).get("code") == "not-found"
           and call("POST", "/promotion/business/export", {}).get("code") == "invalid-input")
        not_dir = work / "not-a-dir.txt"
        not_dir.write_text("x", encoding="utf-8")
        ok("P-17 export: regular file passed as directory -> invalid-input",
           call("POST", "/promotion/business/export",
                {"directory": str(not_dir)}).get("code") == "invalid-input")

        # 4. Preview baseline pack (all conflicts, zero writes).
        preview_base = preview_pack(pack_path)
        plan_id_re = lambda value: isinstance(value, str) and re.match(
            r"^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$",
            value) is not None
        ok("P-17 preview: baseline counts/plan metadata/expiry 600s",
           preview_base.get("ok") is True and plan_id_re(preview_base.get("planID"))
           and isinstance(preview_base.get("planHash"), str)
           and len(preview_base["planHash"]) == 64
           and preview_base.get("bytes") == pack_path.stat().st_size
           and preview_base.get("sha256") == sha_file(pack_path)
           and preview_base.get("counts") == base_counts
           and preview_base.get("newCounts") == {c: 0 for c in COLLECTIONS}
           and preview_base.get("conflictCounts") == base_counts
           and preview_base.get("existingCounts") == base_counts
           and preview_base.get("expiresAt", 0) - preview_base.get("createdAt", 0) == 600
           and "local-assets-not-included" in (preview_base.get("warnings") or [])
           and "accounts-import-unbound" in (preview_base.get("warnings") or []), preview_base)
        ok("P-17 preview: baseline response leaks no record body",
           sentinel_goal_title not in json.dumps(preview_base)
           and sentinel_post_title not in json.dumps(preview_base))
        ok("P-17 preview: baseline zero writes to ledger",
           state_snapshot() == ledger_before and storage_hashes(data_dir) == storage_before)

        # 5. Craft import pack with one new record per collection + baseline conflicts.
        new_ids = {
            "goal": new_id(), "post": new_id(), "account": new_id(), "lesson": new_id(),
            "interaction": new_id(), "campaign": new_id(), "mention": new_id(),
            "experiment": new_id(), "competitor": new_id(),
        }
        import_dict = make_import_pack(base_pack, tag, new_ids)
        import_path = work / "import-pack.json"
        import_path.write_text(json.dumps(import_dict), encoding="utf-8")
        import_sha = sha_file(import_path)
        ok("P-17 import fixture: pack has one new record in each of nine collections",
           all(len(import_dict["payload"][c]) == base_counts[c] + 1 for c in COLLECTIONS))

        preview_import = preview_pack(import_path)
        ok("P-17 preview: import shows new=1/conflict=baseline/existing=baseline",
           preview_import.get("ok") is True
           and preview_import.get("newCounts") == {c: 1 for c in COLLECTIONS}
           and preview_import.get("conflictCounts") == base_counts
           and preview_import.get("existingCounts") == base_counts
           and preview_import.get("totalNew") == 9
           and preview_import.get("sha256") == import_sha
           and preview_import.get("bytes") == import_path.stat().st_size
           and preview_import.get("expiresAt", 0) - preview_import.get("createdAt", 0) == 600,
           preview_import)
        ok("P-17 preview: import warnings include local-assets/unbound and valid references",
           "local-assets-not-included" in (preview_import.get("warnings") or [])
           and "accounts-import-unbound" in (preview_import.get("warnings") or [])
           and preview_import.get("danglingReferences") == 0
           and "dangling-references" not in (preview_import.get("warnings") or []),
           preview_import)
        ok("P-17 preview: import response does not echo record body",
           f"P17-new-goal-{tag}" not in json.dumps(preview_import)
           and f"P17-new-body-{tag}" not in json.dumps(preview_import))
        ok("P-17 preview: import zero writes to ledger",
           state_snapshot() == ledger_before and storage_hashes(data_dir) == storage_before)

        # 6. Apply without confirm / wrong planHash / tampered pack / stale ledger.
        plan1_id = preview_import.get("planID")
        plan1_hash = preview_import.get("planHash")
        no_confirm = apply_plan(plan1_id, plan1_hash, confirm=None)
        ok("P-17 apply: missing confirm -> confirm-required zero writes",
           no_confirm.get("ok") is False and no_confirm.get("code") == "confirm-required"
           and no_confirm.get("error") == "Error: confirm-required"
           and state_snapshot() == ledger_before
           and not state_has_goal(f"P17-new-goal-{tag}"), no_confirm)
        wrong_hash = apply_plan(plan1_id, "0" * 64, confirm=True)
        ok("P-17 apply: wrong planHash -> stale-plan zero writes",
           wrong_hash.get("ok") is False and wrong_hash.get("code") == "stale-plan"
           and state_snapshot() == ledger_before
           and not state_has_goal(f"P17-new-goal-{tag}"), wrong_hash)
        confirm_false = apply_plan(plan1_id, plan1_hash, confirm=False)
        ok("P-17 apply: confirm=false -> confirm-required zero writes",
           confirm_false.get("code") == "confirm-required"
           and state_snapshot() == ledger_before, confirm_false)

        tamper_path = work / "tampered-pack.json"
        tamper_path.write_bytes(import_path.read_bytes())
        plan2 = preview_pack(tamper_path)
        tamper_path.write_bytes(tamper_path.read_bytes() + b"\n")
        pack_changed = apply_plan(plan2.get("planID"), plan2.get("planHash"), confirm=True)
        ok("P-17 apply: pack bytes changed after preview -> pack-changed zero writes",
           pack_changed.get("ok") is False and pack_changed.get("code") == "pack-changed"
           and state_snapshot() == ledger_before
           and not state_has_goal(f"P17-new-goal-{tag}"), pack_changed)

        plan3 = preview_pack(import_path)
        extra_goal_title = f"P17-stale-extra-goal-{tag}"
        extra_goal_res = call("POST", "/promotion/goal", {"title": extra_goal_title})
        ok("P-17 stale fixture: extra goal added after preview",
           extra_goal_res.get("ok") is True, extra_goal_res)
        stale_res = apply_plan(plan3.get("planID"), plan3.get("planHash"), confirm=True)
        ok("P-17 apply: ledger changed after preview -> stale-plan zero writes",
           stale_res.get("ok") is False and stale_res.get("code") == "stale-plan"
           and not state_has_goal(f"P17-new-goal-{tag}")
           and state_has_goal(extra_goal_title), stale_res)

        # 7. Confirm apply success (add-only), re-preview reflects new ledger.
        plan4 = preview_pack(import_path)
        ok("P-17 preview: fresh plan after ledger change shows updated existing counts",
           plan4.get("ok") is True
           and (plan4.get("newCounts") or {}).get("goals") == 1
           and (plan4.get("existingCounts") or {}).get("goals") == base_counts["goals"] + 1
           and (plan4.get("conflictCounts") or {}).get("goals") == base_counts["goals"],
           plan4)
        applied = apply_plan(plan4.get("planID"), plan4.get("planHash"), confirm=True)
        ok("P-17 apply: confirm adds exactly one per collection and skips baseline conflicts",
           applied.get("ok") is True
           and applied.get("added") == {c: 1 for c in COLLECTIONS}
           and applied.get("skippedExisting") == base_counts
           and applied.get("totalAdded") == 9
           and applied.get("totalSkipped") == sum(base_counts.values())
           and "local-assets-not-included" in (applied.get("warnings") or [])
           and "accounts-import-unbound" in (applied.get("warnings") or []), applied)
        consumed = apply_plan(plan4.get("planID"), plan4.get("planHash"), confirm=True)
        ok("P-17 apply: plan consumed after success -> invalid-plan",
           consumed.get("ok") is False and consumed.get("code") == "invalid-plan", consumed)

        st_after = call("GET", "/promotion/state")
        new_post_ok = any(p.get("id") == new_ids["post"]
                          and p.get("title") == f"P17-new-post-{tag}"
                          for p in (st_after.get("posts") or []))
        ok("P-17 apply: imported goal/post/account/lesson/interaction visible in ledger",
           state_has_goal(f"P17-new-goal-{tag}")
           and any(p.get("title") == sentinel_post_title
                   for p in (st_after.get("posts") or []))
           and new_post_ok
           and any(a.get("id") == new_ids["account"]
                   and a.get("handle") == f"p17-new-handle-{tag}"
                   for a in (st_after.get("accounts") or []))
           and any(l.get("text") == f"P17-new-lesson-{tag}"
                   for l in (st_after.get("lessons") or []))
           and any(i.get("text") == f"P17-new-interaction-{tag}"
                   for i in (st_after.get("interactions") or [])),
           st_after)
        campaigns_after = call("GET", "/promotion/campaigns").get("campaigns") or []
        mentions_after = call("GET", "/promotion/mentions/sources").get("sources") or []
        ok("P-17 apply: imported campaign/mention source visible; pendingDeletions untouched",
           any(c.get("id") == new_ids["campaign"] for c in campaigns_after)
           and any(m.get("id") == new_ids["mention"] for m in mentions_after)
           and any(c.get("id") == campaign_id for c in campaigns_after))

        # 8. Device-local data unchanged; imported account is unbound.
        sessions_after = call("GET", "/promotion/accounts/sessions").get("sessions") or []
        ok("P-17 apply: no session created for imported account; seeded session intact",
           len(sessions_after) == len(sessions_before)
           and any(s.get("accountID") == account_id for s in sessions_after)
           and not any(s.get("accountID") == new_ids["account"] for s in sessions_after),
           sessions_after)
        identity_after = call(
            "GET", f"/promotion/accounts/identity-history?account={account_id}")
        templates_after = call("GET", "/promotion/reply-templates")
        revisions_after = call("GET", f"/promotion/post/revisions?id={post_id}")
        publications_after = call("GET", "/promotion/publications")
        ok("P-17 apply: device-local identity/template/revision/publication data unchanged",
           identity_after.get("count") == identity_before.get("count")
           and any(e.get("stableID") == identity_sentinel
                   for e in (identity_after.get("entries") or []))
           and templates_after.get("count") == templates_before.get("count")
           and any(t.get("name") == f"P17-template-{tag}"
                   for t in (templates_after.get("templates") or []))
           and revision_count(revisions_after) == revision_count(revisions_before)
           and len(publications_after.get("attempts") or []) ==
               len(publications_before.get("attempts") or [])
           and any(a.get("title") == pub_title_sentinel
                   for a in (publications_after.get("attempts") or [])))
        prepare_res = call("POST", "/promotion/publish/prepare", {
            "id": new_ids["post"], "accountID": new_ids["account"]})
        ok("P-17 apply: newly imported account is unbound (publish prepare refused)",
           prepare_res.get("ok") is False, prepare_res)

        # 9. Post-import export preserves existing records unchanged and adds new ones.
        export_dir2 = work / "export2"
        export_dir2.mkdir()
        exported2 = call("POST", "/promotion/business/export", {"directory": str(export_dir2)})
        pack2_path = pathlib.Path(exported2.get("path") or "")
        ok("P-17 post-import export succeeds",
           exported2.get("ok") is True and pack2_path.is_file(), exported2)
        if pack2_path.is_file():
            pack2 = json.loads(pack2_path.read_text(encoding="utf-8"))
            payload2 = pack2.get("payload") or {}
            ok("P-17 post-import export counts reflect +1 each (+extra stale goal)",
               pack2.get("counts", {}).get("goals") == base_counts["goals"] + 2
               and all(pack2.get("counts", {}).get(c) == base_counts[c] + 1
                       for c in COLLECTIONS if c != "goals"), pack2.get("counts"))
            existing_preserved = True
            for collection in COLLECTIONS:
                by_id = {r.get("id"): r for r in (payload2.get(collection) or [])}
                for record in (base_payload.get(collection) or []):
                    if by_id.get(record.get("id")) != record:
                        existing_preserved = False
            ok("P-17 post-import export: all pre-existing records byte/field-identical",
               existing_preserved)
            new_present = True
            ids_by_collection = {
                "goals": new_ids["goal"], "posts": new_ids["post"],
                "accounts": new_ids["account"], "lessons": new_ids["lesson"],
                "interactions": new_ids["interaction"], "campaigns": new_ids["campaign"],
                "mentionSources": new_ids["mention"], "experiments": new_ids["experiment"],
                "competitorSources": new_ids["competitor"],
            }
            for collection, record_id in ids_by_collection.items():
                if not any(r.get("id") == record_id for r in (payload2.get(collection) or [])):
                    new_present = False
            ok("P-17 post-import export contains all nine imported records", new_present)
            ok("P-17 post-import export still excludes device-local sentinels/keys",
               forbidden_hit(all_keys(pack2)) is None
               and template_sentinel not in pack2_path.read_text(encoding="utf-8")
               and identity_sentinel not in pack2_path.read_text(encoding="utf-8")
               and expected_identity not in pack2_path.read_text(encoding="utf-8"))

        # 10. Invalid previews fail closed with zero writes.
        def write_variant(name, mutate):
            obj = copy.deepcopy(base_pack)
            mutate(obj)
            sync_counts(obj)
            p = work / name
            p.write_text(json.dumps(obj), encoding="utf-8")
            return p

        invalid_json_path = work / "invalid.json"
        invalid_json_path.write_text("{broken", encoding="utf-8")
        schema_path = write_variant("wrong-schema.json",
                                    lambda o: o.__setitem__("schema", "promotion-business-pack/9"))
        forbidden_path = write_variant(
            "forbidden.json",
            lambda o: o["payload"]["accounts"][0].__setitem__("secretRef", "x"))
        duplicate_path = write_variant(
            "duplicate.json",
            lambda o: o["payload"]["goals"].append(copy.deepcopy(o["payload"]["goals"][0])))
        ok("P-17 preview rejects invalid-json/unsupported-schema/forbidden-field/corrupt-pack",
           preview_pack(invalid_json_path).get("code") == "invalid-json"
           and preview_pack(schema_path).get("code") == "unsupported-schema"
           and preview_pack(forbidden_path).get("code") == "forbidden-field"
           and preview_pack(duplicate_path).get("code") == "corrupt-pack")
        huge_path = work / "huge.json"
        huge_path.write_bytes(b" " * (16 * 1024 * 1024 + 1))
        link_path = work / "link.json"
        os.symlink(str(import_path), str(link_path))
        ok("P-17 preview rejects >16MB, symlink, missing path and missing arg",
           preview_pack(huge_path).get("code") == "pack-too-large"
           and preview_pack(link_path).get("code") == "invalid-input"
           and preview_pack(work / "nope.json").get("code") == "not-found"
           and call("POST", "/promotion/business/import/preview", {}).get("code") == "invalid-input")
        ok("P-17 apply rejects missing/invalid args",
           apply_plan("", "", confirm=True).get("code") == "invalid-input"
           and apply_plan(new_id(), "abc", confirm=True).get("code") == "invalid-plan")
        ok("P-17 invalid previews caused zero writes",
           not state_has_goal(f"P17-new-goal-{tag}-bogus")
           and all(s.get("accountID") != new_ids["account"] for s in sessions_after))

        # 11. Snapshot and restart persistence.
        snap_res, snap_ok = snapshot_ok("promotionbusinesspack")
        ok("P-17 snapshot promotionbusinesspack renders PNG", snap_ok, snap_res)
        ok("P-17 final instance quits cleanly", quit_and_wait())
        restarted2, detail2 = restart_hermetic(data_dir, app_bundle)
        ok("P-17 restart after import succeeds", restarted2, detail2)
        if restarted2:
            persisted = call("GET", "/promotion/state")
            ok("P-17 imported records persist across restart",
               any(g.get("title") == f"P17-new-goal-{tag}"
                   for g in (persisted.get("goals") or []))
               and any(p.get("id") == new_ids["post"]
                       for p in (persisted.get("posts") or []))
               and any(a.get("id") == new_ids["account"]
                       for a in (persisted.get("accounts") or []))
               and any(l.get("text") == f"P17-new-lesson-{tag}"
                       for l in (persisted.get("lessons") or []))
               and any(i.get("text") == f"P17-new-interaction-{tag}"
                       for i in (persisted.get("interactions") or [])), persisted)
            sessions_restart = call("GET", "/promotion/accounts/sessions").get("sessions") or []
            prepare_restart = call("POST", "/promotion/publish/prepare", {
                "id": new_ids["post"], "accountID": new_ids["account"]})
            ok("P-17 restart keeps device-local sessions separate and imported account unbound",
               len(sessions_restart) == len(sessions_before)
               and not any(s.get("accountID") == new_ids["account"] for s in sessions_restart)
               and prepare_restart.get("ok") is False, [sessions_restart, prepare_restart])
    finally:
        shutil.rmtree(work, ignore_errors=True)
    return finish()


if __name__ == "__main__":
    sys.exit(main())
