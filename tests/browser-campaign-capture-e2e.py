#!/usr/bin/env python3
"""页面图片 → 运营战役素材 + 来源清单 E2E（v0.9.35 B-07）。

覆盖：右键菜单动态 Add to Campaign 子菜单条目；本地图片入库（复制/渠道变体/
manifest/.bak/来源元数据/哈希/尺寸）；追加不覆盖旧 assets；重复素材去重；损坏
manifest 报错且不覆盖、旧 assets 仍可读；非法/目录/符号链接拒绝；快照 campaignassets。
用法：python3 tests/browser-campaign-capture-e2e.py（run-targeted browser-campaign-capture）
前置：封闭实例；ffmpeg 生成测试 PNG。不占前台、不联网。
"""
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import guard_single_dev_instance, instance_data_dir  # noqa: E402

BASE = "http://127.0.0.1:8799"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
checks = []


def ok(label, cond, detail=""):
    checks.append((label, bool(cond)))
    print(("✓ " if cond else "✗ ") + label
          + ("" if cond or not detail else f" — {str(detail)[:360]}"), flush=True)


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data else {})
    try:
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def make_png(path, size, color):
    made = subprocess.run([
        FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
        "-f", "lavfi", "-i", f"color=c={color}:size={size}:rate=1:duration=1",
        "-frames:v", "1", str(path),
    ], capture_output=True, text=True, timeout=60)
    return path.is_file(), made.stderr[-200:]


def png_size(path):
    out = subprocess.run(["sips", "-g", "pixelWidth", "-g", "pixelHeight", str(path)],
                         capture_output=True, text=True, timeout=30).stdout
    vals = {}
    for line in out.splitlines():
        if "pixelWidth:" in line:
            vals["w"] = int(line.split(":")[1].strip())
        if "pixelHeight:" in line:
            vals["h"] = int(line.split(":")[1].strip())
    return (vals.get("w", 0), vals.get("h", 0))


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    data_dir = startup.get("dataDir") or instance_data_dir() or ""
    if startup.get("prefs") != "isolated" or not data_dir:
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-campaign-asset-"))
    png1 = work / "hero.png"
    png2 = work / "promo.png"
    link = work / "hero-link.png"
    created_posts = []
    campaign_id = None
    suffix = uuid.uuid4().hex[:8]
    try:
        made, err = make_png(png1, "120x90", "blue")
        ok("生成 120×90 夹具", made, err)
        made2, err2 = make_png(png2, "200x120", "green")
        ok("生成 200×120 夹具", made2, err2)
        link.symlink_to(png1)

        before_campaigns = call("GET", "/promotion/campaigns").get("campaigns") or []
        entries_before = call("GET", "/contextmenu/entries?imageUrl="
                              + urllib.parse.quote("https://example.com/a.png", safe=""))
        if not before_campaigns:
            ok("无战役时右键图片菜单不显示 Add to Campaign",
               "image.addToCampaign" not in (entries_before.get("ids") or []),
               entries_before)

        generated = call("POST", "/promotion/campaign/generate", {
            "version": "0.9.35", "title": f"素材清单战役 {suffix}",
            "highlights": ["页面图片一键进入战役素材库", "来源与渠道变体可追溯"],
            "platforms": ["X", "小红书"]})
        campaign = generated.get("campaign") or {}
        campaign_id = campaign.get("id")
        for p in generated.get("posts") or []:
            if p.get("id"):
                created_posts.append(p["id"])
        ok("创建战役用于素材", generated.get("ok") is True and bool(campaign_id), generated)
        if not campaign_id:
            return 1

        entries_after = call("GET", "/contextmenu/entries?imageUrl="
                             + urllib.parse.quote("https://example.com/hero.png", safe=""))
        cid_key = "image.addToCampaign"
        ok("有战役后图片右键菜单含 Add to Campaign 条目及文案",
           cid_key in (entries_after.get("ids") or [])
           and bool((entries_after.get("titles") or {}).get(cid_key))
           and (entries_after.get("titles") or {}).get(cid_key) != cid_key,
           entries_after)

        source_url = "https://example.com/hero.png"
        page_url = "https://example.com/blog/release"
        added = call("POST", "/promotion/campaign/asset", {
            "campaignID": campaign_id, "sourcePath": str(png1),
            "sourceKind": "manual", "sourceURL": source_url, "pageURL": page_url,
            "pageTitle": "Release preview", "licenseNote": "internal-fixture",
            "channelSlugs": ["x", "xiaohongshu"]})
        record = added.get("record") or {}
        variants = record.get("variants") or {}
        asset_paths = added.get("assetPaths") or []
        root = pathlib.Path(data_dir) / "CampaignAssets" / campaign_id
        ok("素材入库：added=true、来源/尺寸/字节数/哈希前缀记录",
           added.get("ok") is True and added.get("added") is True
           and record.get("sourceKind") == "manual"
           and record.get("sourceURL") == source_url and record.get("pageURL") == page_url
           and record.get("pageTitle") == "Release preview"
           and record.get("width") == 120 and record.get("height") == 90
           and len(record.get("sha256Prefix") or "") == 12
           and (record.get("path") or "").endswith(".png")
           and not (record.get("path") or "").startswith("/"), added)
        ok("生成 x 与小红书渠道变体且映射为相对路径",
           set(variants.keys()) == {"x", "xiaohongshu"}
           and all(not v.startswith("/") and ".." not in v for v in variants.values()),
           variants)
        variant_files = {slug: root / rel for slug, rel in variants.items()}
        ok("变体文件存在且尺寸正确（1200×675 / 1080×1440）",
           variant_files.get("x", pathlib.Path("/none")).is_file()
           and variant_files.get("xiaohongshu", pathlib.Path("/none")).is_file()
           and png_size(variant_files.get("x")) == (1200, 675)
           and png_size(variant_files.get("xiaohongshu")) == (1080, 1440),
           {k: png_size(v) for k, v in variant_files.items()})
        ok("manifest.json 落盘且 schema=campaign-assets/1",
           (root / "manifest.json").is_file()
           and json.loads((root / "manifest.json").read_text()).get("schema") == "campaign-assets/1",
           root)
        state_campaign = next((c for c in call("GET", "/promotion/campaigns").get("campaigns") or []
                               if c.get("id") == campaign_id), {})
        ok("campaign.assets 追加新路径（含源文件与变体）",
           all(p in (state_campaign.get("assets") or []) for p in asset_paths)
           and len(asset_paths) == 3, (state_campaign.get("assets"), asset_paths))

        duplicate = call("POST", "/promotion/campaign/asset", {
            "campaignID": campaign_id, "sourcePath": str(png1),
            "sourceKind": "manual", "sourceURL": source_url,
            "channelSlugs": ["x", "xiaohongshu"]})
        ok("同 sha256+sourceURL 重复入库不追加新记录",
           duplicate.get("ok") is True and duplicate.get("added") is False
           and (duplicate.get("record") or {}).get("id") == record.get("id")
           and len(json.loads((root / "manifest.json").read_text()).get("records") or []) == 1,
           duplicate)

        added2 = call("POST", "/promotion/campaign/asset", {
            "campaignID": campaign_id, "sourcePath": str(png2),
            "sourceKind": "agent-tool", "sourceURL": "https://example.com/promo.png",
            "channelSlugs": ["x"]})
        record2 = added2.get("record") or {}
        manifest_data = json.loads((root / "manifest.json").read_text())
        ok("第二次入库生成 .bak、保留旧记录并追加新记录",
           added2.get("ok") is True and added2.get("added") is True
           and len(manifest_data.get("records") or []) == 2
           and (root / "manifest.json.bak").is_file()
           and record2.get("sourceKind") == "agent-tool", added2)
        state_campaign = next((c for c in call("GET", "/promotion/campaigns").get("campaigns") or []
                               if c.get("id") == campaign_id), {})
        ok("新写入不覆盖旧 assets 路径",
           all(p in (state_campaign.get("assets") or []) for p in asset_paths + (added2.get("assetPaths") or [])),
           state_campaign.get("assets"))

        listing = call("GET", "/promotion/campaign/assets?campaignID=" + campaign_id)
        listing_text = json.dumps(listing)
        listed = listing.get("records") or []
        ok("GET campaign assets 返回两条记录、相对路径/摘要，不含本地绝对路径",
           listing.get("ok") is True and listing.get("count") == 2
           and len(listed) == 2
           and all(not str(r.get("path", "")).startswith("/") for r in listed)
           and all(len(str(r.get("sha256Prefix") or "")) == 12 for r in listed)
           and "CampaignAssets" not in listing_text and str(data_dir) not in listing_text,
           listing)

        # 损坏 manifest：报错但不覆盖文件，旧 assets 仍以 legacy 视图可读。
        manifest_path = root / "manifest.json"
        saved_manifest = manifest_path.read_bytes()
        manifest_path.write_text("not json")
        corrupt = call("GET", "/promotion/campaign/assets?campaignID=" + campaign_id)
        legacy_rows = corrupt.get("records") or []
        ok("损坏 manifest → manifest-invalid 且不静默覆盖，legacy 记录可读且无伪造来源",
           corrupt.get("ok") is False and corrupt.get("code") == "manifest-invalid"
           and manifest_path.read_text() == "not json"
           and len(legacy_rows) >= 1
           and all(r.get("sourceKind") == "legacy" and "sourceURL" not in r for r in legacy_rows)
           and all(not str(r.get("path", "")).startswith("/") for r in legacy_rows),
           corrupt)
        blocked_add = call("POST", "/promotion/campaign/asset", {
            "campaignID": campaign_id, "sourcePath": str(png2),
            "sourceKind": "manual", "sourceURL": "https://example.com/third.png",
            "channelSlugs": ["x"]})
        ok("manifest 损坏时拒绝新写入且保留损坏文件",
           blocked_add.get("ok") is False and blocked_add.get("code") == "manifest-invalid"
           and manifest_path.read_text() == "not json", blocked_add)
        manifest_path.write_bytes(saved_manifest)
        restored = call("GET", "/promotion/campaign/assets?campaignID=" + campaign_id)
        ok("恢复 manifest 后读取恢复", restored.get("ok") is True and restored.get("count") == 2,
           restored)

        directory_add = call("POST", "/promotion/campaign/asset", {
            "campaignID": campaign_id, "sourcePath": str(work), "channelSlugs": ["x"]})
        ok("目录作为素材被拒绝", directory_add.get("ok") is False, directory_add)
        missing_add = call("POST", "/promotion/campaign/asset", {
            "campaignID": campaign_id, "sourcePath": str(work / "missing.png")})
        ok("不存在文件被拒绝", missing_add.get("ok") is False, missing_add)
        link_add = call("POST", "/promotion/campaign/asset", {
            "campaignID": campaign_id, "sourcePath": str(link), "channelSlugs": ["x"]})
        ok("符号链接源文件被拒绝（asset-unsafe-path）",
           link_add.get("ok") is False and link_add.get("code") == "asset-unsafe-path", link_add)
        invalid = call("POST", "/promotion/campaign/asset", {"campaignID": "bad", "sourcePath": str(png1)})
        ok("非法 campaignID → invalid-input",
           invalid.get("ok") is False and invalid.get("code") == "invalid-input", invalid)
        unknown = call("POST", "/promotion/campaign/asset", {
            "campaignID": str(uuid.uuid4()), "sourcePath": str(png1)})
        ok("不存在战役 → campaign-not-found",
           unknown.get("ok") is False and unknown.get("code") == "campaign-not-found", unknown)

        state = call("GET", "/promotion/state")
        ok("零自动发布：本测试未发布任何帖子",
           all(p.get("status") != "published" for p in state.get("posts") or []
               if p.get("id") in created_posts),
           [p.get("status") for p in state.get("posts") or [] if p.get("id") in created_posts])
        snap = call("GET", "/panel/snapshot?name=campaignassets")
        ok("campaignassets 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", "")) and os.path.getsize(snap.get("path", "")) > 1000,
           snap)
    finally:
        try:
            st = call("GET", "/promotion/state")
            for p in st.get("posts") or []:
                if p.get("id") in created_posts:
                    call("POST", "/promotion/post/remove", {"id": p["id"]})
        except Exception:
            pass
        if campaign_id:
            try:
                call("POST", "/promotion/campaign/remove", {"id": campaign_id})
            except Exception:
                pass
            if data_dir:
                shutil.rmtree(pathlib.Path(data_dir) / "CampaignAssets" / campaign_id,
                              ignore_errors=True)
        shutil.rmtree(work, ignore_errors=True)

    passed = sum(1 for _, v in checks if v)
    print(f"\n{passed}/{len(checks)} checks passed")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
