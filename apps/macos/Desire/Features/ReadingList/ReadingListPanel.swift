import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ReadingListPanel: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: ReadingListStore
    let onSelect: (String) -> Void
    let onClose: () -> Void
    /// 正在抓离线副本的条目（面板内小指示）。
    @State private var cachingIDs: Set<UUID> = []
    /// 搜索与筛选（v0.7.28）。
    @State private var searchText = ""
    @State private var listFilter: ReadingListFilter = .all
    /// 标签过滤 chip（v0.8.25）：nil = 全部。
    @State private var tagFilter: String?
    /// 编辑标签的条目（非 nil = 弹 sheet）。
    @State private var tagEditing: ReadingListItem?
    @State private var hoveredID: UUID?
    /// 导入 Sheet（v0.9.52 B-25）与清空确认。
    @State private var showImportSheet = false
    @State private var showClearConfirm = false
    @State private var exportError: String?

    private var filteredItems: [ReadingListItem] {
        let cached = Set(store.items.filter { store.cacheURL(for: $0.id) != nil }.map(\.id))
        return ReadingListFilter.apply(store.items, query: searchText,
                                       filter: listFilter, cachedIDs: cached,
                                       tag: tagFilter)
    }
    /// 批量摘要（v0.7.19）：进度实时观察；preference 供旁路模型调用口径
    /// （与 Agent 面板同源——AppState 持有，WhiteboardPanel 同款取法）。
    @ObservedObject private var summarizer = ReadingListSummarizer.shared
    private var preference: AgentPreferenceStore {
        AppState.live?.aiPreference ?? AgentPreferenceStore()
    }

    /// 一键全部摘要（后台；新一轮覆盖未摘要条目）。
    private func summarizeNow(urls: [String]) {
        summarizer.start(store: store, preference: preference, limit: 20,
                         force: false, urls: urls, session: nil)
    }

    /// 抓离线副本：复用已打开标签（含登录态）或后台加载；完成后落徽标。
    private func cacheNow(_ item: ReadingListItem) {
        guard !cachingIDs.contains(item.id) else { return }
        cachingIDs.insert(item.id)
        Task { @MainActor in
            defer { cachingIDs.remove(item.id) }
            guard let outcome = await ReadingListCache.capture(url: item.url, itemID: item.id) else { return }
            store.setCache(item.id, fileURL: outcome.fileURL)
        }
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "bookmark.fill",
            title: String(localized: "Reading List"),
            subtitle: store.items.isEmpty
                ? String(localized: "Saved pages to read later")
                : String(format: String(localized: "%lld saved item(s) · %lld unread"),
                         Int64(store.items.count),
                         Int64(store.items.filter { !$0.isRead }.count)),
            width: 600,
            height: 650,
            showsFooter: false,
            scrollsContent: false,
            actions: {
                HStack(spacing: 4) {
                    HoverMenu(systemName: "arrow.down.circle",
                              help: String(localized: "Offline cache options")) {
                        Toggle(String(localized: "Auto-cache new items"),
                               isOn: Binding(get: { store.autoCacheOnAdd },
                                             set: { store.autoCacheOnAdd = $0 }))
                        if !store.items.isEmpty {
                            Divider()
                            if store.cacheAllRunning {
                                Button(String(localized: "Cancel Offline Cache")) {
                                    store.cancelCacheAll()
                                }
                            } else {
                                Button(String(localized: "Cache All Offline")) {
                                    store.cacheAll()
                                }
                            }
                        }
                    }
                    .foregroundStyle(.secondary)
                    if !store.items.isEmpty {
                        Button {
                            summarizeNow(urls: [])
                        } label: {
                            if summarizer.isRunning {
                                HStack(spacing: 4) {
                                    ProgressView().controlSize(.mini)
                                    Text(verbatim: "\(summarizer.completedCount)/\(summarizer.totalCount)")
                                        .font(.system(size: 10, design: .monospaced))
                                }
                            } else {
                                Label(String(localized: "Summarize All"), systemImage: "sparkles")
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(summarizer.isRunning)
                        .help(String(localized: "Summarize saved pages in the background (needs a configured AI profile)"))
                        Menu {
                            Button(String(localized: "All Items (JSON)…")) { exportList(scope: .all, format: .json) }
                            Button(String(localized: "Current Filter (JSON)…")) { exportList(scope: .filtered, format: .json) }
                            Button(String(localized: "Unread Only (JSON)…")) { exportList(scope: .unread, format: .json) }
                            Divider()
                            Button(String(localized: "All Items (HTML)…")) { exportList(scope: .all, format: .html) }
                            Button(String(localized: "Current Filter (HTML)…")) { exportList(scope: .filtered, format: .html) }
                        } label: {
                            Label(String(localized: "Export…"), systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(store.items.isEmpty)
                        .help(String(localized: "Export titles, links, tags and summaries — no offline copies"))
                        .accessibilityIdentifier("readingList.export")
                        Button(String(localized: "Import…")) {
                            showImportSheet = true
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help(String(localized: "Import a .desire-readinglist or bookmarks HTML file"))
                        .accessibilityIdentifier("readingList.import")
                        Button(String(localized: "Clear All"), role: .destructive) {
                            showClearConfirm = true
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("readingList.clear")
                    }
                    Button(String(localized: "Close")) { onClose() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .keyboardShortcut(.cancelAction)
                }
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if !store.items.isEmpty {
                        HStack(spacing: 8) {
                            DesireSearchField(placeholder: String(localized: "Search Reading List…"),
                                              text: $searchText)
                                .accessibilityIdentifier("readingList.search")
                            Picker("Filter", selection: $listFilter) {
                                ForEach(ReadingListFilter.allCases, id: \.self) { filter in
                                    Text(filter.title).tag(filter)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(width: 190)
                        }
                    }
                    if !store.allTags().isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                tagChip(String(localized: "All Tags"), active: tagFilter == nil) {
                                    tagFilter = nil
                                }
                                ForEach(store.allTags(), id: \.self) { tag in
                                    let active = tagFilter?.caseInsensitiveCompare(tag) == .orderedSame
                                    tagChip(tag, active: active) {
                                        tagFilter = active ? nil : tag
                                    }
                                }
                            }
                        }
                    }
                    if store.items.isEmpty {
                        DesireSheetEmptyState(
                            symbol: "bookmark",
                            title: String(localized: "Reading List is Empty"),
                            message: String(localized: "Save pages for later from the toolbar or Share menu."))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if filteredItems.isEmpty {
                        DesireSheetEmptyState(
                            symbol: "magnifyingglass",
                            title: String(localized: "No Matching Items"),
                            message: String(localized: "Try a different search, filter or tag."))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 4) {
                                ForEach(filteredItems) { item in
                                    itemRow(item)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            },
            footer: {})
        .sheet(item: $tagEditing) { item in
            ReadingListTagSheet(item: item, store: store)
        }
        .sheet(isPresented: $showImportSheet) {
            ReadingListImportSheet()
        }
        .alert(String(localized: "Clear Reading List?"), isPresented: $showClearConfirm) {
            Button(String(localized: "Clear All"), role: .destructive) {
                store.clearAll()
            }
            .accessibilityIdentifier("readingList.clear.confirm")
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            let offline = store.items.filter { store.cacheURL(for: $0.id) != nil }.count
            Text(String(format: String(localized: "This removes %lld saved item(s) and %lld offline cop(ies), and deletes them from other devices."),
                        Int64(store.items.count), Int64(offline)))
        }
        .alert(String(localized: "Reading List Export Failed"), isPresented: Binding(
            get: { exportError != nil },
            set: { if !$0 { exportError = nil } })) {
            Button(String(localized: "OK"), role: .cancel) {}
        } message: {
            Text(exportError ?? "")
        }
    }

    /// 导出当前阅读列表（v0.9.52 B-25）：全部/当前筛选/仅未读，JSON 或 HTML。
    private func exportList(scope: ReadingListPortableCore.Scope, format: ReadingListPortableCore.Format) {
        let panel = NSSavePanel()
        panel.title = String(localized: "Export Reading List")
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyyMMdd"
        let ext = format == .json ? ReadingListPortableCore.fileExtension : "html"
        panel.nameFieldStringValue = "ReadingList-\(stamp.string(from: Date())).\(ext)"
        if format == .json, let type = UTType(filenameExtension: ReadingListPortableCore.fileExtension) {
            panel.allowedContentTypes = [type]
        } else {
            panel.allowedContentTypes = [.html]
        }
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let result = ReadingListPortableService.export(
            to: url, scope: scope, format: format, query: searchText,
            filter: listFilter, tag: tagFilter, overwrite: true)
        if case .failure(let failure) = result {
            exportError = failure.code
        }
    }

    private func itemRow(_ item: ReadingListItem) -> some View {
        let hovered = hoveredID == item.id
        return HStack(spacing: 10) {
            Image(systemName: item.isRead ? "circle.fill" : "circle")
                .font(.system(size: 8))
                .foregroundStyle(item.isRead ? .secondary : appAccent)

            // 阅读进度戳（记录过且未读完才显示；重开自动回到该位置）。
            if let progress = item.progress, progress > 0.02, !item.isRead {
                Text("\(Int((progress * 100).rounded()))%")
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(appAccent)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(appAccent.opacity(0.12)))
                    .help(String(localized: "Resume reading"))
            }

            if cachingIDs.contains(item.id) || store.cachingIDs.contains(item.id) {
                ProgressView()
                    .controlSize(.mini)
                    .frame(width: 12)
            } else if store.cacheFailedIDs.contains(item.id) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .help(String(localized: "Cache failed"))
            } else if store.cacheURL(for: item.id) != nil {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(appAccent.opacity(0.8))
                    .help(String(localized: "Cached offline copy"))
            }

            Button {
                let url = item.url
                onSelect(url)
                // 稍后读闭环（v0.8.11）：有进度的条目打开即标记
                // 已读的选项开启时（默认关——保守），先勾。
                if AppPrefs.defaults.bool(forKey: "readingList.autoMarkRead"),
                   let progress = item.progress, progress > 0.6, !item.isRead {
                    store.toggleRead(item.id)
                }
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .lineLimit(1)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(item.isRead ? .secondary : .primary)
                    Text(item.url)
                        .lineLimit(1)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    if let summary = item.summary, !summary.isEmpty {
                        HStack(alignment: .top, spacing: 4) {
                            Image(systemName: "text.quote")
                                .font(.system(size: 9))
                                .foregroundStyle(appAccent.opacity(0.8))
                                .padding(.top, 1)
                            Text(summary)
                                .lineLimit(2)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                    if !item.tagList.isEmpty {
                        HStack(spacing: 4) {
                            ForEach(item.tagList, id: \.self) { tag in
                                Text(tag)
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(appAccent)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(appAccent.opacity(0.12)))
                            }
                        }
                    }
                    Text(item.savedDate, style: .date)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
            .contextMenu {
                if let progress = item.progress, progress > 0.02, !item.isRead {
                    Button(String(localized: "Continue Reading (\(Int((progress * 100).rounded()))%))")) {
                        onSelect(item.url)
                    }
                }
                Button(String(localized: "Auto Mark Read at 60%: \(AppPrefs.defaults.bool(forKey: "readingList.autoMarkRead") ? "On" : "Off")")) {
                    let key = "readingList.autoMarkRead"
                    AppPrefs.defaults.set(!AppPrefs.defaults.bool(forKey: key), forKey: key)
                }
                Button(item.isRead ? String(localized: "Mark as Unread") : String(localized: "Mark as Read")) { store.toggleRead(item.id) }
                Button(String(localized: "Edit Tags…")) { tagEditing = item }
                if !store.allTags().isEmpty {
                    Menu(String(localized: "Tags")) {
                        ForEach(store.allTags(), id: \.self) { tag in
                            Button {
                                store.toggleTag(tag, for: item.id)
                            } label: {
                                if ReadingListTags.matches(tags: item.tagList, filter: tag) {
                                    Label(tag, systemImage: "checkmark")
                                } else {
                                    Text(tag)
                                }
                            }
                        }
                    }
                }
                if let cached = store.cacheURL(for: item.id) {
                    Button(String(localized: "Open Offline Copy")) {
                        onSelect("file://\(cached.path)")
                    }
                    Button(String(localized: "Remove Offline Cache")) {
                        store.clearCache(item.id)
                    }
                }
                Button(store.cacheURL(for: item.id) == nil
                       ? String(localized: "Cache for Offline")
                       : String(localized: "Re-cache for Offline")) {
                    cacheNow(item)
                }
                Button((item.summary ?? "").isEmpty
                       ? String(localized: "Summarize")
                       : String(localized: "Re-summarize")) {
                    summarizer.start(store: store,
                                     preference: preference,
                                     limit: 1,
                                     force: true,
                                     urls: [item.url],
                                     session: nil)
                }
                .disabled(summarizer.isRunning)
                Divider()
                Button("Delete", role: .destructive) { store.remove(item.id) }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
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
                hoveredID = item.id
            } else if hoveredID == item.id {
                hoveredID = nil
            }
        }
    }

    /// 标签 chip（v0.8.25）：只读展示 + 过滤切换。
    private func tagChip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? appAccent : Color.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(Capsule().fill(
                    active ? appAccent.opacity(0.14)
                           : Color(nsColor: .controlBackgroundColor).opacity(0.42)
                ))
                .overlay(Capsule().strokeBorder(
                    active ? appAccent.opacity(0.25) : Color.primary.opacity(0.055),
                    lineWidth: 0.5))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 标签编辑（v0.8.25）

/// 逗号分隔编辑标签（中英文逗号、顿号、分号都可作分隔）。
private struct ReadingListTagSheet: View {
    let item: ReadingListItem
    @ObservedObject var store: ReadingListStore
    @Environment(\.dismiss) private var dismiss
    @State private var text: String

    init(item: ReadingListItem, store: ReadingListStore) {
        self.item = item
        self.store = store
        _text = State(initialValue: item.tagList.joined(separator: ", "))
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "tag.fill",
            title: String(localized: "Tags"),
            subtitle: item.title,
            width: 440,
            height: 300,
            actions: {},
            content: {
                TextField("Separate tags with commas", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { commit() }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button(String(localized: "Save")) { commit() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                }
            })
    }

    private func commit() {
        store.setTags(ReadingListTags.parse(text), for: item.id)
        dismiss()
    }
}

#Preview {
    ReadingListPanel(store: ReadingListStore(), onSelect: { _ in }, onClose: {})
        .frame(width: 600, height: 650)
}
