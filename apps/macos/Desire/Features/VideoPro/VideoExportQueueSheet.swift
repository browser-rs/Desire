import AppKit
import SwiftUI

/// VideoPro 导出队列管理 Sheet（v0.9.53 V-25）：查看持久化队列、取消排队/运行中、
/// 重试失败、重排被中断/取消（需负载）、清理已完成、显示产物。
struct VideoExportQueueSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject private var queue = VideoExportQueue.shared
    @State private var message: String?
    @State private var messageIsError = false

    var body: some View {
        DesireSheetScaffold(
            icon: "list.bullet.rectangle",
            title: String(localized: "Export Queue"),
            subtitle: String(localized: "Exports run one at a time. Interrupted or cancelled exports can be requeued when their saved parameters are available; finished records can be cleared without deleting files."),
            width: 760,
            height: 520,
            scrollsContent: false,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if let warning = queue.loadWarning {
                        DesireSheetNotice(kind: .warning, message: loadWarningText(warning))
                    }
                    if let message {
                        DesireSheetNotice(kind: messageIsError ? .error : .success, message: message)
                    }
                    HStack(spacing: 8) {
                        Text(String(format: String(localized: "Total %lld · Done %lld · Failed %lld · Interrupted %lld"),
                                    Int64(queue.entries.count),
                                    Int64(count("done")),
                                    Int64(count("failed")),
                                    Int64(count("interrupted"))))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("video.exportQueue.summary")
                        Spacer()
                        Button(String(localized: "Clear Finished")) { clearFinished() }
                            .controlSize(.small)
                            .disabled(count("done") + count("cancelled") == 0)
                            .accessibilityIdentifier("video.exportQueue.clearFinished")
                    }
                    if queue.entries.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "tray")
                                .font(.system(size: 22))
                                .foregroundStyle(.tertiary)
                            Text(String(localized: "No exports in the queue."))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityIdentifier("video.exportQueue.empty")
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(queue.entries) { entry in
                                    row(entry)
                                }
                            }
                        }
                        .frame(maxHeight: .infinity)
                        .accessibilityIdentifier("video.exportQueue.list")
                    }
                }
                .padding(.horizontal, 4)
            },
            footer: { HStack { Spacer() } }
        )
        .accessibilityIdentifier("video.exportQueue.sheet")
    }

    private func count(_ state: String) -> Int {
        queue.entries.filter { $0.state == state }.count
    }

    private func loadWarningText(_ warning: String) -> String {
        switch warning {
        case "corrupt-export-queue":
            return String(localized: "The saved export queue could not be read; it was reset.")
        default:
            return warning
        }
    }

    private func stateLabel(_ state: String) -> String {
        switch state {
        case "queued": return String(localized: "Queued")
        case "running": return String(localized: "Running")
        case "done": return String(localized: "Done")
        case "failed": return String(localized: "Failed")
        case "cancelled": return String(localized: "Cancelled")
        case "interrupted": return String(localized: "Interrupted")
        default: return state
        }
    }

    private func stateColor(_ state: String) -> Color {
        switch state {
        case "done": return .green
        case "failed": return .red
        case "interrupted": return .orange
        case "running", "queued": return appAccent
        default: return .secondary
        }
    }

    private func row(_ entry: VideoExportQueue.Entry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Circle()
                    .fill(stateColor(entry.state))
                    .frame(width: 7, height: 7)
                Text(stateLabel(entry.state))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(stateColor(entry.state))
                Text(entry.title)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                if !entry.presetName.isEmpty {
                    Text(entry.presetName)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let s = entry.rangeStart, let e = entry.rangeEnd {
                    Text(String(format: "%.2fs–%.2fs", s, e))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            Text(entry.destination.path)
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            if entry.state == "running", let progress = entry.progress {
                ProgressView(value: progress)
                    .frame(maxWidth: 240)
            }
            HStack(spacing: 8) {
                if let code = entry.errorCode, !code.isEmpty, entry.state == "failed" || entry.state == "interrupted" {
                    Text(code)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.orange)
                }
                if let guidance = entry.guidance, !guidance.isEmpty, guidance != "interrupted" {
                    Text(guidance)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if entry.state == "queued" || entry.state == "running" {
                    Button(String(localized: "Cancel")) { cancel(entry) }
                        .controlSize(.mini)
                        .accessibilityIdentifier("video.exportQueue.cancel.\(entry.id.uuidString)")
                }
                if entry.state == "failed" {
                    Button(String(localized: "Retry")) { retry(entry) }
                        .controlSize(.mini)
                        .accessibilityIdentifier("video.exportQueue.retry.\(entry.id.uuidString)")
                }
                if entry.state == "interrupted" || entry.state == "cancelled" {
                    Button(String(localized: "Requeue")) { requeue(entry) }
                        .controlSize(.mini)
                        .disabled(entry.retriedBy != nil || !queue.payloadAvailable(for: entry.id))
                        .accessibilityIdentifier("video.exportQueue.requeue.\(entry.id.uuidString)")
                }
                if entry.state == "done",
                   FileManager.default.fileExists(atPath: entry.destination.path) {
                    Button(String(localized: "Show in Finder")) {
                        NSWorkspace.shared.activateFileViewerSelecting([entry.destination])
                    }
                    .controlSize(.mini)
                    .accessibilityIdentifier("video.exportQueue.reveal.\(entry.id.uuidString)")
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.04)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("video.exportQueue.row.\(entry.id.uuidString)")
    }

    private func cancel(_ entry: VideoExportQueue.Entry) {
        queue.cancel(entry.id)
        message = String(localized: "Cancellation requested for the export.")
        messageIsError = false
    }

    private func retry(_ entry: VideoExportQueue.Entry) {
        switch queue.retry(jobID: entry.id) {
        case .success:
            message = String(localized: "Export retry started.")
            messageIsError = false
        case .failure(let error):
            message = error.message
            messageIsError = true
        }
    }

    private func requeue(_ entry: VideoExportQueue.Entry) {
        switch queue.requeue(jobID: entry.id) {
        case .success:
            message = String(localized: "Export requeued.")
            messageIsError = false
        case .failure(let error):
            message = error.message
            messageIsError = true
        }
    }

    private func clearFinished() {
        let removed = queue.clearFinished()
        message = String(format: String(localized: "Removed %lld finished record(s)."), Int64(removed))
        messageIsError = false
    }
}
