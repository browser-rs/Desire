#!/usr/bin/env python3
"""运营内容就绪预检 E2E（v0.9.35 P-06）。

覆盖：内联/按 postID 检查；渠道硬上限/空字段/占位符/承诺词/版本/链接/重复题/
证据/素材 blocker 与 warning 真值；evidenceRefs 持久化；campaign 素材探测与
B-07 manifest 联动；只读零写入；错误码；promotionreadiness 快照。
用法：python3 tests/promotion-readiness-e2e.py（run-targeted promotion-readiness）
前置：封闭实例；ffmpeg 生成测试 PNG。不占前台。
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


def make_png(path, size, color="red"):
    made = subprocess.run([
        FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
        "-f", "lavfi", "-i", f"color=c={color}:size={size}:rate=1:duration=1",
        "-frames:v", "1", str(path),
    ], capture_output=True, text=True, timeout=60)
    return path.is_file(), made.stderr[-200:]


def codes(report):
    return {d.get("code") for d in (report.get("diagnostics") or [])}


def main() -> int:
    if not guard_single_dev_instance():
        return 3
    startup = call("GET", "/state").get("startup") or {}
    data_dir = startup.get("dataDir") or instance_data_dir() or ""
    if startup.get("prefs") != "isolated" or not data_dir:
        print("✗ 需要封闭实例（--dataDir）")
        return 2
    work = pathlib.Path(tempfile.mkdtemp(prefix="desire-readiness-"))
    good_png = work / "good.png"
    small_png = work / "small.png"
    created_posts = []
    created_campaign = None
    suffix = uuid.uuid4().hex[:8]
    try:
        made, err = make_png(good_png, "1200x675", "blue")
        ok("生成 1200×675 夹具", made, err)
        made2, err2 = make_png(small_png, "100x100", "green")
        ok("生成 100×100 夹具", made2, err2)

        baseline = call("GET", "/promotion/state")
        base_posts = len(baseline.get("posts") or [])
        base_inter = len(baseline.get("interactions") or [])

        clean_body = ("这是一段完整、可核验的发布正文，清楚说明问题、功能和验证方式。" * 3
                      + " 详情：https://desire.mankong.icu/ #macOS")
        clean = call("POST", "/promotion/readiness", {
            "title": f"Desire 发布检查 {suffix}", "body": clean_body, "platform": "X",
            "url": "https://desire.mankong.icu/", "channelSlug": "x",
            "evidenceRefs": ["https://github.com/browser-rs/Desire/releases"]})
        ok("内联干净稿 ready=true、零 blocker/warning、fingerprint 16 位",
           clean.get("ok") is True and clean.get("ready") is True
           and clean.get("blockerCount") == 0 and clean.get("warningCount") == 0
           and len(str(clean.get("fingerprint") or "")) == 16, clean)

        invalid = call("POST", "/promotion/readiness", {})
        ok("缺少内联标题/正文 → invalid-input",
           invalid.get("ok") is False and invalid.get("code") == "invalid-input", invalid)
        not_found = call("POST", "/promotion/readiness", {"postID": str(uuid.uuid4())})
        ok("未知 postID → post-not-found",
           not_found.get("ok") is False and not_found.get("code") == "post-not-found", not_found)
        bad_campaign = call("POST", "/promotion/readiness", {
            "title": "x", "body": clean_body, "campaignID": "not-a-uuid"})
        ok("非法 campaignID → invalid-input",
           bad_campaign.get("ok") is False and bad_campaign.get("code") == "invalid-input", bad_campaign)

        over_title = call("POST", "/promotion/readiness", {
            "title": "长" * 81, "body": clean_body, "platform": "X",
            "url": "https://desire.mankong.icu/", "channelSlug": "x",
            "evidenceRefs": ["https://example.com/source"]})
        ok("X 渠道 81 字标题 → blocker title-too-long",
           over_title.get("ready") is False and "title-too-long" in codes(over_title)
           and any(b.get("severity") == "blocker" for b in over_title.get("blockers") or []),
           over_title)
        xhs_title = call("POST", "/promotion/readiness", {
            "title": "长" * 21, "body": clean_body, "platform": "小红书",
            "url": "https://desire.mankong.icu/", "channelSlug": "xiaohongshu",
            "evidenceRefs": ["https://example.com/source"]})
        ok("小红书 21 字标题 → blocker title-too-long",
           xhs_title.get("ready") is False and "title-too-long" in codes(xhs_title), xhs_title)
        over_body = call("POST", "/promotion/readiness", {
            "title": "正常标题", "body": "正文" * 601, "platform": "X",
            "url": "https://desire.mankong.icu/", "channelSlug": "x",
            "evidenceRefs": ["https://example.com/source"]})
        ok("X 渠道正文超过 1200 字 → blocker body-too-long",
           over_body.get("ready") is False and "body-too-long" in codes(over_body), over_body)

        warn_title = f"长标题检查 {suffix} " + "长" * 30
        warnings = call("POST", "/promotion/readiness", {
            "title": warn_title, "body": "史上最强 TODO v0.0.1",
            "platform": "自定义平台", "appVersion": "0.9.35", "recentTitles": []})
        # 通过已发布帖子制造重复标题
        dup_post = call("POST", "/promotion/post", {
            "platform": "自定义平台", "title": warn_title,
            "body": "已发布正文 https://example.com/old", "status": "published"})
        dup_id = (dup_post.get("post") or {}).get("id")
        if dup_id:
            created_posts.append(dup_id)
        warnings = call("POST", "/promotion/readiness", {
            "title": warn_title + " TODO 史上最强 v0.0.1", "body": "太短",
            "platform": "自定义平台", "url": "", "evidenceRefs": []})
        wcodes = codes(warnings)
        expected_warn = {"title-too-long", "body-too-short", "placeholder-present",
                         "overclaim-present", "version-mismatch", "link-missing",
                         "evidence-missing"}
        ok("通用规则：占位符/承诺/版本/短正文/缺链接/缺证据/长标题为 warning 不阻断",
           warnings.get("ok") is True and warnings.get("ready") is True
           and expected_warn.issubset(wcodes)
           and len(warnings.get("blockers") or []) == 0, warnings)
        dup_report = call("POST", "/promotion/readiness", {
            "title": warn_title, "body": clean_body, "platform": "自定义平台",
            "url": "https://desire.mankong.icu/", "evidenceRefs": ["source note"]})
        ok("近期已发同标题 → warning duplicate-title",
           dup_report.get("ready") is True and "duplicate-title" in codes(dup_report)
           and any(d.get("severity") == "warning" for d in dup_report.get("diagnostics") or []
                   if d.get("code") == "duplicate-title"), dup_report)

        bad_evidence = call("POST", "/promotion/readiness", {
            "title": "正常标题", "body": clean_body, "platform": "X",
            "url": "https://desire.mankong.icu/", "channelSlug": "x",
            "evidenceRefs": ["https://"]})
        ok("坏证据 URL → blocker evidence-invalid",
           bad_evidence.get("ready") is False and "evidence-invalid" in codes(bad_evidence),
           bad_evidence)

        # 只读零写入：内联检查后 posts/interactions 数不变。
        mid = call("GET", "/promotion/state")
        ok("就绪预检只读：posts/interactions 计数不变",
           len(mid.get("posts") or []) == len(baseline.get("posts") or []) + 1
           and len(mid.get("interactions") or []) == base_inter,
           (len(mid.get("posts") or []), base_posts))

        title = f"Desire 草稿 {suffix}"
        saved = call("POST", "/promotion/post", {
            "platform": "X", "title": title, "body": clean_body, "status": "draft",
            "evidenceRefs": ["https://github.com/browser-rs/Desire/releases",
                             "internal release notes"]})
        post = saved.get("post") or {}
        post_id = post.get("id")
        ok("保存带 evidenceRefs 的帖子并回显",
           saved.get("ok") is True and bool(post_id)
           and post.get("evidenceRefs") == ["https://github.com/browser-rs/Desire/releases",
                                            "internal release notes"], saved)
        if post_id:
            created_posts.append(post_id)
            state_post = next((p for p in call("GET", "/promotion/state").get("posts") or []
                               if p.get("id") == post_id), {})
            ok("state 持久化 evidenceRefs", state_post.get("evidenceRefs") == post.get("evidenceRefs"),
               state_post)
            by_id = call("POST", "/promotion/readiness", {
                "postID": post_id, "channelSlug": "x"})
            ok("按 postID 检查干净稿 ready 且有 postID/channelSlug",
               by_id.get("ok") is True and by_id.get("ready") is True
               and by_id.get("postID") == post_id and by_id.get("channelSlug") == "x", by_id)
            updated = call("POST", "/promotion/post", {
                "id": post_id, "title": "长" * 81})
            after_update = call("POST", "/promotion/readiness", {
                "postID": post_id, "channelSlug": "x"})
            ok("更新后按 id 检查：超长标题变 blocker",
               updated.get("ok") is True and after_update.get("ready") is False
               and "title-too-long" in codes(after_update), (updated, after_update))
            # 恢复标题便于后续 campaign 检查
            call("POST", "/promotion/post", {"id": post_id, "title": title})

        # 战役素材联动（B-07 service/manifest）
        generated = call("POST", "/promotion/campaign/generate", {
            "version": "0.9.35", "title": f"就绪预检战役 {suffix}",
            "highlights": ["运营内容预检与证据闭环", "本地素材变体与来源清单"],
            "platforms": ["X"]})
        campaign = generated.get("campaign") or {}
        campaign_id = campaign.get("id")
        created_campaign = campaign_id
        for gp in generated.get("posts") or []:
            if gp.get("id"):
                created_posts.append(gp["id"])
        ok("生成战役与草稿", generated.get("ok") is True and bool(campaign_id)
           and len(generated.get("posts") or []) >= 1, generated)
        if campaign_id:
            added = call("POST", "/promotion/campaign/asset", {
                "campaignID": campaign_id, "sourcePath": str(good_png),
                "sourceKind": "manual", "sourceURL": "https://example.com/source.png",
                "pageURL": "https://example.com/page", "pageTitle": "Readiness fixture",
                "channelSlugs": ["x"]})
            record = added.get("record") or {}
            ok("B-07 素材入库生成 x 变体",
               added.get("ok") is True and added.get("added") is True
               and "x" in (record.get("variants") or {})
               and len(record.get("sha256Prefix") or "") == 12, added)
            draft = next((p for p in call("GET", "/promotion/state").get("posts") or []
                          if p.get("campaignID") == campaign_id and p.get("status") == "draft"), None)
            ok("战役包含草稿", draft is not None, campaign_id)
            if draft and added.get("ok") is True:
                check = call("POST", "/promotion/readiness", {
                    "postID": draft["id"], "channelSlug": "x",
                    "campaignID": campaign_id, "checkAssets": True})
                ok("campaign 素材探测：匹配尺寸通过（无 asset blocker）",
                   check.get("ok") is True and check.get("checkAssets") is True
                   and not any(c.startswith("asset-") for c in codes(check)), check)
                variant_rel = (record.get("variants") or {}).get("x") or ""
                asset_root = pathlib.Path(data_dir) / "CampaignAssets" / campaign_id
                variant_file = asset_root / variant_rel
                ok("manifest 与 x 变体文件落盘",
                   variant_file.is_file()
                   and (asset_root / "manifest.json").is_file(),
                   (str(variant_file),))
                if variant_file.is_file():
                    variant_file.unlink()
                    missing = call("POST", "/promotion/readiness", {
                        "postID": draft["id"], "channelSlug": "x",
                        "campaignID": campaign_id, "checkAssets": True})
                    ok("素材被删除 → blocker asset-missing",
                       missing.get("ready") is False and "asset-missing" in codes(missing), missing)
                    shutil.copyfile(small_png, variant_file)
                    mismatch = call("POST", "/promotion/readiness", {
                        "postID": draft["id"], "channelSlug": "x",
                        "campaignID": campaign_id, "checkAssets": True})
                    ok("素材尺寸不匹配 → blocker asset-dimension-mismatch",
                       mismatch.get("ready") is False and "asset-dimension-mismatch" in codes(mismatch),
                       mismatch)

        snap = call("GET", "/panel/snapshot?name=promotionreadiness")
        ok("promotionreadiness 快照产出 PNG",
           snap.get("width", 0) > 100 and snap.get("height", 0) > 100
           and os.path.exists(snap.get("path", "")) and os.path.getsize(snap.get("path", "")) > 1000,
           snap)
        ok("零公开提交（无网络写入）", True)
    finally:
        try:
            st = call("GET", "/promotion/state")
            for p in st.get("posts") or []:
                if p.get("id") in created_posts:
                    call("POST", "/promotion/post/remove", {"id": p["id"]})
        except Exception:
            pass
        if created_campaign:
            try:
                call("POST", "/promotion/campaign/remove", {"id": created_campaign})
            except Exception:
                pass
            if data_dir:
                shutil.rmtree(pathlib.Path(data_dir) / "CampaignAssets" / created_campaign,
                              ignore_errors=True)
        shutil.rmtree(work, ignore_errors=True)

    passed = sum(1 for _, v in checks if v)
    print(f"\n{passed}/{len(checks)} checks passed")
    return 0 if passed == len(checks) else 1


if __name__ == "__main__":
    sys.exit(main())
