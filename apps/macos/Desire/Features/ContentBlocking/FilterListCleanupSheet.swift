import AppKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// 过滤订阅规则清洗预览与安全另存 Sheet（v0.9.44 B-15）。
///
/// 只在内存生成清理计划与只读预览；保存新文件/保存为新自定义本地列表都要显式
/// 点击按钮。取消或关闭不写盘、不改源列表/历史/现网规则。
struct FilterListCleanupSheet: View {
    let source: FilterListCleanupCore.Source
    @ObservedObject private var store = FilterListStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var options = FilterListCleanupCore.Options()
    @State private var preview: FilterListCleanupService.PreviewResult?
    @State private var busy = false
    @State private var errorMessage: String?
    @State private var resultMessage: String?
    @State private var previewExpanded = false
    @State private var didLoad = false
    @State private var showSaveListAlert = false
    @State private var newListName = ""

    init(source: FilterListCleanupCore.Source) {
        self.source = source
    }

    private var fallbackName: String {
        switch source {
        case .list(let id):
            return store.lists.first { $0.id == id }?.name ?? id
        case .file(let path):
            let name = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                .lastPathComponent
            return name.isEmpty ? path : name
        case .text:
            return String(localized: "Inline rules")
        }
    }

    var body: some View {
        FilterListCleanupContent(
            options: $options,
            sourceName: preview?.sourceName ?? fallbackName,
            sourceLineCount: preview?.sourceLineCount ?? 0,
            sourceBytes: preview?.sourceBytes ?? 0,
            report: preview?.report,
            busy: busy,
            errorMessage: errorMessage,
            resultMessage: resultMessage,
            previewExpanded: previewExpanded,
            onTogglePreview: { previewExpanded.toggle() },
            onSaveFile: { chooseSaveFile() },
            onSaveList: { beginSaveAsList() },
            onCancel: { dismiss() })
        .frame(width: 620, height: 620)
        .task {
            guard !didLoad else { return }
            didLoad = true
            refreshPreview()
        }
        .onChange(of: options) { _, _ in
            guard didLoad else { return }
            refreshPreview()
        }
        .alert(String(localized: "Save as New Local List"), isPresented: $showSaveListAlert) {
            TextField(String(localized: "List name"), text: $newListName)
            Button(String(localized: "Save")) {
                Task { @MainActor in await performSaveAsList() }
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "Creates a new custom local list. The original list and its history stay unchanged.")
                + " "
                + String(localized: "The new list stays disabled until you turn it on."))
        }
    }

    private func refreshPreview() {
        errorMessage = nil
        resultMessage = nil
        previewExpanded = false
        switch FilterListCleanupService.shared.preview(source, options: options) {
        case .success(let value):
            preview = value
        case .failure(let error):
            preview = nil
            errorMessage = "Error: \(error.rawValue)"
        }
    }

    private func chooseSaveFile() {
        guard !busy, let preview else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = FilterListCleanupCore.suggestedOutputName(preview.sourceName)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let overwrite = FileManager.default.fileExists(atPath: url.path)
        busy = true
        errorMessage = nil
        resultMessage = nil
        Task { @MainActor in
            defer { busy = false }
            switch FilterListCleanupService.shared.applyFile(
                planID: preview.planID, outputPath: url.path,
                overwrite: overwrite, confirm: true) {
            case .success(let saved):
                resultMessage = String(format: String(localized: "Saved to %@"), saved.outputPath)
            case .failure(let error):
                errorMessage = "Error: \(error.rawValue)"
            }
        }
    }

    private func beginSaveAsList() {
        guard !busy, let preview else { return }
        newListName = FilterListCleanupCore.uniqueName(
            base: preview.sourceName + " (Cleaned)",
            existing: store.lists.map(\.name))
        showSaveListAlert = true
    }

    private func performSaveAsList() async {
        guard !busy, let preview else { return }
        busy = true
        errorMessage = nil
        resultMessage = nil
        defer { busy = false }
        let outcome = await FilterListCleanupService.shared.applyList(
            planID: preview.planID, name: newListName, confirm: true)
        switch outcome {
        case .success(let saved):
            let disabledHint = String(localized: "The new list stays disabled until you turn it on.")
            if saved.compiled {
                resultMessage = String(format: String(localized: "Saved as a new local list: %@"),
                                       saved.listName) + " " + disabledHint
            } else {
                resultMessage = String(format: String(localized: "Saved as a new local list, but compilation failed: %@"),
                                       saved.listName) + " " + disabledHint
            }
        case .failure(let error):
            errorMessage = "Error: \(error.rawValue)"
        }
    }
}

private struct FilterListCleanupStatCard: View {
    let title: String
    let value: Int
    let id: String

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text("\(value)")
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.7)))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("filters.cleanup.stat.\(id)")
    }
}

/// 清洗 Sheet 内容（Sheet 与离屏快照夹具共用；AX ID 稳定）。
@MainActor
struct FilterListCleanupContent: View {
    @Binding var options: FilterListCleanupCore.Options
    let sourceName: String
    let sourceLineCount: Int
    let sourceBytes: Int
    let report: FilterListCleanupCore.Report?
    let busy: Bool
    let errorMessage: String?
    let resultMessage: String?
    let previewExpanded: Bool
    let onTogglePreview: () -> Void
    let onSaveFile: () -> Void
    let onSaveList: () -> Void
    let onCancel: () -> Void

    private var byteText: String {
        ByteCountFormatter.string(fromByteCount: Int64(sourceBytes), countStyle: .file)
    }

    private var cleanedLines: [String] {
        guard let report else { return [] }
        var lines = report.cleanedText.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        return lines
    }

    private var visiblePreviewText: String {
        let lines = previewExpanded ? cleanedLines : Array(cleanedLines.prefix(120))
        return lines.joined(separator: "\n")
    }

    private var optionColumns: [GridItem] {
        [GridItem(.flexible(), alignment: .leading),
         GridItem(.flexible(), alignment: .leading)]
    }

    private var statColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 6), count: 4)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            optionsSection
            Divider()
            if let report {
                statsSection(report.stats)
                if report.warnings.contains("high-drop-ratio") {
                    Text(String(localized: "More than half of the lines will be dropped. Review the options before saving."))
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("filters.cleanup.warning")
                }
                samplesSection(report)
                previewSection(report)
            } else if !busy {
                Text(String(localized: "No readable rules are available for this source."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("filters.cleanup.empty")
            }
            if let errorMessage {
                Text(verbatim: errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("filters.cleanup.error")
            }
            if let resultMessage {
                Text(verbatim: resultMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("filters.cleanup.result")
            }
            Spacer(minLength: 0)
            footer
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("filters.cleanup.sheet")
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "wand.and.stars")
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(String(localized: "Clean Up Rules"))
                    .font(.headline)
                Text(verbatim: sourceName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if sourceLineCount > 0 || sourceBytes > 0 {
                Text(String(format: String(localized: "%lld lines · %@"),
                            Int64(sourceLineCount), byteText))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("filters.cleanup.header")
    }

    private var optionsSection: some View {
        LazyVGrid(columns: optionColumns, alignment: .leading, spacing: 4) {
            Toggle(String(localized: "Remove comments"), isOn: $options.removeComments)
                .toggleStyle(.checkbox)
                .font(.caption)
                .accessibilityIdentifier("filters.cleanup.option.removeComments")
            Toggle(String(localized: "Remove blank"), isOn: $options.removeBlank)
                .toggleStyle(.checkbox)
                .font(.caption)
                .accessibilityIdentifier("filters.cleanup.option.removeBlank")
            Toggle(String(localized: "Remove duplicates"), isOn: $options.removeDuplicates)
                .toggleStyle(.checkbox)
                .font(.caption)
                .accessibilityIdentifier("filters.cleanup.option.removeDuplicates")
            Toggle(String(localized: "Drop unsupported options"), isOn: $options.dropUnsupported)
                .toggleStyle(.checkbox)
                .font(.caption)
                .accessibilityIdentifier("filters.cleanup.option.dropUnsupported")
            Toggle(String(localized: "Drop element-hiding rules"), isOn: $options.dropCosmetic)
                .toggleStyle(.checkbox)
                .font(.caption)
                .accessibilityIdentifier("filters.cleanup.option.dropCosmetic")
            Toggle(String(localized: "Normalize whitespace"), isOn: $options.normalizeWhitespace)
                .toggleStyle(.checkbox)
                .font(.caption)
                .accessibilityIdentifier("filters.cleanup.option.normalizeWhitespace")
        }
        .disabled(busy)
        .accessibilityIdentifier("filters.cleanup.options")
    }

    private func statsSection(_ stats: FilterListCleanupCore.Stats) -> some View {
        LazyVGrid(columns: statColumns, alignment: .leading, spacing: 6) {
            FilterListCleanupStatCard(title: String(localized: "Kept"),
                                      value: stats.kept, id: "kept")
            FilterListCleanupStatCard(title: String(localized: "Duplicates"),
                                      value: stats.duplicates, id: "duplicates")
            FilterListCleanupStatCard(title: String(localized: "Comment lines"),
                                      value: stats.comments, id: "comments")
            FilterListCleanupStatCard(title: String(localized: "Blank lines"),
                                      value: stats.blank, id: "blank")
            FilterListCleanupStatCard(title: String(localized: "Unsupported"),
                                      value: stats.unsupported, id: "unsupported")
            FilterListCleanupStatCard(title: String(localized: "Cosmetic"),
                                      value: stats.customCosmetic, id: "cosmetic")
            FilterListCleanupStatCard(title: String(localized: "Unknown"),
                                      value: stats.unknown, id: "unknown")
        }
        .accessibilityIdentifier("filters.cleanup.stats")
    }

    private func sampleText(_ sample: FilterListCleanupCore.Sample) -> String {
        var text = String(format: String(localized: "Line %lld · %@"),
                          Int64(sample.line), sample.reason)
        if let duplicateOf = sample.duplicateOf {
            text += " (→ \(duplicateOf))"
        }
        if !sample.preview.isEmpty {
            text += "  " + sample.preview
        }
        return text
    }

    private func samplesSection(_ report: FilterListCleanupCore.Report) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(String(localized: "Dropped samples"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if report.samplesTruncated || report.samples.count >= FilterListCleanupCore.maxSamples {
                    Text(String(localized: "Showing the first 100 dropped lines."))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            if report.samples.isEmpty {
                Text(String(localized: "No dropped lines."))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(report.samples.enumerated()), id: \.offset) { _, sample in
                            Text(verbatim: sampleText(sample))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 104)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45)))
            }
        }
        .accessibilityIdentifier("filters.cleanup.samples")
    }

    private func previewSection(_ report: FilterListCleanupCore.Report) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(String(localized: "Cleaned preview"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if cleanedLines.count > 120 {
                    Button(previewExpanded
                           ? String(localized: "Show less")
                           : String(localized: "View all")) {
                        onTogglePreview()
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                    .accessibilityIdentifier("filters.cleanup.preview.expand")
                }
            }
            ScrollView {
                Text(verbatim: visiblePreviewText)
                    .font(.system(size: 10, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
            }
            .frame(minHeight: 96, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
            .accessibilityIdentifier("filters.cleanup.preview")
            if !previewExpanded && cleanedLines.count > 120 {
                Text(String(localized: "Showing the first 120 lines. Use View all to see the rest."))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .accessibilityIdentifier("filters.cleanup.previewSection")
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button(String(localized: "Save As New File…")) { onSaveFile() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(busy || report == nil)
                .accessibilityIdentifier("filters.cleanup.saveFile")
            Button(String(localized: "Save as Local List…")) { onSaveList() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(busy || report == nil)
                .accessibilityIdentifier("filters.cleanup.saveList")
            if busy {
                ProgressView()
                    .controlSize(.small)
            }
            Spacer()
            Button(String(localized: "Cancel")) { onCancel() }
                .controlSize(.small)
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("filters.cleanup.cancel")
        }
    }
}
