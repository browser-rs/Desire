import Foundation

/// 命中钓鱼名单时挂到标签页 `lastError` 上的错误——错误页据它渲染警告页（v0.8.92 件 5）。
nonisolated struct PhishingWarning: Error, Sendable, Equatable {
    let url: URL
    /// 命中的注册域（白名单按它记）。
    let domain: String
    /// 命中的名单源名字（"PhishTank"、"fixture"…），警告页如实写明来源。
    let source: String
    let listUpdated: Date
    /// 诊断用（v0.9.18 ①-2）：本地规则命中时写明依据，例如 "lookalike of apple"。
    var reason: String? = nil
}

// MARK: - 注册域（eTLD+1）

/// 注册域解析，规则来自随包的 Public Suffix List（publicsuffix.org，MPL 2.0，
/// `public_suffix_list.dat` 含私有域段——`foo.github.io` 算独立注册域，共享托管
/// 上的一个钓鱼页不会连累整个托管域）。纯函数值类型：每次导航查一次是微秒级。
nonisolated struct RegisteredDomainResolver: Sendable {
    private let rules: Set<String>
    private let exceptions: Set<String>

    /// - Parameter publicSuffixList: `public_suffix_list.dat` 的全文。
    init(publicSuffixList: String) {
        var rules: Set<String> = []
        var exceptions: Set<String> = []
        for rawLine in publicSuffixList.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("//") else { continue }
            // PSL 用 Unicode 写规则，URL.host 给的是 punycode：非 ASCII 规则转码后再入表。
            let ascii = Self.asciiRule(line)
            if ascii.hasPrefix("!") {
                exceptions.insert(String(ascii.dropFirst()))
            } else {
                rules.insert(ascii)
            }
        }
        self.rules = rules
        self.exceptions = exceptions
    }

    /// 随包的那份列表；App 包里找不到（harness / 工具进程）时返回 nil，调用方决定怎么办。
    static func bundled() -> RegisteredDomainResolver? {
        guard let url = Bundle.main.url(forResource: "public_suffix_list", withExtension: "dat"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return RegisteredDomainResolver(publicSuffixList: text)
    }

    /// 主机的注册域；公共后缀本身、IP 字面量、单标签主机、空串都返回 nil。
    func registeredDomain(of rawHost: String) -> String? {
        var host = rawHost.lowercased()
        while host.hasSuffix(".") { host.removeLast() }
        guard !host.isEmpty, !host.contains(":") else { return nil }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard !labels.contains(""), labels.count >= 2 else { return nil }
        if labels.allSatisfy({ Int($0) != nil }) { return nil }
        // 找最长的公共后缀：命中例外规则 → 后缀从下一段开始；否则逐段右移。
        var suffixStart = labels.count - 1
        loop: for i in 0..<(labels.count - 1) {
            let suffix = labels[i...].joined(separator: ".")
            if exceptions.contains(suffix) {
                suffixStart = i + 1
                break loop
            }
            if rules.contains(suffix) {
                suffixStart = i
                break loop
            }
            if rules.contains("*." + labels[(i + 1)...].joined(separator: ".")) {
                suffixStart = i
                break loop
            }
        }
        guard suffixStart >= 1 else { return nil }
        return labels[(suffixStart - 1)...].joined(separator: ".")
    }

    /// 某个后缀本身是否是公共后缀（`com`、`hk`、`co.uk`、`github.io`…）。
    /// 用于区分 "google.com.hk"（官方域 + 国家/地区公共后缀）与
    /// "paypal.com.evil.cn"（官方域嵌在别家注册域里）。
    func isPublicSuffix(_ rawSuffix: String) -> Bool {
        var suffix = rawSuffix.lowercased()
        while suffix.hasSuffix(".") { suffix.removeLast() }
        guard !suffix.isEmpty else { return false }
        if exceptions.contains(suffix) { return false }   // 例外 = 可注册，不是后缀
        if rules.contains(suffix) { return true }
        if let dot = suffix.firstIndex(of: ".") {
            let parent = String(suffix[suffix.index(after: dot)...])
            if rules.contains("*." + parent) { return true }
        }
        return false
    }

    /// 一条 PSL 规则转成 punycode 形态；转不了的（非域名文本）原样返回，等于匹配不上。
    private static func asciiRule(_ line: String) -> String {
        guard line.unicodeScalars.contains(where: { $0.value > 127 }) else { return line }
        var prefix = ""
        var body = line
        for marker in ["!", "*."] where line.hasPrefix(marker) {
            prefix = marker
            body = String(line.dropFirst(marker.count))
            break
        }
        guard let host = URL(string: "http://\(body)")?.host else { return line }
        return prefix + host.lowercased()
    }
}

// MARK: - 名单解析

nonisolated enum PhishingListFormat: Sendable, Equatable {
    /// 每行一个 URL（通用文本名单形态；桥的 fixture 用这种）。
    case urlPerLine
    /// 对象数组，每项一个 `url`（PhishTank online-valid.json）。
    case phishTankJSON
    /// 首行表头 `phish_id,url,…`，之后每行第二条是 URL（PhishTank online-valid.csv）。
    case phishTankCSV
}

nonisolated struct PhishingListParseResult: Sendable, Equatable {
    var domains: Set<String>
    /// 条目总数（行数 / JSON 元素数）。
    var total: Int
    /// 成功解析出注册域的条目数。
    var parsed: Int

    /// 校验：条目数下限 + 可解析率 ≥ 99%。不通过返回原因，调用方**不安装**这份名单——
    /// 源站改版 / 返回了 HTML 错误页时，宁可保持"未就绪"也不拿半份名单当真的用。
    func rejectionReason(minimumEntries: Int) -> String? {
        if total < minimumEntries {
            return "名单条目过少（\(total)，下限 \(minimumEntries)）"
        }
        let rate = total == 0 ? 0 : Double(parsed) / Double(total)
        if rate < 0.99 {
            let percent = Int((rate * 100).rounded())
            return "可解析率只有 \(percent)%（\(parsed)/\(total)）"
        }
        return nil
    }
}

nonisolated enum PhishingListParser {
    /// 先按内容判格式：`[` / `{` 开头是 JSON；首行含 `phish_id,url` 是 CSV；其余按每行一个 URL。
    static func detectFormat(text: String) -> PhishingListFormat {
        let head = text.drop(while: { $0.isWhitespace || $0.isNewline }).prefix(64)
        if head.hasPrefix("[") || head.hasPrefix("{") { return .phishTankJSON }
        if head.contains("phish_id,url") { return .phishTankCSV }
        return .urlPerLine
    }

    static func parse(text: String, format: PhishingListFormat,
                      resolver: RegisteredDomainResolver) -> PhishingListParseResult {
        switch format {
        case .phishTankJSON:
            guard let data = text.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) else {
                return PhishingListParseResult(domains: [], total: 0, parsed: 0)
            }
            let items = (object as? [[String: Any]]) ?? ((object as? [String: Any])?["data"] as? [[String: Any]]) ?? []
            let urls = items.compactMap { $0["url"] as? String }
            return collect(urls, resolver: resolver)
        case .phishTankCSV:
            let lines = text.split(whereSeparator: \.isNewline).map(String.init)
            let urls = lines.dropFirst().compactMap { line -> String? in
                let columns = line.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false)
                return columns.count == 2 ? String(columns[1]) : nil
            }
            return collect(Array(urls), resolver: resolver, totalOverride: max(0, lines.count - 1))
        case .urlPerLine:
            let lines = text.split(whereSeparator: \.isNewline).map {
                $0.trimmingCharacters(in: .whitespaces)
            }.filter { !$0.isEmpty && !$0.hasPrefix("#") }
            return collect(lines, resolver: resolver)
        }
    }

    private static func collect(_ urls: [String], resolver: RegisteredDomainResolver,
                                totalOverride: Int? = nil) -> PhishingListParseResult {
        var domains: Set<String> = []
        var parsed = 0
        for raw in urls {
            if let url = URL(string: raw),
               let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
               let host = url.host,
               let domain = resolver.registeredDomain(of: host) {
                domains.insert(domain)
                parsed += 1
            }
        }
        return PhishingListParseResult(domains: domains, total: totalOverride ?? urls.count, parsed: parsed)
    }
}

// MARK: - 白名单与判定

/// "继续访问"的本站白名单：注册域 → 放行截止（默认 7 天），到期自动失效。
nonisolated struct SafeBrowsingWhitelist: Codable, Sendable, Equatable {
    private(set) var until: [String: Date] = [:]

    func allows(_ domain: String, now: Date) -> Bool {
        guard let expiry = until[domain.lowercased()] else { return false }
        return expiry > now
    }

    mutating func allow(_ domain: String, now: Date, days: Int = 7) {
        guard !domain.isEmpty else { return }
        until[domain.lowercased()] = now.addingTimeInterval(TimeInterval(days) * 86400)
    }

    mutating func revoke(_ domain: String) {
        until.removeValue(forKey: domain.lowercased())
    }

    /// 清掉已过期的条目，返回被清掉的域（调用方据此决定要不要落盘）。
    @discardableResult
    mutating func prune(now: Date) -> [String] {
        let expired = until.filter { $0.value <= now }.map(\.key)
        for domain in expired { until.removeValue(forKey: domain) }
        return expired
    }

    /// 仍在有效期内的条目，按到期时间升序。
    func active(now: Date) -> [(domain: String, until: Date)] {
        until.filter { $0.value > now }
            .map { (domain: $0.key, until: $0.value) }
            .sorted { $0.until < $1.until }
    }
}

nonisolated enum SafeBrowsingVerdict: Sendable, Equatable {
    case allow
    case warn(PhishingWarning)
}

/// 随包的本地高置信规则（v0.9.14 ①-3）。
///
/// 不冒充信誉库：只拦两类非常明确的仿冒——品牌域名被嵌进别人的注册域
/// （`paypal.com.evil.cn`），以及“品牌 + login/verify/secure…”连字符标签落在
/// 非品牌注册域（`appleid-verify.com`）。官方注册域及其子域永远放行。
nonisolated enum SafeBrowsingLocalRules {
    static let sourceName = "Local rules"

    /// 品牌 → 官方注册域。只放常用、仿冒价值高的品牌。
    private static let brands: [String: Set<String>] = [
        "apple": ["apple.com", "icloud.com"],
        "icloud": ["icloud.com", "apple.com"],
        "paypal": ["paypal.com"],
        "microsoft": ["microsoft.com", "live.com", "outlook.com", "office.com"],
        "google": ["google.com", "gmail.com"],
        "amazon": ["amazon.com", "amazon.co.uk", "amazon.de", "amazon.co.jp"],
        "netflix": ["netflix.com"],
        "facebook": ["facebook.com"],
        "instagram": ["instagram.com"],
        "whatsapp": ["whatsapp.com"],
        "binance": ["binance.com"],
        "coinbase": ["coinbase.com"],
        "chase": ["chase.com"],
        "wellsfargo": ["wellsfargo.com"],
        "bankofamerica": ["bankofamerica.com"],
        "dhl": ["dhl.com"],
        "fedex": ["fedex.com"],
        "ups": ["ups.com"],
        "usps": ["usps.com"],
        "steam": ["steampowered.com", "steamcommunity.com"],
        "epicgames": ["epicgames.com"],
    ]

    private static let triggers: Set<String> = [
        "login", "signin", "verify", "verification", "secure", "security",
        "account", "billing", "payment", "update", "confirm", "unlock",
    ]

    private static var officialDomains: Set<String> {
        Set(brands.values.flatMap { $0 })
    }

    struct LocalRuleMatch: Equatable, Sendable {
        var brand: String
        /// 命中来自 IDN 同形折叠（而不是 ASCII 品牌/连字符规则）。
        var isHomograph: Bool
    }

    /// 命中返回品牌名（诊断/测试用），否则 nil。
    static func matchedBrand(host rawHost: String, registeredDomain: String?) -> String? {
        matchedRule(host: rawHost, registeredDomain: registeredDomain)?.brand
    }

    static func matchedRule(host rawHost: String, registeredDomain: String?,
                            resolver: RegisteredDomainResolver? = nil) -> LocalRuleMatch? {
        var host = rawHost.lowercased()
        while host.hasSuffix(".") { host.removeLast() }
        guard !host.isEmpty, !host.contains(":") else { return nil }
        // IDN 同形（v0.9.18 ①-2）：不依赖注册域解析（punycode 域可能拿不到
        // PSL 结果），先做混淆折叠；官方 ASCII 域不可能是 xn--，不会误伤。
        if let brand = HomographCore.brandLookalike(host: host, brands: brands) {
            return LocalRuleMatch(brand: brand, isHomograph: true)
        }
        guard let registered = registeredDomain?.lowercased(),
              !registered.isEmpty else { return nil }
        // 官方域及其子域不碰。
        for official in officialDomains
        where registered == official || host == official || host.hasSuffix("." + official) {
            return nil
        }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        // 官方域名原样出现在非尾部（`paypal.com.evil.cn`）。
        for (brand, domains) in brands {
            for official in domains {
                let parts = official.split(separator: ".").map(String.init)
                guard parts.count <= labels.count else { continue }
                for start in 0...(labels.count - parts.count) {
                    guard Array(labels[start..<(start + parts.count)]) == parts else { continue }
                    if start + parts.count < labels.count {
                        // 官方域后面只剩公共后缀（google.com.hk / amazon.com.au）=
                        // 品牌自己的国家/地区域，放行；后面还有可注册标签才是
                        // "官方域嵌在别家注册域里"（paypal.com.evil.cn）。
                        let suffix = labels[(start + parts.count)...]
                            .joined(separator: ".")
                        if resolver?.isPublicSuffix(suffix) == true { continue }
                        return LocalRuleMatch(brand: brand, isHomograph: false)
                    }
                }
            }
        }
        // 连字符标签：品牌 token + 敏感动作 token。
        for label in labels {
            let tokens = label.split(whereSeparator: { $0 == "-" || $0 == "_" }).map(String.init)
            guard tokens.count >= 2 else { continue }
            guard tokens.contains(where: { triggers.contains($0) }) else { continue }
            for (brand, _) in brands {
                if tokens.contains(where: { token in
                    token == brand || token == brand + "id"
                        || (token.hasPrefix(brand) && token.count <= brand.count + 4)
                }) {
                    return LocalRuleMatch(brand: brand, isHomograph: false)
                }
            }
        }
        return nil
    }
}

/// 导航判定（决策稿 §4 / §5）：关闭、名单缺失、名单超过 7 天未更新 → 一律放行；
/// 只看 http(s)、IP 字面量与非注册域主机放行；白名单放行。
nonisolated enum SafeBrowsingPolicy {
    static let staleAfter: TimeInterval = 7 * 86400
    static let updateInterval: TimeInterval = 24 * 3600
    static let minimumEntries = 100

    static func isStale(lastUpdated: Date?, now: Date) -> Bool {
        guard let lastUpdated else { return true }
        return now.timeIntervalSince(lastUpdated) > staleAfter
    }

    /// - Parameter lists: 仍在有效期内的名单（名字 → 注册域集合）。
    static func verdict(url: URL, enabled: Bool, lists: [(name: String, domains: Set<String>)],
                        lastUpdated: Date?, whitelist: SafeBrowsingWhitelist,
                        resolver: RegisteredDomainResolver, now: Date) -> SafeBrowsingVerdict {
        guard enabled, !lists.isEmpty, !isStale(lastUpdated: lastUpdated, now: now) else { return .allow }
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host,
              let domain = resolver.registeredDomain(of: host) else { return .allow }
        guard !whitelist.allows(domain, now: now) else { return .allow }
        let sources = lists.filter { $0.domains.contains(domain) }.map(\.name).sorted()
        guard !sources.isEmpty else { return .allow }
        return .warn(PhishingWarning(url: url, domain: domain, source: sources.joined(separator: " + "),
                                     listUpdated: lastUpdated ?? now))
    }
}
