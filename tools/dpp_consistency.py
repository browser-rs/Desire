#!/usr/bin/env python3
"""DPP 一致性闸（v0.9.4 可选轨道 ⑩）。

检查三件事：
1. `docs/dpp-adapters/**/*.json` 全部可解析、name 唯一、hosts 非空、
   protocolBody 的版本标识是 `desire/1`（缺省视为声明旧字段的合法包）；
2. spec / schema / SDK / 网站规范页的版本是**显式映射**（不同轴，不做相等断言）；
3. 生成式适配器画廊与源一致（`--check-gallery`，CI 用）。

用法：
  python3 tools/dpp_consistency.py              # 校验
  python3 tools/dpp_consistency.py --check-gallery
"""
import json
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
ADAPTERS = ROOT / "docs/dpp-adapters"
SCHEMA = ROOT / "docs/dpp-schema.json"
PROTOCOL_DOC = ROOT / "docs/DPP-PROTOCOL.md"
SPEC_PAGE = ROOT / "website/dpp/spec.html"
SDK_PACKAGE = ROOT / "packages/dpp-sdk/package.json"
GALLERY = ROOT / "website/dpp/adapters/index.html"

# 显式版本映射（规范/声明/适配包/SDK/网站各自轴；升级时要一起改这张表）。
EXPECTED = {
    "protocol": "desire/1",
    "schema_title_fragment": "(desire/1)",
    "adapter_format": "desire/adapter-1",
    "spec_page": "v1.1",
    "sdk": "1.0.0",
}


def fail(message: str) -> int:
    print(f"✗ {message}")
    return 1


def adapter_files():
    return sorted(p for p in ADAPTERS.rglob("*.json"))


def load_adapters(problems):
    rows = []
    names = {}
    for path in adapter_files():
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except Exception as error:
            problems.append(f"{path.relative_to(ROOT)}: 非法 JSON ({error})")
            continue
        name = str(data.get("name") or "").strip()
        hosts = data.get("hosts")
        if not name:
            problems.append(f"{path.relative_to(ROOT)}: 缺少 name")
            continue
        if name in names:
            problems.append(f"{name}: 重复（{names[name]} 与 {path.relative_to(ROOT)}）")
        names[name] = str(path.relative_to(ROOT))
        if not isinstance(hosts, list) or not hosts:
            problems.append(f"{name}: hosts 为空")
        body = data.get("protocolBody") or {}
        version = body.get("protocol") or body.get("protocolVersion")
        if version is not None and version != EXPECTED["protocol"]:
            problems.append(f"{name}: protocolBody 版本 {version!r} != {EXPECTED['protocol']}")
        if data.get("format") not in (None, EXPECTED["adapter_format"]):
            problems.append(f"{name}: format {data.get('format')!r} != {EXPECTED['adapter_format']}")
        rows.append({
            "name": name,
            "hosts": hosts if isinstance(hosts, list) else [],
            "notes": str(data.get("notes") or ""),
            "ops": data.get("opsVersion") is not None,
            "path": str(path.relative_to(ROOT)),
        })
    return rows


def check_versions(problems):
    doc = PROTOCOL_DOC.read_text(encoding="utf-8")
    if f"**版本**：{EXPECTED['protocol']}" not in doc:
        problems.append("docs/DPP-PROTOCOL.md 的版本行与映射不一致")
    schema = json.loads(SCHEMA.read_text(encoding="utf-8"))
    if EXPECTED["schema_title_fragment"] not in str(schema.get("title") or ""):
        problems.append("docs/dpp-schema.json 的 title 未声明 desire/1")
    page = SPEC_PAGE.read_text(encoding="utf-8")
    if EXPECTED["spec_page"] not in page:
        problems.append(f"website/dpp/spec.html 未声明规范 {EXPECTED['spec_page']}")
    sdk = json.loads(SDK_PACKAGE.read_text(encoding="utf-8"))
    if sdk.get("version") != EXPECTED["sdk"]:
        problems.append(f"packages/dpp-sdk 版本 {sdk.get('version')!r} != {EXPECTED['sdk']}")


def main() -> int:
    problems = []
    rows = load_adapters(problems)
    check_versions(problems)
    if "--check-gallery" in sys.argv:
        result = subprocess.run(
            [sys.executable, str(ROOT / "tools/gen-dpp-gallery.py"), "--check"],
            capture_output=True, text=True)
        if result.returncode != 0:
            problems.append(result.stdout.strip() or "画廊与源不一致")
    if problems:
        for problem in problems:
            print(f"  - {problem}")
        return fail(f"DPP 一致性：{len(problems)} 个问题")
    print(f"DPP 一致性：{len(rows)} 个适配包，版本映射 {EXPECTED}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
