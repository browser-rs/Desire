import AppKit
import SwiftUI

/// 运营日历 ICS 导入对照 Sheet（v0.9.51 P-23）：预览只读报告，可选存为只读外部层。
struct PromotionCalendarICSImportSheet: View {
    var onChanged: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var selectedPath: String = ""
    @State private var report: PromotionCalendarICSImportCore.Report?
    @State private var errorText: String?
    @State private var layer: PromotionCalendarICSImportCore.ExternalLayer?
    @State private var message: String?
    @State private var showApplyConfirm = false
    @State private var showClearConfirm = false

    var body: some View {
        DesireSheetScaffold(
            icon: "calendar.badge.plus",
            title: String(localized: "Import Promotion Calendar (.ics)"),
            subtitle: String(localized: "Compare external events with this calendar; nothing local is changed."),
            width: 680,
            height: 600,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text(selectedPath.isEmpty ? String(localized: "No file selected") : (selectedPath as NSString).lastPathComponent)
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                        Spacer()
                        Button(String(localized: "Choose .ics…")) { chooseFile() }
                            .controlSize(.small)
                            .accessibilityIdentifier("promotion.icsImport.choose")
                    }
                    if let errorText {
                        Text(errorText)
                            .font(.system(size: 11))
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("promotion.icsImport.error")
                    }
                    if let message {
                        Text(message)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    if let report {
                        countsRow(report)
                        if !report.conflicts.isEmpty {
                            Text(String(localized: "Conflicts"))
                                .font(.system(size: 11, weight: .semibold))
                            ScrollView {
                                LazyVStack(alignment: .leading, spacing: 5) {
                                    ForEach(Array(report.conflicts.enumerated()), id: \.offset) { index, item in
                                        conflictRow(item, index: index)
                                    }
                                }
                            }
                            .frame(maxHeight: 180)
                            .accessibilityIdentifier("promotion.icsImport.conflicts")
                        }
                        if !report.invalid.isEmpty || report.counts.skippedRecurrence > 0 {
                            Text(String(format: String(localized: "Invalid %lld · recurring events skipped %lld"),
                                        Int64(report.counts.invalid), Int64(report.counts.skippedRecurrence)))
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let layer {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(String(localized: "External read-only layer"))
                                .font(.system(size: 11, weight: .semibold))
                            Text(String(format: String(localized: "%@ · %lld events"), layer.sourceName, Int64(layer.events.count)))
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
                        .accessibilityIdentifier("promotion.icsImport.layerBanner")
                    }
                    Spacer(minLength: 0)
                    HStack {
                        if layer != nil {
                            Button(String(localized: "Clear External Layer")) { showClearConfirm = true }
                                .controlSize(.small)
                                .accessibilityIdentifier("promotion.icsImport.clear")
                        }
                        Spacer()
                        Button(String(localized: "Preview")) { preview() }
                            .controlSize(.small)
                            .disabled(selectedPath.isEmpty)
                            .accessibilityIdentifier("promotion.icsImport.preview")
                        Button(String(localized: "Apply as Read-only Layer…")) { showApplyConfirm = true }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(selectedPath.isEmpty)
                            .accessibilityIdentifier("promotion.icsImport.apply")
                    }
                }
                .padding(.horizontal, 4)
                .onAppear { layer = PromotionCalendarICSImportService.externalLayer() }
            },
            footer: { EmptyView() }
        )
        .accessibilityIdentifier("promotion.icsImport.sheet")
        .confirmationDialog(String(localized: "Store these events as a read-only external layer?"),
                            isPresented: $showApplyConfirm, titleVisibility: .visible) {
            Button(String(localized: "Apply as Read-only Layer")) { apply() }
                .accessibilityIdentifier("promotion.icsImport.confirmApply")
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "Local drafts, published posts, campaigns and runbook steps are never modified."))
        }
        .confirmationDialog(String(localized: "Clear the external read-only layer?"),
                            isPresented: $showClearConfirm, titleVisibility: .visible) {
            Button(String(localized: "Clear External Layer"), role: .destructive) { clearLayer() }
                .accessibilityIdentifier("promotion.icsImport.confirmClear")
            Button(String(localized: "Cancel"), role: .cancel) {}
        }
    }

    private func countsRow(_ report: PromotionCalendarICSImportCore.Report) -> some View {
        HStack(spacing: 7) {
            chip(String(localized: "Matched"), report.counts.matched, .green)
            chip(String(localized: "Conflicts"), report.counts.conflicts, .orange)
            chip(String(localized: "New"), report.counts.new, .blue)
            chip(String(localized: "Invalid"), report.counts.invalid, .red)
            Spacer()
        }
    }

    private func chip(_ label: String, _ value: Int, _ color: Color) -> some View {
        Text("\(label) \(value)")
            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.12)))
    }

    private func conflictRow(_ item: PromotionCalendarICSImportCore.Comparison, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.orange)
                Text(item.event.summary.isEmpty ? String(localized: "Untitled") : item.event.summary)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                Spacer()
                Text(item.conflictKind?.rawValue ?? "")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(item.relatedLocalEntries.prefix(2)), id: \.id) { local in
                Text("• \(local.title) · \(Self.dateString(local.date)) · \(local.kind)")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04)))
        .accessibilityIdentifier("promotion.icsImport.row.\(index)")
    }

    private static func dateString(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: date)
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedFileTypes = ["ics"]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        selectedPath = url.path
        report = nil
        errorText = nil
        message = nil
        preview()
    }

    private func preview() {
        switch PromotionCalendarICSImportService.preview(path: selectedPath) {
        case .success(let value):
            report = value
            errorText = nil
            message = nil
        case .failure(let failure):
            report = nil
            errorText = failure.code
        }
    }

    private func apply() {
        switch PromotionCalendarICSImportService.applyExternalLayer(path: selectedPath, confirm: true) {
        case .success(let receipt):
            layer = receipt.layer
            message = String(format: String(localized: "Stored %lld read-only events."), Int64(receipt.imported))
            errorText = nil
            onChanged()
        case .failure(let failure):
            errorText = failure.code
        }
    }

    private func clearLayer() {
        switch PromotionCalendarICSImportService.clearExternalLayer(confirm: true) {
        case .success(let count):
            layer = nil
            message = String(format: String(localized: "Cleared %lld external events."), Int64(count))
            errorText = nil
            onChanged()
        case .failure(let failure):
            errorText = failure.code
        }
    }
}
