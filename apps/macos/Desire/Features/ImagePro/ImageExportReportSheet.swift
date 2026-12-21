import SwiftUI

/// 图像导出报告上下文（v0.9.32 I-02）。
struct ImageExportReportContext: Identifiable {
    let id = UUID()
    let outputURL: URL?
    let report: ImageExportIntegrityCore.Report
}

/// PSD / OpenRaster 导出降级摘要 Sheet：只在存在降级/跳过/展平时展示，
/// 文案只显示计数/码，不显示图层名或路径。
struct ImageExportReportSheet: View {
    let context: ImageExportReportContext
    let onReveal: () -> Void
    @Environment(\.dismiss) private var dismiss

    private var report: ImageExportIntegrityCore.Report { context.report }

    var body: some View {
        DesireSheetScaffold(
            icon: "exclamationmark.triangle.fill",
            title: String(format: String(localized: "Export report · %@"),
                         report.format.rawValue.uppercased()),
            accent: .orange,
            width: 480,
            height: 470,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    Text(String(localized: "Some content was skipped, flattened or downgraded in this external format."))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    DesireSectionCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 5) {
                            row(String(localized: "Layers"), "\(report.layers)")
                            row(String(localized: "Groups"), "\(report.groups)")
                            row(String(localized: "Skipped"), "\(report.skipped)")
                            row(String(localized: "Flattened groups"), "\(report.flattenedGroups)")
                            row(String(localized: "Flattened vector masks"), "\(report.flattenedVectorMasks)")
                            row(String(localized: "Bit depth"),
                                report.downgradedTo8Bit
                                ? String(localized: "8-bit (downgraded)")
                                : String(localized: "Preserved"))
                        }
                    }
                    if !report.notices.isEmpty {
                        DesireSectionCard(padding: 10) {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(report.notices, id: \.self) { notice in
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        Text("\(notice.count)×")
                                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(.orange)
                                            .frame(minWidth: 24, alignment: .trailing)
                                        Text(noticeLabel(notice.code))
                                            .font(.system(size: 11.5))
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    .accessibilityElement(children: .combine)
                                    .accessibilityIdentifier("image.export.report.notice.\(notice.code.rawValue)")
                                }
                            }
                        }
                    }
                    if let url = context.outputURL {
                        Label(url.lastPathComponent, systemImage: "doc")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    if context.outputURL != nil {
                        Button(String(localized: "Reveal in Finder")) { onReveal() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .accessibilityIdentifier("image.export.report.reveal")
                    }
                    Button(String(localized: "Done")) { dismiss() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .keyboardShortcut(.defaultAction)
                        .accessibilityIdentifier("image.export.report.done")
                }
            }
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("image.export.report")
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
        }
    }

    private func noticeLabel(_ code: ImageExportIntegrityCore.NoticeCode) -> String {
        switch code {
        case .bitDepthDowngraded:
            return String(localized: "16-bit document downgraded to 8-bit output.")
        case .layerSkipped:
            return String(localized: "One or more layers were skipped.")
        case .adjustmentSkipped:
            return String(localized: "One or more adjustment layers were skipped.")
        case .groupFlattened:
            return String(localized: "Non-contiguous groups were flattened.")
        case .vectorMaskFlattened:
            return String(localized: "Vector masks were flattened to raster masks.")
        case .blendModeFallback:
            return String(localized: "Blend modes without an OpenRaster equivalent fell back to normal.")
        case .maskOmitted:
            return String(localized: "Layer masks are not exported to OpenRaster.")
        case .cropLayerSkipped:
            return String(localized: "Layers outside the crop area were skipped.")
        }
    }
}
