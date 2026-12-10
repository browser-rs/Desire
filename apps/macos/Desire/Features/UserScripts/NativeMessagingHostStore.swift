import Combine
import Foundation
import os
import WebKit

/// Chrome native messaging 宿主（v0.9.14 ①-1）。
///
/// 只发现固定目录里的 host manifest（Desire 自己的 + 用户 Chrome/Chromium）；
/// 启动前同时校验 manifest 的 `allowed_origins` 与扩展 manifest 声明的
/// `nativeMessaging` 权限。4 字节小端长度前缀帧在 `NativeMessagingCore`。
/// 日志只写 host 名，不写可执行文件路径。
@MainActor
final class NativeMessagingHostStore: ObservableObject {
    static let shared = NativeMessagingHostStore()

    struct Host: Identifiable, Equatable {
        var name: String
        var manifest: NativeMessagingCore.HostManifest
        var manifestURL: URL
        var executableURL: URL
        var id: String { name }
    }

    @Published private(set) var hosts: [Host] = []
    @Published private(set) var loadError: String?

    private struct OneShot {
        let process: Process
        let stdin: FileHandle
        var buffer = Data()
        let completion: @MainActor (Any?, String?) -> Void
        var finished = false
    }

    private final class Connection {
        let portId: String
        let pluginID: UUID
        let hostName: String
        let process: Process
        let stdin: FileHandle
        weak var webView: WKWebView?
        var buffer = Data()
        var closed = false

        init(portId: String, pluginID: UUID, hostName: String,
             process: Process, stdin: FileHandle, webView: WKWebView?) {
            self.portId = portId
            self.pluginID = pluginID
            self.hostName = hostName
            self.process = process
            self.stdin = stdin
            self.webView = webView
        }
    }

    private var oneShots: [UUID: OneShot] = [:]
    private var connections: [String: Connection] = [:]

    private init() {
        reload()
    }

    // MARK: - Discovery

    /// 固定搜索路径。封闭实例（`--data-dir`）只读自己的目录——测试/自动化
    /// 不该因为开发机上的 Chrome host 而行为不同。
    private var searchDirectories: [URL] {
        var dirs = [StorageRoot.directory.appendingPathComponent("NativeMessagingHosts", isDirectory: true)]
        guard !StorageRoot.isOverridden else { return dirs }
        let fm = FileManager.default
        if let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            dirs.append(appSupport.appendingPathComponent("Google/Chrome/NativeMessagingHosts", isDirectory: true))
            dirs.append(appSupport.appendingPathComponent("Chromium/NativeMessagingHosts", isDirectory: true))
        }
        dirs.append(URL(fileURLWithPath: "/Library/Google/Chrome/NativeMessagingHosts", isDirectory: true))
        return dirs
    }

    func reload() {
        var found: [String: Host] = [:]
        var firstError: String?
        let fm = FileManager.default
        for directory in searchDirectories {
            guard let files = try? fm.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.isRegularFileKey]) else { continue }
            for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
            where file.pathExtension.lowercased() == "json" {
                let stem = file.deletingPathExtension().lastPathComponent
                guard NativeMessagingCore.validHostName(stem),
                      let data = try? Data(contentsOf: file),
                      let manifest = NativeMessagingCore.parseHostManifest(data) else {
                    firstError = firstError ?? "Invalid host manifest: \(file.lastPathComponent)"
                    continue
                }
                guard manifest.type == "stdio" else {
                    firstError = firstError ?? "Unsupported host type: \(manifest.name)"
                    continue
                }
                guard manifest.name == stem else {
                    firstError = firstError ?? "Host manifest name does not match its file: \(stem)"
                    continue
                }
                let executable = Self.resolveExecutable(manifest.path, manifestURL: file)
                guard NativeMessagingCore.executableIsUsable(path: executable.path, fileManager: fm) else {
                    firstError = firstError ?? "Host executable is missing or not executable: \(manifest.name)"
                    continue
                }
                // 后搜索的目录不覆盖前面的（Desire 自有 host 优先）。
                if found[manifest.name] == nil {
                    found[manifest.name] = Host(name: manifest.name, manifest: manifest,
                                                manifestURL: file, executableURL: executable)
                }
            }
        }
        hosts = found.values.sorted { $0.name < $1.name }
        loadError = firstError
    }

    private static func resolveExecutable(_ path: String, manifestURL: URL) -> URL {
        let expanded = (path as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") { return URL(fileURLWithPath: expanded) }
        return manifestURL.deletingLastPathComponent().appendingPathComponent(expanded)
    }

    func host(named raw: String) -> Host? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        return hosts.first { $0.name == name }
    }

    func bridgeState() -> [String: Any] {
        [
            "hosts": hosts.map { host in
                [
                    "name": host.name,
                    "description": host.manifest.description ?? "",
                    "allowedOrigins": host.manifest.allowedOrigins,
                    "connected": connections.values.contains { $0.hostName == host.name },
                ] as [String: Any]
            },
            "error": loadError ?? "",
        ]
    }

    // MARK: - Permission

    /// 旧安装包（permissions == nil）没有声明，按“未授权”处理。
    private func pluginAllowsNative(_ pluginID: UUID) -> Bool {
        guard let plugin = AppState.live?.pluginStore.plugins.first(where: { $0.id == pluginID }) else {
            return false
        }
        return plugin.permissions?.contains("nativeMessaging") == true
    }

    private func authorizedHost(named name: String, pluginID: UUID) -> Host? {
        guard pluginAllowsNative(pluginID), let host = host(named: name),
              NativeMessagingCore.hostAllows(manifest: host.manifest, extensionID: pluginID) else {
            return nil
        }
        return host
    }

    // MARK: - One-shot sendNativeMessage

    func sendNativeMessage(hostName: String, pluginID: UUID, message: Any,
                           completion: @escaping @MainActor (Any?, String?) -> Void) {
        guard let host = authorizedHost(named: hostName, pluginID: pluginID) else {
            completion(nil, String(localized: "Native host is unavailable or not allowed for this extension."))
            return
        }
        guard let payload = Self.jsonData(message) else {
            completion(nil, String(localized: "Native message is not valid JSON."))
            return
        }
        let frame: Data
        do {
            frame = try NativeMessagingCore.encode(payload)
        } catch {
            completion(nil, String(localized: "Native message is too large."))
            return
        }
        let id = UUID()
        let process = Process()
        process.executableURL = host.executableURL
        process.standardError = FileHandle.nullDevice
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.currentDirectoryURL = host.executableURL.deletingLastPathComponent()
        do {
            try process.run()
        } catch {
            completion(nil, String(localized: "Couldn't start the native host."))
            return
        }
        oneShots[id] = OneShot(process: process,
                               stdin: input.fileHandleForWriting,
                               completion: completion)
        do {
            try input.fileHandleForWriting.write(contentsOf: frame)
        } catch {
            finishOneShot(id, payload: nil,
                          error: String(localized: "Couldn't send to the native host."))
            return
        }
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            Task { @MainActor [weak self] in
                self?.receiveOneShot(id, data: data)
            }
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(30))
            guard let self, let entry = self.oneShots[id], !entry.finished else { return }
            self.finishOneShot(id, payload: nil,
                               error: String(localized: "Native host timed out."))
        }
        Log.userScripts.info("native host started: \(host.name, privacy: .public) (one-shot)")
    }

    private func receiveOneShot(_ id: UUID, data: Data) {
        guard var entry = oneShots[id], !entry.finished else { return }
        if data.isEmpty {
            finishOneShot(id, payload: nil,
                          error: String(localized: "Native host closed the connection."))
            return
        }
        entry.buffer.append(data)
        oneShots[id] = entry
        do {
            let decoded = try NativeMessagingCore.decode(entry.buffer)
            if let first = decoded.messages.first {
                let payload = try? JSONSerialization.jsonObject(with: first, options: [.fragmentsAllowed])
                finishOneShot(id, payload: payload ?? NSNull(), error: nil)
            } else {
                oneShots[id]?.buffer = Data(decoded.remaining)
            }
        } catch {
            finishOneShot(id, payload: nil,
                          error: String(localized: "Native host sent an invalid frame."))
        }
    }

    private func finishOneShot(_ id: UUID, payload: Any?, error: String?) {
        guard var entry = oneShots.removeValue(forKey: id), !entry.finished else { return }
        entry.finished = true
        try? entry.stdin.close()
        if entry.process.isRunning { entry.process.terminate() }
        entry.completion(payload, error)
    }

    // MARK: - Persistent connectNative

    func isNativePort(_ portId: String) -> Bool {
        connections[portId] != nil
    }

    func connect(portId: String, hostName: String, pluginID: UUID,
                 webView: WKWebView) -> String? {
        guard !portId.isEmpty else { return String(localized: "Invalid native port.") }
        guard connections[portId] == nil else {
            return String(localized: "Native port is already connected.")
        }
        guard let host = authorizedHost(named: hostName, pluginID: pluginID) else {
            return String(localized: "Native host is unavailable or not allowed for this extension.")
        }
        let process = Process()
        process.executableURL = host.executableURL
        process.standardError = FileHandle.nullDevice
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.currentDirectoryURL = host.executableURL.deletingLastPathComponent()
        do {
            try process.run()
        } catch {
            return String(localized: "Couldn't start the native host.")
        }
        let connection = Connection(portId: portId, pluginID: pluginID, hostName: host.name,
                                    process: process, stdin: input.fileHandleForWriting,
                                    webView: webView)
        connections[portId] = connection
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            Task { @MainActor [weak self] in
                self?.receive(portId: portId, data: data)
            }
        }
        Log.userScripts.info("native host started: \(host.name, privacy: .public) (port)")
        return nil
    }

    private func receive(portId: String, data: Data) {
        guard let connection = connections[portId], !connection.closed else { return }
        if data.isEmpty {
            closeConnection(portId, notify: true)
            return
        }
        connection.buffer.append(data)
        do {
            let decoded = try NativeMessagingCore.decode(connection.buffer)
            connection.buffer = Data(decoded.remaining)
            for message in decoded.messages {
                let payload = (try? JSONSerialization.jsonObject(
                    with: message, options: [.fragmentsAllowed])) ?? NSNull()
                guard let json = Self.jsonString(payload) else { continue }
                connection.webView?.evaluateJavaScript(
                    "window.__desireExt && window.__desireExt._portMessage(\(Self.quoted(portId)), \(json));",
                    in: nil, in: .page, completionHandler: nil)
            }
        } catch {
            closeConnection(portId, notify: true)
        }
    }

    func post(portId: String, message: Any) -> String? {
        guard let connection = connections[portId], !connection.closed else {
            return String(localized: "Native host is not connected.")
        }
        guard let payload = Self.jsonData(message) else {
            return String(localized: "Native message is not valid JSON.")
        }
        do {
            let frame = try NativeMessagingCore.encode(payload)
            try connection.stdin.write(contentsOf: frame)
            return nil
        } catch {
            closeConnection(portId, notify: true)
            return String(localized: "Couldn't send to the native host.")
        }
    }

    func disconnect(portId: String) {
        closeConnection(portId, notify: false)
    }

    func disconnectAll(pluginID: UUID) {
        for portId in connections.filter({ $0.value.pluginID == pluginID }).map(\.key) {
            closeConnection(portId, notify: true)
        }
    }

    func shutdownAll() {
        for portId in Array(connections.keys) {
            closeConnection(portId, notify: false)
        }
        for id in Array(oneShots.keys) {
            finishOneShot(id, payload: nil, error: nil)
        }
    }

    private func closeConnection(_ portId: String, notify: Bool) {
        guard let connection = connections.removeValue(forKey: portId),
              !connection.closed else { return }
        connection.closed = true
        try? connection.stdin.close()
        if connection.process.isRunning { connection.process.terminate() }
        if notify {
            connection.webView?.evaluateJavaScript(
                "window.__desireExt && window.__desireExt._portDisconnected(\(Self.quoted(portId)));",
                in: nil, in: .page, completionHandler: nil)
        }
        Log.userScripts.info("native host disconnected: \(connection.hostName, privacy: .public)")
    }

    // MARK: - Bridge: register a local manifest

    /// 把本地 manifest 复制到 Desire 的 `NativeMessagingHosts`。只登记、不执行；
    /// `path` 必须是绝对路径且可执行。
    func installManifest(from source: URL) throws -> Host {
        guard source.isFileURL, source.pathExtension.lowercased() == "json" else {
            throw NativeHostError.localManifestOnly
        }
        guard let data = try? Data(contentsOf: source),
              let manifest = NativeMessagingCore.parseHostManifest(data) else {
            throw NativeHostError.invalidManifest
        }
        guard NativeMessagingCore.validHostName(manifest.name) else {
            throw NativeHostError.invalidName
        }
        guard manifest.type == "stdio" else { throw NativeHostError.unsupportedType }
        guard manifest.path.hasPrefix("/") else { throw NativeHostError.absolutePathRequired }
        guard !manifest.allowedOrigins.isEmpty else { throw NativeHostError.noAllowedOrigins }
        guard NativeMessagingCore.executableIsUsable(path: manifest.path) else {
            throw NativeHostError.executableMissing
        }
        let directory = StorageRoot.directory.appendingPathComponent("NativeMessagingHosts", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent("\(manifest.name).json")
        try data.write(to: destination, options: .atomic)
        reload()
        guard let installed = host(named: manifest.name) else {
            throw NativeHostError.invalidManifest
        }
        return installed
    }

    enum NativeHostError: LocalizedError {
        case localManifestOnly
        case invalidManifest
        case invalidName
        case unsupportedType
        case absolutePathRequired
        case noAllowedOrigins
        case executableMissing

        var errorDescription: String? {
            switch self {
            case .localManifestOnly: "Native host manifests must be local .json files."
            case .invalidManifest: "The native host manifest is invalid."
            case .invalidName: "The native host name is invalid."
            case .unsupportedType: "Only stdio native hosts are supported."
            case .absolutePathRequired: "The host path must be absolute."
            case .noAllowedOrigins: "The manifest must list allowed_origins."
            case .executableMissing: "The host executable is missing or not executable."
            }
        }
    }

    // MARK: - JSON

    private static func jsonData(_ value: Any) -> Data? {
        if JSONSerialization.isValidJSONObject(value) {
            return try? JSONSerialization.data(withJSONObject: value, options: [])
        }
        return try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed])
    }

    private static func jsonString(_ value: Any) -> String? {
        guard let data = jsonData(value) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func quoted(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }
}
