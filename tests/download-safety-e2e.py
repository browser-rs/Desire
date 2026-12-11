#!/usr/bin/env python3
"""下载文件本地检查 E2E（v0.9.17 ①-1）。

覆盖：干净文本 low；脚本/伪装双扩展名/含 app+脚本的 zip → high；
SHA-256 64 位；codesign 字段；zip 成员清单；文件不存在/目录报错。

用法：python3 tests/download-safety-e2e.py
前置：封闭实例（tools/launch-hermetic.sh --fresh）。
"""
import json
import pathlib
import shutil
import sys
import tempfile
import urllib.request
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def inspect(path):
    return call("POST", "/downloads/inspect", {"path": str(path)})


def main() -> int:
    guard_single_dev_instance()
    if not instance_data_dir():
        print("✗ 需要封闭实例（--data-dir）")
        return 2
    folder = pathlib.Path(tempfile.mkdtemp(prefix="desire-download-safety-"))
    try:
        clean = folder / "notes.txt"
        clean.write_text("hello", encoding="utf-8")
        script = folder / "run.sh"
        script.write_text("#!/bin/sh\necho hi\n", encoding="utf-8")
        disguised = folder / "invoice.pdf.app"
        disguised.write_text("fake", encoding="utf-8")
        bundle = folder / "bundle.zip"
        with zipfile.ZipFile(bundle, "w") as z:
            z.writestr("installer.app/Contents/MacOS/x", "binary")
            z.writestr("run.sh", "#!/bin/sh\n")

        text_result = inspect(clean)
        ok("干净文本：low", text_result.get("level") == "low", str(text_result)[:300])
        ok("SHA-256 长度", len(text_result.get("sha256") or "") == 64, text_result.get("sha256"))
        ok("无隔离标记上报", "no-quarantine" in (text_result.get("flags") or []),
           str(text_result.get("flags")))

        script_result = inspect(script)
        ok("脚本：high", script_result.get("level") == "high", str(script_result)[:300])
        ok("脚本：无签名", (script_result.get("signature") or {}).get("signed") is False,
           str(script_result.get("signature")))
        ok("脚本：原因可读",
           any("signature" in reason.lower() or "Executable" in reason
               for reason in (script_result.get("reasons") or [])),
           str(script_result.get("reasons")))

        zip_result = inspect(bundle)
        ok("含 app/脚本的 zip：high", zip_result.get("level") == "high",
           str(zip_result)[:300])
        entries = zip_result.get("archiveEntries") or []
        ok("zip 成员清单", zip_result.get("archiveEntryCount", 0) >= 2
           and any("installer.app" in e for e in entries), str(entries))
        ok("zip 危险成员原因", any("archive" in reason.lower()
                                  or "Executable" in reason
                                  for reason in (zip_result.get("reasons") or [])),
           str(zip_result.get("reasons")))

        disguised_result = inspect(disguised)
        ok("伪装双扩展名：high", disguised_result.get("level") == "high",
           str(disguised_result)[:300])
        ok("伪装原因", any("disguise" in reason.lower()
                          for reason in (disguised_result.get("reasons") or [])),
           str(disguised_result.get("reasons")))

        missing = inspect(folder / "missing.bin")
        ok("不存在：报错", missing.get("ok") is False
           and "not found" in (missing.get("error") or "").lower(), str(missing))
        directory = inspect(folder)
        ok("目录：报错", directory.get("ok") is False
           and "regular file" in (directory.get("error") or "").lower(), str(directory))
    finally:
        shutil.rmtree(folder, ignore_errors=True)

    failed = [label for label, passed in checks if not passed]
    print(f"\n下载安全检查 E2E：{len(checks) - len(failed)}/{len(checks)} 通过")
    for label in failed:
        print("  ✗", label)
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
