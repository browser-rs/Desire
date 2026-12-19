import SwiftUI

/// 离屏快照夹具（`imagelayereddraft`，v0.9.45 I-16）：恢复后的分层崩溃草稿与
/// 像素回退说明。数据在 init 备好，不读写草稿目录、源文件或 Store。
struct ImageDraftFixtureView: View {
    private struct LayerRow: Identifiable {
        let id: String
        let name: String
        let kind: String
        let detail: String
    }

    private let layers: [LayerRow] = [
        LayerRow(id: "bg", name: "Background", kind: "PIXEL", detail: "demo.png"),
        LayerRow(id: "photo", name: "Photo", kind: "PIXEL", detail: "mask · 1 raster"),
        LayerRow(id: "headline", name: "Headline", kind: "TEXT", detail: "editable · semibold"),
        LayerRow(id: "shape", name: "Accent Shape", kind: "SHAPE", detail: "rectangle · vector mask"),
        LayerRow(id: "grade", name: "Warm Grade", kind: "ADJUST", detail: "exposure −0.5"),
    ]
    private let draftPath = "ImageEditorDrafts/8f3a2c91d4e607b5.draft/"
    private let manifestFile = "draft.json · layers/<uuid>.png · masks/<uuid>.png"

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "square.3.layers.3d")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Layered Crash Draft"))
                        .font(.headline)
                    Text(verbatim: "demo.png · structured draft · crop 100×64")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(String(localized: "Draft"))
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .foregroundStyle(.tint)
                    .background(Capsule().fill(.tint.opacity(0.16)))
            }
            Divider()
            Text(String(format: String(localized: "Recovered %lld layers from draft"),
                        Int64(layers.count)))
                .font(.system(size: 11.5, weight: .semibold))
                .accessibilityIdentifier("image.draft.recovered")
            VStack(alignment: .leading, spacing: 4) {
                ForEach(layers) { row in
                    HStack(spacing: 7) {
                        Text(verbatim: row.kind)
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(.tint)
                            .frame(width: 46, alignment: .leading)
                        Text(verbatim: row.name)
                            .font(.system(size: 10.5, weight: .medium))
                        Spacer(minLength: 6)
                        Text(verbatim: row.detail)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(Color.primary.opacity(0.04)))
            .accessibilityIdentifier("image.draft.layers")
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: draftPath)
                    .font(.system(size: 9.5, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(verbatim: manifestFile)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.5)))
            Text(String(localized: "Structured draft keeps layers, masks, text, shapes, adjustments and crop. The source file is never modified."))
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
            Text(String(localized: "Damaged or oversized drafts fall back to the flattened pixel draft."))
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
                .accessibilityIdentifier("image.draft.fallback")
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("image.draft.fixture")
    }
}
