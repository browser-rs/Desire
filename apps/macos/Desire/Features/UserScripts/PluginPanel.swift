//
//  PluginPanel.swift
//  Desire
//
//  Created by mankong on 2026/7/5.
//

import SwiftUI
import UniformTypeIdentifiers

/// Independent Plugins window content.
///
/// Hosted in `PluginsWindowController`'s `NSWindow` (no `onClose` callback —
/// the window's traffic-light close button is the only way out).
/// Lists plugins grouped by Enabled / Disabled with a count badge in the
/// header. `PluginEditor` is presented as a sheet.
struct PluginPanel: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent
    @ObservedObject var store: PluginStore
    @StateObject private var catalog = PluginCatalogStore()

    @State private var showImportPicker = false
    @State private var importError: String?
    @State private var activeSheet: PluginSheet?
    @State private var query = ""
    @State private var hoveredID: UUID?

    private var visiblePlugins: [Plugin] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return store.plugins }
        return store.plugins.filter { plugin in
            plugin.name.localizedCaseInsensitiveContains(trimmed)
                || plugin.description.localizedCaseInsensitiveContains(trimmed)
                || plugin.author.localizedCaseInsensitiveContains(trimmed)
                || plugin.urlPatterns.contains { $0.localizedCaseInsensitiveContains(trimmed) }
        }
    }

    private var enabledPlugins: [Plugin] { visiblePlugins.filter { $0.isEnabled } }
    private var disabledPlugins: [Plugin] { visiblePlugins.filter { !$0.isEnabled } }

    private struct PendingInstall: Identifiable {
        let id = UUID()
        let url: URL
        let inspection: MSExInstaller.Inspection
    }

    private enum PluginSheet: Identifiable {
        case install(PendingInstall)
        case permissions(Plugin)
        case editor(Plugin)
        case history(Plugin)
        case catalog

        var id: String {
            switch self {
            case .install(let pending): "install-\(pending.id.uuidString)"
            case .permissions(let plugin): "permissions-\(plugin.id.uuidString)"
            case .editor(let plugin): "editor-\(plugin.id.uuidString)"
            case .history(let plugin): "history-\(plugin.id.uuidString)"
            case .catalog: "catalog"
            }
        }
    }

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor).ignoresSafeArea()
            VStack(spacing: 0) {
                toolbar
                Divider().opacity(0.5)
                if store.plugins.isEmpty {
                    emptyState
                } else if visiblePlugins.isEmpty {
                    noResultsState
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            if !enabledPlugins.isEmpty {
                                pluginSection(title: String(localized: "Enabled"),
                                              plugins: enabledPlugins)
                            }
                            if !disabledPlugins.isEmpty {
                                pluginSection(title: String(localized: "Disabled"),
                                              plugins: disabledPlugins)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                    }
                }
            }
        }
        .frame(minWidth: 680, minHeight: 460)
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .install(let pending):
                PluginInstallSheet(
                    inspection: pending.inspection,
                    onCancel: { activeSheet = nil },
                    onInstall: { performInstall(pending) })
            case .permissions(let plugin):
                PluginPermissionSheet(plugin: plugin, store: store,
                                      onClose: { activeSheet = nil })
            case .editor(let plugin):
                PluginEditor(plugin: plugin, store: store)
            case .history(let plugin):
                PluginHistorySheet(plugin: plugin, store: store)
            case .catalog:
                PluginCatalogSheet(catalog: catalog, store: store)
            }
        }
        .fileImporter(isPresented: $showImportPicker, allowedContentTypes: [.json, .desirePlugin]) { result in
            switch result {
            case .success(let url):
                if let plugin = store.importPlugin(from: url) {
                    store.add(plugin)
                } else {
                    importError = String(localized: "Failed to import plugin: invalid file format")
                }
            case .failure(let error):
                importError = error.localizedDescription
            }
        }
        .alert("Import Failed", isPresented: .init(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
            Button("OK") { importError = nil }
        } message: {
            Text(importError ?? "")
        }
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            DesireSearchField(placeholder: String(localized: "Search plugins"), text: $query)
                .frame(width: 210)
            Text("\(store.plugins.count)")
                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(Color.primary.opacity(0.07)))
                .accessibilityLabel(Text(String(format: String(localized: "%lld plugins"), Int64(store.plugins.count))))
            Spacer(minLength: 8)
            Button {
                addNewPlugin()
            } label: {
                Label(String(localized: "Add"), systemImage: "plus")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .accessibilityIdentifier("plugin.add")
            Button {
                showImportPicker = true
            } label: {
                Label(String(localized: "Import"), systemImage: "square.and.arrow.down")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .accessibilityIdentifier("plugin.import")
            Button {
                installPackage()
            } label: {
                Label(String(localized: "Install Package"), systemImage: "shippingbox")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .accessibilityIdentifier("plugin.installPackage")
            Button {
                activeSheet = .catalog
            } label: {
                Label(String(localized: "Extension Catalog"), systemImage: "square.grid.2x2")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(String(localized: "Extension Catalog"))
            .accessibilityIdentifier("plugin.catalog")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var emptyState: some View {
        DesireSheetEmptyState(
            symbol: "puzzlepiece.extension",
            title: String(localized: "No Plugins"),
            message: String(localized: "Add a plugin, import a .desireplugin, or install an extension package."),
            actionTitle: String(localized: "Add Plugin"),
            action: { addNewPlugin() })
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var noResultsState: some View {
        DesireSheetEmptyState(
            symbol: "magnifyingglass",
            title: String(localized: "No Matching Plugins"),
            message: String(localized: "Try a different name, author or site pattern."))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func pluginSection(title: String, plugins: [Plugin]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("\(plugins.count)")
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.primary.opacity(0.06)))
                Spacer()
            }
            .padding(.horizontal, 2)
            ForEach(plugins) { plugin in
                pluginRow(plugin)
            }
        }
    }

    private func addNewPlugin() {
        let plugin = Plugin(
            name: String(localized: "New Plugin"),
            jsCode: "// Plugin JavaScript code\nconsole.log('Desire plugin loaded');"
        )
        store.add(plugin)
        activeSheet = .editor(plugin)
    }

    /// 扩展包装载：.msex（Chrome MV3 子集）与 Safari 扩展包（目录 /
    /// .safariextension / zip·crx·xpi）共用 MSExInstaller 管线，落地为 Plugin。
    /// v0.9.7 件 ①-2：先预检（权限/哈希）→ 确认页 → 才写库。
    private func installPackage() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = String(localized: "Choose a .msex package or an extension package containing manifest.json (folder / zip / crx / xpi)")
        // 非阻塞（PERF-6）：runModal 冻结整个 app（Agent 回合/远程全停）。
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let inspection = try MSExInstaller.inspect(from: url, store: self.store)
                activeSheet = .install(PendingInstall(url: url, inspection: inspection))
            } catch {
                importError = error.localizedDescription
            }
        }
    }

    private func performInstall(_ pending: PendingInstall) {
        activeSheet = nil
        do {
            let source = MSExInstaller.InstallSource(
                kind: "local", url: pending.url.path,
                expectedHash: pending.inspection.packageHash,
                signatureVerified: false, trustConfirmed: true)
            if pending.inspection.isDirectory {
                _ = try MSExInstaller.installSafariPackage(
                    from: pending.url, store: store, source: source)
            } else {
                _ = try MSExInstaller.install(
                    from: pending.url, store: store, source: source)
            }
        } catch {
            importError = error.localizedDescription
        }
    }

    private func pluginRow(_ plugin: Plugin) -> some View {
        let hovered = hoveredID == plugin.id
        return HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(plugin.isEnabled
                          ? appAccent.opacity(0.13)
                          : Color.primary.opacity(0.05))
                Image(systemName: plugin.icon ?? "puzzlepiece.extension.fill")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(plugin.isEnabled ? appAccent : Color.secondary)
            }
            .frame(width: 40, height: 40)
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
            )

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(plugin.name)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text("v\(plugin.version)")
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(Color.primary.opacity(0.055)))
                    if isUnsigned(plugin) {
                        Text("Unsigned")
                            .font(.system(size: 9.5, weight: .semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Color.orange.opacity(0.14)))
                            .foregroundStyle(.orange)
                    }
                    if plugin.pinned == true {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 8.5))
                            .foregroundStyle(.tertiary)
                            .help(String(localized: "Pinned to toolbar"))
                    }
                }
                if !plugin.description.isEmpty {
                    Text(plugin.description)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    if !plugin.author.isEmpty {
                        Label("by \(plugin.author)", systemImage: "person")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                    if !plugin.urlPatterns.isEmpty {
                        Label(plugin.urlPatterns.joined(separator: ", "), systemImage: "globe")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                    ForEach(plugin.commands?.filter { $0.key != nil } ?? [], id: \.name) { command in
                        Label("\(command.description) · \(ExtensionCommandsCore.display(command.key ?? ""))",
                              systemImage: "command")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
            }

            Spacer(minLength: 8)

            Toggle("", isOn: Binding(
                get: { plugin.isEnabled },
                set: { enabled in
                    var p = plugin
                    p.isEnabled = enabled
                    store.update(p)
                }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            .help(plugin.isEnabled ? String(localized: "Disable") : String(localized: "Enable"))
            .accessibilityLabel(Text(plugin.name))

            HStack(spacing: 2) {
                if plugin.optionsPage != nil {
                    HoverIcon(systemName: "gearshape",
                              action: { ExtensionOptionsWindowController.shared.open(pluginID: plugin.id) },
                              help: String(localized: "Options"))
                        .foregroundStyle(.secondary)
                }
                if hasPermissions(plugin) {
                    HoverIcon(systemName: "shield.lefthalf.filled",
                              action: { activeSheet = .permissions(plugin) },
                              help: String(localized: "Permissions"))
                        .foregroundStyle(.secondary)
                }
                HoverIcon(systemName: "clock.arrow.circlepath",
                          action: { activeSheet = .history(plugin) },
                          help: String(localized: "History"))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("plugin.history.open.\(plugin.id.uuidString)")
                HoverIcon(systemName: "pencil",
                          action: { activeSheet = .editor(plugin) },
                          help: String(localized: "Edit"))
                    .foregroundStyle(.secondary)
                HoverIcon(systemName: "square.and.arrow.up",
                          action: { exportPlugin(plugin) },
                          help: String(localized: "Export"))
                    .foregroundStyle(.secondary)
                HoverIcon(systemName: "trash",
                          action: { store.remove(plugin) },
                          help: String(localized: "Delete"))
                    .foregroundStyle(.red.opacity(0.85))
            }
            .padding(.top, 1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(hovered
                      ? Color.primary.opacity(0.06)
                      : Color(nsColor: .controlBackgroundColor).opacity(0.50))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(hovered ? 0.12 : 0.06), lineWidth: 0.5)
        )
        .onHover { hovering in
            if hovering {
                hoveredID = plugin.id
            } else if hoveredID == plugin.id {
                hoveredID = nil
            }
        }
    }

    private func hasPermissions(_ plugin: Plugin) -> Bool {
        !(plugin.permissions ?? []).isEmpty || !(plugin.hostPermissions ?? []).isEmpty
    }

    private func isUnsigned(_ plugin: Plugin) -> Bool {
        guard plugin.packageHash != nil, plugin.signatureVerified != true else { return false }
        return plugin.sourceKind != "bundled" && plugin.sourceKind != "builtin"
    }

    private func exportPlugin(_ plugin: Plugin) {
        guard let url = store.exportPlugin(plugin) else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(plugin.name).desireplugin"
        panel.allowedContentTypes = [.desirePlugin]
        panel.begin { response in
            if response == .OK, let dest = panel.url {
                try? FileManager.default.copyItem(at: url, to: dest)
                try? FileManager.default.removeItem(at: url)
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }
}

private struct PluginEditor: View {
    /// Local editable copy of the plugin. Edited in place by the form
    /// fields; only persisted via `store.update(...)` when the user clicks
    /// Save. Cancel simply dismisses without writing, fixing the previous
    /// bug where Cancel also called `store.update(plugin)`.
    @State private var editablePlugin: Plugin
    @ObservedObject var store: PluginStore
    @State private var urlPatternsText: String
    @State private var excludePatternsText: String
    @State private var errorText: String?
    @Environment(\.dismiss) private var dismiss

    init(plugin: Plugin, store: PluginStore) {
        _editablePlugin = State(initialValue: plugin)
        self.store = store
        _urlPatternsText = State(initialValue: plugin.urlPatterns.joined(separator: "\n"))
        _excludePatternsText = State(initialValue: plugin.excludePatterns.joined(separator: "\n"))
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "pencil",
            title: String(localized: "Edit Plugin"),
            subtitle: editablePlugin.name,
            width: 640,
            height: 660,
            actions: {},
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                            .accessibilityIdentifier("plugin.history.save.error")
                    }
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                labeledField(String(localized: "Name")) {
                                    TextField("Name", text: $editablePlugin.name)
                                }
                                labeledField(String(localized: "Version")) {
                                    TextField("Version", text: $editablePlugin.version)
                                        .frame(width: 70)
                                }
                                labeledField(String(localized: "Author")) {
                                    TextField("Author", text: $editablePlugin.author)
                                }
                            }
                            labeledField(String(localized: "Description")) {
                                TextField("Description", text: $editablePlugin.description)
                            }
                            HStack(spacing: 12) {
                                Picker(String(localized: "Run At"), selection: $editablePlugin.runAt) {
                                    ForEach(RunAt.allCases, id: \.self) { at in
                                        Text(at.rawValue.replacingOccurrences(of: "_", with: " ")).tag(at)
                                    }
                                }
                                .frame(maxWidth: 220)
                                Spacer()
                                Toggle(String(localized: "Enabled"), isOn: $editablePlugin.isEnabled)
                                    .toggleStyle(.switch)
                                    .controlSize(.small)
                            }
                        }
                    }
                    HStack(alignment: .top, spacing: 12) {
                        DesireSectionCard {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(String(localized: "URL Match Patterns (one per line)"))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                TextEditor(text: $urlPatternsText)
                                    .codeEditorStyle()
                                    .frame(height: 78)
                            }
                        }
                        DesireSectionCard {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(String(localized: "Exclude Patterns (one per line)"))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                TextEditor(text: $excludePatternsText)
                                    .codeEditorStyle()
                                    .frame(height: 78)
                            }
                        }
                    }
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(String(localized: "JavaScript Code"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            TextEditor(text: $editablePlugin.jsCode)
                                .codeEditorStyle()
                                .frame(minHeight: 120)
                        }
                    }
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(String(localized: "CSS Code"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            TextEditor(text: $editablePlugin.cssCode)
                                .codeEditorStyle()
                                .frame(minHeight: 80)
                        }
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button(String(localized: "Save")) { saveEdited() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                        .accessibilityIdentifier("plugin.editor.save")
                }
            })
    }

    private func labeledField<Content: View>(_ label: String,
                                             @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            content()
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
        }
    }

    private func saveEdited() {
        editablePlugin.urlPatterns = urlPatternsText
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        editablePlugin.excludePatterns = excludePatternsText
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if let current = store.plugins.first(where: { $0.id == editablePlugin.id }) {
            // v0.9.43 B-14：手动保存覆盖前先捕获当前版本；失败不关闭
            // 编辑器、不调用 store.update。
            if case .failure(let failure) = PluginHistoryService.shared.capture(
                plugin: current, reason: .edit) {
                errorText = "Error: \(failure.rawValue)"
                return
            }
        }
        errorText = nil
        store.update(editablePlugin)
        dismiss()
    }
}

/// Shared styling for monospaced code editors with a rounded, filled
/// background — replaces the old `.border(Color.secondary.opacity(0.2))`
/// with a System Settings.app-style `RoundedRectangle` filled with
/// `.textBackgroundColor` and stroked with `.separatorColor`.
private struct CodeEditorStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.system(size: 12, design: .monospaced))
            .scrollContentBackground(.hidden)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .textBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color(nsColor: .separatorColor), lineWidth: 0.5)
            )
    }
}

private extension View {
    func codeEditorStyle() -> some View {
        modifier(CodeEditorStyle())
    }
}

extension UTType {
    static let desirePlugin = UTType(exportedAs: "me.siwi.Desire.plugin")
}

#Preview {
    PluginPanel(store: PluginStore())
}
