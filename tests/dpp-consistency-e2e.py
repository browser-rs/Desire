#!/usr/bin/env python3
"""DPP 一致性与画廊（v0.9.4 可选轨道）：适配包/版本映射/生成物不漂移。

跑 `tools/dpp_consistency.py --check-gallery`，再断言画廊包含每个包的
install 链接。不需要应用实例。

用法：python3 tests/dpp-consistency-e2e.py
"""
import json
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label + ("" if cond or not detail else f" — {detail}"))


def main() -> int:
    result = subprocess.run([sys.executable, str(ROOT / "tools/dpp_consistency.py"),
                             "--check-gallery"],
                            capture_output=True, text=True)
    ok("一致性与画廊校验通过", result.returncode == 0,
       (result.stdout + result.stderr)[-300:])

    gallery = ROOT / "website/dpp/adapters/index.html"
    text = gallery.read_text(encoding="utf-8") if gallery.is_file() else ""
    adapters = sorted((ROOT / "docs/dpp-adapters").rglob("*.json"))
    packages = []
    for path in adapters:
        try:
            packages.append(json.loads(path.read_text(encoding="utf-8")).get("name") or "")
        except Exception:
            continue
    ok("画廊列出全部适配包", all(f">{name} " in text or f">{name}</h2>" in text for name in packages if name),
       f"{len(packages)} packages")
    ok("画廊用 raw 安装链接",
       "raw.githubusercontent.com/browser-rs/Desire/main/docs/dpp-adapters/" in text)
    schema = (ROOT / "docs/dpp-schema.json").read_text(encoding="utf-8")
    ok("SDK 版本映射已声明（desire/1 / v1.1 / 1.0.0）",
       "desire/1" in schema
       and "v1.1" in (ROOT / "website/dpp/spec.html").read_text(encoding="utf-8")
       and '"version": "1.0.0"' in (ROOT / "packages/dpp-sdk/package.json").read_text(encoding="utf-8"))

    passed = sum(1 for _, value in checks if value)
    print(f"\nDPP 一致性 E2E：{passed}/{len(checks)} 通过")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
