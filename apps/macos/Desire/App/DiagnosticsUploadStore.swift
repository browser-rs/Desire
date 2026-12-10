import Combine
import Foundation

/// 诊断上传设置与执行（v0.9.11 ⑧-2）。不内置厂商端点、不自动上传；
/// Token 只进 Keychain，状态只进偏好（不含响应体）。
@MainActor
final class DiagnosticsUploadStore: ObservableObject {
    static let shared = DiagnosticsUploadStore()

    @Published var enabled: Bool {
        didSet { AppPrefs.defaults.set(enabled, forKey: Keys.enabled) }
    }
    @Published var endpoint: String {
        didSet { AppPrefs.defaults.set(endpoint, forKey: Keys.endpoint) }
    }
    @Published var tokenDraft: String = ""
    @Published private(set) var lastStatus: String
    @Published private(set) var lastUploadAt: Date?
    @Published private(set) var isUploading = false

    private static let tokenAccount = "diagnostics-upload-token"
    private static let maxBytes = 100 * 1024 * 1024
    private enum Keys {
        static let enabled = "diagnostics.upload.enabled"
        static let endpoint = "diagnostics.upload.endpoint"
        static let lastStatus = "diagnostics.upload.lastStatus"
        static let lastAt = "diagnostics.upload.lastAt"
    }

    private init() {
        enabled = AppPrefs.defaults.bool(forKey: Keys.enabled)
        endpoint = AppPrefs.defaults.string(forKey: Keys.endpoint) ?? ""
        lastStatus = AppPrefs.defaults.string(forKey: Keys.lastStatus) ?? ""
        let stamp = AppPrefs.defaults.double(forKey: Keys.lastAt)
        lastUploadAt = stamp > 0 ? Date(timeIntervalSince1970: stamp) : nil
        tokenDraft = KeychainService.readString(account: Self.tokenAccount) ?? ""
    }

    var hasToken: Bool { !tokenDraft.isEmpty }

    func saveToken() {
        let value = tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty {
            KeychainService.delete(account: Self.tokenAccount)
        } else {
            KeychainService.write(value, account: Self.tokenAccount)
        }
    }

    func validatedEndpoint() -> URL? {
        switch DiagnosticsUploadCore.endpoint(
            endpoint, allowLoopbackHTTP: (CommandLine.arguments.contains("--automation") || StorageRoot.isOverridden)) {
        case .success(let url): return url
        case .failure: return nil
        }
    }

    /// 生成诊断包并返回 (URL, bytes)，不联网。
    func prepareArchive() -> (url: URL, bytes: Int)? {
        guard let archive = MetricsManager.shared.exportDiagnosticsArchive() else { return nil }
        let size = (try? FileManager.default.attributesOfItem(atPath: archive.path)[.size] as? NSNumber)?.intValue ?? 0
        guard size > 0, size <= Self.maxBytes else { return nil }
        return (archive, size)
    }

    /// 上传；调用方必须先确认。返回成功文案。
    func upload() async throws -> String {
        guard enabled else {
            throw NSError(domain: "diagnostics", code: 1, userInfo: [
                NSLocalizedDescriptionKey: String(localized: "Diagnostics upload is disabled.")])
        }
        guard let target = validatedEndpoint() else {
            throw NSError(domain: "diagnostics", code: 2, userInfo: [
                NSLocalizedDescriptionKey: String(localized: "Configure an HTTPS diagnostics endpoint first (loopback HTTP is only allowed for automation).")])
        }
        guard let prepared = prepareArchive() else {
            throw NSError(domain: "diagnostics", code: 3, userInfo: [
                NSLocalizedDescriptionKey: String(localized: "Could not create a diagnostics archive.")])
        }
        isUploading = true
        defer { isUploading = false }
        let boundary = "DesireBoundary-\(UUID().uuidString)"
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        let body = DiagnosticsUploadCore.multipartBody(
            boundary: boundary,
            archive: try Data(contentsOf: prepared.url, options: .mappedIfSafe),
            filename: prepared.url.lastPathComponent,
            manifest: [
                "version": version,
                "build": build,
                "os": ProcessInfo.processInfo.operatingSystemVersionString,
                "createdAt": ISO8601DateFormatter().string(from: Date()),
            ])
        var request = URLRequest(url: target)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("multipart/form-data; boundary=\(boundary)",
                         forHTTPHeaderField: "Content-Type")
        request.setValue("Desire/\(version) (build \(build))",
                         forHTTPHeaderField: "User-Agent")
        if let token = KeychainService.readString(account: Self.tokenAccount), !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = body
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 90
        let session = URLSession(configuration: configuration)
        let (data, response) = try await session.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        let text = String(data: data.prefix(500), encoding: .utf8) ?? ""
        lastUploadAt = Date()
        AppPrefs.defaults.set(lastUploadAt!.timeIntervalSince1970, forKey: Keys.lastAt)
        if (200..<300).contains(code) {
            lastStatus = "Uploaded \(prepared.bytes / 1024) KB (HTTP \(code))"
            AppPrefs.defaults.set(lastStatus, forKey: Keys.lastStatus)
            return lastStatus
        }
        lastStatus = "HTTP \(code)\(text.isEmpty ? "" : ": \(text)")"
        AppPrefs.defaults.set(lastStatus, forKey: Keys.lastStatus)
        throw NSError(domain: "diagnostics", code: code, userInfo: [
            NSLocalizedDescriptionKey: lastStatus])
    }
}
