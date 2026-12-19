#!/usr/bin/env python3
r"""ImagePro 批量 EXIF 失败项补跑与 v2 manifest E2E（v0.9.44 I-15）。

覆盖：
- 真实坏图 + 可修复源：首次 /image/batch-exif 生成 v1 manifest（旧输出避让哨兵保留）；
  修复一个失败源、删除另一个失败源后 POST /image/batch/exif/retry（v1 需显式 job）：
  attempt=1/retried=2/succeeded=1/failed=1/source-missing；旧成功输出 hash+mtime 不变；
  新输出唯一命名不覆盖哨兵/源；manifest 升级 v2（operation 本地保存、attempts 摘要、
  failures code、files retried、.bak 为旧 v1 原字节、无临时文件）；回执不泄露 operation 值；
- 恢复源后再 retry（v2 用内嵌 operation，不传 job）：attempt=2 全部成功、retryOfBatchID 设置、
  旧输出与新输出均不变；再次 retry -> no-failures；
- 默认 output 目录 manifest.json 解析 + 持续坏图 -> write-failed 且 manifest 记 code；
- manifest.json.bak 写入失败 -> manifest-write-failed：旧 manifest 不变、新输出清理、源只读；
- v1 缺 operation -> missing-operation-snapshot；损坏/版本 3 -> invalid-manifest/unsupported-version；
  路径越界 -> path-escape/source-outside-folder；输出=源目录 -> output-invalid；
  attempts=10 -> attempt-limit；快照 imagebatchexifretry。

用法：python3 tests/image-batch-exif-retry-e2e.py（bash tests/run-targeted.sh image-batch-exif-retry）
前置：封闭实例（run-targeted 起）。不占前台。
"""
import hashlib
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from v0942_e2e_helpers import call, ok, require_hermetic, finish, snapshot_ok  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parents[1]


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def file_state(path):
    p = pathlib.Path(path)
    return (sha(p), p.stat().st_mtime_ns)


def write_json(path, obj):
    path = pathlib.Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    data = json.dumps(obj, ensure_ascii=False, indent=2).encode("utf-8")
    path.write_bytes(data)
    return data


def v2_manifest(folder, output, failures, *, files=None, attempts=None,
                operation=None, processed=0, total=None):
    return {
        "version": 2,
        "folder": str(folder),
        "output": str(output),
        "processed": processed,
        "total": len(failures) if total is None else total,
        "skipped": [],
        "failures": failures,
        "files": files or [],
        "fieldsApplied": [],
        "cleared": ["gps"],
        "operation": operation or {
            "folder": str(folder), "output": str(output), "clearGPS": True,
        },
        "attempts": attempts,
    }


def main() -> int:
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-i15-exif-retry-"))
    probe_bin = work / "exifprobe"
    compile_proc = subprocess.run(
        ["xcrun", "swiftc", "-O", str(ROOT / "tests/tools/exifprobe.swift"),
         "-o", str(probe_bin)],
        capture_output=True, text=True, timeout=120)
    if compile_proc.returncode != 0 or not probe_bin.is_file():
        print("✗ 编译 exifprobe 失败:", compile_proc.stderr[-500:])
        shutil.rmtree(work, ignore_errors=True)
        return 2

    def make(path, uti="public.jpeg", variant="full"):
        result = subprocess.run(
            [str(probe_bin), "make", str(path), uti, variant],
            capture_output=True, text=True, timeout=30)
        if result.returncode != 0:
            raise RuntimeError(result.stderr[-300:])
        return json.loads(result.stdout or "{}")

    def probe(path):
        result = subprocess.run(
            [str(probe_bin), "probe", str(path)],
            capture_output=True, text=True, timeout=30)
        return json.loads(result.stdout or "{}")

    def batch(body):
        return call("POST", "/image/batch-exif", body)

    def retry(body):
        return call("POST", "/image/batch/exif/retry", body)

    try:
        # ---------- 1) 主场景：首次失败 -> 修复/删除 -> 两次 retry ----------
        src = work / "main" / "src"
        out = src / "MetadataCleaned"
        out.mkdir(parents=True)
        ok1 = src / "ok1.jpg"
        ok2 = src / "ok2.jpg"
        bad = src / "bad.jpg"
        bad2 = src / "bad2.jpg"
        make(ok1)
        make(ok2)
        bad.write_bytes(b"this is not a jpeg")
        bad2.write_bytes(b"still not a jpeg")
        sentinel = out / "bad.jpg"
        sentinel.write_bytes(b"EXISTING-OUTPUT-SENTINEL")
        sentinel_hash = sha(sentinel)
        source_hashes = {ok1: sha(ok1), ok2: sha(ok2)}

        first = batch({"folder": str(src), "output": str(out), "clearGPS": True})
        manifest_path = pathlib.Path(first.get("manifestPath") or "")
        first_v1_bytes = manifest_path.read_bytes() if manifest_path.is_file() else b""
        m1 = json.loads(first_v1_bytes) if first_v1_bytes else {}
        ok("I-15 首次批量：v1 manifest / processed 2 / failed 2 / 输出避让哨兵",
           first.get("ok") is True and first.get("processed") == 2
           and first.get("total") == 4 and first.get("failed") == 2
           and m1.get("version") == 1 and not m1.get("operation")
           and not m1.get("attempts")
           and (out / "ok1.jpg").is_file() and (out / "ok2.jpg").is_file()
           and not (out / "bad-2.jpg").exists()
           and sentinel.read_bytes() == b"EXISTING-OUTPUT-SENTINEL",
           (first, m1.get("version")))
        failure_rows = m1.get("failures") or []
        ok("I-15 首次 manifest：failures 含 bad/bad2 且 v1 无 code",
           {pathlib.Path(f.get("source", "")).name for f in failure_rows}
           == {"bad.jpg", "bad2.jpg"}
           and all(not f.get("code") for f in failure_rows), failure_rows)

        old_outputs = {
            p: file_state(p) for p in (out / "ok1.jpg", out / "ok2.jpg")
        }
        v1_no_op = retry({"manifestPath": str(manifest_path)})
        ok("I-15 v1 缺 operation 且无 override -> missing-operation-snapshot，manifest 不变",
           v1_no_op.get("ok") is False
           and v1_no_op.get("code") == "missing-operation-snapshot"
           and str(v1_no_op.get("error", "")).startswith("Error:")
           and manifest_path.read_bytes() == first_v1_bytes, v1_no_op)

        make(bad)
        bad_fixed_hash = sha(bad)
        bad2.unlink()
        override = {
            "folder": str(src), "output": str(out),
            "title": "Retry Secret Title", "clearGPS": True,
        }
        r1 = retry({"manifestPath": str(manifest_path), "job": override})
        m2_path = pathlib.Path(r1.get("manifestPath") or manifest_path)
        m2_bytes = m2_path.read_bytes() if m2_path.is_file() else b""
        m2 = json.loads(m2_bytes) if m2_bytes else {}
        new_bad = out / "bad-2.jpg"
        ok("I-15 retry(1)：只重试 2 failures，1 成功/1 source-missing，回执不回显 operation 值",
           r1.get("ok") is True and r1.get("attempt") == 1
           and r1.get("retried") == 2 and r1.get("succeeded") == 1
           and r1.get("failed") == 1 and r1.get("remainingFailures") == 1
           and r1.get("failureCodes") == {"source-missing": 1}
           and any(str(w).startswith("source-missing:")
                   for w in r1.get("warnings") or [])
           and "Retry Secret Title" not in json.dumps(r1, ensure_ascii=False),
           r1)
        ok("I-15 retry(1)：新输出 bad-2.jpg 唯一命名；旧哨兵/旧成功输出 hash+mtime 不变",
           new_bad.is_file()
           and sentinel.read_bytes() == b"EXISTING-OUTPUT-SENTINEL"
           and sha(sentinel) == sentinel_hash
           and all(file_state(p) == st for p, st in old_outputs.items()),
           (new_bad.exists(), old_outputs))
        new_bad_probe = probe(new_bad) if new_bad.is_file() else {}
        ok("I-15 retry(1)：新输出应用 override（title/clearGPS）；源文件只读未变",
           new_bad_probe.get("title") == "Retry Secret Title"
           and new_bad_probe.get("hasGps") is False
           and sha(bad) == bad_fixed_hash
           and all(sha(p) == h for p, h in source_hashes.items()),
           new_bad_probe)
        ok("I-15 manifest v2：operation 本地保存、failures 只剩 bad2(source-missing)、files 追加 retried",
           m2.get("version") == 2
           and (m2.get("operation") or {}).get("title") == "Retry Secret Title"
           and (m2.get("operation") or {}).get("clearGPS") is True
           and len(m2.get("failures") or []) == 1
           and pathlib.Path(m2["failures"][0].get("source", "")).name == "bad2.jpg"
           and m2["failures"][0].get("code") == "source-missing"
           and m2.get("processed") == 3 and m2.get("total") == 4
           and len(m2.get("files") or []) == 3
           and any(f.get("retried") is True
                   and pathlib.Path(f.get("output", "")).name == "bad-2.jpg"
                   for f in m2.get("files") or []),
           m2)
        m2_attempts = m2.get("attempts") or []
        ok("I-15 manifest v2：attempts 摘要与 fieldsApplied/cleared",
           len(m2_attempts) == 1
           and m2_attempts[0].get("number") == 1
           and m2_attempts[0].get("retriedSources") == 2
           and m2_attempts[0].get("succeeded") == 1
           and m2_attempts[0].get("failed") == 1
           and m2_attempts[0].get("failureCodes") == {"source-missing": 1}
           and m2.get("fieldsApplied") == ["title"]
           and m2.get("cleared") == ["gps"],
           (m2_attempts, m2.get("fieldsApplied"), m2.get("cleared")))
        bak = out / "manifest.json.bak"
        ok("I-15 manifest 写入：.bak 保留旧 v1 原字节，无临时文件残留",
           bak.is_file() and bak.read_bytes() == first_v1_bytes
           and not (out / "manifest.json.tmp").exists(),
           bak.exists())

        # 第二次 retry：恢复 bad2，v2 使用内嵌 operation（不传 job）
        make(bad2)
        bad2_hash = sha(bad2)
        old_outputs_2 = {
            p: file_state(p) for p in (out / "ok1.jpg", out / "ok2.jpg", new_bad)
        }
        r2 = retry({"manifestPath": str(manifest_path)})
        m3_bytes = manifest_path.read_bytes() if manifest_path.is_file() else b""
        m3 = json.loads(m3_bytes) if m3_bytes else {}
        new_bad2 = out / "bad2.jpg"
        ok("I-15 retry(2)：v2 直接使用 operation，1 成功/0 失败/0 剩余",
           r2.get("ok") is True and r2.get("attempt") == 2
           and r2.get("retried") == 1 and r2.get("succeeded") == 1
           and r2.get("failed") == 0 and r2.get("remainingFailures") == 0
           and (r2.get("failureCodes") or {}) == {},
           r2)
        m3_attempts = m3.get("attempts") or []
        ok("I-15 retry(2) manifest：attempt 2 追加、failures 清空、retryOfBatchID 设置、processed 4",
           m3.get("version") == 2 and len(m3_attempts) == 2
           and m3_attempts[1].get("number") == 2
           and m3_attempts[1].get("succeeded") == 1
           and m3_attempts[1].get("failed") == 0
           and m3_attempts[1].get("failureCodes") in (None, {})
           and not (m3.get("failures") or [])
           and m3.get("processed") == 4 and m3.get("total") == 4
           and len(m3.get("files") or []) == 4
           and m3.get("retryOfBatchID") == (m2.get("operation") or {}).get("id")
           and (m3.get("operation") or {}).get("id") == (m2.get("operation") or {}).get("id"),
           (m3_attempts, m3.get("retryOfBatchID"), m2.get("operation", {}).get("id")))
        new_bad2_probe = probe(new_bad2) if new_bad2.is_file() else {}
        ok("I-15 retry(2)：bad2.jpg 输出应用内嵌 operation，源只读，旧输出不变",
           new_bad2_probe.get("title") == "Retry Secret Title"
           and new_bad2_probe.get("hasGps") is False
           and sha(bad2) == bad2_hash
           and all(file_state(p) == st for p, st in old_outputs_2.items()),
           new_bad2_probe)
        ok("I-15 retry(2) manifest 写入：.bak 更新为上一版 v2 原字节",
           bak.is_file() and bak.read_bytes() == m2_bytes, bak.exists())
        r3 = retry({"manifestPath": str(manifest_path)})
        ok("I-15 retry(3)：无失败项 -> no-failures 且 manifest 不变",
           r3.get("ok") is False and r3.get("code") == "no-failures"
           and manifest_path.read_bytes() == m3_bytes, r3)

        # ---------- 2) 默认 output 目录解析 + write-failed ----------
        wf_src = work / "v1write" / "src"
        wf_out = wf_src / "MetadataCleaned"
        wf_src.mkdir(parents=True)
        corrupt = wf_src / "corrupt.jpg"
        corrupt.write_bytes(b"broken jpeg payload")
        corrupt_hash = sha(corrupt)
        wf_first = batch({"folder": str(wf_src), "output": str(wf_out), "clearGPS": True})
        wf_manifest = pathlib.Path(wf_first.get("manifestPath") or "")
        wf_retry = retry({"job": {
            "folder": str(wf_src), "output": str(wf_out), "clearGPS": True,
        }})
        wf_data = json.loads(wf_manifest.read_text()) if wf_manifest.is_file() else {}
        ok("I-15 默认 output manifest.json + 持续坏图 -> write-failed（不中止）",
           wf_first.get("ok") is True and wf_first.get("failed") == 1
           and wf_retry.get("ok") is True and wf_retry.get("attempt") == 1
           and wf_retry.get("retried") == 1 and wf_retry.get("succeeded") == 0
           and wf_retry.get("failed") == 1 and wf_retry.get("remainingFailures") == 1
           and wf_retry.get("failureCodes") == {"write-failed": 1}
           and wf_data.get("version") == 2
           and len(wf_data.get("failures") or []) == 1
           and wf_data["failures"][0].get("code") == "write-failed"
           and not (wf_out / "corrupt.jpg").exists()
           and not (wf_out / "corrupt-2.jpg").exists()
           and sha(corrupt) == corrupt_hash,
           (wf_retry, wf_data.get("failures")))

        # ---------- 3) manifest .bak 写入失败 -> manifest-write-failed ----------
        mw = work / "writefail"
        mw_src = mw / "src"
        mw_out = mw / "out"
        mw_src.mkdir(parents=True)
        mw_out.mkdir(parents=True)
        mw_img = mw_src / "a.jpg"
        make(mw_img)
        mw_img_hash = sha(mw_img)
        mw_manifest = mw_out / "manifest.json"
        mw_original = write_json(mw_manifest, v2_manifest(
            mw_src, mw_out,
            [{"source": str(mw_img), "error": "write failed"}],
            processed=0, total=1))
        (mw_out / "manifest.json.bak").mkdir()
        mw_res = retry({"manifestPath": str(mw_manifest)})
        ok("I-15 .bak 写入失败 -> manifest-write-failed：旧 manifest/源不变、新输出清理、无 temp",
           mw_res.get("ok") is False and mw_res.get("code") == "manifest-write-failed"
           and mw_manifest.read_bytes() == mw_original
           and sha(mw_img) == mw_img_hash
           and not (mw_out / "a.jpg").exists()
           and not (mw_out / "manifest.json.tmp").exists(),
           mw_res)

        # ---------- 4) 错误场景 ----------
        err_dir = work / "errors"
        err_dir.mkdir(parents=True)
        bad_json = err_dir / "bad.json"
        bad_json.write_text("not json", encoding="utf-8")
        invalid_res = retry({"manifestPath": str(bad_json)})
        unsupported_json = err_dir / "v3.json"
        write_json(unsupported_json, {"version": 3})
        unsupported_res = retry({"manifestPath": str(unsupported_json)})
        ok("I-15 错误：损坏 manifest -> invalid-manifest；version 3 -> unsupported-version",
           invalid_res.get("ok") is False
           and invalid_res.get("code") == "invalid-manifest"
           and unsupported_res.get("ok") is False
           and unsupported_res.get("code") == "unsupported-version",
           (invalid_res, unsupported_res))

        escape_root = err_dir / "escape"
        escape_src = escape_root / "src"
        escape_out = escape_src / "MetadataCleaned"
        escape_src.mkdir(parents=True)
        escape_out.mkdir(parents=True)
        escape_manifest = escape_root / "manifest.json"
        write_json(escape_manifest, v2_manifest(
            escape_src, escape_out,
            [{"source": "../escape.jpg", "error": "write failed"}], total=1))
        escape_res = retry({"manifestPath": str(escape_manifest)})

        outside_root = err_dir / "outside"
        outside_src = outside_root / "src"
        outside_out = outside_src / "MetadataCleaned"
        outside_src.mkdir(parents=True)
        outside_out.mkdir(parents=True)
        outside_file = err_dir / "outside.jpg"
        outside_file.write_bytes(b"x")
        outside_manifest = outside_root / "manifest.json"
        write_json(outside_manifest, v2_manifest(
            outside_src, outside_out,
            [{"source": str(outside_file), "error": "write failed"}], total=1))
        outside_res = retry({"manifestPath": str(outside_manifest)})
        ok("I-15 路径守卫：../ -> path-escape；folder 外绝对路径 -> source-outside-folder",
           escape_res.get("ok") is False and escape_res.get("code") == "path-escape"
           and outside_res.get("ok") is False
           and outside_res.get("code") == "source-outside-folder",
           (escape_res, outside_res))

        outinv = err_dir / "outinv"
        outinv_src = outinv / "src"
        outinv_src.mkdir(parents=True)
        outinv_img = outinv_src / "a.jpg"
        make(outinv_img)
        outinv_manifest = outinv / "manifest.json"
        write_json(outinv_manifest, v2_manifest(
            outinv_src, outinv_src,
            [{"source": str(outinv_img), "error": "write failed"}], total=1))
        outinv_res = retry({"manifestPath": str(outinv_manifest)})
        ok("I-15 输出守卫：output == source folder -> output-invalid",
           outinv_res.get("ok") is False
           and outinv_res.get("code") == "output-invalid", outinv_res)

        limit_root = err_dir / "limit"
        limit_src = limit_root / "src"
        limit_out = limit_src / "MetadataCleaned"
        limit_src.mkdir(parents=True)
        limit_out.mkdir(parents=True)
        limit_img = limit_src / "a.jpg"
        make(limit_img)
        attempts = [
            {"number": index, "startedAt": 0, "finishedAt": 0,
             "retriedSources": 0, "succeeded": 0, "failed": 0}
            for index in range(1, 11)
        ]
        limit_manifest = limit_root / "manifest.json"
        limit_original = write_json(limit_manifest, v2_manifest(
            limit_src, limit_out,
            [{"source": str(limit_img), "error": "write failed"}],
            attempts=attempts, total=1))
        limit_res = retry({"manifestPath": str(limit_manifest)})
        ok("I-15 attempts=10 -> attempt-limit 且 manifest 不变",
           limit_res.get("ok") is False and limit_res.get("code") == "attempt-limit"
           and limit_manifest.read_bytes() == limit_original, limit_res)

        # ---------- 5) 快照 ----------
        shot_res, shot_ok = snapshot_ok("imagebatchexifretry")
        ok("I-15 imagebatchexifretry 离屏快照可拍",
           shot_ok, {k: v for k, v in shot_res.items() if k != "path"})
    finally:
        shutil.rmtree(work, ignore_errors=True)
    return finish()


if __name__ == "__main__":
    sys.exit(main())
