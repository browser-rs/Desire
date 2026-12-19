#!/usr/bin/env python3
"""运营发布审计包导出与独立核验 E2E（v0.9.42 P-14）。

封闭实例写入 before-launch publication journal（含 title/body/query/凭据哨兵）后
重启 → preview 摘要脱敏 → export PublicationAudit-* 三文件包 → 独立 verify 通过/
篡改/缺文件/extra/forbidden → 输出冲突/非法周期/零尝试 → 快照
promotionpublicationaudit。不联网、不占前台。
"""
import hashlib
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import dev_bundle, wait_bridge
from v0942_e2e_helpers import call, ok, require_hermetic, finish, snapshot_ok

ROOT = pathlib.Path(__file__).resolve().parent.parent
REF_EPOCH = 978307200.0


def make_attempt(attempt_id, account_id, post_id, created_unix, state, code=None,
                 verified_url=None, remote_post=None, username="ops|lead"):
    return {
        "id": attempt_id, "accountID": account_id, "postID": post_id,
        "origin": "https://user:pw@example.com:8443/review?token=ORIGIN-QUERY-SECRET#frag",
        "username": username,
        "title": "PUBLICATION-TITLE-SENTINEL-P14",
        "body": "PUBLICATION-BODY-SENTINEL-P14",
        "categoryID": 1, "bindingHash": "bind-hash-p14", "contentHash": "content-hash-p14",
        "createdAt": created_unix - REF_EPOCH, "state": state,
        "updatedAt": created_unix - REF_EPOCH,
        **({"code": code} if code else {}),
        **({"verifiedURL": verified_url} if verified_url else {}),
        **({"remotePostID": remote_post} if remote_post else {}),
    }


def main():
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-p14-"))
    try:
        now = time.time()
        account = str(uuid.uuid4()).upper()
        other_account = str(uuid.uuid4()).upper()
        aid1 = str(uuid.uuid4()).upper()
        aid2 = str(uuid.uuid4()).upper()
        aid3 = str(uuid.uuid4()).upper()
        attempts = [
            make_attempt(aid1, account, str(uuid.uuid4()).upper(), now - 7200,
                         "verified", "ok",
                         "https://example.com/post/123?token=VERIFY-QUERY-SECRET#frag",
                         123),
            make_attempt(aid2, account, str(uuid.uuid4()).upper(), now - 3600,
                         "outcomeUnknown", "timeout"),
            make_attempt(aid3, other_account, str(uuid.uuid4()).upper(), now - 1800,
                         "rejected", "rejected"),
        ]
        storage = pathlib.Path(data_dir) / "storage"
        storage.mkdir(parents=True, exist_ok=True)
        journal = storage / "promotion.publications.local.json"
        # Restart hermetic instance so PromotionPublicationStore loads the seeded journal.
        call("GET", "/state")
        journal.write_text(json.dumps(attempts), encoding="utf-8")
        restart = subprocess.run(
            ["bash", str(ROOT / "tools/launch-hermetic.sh"), data_dir,
             "--app", dev_bundle()], cwd=ROOT, capture_output=True, text=True, timeout=60)
        ok("P-14 setup: hermetic restart loads seeded journal",
           restart.returncode == 0 and wait_bridge(15) is not None, restart.stderr[-300:])
        pub = call("GET", "/promotion/publications")
        ok("P-14 setup: publication attempts visible",
           len(pub.get("attempts") or []) == 3, pub)

        start = now - 10800
        end = now + 60
        preview = call("GET", f"/promotion/publications/audit/preview?from={start}&to={end}")
        ok("P-14 preview: filtered counts/summary/redaction",
           preview.get("ok") is True and preview.get("entryCount") == 3
           and preview.get("redaction") == "no-body-no-title-no-secrets"
           and (preview.get("summary") or {}).get("verified") == 1
           and (preview.get("summary") or {}).get("outcomeUnknown") == 1
           and (preview.get("summary") or {}).get("rejected") == 1, preview)
        account_preview = call(
            "GET", f"/promotion/publications/audit/preview?from={start}&to={end}&accountID={account}")
        ok("P-14 preview: account filter narrows entries",
           account_preview.get("ok") is True and account_preview.get("entryCount") == 2
           and (account_preview.get("summary") or {}).get("rejected", 0) == 0,
           account_preview)
        bad_range = call("GET", f"/promotion/publications/audit/preview?from={end}&to={start}")
        ok("P-14 preview: reversed period invalid-period",
           bad_range.get("ok") is False and bad_range.get("code") == "invalid-period", bad_range)
        empty_preview = call(
            "GET", f"/promotion/publications/audit/preview?from={now - 30000}&to={now - 20000}")
        ok("P-14 preview: no attempts no-attempts",
           empty_preview.get("ok") is False and empty_preview.get("code") == "no-attempts",
           empty_preview)
        bad_account = call(
            "GET", f"/promotion/publications/audit/preview?accountID=not-a-uuid")
        ok("P-14 preview: bad accountID invalid-input",
           bad_account.get("ok") is False and bad_account.get("code") == "invalid-input",
           bad_account)

        export_dir = work / "audit"
        export_dir.mkdir()
        exported = call("POST", "/promotion/publications/audit/export", {
            "directory": str(export_dir), "from": start, "to": end})
        ok("P-14 export: receipt and files metadata",
           exported.get("ok") is True and exported.get("entryCount") == 3
           and len(exported.get("files") or []) == 3
           and (exported.get("summary") or {}).get("total") == 3, exported)
        folder = pathlib.Path(exported.get("folderPath") or "")
        ok("P-14 export: PublicationAudit folder with three files",
           folder.is_dir() and folder.name.startswith("PublicationAudit-")
           and sorted(p.name for p in folder.iterdir()) ==
               ["audit.json", "audit.md", "manifest.json"], exported)
        audit_obj = json.loads((folder / "audit.json").read_text())
        audit_text = (folder / "audit.json").read_text() + (folder / "audit.md").read_text()
        origins = {e.get("origin") for e in audit_obj.get("entries", [])}
        verified_urls = {e.get("verifiedURL") for e in audit_obj.get("entries", [])
                         if e.get("verifiedURL")}
        ok("P-14 export: manifest schema/digest and relative files",
           json.loads((folder / "manifest.json").read_text()).get("schema")
               == "promotion-publication-audit-pack/1"
           and json.loads((folder / "manifest.json").read_text()).get("entryCount") == 3)
        ok("P-14 export: no title/body/cookies/headers/query/credentials",
           "PUBLICATION-TITLE" not in audit_text and "PUBLICATION-BODY" not in audit_text
           and "ORIGIN-QUERY-SECRET" not in audit_text and "VERIFY-QUERY-SECRET" not in audit_text
           and "user:pw" not in audit_text and '"title"' not in audit_text
           and '"body"' not in audit_text, audit_text[:300])
        ok("P-14 export: origin and verifiedURL sanitized",
           origins == {"https://example.com:8443"}
           and verified_urls == {"https://example.com/post/123"}, (origins, verified_urls))
        ok("P-14 export: entries sorted ascending + markdown table",
           [e.get("attemptID") for e in audit_obj.get("entries", [])] == [aid1, aid2, aid3]
           and "| Attempt | Created | Account | Origin | State | Code | Remote | Ledger |"
               in (folder / "audit.md").read_text())
        ok("P-14 export: no temp dirs remain",
           not any(p.name.startswith(".") for p in export_dir.iterdir()), list(export_dir.iterdir()))

        verified = call("POST", "/promotion/publications/audit/verify", {"path": str(folder)})
        ok("P-14 verify: valid export pack ok",
           verified.get("ok") is True and verified.get("entryCount") == 3
           and (verified.get("issues") or []) == []
           and verified.get("entriesSHA256"), verified)
        missing = call("POST", "/promotion/publications/audit/verify",
                       {"path": str(work / "does-not-exist")})
        ok("P-14 verify: missing directory missing-file issue",
           missing.get("ok") is False
           and any(i.get("code") == "missing-file" for i in (missing.get("issues") or [])),
           missing)
        extra_dir = work / "audit-extra"
        shutil.copytree(folder, extra_dir)
        (extra_dir / "note.txt").write_text("extra")
        extra = call("POST", "/promotion/publications/audit/verify", {"path": str(extra_dir)})
        ok("P-14 verify: extra file is warning only",
           extra.get("ok") is True
           and any(i.get("code") == "extra-files" and i.get("severity") == "warning"
                   for i in (extra.get("issues") or [])), extra)
        tamper_dir = work / "audit-tamper"
        shutil.copytree(folder, tamper_dir)
        with open(tamper_dir / "audit.md", "ab") as f:
            f.write(b"x")
        tampered = call("POST", "/promotion/publications/audit/verify",
                        {"path": str(tamper_dir)})
        ok("P-14 verify: tampered markdown rejected",
           tampered.get("ok") is False
           and any(i.get("code") in ("bytes-mismatch", "sha-mismatch")
                   for i in (tampered.get("issues") or [])), tampered)
        missing_file_dir = work / "audit-missing-file"
        shutil.copytree(folder, missing_file_dir)
        (missing_file_dir / "audit.json").unlink()
        mf = call("POST", "/promotion/publications/audit/verify", {"path": str(missing_file_dir)})
        ok("P-14 verify: missing audit.json rejected",
           mf.get("ok") is False
           and any(i.get("code") == "missing-file" for i in (mf.get("issues") or [])), mf)
        # Inject forbidden title field and update manifest digest so forbidden scan triggers.
        forbid_dir = work / "audit-forbid"
        shutil.copytree(folder, forbid_dir)
        aobj = json.loads((forbid_dir / "audit.json").read_text())
        aobj["entries"][0]["title"] = "INJECTED-TITLE"
        new_audit = json.dumps(aobj, sort_keys=True, separators=(",", ":")).encode()
        (forbid_dir / "audit.json").write_bytes(new_audit)
        mobj = json.loads((forbid_dir / "manifest.json").read_text())
        for item in mobj.get("files", []):
            if item.get("path") == "audit.json":
                item["bytes"] = len(new_audit)
                item["sha256"] = hashlib.sha256(new_audit).hexdigest()
        (forbid_dir / "manifest.json").write_text(
            json.dumps(mobj, sort_keys=True, separators=(",", ":")))
        forbidden = call("POST", "/promotion/publications/audit/verify", {"path": str(forbid_dir)})
        ok("P-14 verify: forbidden title field rejected",
           forbidden.get("ok") is False
           and any(i.get("code") == "forbidden-field" for i in (forbidden.get("issues") or [])),
           forbidden)

        # Export error paths.
        no_attempts = call("POST", "/promotion/publications/audit/export", {
            "directory": str(export_dir), "from": now - 30000, "to": now - 20000})
        ok("P-14 export error: zero attempts no-attempts without creating output",
           no_attempts.get("ok") is False and no_attempts.get("code") == "no-attempts"
           and sorted(p.name for p in export_dir.iterdir()) == [folder.name], no_attempts)
        bad_out = call("POST", "/promotion/publications/audit/export", {
            "directory": str(work / "missing-dir"), "from": start, "to": end})
        ok("P-14 export error: missing parent directory invalid-input",
           bad_out.get("ok") is False and bad_out.get("code") == "invalid-input", bad_out)
        bad_period = call("POST", "/promotion/publications/audit/export", {
            "directory": str(export_dir), "from": end, "to": start})
        ok("P-14 export error: invalid period invalid-period",
           bad_period.get("ok") is False and bad_period.get("code") == "invalid-period",
           bad_period)
        # Guarantee folder name collision across the next couple of seconds.
        for offset in range(0, 3):
            ts = time.strftime("%Y%m%d-%H%M%S", time.gmtime(time.time() + offset))
            (export_dir / f"PublicationAudit-{ts}").mkdir(exist_ok=True)
        conflict = call("POST", "/promotion/publications/audit/export", {
            "directory": str(export_dir), "from": start, "to": end})
        ok("P-14 export error: existing output folder output-exists",
           conflict.get("ok") is False and conflict.get("code") == "output-exists", conflict)

        snap, png = snapshot_ok("promotionpublicationaudit")
        ok("P-14 snapshot promotionpublicationaudit PNG", png, snap)
        return finish()
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
