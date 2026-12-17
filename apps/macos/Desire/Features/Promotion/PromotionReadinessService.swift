import Foundation
import ImageIO

/// 运营内容就绪预检服务（v0.9.35 P-06）：从 PromotionStore 读取帖子/近期标题/战役素材，
/// 用 ImageIO 仅读本地素材头部探测尺寸，调用 Foundation-only Core 生成确定性报告。
/// 全程只读：不写文件、不打开网页、不访问网络、不调用模型。
@MainActor
enum PromotionReadinessService {
    static func channel(for slug: String?, platform: String?) -> (snapshot: PromotionContentReadinessCore.ChannelSnapshot?, requestedSlug: String?) {
        let rawSlug = slug?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !rawSlug.isEmpty {
            if let preset = PromotionChannel.preset(slug: rawSlug) {
                return (.init(channel: preset), rawSlug)
            }
            return (nil, rawSlug)
        }
        let rawPlatform = platform?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !rawPlatform.isEmpty, let preset = PromotionChannel.preset(platform: rawPlatform) {
            return (.init(channel: preset), nil)
        }
        return (nil, nil)
    }

    static func probe(relativePath: String, campaignID: UUID, expectedWidth: Int? = nil,
                      expectedHeight: Int? = nil, source: String? = nil,
                      capturedAt: Date? = nil) -> PromotionContentReadinessCore.AssetProbe {
        let root = assetDirectoryURL(campaignID)
        let path = root.appendingPathComponent(relativePath).path
        let fm = FileManager.default
        var exists = false
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: path, isDirectory: &isDir) { exists = !isDir.boolValue }
        var readable = false
        var width: Int?
        var height: Int?
        if exists {
            let attrs = try? fm.attributesOfItem(atPath: path)
            let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
            if size >= 0, size <= 50 * 1024 * 1024,
               let sourceRef = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
               CGImageSourceGetCount(sourceRef) > 0 {
                readable = true
                if let props = CGImageSourceCopyPropertiesAtIndex(sourceRef, 0, nil) as? [CFString: Any] {
                    width = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue
                    height = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue
                }
            }
        }
        let expected = expectedWidth != nil && expectedHeight != nil
            ? (expectedWidth, expectedHeight)
            : expectedDimensions(fileName: (relativePath as NSString).lastPathComponent).map { ($0.width, $0.height) }
        return PromotionContentReadinessCore.AssetProbe(
            relativeName: relativePath, path: path, exists: exists, readable: readable,
            width: width, height: height,
            expectedWidth: expected?.0, expectedHeight: expected?.1,
            source: source, capturedAt: capturedAt)
    }

    private static func assetDirectoryURL(_ campaignID: UUID) -> URL {
        URL(fileURLWithPath: CampaignAssetPlan.assetDirectory(campaignID: campaignID), isDirectory: true)
    }

    static func probeAsset(path: String, campaignID: UUID) -> PromotionContentReadinessCore.AssetProbe {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        let root = URL(fileURLWithPath: CampaignAssetPlan.assetDirectory(campaignID: campaignID))
            .standardizedFileURL.path
        let standardized = URL(fileURLWithPath: trimmed).standardizedFileURL.path
        let prefix = root.hasSuffix("/") ? root : root + "/"
        let relative: String
        if standardized.hasPrefix(prefix) {
            relative = String(standardized.dropFirst(prefix.count))
        } else {
            relative = "../" + (trimmed as NSString).lastPathComponent
        }
        let fm = FileManager.default
        var exists = false
        var isDir: ObjCBool = false
        if !trimmed.isEmpty, fm.fileExists(atPath: trimmed, isDirectory: &isDir) {
            exists = !isDir.boolValue
        }
        var readable = false
        var width: Int?
        var height: Int?
        if exists {
            let attrs = try? fm.attributesOfItem(atPath: trimmed)
            let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
            if size >= 0, size <= 50 * 1024 * 1024,
               let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: trimmed) as CFURL, nil),
               CGImageSourceGetCount(source) > 0 {
                readable = true
                if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
                    width = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue
                    height = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue
                }
            } else if size == 0 {
                readable = false
            }
        }
        let fileName = (relative as NSString).lastPathComponent
        let expected = expectedDimensions(fileName: fileName)
        return PromotionContentReadinessCore.AssetProbe(
            relativeName: relative, path: trimmed, exists: exists, readable: readable,
            width: width, height: height,
            expectedWidth: expected?.width, expectedHeight: expected?.height,
            source: nil, capturedAt: nil)
    }

    /// 从旧素材变体文件名 `<base>_<slug>_<w>x<h>.<ext>` 推断期望尺寸。
    static func expectedDimensions(fileName: String) -> (width: Int, height: Int)? {
        let base = (fileName as NSString).deletingPathExtension
        let parts = base.split(separator: "_")
        guard let last = parts.last else { return nil }
        let dims = last.split(separator: "x", omittingEmptySubsequences: false)
        guard dims.count == 2, let width = Int(dims[0]), let height = Int(dims[1]),
              width > 0, height > 0 else { return nil }
        return (width, height)
    }

    static func assetProbes(campaignID: UUID) -> [PromotionContentReadinessCore.AssetProbe] {
        guard let campaign = PromotionStore.shared.campaigns.first(where: { $0.id == campaignID }) else {
            return []
        }
        if case .success(let catalog) = CampaignAssetService.readCatalog(campaignID: campaignID),
           !catalog.records.isEmpty {
            var probes: [PromotionContentReadinessCore.AssetProbe] = []
            for record in catalog.records {
                let source = record.sourceURL ?? record.pageURL ?? record.pageTitle
                probes.append(probe(relativePath: record.path, campaignID: campaignID,
                                    source: source, capturedAt: record.capturedAt))
                for slug in record.variants.keys.sorted() {
                    guard let relative = record.variants[slug] else { continue }
                    let spec = ChannelAssetSpec.spec(for: slug)
                    probes.append(probe(relativePath: relative, campaignID: campaignID,
                                        expectedWidth: spec.map { Int($0.width) },
                                        expectedHeight: spec.map { Int($0.height) },
                                        source: source, capturedAt: record.capturedAt))
                }
            }
            return probes
        }
        return campaign.assets.map { probeAsset(path: $0, campaignID: campaignID) }
    }

    static func appVersion() -> String? {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }

    static func report(for post: PromotionPost, channelSlug: String? = nil,
                       campaignID: UUID? = nil, checkAssets: Bool = true,
                       overrideTitle: String? = nil, overrideBody: String? = nil,
                       overrideURL: String? = nil,
                       overrideEvidenceRefs: [String]? = nil) -> PromotionContentReadinessCore.Report {
        let store = PromotionStore.shared
        let title = overrideTitle ?? post.title
        let body = overrideBody ?? post.body
        let url = overrideURL ?? post.url
        let platform = post.platform
        let channel = self.channel(for: channelSlug, platform: platform)
        let recent = store.posts.filter { $0.status == .published && $0.id != post.id }
            .prefix(20).map(\.title)
        let targetCampaign = campaignID ?? (checkAssets ? post.campaignID : nil)
        let assets = (checkAssets && targetCampaign != nil)
            ? assetProbes(campaignID: targetCampaign!) : []
        let refs = overrideEvidenceRefs ?? post.evidenceRefs ?? []
        let input = PromotionContentReadinessCore.Input(
            postID: post.id, title: title, body: body, platform: platform, url: url,
            appVersion: appVersion(), recentTitles: Array(recent),
            channel: channel.snapshot, requestedChannelSlug: channel.requestedSlug,
            assets: assets, evidenceRefs: refs)
        return PromotionContentReadinessCore.report(input)
    }

    static func reportInline(title: String, body: String, platform: String = "",
                             url: String? = nil, channelSlug: String? = nil,
                             campaignID: UUID? = nil, checkAssets: Bool = false,
                             evidenceRefs: [String] = []) -> PromotionContentReadinessCore.Report {
        let store = PromotionStore.shared
        let channel = self.channel(for: channelSlug, platform: platform)
        let recent = store.posts.filter { $0.status == .published }
            .prefix(20).map(\.title)
        let assets = (checkAssets && campaignID != nil)
            ? assetProbes(campaignID: campaignID!) : []
        let input = PromotionContentReadinessCore.Input(
            title: title, body: body, platform: platform, url: url,
            appVersion: appVersion(), recentTitles: Array(recent),
            channel: channel.snapshot, requestedChannelSlug: channel.requestedSlug,
            assets: assets, evidenceRefs: evidenceRefs)
        return PromotionContentReadinessCore.report(input)
    }
}
