import SwiftUI

private struct FlatBookmark: Identifiable {
    let id: UUID
    let bookmark: Bookmark
    let level: Int
}

struct BookmarkPanel: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject var store: BookmarkStore
    var onSelect: (String) -> Void
    var onDelete: (Bookmark) -> Void
    var onClose: () -> Void

    @State private var searchText = ""
    @State private var editingBookmark: Bookmark?
    @State private var showEditor = false
    @State private var showNewFolder = false
    @State private var newFolderName = ""
    @State private var selectedIDs: Set<UUID> = []
    @State private var isSelecting = false
    @State private var expandedFolders: Set<UUID> = []
    @State private var hoveredRowID: UUID?
    /// 导入去重向导的待确认项（nil = 无）。仅当解析结果里有重复时才出现——
    /// 全新导入维持"直接进库"的原行为。
    @State private var pendingImport: PendingBookmarkImport?
    /// 书签健康（死链清理向导）弹层。
    @State private var showHealthSheet = false
    /// 标签过滤（v0.8.6）：nil = 不过滤；点标签条切换。
    @State private var selectedTag: String?
    /// 查找相关（v0.8.22 批二）。
    @State private var relatedRequest: SemanticRelatedRequest?
    /// 批量标签编辑 sheet（v0.8.25）。
    @State private var showBatchTags = false
    /// 库内重复扫描/合并（v0.9.5）。
    @State private var showDedupe = false
    /// 可移植导入预览（v0.9.53 B-26）。
    @State private var showPortableImport = false

    /// 可选的目标文件夹（缩进层级；根单独一项）。
    private var folderChoices: [(Bookmark, Int)] {
        store.bookmarks.flatMap { $0.flattened() }.filter { $0.0.isFolder }
    }

    private var allItems: [(Bookmark, Int)] {
        store.bookmarks.flatMap { $0.flattened() }
    }

    private var leafCount: Int { allItems.filter { $0.0.isLeaf }.count }
    private var folderCount: Int { allItems.filter { $0.0.isFolder }.count }

    private var subtitle: String {
        String(format: String(localized: "%lld bookmarks · %lld folders"),
               Int64(leafCount), Int64(folderCount))
    }

    private var isFiltering: Bool {
        selectedTag != nil || !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var flatItems: [FlatBookmark] {
        if let tag = selectedTag {
            return allItems
                .filter { $0.0.isLeaf && $0.0.tags?.contains(tag) == true }
                .map { FlatBookmark(id: $0.0.id, bookmark: $0.0, level: 0) }
        }
        guard !searchText.isEmpty else {
            return flattenBookmarks(store.bookmarks, level: 0)
        }
        return allItems.filter { item in
            item.0.title.localizedCaseInsensitiveContains(searchText) ||
            (item.0.url?.localizedCaseInsensitiveContains(searchText) ?? false) ||
            (item.0.tags?.contains { $0.localizedCaseInsensitiveContains(searchText) } ?? false)
        }.map { FlatBookmark(id: $0.0.id, bookmark: $0.0, level: $0.1) }
    }

    private func flattenBookmarks(_ bookmarks: [Bookmark], level: Int) -> [FlatBookmark] {
        var result: [FlatBookmark] = []
        for bookmark in bookmarks {
            result.append(FlatBookmark(id: bookmark.id, bookmark: bookmark, level: level))
            if bookmark.isFolder && expandedFolders.contains(bookmark.id) {
                result.append(contentsOf: flattenBookmarks(bookmark.children, level: level + 1))
            }
        }
        return result
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "bookmark.fill",
            title: String(localized: "Bookmarks"),
            subtitle: subtitle,
            width: 520,
            height: 600,
            showsFooter: isSelecting,
            scrollsContent: false,
            actions: {
                HStack(spacing: 4) {
                    HoverIcon(systemName: isSelecting ? "checkmark.circle.fill" : "checkmark.circle",
                              action: toggleSelecting,
                              help: isSelecting ? String(localized: "Done Selecting")
                                                : String(localized: "Select Multiple"))
                        .foregroundStyle(isSelecting ? appAccent : Color.secondary)
                        .accessibilityIdentifier("bookmark.select")
                    if !store.bookmarks.isEmpty {
                        HoverMenu(systemName: "ellipsis.circle",
                                  help: String(localized: "More")) {
                            Button(String(localized: "Check for Dead Links…")) {
                                showHealthSheet = true
                            }
                            Button(String(localized: "Find Duplicate Bookmarks…")) {
                                showDedupe = true
                            }
                            if store.canUndoDedupe {
                                Button(String(localized: "Undo Duplicate Merge")) {
                                    _ = store.undoDedupe()
                                }
                            }
                        }
                        .accessibilityIdentifier("bookmark.tools")
                        Divider().frame(height: 16).opacity(0.35).padding(.horizontal, 2)
                    }
                    HoverMenu(systemName: "square.and.arrow.up", help: String(localized: "Export")) {
                        Button("HTML") { store.exportToHTML() }
                        Button("JSON") { store.exportJSON() }
                        Button("CSV") { store.exportCSV() }
                    }
                    .disabled(store.bookmarks.isEmpty)
                    HoverMenu(systemName: "square.and.arrow.down", help: String(localized: "Import")) {
                        ForEach(BookmarkImportService.ImportSource.allCases) { source in
                            Button {
                                importFrom(source)
                            } label: {
                                Label(source.displayName, systemImage: source.icon)
                            }
                        }
                        Divider()
                        Button(String(localized: "Portable…")) { showPortableImport = true }
                            .accessibilityIdentifier("bookmark.import.portable")
                    }
                    Divider().frame(height: 16).opacity(0.35).padding(.horizontal, 2)
                    HoverIcon(systemName: "folder.badge.plus",
                              action: { showNewFolder = true },
                              help: String(localized: "New Folder"))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("bookmark.newFolder")
                    Button(String(localized: "Close"), action: onClose)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .keyboardShortcut(.cancelAction)
                        .accessibilityIdentifier("bookmark.close")
                }
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if !store.bookmarks.isEmpty {
                        DesireSearchField(placeholder: String(localized: "Search Bookmarks…"),
                                          text: $searchText)
                            .accessibilityIdentifier("bookmark.search")
                    }
                    if !store.allTags.isEmpty {
                        tagFilterBar
                    }
                    if flatItems.isEmpty {
                        DesireSheetEmptyState(
                            symbol: "bookmark",
                            title: searchText.isEmpty
                                ? String(localized: "No Bookmarks")
                                : String(localized: "No Matching Bookmarks"),
                            message: searchText.isEmpty
                                ? String(localized: "Bookmark pages from the toolbar to find them here.")
                                : String(localized: "Try a different title, URL or tag."))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 4) {
                                ForEach(Array(flatItems.enumerated()), id: \.element.id) { _, item in
                                    bookmarkRow(item)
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
                    Text(String(format: String(localized: "%lld selected"), Int64(selectedIDs.count)))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Menu {
                        Button(String(localized: "Root")) {
                            _ = store.move(ids: selectedIDs, toFolder: nil)
                        }
                        if !folderChoices.isEmpty { Divider() }
                        ForEach(Array(folderChoices.enumerated()), id: \.offset) { _, entry in
                            Button(String(repeating: "  ", count: entry.1) + entry.0.title) {
                                _ = store.move(ids: selectedIDs, toFolder: entry.0.id)
                            }
                        }
                    } label: {
                        Label(String(localized: "Move to…"), systemImage: "folder")
                    }
                    .menuStyle(.button)
                    .controlSize(.small)
                    .fixedSize()
                    .disabled(selectedIDs.isEmpty)
                    Button(String(localized: "Tags…")) { showBatchTags = true }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(selectedIDs.isEmpty)
                    Button(String(localized: "Delete"), role: .destructive) { deleteSelected() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(selectedIDs.isEmpty)
                }
            })
        .sheet(isPresented: $showEditor) {
            if let bookmark = editingBookmark {
                BookmarkEditor(bookmark: bookmark) { updated in
                    store.update(updated)
                    showEditor = false
                } onCancel: {
                    showEditor = false
                }
            }
        }
        .sheet(isPresented: $showNewFolder) {
            newFolderSheet
        }
        .sheet(isPresented: $showHealthSheet) {
            BookmarkHealthSheet(store: store,
                                checker: BookmarkLinkChecker.shared,
                                onClose: { showHealthSheet = false })
        }
        .sheet(item: $pendingImport) { pending in
            BookmarkImportDedupeSheet(sourceName: pending.sourceName, plan: pending.plan) {
                pendingImport = nil
            } onCommit: { keepDuplicates in
                store.saveImported(keepDuplicates ? pending.original : pending.plan.filtered)
                pendingImport = nil
            }
        }
        .sheet(isPresented: $showDedupe) {
            BookmarkDedupeSheet(store: store)
        }
        .sheet(isPresented: $showPortableImport) {
            BookmarkPortableImportSheet()
        }
        .sheet(isPresented: $showBatchTags) {
            BookmarkBatchTagsSheet(store: store, ids: selectedIDs)
        }
        .sheet(item: $relatedRequest) { SemanticRelatedSheet(request: $0) }
    }

    private var tagFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(store.allTags, id: \.self) { tag in
                    let active = selectedTag == tag
                    Button {
                        selectedTag = active ? nil : tag
                    } label: {
                        Text(tag)
                            .font(.system(size: 10.5, weight: .medium))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(active
                                ? appAccent.opacity(0.16)
                                : Color.primary.opacity(0.055)))
                            .overlay(Capsule().strokeBorder(active
                                ? appAccent.opacity(0.25)
                                : Color.primary.opacity(0.06), lineWidth: 0.5))
                            .foregroundStyle(active ? appAccent : Color.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func toggleSelecting() {
        isSelecting.toggle()
        if !isSelecting { selectedIDs.removeAll() }
    }

    private func toggleSelected(_ id: UUID) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    private func toggleExpanded(_ id: UUID) {
        withAnimation(.easeInOut(duration: 0.15)) {
            if expandedFolders.contains(id) {
                expandedFolders.remove(id)
            } else {
                expandedFolders.insert(id)
            }
        }
    }

    @ViewBuilder
    private func bookmarkRow(_ item: FlatBookmark) -> some View {
        let bookmark = item.bookmark
        let selected = selectedIDs.contains(item.id)
        let hovered = hoveredRowID == item.id
        let expanded = expandedFolders.contains(item.id)
        let canExpand = bookmark.isFolder && !bookmark.children.isEmpty && !isFiltering

        HStack(spacing: 8) {
            if canExpand {
                Button {
                    toggleExpanded(bookmark.id)
                } label: {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 14, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(expanded ? String(localized: "Collapse")
                                                   : String(localized: "Expand")))
            }
            if isSelecting {
                Button {
                    toggleSelected(item.id)
                } label: {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 15))
                        .foregroundStyle(selected ? appAccent : Color.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(selected ? String(localized: "Deselect")
                                                  : String(localized: "Select")))
            }
            iconTile(bookmark)
            VStack(alignment: .leading, spacing: 2) {
                Text(bookmark.title)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                if bookmark.isFolder {
                    Text(String(format: String(localized: "%lld items"),
                                Int64(bookmark.children.count)))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if let url = bookmark.url {
                    Text(url)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(selected
                      ? appAccent.opacity(0.11)
                      : (hovered
                         ? Color.primary.opacity(0.06)
                         : Color(nsColor: .controlBackgroundColor).opacity(0.42)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(selected
                              ? appAccent.opacity(0.25)
                              : Color.primary.opacity(hovered ? 0.10 : 0.055),
                              lineWidth: 0.5)
        )
        .padding(.leading, CGFloat(item.level) * 14)
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onHover { hovering in
            if hovering {
                hoveredRowID = item.id
            } else if hoveredRowID == item.id {
                hoveredRowID = nil
            }
        }
        .onTapGesture {
            if isSelecting {
                toggleSelected(item.id)
            } else if bookmark.isFolder {
                if canExpand { toggleExpanded(bookmark.id) }
            } else if let url = bookmark.url {
                onSelect(url)
            }
        }
        .contextMenu {
            if let url = bookmark.url {
                Button("Open in New Tab") { onSelect(url) }
                Button("Copy Link") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(url, forType: .string)
                }
                Menu("Send to…") {
                    Button("Whiteboard") {
                        SendTo.whiteboardNote(
                            title: bookmark.title,
                            content: "[\(bookmark.title)](\(url))")
                    }
                    Button("Excerpts") {
                        SendTo.excerptLink(title: bookmark.title, url: url)
                    }
                    Button("Agent") {
                        SendTo.agentDraft(
                            String(localized: "Take a look at this page and summarize what's worth knowing: \(url)"))
                    }
                }
                Button(String(localized: "Find Related")) {
                    let tags = (bookmark.tags ?? []).joined(separator: " ")
                    relatedRequest = SemanticRelatedRequest(
                        title: bookmark.title,
                        query: [bookmark.title, tags].joined(separator: " "),
                        excludingID: "bookmark:\(bookmark.id.uuidString)")
                }
                Divider()
            }
            Button("Edit…") { startEditing(bookmark) }
            Button("Delete", role: .destructive) { onDelete(bookmark) }
        }
    }

    private func iconTile(_ bookmark: Bookmark) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(bookmark.isFolder
                      ? appAccent.opacity(0.12)
                      : Color.primary.opacity(0.055))
            if bookmark.isFolder {
                Image(systemName: "folder.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(appAccent)
            } else if let url = bookmark.url {
                FaviconView(urlString: url, size: 16)
            } else {
                Image(systemName: "bookmark")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 28, height: 28)
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
        )
    }

    private var newFolderSheet: some View {
        DesireSheetScaffold(
            icon: "folder.badge.plus",
            title: String(localized: "New Folder"),
            subtitle: String(localized: "Create a folder to organize bookmarks."),
            width: 390,
            height: 230,
            actions: {},
            content: {
                VStack(alignment: .leading, spacing: 8) {
                    Text(String(localized: "Folder Name"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField("", text: $newFolderName,
                              prompt: Text(String(localized: "Folder Name")))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5))
                        .onSubmit { createFolderFromSheet() }
                        .accessibilityIdentifier("bookmark.newFolder.name")
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) {
                        newFolderName = ""
                        showNewFolder = false
                    }
                    .keyboardShortcut(.cancelAction)
                    Button(String(localized: "Create")) { createFolderFromSheet() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                        .accessibilityIdentifier("bookmark.newFolder.create")
                }
            })
    }

    private func createFolderFromSheet() {
        let name = newFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        store.addFolder(title: name.isEmpty ? String(localized: "New Folder") : name)
        newFolderName = ""
        showNewFolder = false
    }

    private func startEditing(_ bookmark: Bookmark) {
        editingBookmark = bookmark
        showEditor = true
    }

    private func deleteSelected() {
        for id in selectedIDs {
            if let bookmark = store.bookmarks.find(where: { $0.id == id }) {
                store.remove(bookmark)
            }
        }
        selectedIDs.removeAll()
    }

    private func importFrom(_ source: BookmarkImportService.ImportSource) {
        guard let bookmarks = BookmarkImportService.importBookmarks(from: source),
              !bookmarks.isEmpty else { return }
        let plan = BookmarkImportDedupe.plan(incoming: bookmarks,
                                             existingURLs: store.importedURLSet())
        guard plan.hasDuplicates else {
            store.saveImported(bookmarks)
            return
        }
        pendingImport = PendingBookmarkImport(sourceName: source.displayName,
                                              original: bookmarks, plan: plan)
    }
}

/// 去重向导的待确认载荷（面板私有；sheet(item:) 需要 Identifiable）。
private struct PendingBookmarkImport: Identifiable {
    let id = UUID()
    let sourceName: String
    let original: [Bookmark]
    let plan: BookmarkImportDedupe.Plan
}

private struct BookmarkEditor: View {
    @State var bookmark: Bookmark
    let onSave: (Bookmark) -> Void
    let onCancel: () -> Void

    var body: some View {
        DesireSheetScaffold(
            icon: bookmark.isFolder ? "folder.fill" : "bookmark.fill",
            title: bookmark.isFolder
                ? String(localized: "Edit Folder")
                : String(localized: "Edit Bookmark"),
            subtitle: String(localized: "Changes are saved to this profile's bookmarks."),
            width: 460,
            height: bookmark.isLeaf ? CGFloat(410) : CGFloat(280),
            actions: {},
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    field(String(localized: "Name")) {
                        TextField("Name", text: $bookmark.title)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12.5))
                    }
                    if bookmark.isLeaf {
                        field(String(localized: "URL")) {
                            TextField("URL", text: Binding(
                                get: { bookmark.url ?? "" },
                                set: { bookmark.url = $0.isEmpty ? nil : $0 }
                            ))
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12.5))
                        }
                        field(String(localized: "Tags")) {
                            TextField("tag1, tag2", text: Binding(
                                get: { bookmark.tags?.joined(separator: ", ") ?? "" },
                                set: { newValue in
                                    let parts = newValue
                                        .split(separator: ",")
                                        .map { $0.trimmingCharacters(in: .whitespaces) }
                                        .filter { !$0.isEmpty }
                                    bookmark.tags = parts.isEmpty ? nil : parts
                                }
                            ))
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12.5))
                        }
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel"), action: onCancel)
                        .keyboardShortcut(.cancelAction)
                    Button(String(localized: "Save")) { onSave(bookmark) }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                }
            })
    }

    @ViewBuilder
    private func field<Content: View>(_ label: String,
                                      @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            content()
        }
    }
}

// MARK: - 批量标签编辑（v0.8.25）

/// 对选中书签加 / 删 / 替换标签。逗号（中英文）、顿号、分号都可作分隔。
private struct BookmarkBatchTagsSheet: View {
    enum Mode: String, CaseIterable, Identifiable {
        case add, remove, replace
        var id: String { rawValue }
        var title: String {
            switch self {
            case .add: return String(localized: "Add")
            case .remove: return String(localized: "Remove")
            case .replace: return String(localized: "Replace")
            }
        }
    }

    @ObservedObject var store: BookmarkStore
    let ids: Set<UUID>
    @Environment(\.dismiss) private var dismiss
    @State private var mode: Mode = .add
    @State private var text = ""

    var body: some View {
        DesireSheetScaffold(
            icon: "tag.fill",
            title: String(localized: "Tags for \(ids.count) bookmark(s)"),
            subtitle: String(localized: "Add, remove or replace tags on the selected bookmarks."),
            width: 440,
            height: 330,
            actions: {},
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Action", selection: $mode) {
                        ForEach(Mode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    TextField("tag1, tag2", text: $text)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5))
                        .onSubmit { apply() }
                    Text(String(localized: "Separate tags with commas, 、 or ;"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button(String(localized: "Apply")) { apply() }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                }
            })
    }

    private func apply() {
        let tags = BookmarkBatchEdit.parseTags(text)
        switch mode {
        case .add: store.addTags(tags, toIDs: ids)
        case .remove: store.removeTags(tags, fromIDs: ids)
        case .replace: store.setTags(tags, forIDs: ids)
        }
        dismiss()
    }
}

#Preview {
    BookmarkPanel(store: BookmarkStore(), onSelect: { _ in }, onDelete: { _ in }, onClose: {})
        .frame(width: 520, height: 600)
}
