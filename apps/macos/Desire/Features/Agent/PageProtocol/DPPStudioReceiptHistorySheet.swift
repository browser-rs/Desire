import AppKit
import SwiftUI

/// Studio 本地执行回执历史（v0.9.37 F-08）：只读复核 + 显式清空，不提供重放。
struct DPPStudioReceiptHistorySheet: View {
    @ObservedObject private var store = DPPStudioReceiptHistoryStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent
    @State private var selectedID: UUID?
    @State private var confirmClear = false
    @State private var message: String?
    @State private var exporting = false

    var body: some View {
        DesireSheetScaffold(
            icon: "clock.arrow.circlepath",
            title: String(localized: "Local run history"),
            subtitle: String(localized: "Action and result only — values are never stored; history is review-only."),
            width: 800,
            height: 560,
            scrollsContent: false,
            actions: {
                Button(String(localized: "Copy Summary")) { copySummary() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(store.receipts.isEmpty)
                Button(String(localized: "Export Audit Pack…")) { exportAuditPack() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(store.receipts.isEmpty || exporting)
                    .accessibilityIdentifier("dppstudio.receipts.export")
                Button(String(localized: "Clear History…")) { confirmClear = true }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(store.receipts.isEmpty)
                    .accessibilityIdentifier("dppstudio.history.clear")
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 8) {
                    if let message {
                        DesireSheetNotice(kind: .info, message: message)
                    }
                    if store.receipts.isEmpty {
                        DesireSheetEmptyState(
                            symbol: "clock.arrow.circlepath",
                            title: String(localized: "No local Studio runs recorded."))
                    } else {
                        HStack(alignment: .top, spacing: 10) {
                            ScrollView {
                                VStack(alignment: .leading, spacing: 4) {
                                    ForEach(store.receipts) { item in
                                        Button { selectedID = item.id } label: {
                                            VStack(alignment: .leading, spacing: 2) {
                                                HStack(spacing: 5) {
                                                    Text(item.actionName)
                                                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                                        .lineLimit(1)
                                                    Text(item.ok ? String(localized: "ok") : String(localized: "blocked"))
                                                        .font(.system(size: 9.5, weight: .semibold))
                                                        .foregroundStyle(item.ok ? Color.secondary : Color.orange)
                                                    Spacer(minLength: 0)
                                                    Text(Self.timestamp(item.finishedAt))
                                                        .font(.system(size: 9, design: .monospaced))
                                                        .foregroundStyle(.tertiary)
                                                }
                                                Text("\(item.host) · \(item.code ?? "—") · postcondition \(item.postcondition)")
                                                    .font(.system(size: 9.5))
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                                Text(String(localized: "Steps: \(item.okSteps)/\(item.stepCount) ok"))
                                                    .font(.system(size: 9.5))
                                                    .foregroundStyle(.tertiary)
                                            }
                                            .padding(7)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .fill(selectedID == item.id
                                                      ? appAccent.opacity(0.14)
                                                      : Color(nsColor: .controlBackgroundColor).opacity(0.4)))
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityIdentifier("dppstudio.history.row.\(item.id.uuidString)")
                                    }
                                }
                            }
                            .frame(width: 300)
                            .frame(maxHeight: .infinity)
                            Divider()
                            ScrollView {
                                detail(store.receipts.first { $0.id == selectedID } ?? store.receipts.first)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            },
            footer: { EmptyView() }
        )
        .onAppear {
            if selectedID == nil { selectedID = store.receipts.first?.id }
        }
        .alert(String(localized: "Clear local run history?"), isPresented: $confirmClear) {
            Button(String(localized: "Clear"), role: .destructive) {
                _ = store.clear()
                selectedID = nil
                message = String(localized: "History cleared")
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "This removes local Studio execution receipts only; it does not affect pages or jobs."))
        }
        .accessibilityIdentifier("dppstudio.history.sheet")
    }
    @ViewBuilder
    private func detail(_ item: DPPStudioReceiptHistoryCore.StoredReceipt?) -> some View {
        if let item {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(item.actionName)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    Text(item.ok ? String(localized: "ok") : String(localized: "blocked"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(item.ok ? Color.secondary : Color.orange)
                    Spacer()
                    Text(String(item.planHash.prefix(12)))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                Text(item.pagePath)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text("\(Self.timestamp(item.startedAt)) → \(Self.timestamp(item.finishedAt)) · postcondition \(item.postcondition) · platformVerified false")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                if let code = item.code {
                    Text(String(localized: "Result code: \(code)"))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.orange)
                }
                if !item.steps.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(item.steps.enumerated()), id: \.offset) { _, step in
                            HStack(spacing: 6) {
                                Text("\(step.index)")
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                                    .frame(width: 18, alignment: .leading)
                                Text(step.op)
                                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                    .frame(width: 44, alignment: .leading)
                                Text(step.selector)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                Text(step.code.map { "\(step.status) · \($0)" } ?? step.status)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(step.status == "ok" ? Color.secondary : Color.orange)
                            }
                        }
                    }
                }
                Text(String(localized: "No fill/select values are stored; selectors and URLs are sanitized."))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
                Spacer(minLength: 0)
            }
        } else {
            EmptyView()
        }
    }

    private func exportAuditPack() {
        guard !exporting else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Export Here")
        guard panel.runModal() == .OK, let directory = panel.url else { return }
        exporting = true
        let result = DPPStudioReceiptExportService.export(directory: directory.path)
        exporting = false
        if result["ok"] as? Bool == true {
            let path = result["folderPath"] as? String ?? directory.path
            let count = result["receiptCount"] as? Int ?? 0
            message = String(localized: "Exported \(count) receipt(s) to \(path)")
        } else {
            message = (result["message"] as? String) ?? (result["error"] as? String)
                ?? String(localized: "Could not export receipt pack")
        }
    }

    private func copySummary() {
        let lines = store.receipts.prefix(20).map { item in
            "\(Self.timestamp(item.finishedAt)) | \(item.actionName) | \(item.host) | \(item.ok ? "ok" : "blocked") | \(item.code ?? "-") | \(item.postcondition) | steps \(item.okSteps)/\(item.stepCount)"
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
        message = String(localized: "Copied sanitized summary")
    }

    private static func timestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }
}

/// 离屏快照夹具（`dppstudioreceipts`）：固定成功/阻断/后置条件失败三态。
struct DPPStudioReceiptHistoryFixtureView: View {
    let receipts: [DPPStudioReceiptHistoryCore.StoredReceipt]

    init() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        receipts = [
            .init(actionName: "opsRefresh", host: "example.com",
                  pagePath: "https://example.com/compose", planHash: "a1b2c3d4e5f6",
                  ticketID: UUID(uuidString: "99999999-9999-4999-8999-999999999991"),
                  startedAt: now.addingTimeInterval(-120), finishedAt: now.addingTimeInterval(-119),
                  ok: true, code: nil, postcondition: "verified",
                  steps: [
                    .init(index: 1, op: "fill", selector: "#title", status: "ok", code: nil),
                    .init(index: 2, op: "select", selector: "#range", status: "ok", code: nil),
                    .init(index: 3, op: "click", selector: "#refresh", status: "ok", code: nil),
                  ], stepCount: 3, okSteps: 3, failedSteps: 0),
            .init(actionName: "opsRefresh", host: "example.com",
                  pagePath: "https://example.com/compose", planHash: "b2c3d4e5f6a1",
                  ticketID: UUID(uuidString: "99999999-9999-4999-8999-999999999992"),
                  startedAt: now.addingTimeInterval(-60), finishedAt: now.addingTimeInterval(-60),
                  ok: false, code: "plan-stale", postcondition: "not-run",
                  steps: [], stepCount: 0, okSteps: 0, failedSteps: 0),
            .init(actionName: "opsPublishDraft", host: "example.com",
                  pagePath: "https://example.com/compose", planHash: "c3d4e5f6a1b2",
                  ticketID: UUID(uuidString: "99999999-9999-4999-8999-999999999993"),
                  startedAt: now.addingTimeInterval(-30), finishedAt: now.addingTimeInterval(-29),
                  ok: false, code: "postcondition-failed", postcondition: "failed",
                  steps: [
                    .init(index: 1, op: "click", selector: "#save", status: "ok", code: nil),
                  ], stepCount: 1, okSteps: 1, failedSteps: 0),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "clock.arrow.circlepath")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Local run history"))
                        .font(.headline)
                    Text(String(localized: "Action and result only — values are never stored; history is review-only."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            ForEach(receipts) { item in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(item.actionName)
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        Text(item.ok ? String(localized: "ok") : String(localized: "blocked"))
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(item.ok ? Color.secondary : Color.orange)
                        Spacer()
                        Text(item.planHash)
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                    Text("\(item.host) · \(item.code ?? "—") · postcondition \(item.postcondition) · steps \(item.okSteps)/\(item.stepCount)")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                }
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.5)))
            }
            Text(String(localized: "No fill/select values are stored; selectors and URLs are sanitized."))
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("dppstudio.history.fixture")
    }
}
