import AppKit
import Foundation
import os
import WebKit

/// `AutomationServer` 的浏览器/阅读/工作区端点实现（v0.9.10 ⑧-1 按域拆分）。
/// 仅搬移原 `AutomationServer.swift` 的同名方法；行为、路由和响应不变。
extension AutomationServer {
    static func readingList() throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        return ["items": app.readingListStore.items.map { i -> [String: Any] in
            var row: [String: Any] = ["id": i.id.uuidString, "title": i.title, "url": i.url, "read": i.isRead]
            if let cached = app.readingListStore.cacheURL(for: i.id) {
                row["cached"] = true
                row["cachedPath"] = cached.path
            } else {
                row["cached"] = false
            }
            if let summary = i.summary { row["summary"] = summary }
            if let progress = i.progress { row["progress"] = progress }
            if !i.tagList.isEmpty { row["tags"] = i.tagList }
            return row
        }]
    }

    /// 窗口级工作区（v22 桥面）：列表 + 按名删除——E2E 清理与外部驱动用。
    static func workspacesList() -> [String: Any] {
        let items = WorkspaceStore.shared.workspaces.map { ws -> [String: Any] in
            ["name": ws.name, "tabs": ws.session.tabs.count,
             "savedAt": ISO8601DateFormatter().string(from: ws.savedAt)]
        }
        return ["ok": true, "workspaces": items]
    }

    /// 归档会话（v27 桥面）：列表 / 恢复到指定窗口 / 删除。
    static func sessionArchivesList() -> [String: Any] {
        let entries = SessionArchive.list(in: TabSessionCoordinator.archiveDirectory)
        let iso = ISO8601DateFormatter()
        return ["ok": true, "archives": entries.map { e -> [String: Any] in
            ["file": e.fileName, "savedAt": iso.string(from: e.savedAt),
             "tabs": e.tabCount, "urls": e.topURLs]
        }]
    }

    static func sessionArchiveRestore(file: String, window: String?) -> [String: Any] {
        guard let session = Self.resolveSession(window),
              let manager = session.boundTabManager,
              let app = AppState.live else {
            return ["ok": false, "error": "no live window (pass window=<agent session id>?)"]
        }
        guard let tabs = TabSessionCoordinator.shared.restoreArchivedSession(
            named: file, into: manager,
            settings: app.settings, contentBlocker: app.contentBlocker,
            videoAdBlocker: app.videoAdBlocker) else {
            return ["ok": false, "error": "bad archive file: \(file)"]
        }
        return ["ok": true, "tabs": tabs,
                "urls": manager.tabs.map { $0.urlString }.filter { !$0.isEmpty }]
    }

    static func sessionArchiveDelete(file: String) -> [String: Any] {
        let removed = TabSessionCoordinator.shared.removeArchivedSession(named: file)
        return removed ? ["ok": true, "deleted": file] : ["ok": false, "error": "bad or missing file: \(file)"]
    }

    /// 朗读状态（v0.7.18）：自动化/E2E 观察端上 TTS（readAloud 与阅读模式共用）。
    static func speechState() -> [String: Any] {
        ["speaking": ReaderSpeechService.shared.isSpeaking,
         "paused": ReaderSpeechService.shared.isPaused]
    }

    /// 会话预算快照（v0.7.18，GET /agent/budget）——交付目标会话的口径。
    static func agentBudget(window: String?) -> [String: Any] {
        guard let session = resolveSession(window) else { return ["error": "no live agent session"] }
        return session.budgetSnapshot()
    }

    /// 收件箱（v26）：与 Agent 窗口收件箱页同一份构建逻辑；会话按"查询读盘"
    /// 惯例走新实例（UI 用实时 store，两边语义一致、输入来源不同）。
    static func agentInbox() -> [String: Any] {
        let dismissals = AgentInboxDismissalStore.shared
        dismissals.purgeExpired()
        let sections = AgentInbox.build(AgentInboxCollector.diskInputs(),
                                        hidden: { dismissals.isHidden($0) })
            .filter { !$0.items.isEmpty }
        let json: [[String: Any]] = sections.map { section in
            ["id": section.id, "title": section.title,
             "items": section.items.map { item -> [String: Any] in
                 var row: [String: Any] = [
                     "id": item.id,
                     "kind": item.kind.rawValue, "title": item.title, "detail": item.detail,
                 ]
                 if let cid = item.conversationID { row["conversationId"] = cid.uuidString }
                 return row
             }]
        }
        return [
            "ok": true,
            "sections": json,
            "actionCount": AgentInbox.actionCount(sections),
            "totalCount": sections.reduce(0) { $0 + $1.items.count },
            "hiddenCount": dismissals.hiddenCount,
        ]
    }

    /// 标签组（v23 桥面）：列表 + 按名删除——测试清理与外部驱动用。
    /// 走 AppState.live 的实例（写操作必须落在 UI 持有的同一份状态上）。
    static func tabGroupsList() -> [String: Any] {
        guard let store = AppState.live?.tabGroupStore else { return ["ok": false, "error": "app state not ready"] }
        let items: [[String: Any]] = store.groups.map { g in
            ["name": g.name, "colorIndex": g.colorIndex, "tabCount": g.tabIds.count,
             "collapsed": g.isCollapsed]
        }
        return ["ok": true, "groups": items]
    }

    static func setTabGroupColor(name: String, colorIndex: Int) -> [String: Any] {
        guard !name.isEmpty else { return ["ok": false, "error": "missing name"] }
        guard let store = AppState.live?.tabGroupStore,
              let group = store.groups.first(where: { $0.name == name }) else {
            return ["ok": false, "error": "no such group"]
        }
        store.setColor(group.id, colorIndex: colorIndex)
        return ["ok": true, "name": name, "colorIndex": colorIndex]
    }

    static func addTabToGroup(name: String, index: Int?) -> [String: Any] {
        guard !name.isEmpty else { return ["ok": false, "error": "missing name"] }
        guard let store = AppState.live?.tabGroupStore,
              let group = store.groups.first(where: { $0.name == name }) else {
            return ["ok": false, "error": "no such group"]
        }
        guard let tab = Self.shared.resolveIndex(index) else { return ["ok": false, "error": "no such tab"] }
        store.addTab(tab.id, to: group.id)
        return ["ok": true, "name": name, "tabCount": store.groups.first(where: { $0.id == group.id })?.tabIds.count ?? 0]
    }

    static func tabGroupDelete(name: String) -> [String: Any] {
        guard !name.isEmpty else { return ["ok": false, "error": "missing name"] }
        guard let store = AppState.live?.tabGroupStore else { return ["ok": false, "error": "app state not ready"] }
        guard let group = store.groups.first(where: { $0.name == name }) else {
            return ["ok": false, "error": "not found: \(name)"]
        }
        store.delete(group.id)
        return ["ok": true, "deleted": group.name]
    }

    static func workspaceDelete(name: String) -> [String: Any] {
        guard !name.isEmpty else { return ["ok": false, "error": "missing name"] }
        guard let ws = WorkspaceStore.shared.workspace(named: name) else {
            return ["ok": false, "error": "not found: \(name)"]
        }
        WorkspaceStore.shared.remove(ws.id)
        return ["ok": true, "deleted": ws.name]
    }

    /// 阅读列表离线缓存（.webarchive）：页面已打开复用其 webview，否则后台加载。
    static func readingListCacheAsync(url: String) async -> [String: Any] {
        guard let app = AppState.live, !url.isEmpty else { return ["error": "missing url"] }
        guard let item = app.readingListStore.items.first(where: { $0.url == url }) else {
            return ["error": "not in the reading list — POST /reading-list/add first"]
        }
        guard let outcome = await ReadingListCache.capture(url: url, itemID: item.id) else {
            return ["error": "offline capture failed (page never finished loading?)"]
        }
        app.readingListStore.setCache(item.id, fileURL: outcome.fileURL)
        return ["ok": true, "path": outcome.fileURL.path, "bytes": outcome.bytes,
                "fromOpenTab": outcome.fromOpenTab, "title": item.title]
    }

    /// 批量离线缓存（v0.9.23 ①-1）：入队并后台跑（并发 2 / 重试一次）。
    static func readingListCacheAll() -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        let queued = app.readingListStore.cacheAll()
        return ["ok": true, "queued": queued,
                "running": app.readingListStore.cacheAllRunning]
    }

    static func readingListCacheStatus() -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        let store = app.readingListStore
        let progress = store.cacheAllProgress
        return ["ok": true,
                "running": store.cacheAllRunning,
                "autoCacheOnAdd": store.autoCacheOnAdd,
                "progress": progress?.dictionary
                    ?? ["total": 0, "done": 0, "failed": 0, "pending": 0],
                "caching": store.cachingIDs.map(\.uuidString).sorted(),
                "failed": store.cacheFailedIDs.map(\.uuidString).sorted()]
    }

    static func setReadingListAutoCache(_ enabled: Bool) -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        app.readingListStore.autoCacheOnAdd = enabled
        return ["ok": true, "autoCacheOnAdd": enabled]
    }

    static func addReadingItem(title: String, url: String) throws -> [String: Any] {
        guard let app = AppState.live, !url.isEmpty else { return ["error": "missing url"] }
        app.readingListStore.add(title: title.isEmpty ? url : title, url: url)
        return ["ok": true, "count": app.readingListStore.items.count]
    }

    static func removeReadingItem(url: String) throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        guard let item = app.readingListStore.items.first(where: { $0.url == url }) else {
            return ["error": "no such item"]
        }
        app.readingListStore.remove(item.id)
        return ["ok": true]
    }

    static func searchHistory(count: Int) throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        return ["queries": app.searchHistoryStore.recentQueries(count: count)]
    }

    static func addSearchHistory(query: String, engine: String) throws -> [String: Any] {
        guard let app = AppState.live, !query.isEmpty else { return ["error": "missing query"] }
        app.searchHistoryStore.add(query: query, engine: engine)
        return ["ok": true]
    }

    static func clearSearchHistory() throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        app.searchHistoryStore.clearAll()
        return ["ok": true]
    }

    // MARK: Tab groups

    static func organizeTabGroups() throws -> [String: Any] {
        guard let app = AppState.live,
              let tm = TabSessionCoordinator.shared.activeTabManager else {
            return ["error": "no active window"]
        }
        let count = TabOrganizer.shared.organize(tabs: tm.tabs, store: app.tabGroupStore)
        return ["ok": true, "groups": count,
                "canUndo": TabOrganizer.shared.canUndo]
    }

    static func undoTabGroups() throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        TabOrganizer.shared.undo(store: app.tabGroupStore)
        return ["ok": true]
    }

    static func tabGroups() throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        return ["groups": app.tabGroupStore.groups.map { g -> [String: Any] in
            ["name": g.name, "tabs": g.tabIds.count, "collapsed": g.isCollapsed,
             "colorIndex": g.colorIndex]
        }]
    }

    static func createTabGroup(name: String, tabIndex: Int?) throws -> [String: Any] {
        guard let app = AppState.live, let tm = try shared.tabManager, !name.isEmpty else {
            return ["error": "missing name or no tab manager"]
        }
        let group = app.tabGroupStore.create(name: name)
        if let index = tabIndex, tm.tabs.indices.contains(index) {
            app.tabGroupStore.addTab(tm.tabs[index].id, to: group.id)
        }
        return ["ok": true, "name": group.name]
    }

    static func collapseTabGroup(name: String, collapsed: Bool) throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        guard let group = app.tabGroupStore.groups.first(where: { $0.name == name }) else {
            return ["error": "no such group"]
        }
        app.tabGroupStore.setCollapsed(group.id, collapsed)
        return ["ok": true, "collapsed": collapsed]
    }

    static func deleteTabGroup(name: String) throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        guard let group = app.tabGroupStore.groups.first(where: { $0.name == name }) else {
            return ["error": "no such group"]
        }
        app.tabGroupStore.delete(group.id)
        return ["ok": true]
    }

    /// Keyboard-shortcut bindings: drives the customize → live-menu pipeline
    /// end to end without touching the Settings UI. Also introspects the real
    /// NSMenu items, so a test can assert that a re-recording actually
    /// re-bound the menu accelerator (what physical keypresses match against).
    static func removeMCPServer(name: String) throws -> [String: Any] {
        let store = MCPStore.shared
        guard let server = store.servers.first(where: { $0.name == name }) else {
            return ["error": "no such server"]
        }
        store.removeServer(server.id)
        return ["ok": true]
    }

    static func addMCPStdioServer(name: String, command: String) throws -> [String: Any] {
        guard let server = MCPStore.shared.addStdioServer(name: name, command: command) else {
            return ["error": "invalid name/command, or duplicate name"]
        }
        return ["ok": true, "id": server.id.uuidString, "transport": "stdio"]
    }

    static func addMCPServer(name: String, url: String) throws -> [String: Any] {
        guard !name.isEmpty, !url.isEmpty else { return ["error": "missing name or url"] }
        guard let server = MCPStore.shared.addServer(name: name, url: url) else {
            return ["error": "invalid name/url, or duplicate name"]
        }
        return ["ok": true, "id": server.id.uuidString, "transport": "http"]
    }

    /// 工作台 catalog → JSON（v0.9.28 ②-1）：prompt 参数声明与 resource mime 完整回显。
    static func mcpCatalogPayload(server: String,
                                  catalog: MCPCatalogCore.Catalog) -> [String: Any] {
        [
            "ok": true,
            "server": server,
            "prompts": catalog.prompts.map { prompt -> [String: Any] in
                [
                    "name": prompt.name,
                    "description": prompt.description,
                    "arguments": prompt.arguments.map { argument -> [String: Any] in
                        [
                            "name": argument.name,
                            "description": argument.description,
                            "required": argument.required,
                        ]
                    },
                ]
            },
            "resources": catalog.resources.map { resource -> [String: Any] in
                [
                    "uri": resource.uri,
                    "name": resource.name.map { $0 as Any } ?? NSNull(),
                    "description": resource.description.map { $0 as Any } ?? NSNull(),
                    "mimeType": resource.mimeType.map { $0 as Any } ?? NSNull(),
                ]
            },
        ]
    }

    /// prompt 调用 arguments：只取字符串/数字并转字符串（协议参数均为字符串）。
    static func mcpArgumentMap(_ raw: Any?) -> [String: String] {
        guard let dict = raw as? [String: Any] else { return [:] }
        var out: [String: String] = [:]
        for (key, value) in dict {
            if let text = value as? String {
                out[key] = text
            } else if let number = value as? NSNumber {
                out[key] = number.stringValue
            }
        }
        return out
    }

    static func reconnectMCPServer(name: String) throws -> [String: Any] {
        guard let server = MCPStore.shared.servers.first(where: { $0.name == name }) else {
            return ["error": "no such server"]
        }
        MCPStore.shared.reconnect(server.id)
        return ["ok": true]
    }

    static func shortcuts() throws -> [String: Any] {        guard let store = AppState.live?.system.keyboardShortcutStore else {
            return ["error": "store not ready"]
        }
        let rows = store.shortcuts.map { m -> [String: Any] in
            ["id": m.id, "key": m.keyEquivalent, "modifierFlags": m.modifierFlags,
             "customized": m.isCustomized, "command": m.commandName]
        }
        var menu: [String: Any] = [:]
        for item in NSApp.mainMenu?.items ?? [] {
            for child in item.submenu?.items ?? [] where !child.keyEquivalent.isEmpty {
                menu[child.title] = ["key": child.keyEquivalent,
                                     "modifiers": child.keyEquivalentModifierMask.rawValue]
            }
        }
        return ["shortcuts": rows, "menu": menu]
    }

    static func updateShortcut(id: String, key: String, modifierFlags: UInt) throws -> [String: Any] {
        guard let store = AppState.live?.system.keyboardShortcutStore else {
            return ["error": "store not ready"]
        }
        guard var mapping = store.shortcuts.first(where: { $0.id == id }) else {
            return ["error": "unknown shortcut id"]
        }
        mapping.keyEquivalent = key
        mapping.modifierFlags = modifierFlags
        if store.findConflicts(mapping: mapping).isEmpty {
            store.update(mapping)
            return ["ok": true, "id": id, "key": key, "modifierFlags": modifierFlags]
        }
        return ["error": "conflict", "conflicts": store.findConflicts(mapping: mapping).map(\.id)]
    }

}
