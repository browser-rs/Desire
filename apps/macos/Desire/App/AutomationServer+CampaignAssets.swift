import Foundation

extension AutomationServer {
    /// 只读读取战役素材清单（v0.9.35 B-07）：manifest 记录 + 旧 assets 的 legacy 视图，
    /// 只暴露相对路径/来源/尺寸/哈希前缀，不返回文件内容。
    static func promotionCampaignAssets(_ query: [String: String]) -> [String: Any] {
        guard let raw = Self.string(query, "campaignID"), let campaignID = UUID(uuidString: raw) else {
            return ["ok": false, "error": "Error: invalid-input", "code": "invalid-input"]
        }
        guard PromotionStore.shared.campaigns.contains(where: { $0.id == campaignID }) else {
            return ["ok": false, "error": "Error: campaign-not-found", "code": "campaign-not-found"]
        }
        switch CampaignAssetService.readCatalog(campaignID: campaignID) {
        case .success(let catalog):
            return ["ok": true, "campaignID": campaignID.uuidString,
                    "schema": catalog.manifest.schema,
                    "manifestPresent": FileManager.default.fileExists(atPath: CampaignAssetService.manifestURL(campaignID: campaignID).path),
                    "count": catalog.records.count,
                    "records": catalog.records.map { CampaignAssetCatalogCore.summaryJSON($0) },
                    "legacyCount": catalog.records.filter { $0.sourceKind == .legacy }.count]
        case .failure(let error):
            let legacy = CampaignAssetService.legacyRecords(campaignID: campaignID,
                                                            manifest: .init())
            return ["ok": false, "error": "Error: \(error.code)", "code": error.code,
                    "message": error.message, "campaignID": campaignID.uuidString,
                    "legacy": true,
                    "records": legacy.map { CampaignAssetCatalogCore.summaryJSON($0) }]
        }
    }

    /// 把本地文件加入战役素材库（v0.9.35 B-07）：桥只接受本地路径，不提供远程抓取。
    static func promotionCampaignAssetAdd(_ body: [String: Any]) -> [String: Any] {
        guard let rawID = Self.string(body, "campaignID"), let campaignID = UUID(uuidString: rawID) else {
            return ["ok": false, "error": "Error: invalid-input", "code": "invalid-input"]
        }
        guard let sourcePath = Self.string(body, "sourcePath"), !sourcePath.isEmpty else {
            return ["ok": false, "error": "Error: invalid-input", "code": "invalid-input"]
        }
        let rawKind = (Self.string(body, "sourceKind") ?? "manual").lowercased()
        let kind: CampaignAssetCatalogCore.SourceKind
        switch rawKind {
        case "context-menu", "contextmenu": kind = .contextMenu
        case "agent-tool", "agenttool": kind = .agentTool
        case "manual": kind = .manual
        default:
            return ["ok": false, "error": "Error: invalid-input", "code": "invalid-input"]
        }
        var slugs = (body["channelSlugs"] as? [String]) ?? []
        if slugs.isEmpty, let raw = Self.string(body, "channelSlugs") {
            slugs = raw.split(whereSeparator: { $0 == "," || $0 == " " }).map(String.init)
        }
        let result = CampaignAssetService.addFromFile(
            campaignID: campaignID, sourcePath: sourcePath, sourceKind: kind,
            sourceURL: Self.string(body, "sourceURL"),
            pageURL: Self.string(body, "pageURL"),
            pageTitle: Self.string(body, "pageTitle"),
            licenseNote: Self.string(body, "licenseNote"),
            channelSlugs: slugs)
        switch result {
        case .failure(let error):
            return ["ok": false, "error": "Error: \(error.code)", "code": error.code,
                    "message": error.message]
        case .success(let outcome):
            var out: [String: Any] = [
                "ok": true,
                "added": outcome.added,
                "campaignID": campaignID.uuidString,
                "record": CampaignAssetCatalogCore.summaryJSON(outcome.record),
                "assetPaths": outcome.assetPaths,
            ]
            if let campaign = PromotionStore.shared.campaigns.first(where: { $0.id == campaignID }) {
                out["assets"] = campaign.assets
            }
            return out
        }
    }
}
