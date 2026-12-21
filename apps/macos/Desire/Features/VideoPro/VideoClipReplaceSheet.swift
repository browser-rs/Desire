import AppKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers

enum VideoClipReplaceCopy {
    static func trackKindTitle(_ kind: TimelineCore.TrackKind) -> String {
        switch kind {
        case .video: return String(localized: "Video Track")
        case .audio: return String(localized: "Audio Track")
        case .text: return String(localized: "Text Track")
        }
    }

    static func sourceKindTitle(_ kind: String) -> String {
        switch kind {
        case "image": return String(localized: "Image")
        case "audio": return String(localized: "Audio")
        default: return String(localized: "Video")
        }
    }

    static func failureText(_ failure: VideoClipReplaceCore.Failure) -> String {
        String(format: String(localized: "Replace failed: %@"), failure.rawValue)
    }

    static func allowedContentTypes(for kind: TimelineCore.TrackKind) -> [UTType] {
        switch kind {
        case .video:
            return [.movie, .video, .image]
        case .audio:
            return [.audio, .movie, .video, .audiovisualContent]
        case .text:
            return [.movie, .audio, .image]
        }
    }
}

/// 替换片段素材确认 Sheet（v0.9.45 V-17）：旧/新源、跨度校验、保留/清除提示、
/// 可选按新文件名更新标签；Replace 需确认后调用 Service（一步 undo）。
struct VideoClipReplaceSheet: View {
    @ObservedObject var store: VideoEditorStore
    let clipID: UUID
    let trackKind: TimelineCore.TrackKind
    @Environment(\.dismiss) private var dismiss

    @State private var path: String
    @State private var updateLabel = false
    @State private var plan: VideoClipReplaceCore.Plan?
    @State private var busy = false
    @State private var applying = false
    @State private var errorText: String?
    @State private var showErrorAlert = false
    @State private var receipt: VideoClipReplaceService.ReplaceReceipt?

    init(store: VideoEditorStore, clipID: UUID,
         trackKind: TimelineCore.TrackKind, path: String) {
        self.store = store
        self.clipID = clipID
        self.trackKind = trackKind
        _path = State(initialValue: path)
    }

    private var previewKey: String {
        "\(path)|\(updateLabel ? "1" : "0")"
    }

    private var clipLabel: String {
        TimelineCore.clip(store.project, withID: clipID)?.1.label ?? clipID.uuidString
    }

    private var newSourceName: String {
        URL(fileURLWithPath: (path as NSString).expandingTildeInPath).lastPathComponent
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "arrow.triangle.2.circlepath",
            title: String(localized: "Replace Media…"),
            subtitle: String(localized: "Keep the clip's timing and edits; only the source media changes."),
            width: 600,
            height: 480,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("video.clip.replace.close")
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if let receipt {
                        successView(receipt)
                    } else if let plan {
                        reviewView(plan)
                    } else if busy {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(String(localized: "Checking media…"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 160)
                    } else {
                        Text(String(localized: "Choose a media file to replace the clip source."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 160)
                    }
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("video.clip.replace.error")
                    }
                }
            },
            footer: { footer }
        )
        .accessibilityIdentifier("video.clip.replace.sheet")
        .task(id: previewKey) { await loadPreview() }
        .alert(String(localized: "Error"), isPresented: $showErrorAlert) {
            Button(String(localized: "OK"), role: .cancel) {}
        } message: {
            Text(errorText ?? "")
        }
    }

    private func reviewView(_ plan: VideoClipReplaceCore.Plan) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(VideoClipReplaceCopy.trackKindTitle(trackKind))
                    .font(.system(size: 12, weight: .semibold))
                Text(verbatim: "·")
                    .foregroundStyle(.secondary)
                Text(String(localized: "Clip"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(verbatim: clipLabel)
                    .font(.system(size: 11, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Text(VideoClipReplaceCopy.sourceKindTitle(plan.sourceKind))
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                Text(String(localized: "New source:"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(verbatim: newSourceName)
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button(String(localized: "Choose Media…")) { chooseMedia() }
                    .controlSize(.small)
                    .disabled(busy || applying)
                    .accessibilityIdentifier("video.clip.replace.pick")
            }
            HStack(spacing: 6) {
                Text(String(localized: "Required span:"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(verbatim: String(format: "%.1fs", plan.requiredSourceSpan))
                    .font(.system(size: 11.5, design: .monospaced))
                if plan.sourceKind == "image" {
                    Text(String(localized: "Still image — no duration limit"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.green)
                }
                Spacer()
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(String(localized: "Preserved:"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(String(localized: "Preserved editing: position/timing, speed, fades, volume, grade + LUT, keyframes, mask, audio FX, transitions, blend, crop, link"))
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(String(localized: "Will clear (source-derived):"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(verbatim: plan.clearedFields.joined(separator: ", "))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Toggle(String(localized: "Use new file name as clip label"), isOn: $updateLabel)
                .toggleStyle(.checkbox)
                .disabled(busy || applying)
                .accessibilityIdentifier("video.clip.replace.label")
            Spacer(minLength: 0)
        }
    }

    private func successView(_ receipt: VideoClipReplaceService.ReplaceReceipt) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text(String(localized: "Source replaced."))
                    .font(.system(size: 12, weight: .semibold))
            }
            Text(verbatim: "\(receipt.oldSource.lastPathComponent) → \(receipt.newSource.lastPathComponent)")
                .font(.system(size: 11, design: .monospaced))
                .lineLimit(2)
                .truncationMode(.middle)
            Text(verbatim: receipt.preservedFields.joined(separator: ", "))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 180, alignment: .topLeading)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if busy { ProgressView().controlSize(.small) }
            Spacer()
            Button(String(localized: "Cancel")) { dismiss() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .keyboardShortcut(.cancelAction)
            if receipt == nil {
                Button(String(localized: "Replace")) { applyReplace() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .keyboardShortcut(.defaultAction)
                    .disabled(busy || applying || plan == nil)
                    .accessibilityIdentifier("video.clip.replace.apply")
            } else {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("video.clip.replace.done")
            }
        }
    }

    @MainActor
    private func loadPreview() async {
        guard !applying else { return }
        let key = previewKey
        busy = true
        errorText = nil
        receipt = nil
        let result = await VideoClipReplaceService.preview(
            store: store, clipID: clipID, path: path, updateLabel: updateLabel)
        guard !Task.isCancelled, key == previewKey else { return }
        busy = false
        switch result {
        case .success(let value):
            plan = value
            errorText = nil
        case .failure(let failure):
            plan = nil
            errorText = VideoClipReplaceCopy.failureText(failure)
        }
    }

    private func applyReplace() {
        guard plan != nil, !applying else { return }
        applying = true
        errorText = nil
        Task { @MainActor in
            let result = await VideoClipReplaceService.apply(
                store: store, clipID: clipID, path: path,
                updateLabel: updateLabel, confirm: true)
            applying = false
            switch result {
            case .success(let value):
                receipt = value
                plan = nil
                errorText = nil
            case .failure(let failure):
                errorText = VideoClipReplaceCopy.failureText(failure)
                showErrorAlert = true
            }
        }
    }

    private func chooseMedia() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = VideoClipReplaceCopy.allowedContentTypes(for: trackKind)
        panel.message = String(localized: "Choose Media…")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        path = url.path
    }
}
