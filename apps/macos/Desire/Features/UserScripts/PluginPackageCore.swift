import CryptoKit
import Foundation

/// 插件包权限/完整性纯逻辑（v0.9.7 件 ①-2，Foundation + CryptoKit）。
///
/// Chrome 扩展把 `permissions` 当能力声明、`host_permissions` 当站点范围；
/// Desire 过去只读 content_scripts 的 matches，安装前不告诉用户包要什么。
/// 这里做四件事（全部可 harness 测）：
/// 1. 解析 manifest 的三组权限（MV2 的 permissions 里混着的 URL 也算 host 权限）；
/// 2. 归类为稳定的 capability id + 风险档 + Desire 是否真的支持；
/// 3. 包哈希（文件字节 / 目录的确定性遍历）+ Ed25519 签名校验；
/// 4. 内置目录文档（Codable 在 Model 文件，这里只做校验辅助）。
nonisolated enum PluginPackageCore {
    enum Risk: String, Comparable, Sendable {
        case low, medium, high

        static func < (lhs: Risk, rhs: Risk) -> Bool {
            switch (lhs, rhs) {
            case (.low, .medium), (.low, .high), (.medium, .high): return true
            default: return false
            }
        }
    }

    struct Permissions: Equatable, Sendable {
        var declared: [String] = []
        var hosts: [String] = []
        var optional: [String] = []
    }

    struct Capability: Equatable, Sendable {
        var id: String
        var risk: Risk
        var supported: Bool
    }

    struct Summary: Equatable, Sendable {
        var capabilities: [Capability] = []
        var unknown: [String] = []
        var riskLevel: Risk = .low
        var accessesAllSites: Bool = false
        var optionalCapabilities: [Capability] = []
    }

    /// Desire 真正实现的能力（webext-api.js 的命名空间 + background runtime）。
    /// 不在表里的权限按「包声明了但 Desire 不支持」显示——允许安装，不假装支持。
    static let supportedPermissions: Set<String> = [
        "storage", "tabs", "cookies", "downloads", "scripting",
        "declarativeNetRequest", "webRequest", "notifications", "contextMenus",
        "alarms", "windows", "i18n", "activeTab", "unlimitedStorage",
    ]

    private static let riskTable: [String: Risk] = [
        "storage": .low, "alarms": .low, "contextMenus": .low,
        "notifications": .low, "windows": .low, "i18n": .low,
        "activeTab": .low, "unlimitedStorage": .low,
        "tabs": .medium, "downloads": .medium, "declarativeNetRequest": .medium,
        "webRequest": .medium, "bookmarks": .medium, "sessions": .medium,
        "topSites": .medium, "webNavigation": .medium, "clipboardWrite": .medium,
        "cookies": .high, "scripting": .high, "history": .high,
        "identity": .high, "management": .high, "nativeMessaging": .high,
        "webRequestBlocking": .high, "clipboardRead": .high,
        "geolocation": .high, "audioCapture": .high, "videoCapture": .high,
    ]

    /// manifest 三组权限读取（`permissions` 里的 URL 条目按 MV2 语义归 host）。
    static func permissions(fromManifest manifest: [String: Any]) -> Permissions {
        var result = Permissions()
        var declared: [String] = []
        for raw in stringArray(manifest["permissions"]) {
            if looksLikeHostPattern(raw) {
                result.hosts.append(raw)
            } else {
                declared.append(raw)
            }
        }
        result.declared = declared
        result.hosts += stringArray(manifest["host_permissions"])
        result.hosts += stringArray(manifest["optional_host_permissions"])
        result.optional = stringArray(manifest["optional_permissions"])
        return result
    }

    /// 归类 + 风险汇总。capability 顺序稳定：高风险在前，再按 id 排序。
    static func summarize(_ permissions: Permissions) -> Summary {
        var summary = Summary()
        var seen = Set<String>()
        for raw in permissions.declared {
            let id = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, seen.insert(id).inserted else { continue }
            if riskTable[id] != nil || supportedPermissions.contains(id) {
                summary.capabilities.append(capability(id))
            } else {
                summary.unknown.append(id)
                summary.capabilities.append(Capability(id: id, risk: .medium, supported: false))
            }
        }
        var optionalSeen = Set<String>()
        for raw in permissions.optional {
            let id = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, optionalSeen.insert(id).inserted else { continue }
            let capability = riskTable[id] != nil || supportedPermissions.contains(id)
                ? capability(id) : Capability(id: id, risk: .medium, supported: false)
            if !summary.optionalCapabilities.contains(where: { $0.id == id }) {
                summary.optionalCapabilities.append(capability)
            }
        }
        summary.capabilities.sort {
            if $0.risk != $1.risk { return $0.risk > $1.risk }
            return $0.id < $1.id
        }
        for host in permissions.hosts where isAllSites(host) {
            summary.accessesAllSites = true
        }
        var risk: Risk = summary.accessesAllSites ? .high : .low
        for capability in summary.capabilities where capability.risk > risk {
            risk = capability.risk
        }
        summary.riskLevel = risk
        return summary
    }

    static func capability(_ id: String) -> Capability {
        Capability(id: id, risk: riskTable[id] ?? .medium,
                   supported: supportedPermissions.contains(id))
    }

    /// `<all_urls>` / `*://*/*` / `http*://*/*` 这类全站范围。
    static func isAllSites(_ pattern: String) -> Bool {
        let trimmed = pattern.trimmingCharacters(in: .whitespaces).lowercased()
        return trimmed == "<all_urls>" || trimmed == "*://*/*"
            || trimmed == "*://*/" || trimmed == "http*://*/*"
            || trimmed == "https://*/*" || trimmed == "http://*/*"
    }

    static func looksLikeHostPattern(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        return trimmed == "<all_urls>" || trimmed.contains("://")
    }

    static func stringArray(_ value: Any?) -> [String] {
        (value as? [String]) ?? []
    }

    // MARK: - 哈希 / 签名

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func sha256File(_ url: URL) throws -> String {
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        return sha256Hex(data)
    }

    /// 目录包哈希：相对路径排序后逐文件累积（路径 + 0 分隔 + 内容）。
    /// 跳过 `.DS_Store` 与符号链接——同一棵树的哈希不受目录遍历顺序影响。
    static func sha256Directory(_ url: URL) throws -> String {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: url, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]) else {
            throw PluginHashError.unreadable(url.path)
        }
        var files: [(String, URL)] = []
        for case let fileURL as URL in enumerator {
            guard fileURL.lastPathComponent != ".DS_Store" else { continue }
            let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values?.isRegularFile == true, values?.isSymbolicLink != true else { continue }
            let relative = fileURL.path.replacingOccurrences(of: url.path + "/", with: "")
            files.append((relative, fileURL))
        }
        files.sort { $0.0 < $1.0 }
        var hasher = SHA256()
        for (relative, fileURL) in files {
            guard let data = try? Data(contentsOf: fileURL) else {
                throw PluginHashError.unreadable(relative)
            }
            hasher.update(data: Data(relative.utf8))
            hasher.update(data: Data([0]))
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Ed25519 校验：签名针对**包 SHA-256 摘要的原始字节**（32 字节）。
    /// base64 解码失败、公钥长度不对、签名不匹配一律 false。
    static func verifySignature(hashHex: String, signatureBase64: String,
                                publicKeyBase64: String) -> Bool {
        guard let message = Data(hexString: hashHex),
              let signature = Data(base64Encoded: signatureBase64,
                                   options: .ignoreUnknownCharacters),
              let keyData = Data(base64Encoded: publicKeyBase64,
                                 options: .ignoreUnknownCharacters),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData) else {
            return false
        }
        return publicKey.isValidSignature(signature, for: message)
    }

    enum PluginHashError: LocalizedError {
        case unreadable(String)

        var errorDescription: String? {
            switch self {
            case .unreadable(let path): "Couldn't read package file: \(path)"
            }
        }
    }
}

extension Data {
    /// 严格十六进制解码（长度必须为偶数、字符必须在 0-9a-fA-F）。
    nonisolated init?(hexString: String) {
        let trimmed = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count % 2 == 0 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(trimmed.count / 2)
        var index = trimmed.startIndex
        while index < trimmed.endIndex {
            let next = trimmed.index(index, offsetBy: 2)
            guard let byte = UInt8(trimmed[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        self.init(bytes)
    }
}
