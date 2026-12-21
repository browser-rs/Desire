import Combine
import Foundation
import os
import WebKit

/// `desire` CLI 控制面的 app 侧服务（v0.9.47 B-21）。
///
/// 默认关闭；用户显式在设置开启后生成 0600 token、在 /tmp/desire-cli-<uid>/
/// 下监听 0600 Unix socket，只暴露 status/tabs/navigate 三个窄命令。
@MainActor
final class CLIControlService: ObservableObject {
    static let shared = CLIControlService()

    @Published private(set) var enabled: Bool
    @Published private(set) var running = false
    @Published private(set) var lastError: String?

    private var server: CLIControlServer?

    private init() {
        enabled = AppPrefs.defaults.bool(forKey: CLIContractCore.preferenceKey)
    }

    var paths: CLIContractCore.ControlPaths {
        CLIContractCore.paths(
            bundleID: Bundle.main.bundleIdentifier ?? "me.siwi.Desire",
            dataDir: StorageRoot.directory)
    }

    var socketPath: String { paths.socketURL.path }
    var tokenPath: String { paths.tokenURL.path }

    func startIfEnabled() {
        guard enabled, !running else { return }
        do {
            try ensureToken()
            try startServer()
            lastError = nil
        } catch {
            lastError = error.localizedDescription
            stopServer()
            AppPrefs.defaults.set(false, forKey: CLIContractCore.preferenceKey)
            enabled = false
            Log.app.error("cli control start failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    @discardableResult
    func setEnabled(_ on: Bool) -> Bool {
        if on {
            guard !enabled else { return true }
            do {
                try ensureToken()
                try startServer()
                AppPrefs.defaults.set(true, forKey: CLIContractCore.preferenceKey)
                enabled = true
                lastError = nil
                Log.app.info("cli control enabled")
                return true
            } catch {
                stopServer()
                removeToken()
                AppPrefs.defaults.set(false, forKey: CLIContractCore.preferenceKey)
                enabled = false
                lastError = error.localizedDescription
                Log.app.error("cli control enable failed: \(error.localizedDescription, privacy: .public)")
                return false
            }
        } else {
            stopServer()
            removeToken()
            AppPrefs.defaults.set(false, forKey: CLIContractCore.preferenceKey)
            enabled = false
            lastError = nil
            Log.app.info("cli control disabled")
            return true
        }
    }

    @discardableResult
    func rotateToken() -> Bool {
        guard enabled else { return false }
        do {
            try ensureToken(forceNew: true)
            lastError = nil
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    func bridgeStatus() -> [String: Any] {
        let fm = FileManager.default
        return [
            "enabled": enabled,
            "running": running,
            "socketPath": paths.socketURL.path,
            "tokenPath": paths.tokenURL.path,
            "socketExists": fm.fileExists(atPath: paths.socketURL.path),
            "tokenExists": fm.fileExists(atPath: paths.tokenURL.path),
        ]
    }

    @discardableResult
    func bridgeSet(enabled requested: Bool?, rotate: Bool) -> [String: Any] {
        if let requested {
            if !setEnabled(requested) {
                var status = bridgeStatus()
                status["ok"] = false
                status["error"] = lastError ?? "could not change CLI control"
                return status
            }
        }
        if rotate {
            _ = rotateToken()
        }
        var status = bridgeStatus()
        status["ok"] = true
        if let lastError { status["error"] = lastError }
        return status
    }

    // MARK: - Token / server

    private func ensureToken(forceNew: Bool = false) throws {
        let paths = self.paths
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: paths.tokenDirectory,
                                   withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: paths.tokenDirectory.path)
        } catch {
            throw CLIContractCore.Failure.io("could not prepare CLI token directory: \(error.localizedDescription)")
        }
        if !forceNew, CLIContractCore.readToken(at: paths.tokenURL) != nil {
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: paths.tokenURL.path)
            return
        }
        guard let token = CLIContractCore.generateToken() else {
            throw CLIContractCore.Failure.io("could not generate CLI control token")
        }
        do {
            try Data((token + "\n").utf8).write(to: paths.tokenURL, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: paths.tokenURL.path)
        } catch {
            throw CLIContractCore.Failure.io("could not write CLI control token: \(error.localizedDescription)")
        }
    }

    private func removeToken() {
        try? FileManager.default.removeItem(at: paths.tokenURL)
    }

    private func startServer() throws {
        stopServer()
        let control = CLIControlServer { [weak self] data in
            await self?.handleRequestLine(data)
        }
        try control.start(socketPath: paths.socketURL.path)
        server = control
        running = true
    }

    private func stopServer() {
        server?.stop()
        server = nil
        running = false
        try? FileManager.default.removeItem(at: paths.socketURL)
    }

    // MARK: - Request handling (MainActor)

    private func liveWindowManagers() -> [TabManager] {
        TabSessionCoordinator.shared.liveManagers().filter { $0.sessionKey != nil }
    }

    private func handleRequestLine(_ data: Data) async -> Data? {
        guard let request = CLIContractCore.decodeRequest(data) else {
            return errorResponse(code: "invalid-request", message: "invalid request")
        }
        guard let expected = CLIContractCore.readToken(at: paths.tokenURL),
              CLIContractCore.constantTimeEquals(request.token, expected) else {
            return errorResponse(code: "unauthorized", message: "unauthorized")
        }
        switch request.command {
        case "status":
            let managers = liveWindowManagers()
            let tabCount = managers.reduce(0) { $0 + $1.tabs.count }
            return encode(["ok": true, "windows": managers.count, "tabs": tabCount])
        case "tabs":
            return tabsResponse()
        case "navigate":
            return await navigateResponse(request.params ?? [:])
        default:
            return errorResponse(code: "unknown-command", message: "unknown command")
        }
    }

    private func tabsResponse() -> Data? {
        let managers = liveWindowManagers()
        let active = TabSessionCoordinator.shared.activeTabManager
        let windows: [[String: Any]] = managers.enumerated().map { offset, manager in
            let tabs: [[String: Any]] = manager.tabs.enumerated().map { index, tab in
                [
                    "id": tab.id.uuidString,
                    "index": index,
                    "title": tab.browser.pageTitle,
                    "url": tabURL(tab),
                    "selected": manager.selectedIndex == index,
                    "incognito": tab.isIncognito,
                    "suspended": tab.isSuspended,
                ]
            }
            var row: [String: Any] = [
                "id": manager.sessionKey ?? "window-\(offset)",
                "title": manager.selectedTab?.browser.pageTitle ?? manager.selectedTab?.displayTitle ?? "Desire",
                "active": manager === active,
                "tabs": tabs,
            ]
            if let selected = manager.selectedTab {
                row["selectedTabID"] = selected.id.uuidString
            }
            return row
        }
        return encode(["ok": true, "windows": windows])
    }

    private func tabURL(_ tab: Tab) -> String {
        if tab.isOnToolsPage { return tab.urlString }
        let browser = tab.browser
        if let spreadsheet = browser.spreadsheetViewerURL?.absoluteString { return spreadsheet }
        if let image = browser.imageEditorURL?.absoluteString { return image }
        if let archive = browser.archiveViewerURL?.absoluteString { return archive }
        if let document = browser.documentViewerURL?.absoluteString { return document }
        if browser.hasLiveWebView, let live = browser.webView.url?.absoluteString { return live }
        return tab.urlString
    }

    private func navigateResponse(_ params: [String: String]) async -> Data? {
        guard let rawURL = params["url"], !rawURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return errorResponse(code: "invalid-request", message: "missing url")
        }
        let managers = liveWindowManagers()
        var manager: TabManager?
        var tab: Tab?
        if let tabRaw = params["tab"], !tabRaw.isEmpty {
            guard let id = UUID(uuidString: tabRaw) else {
                return errorResponse(code: "tab-not-found", message: "no tab matches that id")
            }
            for candidate in managers {
                if let found = candidate.tabs.first(where: { $0.id == id }) {
                    manager = candidate
                    tab = found
                    break
                }
            }
            guard manager != nil, tab != nil else {
                return errorResponse(code: "tab-not-found", message: "no tab matches that id")
            }
        } else if let windowRaw = params["window"], !windowRaw.isEmpty {
            guard let found = managers.first(where: { $0.sessionKey == windowRaw }) else {
                return errorResponse(code: "no-active-window", message: "no such window")
            }
            manager = found
            tab = found.selectedTab
        } else {
            let active = TabSessionCoordinator.shared.activeTabManager ?? managers.last
            manager = active
            tab = active?.selectedTab
        }
        guard let manager, let tab, let key = manager.sessionKey,
              let index = manager.tabs.firstIndex(where: { $0.id == tab.id }) else {
            return errorResponse(code: "no-active-window", message: "no active Desire window/tab")
        }
        do {
            let result = try await AutomationServer.navigate(rawURL, index: index, window: key)
            if let error = result["error"] as? String, !error.isEmpty {
                return errorResponse(code: "navigate-failed", message: error)
            }
            return encode([
                "ok": true,
                "tabID": tab.id.uuidString,
                "navigatedTo": result["navigatedTo"] ?? tab.urlString,
            ])
        } catch {
            return errorResponse(code: "navigate-failed", message: error.localizedDescription)
        }
    }

    private func errorResponse(code: String, message: String) -> Data? {
        encode(["ok": false, "code": code, "error": message])
    }

    private func encode(_ object: [String: Any]) -> Data? {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object,
                                                     options: [.sortedKeys]) else { return nil }
        return data
    }
}
