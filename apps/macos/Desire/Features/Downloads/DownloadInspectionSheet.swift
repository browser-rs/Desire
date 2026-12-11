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
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "shield.lefthalf.filled")
                    .foregroundStyle(levelColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(url.lastPathComponent)
                        .font(.headline)
                    Text(levelLabel)
                        .font(.caption)
                        .foregroundStyle(levelColor)
                }
                Spacer()
                Button(String(localized: "Reveal in Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
                .buttonStyle(.bordered)
                Button(String(localized: "Done")) { dismiss() }
                    .buttonStyle(.borderedProminent)
            }

            if let errorText {
                Text(errorText)
                    .foregroundStyle(.red)
            } else if let inspection {
                inspectionBody(inspection)
            } else {
                ProgressView()
                    .controlSize(.small)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(minWidth: 520, minHeight: 360)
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
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                labeled("Size", ByteCountFormatter.string(
                    fromByteCount: inspection.size, countStyle: .file))
                labeled("SHA-256", inspection.sha256)
                labeled("Quarantine", inspection.quarantine ?? String(localized: "Not marked"))
                labeled("Signature", signatureText(inspection.signature))
                if let authority = inspection.signature.authority {
                    labeled("Signer", authority)
                }
                if !inspection.verdict.reasons.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(String(localized: "Findings"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(Array(inspection.verdict.reasons.enumerated()),
                                id: \.offset) { _, reason in
                            Label(reason, systemImage: "exclamationmark.triangle")
                                .font(.caption)
                                .foregroundStyle(levelColor)
                        }
                    }
                }
                if !inspection.archiveEntries.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(String(localized: "Archive members (\(inspection.archiveEntries.count))"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(Array(inspection.archiveEntries.prefix(20)), id: \.self) { entry in
                            Text(entry)
                                .font(.system(size: 11, design: .monospaced))
                                .lineLimit(1)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func labeled(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 84, alignment: .leading)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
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
