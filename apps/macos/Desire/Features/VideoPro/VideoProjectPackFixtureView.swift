import SwiftUI

/// 离屏快照夹具（`videoprojectpack`）：固定工程收集包文件清单（v0.9.38 V-10）。
struct VideoProjectPackFixtureView: View {
    let files: [(kind: String, path: String, bytes: String)]

    init() {
        files = [
            ("media", "demo.mp4", "1.2 MB"),
            ("media", "cover.png", "240 KB"),
            ("lut", "cinematic.cube", "18 KB"),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "shippingbox")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Project pack exported"))
                        .font(.headline)
                    Text(verbatim: "demo.dtlpack")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            Divider()
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(files.enumerated()), id: \.offset) { _, file in
                    HStack(spacing: 8) {
                        Text(file.kind)
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 48, alignment: .leading)
                        Text(file.path)
                            .font(.system(size: 11, design: .monospaced))
                        Spacer()
                        Text(file.bytes)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
                }
            }
            Text(String(localized: "Manifest and project hash verified; sources untouched."))
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("video.projectPack.fixture")
    }
}
