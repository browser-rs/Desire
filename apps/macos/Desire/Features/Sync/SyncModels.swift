import Foundation

/// 云同步（crates/api 后端）客户端 Model 层：线路 DTO、时间编解码、
/// JSON 编解码器工厂。只 import Foundation——纯逻辑单测（tests/run.sh）覆盖。

/// 开放同步的域（rawValue = 服务端路径段，须与 sync_model::DOMAINS 白名单一致）。
enum SyncDomain: String, CaseIterable {
    case bookmarks
    case quickDials = "quickdials"
    case readingList = "reading_list"
    case keyboardShortcuts = "keyboard_shortcuts"
    /// 设置 KV（client_id = 设置键名）
    case settings
    /// Agent 记忆（事实/摘要/画像；对话本身按用户决定永久留本地）
    case agentMemory = "agent_memory"
    /// Agent 自定义系统提示词
    case agentPrefs = "agent_prefs"
    /// 浏览历史（opt-in 默认关闭；服务端专表 + 90 天 TTL）
    case history
    /// 白板（0.6.8 第九类，opt-in 默认关闭）：每会话一文档的 KV 域，板属个人
    /// 创作默认仅本机；image 块 data URI 不随同步传输（占位符 + 本地按块 UUID 回填）。
    case whiteboard
    /// 工作区（v0.7.25 第十域）：标签组快照跨端；默认关（同白板——个人上下文）。
    case workspace
    /// 运营数据（v0.9.0 第十一类域）：目标/帖子/账号/实验/互动/战役/竞品来源
    case promotion
    case jobs
    /// 摘录库（v0.8.17 第十三域）：阅读高亮/PDF 批注/网页划选的统一沉淀。
    case excerpts
    /// 剪贴板历史（v0.8.20 第十四域，opt-in 默认关——复制内容全量跨设备，
    /// 隐私敏感）：文本/URL/路径条目，24h TTL 双端一致。
    case clipboard
    /// 电子书（v0.8.37 第十五域）：书架元数据/进度/书签；书文件不传。
    case ebooks
    /// 订阅（v0.8.45 第十六域，opt-in 默认关）：订阅定义 + 文章已读/星标；
    /// 文章正文不入库（各设备自行抓取）。
    case feeds
    /// 密码（v0.8.92 件 1，opt-in 默认关）：一条凭据一条记录，密码本体只在密文
    /// 内；记录级 LWW + 墓碑，不做冲突卡。身份 = (域名, 用户名)。
    case passwords
    /// 支付卡（v0.8.92 件 1，opt-in 默认关）：卡号只在密文内，CVV 应用从不采集。
    case paymentCards = "payment_cards"
    /// 技能目录（v0.8.92 件 2，opt-in 默认关）：目录下每个文件一条记录，身份 =
    /// 相对路径，戳 = 文件修改时间（整秒）。谁删的都算（设置页 / Agent 工具 / 访达）。
    case agentSkills = "agent_skills"

    /// 展示名（键与设置页既有文案共用，目录里已有三语）。
    var displayName: String {
        switch self {
        case .bookmarks: String(localized: "Bookmarks")
        case .quickDials: String(localized: "Quick Dial")
        case .readingList: String(localized: "Reading List")
        case .keyboardShortcuts: String(localized: "Keyboard Shortcuts")
        case .settings: String(localized: "Settings")
        case .agentMemory: String(localized: "Agent Memory")
        case .agentPrefs: String(localized: "Agent Prompt")
        case .history: String(localized: "Browsing History")
        case .whiteboard: String(localized: "Whiteboard")
        case .workspace: String(localized: "Workspaces")
        case .promotion: String(localized: "Operations")
        case .jobs: String(localized: "Jobs")
        case .excerpts: String(localized: "Excerpts")
        case .clipboard: String(localized: "Clipboard History")
        case .ebooks: String(localized: "Books")
        case .feeds: String(localized: "Feeds")
        case .passwords: String(localized: "Passwords")
        case .paymentCards: String(localized: "Payment Cards")
        case .agentSkills: String(localized: "Skills")
        }
    }

    /// 凭据域（v0.8.92 件 1）：打开前要一次性说明"会用账号密码派生的密钥加密后经
    /// 服务器中转"——同步密钥是密码托管的，知道账号密码的人就能解开。
    nonisolated static let credentialDomains: Set<SyncDomain> = [.passwords, .paymentCards]

    /// 多档案域键（v0.8.18 方案 A）：随档案换桶的三个域（书签/历史/快拨，
    /// 与 applyScope 换桶口径一致）拼 `@<profileUUID>` 后缀——服务端把它当
    /// 独立域（游标/墓碑按档案隔离），其余域全局共享不带后缀。
    /// 默认档案（nil）= 无后缀（存量语义不变，服务端老数据不搬家）。
    nonisolated static let profileScopedDomains: Set<SyncDomain> = [.bookmarks, .history, .quickDials]

    nonisolated func wireName(profileID: UUID?) -> String {
        guard let profileID,
              Self.profileScopedDomains.contains(self) else {
            return rawValue
        }
        return rawValue + "@" + profileID.uuidString
    }
}

/// 服务端能力声明（v0.8.38 C9，`GET /meta/capabilities`）。
/// 旧服务端 404 → 调用方按"全支持"兼容处理，不阻塞同步。
nonisolated struct SyncServerCapabilities: Codable, Equatable {
    var apiVersion: String
    var syncDomains: [String]
    var syncDomainPrefixes: Bool?
    var remoteFrames: [String]?
    var features: [String: Bool]?
}

/// 单域的同步诊断计数（0.6.8 同步日志，纯值类型进 harness 无需——仅 Codable 持久化）。
/// 累计口径：pushed = 实际发出的条数（含墓碑）；pulled = 游标增量收到的条数；
/// conflicts = LWW 输掉（服务端胜者回写落地）的条数。lastConflictMark 取
/// clientId 尾 8 位——HMAC 本身无语义，仅作"哪条、何时"的对时记号。
struct SyncDomainDiag: Codable, Equatable {
    var pushed = 0
    var pulled = 0
    var conflicts = 0
    var lastConflictAt: Date?
    var lastConflictMark: String?
}

/// 一轮同步的域级结果聚合（纯逻辑，tests/run.sh 覆盖）：哪些域成功、哪些失败、
/// 全局错误文案怎么拼。域间错误隔离后，一轮可以"部分成功"——据此决定
/// lastSyncAt 是否推进、全局 lastError 是否刷新。
struct SyncCycleOutcome: Equatable {
    var succeeded: Set<SyncDomain> = []
    var failed: [SyncDomain: String] = [:]

    var anySuccess: Bool { !succeeded.isEmpty }
    var hasFailure: Bool { !failed.isEmpty }

    /// 全局错误文案：按 SyncDomain.allCases 固定顺序拼接（稳定可测），无失败 = nil。
    func errorText() -> String? {
        guard !failed.isEmpty else { return nil }
        return SyncDomain.allCases.compactMap { domain -> String? in
            guard let message = failed[domain] else { return nil }
            return "\(domain.displayName): \(message)"
        }.joined(separator: "  ")
    }
}

/// 书签域的 payload(密文内部结构,服务器不解读)。
/// 一个节点一条:树结构由 parentID + sort 表达,children 不进 payload;
/// `id` = 真实节点 UUID(线上 client_id 是它的 HMAC,解密后以这里为准)。
struct BookmarkSyncPayload: Codable, Equatable {
    var id: UUID
    var parentID: UUID?
    var title: String
    var url: String?
    var sort: Int

    enum CodingKeys: String, CodingKey {
        case id
        case parentID = "parent_id"
        case title
        case url
        case sort
    }
}

/// 服务端（rust/chrono）的时间是 **naive** ISO 字符串且小数位可变
/// （"2026-09-24T12:00:00" / ".5" / ".123456"，chrono 会裁掉尾零）。
/// 服务端固定存 UTC（连接 SET time_zone '+00:00'），这里按 UTC 解析与生成。
nonisolated enum SyncDate {
    // DateFormatter 自 macOS 10.9 起线程安全且标了 Sendable；只读共享无碍。
    private static let baseFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f
    }()

    static func parse(_ raw: String) -> Date? {
        let base: Substring
        let fraction: Substring?
        if let dot = raw.firstIndex(of: ".") {
            base = raw[..<dot]
            fraction = raw[raw.index(after: dot)...]
        } else {
            base = raw[...]
            fraction = nil
        }
        guard let parsed = baseFormatter.date(from: String(base)) else { return nil }
        guard let frac = fraction, !frac.isEmpty, let ratio = Double("0." + frac) else {
            return parsed
        }
        return parsed.addingTimeInterval(ratio)
    }

    /// 固定 6 位小数（微秒，与 MySQL datetime(6) 对齐）。
    static func encode(_ date: Date) -> String {
        let totalMicros = Int((date.timeIntervalSince1970 * 1_000_000).rounded(.down))
        let base = baseFormatter.string(from: Date(timeIntervalSince1970: Double(totalMicros / 1_000_000)))
        return base + String(format: ".%06d", totalMicros % 1_000_000)
    }
}

/// 同步域统一的 JSON 编解码器：snake_case 线路键由各 DTO 的 CodingKeys
/// 显式映射；Date 走 SyncDate。每次调用新建实例（JSONDecoder 不保证可并发复用）。
nonisolated enum SyncJSON {
    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            guard let date = SyncDate.parse(raw) else {
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "无法解析同步时间: \(raw)"
                )
            }
            return date
        }
        return decoder
    }

    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(SyncDate.encode(date))
        }
        return encoder
    }
}

/// `/sync/{domain}` 的载荷信封（E2E）：v = 格式版本，ct = AES-256-GCM
/// combined（nonce+密文+tag）的 base64。明文结构由客户端定义（含真实 id），
/// 服务器只透传。见 SyncCrypto。
struct SyncEncryptedPayload: Codable, Equatable {
    var v: Int
    var ct: String
}

/// `/sync/{domain}` 的线路条目。payload 泛型（每域一个类型）；
/// `id` 是服务端行 id（pull 响应携带，复合游标第二分量）；
/// `updatedAt` 是服务端写入时间**原文**——客户端把它当拉取游标原样回传，
/// 不做解析（避免时间精度往返误差）。
nonisolated struct SyncWireItem<Payload: Codable>: Codable {
    var clientId: String
    var clientUpdatedAt: Date
    /// push 请求必须显式带（服务端 serde default 只在键缺席时兜底）
    var deleted: Bool?
    var payload: Payload?
    var id: Int64?
    var updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case clientId = "client_id"
        case clientUpdatedAt = "client_updated_at"
        case deleted
        case payload
        case id
        case updatedAt = "updated_at"
    }
}

nonisolated struct SyncPullResponse<Payload: Codable>: Codable {
    var items: [SyncWireItem<Payload>]
    var serverTime: String?

    enum CodingKeys: String, CodingKey {
        case items
        case serverTime = "server_time"
    }
}

nonisolated struct SyncPushRequest<Payload: Codable>: Codable {
    var items: [SyncWireItem<Payload>]
}

nonisolated struct SyncPushResult<Payload: Codable>: Codable {
    var clientId: String
    /// applied = 采纳；conflict = 服务端版本更新，item 给回胜者（客户端应采纳）
    var status: String
    var item: SyncWireItem<Payload>?

    enum CodingKeys: String, CodingKey {
        case clientId = "client_id"
        case status
        case item
    }
}

nonisolated struct SyncPushResponse<Payload: Codable>: Codable {
    var results: [SyncPushResult<Payload>]
}

/// 设置 KV 域的载荷(密文内部):key = 设置键名(敏感,线上只见其 HMAC),
/// value = 值本体(带类型标签:string/bool/number)。
struct SettingsSyncEntryPayload: Codable, Equatable {
    var key: String
    var value: SettingsSyncValue
}

/// Agent 偏好域的载荷（密文内部）：自定义系统提示词。
struct AgentPrefsSyncPayload: Codable, Equatable {
    var systemPrompt: String
    /// 个性化扩展（2026-10-02）：Optional = 旧设备/旧行解码安全。
    var agentName: String? = nil
    var agentPersona: String? = nil
    var customTemplates: [AgentQuickTemplate]? = nil
}

/// 历史域的载荷（密文内部结构）：一条访问记录。updatedAt = LWW 盖戳。
struct HistorySyncPayload: Codable, Equatable {
    var id: UUID
    var url: String
    var title: String
    var timestamp: Date
    var updatedAt: Date?
    /// 访问次数（地址栏建议频率加权；旧远端/本地缺键 → 1，兼容解码）。
    var visitCount: Int = 1
}

/// 值本体(带类型标签的 JSON)。
enum SettingsSyncValue: Codable, Equatable {
    case string(String)
    case bool(Bool)
    case number(Double)

    private enum CodingKeys: String, CodingKey { case s, b, n }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let v = try? container.decode(String.self, forKey: .s) { self = .string(v); return }
        if let v = try? container.decode(Bool.self, forKey: .b) { self = .bool(v); return }
        if let v = try? container.decode(Double.self, forKey: .n) { self = .number(v); return }
        throw DecodingError.dataCorrupted(DecodingError.Context(
            codingPath: decoder.codingPath,
            debugDescription: "未知设置值类型"
        ))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .string(let v): try container.encode(v, forKey: .s)
        case .bool(let v): try container.encode(v, forKey: .b)
        case .number(let v): try container.encode(v, forKey: .n)
        }
    }
}

/// 响应信封：成功 code=0；错误 code=HTTP 语义值、message 可直接展示。
/// nonisolated：被非隔离的 SyncAPIClient 直接访问成员。
nonisolated struct SyncEnvelope<Data: Codable>: Codable {
    var code: Int
    var message: String?
    var data: Data?
}

// MARK: - Auth DTOs

nonisolated struct SyncTokenPair: Codable {
    var accessToken: String
    var refreshToken: String
    var expiresIn: Int

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
    }
}

struct SyncMe: Codable {
    var id: Int
    var username: String
    var nickname: String
    var email: String
}

nonisolated struct SyncAuthBody: Codable {
    var username: String
    var password: String
    var nickname: String?
    var device: SyncDeviceBody?
    /// 仅注册携带；登录省略
    var captchaId: String?
    var captchaCode: String?

    enum CodingKeys: String, CodingKey {
        case username, password, nickname, device
        case captchaId = "captcha_id"
        case captchaCode = "captcha_code"
    }
}

nonisolated struct SyncCaptcha: Codable {
    var captchaId: String
    /// PNG 的标准 base64
    var image: String
    /// dev 环境回显的明文码；prod 无
    var code: String?

    enum CodingKeys: String, CodingKey {
        case captchaId = "captcha_id"
        case image
        case code
    }
}

nonisolated struct SyncDeviceBody: Codable {
    var deviceID: String
    var name: String?
    var platform: String?

    enum CodingKeys: String, CodingKey {
        case deviceID = "device_id"
        case name
        case platform
    }
}

nonisolated struct SyncRefreshBody: Codable {
    var refreshToken: String

    enum CodingKeys: String, CodingKey {
        case refreshToken = "refresh_token"
    }
}

nonisolated struct SyncLogoutBody: Codable {
    var refreshToken: String

    enum CodingKeys: String, CodingKey {
        case refreshToken = "refresh_token"
    }
}

nonisolated struct SetPasswordReq: Codable {
    var oldPassword: String
    var newPassword: String
    /// 改密时同步换包(新盐 + 新 KEK 包裹的 DEK);缺省 = 无托管
    var newKdfSalt: String?
    var newWrappedDek: String?

    enum CodingKeys: String, CodingKey {
        case oldPassword = "old_password"
        case newPassword = "new_password"
        case newKdfSalt = "new_kdf_salt"
        case newWrappedDek = "new_wrapped_dek"
    }
}

/// 托管的包裹 DEK(JSON 信封,客户端加解密,服务端存原文)。
/// nonisolated:被非隔离的 SyncCrypto 在任意线程编解码。
nonisolated struct SyncWrappedDek: Codable, Equatable {
    var v: Int
    /// 目前固定 pbkdf2-sha256
    var kdf: String
    var iter: Int
    /// AES-GCM combined 的 base64
    var ct: String
}

nonisolated struct SyncEscrowResp: Codable {
    /// nil = 该账号尚未托管密钥(第一台设备)
    var kdfSalt: String?
    var wrappedDek: String?
    var keyCheck: String?

    enum CodingKeys: String, CodingKey {
        case kdfSalt = "kdf_salt"
        case wrappedDek = "wrapped_dek"
        case keyCheck = "key_check"
    }
}

nonisolated struct SyncEscrowBody: Codable {
    var kdfSalt: String
    var wrappedDek: String
    var keyCheck: String

    enum CodingKeys: String, CodingKey {
        case kdfSalt = "kdf_salt"
        case wrappedDek = "wrapped_dek"
        case keyCheck = "key_check"
    }
}

nonisolated struct KeyCheckResp: Codable {
    /// nil = 该账号还没有设置密钥（第一台设备）
    var check: String?
}

nonisolated struct KeyCheckBody: Codable {
    var check: String
}

/// 设备面板行（v0.7.23）：服务端 /sync/devices 的客户端形态。
struct SyncDeviceInfo: Codable, Identifiable, Equatable {
    var deviceID: String
    var name: String
    var platform: String
    var lastSeenAt: Date?
    var revoked: Bool
    var cursorUpdatedAt: Date?
    var cursorSeenAt: Date?

    var id: String { deviceID }

    enum CodingKeys: String, CodingKey {
        case deviceID = "device_id"
        case name
        case platform
        case lastSeenAt = "last_seen_at"
        case revoked
        case cursorUpdatedAt = "cursor_updated_at"
        case cursorSeenAt = "cursor_seen_at"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        deviceID = try container.decode(String.self, forKey: .deviceID)
        name = try container.decode(String.self, forKey: .name)
        platform = try container.decode(String.self, forKey: .platform)
        revoked = try container.decode(Bool.self, forKey: .revoked)
        // naive 时间统一走 SyncDate（可变小数）。
        let lastSeenRaw = try container.decodeIfPresent(String.self, forKey: .lastSeenAt)
        lastSeenAt = lastSeenRaw.flatMap(SyncDate.parse)
        let cursorRaw = try container.decodeIfPresent(String.self, forKey: .cursorUpdatedAt)
        cursorUpdatedAt = cursorRaw.flatMap(SyncDate.parse)
        let seenRaw = try container.decodeIfPresent(String.self, forKey: .cursorSeenAt)
        cursorSeenAt = seenRaw.flatMap(SyncDate.parse)
    }
}
