import AppKit
import SwiftUI

/// 离屏快照夹具（`downloadrelink`）：固定缺失行（Locate File… + Download Again）。
struct DownloadRelinkFixtureView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(localized: "Downloads"))
                .font(.headline)
            HStack(alignment: .top, spacing: 11) {
                Image(systemName: "archivebox")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.teal)
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 6)
                        .fill(Color.teal.opacity(0.14)))
                VStack(alignment: .leading, spacing: 3) {
                    Text("archive.zip")
                        .font(.system(size: 12.5, weight: .medium))
                    Text(verbatim: "12.3 MB · 12-18 14:20 · " + String(localized: "File deleted"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 2) {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.tint)
                        .frame(width: 24, height: 22)
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.tint)
                        .frame(width: 24, height: 22)
                    Image(systemName: "trash")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 22)
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
            Text(String(localized: "Locate File…"))
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("downloads.relink.fixture")
    }
}
