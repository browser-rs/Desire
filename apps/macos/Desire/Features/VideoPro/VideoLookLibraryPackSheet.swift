import SwiftUI

struct VideoLookLibraryPackRequest: Identifiable {
    let id = UUID()
    let url: URL
}

/// 全局 Look 库导入 Sheet（v0.9.51 V-23）：预览/冲突处理/应用/一步撤销。
struct VideoLookLibraryPackSheet: View {
    let packURL: URL
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent: Color
    @State private var preview: VideoLookLibraryPackCore.Preview?
    @State private var resolutions: [Int: String] = [:]
    @State private var errorText: String?
    @State private var receipt: VideoLookLibraryPackService.ApplyReceipt?
    @State private var undoAvailable = VideoLookLibraryPackService.undoAvailable
    @State private var showConfirm = false

    var body: some View {
        DesireSheetScaffold(
            icon: "camera.filters",
            title: String(localized: "Import Global Look Library"),
            subtitle: String(localized: "LUT assets are verified by SHA-256; existing project files are never changed."),
            width: 660,
            height: 580,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    Text(packURL.lastPathComponent)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                    if let errorText {
                        Text(errorText)
                            .font(.system(size: 11))
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("video.lookpack.error")
                    }
                    if let preview {
                        HStack(spacing: 7) {
                            chip(String(localized: "New"), preview.counts.new, .green)
                            chip(String(localized: "Identical"), preview.counts.identical, .secondary)
                            chip(String(localized: "Conflict"), preview.counts.conflict, .orange)
                            chip(String(localized: "Invalid"), preview.counts.invalid, .red)
                            Spacer()
                            Text(String(format: String(localized: "Capacity %lld/%lld"), Int64(preview.capacityRemaining + libraryCount), Int64(VideoLookLibraryPackCore.maxLooks)))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(preview.entries, id: \.index) { entry in
                                    row(entry)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .frame(maxHeight: .infinity)
                        if !preview.canApply {
                            Text(String(localized: "The library does not have enough room for the new Looks."))
                                .font(.system(size: 11))
                                .foregroundStyle(.orange)
                        }
                        Text(String(localized: "Replace overwrites the existing global Look's grade and LUT."))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    } else if errorText == nil {
                        ProgressView().controlSize(.small).padding(.top, 20)
                    }
                    if let receipt {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            Text(String(format: String(localized: "Imported %lld · replaced %lld · skipped %lld"), Int64(receipt.added), Int64(receipt.replaced), Int64(receipt.skipped)))
                                .font(.system(size: 11.5))
                            Spacer()
                            if undoAvailable {
                                Button(String(localized: "Undo Import")) { undo() }
                                    .controlSize(.small)
                                    .accessibilityIdentifier("video.lookpack.undo")
                            }
                        }
                    } else {
                        HStack {
                            Spacer()
                            if undoAvailable {
                                Button(String(localized: "Undo Import")) { undo() }
                                    .controlSize(.small)
                                    .accessibilityIdentifier("video.lookpack.undo")
                            }
                            Button(String(localized: "Apply Import…")) { showConfirm = true }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .disabled(preview?.canApply != true || receipt != nil)
                                .accessibilityIdentifier("video.lookpack.apply")
                        }
                    }
                }
                .padding(.horizontal, 4)
                .onAppear { load() }
            },
            footer: { EmptyView() }
        )
        .accessibilityIdentifier("video.lookpack.sheet")
        .confirmationDialog(String(localized: "Apply this global Look library pack?"),
                            isPresented: $showConfirm, titleVisibility: .visible) {
            Button(String(localized: "Apply Import")) { apply() }
                .accessibilityIdentifier("video.lookpack.confirmApply")
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "Conflicts are skipped unless you chose Rename or Replace. You can undo once after applying."))
        }
    }

    private var libraryCount: Int { VideoLookLibraryStore.shared.looks.count }

    private func chip(_ label: String, _ value: Int, _ color: Color) -> some View {
        Text("\(label) \(value)")
            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.12)))
    }

    @ViewBuilder
    private func row(_ entry: VideoLookLibraryPackCore.PreviewEntry) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon(entry.status))
                .foregroundStyle(color(entry.status))
                .font(.system(size: 12))
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.name)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                if let code = entry.code {
                    Text(code).font(.system(size: 10, design: .monospaced)).foregroundStyle(.red)
                } else if let existing = entry.existingLookName, entry.status == .conflict {
                    Text(existing).font(.system(size: 10.5)).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if entry.status == .conflict {
                Picker("", selection: Binding(
                    get: { resolutions[entry.index] ?? "skip" },
                    set: { resolutions[entry.index] = $0 })) {
                    Text(String(localized: "Skip")).tag("skip")
                    Text(String(localized: "Rename")).tag("rename")
                    Text(String(localized: "Replace")).tag("replace")
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 106)
                .accessibilityIdentifier("video.lookpack.resolution.\(entry.index)")
            } else {
                Text(label(entry.status))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(color(entry.status))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
        .accessibilityIdentifier("video.lookpack.row.\(entry.index)")
    }

    private func icon(_ s: VideoLookLibraryPackCore.PreviewStatus) -> String {
        switch s {
        case .new: return "plus.circle.fill"
        case .identical: return "checkmark.circle"
        case .conflict: return "exclamationmark.triangle.fill"
        case .invalid: return "xmark.circle.fill"
        }
    }

    private func color(_ s: VideoLookLibraryPackCore.PreviewStatus) -> Color {
        switch s {
        case .new: return .green
        case .identical: return .secondary
        case .conflict: return .orange
        case .invalid: return .red
        }
    }

    private func label(_ s: VideoLookLibraryPackCore.PreviewStatus) -> String {
        switch s {
        case .new: return String(localized: "New")
        case .identical: return String(localized: "Identical")
        case .conflict: return String(localized: "Conflict")
        case .invalid: return String(localized: "Invalid")
        }
    }

    private func load() {
        switch VideoLookLibraryPackService.preview(packURL: packURL) {
        case .success(let value):
            preview = value
            errorText = nil
        case .failure(let failure):
            preview = nil
            errorText = failure.code
        }
    }

    private func apply() {
        guard let preview else { return }
        let needsReplace = resolutions.values.contains("replace")
        switch VideoLookLibraryPackService.apply(planID: preview.planID, confirm: true,
                                                 confirmReplace: needsReplace,
                                                 resolutions: resolutions,
                                                 expectedPackHash: preview.packHash) {
        case .success(let receipt):
            self.receipt = receipt
            undoAvailable = receipt.undoAvailable
            errorText = nil
        case .failure(let failure):
            errorText = failure.code
        }
    }

    private func undo() {
        switch VideoLookLibraryPackService.undo() {
        case .success:
            undoAvailable = VideoLookLibraryPackService.undoAvailable
            receipt = nil
            errorText = nil
        case .failure(let failure):
            errorText = failure.code
        }
    }
}
