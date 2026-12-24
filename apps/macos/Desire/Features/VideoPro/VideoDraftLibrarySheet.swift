import AppKit
import SwiftUI

/// VideoPro 本地草稿清单（v0.9.52 V-24）：列出未保存/工程草稿（元数据），
/// Open 载入到当前编辑器（不写工程文件）、Delete 确认删除、Clean Up 只删损坏文件。
struct VideoDraftLibrarySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject var store: VideoEditorStore
    @State private var items: [VideoDraftIndexCore.DraftItem] = []
    @State private var errorText: String?
    @State private var messageText: String?
    @State private var pendingDelete: VideoDraftIndexCore.DraftItem?
    @State private var showCleanupConfirm = false

    var body: some View {
        DesireSheetScaffold(
            icon: "tray.full",
            title: String(localized: "VideoPro Drafts"),
            subtitle: String(localized: "Local recovery drafts — opening one does not save or overwrite any project file."),
            width: 600,
            height: 500,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text(String(format: String(localized: "%lld drafts"), Int64(items.count)))
                            .font(.system(size: 12, weight: .semibold))
                        let corrupt = items.filter(\.corrupt).count
                        if corrupt > 0 {
                            Text(String(format: String(localized: "%lld corrupt file(s)"), Int64(corrupt)))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.orange)
                        }
                        Spacer()
                        if corrupt > 0 {
                            Button(String(localized: "Clean Up Corrupt…")) { showCleanupConfirm = true }
                                .controlSize(.small)
                                .accessibilityIdentifier("video.drafts.cleanup")
                        }
                        Button(String(localized: "Refresh")) { reload() }
                            .controlSize(.small)
                    }
                    if let messageText {
                        DesireSheetNotice(kind: .success, message: messageText)
                    }
                    if let errorText {
                        DesireSheetNotice(kind: .warning, message: errorText)
                    }
                    if items.isEmpty {
                        DesireSheetEmptyState(
                            symbol: "tray",
                            title: String(localized: "No drafts"),
                            message: String(localized: "Drafts appear here while editing unsaved projects."))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(items, id: \.keyHash) { item in
                                    draftRow(item)
                                }
                            }
                        }
                        .frame(maxHeight: .infinity)
                        .accessibilityIdentifier("video.drafts.list")
                    }
                }
                .padding(.horizontal, 4)
            },
            footer: { EmptyView() })
        .accessibilityIdentifier("video.drafts.sheet")
        .onAppear { reload() }
        .alert(String(localized: "Delete this draft?"), isPresented: Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } })) {
            Button(String(localized: "Delete"), role: .destructive) { confirmDelete() }
                .accessibilityIdentifier("video.drafts.deleteConfirm")
            Button(String(localized: "Cancel"), role: .cancel) { pendingDelete = nil }
        } message: {
            Text(pendingDelete.map {
                String(format: String(localized: "“%@” will be removed from local drafts. Project files and media are not affected."),
                       $0.title)
            } ?? "")
        }
        .alert(String(localized: "Remove corrupt draft files?"), isPresented: $showCleanupConfirm) {
            Button(String(localized: "Remove"), role: .destructive) { cleanup() }
                .accessibilityIdentifier("video.drafts.cleanupConfirm")
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "Only unreadable draft files are removed. Valid drafts are untouched."))
        }
    }

    private func draftRow(_ item: VideoDraftIndexCore.DraftItem) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: item.isCurrent ? "pencil.circle.fill" : "doc.text")
                .font(.system(size: 12))
                .foregroundStyle(item.isCurrent ? appAccent : Color.secondary)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.title)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    if item.isCurrent {
                        Text(String(localized: "Current"))
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.secondary.opacity(0.14)))
                    }
                    if item.corrupt {
                        Text(String(localized: "Corrupt"))
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.red)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.red.opacity(0.12)))
                    }
                }
                Text(rowSubtitle(item))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            HStack(spacing: 6) {
                Button(String(localized: "Open")) {
                    if store.loadDraftFromLibrary(keyHash: item.keyHash) {
                        dismiss()
                    } else {
                        errorText = "draft-not-found"
                        reload()
                    }
                }
                .controlSize(.small)
                .disabled(item.corrupt)
                .accessibilityIdentifier("video.drafts.open.\(item.keyHash.prefix(8))")
                Button(String(localized: "Delete…")) { pendingDelete = item }
                    .controlSize(.small)
                    .accessibilityIdentifier("video.drafts.delete.\(item.keyHash.prefix(8))")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
        .accessibilityIdentifier("video.drafts.row.\(item.keyHash.prefix(8))")
    }

    private func rowSubtitle(_ item: VideoDraftIndexCore.DraftItem) -> String {
        var parts: [String] = []
        if let modified = item.modified {
            parts.append(modified.formatted(.dateTime.month().day().hour().minute()))
        }
        parts.append(ByteCountFormatter.string(fromByteCount: Int64(item.bytes), countStyle: .file))
        if let path = item.projectPath, !path.isEmpty {
            parts.append((path as NSString).lastPathComponent)
        }
        return parts.joined(separator: " · ")
    }

    private func reload() {
        items = VideoDraftLibrary.shared.refresh(currentDraftKey: store.draftSourceKey)
    }

    private func confirmDelete() {
        guard let item = pendingDelete else { return }
        pendingDelete = nil
        if VideoDraftLibrary.remove(keyHash: item.keyHash) {
            messageText = String(localized: "Draft deleted.")
        } else {
            errorText = "draft-not-found"
        }
        reload()
    }

    private func cleanup() {
        let removed = VideoDraftLibrary.cleanCorrupt()
        messageText = String(format: String(localized: "Removed %lld corrupt file(s)."), Int64(removed))
        reload()
    }
}
