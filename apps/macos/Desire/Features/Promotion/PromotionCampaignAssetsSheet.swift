import SwiftUI

/// 战役素材只读清单（v0.9.35 B-07）：展示 manifest 记录与旧 assets 的 legacy 条目。
struct PromotionCampaignAssetsSheet: View {
    let campaign: PromotionCampaign
    @Environment(\.dismiss) private var dismiss
    @State private var records: [CampaignAssetCatalogCore.Record]
    @State private var errorMessage: String?
    @State private var includesLegacy: Bool

    init(campaign: PromotionCampaign) {
        self.campaign = campaign
        switch CampaignAssetService.readCatalog(campaignID: campaign.id) {
        case .success(let catalog):
            _records = State(initialValue: catalog.records)
            _errorMessage = State(initialValue: nil)
            _includesLegacy = State(initialValue: catalog.records.contains { $0.sourceKind == .legacy })
        case .failure(let error):
            let legacy = CampaignAssetService.legacyRecords(campaignID: campaign.id, manifest: .init())
            _records = State(initialValue: legacy)
            _errorMessage = State(initialValue: error.message)
            _includesLegacy = State(initialValue: true)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "photo.on.rectangle.angled")
                    .foregroundStyle(appAccent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Campaign Assets"))
                        .font(.headline)
                    Text(campaign.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("ops.campaign.assets.error")
            }
            CampaignAssetRecordList(records: records, includesLegacy: includesLegacy)
        }
        .padding(16)
        .frame(width: 620, height: 480)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("ops.campaign.assets.sheet")
    }

    @Environment(\.appAccent) private var appAccent
}

struct CampaignAssetRecordList: View {
    let records: [CampaignAssetCatalogCore.Record]
    let includesLegacy: Bool

    var body: some View {
        if records.isEmpty {
            Text(String(localized: "No campaign assets yet."))
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("ops.campaign.assets.empty")
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if includesLegacy {
                        Text(String(localized: "Legacy assets have no source metadata; provenance was never recorded for them."))
                            .font(.system(size: 10))
                            .foregroundStyle(.orange)
                    }
                    ForEach(Array(records.enumerated()), id: \.offset) { _, record in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(record.sourceKind.rawValue)
                                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(record.sourceKind == .legacy ? .orange : .secondary)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(Color.secondary.opacity(0.12)))
                                Text(record.path)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 4)
                                Text(String(format: "%@ %@", record.width.map(String.init) ?? "?",
                                            record.height.map(String.init) ?? "?"))
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }
                            HStack(spacing: 8) {
                                Text(String(format: "sha256 %@", CampaignAssetCatalogCore.shaPrefix(record)))
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                Text(record.capturedAt.timeIntervalSince1970 > 0
                                     ? PromotionSummary.shortDate(record.capturedAt)
                                     : String(localized: "Date unknown"))
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.tertiary)
                                Spacer(minLength: 0)
                            }
                            if let source = record.sourceURL {
                                Text(String(localized: "Source: \(source)"))
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            if let page = record.pageURL {
                                Text(String(localized: "Page: \(page)"))
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            if !record.variants.isEmpty {
                                Text(record.variants.keys.sorted().map { slug in
                                    "\(slug): \(record.variants[slug] ?? "")"
                                }.joined(separator: " · "))
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(2)
                            }
                        }
                        .padding(7)
                        .background(RoundedRectangle(cornerRadius: 6)
                            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
                        .accessibilityIdentifier("ops.campaign.assets.row")
                    }
                }
            }
            .accessibilityIdentifier("ops.campaign.assets.list")
        }
    }
}

/// 离屏快照夹具（`campaignassets`）：固定记录在 init 备好，不读用户数据。
struct CampaignAssetsFixtureView: View {
    let campaignTitle: String
    let records: [CampaignAssetCatalogCore.Record]

    init() {
        campaignTitle = "Desire v0.9.35 发布战役"
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        records = [
            CampaignAssetCatalogCore.Record(
                id: UUID(uuidString: "33333333-3333-4333-8333-333333333333")!,
                path: "hero-1a2b3c4d-00000001.png",
                originalPath: "/tmp/hero.png",
                sourceURL: "https://example.com/og.png",
                pageURL: "https://example.com/blog/post",
                pageTitle: "Release preview",
                capturedAt: now, sourceKind: .contextMenu,
                sha256: "1a2b3c4d5e6f708192a3b4c5d6e7f8091a2b3c4d5e6f708192a3b4c5d6e7f809",
                byteCount: 184_320, width: 1200, height: 675,
                variants: ["x": "variants/hero-1a2b3c4d-00000001-x-1200x675.png"]),
            CampaignAssetCatalogCore.Record(
                id: UUID(uuidString: "44444444-4444-4444-8444-444444444444")!,
                path: "legacy-cover.png",
                capturedAt: now, sourceKind: .legacy,
                sha256: "abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789",
                byteCount: 92_110, width: 1080, height: 1440, variants: [:]),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(String(localized: "Campaign Assets")).font(.headline)
            Text(campaignTitle).font(.caption).foregroundStyle(.secondary)
            CampaignAssetRecordList(records: records, includesLegacy: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("ops.campaign.assets.sheet")
    }
}
