import Foundation

/// 运营内容就绪预检（v0.9.35 P-06，Foundation-only 进 harness）。
/// 零写入、零网络：把空字段、渠道硬上限、占位符/过度承诺/版本、链接/标签、
/// 重复标题、证据来源和本地素材尺寸探测汇总为确定性的 blocker/warning 报告。
/// 旧 `PromotionPreflight.check` 的文案规则继续保留，避免破坏既有工作流。
nonisolated enum PromotionContentReadinessCore {
    enum Severity: String, Codable, CaseIterable {
        case blocker
        case warning
        case info

        var rank: Int {
            switch self {
            case .blocker: 0
            case .warning: 1
            case .info: 2
            }
        }
    }

    enum Code: String, Codable, CaseIterable {
        case titleEmpty = "title-empty"
        case titleTooLong = "title-too-long"
        case bodyEmpty = "body-empty"
        case bodyTooLong = "body-too-long"
        case bodyTooShort = "body-too-short"
        case placeholderPresent = "placeholder-present"
        case overclaimPresent = "overclaim-present"
        case versionMismatch = "version-mismatch"
        case linkMissing = "link-missing"
        case linkInvalid = "link-invalid"
        case duplicateTitle = "duplicate-title"
        case hashtagMissing = "hashtag-missing"
        case channelUnknown = "channel-unknown"
        case evidenceMissing = "evidence-missing"
        case evidenceInvalid = "evidence-invalid"
        case assetMissing = "asset-missing"
        case assetUnreadable = "asset-unreadable"
        case assetDimensionMismatch = "asset-dimension-mismatch"
        case assetUnsafePath = "asset-unsafe-path"
    }

    struct ChannelSnapshot: Equatable {
        var slug: String
        var platform: String
        var maxTitleLength: Int?
        var maxBodyLength: Int?
        var hashtags: String
        var isEnabled: Bool

        init(slug: String, platform: String, maxTitleLength: Int?,
             maxBodyLength: Int?, hashtags: String, isEnabled: Bool = true) {
            self.slug = slug
            self.platform = platform
            self.maxTitleLength = maxTitleLength
            self.maxBodyLength = maxBodyLength
            self.hashtags = hashtags
            self.isEnabled = isEnabled
        }

        init(channel: PromotionChannel) {
            self.init(slug: channel.slug, platform: channel.platform,
                      maxTitleLength: channel.maxTitleLength,
                      maxBodyLength: channel.maxBodyLength,
                      hashtags: channel.hashtags, isEnabled: channel.isEnabled)
        }
    }

    struct AssetProbe: Equatable {
        var relativeName: String
        var path: String?
        var exists: Bool
        var readable: Bool
        var width: Int?
        var height: Int?
        var expectedWidth: Int?
        var expectedHeight: Int?
        var source: String? = nil
        var capturedAt: Date? = nil

        init(relativeName: String, path: String? = nil, exists: Bool = false,
             readable: Bool = false, width: Int? = nil, height: Int? = nil,
             expectedWidth: Int? = nil, expectedHeight: Int? = nil,
             source: String? = nil, capturedAt: Date? = nil) {
            self.relativeName = relativeName
            self.path = path
            self.exists = exists
            self.readable = readable
            self.width = width
            self.height = height
            self.expectedWidth = expectedWidth
            self.expectedHeight = expectedHeight
            self.source = source
            self.capturedAt = capturedAt
        }
    }

    struct Input: Equatable {
        var postID: UUID? = nil
        var title: String
        var body: String
        var platform: String = ""
        var url: String? = nil
        var appVersion: String? = nil
        var recentTitles: [String] = []
        var channel: ChannelSnapshot? = nil
        var requestedChannelSlug: String? = nil
        var assets: [AssetProbe] = []
        var evidenceRefs: [String] = []

        init(postID: UUID? = nil, title: String, body: String, platform: String = "",
             url: String? = nil, appVersion: String? = nil, recentTitles: [String] = [],
             channel: ChannelSnapshot? = nil, requestedChannelSlug: String? = nil,
             assets: [AssetProbe] = [], evidenceRefs: [String] = []) {
            self.postID = postID
            self.title = title
            self.body = body
            self.platform = platform
            self.url = url
            self.appVersion = appVersion
            self.recentTitles = recentTitles
            self.channel = channel
            self.requestedChannelSlug = requestedChannelSlug
            self.assets = assets
            self.evidenceRefs = evidenceRefs
        }
    }

    struct Diagnostic: Equatable, Codable {
        var severity: Severity
        var code: Code
        var path: String
        var message: String
        var channelSlug: String?

        var codeValue: String { code.rawValue }
    }

    struct Report: Equatable {
        var diagnostics: [Diagnostic]
        var ready: Bool
        var fingerprint: String
        var coverage: [String: Int]

        var blockers: [Diagnostic] { diagnostics.filter { $0.severity == .blocker } }
        var warnings: [Diagnostic] { diagnostics.filter { $0.severity == .warning } }
        var infos: [Diagnostic] { diagnostics.filter { $0.severity == .info } }

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "ready": ready,
                "status": ready ? "ready" : "blocked",
                "fingerprint": fingerprint,
                "blockerCount": blockers.count,
                "warningCount": warnings.count,
                "infoCount": infos.count,
                "blockers": blockers.map { Self.diagnosticJSON($0) },
                "warnings": warnings.map { Self.diagnosticJSON($0) },
                "infos": infos.map { Self.diagnosticJSON($0) },
                "diagnostics": diagnostics.map { Self.diagnosticJSON($0) },
                "coverage": coverage,
            ]
        }

        static func diagnosticJSON(_ d: Diagnostic) -> [String: Any] {
            var row: [String: Any] = [
                "severity": d.severity.rawValue,
                "code": d.code.rawValue,
                "path": d.path,
                "message": d.message,
            ]
            if let slug = d.channelSlug, !slug.isEmpty { row["channelSlug"] = slug }
            return row
        }
    }

    static let placeholderTokens = ["TODO", "待补", "待填", "XXX", "占位", "{{", "【】"]
    static let promiseTokens = ["绝对", "保证", "史上最", "最强", "第一", "永久免费", "100%", "秒杀一切"]
    static let genericTitleLimit = 40
    static let genericBodyMinimum = 60

    static func placeholderHit(in text: String) -> String? {
        placeholderTokens.first(where: { text.contains($0) })
    }

    static func promiseHits(in text: String) -> [String] {
        promiseTokens.filter { text.contains($0) }
    }

    static func mentionedVersions(in text: String) -> Set<String> {
        PromotionPreflight.mentionedVersions(in: text)
    }

    static func isSafeRelativeAssetName(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("/"), !trimmed.contains("\\"),
              !trimmed.contains("\0") else { return false }
        let parts = trimmed.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !parts.contains(".."), !parts.contains(".") else { return false }
        return true
    }

    static func report(_ input: Input) -> Report {
        let title = input.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = input.body.trimmingCharacters(in: .whitespacesAndNewlines)
        let channel = input.channel
        let channelSlug = channel?.slug
        var out: [Diagnostic] = []

        func add(_ severity: Severity, _ code: Code, _ path: String, _ message: String) {
            out.append(Diagnostic(severity: severity, code: code, path: path,
                                  message: message, channelSlug: channelSlug))
        }

        if let requested = input.requestedChannelSlug?
            .trimmingCharacters(in: .whitespacesAndNewlines), !requested.isEmpty, channel == nil {
            add(.warning, .channelUnknown, "channel",
                String(localized: "Unknown channel preset — falling back to generic content rules."))
        }

        if title.isEmpty {
            add(.blocker, .titleEmpty, "title", String(localized: "Title is empty."))
        } else if let limit = channel?.maxTitleLength, title.count > limit {
            add(.blocker, .titleTooLong, "title",
                String(localized: "Title is \(title.count) characters; this channel allows \(limit)."))
        } else if channel == nil, title.count > genericTitleLimit {
            add(.warning, .titleTooLong, "title",
                String(localized: "Title is \(title.count) characters — most feeds truncate near \(genericTitleLimit)."))
        }

        if body.isEmpty {
            add(.blocker, .bodyEmpty, "body", String(localized: "Body is empty."))
        } else {
            if let limit = channel?.maxBodyLength, body.count > limit {
                add(.blocker, .bodyTooLong, "body",
                    String(localized: "Body is \(body.count) characters; this channel allows \(limit)."))
            }
            if body.count < genericBodyMinimum {
                add(.warning, .bodyTooShort, "body",
                    String(localized: "Body is only \(body.count) characters — explain why it is worth opening."))
            }
        }

        if let hit = placeholderHit(in: title) {
            add(.warning, .placeholderPresent, "title",
                String(localized: "Uncleaned placeholder “\(hit)” in the title."))
        }
        if let hit = placeholderHit(in: body) {
            add(.warning, .placeholderPresent, "body",
                String(localized: "Uncleaned placeholder “\(hit)” in the body."))
        }
        let titlePromises = promiseHits(in: title)
        if !titlePromises.isEmpty {
            add(.warning, .overclaimPresent, "title",
                String(localized: "Overclaiming words in the title: \(titlePromises.joined(separator: ", "))."))
        }
        let bodyPromises = promiseHits(in: body)
        if !bodyPromises.isEmpty {
            add(.warning, .overclaimPresent, "body",
                String(localized: "Overclaiming words in the body: \(bodyPromises.joined(separator: ", "))."))
        }

        if let version = input.appVersion?.trimmingCharacters(in: .whitespacesAndNewlines), !version.isEmpty {
            let stray = mentionedVersions(in: title + "\n" + body).filter { $0 != version }.sorted()
            if !stray.isEmpty {
                add(.warning, .versionMismatch, "body",
                    String(localized: "Mentions v\(stray.joined(separator: ", v")) but the app version is v\(version)."))
            }
        }

        let trimmedURL = input.url?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedURL.isEmpty {
            if let components = URLComponents(string: trimmedURL),
               let scheme = components.scheme?.lowercased(),
               scheme == "http" || scheme == "https",
               let host = components.host, !host.isEmpty {
                // valid link target
            } else {
                add(.warning, .linkInvalid, "url", String(localized: "Link URL is not a valid http(s) address."))
            }
        }
        if !body.contains("http"), trimmedURL.isEmpty {
            add(.warning, .linkMissing, "body",
                String(localized: "No link in the body — add the product or release page."))
        }

        for recent in input.recentTitles where MemoryModels.areNearDuplicates(recent, title) {
            add(.warning, .duplicateTitle, "title",
                String(localized: "Nearly identical to a published title: \(recent)"))
            break
        }

        if let tags = channel?.hashtags.trimmingCharacters(in: .whitespacesAndNewlines), !tags.isEmpty,
           !(title + "\n" + body).contains("#") {
            add(.warning, .hashtagMissing, "body",
                String(localized: "This channel preset suggests hashtags, but none were found."))
        }

        let refs = input.evidenceRefs
        let nonEmptyRefs = refs.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if nonEmptyRefs.isEmpty {
            add(.warning, .evidenceMissing, "evidenceRefs",
                String(localized: "No source or evidence links attached — add where the facts came from."))
        }
        for (index, raw) in refs.enumerated() {
            let ref = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let path = "evidenceRefs[\(index)]"
            if ref.isEmpty {
                add(.blocker, .evidenceInvalid, path, String(localized: "Evidence reference is empty."))
                continue
            }
            let lower = ref.lowercased()
            let looksLikeURL = lower.hasPrefix("http://") || lower.hasPrefix("https://")
                || lower.hasPrefix("www.") || ref.contains("://")
            if looksLikeURL {
                let normalized = lower.hasPrefix("www.") ? "https://" + ref : ref
                if let components = URLComponents(string: normalized),
                   let scheme = components.scheme?.lowercased(),
                   (scheme == "http" || scheme == "https"),
                   let host = components.host, !host.isEmpty, !ref.contains(" ") {
                    // valid evidence URL
                } else {
                    add(.blocker, .evidenceInvalid, path,
                        String(localized: "Evidence URL is not valid: \(ref)"))
                }
            }
        }

        for (index, probe) in input.assets.enumerated() {
            let path = "assets[\(index)]"
            let rawName = probe.relativeName.trimmingCharacters(in: .whitespacesAndNewlines)
            let full = probe.path?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let fullParts = full.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            if !isSafeRelativeAssetName(rawName) || fullParts.contains("..") {
                add(.blocker, .assetUnsafePath, path,
                    String(localized: "Asset path escapes the campaign asset directory."))
                continue
            }
            if !probe.exists {
                add(.blocker, .assetMissing, path,
                    String(localized: "Asset file is missing: \(rawName)"))
                continue
            }
            if !probe.readable {
                add(.blocker, .assetUnreadable, path,
                    String(localized: "Asset file is unreadable: \(rawName)"))
                continue
            }
            if let expectedW = probe.expectedWidth, let expectedH = probe.expectedHeight {
                if probe.width != expectedW || probe.height != expectedH {
                    let actual = (probe.width.map(String.init) ?? "?") + "×" + (probe.height.map(String.init) ?? "?")
                    add(.blocker, .assetDimensionMismatch, path,
                        String(localized: "Asset \(rawName) is \(actual); expected \(expectedW)×\(expectedH)."))
                }
            }
        }

        let sorted = out.sorted { lhs, rhs in
            if lhs.severity.rank != rhs.severity.rank { return lhs.severity.rank < rhs.severity.rank }
            if lhs.path != rhs.path { return lhs.path < rhs.path }
            if lhs.code.rawValue != rhs.code.rawValue { return lhs.code.rawValue < rhs.code.rawValue }
            return lhs.message < rhs.message
        }
        let coverage: [String: Int] = [
            "title": title.isEmpty ? 0 : 1,
            "body": body.isEmpty ? 0 : 1,
            "channel": channel == nil ? 0 : 1,
            "assets": input.assets.count,
            "evidenceRefs": input.evidenceRefs.count,
            "recentTitles": input.recentTitles.count,
        ]
        let fingerprint = fingerprint(input: input, diagnostics: sorted)
        return Report(diagnostics: sorted, ready: !sorted.contains { $0.severity == .blocker },
                      fingerprint: fingerprint, coverage: coverage)
    }

    /// 稳定指纹（FNV-1a 64）：只暴露摘要，不泄露正文；用于 UI 对比/去重。
    static func fingerprint(input: Input, diagnostics: [Diagnostic]) -> String {
        var pieces: [String] = [
            input.appVersion ?? "", input.platform,
            input.channel?.slug ?? "", input.requestedChannelSlug ?? "",
            input.title, input.body, input.url ?? "",
        ]
        pieces.append(contentsOf: input.recentTitles)
        pieces.append(contentsOf: input.evidenceRefs)
        for asset in input.assets {
            pieces.append("\(asset.relativeName)|\(asset.exists)|\(asset.readable)|\(asset.width ?? -1)x\(asset.height ?? -1)")
        }
        for d in diagnostics {
            pieces.append("\(d.severity.rawValue)|\(d.code.rawValue)|\(d.path)")
        }
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in pieces.joined(separator: "\u{1F}").utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1_099_511_628_211
        }
        return String(format: "%016llx", hash)
    }
}
