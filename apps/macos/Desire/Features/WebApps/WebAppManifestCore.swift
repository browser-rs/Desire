import Foundation

/// Web App Manifest 解析（v0.9.9 ①-1，Foundation-only）。
///
/// 只负责把页面声明的 manifest 变成可安装的快照：名称、start_url、scope、
/// display、主题色与图标候选。网络抓取在 `WebAppManifestService`；这里不碰
/// WebKit/AppKit，便于 harness 直接测。
nonisolated enum WebAppManifestCore {
    struct Icon: Equatable, Sendable {
        var url: URL
        var sizes: [String]
        var type: String?
        var purpose: String?
    }

    struct Manifest: Equatable, Sendable {
        var name: String
        var shortName: String?
        var startURL: URL
        var scope: URL
        var display: String
        var themeColor: String?
        var backgroundColor: String?
        var icons: [Icon]
        var sourceURL: URL?
        var warnings: [String]
    }

    static let maxDataBytes = 1_048_576

    /// JSON 数据 → 快照。坏 JSON/跨源 start_url/scope 返回 nil。
    /// baseURL 默认为页面 URL；直接抓 manifest 时传 manifest URL 作为相对地址基准。
    static func parse(data: Data, pageURL: URL, sourceURL: URL? = nil,
                      baseURL: URL? = nil) -> Manifest? {
        guard data.count <= maxDataBytes,
              let object = try? JSONSerialization.jsonObject(with: data) else { return nil }
        return parse(json: object, pageURL: pageURL, sourceURL: sourceURL, baseURL: baseURL)
    }

    static func parse(json: Any, pageURL: URL, sourceURL: URL? = nil,
                      baseURL: URL? = nil) -> Manifest? {
        guard let dict = json as? [String: Any] else { return nil }
        let base = baseURL ?? pageURL
        let rawStart = string(dict["start_url"])
        let start = rawStart.flatMap { resolve($0, base: base) } ?? pageURL
        guard isHTTP(start), isSameOrigin(start, pageURL) else { return nil }

        let rawScope = string(dict["scope"])
        // manifest 里的相对 URL 以 manifest/页面 URL 为基，不是以 start_url 为基
        // （`./app/` + `/app/start` 若以 start 为基会变成 `/app/app/`，scope 不覆盖）。
        let scope = rawScope.flatMap { resolve($0, base: base) }
            ?? start.deletingLastPathComponent()
        guard isHTTP(scope), isSameOrigin(scope, pageURL) else { return nil }
        guard path(scope: scope, contains: start) else { return nil }

        var warnings: [String] = []
        let rawName = localizedString(dict["name"]) ?? localizedString(dict["short_name"])
        let fallback = pageURL.host ?? "Web App"
        let name = rawName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if name.isEmpty { warnings.append("missing name; using host") }

        let display = (string(dict["display"]) ?? "browser").lowercased()
        let allowedDisplays = ["fullscreen", "standalone", "minimal-ui", "browser"]
        let displayMode = allowedDisplays.contains(display) ? display : "browser"
        if !allowedDisplays.contains(display) { warnings.append("unknown display; using browser") }

        let theme = color(dict["theme_color"])
        if theme == nil, dict["theme_color"] != nil { warnings.append("invalid theme_color") }
        let background = color(dict["background_color"])
        if background == nil, dict["background_color"] != nil {
            warnings.append("invalid background_color")
        }

        var icons: [Icon] = []
        if let rawIcons = dict["icons"] as? [[String: Any]] {
            for raw in rawIcons {
                guard let rawURL = string(raw["src"]),
                      let url = resolve(rawURL, base: start),
                      isHTTP(url) else { continue }
                let sizes = string(raw["sizes"])?
                    .split(whereSeparator: { $0 == " " || $0 == "," })
                    .map(String.init) ?? []
                icons.append(Icon(url: url, sizes: sizes,
                                  type: string(raw["type"])?.lowercased(),
                                  purpose: string(raw["purpose"])?.lowercased()))
            }
        }
        if icons.isEmpty { warnings.append("no usable icons; favicon fallback") }
        return Manifest(name: name.isEmpty ? fallback : name,
                        shortName: localizedString(dict["short_name"]),
                        startURL: start, scope: scope,
                        display: displayMode, themeColor: theme,
                        backgroundColor: background, icons: icons,
                        sourceURL: sourceURL, warnings: warnings)
    }

    /// 解析相对 URL（start_url/scope/icon src）。
    static func resolve(_ raw: String, base: URL) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return URL(string: trimmed, relativeTo: base)?.absoluteURL
    }

    static func isSameOrigin(_ a: URL, _ b: URL) -> Bool {
        guard let ascheme = a.scheme?.lowercased(), let bscheme = b.scheme?.lowercased(),
              ascheme == bscheme, ascheme == "http" || ascheme == "https",
              let ahost = a.host?.lowercased(), let bhost = b.host?.lowercased() else {
            return false
        }
        return ahost == bhost && effectivePort(a) == effectivePort(b)
    }

    /// scope 必须覆盖 start_url 的路径（`/app/` 覆盖 `/app/index.html`）。
    static func path(scope: URL, contains url: URL) -> Bool {
        let base = scope.path.isEmpty ? "/" : scope.path
        let target = url.path.isEmpty ? "/" : url.path
        if base == "/" { return true }
        let normalized = base.hasSuffix("/") ? base : base + "/"
        return target == base || target.hasPrefix(normalized)
    }

    /// 最好的图标：优先带显式像素尺寸的位图（512/192、PNG 加权）、purpose 不含
    /// monochrome；`sizes:"any"` 的 SVG 只在没有显式尺寸位图时兜底，避免把
    /// 48×46 的站点 favicon 当成启动器图标放大成糊图。失败返回 nil。
    static func bestIcon(_ icons: [Icon]) -> URL? {
        let candidates = icons.filter { icon in
            !(icon.purpose?.contains("monochrome") == true)
        }
        guard !candidates.isEmpty else { return nil }
        let raster = candidates.filter { icon in
            explicitSize(icon) > 0 && !isVector(icon)
        }
        let pool = raster.isEmpty ? candidates : raster
        return pool.max { score($0) < score($1) }?.url
    }

    private static func isVector(_ icon: Icon) -> Bool {
        if icon.type == "image/svg+xml" { return true }
        return icon.url.pathExtension.lowercased() == "svg"
    }

    private static func explicitSize(_ icon: Icon) -> Int {
        var best = 0
        for size in icon.sizes {
            let lower = size.lowercased()
            guard lower != "any" else { continue }
            let parts = lower.split(separator: "x")
            guard parts.count == 2, let w = Int(parts[0]), let h = Int(parts[1]) else { continue }
            best = max(best, max(w, h))
        }
        return best
    }

    /// 校验并规范化颜色；非法返回 nil。支持 #RGB/#RGBA/#RRGGBB/#RRGGBBAA。
    static func color(_ raw: Any?) -> String? {
        guard var value = string(raw)?.trimmingCharacters(in: .whitespacesAndNewlines),
              value.hasPrefix("#") else { return nil }
        value.removeFirst()
        guard value.count == 3 || value.count == 4 || value.count == 6 || value.count == 8,
              value.allSatisfy({ $0.isHexDigit }) else { return nil }
        if value.count == 3 || value.count == 4 {
            value = value.map { "\($0)\($0)" }.joined()
        }
        return "#" + value.uppercased()
    }

    // MARK: - 私有

    private static func score(_ icon: Icon) -> Int {
        var best = explicitSize(icon)
        if isVector(icon) {
            // 仅作兜底：同样显式尺寸下位图优先；无尺寸的 SVG 不虚报超大尺寸。
            if best == 0 { best = 16 }
        } else if best == 0 && icon.sizes.contains(where: { $0.lowercased() == "any" }) {
            best = 32
        }
        if icon.type == "image/png" || icon.url.pathExtension.lowercased() == "png" {
            best += 8
        }
        return best
    }

    private static func effectivePort(_ url: URL) -> Int {
        if let port = url.port { return port }
        return url.scheme?.lowercased() == "https" ? 443 : 80
    }

    private static func isHTTP(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }

    private static func string(_ value: Any?) -> String? {
        if let s = value as? String { return s }
        return nil
    }

    /// name/short_name 允许 `{ "en": "...", "zh-Hans": "..." }`。
    private static func localizedString(_ value: Any?) -> String? {
        if let s = value as? String { return s }
        guard let dict = value as? [String: Any] else { return nil }
        if let en = dict["en"] as? String { return en }
        if let enUS = dict["en-US"] as? String { return enUS }
        return dict.values.compactMap { $0 as? String }.first
    }
}
