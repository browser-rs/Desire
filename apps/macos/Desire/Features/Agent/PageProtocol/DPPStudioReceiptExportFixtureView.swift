import SwiftUI

/// 离屏快照夹具（`dppstudioreceiptexport`）：固定脱敏审核包导出结果（v0.9.38 F-09）。
struct DPPStudioReceiptExportFixtureView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "square.and.arrow.up")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Local run history"))
                        .font(.headline)
                    Text(String(localized: "Action and result only — values are never stored; history is review-only."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(String(localized: "Export Audit Pack…"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Divider()
            Text(verbatim: "StudioReceipts-20261218-100000")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: "receipts.json · 3,420 bytes")
                Text(verbatim: "receipts.md · 2,118 bytes")
                Text(verbatim: "manifest.json · 512 bytes")
            }
            .font(.system(size: 10, design: .monospaced))
            .foregroundStyle(.secondary)
            Text(String(localized: "No fill/select values are stored; selectors and URLs are sanitized."))
                .font(.caption)
                .foregroundStyle(.tertiary)
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("dppstudio.receipts.export.fixture")
    }
}
