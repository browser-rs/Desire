import SwiftUI

/// 图像对象保持矩阵离屏快照夹具（v0.9.34 I-03 补）：固定 5 行派生摘要，
/// 供 `/panel/snapshot?name=imageobjectmatrix` 在无打开图片时留视觉证据。
struct ImageObjectMatrixFixtureView: View {
    private let rows: [(object: String, outcome: String)] = [
        (String(localized: "Text"), String(localized: "editable · remapped by crop")),
        (String(localized: "Shape"), String(localized: "editable · remapped by crop")),
        (String(localized: "Vector mask"), String(localized: "Remapped")),
        (String(localized: "Raster mask"), String(localized: "Remapped")),
        (String(localized: "PSD adjustment"), String(localized: "Preserved")),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "Object preservation check (derived)"))
                .font(.system(size: 13, weight: .semibold))
                .accessibilityIdentifier("image.preservation.summary")
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                HStack(spacing: 8) {
                    Text(row.object)
                        .font(.system(size: 11, weight: .medium))
                        .frame(width: 110, alignment: .leading)
                    Text(row.outcome)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .accessibilityIdentifier("image.preservation.row.\(index)")
            }
            Text(String(localized: "Baked to pixels on transform (declared)"))
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
