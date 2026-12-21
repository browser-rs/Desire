import AppKit
import SwiftUI

/// 下载文件本地检查 sheet（v0.9.17 ①-1）：SHA-256/签名/公证/隔离/zip 成员。
/// 只展示检查结果，不自动打开文件；"Open Anyway" 走普通 Finder/打开路径由用户决定。
struct DownloadInspectionSheet: View {
    let url: URL

    @Environment(\.dismiss) private var dismiss
    @State private var inspection: DownloadInspector.Inspection?
    @State private var errorText: String?

    var body: some View {
        DesireSheetScaffold(
            icon: "shield.lefthalf.filled",
            title: url.lastPathComponent,
            subtitle: levelLabel,
            accent: levelColor,
            width: 600,
            height: 470,
            closeTitle: String(localized: "Done"),
            closeIsDefault: true,
            showsFooter: false,
            actions: {
                Button(String(localized: "Reveal in Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            },
            content: {
                if let errorText {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.red)
                            .padding(.top, 1)
                        Text(errorText)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.red.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.red.opacity(0.18), lineWidth: 0.5))
                } else if let inspection {
                    inspectionBody(inspection)
                } else {
                    VStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text(String(localized: "Checking…"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 180)
                }
            },
            footer: { EmptyView() })
        .task {
            let path = url.path
            let result = await Task.detached(priority: .userInitiated) {
                try? DownloadInspector.inspect(path: path)
            }.value
            if let result {
                inspection = result
            } else {
                errorText = String(localized: "Could not inspect this file")
            }
        }
    }

    private var levelLabel: String {
        switch inspection?.verdict.level {
        case .high: String(localized: "High risk")
        case .medium: String(localized: "Medium risk")
        case .low: String(localized: "Low risk")
        default: String(localized: "Unknown risk")
        }
    }

    private var levelColor: Color {
        switch inspection?.verdict.level {
        case .high: .red
        case .medium: .orange
        case .low: .green
        default: .secondary
        }
    }

    @ViewBuilder
    private func inspectionBody(_ inspection: DownloadInspector.Inspection) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(levelColor.opacity(0.14))
                    Image(systemName: levelSymbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(levelColor)
                }
                .frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(levelLabel)
                        .font(.system(size: 13, weight: .semibold))
                    Text(ByteCountFormatter.string(fromByteCount: inspection.size, countStyle: .file))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(levelColor.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(levelColor.opacity(0.18), lineWidth: 0.5))

            DesireSectionCard {
                VStack(alignment: .leading, spacing: 8) {
                    labeled(String(localized: "Size"), ByteCountFormatter.string(
                        fromByteCount: inspection.size, countStyle: .file))
                    Divider().opacity(0.5)
                    labeled("SHA-256", inspection.sha256)
                    Divider().opacity(0.5)
                    labeled(String(localized: "Quarantine"),
                            inspection.quarantine ?? String(localized: "Not marked"))
                    Divider().opacity(0.5)
                    labeled(String(localized: "Signature"), signatureText(inspection.signature))
                    if let authority = inspection.signature.authority {
                        Divider().opacity(0.5)
                        labeled(String(localized: "Signer"), authority)
                    }
                }
            }

            if !inspection.verdict.reasons.isEmpty {
                DesireSectionCard {
                    VStack(alignment: .leading, spacing: 6) {
                        sectionTitle(String(localized: "Findings"),
                                     icon: "exclamationmark.triangle")
                        ForEach(Array(inspection.verdict.reasons.enumerated()),
                                id: \.offset) { _, reason in
                            Label(reason, systemImage: "exclamationmark.triangle")
                                .font(.system(size: 11.5))
                                .foregroundStyle(levelColor)
                        }
                    }
                }
            }

            if !inspection.archiveEntries.isEmpty {
                DesireSectionCard {
                    VStack(alignment: .leading, spacing: 6) {
                        sectionTitle(String(localized: "Archive members (\(inspection.archiveEntries.count))"),
                                     icon: "shippingbox")
                        ForEach(Array(inspection.archiveEntries.prefix(20)), id: \.self) { entry in
                            Text(entry)
                                .font(.system(size: 10.5, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var levelSymbol: String {
        switch inspection?.verdict.level {
        case .high: "xmark.shield.fill"
        case .medium: "exclamationmark.shield.fill"
        case .low: "checkmark.shield.fill"
        default: "questionmark.circle"
        }
    }

    private func sectionTitle(_ title: String, icon: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
        }
    }

    private func labeled(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 88, alignment: .leading)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private func signatureText(_ signature: DownloadRiskCore.Signature) -> String {
        if !signature.checked {
            return String(localized: "Could not be inspected")
        }
        if signature.notarized {
            return String(localized: "Signed and notarized")
        }
        if signature.adHoc {
            return String(localized: "Ad-hoc signature")
        }
        return signature.signed ? String(localized: "Signed") : String(localized: "Unsigned")
    }
}
