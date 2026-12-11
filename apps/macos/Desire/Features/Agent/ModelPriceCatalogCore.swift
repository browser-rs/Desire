import Foundation

/// 内置模型价目 + 归一化匹配（v0.9.16 ②-1，Foundation-only）。
///
/// 价目是**估算**，随版本更新；用户 `modelPrices` 永远优先。只收公开、
/// 稳定的 list price，拿不准的模型不猜（返回 nil，UI 显示未知）。
nonisolated enum ModelPriceCatalogCore {
    enum Source: String, Sendable {
        case custom
        case builtIn
        case unknown
    }

    struct Lookup: Equatable, Sendable {
        var price: ModelPrice
        var source: Source
        var matchedID: String
    }

    /// 美元 / 每百万 token（input, output）。
    static let catalog: [String: ModelPrice] = [
        // OpenAI（2025 list price）
        "gpt-4o": ModelPrice(inputPerMTok: 2.50, outputPerMTok: 10.00),
        "gpt-4o-mini": ModelPrice(inputPerMTok: 0.15, outputPerMTok: 0.60),
        "gpt-4.1": ModelPrice(inputPerMTok: 2.00, outputPerMTok: 8.00),
        "gpt-4.1-mini": ModelPrice(inputPerMTok: 0.40, outputPerMTok: 1.60),
        "o3": ModelPrice(inputPerMTok: 2.00, outputPerMTok: 8.00),
        "o4-mini": ModelPrice(inputPerMTok: 1.10, outputPerMTok: 4.40),
        // Anthropic
        "claude-3-5-sonnet": ModelPrice(inputPerMTok: 3.00, outputPerMTok: 15.00),
        "claude-3-5-haiku": ModelPrice(inputPerMTok: 0.80, outputPerMTok: 4.00),
        "claude-sonnet-4": ModelPrice(inputPerMTok: 3.00, outputPerMTok: 15.00),
        "claude-opus-4": ModelPrice(inputPerMTok: 15.00, outputPerMTok: 75.00),
        // DeepSeek
        "deepseek-chat": ModelPrice(inputPerMTok: 0.27, outputPerMTok: 1.10),
        "deepseek-reasoner": ModelPrice(inputPerMTok: 0.55, outputPerMTok: 2.19),
        // Google
        "gemini-2.0-flash": ModelPrice(inputPerMTok: 0.10, outputPerMTok: 0.40),
        "gemini-2.5-pro": ModelPrice(inputPerMTok: 1.25, outputPerMTok: 10.00),
    ]

    /// 用户价目优先；否则内置归一化匹配；都没有 → nil。
    static func lookup(model: String?,
                       custom: [String: ModelPrice]) -> Lookup? {
        guard let raw = model?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        if let exact = custom[raw], exact.isKnown {
            return Lookup(price: exact, source: .custom, matchedID: raw)
        }
        let normalized = normalize(raw)
        if let hit = custom.first(where: { normalize($0.key) == normalized }),
           hit.value.isKnown {
            return Lookup(price: hit.value, source: .custom,
                          matchedID: hit.key)
        }
        guard let key = catalogKey(for: normalized),
              let price = catalog[key] else { return nil }
        return Lookup(price: price, source: .builtIn, matchedID: key)
    }

    /// 去掉 provider 前缀、日期/最新后缀，转小写。
    static func normalize(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let slash = text.lastIndex(of: "/") {
            text = String(text[text.index(after: slash)...])
        }
        if let colon = text.lastIndex(of: ":") {
            text = String(text[..<colon])
        }
        let suffixes = ["-latest", "-preview", "-thinking"]
        for suffix in suffixes where text.hasSuffix(suffix) {
            text.removeLast(suffix.count)
        }
        // -YYYY-MM-DD / -YYYYMMDD
        if let range = text.range(of: #"-\d{4}-\d{2}-\d{2}$"#,
                                  options: .regularExpression) {
            text.removeSubrange(range)
        } else if let range = text.range(of: #"-\d{8}$"#,
                                         options: .regularExpression) {
            text.removeSubrange(range)
        }
        return text
    }

    /// 只做精确匹配（日期后缀已在 normalize 去掉）；不按前缀猜，
    /// 否则 o3-mini 会误用 o3 的价。
    private static let aliases: [String: String] = [
        "claude-3-5-sonnet-v2": "claude-3-5-sonnet",
        "claude-3-5-sonnet-v1": "claude-3-5-sonnet",
        "claude-sonnet-4-0": "claude-sonnet-4",
        "claude-opus-4-0": "claude-opus-4",
        "gpt-4o-2024-05-13": "gpt-4o",
        "gpt-4o-2024-08-06": "gpt-4o",
        "gpt-4o-2024-11-20": "gpt-4o",
    ]

    private static func catalogKey(for normalized: String) -> String? {
        let key = aliases[normalized] ?? normalized
        return catalog[key] != nil ? key : nil
    }
}
