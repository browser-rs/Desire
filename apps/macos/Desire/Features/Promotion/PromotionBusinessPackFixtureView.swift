import SwiftUI

/// 离屏快照夹具（v0.9.45 P-17，`promotionbusinesspack`）：固定导出警示与导入
/// 预览计数/警示数据在 init 备好，不访问 Store、真实偏好或网络。
struct PromotionBusinessPackFixtureView: View {
    private let packPath: String
    private let exportedAt: String
    private let appVersion: String
    private let expiresAt: String
    private let bytes: Int
    private let sha256: String
    private let newCounts: [String: Int]
    private let conflictCounts: [String: Int]
    private let existingCounts: [String: Int]
    private let warnings: [String]
    private let totalNew: Int
    private let totalConflicts: Int

    init() {
        packPath = "/tmp/PromotionBusiness-20261220-101500.json"
        exportedAt = "2026-12-20T10:15:00.123Z"
        appVersion = "0.9.45"
        expiresAt = "2026-12-20 10:25:00"
        bytes = 12_860
        sha256 = "7d3c4b1e9a2f8c6d0e5b7a4f1c3d9e2a6b8f0c4d7e1a3b5c9d2f4e6a8b0c1d3e"
        newCounts = [
            "goals": 2, "posts": 4, "accounts": 1, "lessons": 1, "interactions": 2,
            "campaigns": 1, "mentionSources": 1, "experiments": 1, "competitorSources": 1,
        ]
        conflictCounts = [
            "goals": 0, "posts": 1, "accounts": 0, "lessons": 0, "interactions": 1,
            "campaigns": 0, "mentionSources": 0, "experiments": 0, "competitorSources": 0,
        ]
        existingCounts = [
            "goals": 1, "posts": 3, "accounts": 1, "lessons": 1, "interactions": 2,
            "campaigns": 1, "mentionSources": 1, "experiments": 1, "competitorSources": 1,
        ]
        warnings = ["dangling-references", "local-assets-not-included", "accounts-import-unbound"]
        totalNew = 14
        totalConflicts = 2
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "shippingbox")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Import Operations Data…"))
                        .font(.headline)
                    Text(String(localized: "Only adds new records; existing records are never overwritten or deleted."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Close")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("ops.businessPack.close")
            }
            Divider()
            warningBox(String(localized: "Contains local operations ledger text and is not encrypted. Store the file securely."))
            infoRow(String(localized: "File"), value: packPath)
            infoRow(String(localized: "Exported"), value: exportedAt, monospaced: true)
            infoRow(String(localized: "App"), value: appVersion, monospaced: true)
            infoRow(String(localized: "Bytes"), value: "12.6 KB (\(bytes))", monospaced: true)
            infoRow(String(localized: "SHA-256"), value: sha256, monospaced: true)
            infoRow(String(localized: "Expires"), value: expiresAt)
            countsTable
            HStack(spacing: 14) {
                infoRow(String(localized: "New records"), value: "\(totalNew)", monospaced: true)
                infoRow(String(localized: "Skipped records"), value: "\(totalConflicts)", monospaced: true)
            }
            ForEach(warnings, id: \.self) { warning in
                warningBox(PromotionBusinessPackLabels.warning(warning))
            }
            Toggle(isOn: .constant(true)) {
                Text(String(localized: "I understand this only adds missing records and never overwrites or deletes existing records."))
                    .font(.system(size: 11))
            }
            .toggleStyle(.checkbox)
            .controlSize(.small)
            Spacer(minLength: 0)
            Divider()
            HStack(spacing: 8) {
                Spacer()
                Button(String(localized: "Choose Another File…")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("ops.businessPack.import.preview")
                Button(String(localized: "Confirm Import")) {}
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .accessibilityIdentifier("ops.businessPack.import.apply")
                Button(String(localized: "Close")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(16)
        .frame(width: 720, height: 580)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("ops.businessPack.sheet")
    }

    private var countsTable: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(String(localized: "Collection"))
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 150, alignment: .leading)
                Text(String(localized: "New"))
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 80, alignment: .trailing)
                Text(String(localized: "Skipped"))
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 80, alignment: .trailing)
                Text(String(localized: "In ledger"))
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 80, alignment: .trailing)
                Spacer(minLength: 0)
            }
            .foregroundStyle(.secondary)
            Divider()
            ForEach(PromotionBusinessPackCore.Collection.allCases, id: \.self) { collection in
                HStack(spacing: 8) {
                    Text(PromotionBusinessPackLabels.collection(collection))
                        .font(.system(size: 11))
                        .frame(width: 150, alignment: .leading)
                    Text(verbatim: "\(newCounts[collection.rawValue] ?? 0)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .frame(width: 80, alignment: .trailing)
                    Text(verbatim: "\(conflictCounts[collection.rawValue] ?? 0)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .frame(width: 80, alignment: .trailing)
                    Text(verbatim: "\(existingCounts[collection.rawValue] ?? 0)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .frame(width: 80, alignment: .trailing)
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 6)
            .stroke(Color(nsColor: .separatorColor).opacity(0.4), lineWidth: 0.5))
    }

    private func infoRow(_ label: String, value: String, monospaced: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .frame(width: 112, alignment: .leading)
            Text(verbatim: value)
                .font(monospaced ? .system(size: 10.5, design: .monospaced) : .system(size: 11))
                .lineLimit(2)
            Spacer(minLength: 0)
        }
    }

    private func warningBox(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(.orange)
            Text(text)
                .font(.system(size: 11))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(Color.orange.opacity(0.10)))
    }
}
