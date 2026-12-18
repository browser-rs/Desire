import Foundation

/// Web App manifest 更新检查、差异与历史的纯逻辑（v0.9.41 B-12，Foundation-only）。
///
/// 只比较 manifest 快照字段与历史裁剪；不抓网络、不碰图标文件、不写盘。
nonisolated enum WebAppManifestUpdateCore {
    static let historyCap = 3
    static let planLifetime: TimeInterval = 600
    static let maxIconBytes = 2_097_152

    struct Snapshot: Codable, Equatable, Sendable {
        var name: String
        var manifestName: String?
        var startURL: String
        var host: String
        var manifestScope: String?
        var manifestDisplay: String?
        var manifestSourceURL: String?
        var themeColor: String?
        var backgroundColor: String?
        var iconSHA256: String?
    }

    struct Change: Codable, Equatable, Sendable {
        var field: String
        var before: String
        var after: String
        var risk: String
    }

    struct HistoryEntry: Codable, Equatable, Sendable, Identifiable {
        var id: UUID
        var savedAt: Date
        var reason: String
        var snapshot: Snapshot
        var iconPath: String?
        var iconSHA256: String?
    }

    struct Plan: Equatable, Sendable {
        var id: UUID
        var appID: UUID
        var createdAt: Date
        var expiresAt: Date
        var baseSnapshot: Snapshot
        var proposed: Snapshot
        var changes: [Change]
        var newIconData: Data?
        var newIconSHA256: String?
        var warnings: [String]
    }

    static func snapshot(app: WebApp, iconSHA256: String?) -> Snapshot {
        Snapshot(name: app.name, manifestName: app.manifestName,
                 startURL: app.startURL, host: app.host,
                 manifestScope: app.manifestScope, manifestDisplay: app.manifestDisplay,
                 manifestSourceURL: app.manifestSourceURL,
                 themeColor: app.themeColor, backgroundColor: app.backgroundColor,
                 iconSHA256: iconSHA256)
    }

    /// 显示名规则：未自定义（旧 manifestName 缺失或与 app.name 相同）时跟随新
    /// manifest；自定义名保留，仅更新 manifestName。
    static func proposed(app: WebApp, manifest: WebAppManifestCore.Manifest,
                         manifestNameOverride: Bool = false) -> Snapshot {
        let custom = manifestNameOverride
            || (app.manifestName != nil && app.name != app.manifestName)
        let name = custom ? app.name : manifest.name
        return Snapshot(
            name: name, manifestName: manifest.name,
            startURL: manifest.startURL.absoluteString,
            host: manifest.startURL.host ?? app.host,
            manifestScope: manifest.scope.absoluteString,
            manifestDisplay: manifest.display,
            manifestSourceURL: manifest.sourceURL?.absoluteString ?? app.manifestSourceURL,
            themeColor: manifest.themeColor,
            backgroundColor: manifest.backgroundColor,
            iconSHA256: nil)
    }

    /// 稳定顺序：name → startURL → scope → display → themeColor → backgroundColor → icon。
    static func diff(current: Snapshot, proposed: Snapshot) -> [Change] {
        var out: [Change] = []
        if current.name != proposed.name {
            out.append(Change(field: "name", before: current.name,
                              after: proposed.name, risk: "normal"))
        }
        if current.startURL != proposed.startURL {
            out.append(Change(field: "startURL", before: current.startURL,
                              after: proposed.startURL, risk: "breaking"))
        }
        if (current.manifestScope ?? "") != (proposed.manifestScope ?? "") {
            out.append(Change(field: "scope", before: current.manifestScope ?? "",
                              after: proposed.manifestScope ?? "", risk: "breaking"))
        }
        if (current.manifestDisplay ?? "") != (proposed.manifestDisplay ?? "") {
            out.append(Change(field: "display", before: current.manifestDisplay ?? "",
                              after: proposed.manifestDisplay ?? "", risk: "breaking"))
        }
        if (current.themeColor ?? "") != (proposed.themeColor ?? "") {
            out.append(Change(field: "themeColor", before: current.themeColor ?? "",
                              after: proposed.themeColor ?? "", risk: "normal"))
        }
        if (current.backgroundColor ?? "") != (proposed.backgroundColor ?? "") {
            out.append(Change(field: "backgroundColor", before: current.backgroundColor ?? "",
                              after: proposed.backgroundColor ?? "", risk: "normal"))
        }
        if (current.iconSHA256 ?? "") != (proposed.iconSHA256 ?? "") {
            out.append(Change(field: "icon",
                              before: iconLabel(current.iconSHA256),
                              after: iconLabel(proposed.iconSHA256),
                              risk: "normal"))
        }
        return out
    }

    static func iconLabel(_ sha256: String?) -> String {
        guard let sha256, !sha256.isEmpty else { return "" }
        return "sha256:" + sha256.lowercased()
    }

    static func iconURL(in manifest: WebAppManifestCore.Manifest) -> URL? {
        WebAppManifestCore.bestIcon(manifest.icons)
    }

    /// nil = 合法；否则返回稳定原因码。
    static func validateSnapshot(_ s: Snapshot) -> String? {
        guard let start = URL(string: s.startURL),
              let scheme = start.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = start.host?.lowercased(), !host.isEmpty else {
            return "invalid-start-url"
        }
        guard !s.host.isEmpty, s.host.lowercased() == host else { return "invalid-host" }
        if let raw = s.manifestScope, !raw.isEmpty {
            guard let scope = URL(string: raw),
                  WebAppManifestCore.isSameOrigin(scope, start),
                  WebAppManifestCore.path(scope: scope, contains: start) else {
                return "invalid-scope"
            }
        }
        if let raw = s.manifestSourceURL, !raw.isEmpty {
            guard let source = URL(string: raw),
                  let sourceScheme = source.scheme?.lowercased(),
                  sourceScheme == "http" || sourceScheme == "https",
                  source.host != nil else {
                return "invalid-source-url"
            }
        }
        if let display = s.manifestDisplay, !display.isEmpty,
           !["standalone", "fullscreen", "minimal-ui", "browser"].contains(display) {
            return "invalid-display"
        }
        return nil
    }

    static func blockingRisk(_ changes: [Change]) -> Bool {
        changes.contains { $0.risk == "breaking" }
    }

    /// 最新在前，仅保留 keep 条；同时间按 id 稳定排序。
    static func prunedHistory(_ entries: [HistoryEntry], keep: Int = 3) -> [HistoryEntry] {
        let limit = max(0, keep)
        let sorted = entries.sorted { a, b in
            if a.savedAt != b.savedAt { return a.savedAt > b.savedAt }
            return a.id.uuidString < b.id.uuidString
        }
        return Array(sorted.prefix(limit))
    }
}
