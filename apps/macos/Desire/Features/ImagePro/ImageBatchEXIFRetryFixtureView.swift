import Foundation
import SwiftUI

/// 离屏快照夹具（`imagebatchexifretry`）：固定失败补跑确认面板与结果回执（v0.9.44 I-15）。
/// 数据在 init 备好，不读写 manifest、源文件或 Store。
struct ImageBatchEXIFRetryFixtureView: View {
    private let failures: [(source: String, code: String)] = [
        ("a.jpg", "write-failed"),
        ("b.jpg", "source-missing"),
    ]
    private let outputPath = "/Users/you/Pictures/MetadataCleaned"
    private let manifestPath = "/Users/you/Pictures/MetadataCleaned/manifest.json"

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.clockwise.circle")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Batch EXIF / Privacy"))
                        .font(.headline)
                    Text(verbatim: manifestPath)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Button(String(localized: "Close")) {}
                    .buttonStyle(.borderless)
                    .controlSize(.small)
            }
            Divider()
            VStack(alignment: .leading, spacing: 3) {
                Text(String(format: String(localized: "Processed %lld/%lld images"),
                            Int64(18), Int64(20)))
                    .font(.system(size: 11.5, weight: .medium))
                Text(String(format: String(localized: "Skipped: %lld · Failed: %lld"),
                            Int64(0), Int64(2)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(verbatim: outputPath)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Button(String(localized: "Show in Finder")) {}
                        .controlSize(.small)
                    Button(String(format: String(localized: "Retry %lld Failed…"),
                                  Int64(2))) {}
                        .controlSize(.small)
                        .accessibilityIdentifier("image.batch.exif.retry")
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(String(format: String(localized: "Attempt %lld/%lld · %@"),
                            Int64(2), Int64(10), outputPath))
                    .font(.system(size: 10.5, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(String(localized: "Failed sources:"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                ForEach(Array(failures.enumerated()), id: \.offset) { _, row in
                    Text(verbatim: "\(row.source) (\(row.code))")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Text(verbatim: "source-missing: /Users/you/Pictures/b.jpg")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 8) {
                    Button(String(localized: "Retry failed items")) {}
                        .controlSize(.small)
                        .accessibilityIdentifier("image.batch.exif.retryConfirm")
                    Button(String(localized: "Cancel")) {}
                        .controlSize(.small)
                        .accessibilityIdentifier("image.batch.exif.retryCancel")
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(Color.primary.opacity(0.04)))
            Text(String(format: String(localized: "Attempt %lld: %lld retried · %lld succeeded · %lld failed · %lld remaining"),
                        Int64(2), Int64(2), Int64(1), Int64(1), Int64(1)))
                .font(.system(size: 10.5, weight: .medium))
                .accessibilityIdentifier("image.batch.exif.retryReceipt")
            Text(verbatim: "manifest.json · .bak kept before rewrite")
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.tertiary)
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("image.batch.exif.retry.fixture")
    }
}
