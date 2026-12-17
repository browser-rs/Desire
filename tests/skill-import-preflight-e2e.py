#!/usr/bin/env python3
"""技能包安全导入预检与原子替换 E2E（v0.9.37 A-08）。

覆盖：zip/目录预览只读（零写盘）；路径穿越/多根/符号链接阻断；契约 warning 需确认；
同名先 skill-exists 不改旧，confirmReplace 后替换并保留完整备份；restore-last 回滚；
快照 PNG；清理测试技能与备份。
用法：python3 tests/skill-import-preflight-e2e.py（run-targeted skill-import-preflight）
前置：封闭实例。不占前台、不联网。
"""
import json
import os
import pathlib
import shutil
import sys
import tempfile
import time
import urllib.error
import urllib.request
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"), flush=True)


def call(method, path, body=None, timeout=90):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def skill_text(name, body_extra="", tools=None, var_note="", description=None):
    desc = description if description is not None else f"Fixture skill {name}"
    lines = ["---", f"name: {name}", f"description: {desc}"]
    if tools:
        lines.append(f"tools: {', '.join(tools)}")
    if var_note:
        lines.append("vars: week")
        lines.append("var-week-default: 本周")
    lines += ["---", "给 {{week}} 的周报，请读取 references/notes.md。" if var_note
              else "按步骤完成任务，参考 references/notes.md。", body_extra]
    return "\n".join(lines)


def make_zip(path, files):
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        for name, content in files.items():
            z.writestr(name, content)
    return path


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    data_dir = instance_data_dir()
    if startup.get("prefs") != "isolated" or not data_dir:
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-a08-skill-"))
    tag = f"a08-{int(time.time())}"
    name = f"report-{tag}"
    skills_dir = pathlib.Path(data_dir) / "skills"
    backup_dir = pathlib.Path(data_dir) / "skill-backups" / "imports" / name
    installed_names = [name, f"warn-{tag}", f"loose-{tag}"]
    try:
        good_files = {
            f"{name}/SKILL.md": skill_text(name, "第一版内容", var_note="yes"),
            f"{name}/references/notes.md": "notes v1",
        }
        good_zip = make_zip(work / "good.skill", good_files)
        skills_before = sorted(str(p.relative_to(skills_dir))
                               for p in skills_dir.rglob("*") if p.is_file()) if skills_dir.exists() else []
        preview = call("POST", "/skills/import/preview", {"path": str(good_zip)})
        after_preview = sorted(str(p.relative_to(skills_dir))
                               for p in skills_dir.rglob("*") if p.is_file()) if skills_dir.exists() else []
        ok("正常 .skill 预览只读且识别目录技能/名称/文件",
           preview.get("ok") is True and preview.get("shape") == "directory-skill"
           and preview.get("proposedName") == name
           and preview.get("kind") == "skill"
           and {f.get("path") for f in preview.get("files") or []} == {"SKILL.md", "references/notes.md"}
           and skills_before == after_preview and preview.get("blockers") == [], preview)

        installed = call("POST", "/skills/import", {"path": str(good_zip)})
        target_md = skills_dir / name / "SKILL.md"
        target_notes = skills_dir / name / "references" / "notes.md"
        ok("正常包安装成功并写出 SKILL.md + companion",
           installed.get("ok") is True and installed.get("name") == name
           and installed.get("multiFile") is True and installed.get("replaced") is False
           and target_md.is_file() and target_notes.is_file()
           and "第一版内容" in target_md.read_text(encoding="utf-8"), installed)
        files_bridge = call("GET", "/skills/files")
        ok("技能文件清单出现安装后的文件",
           f"{name}/SKILL.md" in (files_bridge.get("files") or []),
           files_bridge)

        # 同名替换：更新内容，需 confirmReplace；旧完整技能进入备份。
        updated_files = {
            f"{name}/SKILL.md": skill_text(name, "第二版内容", var_note="yes"),
            f"{name}/references/notes.md": "notes v2",
            f"{name}/references/extra.md": "extra v2",
        }
        updated_zip = make_zip(work / "updated.skill", updated_files)
        preview2 = call("POST", "/skills/import/preview", {"path": str(updated_zip)})
        ok("同名预览标记 existingSameName/requiresReplaceConfirmation/backup",
           preview2.get("ok") is True and preview2.get("existingSameName") is True
           and preview2.get("requiresReplaceConfirmation") is True
           and preview2.get("backupAvailable") is False, preview2)
        old_bytes = target_md.read_bytes()
        refused = call("POST", "/skills/import", {"path": str(updated_zip)})
        ok("未确认同名替换 → skill-exists 且旧文件不变",
           refused.get("ok") is False and refused.get("code") == "skill-exists"
           and target_md.read_bytes() == old_bytes, refused)
        replaced = call("POST", "/skills/import", {
            "path": str(updated_zip), "confirmReplace": True, "allowWarnings": True})
        backup_path = pathlib.Path(replaced.get("backupPath") or "")
        ok("confirmReplace 替换成功并保留完整旧技能备份",
           replaced.get("ok") is True and replaced.get("replaced") is True
           and backup_path.is_dir() and (backup_path / "manifest.json").is_file()
           and "第二版内容" in target_md.read_text(encoding="utf-8")
           and target_notes.read_text(encoding="utf-8") == "notes v2"
           and (skills_dir / name / "references" / "extra.md").is_file(), replaced)

        preview3 = call("POST", "/skills/import/preview", {"path": str(updated_zip)})
        ok("备份存在时预览 backupAvailable=true",
           preview3.get("backupAvailable") is True, preview3)
        restored = call("POST", "/skills/import/restore-last", {"name": name})
        ok("restore-last 恢复旧 SKILL.md 与 companion，且移除新版本文件",
           restored.get("ok") is True and restored.get("restored") is True
           and "第一版内容" in target_md.read_text(encoding="utf-8")
           and target_notes.read_text(encoding="utf-8") == "notes v1"
           and not (skills_dir / name / "references" / "extra.md").exists(), restored)

        # 路径穿越 zip 阻断
        traversal = make_zip(work / "traversal.skill", {
            "../evil.md": "bad",
            f"x/SKILL.md": skill_text("x-traversal"),
        })
        bad_preview = call("POST", "/skills/import/preview", {"path": str(traversal)})
        ok("路径穿越 zip 预览阻断 unsafe-package-path 且不写盘",
           bad_preview.get("ok") is False
           and "unsafe-package-path" in (bad_preview.get("blockers") or [])
           and not (skills_dir / "evil.md").exists()
           and not (skills_dir.parent / "evil.md").exists(), bad_preview)
        bad_install = call("POST", "/skills/import", {"path": str(traversal)})
        ok("路径穿越 zip 安装被拒", bad_install.get("ok") is False, bad_install)

        # 多个技能根打通
        ambiguous = make_zip(work / "ambiguous.skill", {
            "a/SKILL.md": skill_text("amb-a"),
            "b/SKILL.md": skill_text("amb-b"),
        })
        amb_preview = call("POST", "/skills/import/preview", {"path": str(ambiguous)})
        ok("多个技能根 → ambiguous-package",
           amb_preview.get("ok") is False
           and "ambiguous-package" in (amb_preview.get("blockers") or []), amb_preview)

        # 目录符号链接阻断
        link_dir = work / "linked-skill"
        (link_dir / "references").mkdir(parents=True)
        (link_dir / "SKILL.md").write_text(skill_text("link-skill"), encoding="utf-8")
        os.symlink("/etc/hosts", link_dir / "references" / "hosts-link.md")
        link_preview = call("POST", "/skills/import/preview", {"path": str(link_dir)})
        ok("目录内符号链接 → archive-link-rejected",
           link_preview.get("ok") is False
           and "archive-link-rejected" in (link_preview.get("blockers") or []), link_preview)

        # warning 需要显式确认
        warn_name = f"warn-{tag}"
        warn_text = skill_text(warn_name, "读取 {{undeclared}} 并执行", description="")
        warn_zip = make_zip(work / "warn.skill", {f"{warn_name}/SKILL.md": warn_text})
        warn_preview = call("POST", "/skills/import/preview", {"path": str(warn_zip)})
        ok("契约 warning/缺失描述进入预览 warnings",
           warn_preview.get("ok") is True
           and len(warn_preview.get("warnings") or []) >= 1
           and not (skills_dir / warn_name).exists(), warn_preview)
        warn_refused = call("POST", "/skills/import", {"path": str(warn_zip)})
        ok("有 warning 未确认 → warnings-require-confirmation",
           warn_refused.get("ok") is False
           and warn_refused.get("code") == "warnings-require-confirmation", warn_refused)
        warn_installed = call("POST", "/skills/import", {
            "path": str(warn_zip), "allowWarnings": True})
        ok("允许 warning 后安装成功",
           warn_installed.get("ok") is True
           and (skills_dir / warn_name / "SKILL.md").is_file(), warn_installed)

        # 单 md 技能
        loose_name = f"loose-{tag}"
        loose_md = work / f"{loose_name}.md"
        loose_md.write_text("Loose skill body without frontmatter", encoding="utf-8")
        loose_preview = call("POST", "/skills/import/preview", {"path": str(loose_md)})
        ok("单 md 预览兼容无 frontmatter",
           loose_preview.get("ok") is True
           and loose_preview.get("shape") == "single-markdown"
           and loose_preview.get("proposedName") == loose_name, loose_preview)

        snap = call("GET", "/panel/snapshot?name=skillimportpreview")
        ok("skillimportpreview 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", ""))
           and os.path.getsize(snap.get("path", "")) > 1000, snap)
    finally:
        for nm in installed_names:
            for candidate in (skills_dir / nm, skills_dir / f"{nm}.md"):
                try:
                    if candidate.is_dir():
                        shutil.rmtree(candidate)
                    elif candidate.exists():
                        candidate.unlink()
                except Exception:
                    pass
            try:
                bdir = pathlib.Path(data_dir) / "skill-backups" / "imports" / nm
                if bdir.exists():
                    shutil.rmtree(bdir)
            except Exception:
                pass
        try:
            call("POST", "/skills/reload", {})
        except Exception:
            pass
        shutil.rmtree(work, ignore_errors=True)
    failed = [label for label, passed in checks if not passed]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
