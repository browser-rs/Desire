//
//  SettingsView.swift
//  Desire
//
//  Created by mankong on 2026/7/5.
//

import Combine
import SwiftUI

/// Modern two-column Settings window content (System Settings.app style).
///
/// Replaces the old 4-tab `TabView` with a `NavigationSplitView`: sidebar
/// lists the sections, detail area shows the selected section's `Form`.
/// Designed to be hosted in an independent `NSWindow` (see
/// `SettingsWindowController`), so it has no `onDone` callback or fixed frame —
/// the window's traffic-light close button is the only way out.
struct SettingsView: View {
    /// 设置页选中分区的外部可写状态（桥端点写入）。
    @MainActor
    final class SettingsSectionNavigator: ObservableObject {
        static let shared = SettingsSectionNavigator()
        @Published var selected: Section = .general
    }

    enum Section: String, CaseIterable, Identifiable {
        case general
        case usageMode
        case ai
        case ball
        case pageWatch
        case sync
        case remote
        case privacy
        case network
        case autofill
        case toolbar
        case selectionActions
        case keyboardShortcuts
        case batchDownloads
        case search
        case autoplayDiagnostics
        case translation
        case storage
        case sites

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .general: "gearshape"
            case .usageMode: "rectangle.split.2x1"
            case .ai: "brain.head.profile"
            case .ball: "circle.circle"
            case .pageWatch: "eye"
            case .sync: "arrow.triangle.2.circlepath"
            // 单对象图标：`iphone.radiowaves.left.and.right` 是双设备+波纹的复合
            // 图形，在固定宽度的侧栏图标列里会被挤变形、也压不住旁边的文字。
            case .remote: "iphone"
            case .privacy: "hand.raised"
            case .network: "network"
            case .autofill: "doc.text.fill"
            case .toolbar: "slider.horizontal.3"
            case .selectionActions: "text.cursor"
            case .keyboardShortcuts: "keyboard"
            case .batchDownloads: "square.stack.3d.up"
            case .search: "text.magnifyingglass"
            case .autoplayDiagnostics: "waveform.path.ecg"
            case .translation: "character.book.closed"
            case .storage: "internaldrive"
            case .sites: "globe"
            }
        }

        var title: LocalizedStringKey {
            switch self {
            case .general: "General"
            case .usageMode: "Usage Mode"
            case .ai: "Agent"
            case .ball: "Floating Ball"
            case .pageWatch: "Page Watch"
            case .sync: "Sync"
            case .remote: "Remote"
            case .privacy: "Privacy"
            case .network: "Network"
            case .autofill: "Autofill"
            case .toolbar: "Toolbar"
            case .selectionActions: "Selection Actions"
            case .keyboardShortcuts: "Keyboard Shortcuts"
            case .batchDownloads: "Batch Downloads"
            case .search: "Search & Index"
            case .autoplayDiagnostics: "Autoplay Diagnostics"
            case .translation: "Translation"
            case .storage: "Storage"
            case .sites: "Sites"
            }
        }
    }

    @ObservedObject var settings: Settings
    @ObservedObject var aiPreference: AgentPreferenceStore
    @ObservedObject var syncStore: SyncStore
    @ObservedObject var remoteControlStore: RemoteControlStore
    @ObservedObject var contentBlocker: ContentBlockerStore
    /// 视频站广告拦截（YouTube/哔哩哔哩等的广告位与列表页广告卡片）。
    @ObservedObject var videoAdBlocker: VideoAdBlocker
    @ObservedObject var downloadStore: DownloadStore
    @ObservedObject var formAutofillStore: FormAutofillStore
    @ObservedObject var permissionStore: PermissionStore
    @ObservedObject var historyStore: HistoryStore
    @ObservedObject var privacyModeStore: PrivacyModeStore
    @ObservedObject var siteSettingsStore: SiteSettingsStore
    var shortcutStore: KeyboardShortcutStore

    /// 选中分区**提升到导航状态**（桥 `POST /settings/section` 可写）——
    /// 自动化验证设置页分区不再靠坐标点击侧栏。
    @ObservedObject private var navigator = SettingsSectionNavigator.shared
    /// 设置全文检索（v0.8.1）：命中后跳到对应分区并清空查询。
    @State private var searchQuery = ""

    var body: some View {
        content
            // 设置窗口是独立 scene：ContentView 上的 .tint(settings.accentColor)
            // 不会覆盖到这里，不补这一次的话设置里的强调色在设置窗内不生效
            // （侧栏选中、按钮胶囊都会退回系统强调色）。
            .appAccent(settings.accentColor.color)
    }

    private var settingsSearchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            TextField("Search settings…", text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .accessibilityLabel(String(localized: "Search settings"))
            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.7))
        )
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private var settingsSearchResults: some View {
        let hits = SettingsSearch.search(searchQuery)
        return Group {
            if hits.isEmpty {
                Text("No settings found.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(hits, id: \.entry.id) { hit in
                    Button {
                        if let section = Section(rawValue: hit.entry.section) {
                            navigator.selected = section
                            searchQuery = ""
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(hit.entry.title)
                                .font(.system(size: 12.5, weight: .medium))
                                .lineLimit(1)
                            HStack(spacing: 4) {
                                if let section = Section(rawValue: hit.entry.section) {
                                    Text(section.title)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                }
                                if let subtitle = hit.entry.subtitle {
                                    Text(verbatim: "· \(subtitle)")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.tertiary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .listStyle(.sidebar)
            }
        }
    }

    private var content: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                settingsSearchField
                if searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    List(Section.allCases, selection: $navigator.selected) { section in
                        // 自绘行而不是 `Label`：侧栏各 SF Symbol 的固有宽度差别很大，
                        // 系统按图标原始宽度排版时标题起始位置会参差（"远程"那一项看着
                        // 就像错位了）。固定 18pt 图标列后所有标题左边缘对齐。
                        HStack(spacing: 8) {
                            Image(systemName: section.icon)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(width: 18, alignment: .center)
                            Text(section.title)
                                .font(.system(size: 13))
                            Spacer(minLength: 0)
                        }
                        .tag(section)
                    }
                    .listStyle(.sidebar)
                } else {
                    settingsSearchResults
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 210)
            .navigationSplitViewStyle(.balanced)
        } detail: {
            // .id(selected)：切换子页时强制重建 detail——各子页内部的
            // ScrollView 结构相同（同身份会保留滚动位置），不重置的话新
            // 子页会"顶在中部"（实测 pageWatch 切入时残留 ball 页滚动）。
            detailContent
                .id(navigator.selected)
                .settingsPageBackground()
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch navigator.selected {
        case .general:
            GeneralSettingsSection(
                settings: settings,
                downloadStore: downloadStore,
                videoAdBlocker: videoAdBlocker
            )
        case .usageMode:
            UsageModeSettingsSection(store: .shared)
        case .ai:
            AgentSettingsSection(store: aiPreference)
        case .ball:
            AgentBallSettingsView()
        case .pageWatch:
            PageWatchSettingsSection()
        case .sync:
            SyncSettingsSection(store: syncStore)
        case .remote:
            RemoteSettingsSection(store: remoteControlStore, syncStore: syncStore)
        case .privacy:
            PrivacySettingsStoreSection(
                settings: settings,
                contentBlocker: contentBlocker,
                permissionStore: permissionStore,
                historyStore: historyStore,
                privacyModeStore: privacyModeStore,
                videoAdBlocker: videoAdBlocker
            )
        case .network:
            NetworkSettingsPage()
        case .autofill:
            FormAutofillSettingsView(store: formAutofillStore)
        case .toolbar:
            ToolbarSettingsSection()
        case .selectionActions:
            SelectionActionsSettingsSection()
        case .keyboardShortcuts:
            KeyboardShortcutsEditorView(store: shortcutStore)
        case .batchDownloads:
            BatchDownloadSettingsSection()
        case .search:
            SemanticIndexSettingsSection(store: .shared)
        case .autoplayDiagnostics:
            AutoplayDiagnosticsSection()
        case .translation:
            TranslationSettingsSection()
        case .storage:
            StorageSettingsSection()
        case .sites:
            SiteSettingsOverviewView(siteSettingsStore: siteSettingsStore,
                                     permissionStore: permissionStore)
        }
    }
}

private struct KeyboardShortcutsEditorView: View {
    /// The SHARED instance (SystemState) — the same object the menu commands
    /// and hidden shortcut buttons observe. The old private @StateObject here
    /// saved customizations to disk where nothing ever read them.
    @ObservedObject var store: KeyboardShortcutStore
    @State private var editing: ShortcutMapping?
    @State private var showRecorder = false
    @State private var showConflict = false
    @State private var conflicts: [ShortcutMapping] = []
    /// 速查表（v0.8.6 可发现性）：打印友好全量视图。
    @State private var showCheatSheet = false

    var body: some View {
        SettingsContainer {
            // MARK: - Header

            SettingsSection(
                title: "Keyboard Shortcuts",
                subtitle: store.filteredShortcuts.count != store.shortcuts.count
                    ? "\(store.filteredShortcuts.count) of \(store.shortcuts.count) shown."
                    : "Customize any binding. Click the current shortcut to record a new one. Re-recorded bindings apply on the next launch.",
                icon: "keyboard"
            ) {
                VStack(spacing: 10) {
                    // Search field
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        TextField("Search shortcuts…", text: $store.searchText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                        if !store.searchText.isEmpty {
                            Button {
                                store.searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        Button {
                            showCheatSheet = true
                        } label: {
                            Label("Cheat Sheet", systemImage: "list.bullet.rectangle")
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.tint)
                    }
                    .sheet(isPresented: $showCheatSheet) {
                        ShortcutCheatSheetView(store: store)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color(nsColor: .textBackgroundColor).opacity(0.7))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(Color.secondary.opacity(0.18), lineWidth: 0.5)
                    )

                    // Category filter chips
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            CategoryChip(
                                title: "All",
                                systemImage: "square.grid.2x2",
                                isSelected: store.selectedCategory == nil
                            ) {
                                store.selectedCategory = nil
                            }
                            ForEach(ShortcutMapping.Category.allCases, id: \.self) { category in
                                CategoryChip(
                                    title: category.rawValue,
                                    systemImage: category.icon,
                                    isSelected: store.selectedCategory == category
                                ) {
                                    store.selectedCategory = category
                                }
                            }
                        }
                    }
                }
                .padding(12)
            }

            // MARK: - Grouped Shortcuts

            ForEach(store.groupedShortcuts, id: \.0) { category, mappings in
                SettingsSection(
                    title: category.rawValue,
                    subtitle: "\(mappings.count) shortcut\(mappings.count == 1 ? "" : "s").",
                    icon: category.icon
                ) {
                    VStack(spacing: 0) {
                        ForEach(Array(mappings.enumerated()), id: \.element.id) { index, mapping in
                            shortcutRow(mapping)
                            if index < mappings.count - 1 {
                                SettingsRowDivider()
                            }
                        }
                    }
                }
            }

            // MARK: - Reset

            SettingsSection(
                title: "Reset",
                subtitle: "Revert every shortcut to its default binding.",
                icon: "arrow.counterclockwise"
            ) {
                HStack {
                    Spacer()
                    Button {
                        store.resetAll()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 11))
                            Text("Reset All Shortcuts")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(
                            Capsule().fill(Color.red.opacity(0.12))
                        )
                        .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
        .sheet(isPresented: $showRecorder) {
            if let mapping = editing {
                ShortcutRecorderView(shortcut: mapping) { updated in
                    conflicts = store.findConflicts(mapping: updated)
                    if conflicts.isEmpty {
                        store.update(updated)
                        showRecorder = false
                    } else {
                        showConflict = true
                    }
                } onCancel: {
                    showRecorder = false
                }
            }
        }
        .alert("Shortcut Conflict", isPresented: $showConflict) {
            Button("Cancel", role: .cancel) {
                showRecorder = true
                showConflict = false
            }
            Button("Override") {
                if let mapping = editing {
                    store.update(mapping)
                }
                showRecorder = false
                showConflict = false
            }
        } message: {
            Text("This shortcut conflicts with: \(conflicts.map { $0.commandName }.joined(separator: ", "))")
        }
    }

    @ViewBuilder
    private func shortcutRow(_ mapping: ShortcutMapping) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(mapping.commandName)
                        .font(.system(size: 12, weight: .medium))
                    if mapping.isCustomized {
                        StatusPill(text: "Custom", kind: .info)
                    }
                }
            }

            Spacer()

            Button {
                editing = mapping
                showRecorder = true
            } label: {
                ShortcutKeySequence(display: mapping.displayText)
            }
            .buttonStyle(.plain)
            .help("Click to customize")

            if mapping.isCustomized {
                Button {
                    store.resetOne(id: mapping.id)
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .background(
                            Circle().fill(Color.secondary.opacity(0.08))
                        )
                }
                .buttonStyle(.plain)
                .help("Reset to default")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 44)
    }
}

// MARK: - Category chip

private struct CategoryChip: View {
    let title: String
    let systemImage: String
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.system(size: 10, weight: .medium))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(isSelected
                          ? AnyShapeStyle(.tint.opacity(0.18))
                          : AnyShapeStyle(Color.secondary.opacity(isHovering ? 0.12 : 0.08)))
            )
            .overlay(
                Capsule()
                    .stroke(
                        isSelected
                            ? AnyShapeStyle(.tint.opacity(0.4))
                            : AnyShapeStyle(Color.secondary.opacity(0.18)),
                        lineWidth: 0.5
                    )
            )
            .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .animation(.smooth(duration: 0.15), value: isHovering)
        .animation(.smooth(duration: 0.15), value: isSelected)
    }
}

private struct ShortcutRecorderView: View {
    @State var shortcut: ShortcutMapping
    let onSave: (ShortcutMapping) -> Void
    let onCancel: () -> Void

    @State private var isRecording = false
    @State private var recordedKey = ""
    @State private var recordedFlags: UInt = 0

    var body: some View {
        VStack(spacing: 20) {
            Text("Customize Shortcut").font(.headline)
            Text(shortcut.commandName).font(.subheadline)

            if isRecording {
                Text("Press new shortcut…")
                    .font(.system(.title2, design: .monospaced))
                    .foregroundStyle(.tint)
                    .padding(12)
                    .background(Color(nsColor: .controlBackgroundColor))
                    .cornerRadius(8)
            } else {
                Button("Click to Record") {
                    isRecording = true
                }
                .buttonStyle(.borderedProminent)
            }

            Text("Current: \(shortcut.displayText)")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                Button("Cancel", action: onCancel)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                Button("Save") {
                    if !recordedKey.isEmpty {
                        shortcut.keyEquivalent = recordedKey
                        shortcut.modifierFlags = recordedFlags
                        shortcut.isCustomized = true
                    }
                    onSave(shortcut)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isRecording)
            }
        }
        .padding(24)
        .frame(width: 320)
        .background(ShortcutRecorderNSView(
            isRecording: $isRecording,
            recordedKey: $recordedKey,
            recordedFlags: $recordedFlags
        ))
    }
}

private struct ShortcutRecorderNSView: NSViewRepresentable {
    @Binding var isRecording: Bool
    @Binding var recordedKey: String
    @Binding var recordedFlags: UInt

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.isRecording = isRecording
        if isRecording {
            context.coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                guard let characters = event.charactersIgnoringModifiers else { return event }
                let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
                guard !flags.isEmpty else { return event }

                recordedKey = characters.lowercased()
                recordedFlags = flags.rawValue
                isRecording = false
                context.coordinator.monitor = nil
                return nil
            }
        } else if context.coordinator.monitor != nil {
            context.coordinator.monitor = nil
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    class Coordinator {
        var isRecording = false
        var monitor: Any?
        deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
    }
}
