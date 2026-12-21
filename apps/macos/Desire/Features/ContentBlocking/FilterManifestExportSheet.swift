import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 导出过滤订阅清单（v0.9.30 ①-1）：保存前展示每一条 URL 来源，允许逐条取消，
/// 并明确本地规则文件不会被打包。只输出 schemaVersion=1 的 name/url/enabled。
struct FilterManifestExportSheet: View {
    let entries: [FilterListManifestCore.Entry]
    let omittedLocalCount: Int
    let encodeAction: (Set<Int>) -> Data?
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<Int>
    @State private var errorText: String?
    @State private var savedPath: String?

    init(entries: [FilterListManifestCore.Entry], omittedLocalCount: Int,
         encodeAction: @escaping (Set<Int>) -> Data?) {
        self.entries = entries
        self.omittedLocalCount = omittedLocalCount
        self.encodeAction = encodeAction
        _selected = State(initialValue: Set(entries.indices))
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "square.and.arrow.up",
            title: String(localized: "Export subscription manifest"),
            width: 600,
            height: 480,
            actions: {
                Button(String(localized: "Cancel")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    Text(String(localized: "Review the URL subscriptions to include. Full source URLs are shown — check for query credentials before sharing."))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if omittedLocalCount > 0 {
                        DesireSheetNotice(
                            kind: .warning,
                            message: String(format: String(localized: "%lld local list(s) are not included — import their rule files separately."),
                                            omittedLocalCount))
                            .accessibilityIdentifier("filter.manifest.export.omittedLocal")
                    }
                    if entries.isEmpty {
                        DesireSheetEmptyState(
                            symbol: "square.and.arrow.up",
                            title: String(localized: "No URL subscriptions to export."))
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                                DesireSectionCard(padding: 8) {
                                    HStack(alignment: .top, spacing: 8) {
                                        Toggle("", isOn: Binding(
                                            get: { selected.contains(index) },
                                            set: { on in
                                                if on { selected.insert(index) } else { selected.remove(index) }
                                            }))
                                        .labelsHidden()
                                        .controlSize(.small)
                                        .accessibilityLabel(Text(entry.name))
                                        .accessibilityIdentifier("filter.manifest.export.row.\(index)")
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Text(entry.name)
                                                    .font(.system(size: 12, weight: .medium))
                                                Text(entry.enabled
                                                     ? String(localized: "Enabled")
                                                     : String(localized: "Disabled"))
                                                    .font(.system(size: 9.5, weight: .semibold))
                                                    .foregroundStyle(entry.enabled ? Color.green : Color.secondary)
                                            }
                                            Text(entry.url)
                                                .font(.system(size: 10.5, design: .monospaced))
                                                .foregroundStyle(.secondary)
                                                .textSelection(.enabled)
                                                .fixedSize(horizontal: false, vertical: true)
                                                .accessibilityIdentifier("filter.manifest.export.url.\(index)")
                                        }
                                        Spacer(minLength: 0)
                                    }
                                }
                            }
                        }
                    }
                    if let savedPath {
                        DesireSectionCard(padding: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(String(format: String(localized: "Exported %lld subscriptions."), selected.count))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.green)
                                Text(savedPath)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                                    .lineLimit(2)
                                    .truncationMode(.middle)
                            }
                        }
                        .accessibilityIdentifier("filter.manifest.export.result")
                    }
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Text(String(format: String(localized: "Selected: %lld"), selected.count))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if savedPath != nil {
                        Button(String(localized: "Done")) { dismiss() }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .keyboardShortcut(.defaultAction)
                            .accessibilityIdentifier("filter.manifest.export.done")
                    } else {
                        Button(String(format: String(localized: "Export %lld subscriptions…"), selected.count)) {
                            export()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .keyboardShortcut(.defaultAction)
                        .disabled(selected.isEmpty)
                        .accessibilityIdentifier("filter.manifest.export.action")
                    }
                }
            }
        )
        .accessibilityIdentifier("filter.manifest.export.sheet")
    }

    private func export() {
        guard let data = encodeAction(selected) else {
            errorText = String(localized: "Could not encode manifest.")
            return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "desire-filter-subscriptions.json"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            if FileManager.default.fileExists(atPath: url.path) {
                let backup = url.appendingPathExtension("bak")
                try? FileManager.default.removeItem(at: backup)
                try FileManager.default.copyItem(at: url, to: backup)
            }
            try data.write(to: url, options: .atomic)
            savedPath = url.path
            errorText = nil
        } catch {
            errorText = String(localized: "Could not save manifest.")
        }
    }
}
