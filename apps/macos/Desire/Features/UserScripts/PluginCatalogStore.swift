import Combine
import Foundation

/// 扩展目录（v0.9.7 件 ①-2）。
///
/// 发现顺序：`<data-dir>/Plugins/catalog.json`（用户/企业本地目录）优先，
/// 缺失才用随包 `catalog.json`。本版不主动拉远程目录；条目可以指向随包资源、
/// https 下载地址（必须带 sha256 + Ed25519 签名 + 公钥）或用户目录里的
/// `file://` 本地包（只有用户目录允许）。
@MainActor
final class PluginCatalogStore: ObservableObject {
    @Published private(set) var entries: [PluginCatalogEntry] = []
    @Published private(set) var source: String = "none"
    @Published private(set) var loadError: String?
    @Published private(set) var installingIDs: Set<String> = []

    /// 目录顶层公钥（条目未单独提供时使用）。
    private var catalogPublicKey: String?

    init() {
        load()
    }

    var sourceDescription: String {
        switch source {
        case "local": String(localized: "Local catalog")
        case "bundled": String(localized: "Included catalog")
        default: String(localized: "No catalog")
        }
    }

    func load() {
        let userURL = StorageRoot.directory
            .appendingPathComponent("Plugins", isDirectory: true)
            .appendingPathComponent("catalog.json")
        if let catalog = try? decode(at: userURL) {
            apply(catalog, source: "local")
            return
        }
        guard let bundledURL = Self.bundledResource("catalog", extension: "json"),
              let catalog = try? decode(at: bundledURL) else {
            entries = []
            source = "none"
            loadError = String(localized: "No extension catalog is available.")
            return
        }
        apply(catalog, source: "bundled")
    }

    func search(_ query: String) -> [PluginCatalogEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return entries }
        return entries.filter {
            $0.name.lowercased().contains(trimmed)
                || ($0.description ?? "").lowercased().contains(trimmed)
                || ($0.author ?? "").lowercased().contains(trimmed)
        }
    }

    func isInstalled(_ entry: PluginCatalogEntry, in store: PluginStore) -> Bool {
        store.plugins.contains { $0.name == entry.name && $0.version == entry.version }
    }

    /// 目录安装：校验和 →（远程）签名 → 安装。失败抛可读错误，由 UI/桥展示。
    @discardableResult
    func install(_ entry: PluginCatalogEntry, into store: PluginStore) async throws -> Plugin {
        guard entry.isInstallable else { throw CatalogError.incompleteEntry }
        installingIDs.insert(entry.id)
        defer { installingIDs.remove(entry.id) }

        if let resource = entry.resource, !resource.isEmpty {
            guard source == "bundled" else { throw CatalogError.resourceOnlyInBundled }
            let ns = resource as NSString
            guard let url = Self.bundledResource(ns.deletingPathExtension,
                                                 extension: ns.pathExtension) else {
                throw CatalogError.missingResource(resource)
            }
            try verifyChecksum(of: url, expected: entry.sha256)
            // 随包资源由 App 自身签名背书；包内 manifest 仍是权限真值。
            let source = MSExInstaller.InstallSource(
                kind: "bundled", url: nil, expectedHash: entry.sha256,
                signatureVerified: false, trustConfirmed: true)
            return try MSExInstaller.install(from: url, store: store, source: source).plugin
        }

        guard let raw = entry.downloadURL, !raw.isEmpty else {
            throw CatalogError.incompleteEntry
        }
        if entry.isRemote {
            guard entry.hasRequiredSignature else { throw CatalogError.unsignedRemoteEntry }
            let temp = try await download(raw)
            defer { try? FileManager.default.removeItem(at: temp) }
            try verifyChecksum(of: temp, expected: entry.sha256)
            let key = entry.publicKey ?? catalogPublicKey
            guard let signature = entry.signature, let key,
                  PluginPackageCore.verifySignature(hashHex: entry.sha256,
                                                    signatureBase64: signature,
                                                    publicKeyBase64: key) else {
                throw CatalogError.badSignature
            }
            let source = MSExInstaller.InstallSource(
                kind: "catalog", url: raw, expectedHash: entry.sha256,
                signatureVerified: true, trustConfirmed: true)
            return try MSExInstaller.install(from: temp, store: store, source: source).plugin
        }

        // file:// 只允许用户目录（本地企业/自建目录）；随包目录必须用 resource。
        guard source == "local", let url = URL(string: raw), url.isFileURL else {
            throw CatalogError.unsupportedURL(raw)
        }
        try verifyChecksum(of: url, expected: entry.sha256)
        let installSource = MSExInstaller.InstallSource(
            kind: "local", url: url.path, expectedHash: entry.sha256,
            signatureVerified: false, trustConfirmed: true)
        return try MSExInstaller.install(from: url, store: store, source: installSource).plugin
    }

    // MARK: - Helpers

    /// 随包资源可能被平铺到 Resources 根，也可能保留 `Plugins/` 子目录。
    private static func bundledResource(_ name: String, extension ext: String) -> URL? {
        if let url = Bundle.main.url(forResource: name, withExtension: ext) { return url }
        return Bundle.main.url(forResource: name, withExtension: ext,
                               subdirectory: "Plugins")
    }

    private func decode(at url: URL) throws -> PluginCatalog {
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(PluginCatalog.self, from: data)
    }

    private func apply(_ catalog: PluginCatalog, source: String) {
        entries = catalog.entries
        catalogPublicKey = catalog.publicKey
        self.source = source
        loadError = nil
    }

    private func verifyChecksum(of url: URL, expected: String) throws {
        let actual = try PluginPackageCore.sha256File(url)
        guard actual.lowercased() == expected.trimmingCharacters(in: .whitespaces).lowercased() else {
            throw CatalogError.checksumMismatch(expected: expected, actual: actual)
        }
    }

    private func download(_ raw: String) async throws -> URL {
        guard let url = URL(string: raw), url.scheme?.lowercased() == "https" else {
            throw CatalogError.unsupportedURL(raw)
        }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("Desire/\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1") (macOS)",
                         forHTTPHeaderField: "User-Agent")
        let (temp, response) = try await URLSession.shared.download(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw CatalogError.downloadFailed(raw)
        }
        let size = (try? temp.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= PluginResources.sizeCapBytes else {
            throw CatalogError.packageTooLarge(size)
        }
        // 换成本地 .msex 名字（原下载文件名可能是随机临时名）。ditto 按内容
        // 解包，不依赖扩展名。
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("catalog-\(UUID().uuidString).msex")
        try FileManager.default.moveItem(at: temp, to: destination)
        return destination
    }

    enum CatalogError: LocalizedError {
        case incompleteEntry
        case missingResource(String)
        case resourceOnlyInBundled
        case unsupportedURL(String)
        case unsignedRemoteEntry
        case badSignature
        case checksumMismatch(expected: String, actual: String)
        case downloadFailed(String)
        case packageTooLarge(Int)

        var errorDescription: String? {
            switch self {
            case .incompleteEntry:
                "Catalog entry is missing a source or checksum."
            case .missingResource(let name):
                "Bundled package not found: \(name)"
            case .resourceOnlyInBundled:
                "A local catalog cannot reference bundled resources."
            case .unsupportedURL(let url):
                "Unsupported package URL: \(url)"
            case .unsignedRemoteEntry:
                "Catalog downloads must be signed (sha256 + signature + public key)."
            case .badSignature:
                "Package signature is invalid — the download may have been tampered with."
            case .checksumMismatch(let expected, let actual):
                "Package checksum mismatch (catalog \(expected.prefix(12))…, file \(actual.prefix(12))…)"
            case .downloadFailed(let url):
                "Couldn't download \(url)"
            case .packageTooLarge(let bytes):
                "Package exceeds the \(PluginResources.sizeCapBytes / 1024 / 1024) MB cap (\(bytes / 1024 / 1024) MB)"
            }
        }
    }
}
