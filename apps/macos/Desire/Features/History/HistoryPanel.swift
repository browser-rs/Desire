import SwiftUI

struct HistoryPanel: View {
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject var store: HistoryStore
    var onSelect: (String) -> Void
    var onClose: () -> Void

    @State private var searchText = ""
    @State private var groupMode: GroupMode = .date
    /// 去重向导（v0.8.10）：非 nil = 展示。
    @State private var dedupeGroups: [HistoryDedupePlan.DuplicateGroup]?
    /// 按域名批量清理确认（v0.8.11）：非 nil = 弹确认。
    @State private var pendingDomainWipe: (domain: String, count: Int)?
    /// 站点模式下折叠的组（v0.7.21：折叠聚合 + 站内相对时间）。
    @State private var collapsedDomains: Set<String> = []
    @State private var showClearOptions = false
    /// 批量删除（v0.7.28）：选择模式 + 选中集合。
    @State private var isSelecting = false
    @State private var selectedIDs: Set<UUID> = []
    /// 只看某站（v0.7.28）：nil = 全部。
    @State private var siteFilter: String?
    /// 云归档搜索（v0.7.28）：端到端加密的服务端历史只能在客户端解密过滤。
    @State private var archiveHits: [HistoryArchiveSearch.Hit] = []
    @State private var archiveLoading = false
    @State private var archiveError: String?
    /// 正文索引（v0.8.0）：开启后按 query 本地搜已访问页面正文。
    @ObservedObject private var contentIndex = HistoryContentStore.shared
    @State private var contentHits: [HistoryContentHit] = []
    @State private var contentSearchTask: Task<Void, Never>?
    /// 历史洞察面板（v0.8.25）。
    @State private var showInsights = false
    @State private var hoveredRowID: UUID?

    enum GroupMode: String, CaseIterable {
        case date, site, timeline
    }

    private var filtered: [HistoryEntry] {
        var result = store.entries
        if let siteFilter {
            result = result.filter { domainFromURL($0.url) == siteFilter }
        }
        guard !searchText.isEmpty else { return result }
        return result.filter {
            $0.title.localizedCaseInsensitiveContains(searchText) ||
            $0.url.localizedCaseInsensitiveContains(searchText)
        }
    }

    private func deleteSelected() {
        for id in selectedIDs { store.removeEntry(id: id) }
        selectedIDs.removeAll()
        isSelecting = false
    }

    /// 云归档检索（v0.7.28）：登录态下按需拉取并本地解密，不进本地历史库。
    private func searchArchive() {
        guard let sync = AppState.live?.syncStore else {
            archiveError = String(localized: "Cloud sync is not available.")
            return
        }
        guard case .signedIn = sync.authState else {
            archiveError = String(localized: "Sign in to sync to search the archive.")
            return
        }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        archiveLoading = true
        archiveError = nil
        Task { @MainActor in
            do {
                archiveHits = try await sync.searchArchivedHistory(query: query, limit: 50)
            } catch {
                archiveHits = []
                archiveError = error.localizedDescription
            }
            archiveLoading = false
        }
    }

    private var dateGrouped: [(String, [HistoryEntry])] {
        let cal = Calendar.current
        let now = Date()
        let todayStart = cal.startOfDay(for: now)
        guard let yesterdayStart = cal.date(byAdding: .day, value: -1, to: todayStart) else { return [] }
        guard let weekStart = cal.date(from: cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)) else { return [] }
        guard let monthStart = cal.date(byAdding: .month, value: -1, to: now) else { return [] }

        var today: [HistoryEntry] = []
        var yesterday: [HistoryEntry] = []
        var thisWeek: [HistoryEntry] = []
        var thisMonth: [HistoryEntry] = []
        var earlier: [HistoryEntry] = []

        for entry in filtered {
            if entry.timestamp >= todayStart {
                today.append(entry)
            } else if entry.timestamp >= yesterdayStart {
                yesterday.append(entry)
            } else if entry.timestamp >= weekStart {
                thisWeek.append(entry)
            } else if entry.timestamp >= monthStart {
                thisMonth.append(entry)
            } else {
                earlier.append(entry)
            }
        }

        var sections: [(String, [HistoryEntry])] = []
        if !today.isEmpty { sections.append((String(localized: "Today"), today)) }
        if !yesterday.isEmpty { sections.append((String(localized: "Yesterday"), yesterday)) }
        if !thisWeek.isEmpty { sections.append((String(localized: "This Week"), thisWeek)) }
        if !thisMonth.isEmpty { sections.append((String(localized: "This Month"), thisMonth)) }
        if !earlier.isEmpty { sections.append((String(localized: "Earlier"), earlier)) }
        return sections
    }

    /// 站点分组（v0.7.21）：聚合口径抽到纯逻辑 HistoryGrouping（与桥
    /// `/history?grouped=1` 同源）；无 host 的条目归"其它"。
    private var siteGrouped: [(String, [HistoryEntry])] {
        HistoryGrouping.byDomain(filtered).map { group in
            (group.domain.isEmpty ? String(localized: "Other") : group.domain, group.entries)
        }
    }

    // MARK: - 时间线（v0.8.6）

    /// 按天分节的 24 格小时直方图（点击小时格 → 过滤该小时段的条目，
    /// 复用 siteFilter 上方那行提示位的空间：这里直接滚动到当天条目）。
    private var timelineSection: some View {
        let buckets = HistoryTimeline.build(from: filtered)
        return VStack(spacing: 14) {
            if buckets.isEmpty {
                Text("No visits to chart")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
            } else {
                ForEach(buckets, id: \.dayKey) { bucket in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(Self.timelineDayTitle(bucket.date))
                                .font(.system(size: 11, weight: .semibold))
                            Spacer()
                            Text("\(bucket.total)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                            if let peak = bucket.peakHour, bucket.total > 0 {
                                Text(String(format: String(localized: "peak %02d:00"), peak))
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        hourBars(bucket)
                    }
                    .padding(.horizontal, 4)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    /// 24 根小时柱（高度按全天峰值归一）。hover 显示"HH:00 · N 次"。
    private func hourBars(_ bucket: HistoryTimeline.DayBucket) -> some View {
        let peak = max(1, bucket.hourly.max() ?? 1)
        return HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<24, id: \.self) { hour in
                let count = bucket.hourly[hour]
                RoundedRectangle(cornerRadius: 2)
                    .fill(count == 0 ? Color.secondary.opacity(0.15) : appAccent.opacity(0.65))
                    .frame(height: 4 + CGFloat(count) / CGFloat(peak) * 26)
                    .frame(maxHeight: 30, alignment: .bottom)
                    .help(String(format: String(localized: "%02d:00 — %d visit(s)"), hour, count))
            }
        }
        .frame(height: 32)
    }

    private static func timelineDayTitle(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return formatter.string(from: date)
    }

    private func domainFromURL(_ urlString: String) -> String? {
        URL(string: urlString)?.host
    }

    /// 站点组内的相对时间（"2 小时前"）。
    private func relativeTime(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        formatter.dateTimeStyle = .named
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    private var groupedSections: [(String, [HistoryEntry])] {
        groupMode == .date ? dateGrouped : siteGrouped
    }

    private var historySubtitle: String {
        let total = store.entries.count
        return total == 0
            ? String(localized: "Search, group and clean your local browsing history")
            : String(format: String(localized: "%lld visits · local browsing history"), Int64(total))
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "clock.arrow.circlepath",
            title: String(localized: "History"),
            subtitle: historySubtitle,
            width: 600,
            height: 640,
            showsFooter: isSelecting,
            scrollsContent: false,
            actions: {
                HStack(spacing: 4) {
                    if !store.entries.isEmpty {
                        HoverIcon(systemName: "chart.bar.xaxis",
                                  action: { showInsights = true },
                                  help: String(localized: "History insights"))
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("history.insights")
                        HoverIcon(systemName: isSelecting ? "checkmark.circle.fill" : "checkmark.circle",
                                  action: toggleSelecting,
                                  help: isSelecting ? String(localized: "Done Selecting")
                                                    : String(localized: "Select"))
                            .foregroundStyle(isSelecting ? appAccent : Color.secondary)
                            .accessibilityIdentifier("history.select")
                        HoverIcon(systemName: "arrow.triangle.merge",
                                  action: { dedupeGroups = HistoryDedupePlan.duplicateGroups(store.entries) },
                                  help: String(localized: "Merge Duplicate History"))
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("history.dedupe")
                        Divider().frame(height: 16).opacity(0.35).padding(.horizontal, 2)
                        HoverMenu(systemName: "square.and.arrow.up",
                                  help: String(localized: "Export")) {
                            Button("JSON") { store.exportJSON() }
                            Button("CSV") { store.exportCSV() }
                        }
                    }
                    HoverMenu(systemName: "square.and.arrow.down",
                              help: String(localized: "Import")) {
                        Button("JSON / CSV…") { importLight() }
                    }
                    if !store.entries.isEmpty {
                        HoverMenu(systemName: "trash",
                                  help: String(localized: "Clear History")) {
                            Button(String(localized: "Clear Today")) { clearHistory(.today) }
                            Button(String(localized: "Clear Yesterday")) { clearHistory(.yesterday) }
                            Button(String(localized: "Clear This Week")) { clearHistory(.thisWeek) }
                            Button(String(localized: "Clear This Month")) { clearHistory(.thisMonth) }
                            Divider()
                            Button(String(localized: "Clear All"), role: .destructive) {
                                store.clearAll()
                            }
                        }
                    }
                    Divider().frame(height: 16).opacity(0.35).padding(.horizontal, 2)
                    Button(String(localized: "Close"), action: onClose)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .keyboardShortcut(.cancelAction)
                        .accessibilityIdentifier("history.close")
                }
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if !store.entries.isEmpty {
                        HStack(spacing: 8) {
                            DesireSearchField(placeholder: String(localized: "Search History…"),
                                              text: $searchText)
                                .accessibilityIdentifier("history.search")
                            Picker("Group by", selection: $groupMode) {
                                Image(systemName: "calendar").tag(GroupMode.date)
                                Image(systemName: "globe").tag(GroupMode.site)
                                Image(systemName: "chart.bar").tag(GroupMode.timeline)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(width: 124)
                            .accessibilityIdentifier("history.groupMode")
                            archiveSearchButton
                        }
                    }
                    if let siteFilter {
                        siteFilterBar(siteFilter)
                    }
                    if let archiveError {
                        DesireSheetNotice(kind: .error, message: archiveError)
                            .accessibilityIdentifier("history.archive.error")
                    }
                    if let importNote {
                        DesireSheetNotice(kind: .success, message: importNote)
                            .accessibilityIdentifier("history.import.note")
                    }
                    if filtered.isEmpty && archiveHits.isEmpty && contentHits.isEmpty && !archiveLoading {
                        DesireSheetEmptyState(
                            symbol: "clock.arrow.circlepath",
                            title: searchText.isEmpty
                                ? String(localized: "No Browsing History")
                                : String(localized: "No Matching Records"),
                            message: searchText.isEmpty
                                ? String(localized: "Pages you visit will appear here.")
                                : String(localized: "Try a different search or filter."))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        historyContent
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
                    Button(String(localized: "Delete"), role: .destructive) {
                        deleteSelected()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(selectedIDs.isEmpty)
                }
            })
        .sheet(item: Binding(
            get: { dedupeGroups.map { DedupeBox(groups: $0) } },
            set: { dedupeGroups = $0?.groups })) { box in
            HistoryDedupeSheet(groups: box.groups, store: store) { completedKeys in
                dedupeGroups = nil
                _ = completedKeys
            }
        }
        .sheet(isPresented: $showInsights) {
            HistoryInsightsView(entries: store.entries)
        }
        .confirmationDialog(
            "Delete All from \"\(pendingDomainWipe?.domain ?? "")\"?",
            isPresented: Binding(
                get: { pendingDomainWipe != nil },
                set: { if !$0 { pendingDomainWipe = nil } }),
            titleVisibility: .visible
        ) {
            Button(String(localized: "Delete \(pendingDomainWipe?.count ?? 0) entrie(s)"), role: .destructive) {
                if let domain = pendingDomainWipe?.domain {
                    store.removeAll(from: domain)
                }
                pendingDomainWipe = nil
            }
            Button("Cancel", role: .cancel) { pendingDomainWipe = nil }
        } message: {
            Text("All history entries for this domain will be removed. This cannot be undone.")
        }
        .onChange(of: searchText) { _, _ in
            // 查询变了，旧的归档结果立即作废（避免看到上一词的命中）。
            archiveHits = []
            archiveError = nil
            contentSearchTask?.cancel()
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard contentIndex.isEnabled, !query.isEmpty else {
                contentHits = []
                return
            }
            contentSearchTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(220))
                guard !Task.isCancelled else { return }
                contentHits = contentIndex.search(query: query, limit: 20)
            }
        }
        .onDisappear { contentSearchTask?.cancel() }
    }

    private func toggleSelecting() {
        isSelecting.toggle()
        if !isSelecting { selectedIDs.removeAll() }
    }

    private var archiveSearchButton: some View {
        Group {
            if archiveLoading {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 28, height: 28)
            } else {
                HoverIcon(systemName: "icloud.and.arrow.down",
                          action: searchArchive,
                          disabled: searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                          help: String(localized: "Search the encrypted history archive"))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func siteFilterBar(_ domain: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "line.3.horizontal.decrease.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(appAccent)
            Text(domain)
                .font(.system(size: 11.5, weight: .medium))
                .lineLimit(1)
            Spacer(minLength: 6)
            Button {
                siteFilter = nil
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(String(localized: "Clear")))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(appAccent.opacity(0.10)))
        .overlay(Capsule().strokeBorder(appAccent.opacity(0.18), lineWidth: 0.5))
    }

    @ViewBuilder
    private var historyContent: some View {
        if groupMode == .timeline {
            ScrollView {
                timelineSection
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                if !contentHits.isEmpty {
                    Section {
                        ForEach(contentHits, id: \.record.url) { hit in
                            contentHitRow(hit)
                        }
                    } header: {
                        sectionTitleHeader(String(localized: "Found in page text"))
                    }
                }
                if archiveLoading || !archiveHits.isEmpty {
                    Section {
                        if archiveLoading {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.mini)
                                Text("Searching archive…")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 6)
                        } else {
                            ForEach(Array(archiveHits.enumerated()), id: \.offset) { _, hit in
                                cloudHitRow(hit)
                            }
                        }
                    } header: {
                        sectionTitleHeader(String(localized: "Cloud archive"))
                    }
                }
                ForEach(groupedSections, id: \.0) { sectionTitle, entries in
                    Section {
                        if groupMode != .site || !collapsedDomains.contains(sectionTitle) {
                            ForEach(entries) { entry in
                                historyEntryRow(entry, sectionTitle: sectionTitle)
                            }
                        }
                    } header: {
                        sectionHeader(sectionTitle, entries: entries)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func sectionTitleHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.vertical, 3)
    }

    private func sectionHeader(_ title: String, entries: [HistoryEntry]) -> some View {
        HStack(spacing: 6) {
            if groupMode == .site {
                Image(systemName: collapsedDomains.contains(title) ? "chevron.right" : "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            if groupMode == .site {
                Button {
                    siteFilter = title
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help("Only this site")
            }
            Text("\(entries.count)")
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(Capsule().fill(Color.primary.opacity(0.055)))
        }
        .padding(.top, 4)
        .padding(.bottom, 2)
        .contentShape(Rectangle())
        .onTapGesture {
            guard groupMode == .site else { return }
            withAnimation(.easeInOut(duration: 0.15)) {
                if collapsedDomains.contains(title) {
                    collapsedDomains.remove(title)
                } else {
                    collapsedDomains.insert(title)
                }
            }
        }
    }

    private func rowBackground(selected: Bool, hovered: Bool) -> some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(selected
                  ? appAccent.opacity(0.11)
                  : (hovered
                     ? Color.primary.opacity(0.06)
                     : Color(nsColor: .controlBackgroundColor).opacity(0.42)))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(selected
                                  ? appAccent.opacity(0.25)
                                  : Color.primary.opacity(hovered ? 0.10 : 0.055),
                                  lineWidth: 0.5)
            )
    }

    private func historyEntryRow(_ entry: HistoryEntry, sectionTitle: String) -> some View {
        let selected = selectedIDs.contains(entry.id)
        let hovered = hoveredRowID == entry.id
        return HStack(spacing: 8) {
            if isSelecting {
                Button {
                    if selected {
                        selectedIDs.remove(entry.id)
                    } else {
                        selectedIDs.insert(entry.id)
                    }
                } label: {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 15))
                        .foregroundStyle(selected ? appAccent : Color.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(selected ? String(localized: "Deselect")
                                                  : String(localized: "Select")))
            }
            EntryRow(
                title: entry.title.isEmpty ? entry.url : entry.title,
                subtitle: entry.url,
                badgeText: entry.visitCount > 1 ? "×\(entry.visitCount)" : nil,
                trailingText: groupMode == .site ? relativeTime(entry.timestamp) : nil,
                action: {
                    if isSelecting {
                        if selected {
                            selectedIDs.remove(entry.id)
                        } else {
                            selectedIDs.insert(entry.id)
                        }
                    } else {
                        onSelect(entry.url)
                    }
                })
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(rowBackground(selected: selected, hovered: hovered))
        .listRowInsets(EdgeInsets(top: 3, leading: 0, bottom: 3, trailing: 0))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .onHover { hovering in
            if hovering {
                hoveredRowID = entry.id
            } else if hoveredRowID == entry.id {
                hoveredRowID = nil
            }
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                store.removeEntry(id: entry.id)
            } label: {
                Image(systemName: "trash")
            }
        }
        .contextMenu {
            Button("Open in New Tab") { onSelect(entry.url) }
            Button("Copy Link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(entry.url, forType: .string)
            }
            Menu("Send to…") {
                Button("Whiteboard") {
                    SendTo.whiteboardNote(
                        title: entry.title,
                        content: "[\(entry.title)](\(entry.url))")
                }
                Button("Excerpts") {
                    SendTo.excerptLink(title: entry.title, url: entry.url)
                }
                Button("Agent") {
                    SendTo.agentDraft(
                        String(localized: "Take a look at this page and summarize what's worth knowing: \(entry.url)"))
                }
            }
            Divider()
            Button("Delete", role: .destructive) { store.removeEntry(id: entry.id) }
            if let domain = domainFromURL(entry.url) {
                let count = store.entries.filter {
                    domainFromURL($0.url) == domain
                }.count
                Button("Delete All from \"\(domain)\" (\(count))", role: .destructive) {
                    pendingDomainWipe = (domain, count)
                }
            }
        }
    }

    private func cloudHitRow(_ hit: HistoryArchiveSearch.Hit) -> some View {
        EntryRow(title: hit.title, subtitle: hit.url,
                 badgeText: hit.visitCount > 1 ? "×\(hit.visitCount)" : nil,
                 trailingText: relativeTime(hit.timestamp),
                 action: { onSelect(hit.url) })
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(rowBackground(selected: false, hovered: false))
            .listRowInsets(EdgeInsets(top: 3, leading: 0, bottom: 3, trailing: 0))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    private func contentHitRow(_ hit: HistoryContentHit) -> some View {
        Button {
            onSelect(hit.record.url)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(hit.record.title)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                Text(hit.record.url)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(hit.snippet)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(rowBackground(selected: false, hovered: false))
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 3, leading: 0, bottom: 3, trailing: 0))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    private typealias ClearRange = HistoryClearRange.Period

    @State private var importNote: String?

    private func importLight() {
        guard let result = store.importLightFormat() else { return }
        importNote = String(localized: "Imported \(result.added) new, merged \(result.skipped)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { importNote = nil }
    }

    private func clearHistory(_ range: ClearRange) {
        let bounds = HistoryClearRange.bounds(for: range)
        store.removeAll(from: bounds.start, to: bounds.end)
    }
}


// MARK: - 去重向导（v0.8.10）

/// sheet(item:) 载荷（DuplicateGroup 数组本身不 Identifiable）。
private struct DedupeBox: Identifiable {
    let groups: [HistoryDedupePlan.DuplicateGroup]
    var id: String { "\(groups.count)-\(groups.first?.key ?? "")" }
}

/// 历史去重向导：列出语义重复组（同规范 URL），每组一键"合并"——保留
/// 最新行、次数相加、标题取最长。全合并按钮收尾。
private struct HistoryDedupeSheet: View {
    let groups: [HistoryDedupePlan.DuplicateGroup]
    /// 完成的组 key（面板据此清理并关 sheet）。
    let onDone: ([String]) -> Void
    @ObservedObject private var store: HistoryStore
    @State private var completed: Set<String> = []
    @Environment(\.appAccent) private var appAccent: Color
    @Environment(\.dismiss) private var dismiss

    init(groups: [HistoryDedupePlan.DuplicateGroup],
         store: HistoryStore,
         onDone: @escaping ([String]) -> Void) {
        self.groups = groups
        self.onDone = onDone
        // 必须用面板的 store（同一档案桶）：此前这里新建 HistoryStore()，
        // 默认档案下列表不刷新、非默认档案下改到别的桶（v0.9.1 件 9）。
        _store = ObservedObject(wrappedValue: store)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "arrow.triangle.merge",
            title: String(localized: "Merge Duplicate History"),
            subtitle: String(format: String(localized: "%lld duplicate group(s)"),
                             Int64(groups.filter { !completed.contains($0.key) }.count)),
            width: 620,
            height: 560,
            actions: {
                Button(String(localized: "Merge All")) { mergeAll() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(completed.count == groups.count)
                    .accessibilityIdentifier("history.dedupe.mergeAll")
            },
            content: {
                if completed.count == groups.count {
                    DesireSheetEmptyState(
                        symbol: "checkmark.circle",
                        title: String(localized: "All duplicates merged"))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(groups.filter { !completed.contains($0.key) }, id: \.key) { group in
                            groupCard(group)
                        }
                    }
                }
            },
            footer: {
                HStack {
                    Spacer()
                    Button(String(localized: "Close")) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
            })
        .accessibilityIdentifier("history.dedupe.sheet")
    }

    private func groupCard(_ group: HistoryDedupePlan.DuplicateGroup) -> some View {
        let entries = store.entries
        let plan = HistoryDedupePlan.mergePlan(for: group, entries: entries)
        return VStack(alignment: .leading, spacing: 4) {
            Text(group.key)
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .lineLimit(1)
            ForEach(group.entryIDs.prefix(5), id: \.uuidString) { id in
                if let e = entries.first(where: { $0.id == id }) {
                    HStack(spacing: 6) {
                        Text(e.title.isEmpty ? e.url : e.title)
                            .font(.system(size: 10.5))
                            .lineLimit(1)
                        Spacer()
                        Text("×\(e.visitCount)")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            if let plan {
                Button(String(localized: "Merge (keep newest, ×\(plan.mergedVisitCount))")) {
                    store.applyDedupe(plan: plan, dropIDs: plan.dropIDs)
                    completed.insert(group.key)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.5))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
        )
    }

    private func mergeAll() {
        for group in groups where !completed.contains(group.key) {
            if let plan = HistoryDedupePlan.mergePlan(for: group, entries: store.entries) {
                store.applyDedupe(plan: plan, dropIDs: plan.dropIDs)
                completed.insert(group.key)
            }
        }
    }
}
