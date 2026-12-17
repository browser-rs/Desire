import AppKit
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 运营战役素材服务（v0.9.35 B-07）：唯一把本地/已下载图片复制进
/// `CampaignAssets/<campaignID>/`、生成渠道变体、写 manifest 并追加到
/// `PromotionCampaign.assets` 的入口。只处理本地文件，不联网。
@MainActor
enum CampaignAssetService {
    struct AddOutcome {
        let record: CampaignAssetCatalogCore.Record
        let added: Bool
        let assetPaths: [String]
        let manifestPath: String
    }

    struct ServiceError: Error, Equatable {
        let code: String
        let message: String
    }

    static let maxSourceBytes = 20 * 1024 * 1024

    static func assetDirectory(campaignID: UUID) -> URL {
        URL(fileURLWithPath: CampaignAssetPlan.assetDirectory(campaignID: campaignID), isDirectory: true)
    }

    static func manifestURL(campaignID: UUID) -> URL {
        assetDirectory(campaignID: campaignID).appendingPathComponent("manifest.json")
    }

    static func loadManifest(campaignID: UUID) -> Result<CampaignAssetCatalogCore.Manifest, CampaignAssetCatalogCore.ValidationError> {
        let url = manifestURL(campaignID: campaignID)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .success(CampaignAssetCatalogCore.Manifest())
        }
        guard let data = try? Data(contentsOf: url) else {
            return .failure(.init(code: "manifest-invalid",
                message: String(localized: "Campaign asset manifest could not be read.")))
        }
        return CampaignAssetCatalogCore.decode(data)
    }

    static func readCatalog(campaignID: UUID) -> Result<(manifest: CampaignAssetCatalogCore.Manifest, records: [CampaignAssetCatalogCore.Record]), CampaignAssetCatalogCore.ValidationError> {
        switch loadManifest(campaignID: campaignID) {
        case .failure(let error):
            return .failure(error)
        case .success(let manifest):
            let legacy = legacyRecords(campaignID: campaignID, manifest: manifest)
            return .success((manifest, manifest.records + legacy))
        }
    }

    /// 旧战役只有 assets 路径：读取时生成不落盘的 legacy 条目，不伪造来源。
    static func legacyRecords(campaignID: UUID, manifest: CampaignAssetCatalogCore.Manifest) -> [CampaignAssetCatalogCore.Record] {
        guard let campaign = PromotionStore.shared.campaigns.first(where: { $0.id == campaignID }) else {
            return []
        }
        let rootURL = assetDirectory(campaignID: campaignID).standardizedFileURL
        let rootPath = rootURL.path + "/"
        var known = Set(manifest.records.map(\.path))
        for record in manifest.records { known.formUnion(record.variants.values) }
        var out: [CampaignAssetCatalogCore.Record] = []
        for raw in campaign.assets {
            let standardized = URL(fileURLWithPath: raw).standardizedFileURL.path
            guard standardized.hasPrefix(rootPath) else { continue }
            let relative = String(standardized.dropFirst(rootPath.count))
            guard CampaignAssetCatalogCore.isSafeRelativePath(relative),
                  known.insert(relative).inserted else { continue }
            let fm = FileManager.default
            var exists = false
            var byteCount = 0
            var sha = ""
            var width: Int?
            var height: Int?
            var captured = Date(timeIntervalSince1970: 0)
            if fm.fileExists(atPath: standardized) {
                exists = true
                if let attrs = try? fm.attributesOfItem(atPath: standardized) {
                    byteCount = (attrs[.size] as? NSNumber)?.intValue ?? 0
                    if let mod = attrs[.modificationDate] as? Date { captured = mod }
                }
                if byteCount > 0, byteCount <= maxSourceBytes, let data = try? Data(contentsOf: URL(fileURLWithPath: standardized)) {
                    sha = sha256Hex(data)
                }
                if let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: standardized) as CFURL, nil),
                   let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
                    width = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue
                    height = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue
                }
            }
            _ = exists
            let id = legacyID(relative)
            out.append(CampaignAssetCatalogCore.Record(
                id: id, path: relative, originalPath: nil, sourceURL: nil,
                pageURL: nil, pageTitle: nil, capturedAt: captured, sourceKind: .legacy,
                sha256: sha, byteCount: byteCount, width: width, height: height,
                variants: [:], licenseNote: nil))
        }
        return out
    }

    private static func legacyID(_ relative: String) -> UUID {
        let digest = sha256Hex(Data(("legacy:" + relative).utf8))
        let hex = String(digest.prefix(32))
        let a = String(hex.prefix(8))
        let b = String(hex.dropFirst(8).prefix(4))
        let c = String(hex.dropFirst(12).prefix(4))
        let d = String(hex.dropFirst(16).prefix(4))
        let e = String(hex.dropFirst(20).prefix(12))
        return UUID(uuidString: "\(a)-\(b)-\(c)-\(d)-\(e)") ?? UUID()
    }

    static func addFromFile(campaignID: UUID, sourcePath: String, sourceKind: CampaignAssetCatalogCore.SourceKind,
                            sourceURL: String? = nil, pageURL: String? = nil, pageTitle: String? = nil,
                            licenseNote: String? = nil, channelSlugs: [String] = [],
                            now: Date = Date()) -> Result<AddOutcome, ServiceError> {
        guard PromotionStore.shared.campaigns.contains(where: { $0.id == campaignID }) else {
            return .failure(.init(code: "campaign-not-found",
                message: String(localized: "Campaign not found.")))
        }
        let expanded = (sourcePath.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).expandingTildeInPath
        guard !expanded.isEmpty, expanded.hasPrefix("/") else {
            return .failure(.init(code: "asset-unsafe-path",
                message: String(localized: "Asset path escapes the campaign asset directory.")))
        }
        let sourceURLValue = URL(fileURLWithPath: expanded)
        let resource = try? sourceURLValue.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey])
        if resource?.isSymbolicLink == true {
            return .failure(.init(code: "asset-unsafe-path",
                message: String(localized: "Symbolic links are not accepted as campaign assets.")))
        }
        guard resource?.isDirectory != true, FileManager.default.fileExists(atPath: expanded) else {
            return .failure(.init(code: "asset-unreadable",
                message: String(localized: "Asset file is missing or is a directory.")))
        }
        guard let data = try? Data(contentsOf: sourceURLValue), !data.isEmpty, data.count <= maxSourceBytes else {
            return .failure(.init(code: "asset-unreadable",
                message: String(localized: "Asset file is unreadable or larger than the local asset limit.")))
        }
        guard let cgImage = decodeImage(data), cgImage.width > 0, cgImage.height > 0 else {
            return .failure(.init(code: "asset-analysis-failed",
                message: String(localized: "Asset could not be decoded as an image.")))
        }
        let sha = sha256Hex(data)
        switch loadManifest(campaignID: campaignID) {
        case .failure(let error):
            return .failure(.init(code: error.code, message: error.message))
        case .success(var manifest):
            let sourceKey = sourceURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if let existing = manifest.records.first(where: { $0.sha256 == sha && ($0.sourceURL ?? "") == sourceKey }) {
                let paths = existingPaths(record: existing, campaignID: campaignID)
                return .success(AddOutcome(record: existing, added: false,
                    assetPaths: paths, manifestPath: manifestURL(campaignID: campaignID).path))
            }
            guard manifest.records.count < CampaignAssetCatalogCore.maxRecords else {
                return .failure(.init(code: "manifest-limit",
                    message: String(localized: "Campaign asset manifest exceeds the 200-record limit.")))
            }
            let root = assetDirectory(campaignID: campaignID)
            let fm = FileManager.default
            if let isLink = try? root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink, isLink {
                return .failure(.init(code: "asset-unsafe-path",
                    message: String(localized: "Campaign asset directory is a symbolic link.")))
            }
            do {
                try fm.createDirectory(at: root, withIntermediateDirectories: true)
            } catch {
                return .failure(.init(code: "asset-unreadable",
                    message: String(localized: "Could not create the campaign asset directory.")))
            }
            let ext = sanitizedExtension(sourceURLValue.pathExtension)
            let base = sanitizedBase((sourceURLValue.deletingPathExtension().lastPathComponent))
            let recordID = UUID()
            let suffix = String(recordID.uuidString.prefix(8)).lowercased()
            let storedName = "\(base)-\(String(sha.prefix(8)))-\(suffix).\(ext)"
            let relative = storedName
            guard CampaignAssetCatalogCore.isSafeRelativePath(relative) else {
                return .failure(.init(code: "asset-unsafe-path",
                    message: String(localized: "Asset path escapes the campaign asset directory.")))
            }
            let target = root.appendingPathComponent(relative)
            var created: [URL] = []
            do {
                try data.write(to: target, options: [.atomic])
                created.append(target)
                var variants: [String: String] = [:]
                var slugs: [String] = []
                for slug in channelSlugs {
                    let clean = slug.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    if !clean.isEmpty, !slugs.contains(clean) { slugs.append(clean) }
                }
                if slugs.isEmpty {
                    if let campaign = PromotionStore.shared.campaigns.first(where: { $0.id == campaignID }) {
                        for platform in campaign.platforms {
                            if let preset = PromotionChannel.preset(platform: platform),
                               let spec = ChannelAssetSpec.spec(for: preset.slug),
                               !slugs.contains(spec.channelSlug) {
                                slugs.append(spec.channelSlug)
                            }
                        }
                    }
                }
                for slug in slugs {
                    guard let spec = ChannelAssetSpec.spec(for: slug),
                          let resized = resizeAspectFill(cgImage, width: Int(spec.width), height: Int(spec.height)),
                          let png = encodePNG(resized) else {
                        throw ServiceFailure(code: "asset-analysis-failed",
                            message: String(localized: "Could not generate the channel asset variant."))
                    }
                    let variantRelative = "variants/\(base)-\(String(sha.prefix(8)))-\(suffix)-\(spec.channelSlug)-\(Int(spec.width))x\(Int(spec.height)).png"
                    guard CampaignAssetCatalogCore.isSafeRelativePath(variantRelative) else {
                        throw ServiceFailure(code: "asset-unsafe-path",
                            message: String(localized: "Asset path escapes the campaign asset directory."))
                    }
                    let variantURL = root.appendingPathComponent(variantRelative)
                    try fm.createDirectory(at: variantURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try png.write(to: variantURL, options: [.atomic])
                    created.append(variantURL)
                    variants[spec.channelSlug] = variantRelative
                }
                let record = CampaignAssetCatalogCore.Record(
                    id: recordID, path: relative, originalPath: expanded,
                    sourceURL: nonEmpty(sourceURL), pageURL: nonEmpty(pageURL),
                    pageTitle: nonEmpty(pageTitle), capturedAt: now, sourceKind: sourceKind,
                    sha256: sha, byteCount: data.count,
                    width: cgImage.width, height: cgImage.height,
                    variants: variants, licenseNote: nonEmpty(licenseNote))
                let outcome = CampaignAssetCatalogCore.merge(record, into: &manifest)
                switch outcome {
                case .limitReached:
                    throw ServiceFailure(code: "manifest-limit",
                        message: String(localized: "Campaign asset manifest exceeds the 200-record limit."))
                case .duplicate(let existingID):
                    cleanup(created)
                    guard let existing = manifest.records.first(where: { $0.id == existingID }) else {
                        throw ServiceFailure(code: "manifest-invalid",
                            message: String(localized: "Campaign asset manifest could not be decoded."))
                    }
                    return .success(AddOutcome(record: existing, added: false,
                        assetPaths: existingPaths(record: existing, campaignID: campaignID),
                        manifestPath: manifestURL(campaignID: campaignID).path))
                case .added:
                    break
                }
                guard let encoded = CampaignAssetCatalogCore.encode(manifest) else {
                    throw ServiceFailure(code: "manifest-invalid",
                        message: String(localized: "Campaign asset manifest could not be encoded."))
                }
                let manifest = manifestURL(campaignID: campaignID)
                if fm.fileExists(atPath: manifest.path) {
                    let backup = manifest.appendingPathExtension("bak")
                    try? fm.removeItem(at: backup)
                    try? fm.copyItem(at: manifest, to: backup)
                }
                try encoded.write(to: manifest, options: [.atomic])
                let newPaths = [target] + created.dropFirst()
                let addedPaths = newPaths.map(\.path)
                let existingAssets = PromotionStore.shared.campaigns.first(where: { $0.id == campaignID })?.assets ?? []
                var mergedAssets = existingAssets
                for path in addedPaths where !mergedAssets.contains(path) { mergedAssets.append(path) }
                _ = PromotionStore.shared.updateCampaign(campaignID, assets: mergedAssets)
                return .success(AddOutcome(record: record, added: true,
                    assetPaths: addedPaths, manifestPath: manifest.path))
            } catch let failure as ServiceFailure {
                cleanup(created)
                return .failure(.init(code: failure.code, message: failure.message))
            } catch {
                cleanup(created)
                return .failure(.init(code: "asset-unreadable",
                    message: String(localized: "Could not save the campaign asset.")))
            }
        }
    }

    private struct ServiceFailure: Error {
        let code: String
        let message: String
    }

    private static func cleanup(_ urls: [URL]) {
        for url in urls { try? FileManager.default.removeItem(at: url) }
    }

    private static func existingPaths(record: CampaignAssetCatalogCore.Record, campaignID: UUID) -> [String] {
        let root = assetDirectory(campaignID: campaignID)
        return ([record.path] + record.variants.values).map { root.appendingPathComponent($0).path }
    }

    private static func nonEmpty(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : String(trimmed.prefix(500))
    }

    private static func sanitizedBase(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let mapped = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        let text = String(mapped).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return text.isEmpty ? "asset" : String(text.prefix(48))
    }

    private static func sanitizedExtension(_ raw: String) -> String {
        let ext = raw.lowercased().filter { $0.isLetter || $0.isNumber }
        let allowed = ["png", "jpg", "jpeg", "gif", "webp", "tiff", "bmp", "heic"]
        return allowed.contains(ext) ? ext : "png"
    }

    private static func decodeImage(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
        let width = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let height = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        guard width > 0, height > 0, width * height <= 250_000_000 else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private static func resizeAspectFill(_ image: CGImage, width: Int, height: Int) -> CGImage? {
        guard width > 0, height > 0,
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        context.interpolationQuality = .high
        let sourceW = CGFloat(image.width), sourceH = CGFloat(image.height)
        let targetW = CGFloat(width), targetH = CGFloat(height)
        let scale = max(targetW / sourceW, targetH / sourceH)
        let drawW = sourceW * scale, drawH = sourceH * scale
        context.draw(image, in: CGRect(x: (targetW - drawW) / 2, y: (targetH - drawH) / 2,
                                       width: drawW, height: drawH))
        return context.makeImage()
    }

    private static func encodePNG(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
