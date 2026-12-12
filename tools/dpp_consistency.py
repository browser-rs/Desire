#!/usr/bin/env python3
"""DPP 一致性闸（v0.9.4 可选轨道 ⑩）。

检查六件事：
1. `docs/dpp-adapters/**/*.json` 全部可解析、name 唯一、hosts 非空、
   protocolBody 的版本标识是 `desire/1`（缺省视为声明旧字段的合法包）；
2. spec / schema / SDK / 网站规范页的版本是**显式映射**（不同轴，不做相等断言）；
3. 生成式适配器画廊与源一致（`--check-gallery`，CI 用）；
4. `docs/dpp-schema.json` 覆盖 `DesireProtocol` 的全部存储字段；
5. 步骤/档案清单单一来源：schema 枚举 == `DPPStepCatalog`（校验器也从 schema 读）；
6. SDK 三份产物（dist / website / app bundle）字节一致，且源码含 undo 校验。

用法：
  python3 tools/dpp_consistency.py              # 校验
  python3 tools/dpp_consistency.py --check-gallery
"""
import json
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
ADAPTERS = ROOT / "docs/dpp-adapters"
SCHEMA = ROOT / "docs/dpp-schema.json"
PROTOCOL_DOC = ROOT / "docs/DPP-PROTOCOL.md"
SPEC_PAGE = ROOT / "website/dpp/spec.html"
SDK_PACKAGE = ROOT / "packages/dpp-sdk/package.json"
GALLERY = ROOT / "website/dpp/adapters/index.html"
PROTOCOL_SWIFT = ROOT / "apps/macos/Desire/Features/Agent/PageProtocol/DesireProtocol.swift"
STEP_CATALOG = ROOT / "apps/macos/Desire/Features/Agent/PageProtocol/DPPStepCatalog.swift"
VALIDATE_TOOL = ROOT / "tools/dpp-validate.py"
SDK_SOURCE = ROOT / "packages/dpp-sdk/src/core.js"
SDK_ARTIFACTS = [
    ROOT / "packages/dpp-sdk/dist/desire-sdk.js",
    ROOT / "website/desire-sdk.js",
    ROOT / "apps/macos/Desire/UserScripts/desire-sdk.js",
]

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


def schema_document():
    return json.loads(SCHEMA.read_text(encoding="utf-8"))


def schema_enum(schema, *path):
    node = schema
    for key in path:
        node = node[key]
    return set(node)


def check_schema_fields(problems):
    """schema.properties 必须覆盖 DesireProtocol 的所有存储字段。"""
    schema = schema_document()
    props = schema.get("properties") or {}
    swift = PROTOCOL_SWIFT.read_text(encoding="utf-8")
    start = swift.find("nonisolated struct DesireProtocol:")
    if start < 0:
        problems.append("DesireProtocol.swift 找不到 struct 定义")
        return
    root = swift[start:]
    nested = root.find("\n    nonisolated struct ", len("nonisolated struct DesireProtocol:"))
    if nested > 0:
        root = root[:nested]
    names = []
    for line in root.splitlines():
        match = re.match(r"    var ([A-Za-z_][A-Za-z0-9_]*)\s*:", line)
        if match and "{" not in line:
            names.append(match.group(1))
    mapping = {
        "protocolVersion": ("protocol",),
        "pageType": ("page", "type"),
        "contentMain": ("content", "main"),
        "sections": ("content", "sections"),
        "ignore": ("content", "ignore"),
    }
    for name in names:
        path = mapping.get(name, (name,))
        node = schema
        covered = True
        for key in path:
            child = node.get("properties") or {}
            if key not in child:
                covered = False
                break
            node = child[key]
        if not covered:
            problems.append(f"dpp-schema.json 缺 DesireProtocol 字段 {name}")


def check_catalog_single_source(problems):
    """"schema 枚举 == Swift 清单；校验器不得再硬编码一份。"""
    schema = schema_document()
    run_ops = schema_enum(schema, "properties", "actions", "items", "properties",
                          "run", "items", "propertyNames", "enum")
    profiles = schema_enum(schema, "properties", "profile", "enum")
    catalog = STEP_CATALOG.read_text(encoding="utf-8")

    def swift_list(name):
        match = re.search(r"static let " + name + r": \[String\] = \[(.*?)\]",
                          catalog, re.S)
        return re.findall(r'"([^"]+)"', match.group(1)) if match else []

    forward = swift_list("forwardOps")
    if not forward:
        problems.append("DPPStepCatalog.forwardOps 未找到")
    elif set(forward) != run_ops:
        problems.append(f"步骤清单漂移：schema {sorted(run_ops)} vs Swift {sorted(forward)}")
    declared_profiles = swift_list("profiles")
    if not declared_profiles:
        problems.append("DPPStepCatalog.profiles 未找到")
    elif set(declared_profiles) != profiles:
        problems.append(f"档案清单漂移：schema {sorted(profiles)} vs Swift {sorted(declared_profiles)}")
    validate = VALIDATE_TOOL.read_text(encoding="utf-8")
    if "KNOWN_OPS = {" in validate or "KNOWN_PROFILES = {" in validate:
        problems.append("dpp-validate.py 仍硬编码步骤/档案清单（应由 schema 驱动）")


def check_sdk_alignment(problems):
    """构建产物三份字节一致，源码含 undo 与 checkout 校验（防止 build.sh 倒退）。"""
    if not SDK_SOURCE.exists():
        problems.append("packages/dpp-sdk/src/core.js 不存在")
        return
    source = SDK_SOURCE.read_text(encoding="utf-8")
    for marker in ["declares undo", "checkout orderSummary is missing"]:
        if marker not in source:
            problems.append(f"SDK 源码缺校验标记 {marker!r}（构建会把线上 SDK 倒退）")
    payloads = []
    for artifact in SDK_ARTIFACTS:
        if not artifact.exists():
            problems.append(f"SDK 产物缺失：{artifact.relative_to(ROOT)}")
            return
        data = artifact.read_bytes()
        payloads.append(data)
        if b"declares undo" not in data:
            problems.append(f"{artifact.relative_to(ROOT)} 缺 undo 校验（未同步源码）")
    if len(set(payloads)) != 1:
        problems.append("SDK 三份产物不一致（dist / website / app bundle）")


def main() -> int:
    problems = []
    rows = load_adapters(problems)
    check_versions(problems)
    check_schema_fields(problems)
    check_catalog_single_source(problems)
    check_sdk_alignment(problems)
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
    print(f"DPP 一致性：{len(rows)} 个适配包，schema/步骤/档案/SDK 对账通过，"
          f"版本映射 {EXPECTED}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
