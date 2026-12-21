import AppKit
import SwiftUI

/// 白板模板社区 sheet（v0.7.24）：拉取 index.json → 列表 → 单板导入
///（信任摘要确认，追加/替换语义与本地 .board 导入同款）。
struct BoardGallerySheet: View {
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject var store: WhiteboardStore
    let conversationID: String?
    let onClose: () -> Void

    @State private var boards: [BoardGallery.Board] = []
    @State private var isLoading = true
    @State private var errorText: String?
    @State private var statusText: String?
    @State private var importingID: String?

    var body: some View {
        DesireSheetScaffold(
            icon: "square.grid.2x2",
            title: String(localized: "白板模板社区"),
            subtitle: String(localized: "来自 desire.mankong.icu/gallery 的模板。.board 是纯数据文件（图表源码 / Markdown / 图片），不含脚本或宏。"),
            width: 520,
            height: 480,
            actions: {
                Button(String(localized: "Done")) { onClose() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if let statusText {
                        DesireSheetNotice(kind: .info, message: statusText)
                    }
                    if isLoading {
                        ProgressView(String(localized: "加载中…"))
                            .frame(maxWidth: .infinity, minHeight: 180)
                    } else if let errorText {
                        VStack(spacing: 10) {
                            DesireSheetNotice(kind: .warning, message: errorText)
                            Button(String(localized: "重试")) { load() }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 7) {
                            ForEach(boards) { board in
                                row(board)
                            }
                        }
                    }
                }
            },
            footer: { EmptyView() }
        )
        .task { load() }
    }

    private func row(_ board: BoardGallery.Board) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(board.name)
                    .font(.system(size: 13, weight: .semibold))
                Text(board.description)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let blocks = board.blocks {
                    Text("\(blocks) 块")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 8)
            SettingsCapsuleButton(
                "导入",
                isDisabled: importingID != nil,
                action: { importBoard(board) }
            )
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
    }

    private func load() {
        isLoading = true
        errorText = nil
        Task { @MainActor in
            do {
                boards = try await BoardGalleryService.fetchIndex()
            } catch {
                errorText = "社区不可达：\(error.localizedDescription)"
            }
            isLoading = false
        }
    }

    private func importBoard(_ board: BoardGallery.Board) {
        importingID = board.id
        Task { @MainActor in
            defer { importingID = nil }
            do {
                let spec = try await BoardGalleryService.fetchBoard(board)
                guard confirmImport(spec) else { return }
                statusText = "已导入「\(spec.title)」（\(spec.blocks.count) 块）✓"
            } catch {
                statusText = "导入失败：\(error.localizedDescription)"
            }
        }
    }

    /// 信任摘要确认（与本地 .board 导入同款语义）：空板=导入；非空=追加/替换。
    private func confirmImport(_ spec: WhiteboardSpec) -> Bool {
        let current = store.board(for: conversationID)
        let alert = NSAlert()
        alert.messageText = "导入社区模板"
        alert.informativeText = spec.importSummary
            + (current.blocks.isEmpty ? "" : "\n\n当前白板已有 \(current.blocks.count) 块。")
        let mode: WhiteboardImportCore.Mode?
        if current.blocks.isEmpty {
            alert.addButton(withTitle: "导入")
            alert.addButton(withTitle: "取消")
            mode = alert.runModal() == .alertFirstButtonReturn ? .new : nil
        } else {
            alert.addButton(withTitle: "追加")
            alert.addButton(withTitle: "替换")
            alert.addButton(withTitle: "取消")
            let response = alert.runModal()
            if response == .alertThirdButtonReturn {
                mode = nil
            } else if response == .alertSecondButtonReturn {
                mode = .replace
            } else {
                mode = .append
            }
        }
        guard let mode else { return false }
        switch WhiteboardImportCore.apply(current: current, incoming: spec, mode: mode) {
        case .success(let outcome):
            store.set(outcome.board, conversationID: conversationID)
            if outcome.commentsSkipped > 0 {
                statusText = "已导入「\(spec.title)」（\(spec.blocks.count) 块，评论保留 \(outcome.commentsPreserved) 跳过 \(outcome.commentsSkipped)）✓"
            } else {
                statusText = "已导入「\(spec.title)」（\(spec.blocks.count) 块）✓"
            }
            return true
        case .failure(let failure):
            statusText = "导入失败：\(failure.message)"
            return false
        }
    }
}
