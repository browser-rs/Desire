#!/usr/bin/env python3
"""DPP 适配器画廊生成器（v0.9.4 可选轨道 ⑩）。

从 `docs/dpp-adapters/**/*.json` 生成 `website/dpp/adapters/index.html`：
名称 / hosts / 说明 / ops 标记 / GitHub raw 安装链接。生成物由 CI 的
`dpp_consistency.py --check-gallery` 校验，避免画廊与包源漂移。

用法：
  python3 tools/gen-dpp-gallery.py          # 写入
  python3 tools/gen-dpp-gallery.py --check  # 只校验
"""
import html
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
ADAPTERS = ROOT / "docs/dpp-adapters"
OUT = ROOT / "website/dpp/adapters/index.html"
RAW = "https://raw.githubusercontent.com/browser-rs/Desire/main/"
REPO = "https://github.com/browser-rs/Desire/blob/main/"


def esc(value: str) -> str:
    return html.escape(value, quote=True)


def rows():
    results = []
    for path in sorted(ADAPTERS.rglob("*.json")):
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except Exception:
            continue
        name = str(data.get("name") or "").strip()
        if not name:
            continue
        results.append({
            "name": name,
            "hosts": [str(h) for h in (data.get("hosts") or [])],
            "notes": str(data.get("notes") or ""),
            "ops": data.get("opsVersion") is not None,
            "rel": str(path.relative_to(ROOT)),
        })
    return results


def document(items) -> str:
    cards = []
    for item in items:
        hosts = " · ".join(esc(h) for h in item["hosts"])
        badge = "<span class='badge ops'>ops</span>" if item["ops"] else ""
        install = RAW + item["rel"]
        source = REPO + item["rel"]
        cards.append(f"""      <article class="card">
        <h2>{esc(item['name'])} {badge}</h2>
        <p class="hosts">{hosts}</p>
        <p class="notes">{esc(item['notes'])}</p>
        <p class="actions"><a href="{esc(install)}">Install (raw)</a>
        <a href="{esc(source)}">Source</a></p>
      </article>""")
    body = "\n".join(cards) if cards else "<p class='empty'>No adapters yet.</p>"
    return f"""<!DOCTYPE html>
<html lang="zh-Hans">
<head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>DPP Adapters — Desire</title>
<style>
 body {{ font-family: -apple-system, "PingFang SC", sans-serif; max-width: 880px;
        margin: 0 auto; padding: 32px 20px 64px; color: #211b13; background: #f6f1e7;
        line-height: 1.6; }}
 h1 {{ font-size: 26px; margin-bottom: 4px; }}
 .lede {{ color: #6b5f4d; margin-top: 0; }}
 .grid {{ display: grid; grid-template-columns: repeat(auto-fill, minmax(260px, 1fr));
          gap: 14px; margin-top: 22px; }}
 .card {{ background: #fffdf7; border: 1px solid #d8cfba; border-radius: 10px;
          padding: 14px 16px; }}
 .card h2 {{ font-size: 15px; margin: 0 0 2px; }}
 .hosts {{ font-size: 12px; color: #8a7f6f; margin: 0 0 8px; word-break: break-all; }}
 .notes {{ font-size: 13px; margin: 0 0 10px; }}
 .actions a {{ font-size: 12px; margin-right: 12px; color: #a23b2a; }}
 .badge {{ font-size: 10px; background: #eee7d7; border-radius: 4px; padding: 1px 5px;
           vertical-align: middle; }}
 .badge.ops {{ background: #f3d9a4; }}
 .empty {{ color: #8a7f6f; }}
 footer {{ margin-top: 28px; font-size: 12px; color: #8a7f6f; }}
</style>
</head><body>
<h1>DPP Adapters</h1>
<p class="lede">Declarative page-protocol packages for sites that don't expose DPP themselves.
Paste a raw link into Desire → Settings → AI → DPP → Third-party adapters to install.</p>
<div class="grid">
{body}
</div>
<footer>Generated from <a href="{REPO}docs/dpp-adapters">docs/dpp-adapters</a>
by <code>tools/gen-dpp-gallery.py</code>. Do not edit this page by hand.</footer>
</body></html>
"""


def main() -> int:
    generated = document(rows())
    if "--check" in sys.argv:
        current = OUT.read_text(encoding="utf-8") if OUT.exists() else ""
        if current != generated:
            print("✗ 画廊与 docs/dpp-adapters 不一致——跑 python3 tools/gen-dpp-gallery.py")
            return 1
        print("✓ 画廊与适配包源一致")
        return 0
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(generated, encoding="utf-8")
    print(f"✓ 已生成 {OUT.relative_to(ROOT)}（{len(rows())} 个适配包）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
