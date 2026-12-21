import AppKit
import SwiftUI

/// 剪贴板历史面板（v0.8.19 旗舰）：⌘⇧V 唤起——搜索过滤、点击回灌、
/// 逐条删除、一键清空。数据源 ClipboardHistoryStore（轮询采集）。
struct ClipboardHistoryPanel: View {
    @Environment(\.appAccent) private var appAccent: Color
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = ClipboardHistoryStore.shared

    @State private var query = ""
    @State private var copiedID: UUID?
    @State private var hoveredID: UUID?

    private var items: [ClipboardHistoryStore.Entry] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return store.entries }
        return store.entries.filter { $0.text.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "clipboard",
            title: String(localized: "Clipboard History"),
            subtitle: store.entries.isEmpty
                ? String(localized: "Recent text, links and file paths you copied")
                : String(format: String(localized: "%lld copied items · last 24 hours"),
                         Int64(store.entries.count)),
            width: 560,
            height: 600,
            scrollsContent: false,
            actions: {
                HStack(spacing: 6) {
                    Button(String(localized: "Clear All"), role: .destructive) {
                        store.clearAll()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(store.entries.isEmpty)
                    .accessibilityIdentifier("clipboard.clear")
                    Button(String(localized: "Close")) { dismissPanel() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .keyboardShortcut(.cancelAction)
                }
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    DesireSearchField(placeholder: String(localized: "Search history"), text: $query)
                        .accessibilityIdentifier("clipboard.search")
                    if items.isEmpty {
                        DesireSheetEmptyState(
                            symbol: "clipboard",
                            title: store.entries.isEmpty
                                ? String(localized: "No clipboard history yet — copy something and it lands here (24h, passwords excluded)")
                                : String(localized: "No matches"))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 4) {
                                ForEach(items) { entry in
                                    row(entry)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            },
            footer: {
                HStack(spacing: 8) {
                    Text(String(localized: "Click to copy back · passwords copied from the manager are never recorded"))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                    Spacer()
                }
            })
    }

    private func dismissPanel() { dismiss() }

    private func row(_ entry: ClipboardHistoryStore.Entry) -> some View {
        let hovered = hoveredID == entry.id
        return VStack(alignment: .leading, spacing: 4) {
            Text(entry.text)
                .font(.system(size: 12, design: entry.kind == .text ? .default : .monospaced))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                Image(systemName: kindIcon(entry.kind))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                Text(kindLabel(entry.kind))
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(appAccent)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(appAccent.opacity(0.12)))
                Text(entry.capturedAt.formatted(.relative(presentation: .named)))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                Spacer()
                if copiedID == entry.id {
                    Label(String(localized: "Copied"), systemImage: "checkmark")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(appAccent)
                } else if hovered {
                    Text(String(localized: "Click to copy"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(hovered
                      ? Color.primary.opacity(0.06)
                      : Color(nsColor: .controlBackgroundColor).opacity(0.42))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(hovered ? 0.10 : 0.055), lineWidth: 0.5)
        )
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onHover { hovering in
            if hovering {
                hoveredID = entry.id
            } else if hoveredID == entry.id {
                hoveredID = nil
            }
        }
        .contextMenu {
            Button(String(localized: "Copy Again")) { copyBack(entry) }
            Menu(String(localized: "Use in Toolbox")) {
                ForEach(ToolboxLauncher.textTools) { tool in
                    Button(tool.title) {
                        ToolboxLauncher.open(tool, text: entry.text)
                    }
                }
            }
            Button(String(localized: "Remove"), role: .destructive) {
                store.remove(id: entry.id)
            }
        }
        .onTapGesture { copyBack(entry) }
    }

    private func copyBack(_ entry: ClipboardHistoryStore.Entry) {
        store.copyBack(entry)
        copiedID = entry.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            if copiedID == entry.id { copiedID = nil }
        }
    }

    private func kindIcon(_ kind: ClipboardHistoryStore.Entry.Kind) -> String {
        switch kind {
        case .url: return "safari"
        case .path: return "folder"
        case .text: return "text.alignleft"
        }
    }

    private func kindLabel(_ kind: ClipboardHistoryStore.Entry.Kind) -> String {
        switch kind {
        case .url: return String(localized: "URL")
        case .path: return String(localized: "File")
        case .text: return String(localized: "Text")
        }
    }
}
