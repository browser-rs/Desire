import Foundation

/// 退出时自动清除浏览数据（v0.9.22 ①-2）的纯逻辑：范围、标记文件、偏好归一。
/// WebKit 类型映射在 Store 里（纯逻辑不 import WebKit）。进 tests/run.sh。
nonisolated enum ClearOnQuitCore {
    enum Scope: String, CaseIterable, Codable, Sendable {
        case cookies
        case cache
        case localStorage
        case indexedDB
        case sessionStorage

        var title: String {
            switch self {
            case .cookies: String(localized: "Cookies and site data")
            case .cache: String(localized: "Cache")
            case .localStorage: String(localized: "Local storage")
            case .indexedDB: String(localized: "IndexedDB")
            case .sessionStorage: String(localized: "Session storage")
            }
        }
    }

    struct Marker: Codable, Equatable, Sendable {
        var scopes: [String]
        var requestedAt: Date
    }

    static let prefsKey = "clearOnQuit.scopes"
    static let markerName = "pending-clear.json"

    static func normalized(_ raw: [String]) -> [Scope] {
        var seen = Set<Scope>()
        return raw.compactMap { value in
            Scope.allCases.first { $0.rawValue.lowercased() == value.lowercased() }
        }
        .filter { seen.insert($0).inserted }
    }

    static func markerURL(root: URL) -> URL {
        root.appendingPathComponent("state", isDirectory: true)
            .appendingPathComponent(markerName)
    }

    static func encodeMarker(_ marker: Marker) -> Data? {
        try? JSONEncoder().encode(marker)
    }

    static func decodeMarker(_ data: Data) -> Marker? {
        try? JSONDecoder().decode(Marker.self, from: data)
    }
}
