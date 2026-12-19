#!/usr/bin/env python3
"""V-16 导出预设包迁移校验与冲突预览 E2E（v0.9.44）。

覆盖：旧 raw JSON 导出/导入兼容；导出 `VideoPresetPack-<UTC>/`（presets.json +
manifest.json，schema/字段白名单/无 id/无路径）；只读 verify（S/字节/count/额外文件
warning/篡改/缺文件/坏包）；预览零写与 rename/skip/replace（内置保护、replace 确认）；
原子应用（保留 existing id、.bak、坏包零改、pack-changed）；快照 videoexportpresetpack。
前置：封闭实例，不占前台；所有目录在 dataDir 临时目录内。
"""
import hashlib
import json
import pathlib
import shutil
import sys
import tempfile
import time
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from v0942_e2e_helpers import call, ok, require_hermetic, finish, snapshot_ok  # noqa: E402


def vedit(body):
    return call("POST", "/video/edit", body, timeout=60)


def preset_list():
    r = vedit({"action": "exportpreset", "op": "list"})
    return r.get("presets") or []


def preset_names():
    return [p.get("name") for p in preset_list()]


def preset_by_name(name):
    return next((p for p in preset_list() if p.get("name") == name), None)


def preset(name, codec="h264", height=1080, frame_rate=0, video=8000, audio=128):
    return {
        "name": name, "codec": codec, "height": height, "frameRate": frame_rate,
        "videoBitrateKbps": video, "audioBitrateKbps": audio,
    }


def sha256_file(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def write_pack(parent, dirname, presets, schema="desire-video-export-presets/1",
               manifest_overrides=None):
    directory = pathlib.Path(parent) / dirname
    directory.mkdir(parents=True, exist_ok=True)
    pack = {"schema": schema, "exportedAt": "2026-12-20T00:00:00Z", "presets": presets}
    pack_bytes = json.dumps(pack, indent=2, sort_keys=True).encode("utf-8")
    presets_path = directory / "presets.json"
    presets_path.write_bytes(pack_bytes)
    manifest = {
        "schema": "desire-video-export-presets-pack/1",
        "createdAt": "2026-12-20T00:00:00Z",
        "presetsFile": "presets.json",
        "bytes": len(pack_bytes),
        "sha256": hashlib.sha256(pack_bytes).hexdigest(),
        "count": len(presets),
    }
    if manifest_overrides:
        manifest.update(manifest_overrides)
    (directory / "manifest.json").write_text(
        json.dumps(manifest, indent=2, sort_keys=True), encoding="utf-8")
    return directory


def main():
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-v16-", dir=data_dir))
    tag = f"V16-{int(time.time())}-{uuid.uuid4().hex[:6]}"
    created_names = []

    def delete_preset(name):
        if name and name not in ("H.264 1080p", "HEVC 1080p", "ProRes 422",
                                 "ProRes 4444 (Alpha)", "Audio Only"):
            vedit({"action": "exportpreset", "op": "delete", "name": name})

    try:
        opened = call("POST", "/new-tab", {"url": "desire://tools/videoEditor"})
        deadline = time.time() + 20
        ready = False
        while time.time() < deadline:
            st = vedit({"action": "state"})
            if isinstance(st, dict) and not st.get("error"):
                ready = True
                break
            time.sleep(0.3)
        ok("V-16 setup: VideoPro editor open", ready, (opened, st if not ready else ""))
        if not ready:
            return finish()

        existing_name = f"{tag} Existing"
        new_one = f"{tag} New"
        new_two = f"{tag} New 2"
        legacy_name = f"{tag} Legacy"
        saved = vedit({"action": "exportpreset", "op": "save", "name": existing_name,
                       "codec": "h264", "height": 1080, "videoBitrateKbps": 8000,
                       "audioBitrateKbps": 128})
        created_names.append(existing_name)
        existing_id = saved.get("id")
        ok("V-16 setup: existing custom preset saved",
           saved.get("ok") is True and bool(existing_id)
           and existing_name in preset_names(), saved)

        # ---------- Legacy raw JSON import/export unchanged ----------
        raw_path = work / "legacy-presets.json"
        legacy_export = vedit({"action": "exportpreset", "op": "export",
                               "path": str(raw_path)})
        raw_list = []
        if raw_path.is_file():
            raw_list = json.loads(raw_path.read_text())
        ok("V-16 legacy raw export: JSON array still written",
           legacy_export.get("ok") is True and raw_path.is_file()
           and isinstance(raw_list, list) and len(raw_list) >= 6
           and any(p.get("name") == existing_name for p in raw_list)
           and all(p.get("id") for p in raw_list), legacy_export)
        legacy_raw = work / "legacy-import.json"
        legacy_raw.write_text(json.dumps([{
            "id": str(uuid.uuid4()), "name": legacy_name, "codec": "hevc",
            "height": 720, "frameRate": 0, "videoBitrateKbps": 6000,
            "audioBitrateKbps": 128,
        }]))
        legacy_import = vedit({"action": "exportpreset", "op": "import",
                               "path": str(legacy_raw)})
        created_names.append(legacy_name)
        ok("V-16 legacy raw import: still accepts legacy JSON and adds preset",
           legacy_import.get("ok") is True and legacy_import.get("added") == 1
           and legacy_name in preset_names(), legacy_import)
        delete_preset(legacy_name)

        # ---------- Export pack ----------
        exported = call("POST", "/video/export-presets/pack/export",
                        {"directory": str(work)})
        pack_path = pathlib.Path(exported.get("path") or "")
        presets_path = pack_path / "presets.json"
        manifest_path = pack_path / "manifest.json"
        manifest = json.loads(manifest_path.read_text()) if manifest_path.is_file() else {}
        pack = json.loads(presets_path.read_text()) if presets_path.is_file() else {}
        pack_bytes = presets_path.read_bytes() if presets_path.is_file() else b""
        pack_text = pack_bytes.decode("utf-8", "replace")
        ok("V-16 export: new VideoPresetPack-<UTC> directory with two files",
           exported.get("ok") is True
           and pack_path.is_dir()
           and pack_path.name.startswith("VideoPresetPack-")
           and pack_path.parent.resolve() == work.resolve()
           and presets_path.is_file() and manifest_path.is_file()
           and exported.get("bytes") == len(pack_bytes)
           and exported.get("count") == len(pack.get("presets") or [])
           and (pack.get("presets") and len(pack["presets"]) >= 6),
           exported)
        ok("V-16 export: presets schema and field whitelist",
           pack.get("schema") == "desire-video-export-presets/1"
           and bool(pack.get("exportedAt"))
           and all(set(p.keys()) == {"name", "codec", "height", "frameRate",
                                     "videoBitrateKbps", "audioBitrateKbps"}
                   for p in pack.get("presets") or [])
           and any(p.get("name") == existing_name for p in pack.get("presets") or [])
           and '"id"' not in pack_text and '"path"' not in pack_text
           and '"UUID"' not in pack_text, pack_text[:400])
        ok("V-16 export: manifest schema, bytes, sha256, count match",
           manifest.get("schema") == "desire-video-export-presets-pack/1"
           and manifest.get("presetsFile") == "presets.json"
           and manifest.get("bytes") == len(pack_bytes)
           and manifest.get("sha256") == hashlib.sha256(pack_bytes).hexdigest()
           and manifest.get("count") == len(pack.get("presets") or [])
           and exported.get("sha256") == manifest.get("sha256")
           and bool(manifest.get("createdAt")), manifest)

        # ---------- Verify exported pack (read-only) ----------
        before_hashes = (sha256_file(presets_path), sha256_file(manifest_path))
        before_mtimes = (presets_path.stat().st_mtime_ns, manifest_path.stat().st_mtime_ns)
        verified = call("POST", "/video/export-presets/pack/verify", {"path": str(pack_path)})
        after_hashes = (sha256_file(presets_path), sha256_file(manifest_path))
        after_mtimes = (presets_path.stat().st_mtime_ns, manifest_path.stat().st_mtime_ns)
        ok("V-16 verify: exported pack ok with zero warnings and matching counts",
           verified.get("ok") is True and verified.get("verified") is True
           and verified.get("warningCount") == 0
           and verified.get("count") == manifest.get("count")
           and verified.get("bytes") == len(pack_bytes)
           and verified.get("sha256") == manifest.get("sha256")
           and verified.get("schema") == "desire-video-export-presets/1"
           and verified.get("manifestSchema") == "desire-video-export-presets-pack/1",
           verified)
        ok("V-16 verify: read-only leaves bytes and mtimes unchanged",
           before_hashes == after_hashes and before_mtimes == after_mtimes,
           (before_hashes, after_hashes))

        # Export never overwrites an existing directory.
        exists_parent = work / "exists-parent"
        exists_parent.mkdir()
        exists_check = None
        for _ in range(4):
            stamp = time.strftime("%Y%m%d-%H%M%SZ", time.gmtime())
            target = exists_parent / f"VideoPresetPack-{stamp}"
            target.mkdir(exist_ok=True)
            result = call("POST", "/video/export-presets/pack/export",
                          {"directory": str(exists_parent)})
            if result.get("code") == "output-exists":
                exists_check = result
                break
            # Second boundary crossed: remove what was created and retry.
            for child in exists_parent.iterdir():
                if child != target:
                    shutil.rmtree(child, ignore_errors=True)
            target.rmdir()
        ok("V-16 export: existing target folder rejected output-exists",
           exists_check is not None and exists_check.get("ok") is False
           and exists_check.get("code") == "output-exists", exists_check or "retry-exhausted")

        # ---------- Crafted pack B for conflict policies ----------
        pack_b_presets = [
            preset("H.264 1080p"),
            preset(new_one, codec="hevc", height=720, video=6000),
            preset(existing_name),
            preset(new_two, codec="h264", height=2160, video=20000, audio=192),
        ]
        pack_b = write_pack(work, "pack-b", pack_b_presets)
        pack_b_hash = sha256_file(pack_b / "presets.json")
        store_before = preset_list()

        rename_preview = call("POST", "/video/export-presets/pack/preview",
                              {"path": str(pack_b), "policy": "rename"})
        conflicts = rename_preview.get("conflicts") or []
        builtin_row = next((c for c in conflicts if c.get("state") == "builtin"), None)
        user_row = next((c for c in conflicts if c.get("existingID") == existing_id), None)
        actions = {a.get("name"): a for a in rename_preview.get("actions") or []}
        ok("V-16 preview rename: built-in is renamed, user conflict renamed, new items add",
           rename_preview.get("ok") is True
           and rename_preview.get("verified") is True
           and rename_preview.get("packHash") == pack_b_hash
           and rename_preview.get("count") == 4
           and builtin_row is not None
           and builtin_row.get("action") == "rename"
           and str(builtin_row.get("finalName", "")).startswith("H.264 1080p ")
           and builtin_row.get("finalName") not in preset_names()
           and len(str(builtin_row.get("finalName"))) <= 60
           and user_row is not None
           and user_row.get("action") == "rename"
           and str(user_row.get("finalName", "")).startswith(existing_name + " ")
           and user_row.get("finalName") != existing_name
           and actions.get(new_one, {}).get("action") == "add"
           and actions.get(new_two, {}).get("action") == "add"
           and rename_preview.get("summary", {}).get("add") == 2
           and rename_preview.get("summary", {}).get("rename") == 2
           and rename_preview.get("summary", {}).get("conflicts") == 2
           and rename_preview.get("canApply") is True
           and rename_preview.get("requiresConfirm") is False,
           rename_preview)
        ok("V-16 preview: read-only leaves Store presets unchanged",
           preset_list() == store_before)
        builtin_final = str((builtin_row or {}).get("finalName"))
        user_final = str((user_row or {}).get("finalName"))

        skip_preview = call("POST", "/video/export-presets/pack/preview",
                            {"path": str(pack_b), "policy": "skip"})
        skip_rows = {a.get("name"): a for a in skip_preview.get("actions") or []}
        ok("V-16 preview skip: conflicts map to skip, new items add",
           skip_preview.get("ok") is True
           and skip_rows.get("H.264 1080p", {}).get("action") == "skip"
           and skip_rows.get(existing_name, {}).get("action") == "skip"
           and skip_rows.get(new_one, {}).get("action") == "add"
           and skip_preview.get("summary", {}).get("skip") == 2
           and skip_preview.get("summary", {}).get("add") == 2,
           skip_preview)

        replace_preview = call("POST", "/video/export-presets/pack/preview",
                               {"path": str(pack_b), "policy": "replace"})
        replace_rows = {a.get("name"): a for a in replace_preview.get("actions") or []}
        replace_user = next((c for c in replace_preview.get("conflicts") or []
                             if c.get("existingID") == existing_id), {})
        ok("V-16 preview replace: built-in blocked, user conflict requires confirm",
           replace_preview.get("ok") is True
           and replace_preview.get("canApply") is False
           and replace_preview.get("requiresConfirm") is True
           and replace_rows.get("H.264 1080p", {}).get("action") == "blocked"
           and replace_rows.get(existing_name, {}).get("action") == "replace"
           and replace_user.get("existingID") == existing_id
           and replace_user.get("finalName") == existing_name
           and replace_preview.get("summary", {}).get("blocked") == 1
           and replace_preview.get("summary", {}).get("replace") == 1,
           replace_preview)

        # ---------- Apply skip ----------
        skipped = call("POST", "/video/export-presets/pack/apply", {
            "path": str(pack_b), "policy": "skip",
            "expectedPackHash": pack_b_hash,
        })
        names_after_skip = preset_names()
        ok("V-16 apply skip: skips conflicts, adds new presets, persists store",
           skipped.get("ok") is True and skipped.get("changed") is True
           and set(skipped.get("addedNames") or []) == {new_one, new_two}
           and set(skipped.get("skippedNames") or []) == {"H.264 1080p", existing_name}
           and new_one in names_after_skip and new_two in names_after_skip
           and "H.264 1080p" in names_after_skip
           and len(names_after_skip) == len(store_before) + 2
           and (pathlib.Path(data_dir) / "VideoExportPresets.json.bak").is_file(),
           skipped)
        created_names.extend([new_one, new_two])
        delete_preset(new_one)
        delete_preset(new_two)

        # ---------- Apply replace requires confirm; builtin name reserved ----------
        before_replace = preset_list()
        unconfirmed = call("POST", "/video/export-presets/pack/apply", {
            "path": str(pack_b), "policy": "replace",
            "expectedPackHash": pack_b_hash,
        })
        ok("V-16 apply replace: missing confirmReplace rejected without changes",
           unconfirmed.get("ok") is False
           and unconfirmed.get("code") == "confirm-required"
           and preset_list() == before_replace, unconfirmed)
        builtin_blocked = call("POST", "/video/export-presets/pack/apply", {
            "path": str(pack_b), "policy": "replace", "confirmReplace": True,
            "expectedPackHash": pack_b_hash,
        })
        ok("V-16 apply replace: built-in name conflict rejected builtin-name-reserved",
           builtin_blocked.get("ok") is False
           and builtin_blocked.get("code") == "builtin-name-reserved"
           and preset_list() == before_replace, builtin_blocked)

        # User-only replace pack.
        replace_pack = write_pack(work, "pack-replace",
                                  [preset(existing_name, height=2160, video=20000)])
        replace_hash = sha256_file(replace_pack / "presets.json")
        user_replace_preview = call("POST", "/video/export-presets/pack/preview", {
            "path": str(replace_pack), "policy": "replace"})
        up_row = next((c for c in user_replace_preview.get("conflicts") or []
                       if c.get("existingID") == existing_id), {})
        ok("V-16 preview user replace: target existing id and requires confirm",
           user_replace_preview.get("ok") is True
           and user_replace_preview.get("canApply") is True
           and user_replace_preview.get("requiresConfirm") is True
           and up_row.get("action") == "replace"
           and up_row.get("finalName") == existing_name, user_replace_preview)
        replace_unconfirmed = call("POST", "/video/export-presets/pack/apply", {
            "path": str(replace_pack), "policy": "replace",
            "expectedPackHash": replace_hash})
        ok("V-16 apply user replace: unconfirmed rejects confirm-required",
           replace_unconfirmed.get("ok") is False
           and replace_unconfirmed.get("code") == "confirm-required"
           and preset_list() == before_replace, replace_unconfirmed)
        replaced = call("POST", "/video/export-presets/pack/apply", {
            "path": str(replace_pack), "policy": "replace", "confirmReplace": True,
            "expectedPackHash": replace_hash})
        replaced_row = preset_by_name(existing_name)
        ok("V-16 apply user replace: keeps existing id, replaces params, count unchanged",
           replaced.get("ok") is True and replaced.get("changed") is True
           and replaced.get("replacedNames") == [existing_name]
           and len(preset_list()) == len(before_replace)
           and replaced_row is not None and replaced_row.get("id") == existing_id
           and replaced_row.get("height") == 2160
           and replaced_row.get("videoBitrateKbps") == 20000,
           (replaced, replaced_row))

        # ---------- Apply rename ----------
        # Delete skipped items first so both new names are add actions again.
        rename_preview2 = call("POST", "/video/export-presets/pack/preview", {
            "path": str(pack_b), "policy": "rename"})
        actions2 = {a.get("name"): a for a in rename_preview2.get("actions") or []}
        rename_hash = sha256_file(pack_b / "presets.json")
        applied_rename = call("POST", "/video/export-presets/pack/apply", {
            "path": str(pack_b), "policy": "rename",
            "expectedPackHash": rename_hash})
        names_after_rename = preset_names()
        renamed_builtin = str((actions2.get("H.264 1080p") or {}).get("finalName"))
        renamed_user = str((actions2.get(existing_name) or {}).get("finalName"))
        ok("V-16 apply rename: adds renamed built-in/user copies and new presets",
           applied_rename.get("ok") is True and applied_rename.get("changed") is True
           and renamed_builtin not in ("", "None")
           and renamed_user not in ("", "None", existing_name)
           and set(applied_rename.get("addedNames") or []) == {new_one, new_two}
           and set(applied_rename.get("renamedNames") or []) == {renamed_builtin,
                                                                 renamed_user}
           and renamed_builtin in names_after_rename
           and renamed_user in names_after_rename
           and new_one in names_after_rename and new_two in names_after_rename
           and len(names_after_rename) == len(store_before) + 4
           and (pathlib.Path(data_dir) / "VideoExportPresets.json.bak").is_file(),
           applied_rename)
        created_names.extend([new_one, new_two, renamed_builtin, renamed_user])

        # ---------- pack-changed ----------
        tampered_dir = work / "pack-tampered"
        shutil.copytree(pack_b, tampered_dir)
        tampered_presets = tampered_dir / "presets.json"
        original_text = tampered_presets.read_text()
        tampered_text = original_text.replace(new_one, new_one[:-1] + ("Z" if not new_one.endswith("Z") else "Y"))
        tampered_presets.write_text(tampered_text)
        changed = call("POST", "/video/export-presets/pack/apply", {
            "path": str(tampered_dir), "policy": "rename",
            "expectedPackHash": rename_hash})
        ok("V-16 apply: pack changed after preview rejected pack-changed",
           changed.get("ok") is False and changed.get("code") == "pack-changed",
           changed)
        tamper_verify = call("POST", "/video/export-presets/pack/verify",
                             {"path": str(tampered_dir)})
        ok("V-16 verify: same-length tamper rejected sha-mismatch",
           tamper_verify.get("ok") is False and tamper_verify.get("code") == "sha-mismatch"
           and tamper_verify.get("bytes") == len(original_text.encode()),
           tamper_verify)

        # ---------- Verify count mismatch / extra file / missing / invalid ----------
        count_dir = work / "pack-count"
        shutil.copytree(pack_b, count_dir)
        count_manifest = json.loads((count_dir / "manifest.json").read_text())
        count_manifest["count"] = 99
        (count_dir / "manifest.json").write_text(json.dumps(count_manifest))
        count_verify = call("POST", "/video/export-presets/pack/verify",
                            {"path": str(count_dir)})
        ok("V-16 verify: manifest count mismatch rejected count-mismatch",
           count_verify.get("ok") is False
           and count_verify.get("code") == "count-mismatch", count_verify)

        extra_dir = work / "pack-extra"
        shutil.copytree(pack_b, extra_dir)
        (extra_dir / "notes.txt").write_text("extra")
        extra_verify = call("POST", "/video/export-presets/pack/verify",
                            {"path": str(extra_dir)})
        ok("V-16 verify: extra file is only a warning",
           extra_verify.get("ok") is True
           and extra_verify.get("warningCount") == 1
           and "extra-file: notes.txt" in (extra_verify.get("warnings") or [])
           and extra_verify.get("extraFiles") == ["notes.txt"], extra_verify)

        missing_dir = work / "pack-missing"
        shutil.copytree(pack_b, missing_dir)
        (missing_dir / "presets.json").unlink()
        missing_verify = call("POST", "/video/export-presets/pack/verify",
                              {"path": str(missing_dir)})
        ok("V-16 verify: missing presets rejected missing-file",
           missing_verify.get("ok") is False
           and missing_verify.get("code") == "missing-file", missing_verify)

        bad_codec = write_pack(work, "pack-bad-codec",
                               [preset(f"{tag} Bad", codec="av1")])
        bad_codec_verify = call("POST", "/video/export-presets/pack/verify",
                                {"path": str(bad_codec)})
        bad_codec_preview = call("POST", "/video/export-presets/pack/preview", {
            "path": str(bad_codec), "policy": "rename"})
        ok("V-16 validate: unknown codec rejected invalid-codec in verify and preview",
           bad_codec_verify.get("ok") is False
           and bad_codec_verify.get("code") == "invalid-codec"
           and bad_codec_preview.get("ok") is False
           and bad_codec_preview.get("code") == "invalid-codec",
           (bad_codec_verify, bad_codec_preview))

        dup_dir = write_pack(work, "pack-dup",
                             [preset(f"{tag} Dup"), preset(f"{tag} dup")])
        dup_verify = call("POST", "/video/export-presets/pack/verify",
                          {"path": str(dup_dir)})
        ok("V-16 validate: case-insensitive duplicate names rejected duplicate-name",
           dup_verify.get("ok") is False
           and dup_verify.get("code") == "duplicate-name", dup_verify)

        empty_dir = write_pack(work, "pack-empty", [])
        empty_verify = call("POST", "/video/export-presets/pack/verify",
                            {"path": str(empty_dir)})
        ok("V-16 validate: empty pack rejected invalid-pack",
           empty_verify.get("ok") is False
           and empty_verify.get("code") == "invalid-pack", empty_verify)

        many_dir = write_pack(work, "pack-many",
                              [preset(f"{tag} Many {i}") for i in range(101)])
        many_verify = call("POST", "/video/export-presets/pack/verify",
                           {"path": str(many_dir)})
        ok("V-16 validate: 101 presets rejected too-many-presets",
           many_verify.get("ok") is False
           and many_verify.get("code") == "too-many-presets", many_verify)

        # Verify zero writes even on bad packs.
        bad_codec_before = sha256_file(bad_codec / "presets.json")
        call("POST", "/video/export-presets/pack/verify", {"path": str(bad_codec)})
        ok("V-16 verify: invalid pack is left untouched",
           sha256_file(bad_codec / "presets.json") == bad_codec_before)

        snap, png = snapshot_ok("videoexportpresetpack")
        ok("V-16 snapshot videoexportpresetpack PNG", png, snap)
        return finish()
    finally:
        for name in created_names:
            try:
                delete_preset(name)
            except Exception:
                pass
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
