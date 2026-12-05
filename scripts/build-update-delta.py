#!/usr/bin/env python3
"""构建应用内差量更新包（v0.8.94 件 2）。

输入两个发布 zip（上一版 / 本版），逐文件比对，产出
`Desire-v<from>-to-v<to>-<arch>.delta.zip`：
  manifest.json  每个文件一条：same / patch / replace / add / remove / link
  p/*.bspatch    变更文件的 bsdiff 补丁（BSDIFF40，客户端用系统 /usr/bin/bspatch 回放）
  a/*            新增 / 替换文件的原文

客户端（App/UpdateDelta.swift + UpdateChecker）按同一份 manifest 回放：未变文件从
已装包克隆（APFS 写时复制，不走网络），其余打补丁或覆盖。回放结果必须与新版逐文件
一致——本脚本默认做这个自检（`--self-test`），CI 发布前也会跑。

为什么值得：应用包 140MB 里 97MB 是主二进制，v0.8.92 → v0.8.93 只有 6 个文件变，
zstd 口径的差量是 9–14MB（全量 zip 57MB）。

bsdiff/bspatch 用 tools/third_party/bsdiff 的源码现编（macOS 只有 bspatch）：
  cc -O2 tools/third_party/bsdiff/bsdiff.c  -o /tmp/bsdiff  -lbz2
  cc -O2 tools/third_party/bsdiff/bspatch.c -o /tmp/bspatch -lbz2

用法：
  python3 scripts/build-update-delta.py \
      --from-zip Desire-v0.8.93-macos-arm64.zip \
      --to-zip   Desire-v0.8.94-macos-arm64.zip \
      --bsdiff /tmp/bsdiff --bspatch /tmp/bspatch \
      --out Desire-v0.8.93-to-v0.8.94-macos-arm64.delta.zip
"""

import argparse
import hashlib
import json
import os
import pathlib
import shutil
import stat
import subprocess
import sys
import tempfile
import zipfile

MB = 1024 * 1024


def run(cmd, **kwargs):
    result = subprocess.run([str(c) for c in cmd], capture_output=True, text=True, **kwargs)
    if result.returncode != 0:
        raise RuntimeError(f"{' '.join(map(str, cmd))} → {result.returncode}\n{result.stderr[-600:]}")
    return result


def sha256_file(path: pathlib.Path) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def safe_rel(name: str) -> str:
    pure = pathlib.PurePosixPath(name)
    if pure.is_absolute() or ".." in pure.parts or not pure.parts:
        raise SystemExit(f"unsafe path in zip: {name}")
    return str(pure)


def extract(zip_path: pathlib.Path, dest: pathlib.Path) -> pathlib.Path:
    """解压并保留权限位与符号链接；返回 app bundle 根（zip 的唯一顶层目录）。"""
    tops = set()
    with zipfile.ZipFile(zip_path) as archive:
        for info in archive.infolist():
            rel = safe_rel(info.filename)
            # AppleDouble（`._*`）：zip 用来带 xattr 的伴生条目，不是 bundle 里的
            # 文件（已装的包只有 xattr、没有这些文件）。两边都跳过，否则基线永远
            # 对不上。
            if pathlib.PurePosixPath(rel).name.startswith("._"):
                continue
            tops.add(pathlib.PurePosixPath(rel).parts[0])
            target = dest / rel
            if info.is_dir():
                target.mkdir(parents=True, exist_ok=True)
                continue
            target.parent.mkdir(parents=True, exist_ok=True)
            mode = (info.external_attr >> 16) & 0xFFFF
            data = archive.read(info)
            if stat.S_ISLNK(mode):
                os.symlink(data.decode(), target)
            else:
                target.write_bytes(data)
                os.chmod(target, (mode & 0o777) or 0o644)
    if len(tops) != 1:
        raise SystemExit(f"{zip_path}: expected exactly one top-level entry, got {sorted(tops)}")
    return dest / tops.pop()


def scan(root: pathlib.Path) -> dict:
    """相对路径 → {kind, sha256|link, mode, source}。"""
    out = {}
    for dirpath, dirnames, filenames in os.walk(root):
        for name in list(dirnames):
            full = pathlib.Path(dirpath) / name
            if full.is_symlink():
                dirnames.remove(name)
                out[str(full.relative_to(root))] = {"kind": "link", "link": os.readlink(full)}
        for name in filenames:
            if name.startswith("._"):
                continue
            full = pathlib.Path(dirpath) / name
            rel = str(full.relative_to(root))
            if full.is_symlink():
                out[rel] = {"kind": "link", "link": os.readlink(full)}
            else:
                out[rel] = {"kind": "file", "sha256": sha256_file(full),
                            "mode": f"{stat.S_IMODE(full.stat().st_mode):04o}",
                            "source": full}
    return out


def fingerprint(tree: dict) -> dict:
    """比较用的视图：去掉本机绝对路径（source 每次解压都不同）。"""
    return {path: {key: value for key, value in entry.items() if key != "source"}
            for path, entry in tree.items()}


def build_manifest(old: dict, new: dict, work: pathlib.Path, bsdiff: str) -> dict:
    patch_dir, add_dir = work / "p", work / "a"
    patch_dir.mkdir(parents=True, exist_ok=True)
    add_dir.mkdir(parents=True, exist_ok=True)
    files = []
    counter = 0

    def add_content(rel: str, entry: dict) -> dict:
        nonlocal counter
        counter += 1
        name = f"a/{counter}"
        shutil.copyfile(entry["source"], work / name)
        return {"path": rel, "kind": "add", "sha256": entry["sha256"], "mode": entry["mode"], "content": name}

    for rel in sorted(set(old) | set(new)):
        before, after = old.get(rel), new.get(rel)
        if before and after:
            if before["kind"] == "link" and after["kind"] == "link":
                if before["link"] == after["link"]:
                    files.append({"path": rel, "kind": "same", "link": after["link"]})
                else:
                    files.append({"path": rel, "kind": "link", "link": after["link"]})
            elif before["kind"] == "file" and after["kind"] == "file":
                if before["sha256"] == after["sha256"] and before["mode"] == after["mode"]:
                    files.append({"path": rel, "kind": "same", "sha256": after["sha256"], "mode": after["mode"]})
                else:
                    counter += 1
                    patch = work / "p" / f"{counter}.bspatch"
                    run([bsdiff, before["source"], after["source"], patch])
                    if patch.stat().st_size < after["source"].stat().st_size:
                        files.append({"path": rel, "kind": "patch", "oldSha256": before["sha256"],
                                      "sha256": after["sha256"], "mode": after["mode"],
                                      "patch": f"p/{counter}.bspatch"})
                    else:
                        # 补丁不比原文小（小文本/已压缩资源）：直接给原文。
                        files.append(add_content(rel, after))
            else:
                # 类型变了（文件 ↔ 链接）：按新增覆盖。
                files.append(add_content(rel, after))
        elif after:
            if after["kind"] == "link":
                files.append({"path": rel, "kind": "link", "link": after["link"]})
            else:
                files.append(add_content(rel, after))
        else:
            files.append({"path": rel, "kind": "remove"})
    return {"files": files}


def apply_manifest(tree: pathlib.Path, manifest: dict, work: pathlib.Path, bspatch: str):
    """把增量回放到 tree（与客户端同一套规则）。指纹不符即抛错。"""
    for entry in manifest["files"]:
        target = tree / safe_rel(entry["path"])
        kind = entry["kind"]
        if kind == "remove":
            if target.exists() or target.is_symlink():
                target.unlink()
        elif kind == "link":
            if target.is_symlink() or target.exists():
                target.unlink()
            target.parent.mkdir(parents=True, exist_ok=True)
            os.symlink(entry["link"], target)
        elif kind == "same":
            if entry.get("link") is not None:
                if os.readlink(target) != entry["link"]:
                    raise RuntimeError(f"same-link mismatch: {entry['path']}")
            elif sha256_file(target) != entry["sha256"]:
                raise RuntimeError(f"same mismatch: {entry['path']}")
        elif kind == "patch":
            if sha256_file(target) != entry["oldSha256"]:
                raise RuntimeError(f"baseline mismatch: {entry['path']}")
            patched = tree / (entry["path"] + ".patched")
            run([bspatch, target, patched, work / entry["patch"]])
            patched.replace(target)
            os.chmod(target, int(entry["mode"], 8))
            if sha256_file(target) != entry["sha256"]:
                raise RuntimeError(f"patched hash mismatch: {entry['path']}")
        elif kind in ("add", "replace"):
            target.parent.mkdir(parents=True, exist_ok=True)
            if target.is_symlink() or target.exists():
                target.unlink()
            shutil.copyfile(work / entry["content"], target)
            os.chmod(target, int(entry["mode"], 8))
            if sha256_file(target) != entry["sha256"]:
                raise RuntimeError(f"content hash mismatch: {entry['path']}")
        else:
            raise RuntimeError(f"unknown kind: {kind}")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--from-zip", required=True, type=pathlib.Path)
    parser.add_argument("--to-zip", required=True, type=pathlib.Path)
    parser.add_argument("--arch", default="macos-arm64")
    parser.add_argument("--bsdiff", required=True)
    parser.add_argument("--bspatch", required=True)
    parser.add_argument("--out", required=True, type=pathlib.Path)
    parser.add_argument("--from-version", help="旧版本号（默认从文件名 v<ver> 推断）")
    parser.add_argument("--to-version", help="新版本号（默认从文件名推断）")
    parser.add_argument("--skip-self-test", action="store_true")
    parser.add_argument("--keep-work", action="store_true")
    args = parser.parse_args()

    def version_of(path: pathlib.Path, explicit):
        if explicit:
            return explicit
        name = path.name
        marker = name.find("v")
        end = name.find("-", marker)
        if marker < 0 or end < 0:
            raise SystemExit(f"cannot infer version from {name}; pass --from-version/--to-version")
        return name[marker + 1:end]

    old_version = version_of(args.from_zip, args.from_version)
    new_version = version_of(args.to_zip, args.to_version)

    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-delta-"))
    try:
        old_root = extract(args.from_zip, work / "old")
        new_root = extract(args.to_zip, work / "new")
        old, new = scan(old_root), scan(new_root)
        manifest = {
            "from": old_version,
            "to": new_version,
            "arch": args.arch,
            "files": build_manifest(old, new, work, args.bsdiff)["files"],
        }
        counts = {}
        patch_bytes = 0
        for entry in manifest["files"]:
            counts[entry["kind"]] = counts.get(entry["kind"], 0) + 1
            if entry["kind"] == "patch":
                patch_bytes += (work / entry["patch"]).stat().st_size

        if not args.skip_self_test:
            replay = work / "replay"
            shutil.copytree(old_root, replay, symlinks=True)
            apply_manifest(replay, manifest, work, args.bspatch)
            replay_tree = scan(replay)
            if fingerprint(replay_tree) != fingerprint(new):
                raise RuntimeError("self-test failed: replayed tree differs from the new release")
            print(f"自检通过：回放树与新版逐文件一致（{len(new)} 个文件）")

        manifest_path = work / "manifest.json"
        manifest_path.write_text(json.dumps(manifest, separators=(",", ":")))
        with zipfile.ZipFile(args.out, "w") as archive:
            archive.write(manifest_path, "manifest.json", compress_type=zipfile.ZIP_DEFLATED)
            for entry in manifest["files"]:
                for key in ("patch", "content"):
                    if key in entry:
                        archive.write(work / entry[key], entry[key], compress_type=zipfile.ZIP_STORED)
        print(f"文件：{counts}；补丁合计 {patch_bytes / MB:.1f}MB")
        print(f"差量包 {args.out}：{args.out.stat().st_size / MB:.1f}MB "
              f"（全量 {args.to_zip.stat().st_size / MB:.1f}MB，"
              f"{100 * args.out.stat().st_size / args.to_zip.stat().st_size:.0f}%）")
        print(f"DELTA {args.out.stat().st_size} {args.out.name}")
        return 0
    finally:
        if args.keep_work:
            print(f"kept work dir: {work}")
        else:
            shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
