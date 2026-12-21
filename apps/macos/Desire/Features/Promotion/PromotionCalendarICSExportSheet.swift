import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 运营日历 `.ics` 导出 Sheet（v0.9.48 P-20）：选项预览 + 纯本地写文件。
struct PromotionCalendarICSExportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var options = PromotionCalendarICSCore.Options()
    @State private var message: String?
    @State private var messageIsError = false
    @State private var exportedPath: String?

    private var preview: PromotionCalendarICSCore.Preview {
        PromotionCalendarICSService.preview(options: options)
    }

    private var dateRangeText: String? {
        guard let first = preview.firstDate, let last = preview.lastDate else { return nil }
        let fmt = DateFormatter()
        fmt.dateStyle = .medium
        fmt.timeStyle = .none
        return "\(fmt.string(from: first)) → \(fmt.string(from: last))"
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "calendar.badge.plus",
            title: String(localized: "Export Promotion Calendar (.ics)"),
            subtitle: String(localized: "Local calendar file only — no account credentials, post bodies or metrics."),
            width: 520,
            height: 460,
            scrollsContent: false,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Toggle(String(localized: "Draft posts & overdue"), isOn: $options.drafts)
                            Toggle(String(localized: "Published posts"), isOn: $options.published)
                            Toggle(String(localized: "Campaign start dates"), isOn: $options.campaigns)
                            Toggle(String(localized: "Runbook steps"), isOn: $options.runbook)
                            Toggle(String(localized: "Include completed Runbook steps"), isOn: $options.runbookDone)
                                .disabled(!options.runbook)
                        }
                        .toggleStyle(.checkbox)
                        .controlSize(.small)
                    }
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(String(format: String(localized: "%lld events · Drafts %lld · Runbook %lld · Campaigns %lld · Published %lld"),
                                        Int64(preview.counts.total), Int64(preview.counts.drafts),
                                        Int64(preview.counts.runbook), Int64(preview.counts.campaigns),
                                        Int64(preview.counts.published)))
                                .font(.system(size: 11.5, weight: .medium))
                            if let dateRangeText {
                                Text(dateRangeText)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            if preview.truncated {
                                Text(String(localized: "Only the first 5000 events are included."))
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                        }
                    }
                    if let message {
                        DesireSheetNotice(kind: messageIsError ? .error : .success, message: message)
                    }
                    if exportedPath != nil {
                        Button(String(localized: "Reveal in Finder")) {
                            if let exportedPath {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: exportedPath)])
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            },
            footer: {
                HStack {
                    Spacer()
                    Button(String(localized: "Export .ics…")) { chooseAndExport() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(preview.counts.total == 0)
                        .accessibilityIdentifier("promotion.calendar.ics.export")
                }
            }
        )
        .accessibilityIdentifier("promotion.calendar.ics.sheet")
    }

    private func chooseAndExport() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.init(filenameExtension: "ics") ?? .plainText]
        panel.nameFieldStringValue = "desire-promotion-calendar.ics"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        export(to: url.path, overwrite: true)
    }

    private func export(to path: String, overwrite: Bool) {
        switch PromotionCalendarICSService.export(path: path, options: options, overwrite: overwrite) {
        case .failure(let failure):
            if failure.code == "output-exists" {
                export(to: path, overwrite: true)
                return
            }
            messageIsError = true
            message = failure.message
            exportedPath = nil
        case .success(let receipt):
            messageIsError = false
            message = String(format: String(localized: "Exported %lld events · %@"),
                             Int64(receipt.events), receipt.path)
            exportedPath = receipt.path
        }
    }
}
