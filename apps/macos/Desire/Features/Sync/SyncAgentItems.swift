import Foundation

/// 技能与模型档案同步（v0.8.92 件 2）的记录形状与纯判定。合并不另写：三处都是
/// "一条记录"的 LWW，直接走 `FlatSyncMerge`。
///
/// - 档案 / 自定义搜索引擎在 `agent_prefs` 域里**按条各一条**记录：client_id =
///   HMAC("profile:<uuid>" / "engine:<uuid>")，修改戳在条目自己身上。
/// - 技能是新域 `agent_skills`：技能目录下**每个文件一条**，身份 = 相对路径，
///   戳 = 文件修改时间（取整秒——目录清单要和落盘的旧清单比相等，纳秒精度存不住）。

/// 模型档案的可同步子集。**两个字段整个不进载荷**：`headers`（自定义网关的请求头
/// 常夹带密钥）与 `keychainAccount`（Key 落在哪把是本机的事）。Key 永不出本机——
/// 另一台设备收到的是"没有 Key 的档案"，要填自己的 Key。
struct ModelProfileSyncItem: Codable, Equatable {
    var id: UUID
    var name: String
    var endpoint: String
    var model: String
    var modelList: [String]
    var modelContextWindows: [String: Int]?
    /// `AIProviderProfile.APIFormat` 的 rawValue；nil = 默认（openai）。
    var apiFormat: String?
    var contextWindowTokens: Int?
    /// 内置预设不同步（各设备的内置档案 id 是各自生成的，同步过去会变成重复的
    /// 一份）。字段只为解码完整。
    var isBuiltin: Bool
    var createdAt: Date
    var updatedAt: Date

    var recordKey: String { Self.recordKey(id) }

    static func recordKey(_ id: UUID) -> String { "profile:\(id.uuidString)" }

    init(_ profile: AIProviderProfile) {
        id = profile.id
        name = profile.name
        endpoint = profile.endpoint
        model = profile.model
        modelList = profile.modelList
        modelContextWindows = profile.modelContextWindows
        apiFormat = profile.apiFormat?.rawValue
        contextWindowTokens = profile.contextWindowTokens
        isBuiltin = profile.isBuiltin
        createdAt = profile.createdAt
        updatedAt = profile.updatedAt ?? .distantPast
    }

    /// 把远端字段盖到本机档案上；`headers` / `keychainAccount` 保留本机的。
    func applying(to local: AIProviderProfile) -> AIProviderProfile {
        var out = local
        out.name = name
        out.endpoint = endpoint
        out.model = model
        out.modelList = modelList
        out.modelContextWindows = modelContextWindows
        out.apiFormat = apiFormat.flatMap(AIProviderProfile.APIFormat.init(rawValue:))
        out.contextWindowTokens = contextWindowTokens
        out.updatedAt = updatedAt
        return out
    }

    /// 本机没有这一条：新建。请求头为空，Key 由本机自己填。
    func makeProfile() -> AIProviderProfile {
        var profile = AIProviderProfile(
            id: id, name: name, endpoint: endpoint, model: model, modelList: modelList,
            isBuiltin: isBuiltin, createdAt: createdAt,
            apiFormat: apiFormat.flatMap(AIProviderProfile.APIFormat.init(rawValue:)),
            contextWindowTokens: contextWindowTokens)
        profile.modelContextWindows = modelContextWindows
        profile.updatedAt = updatedAt
        return profile
    }
}

/// 自定义搜索引擎（`agent_prefs` 域内按条一条记录）。
struct SearchEngineSyncItem: Codable, Equatable {
    var id: UUID
    var name: String
    var searchURL: String
    var suggestionURL: String
    var keyword: String?
    var updatedAt: Date

    var recordKey: String { Self.recordKey(id) }

    static func recordKey(_ id: UUID) -> String { "engine:\(id.uuidString)" }

    init(_ engine: CustomSearchEngine) {
        id = engine.id
        name = engine.name
        searchURL = engine.searchURL
        suggestionURL = engine.suggestionURL
        keyword = engine.keyword
        updatedAt = engine.updatedAt ?? .distantPast
    }

    var engine: CustomSearchEngine {
        CustomSearchEngine(id: id, name: name, searchURL: searchURL, suggestionURL: suggestionURL,
                           keyword: keyword, updatedAt: updatedAt)
    }
}

/// 技能目录下的一个文件：身份 = 相对路径，内容为 UTF-8 原文或 base64。
nonisolated struct SkillFileSyncPayload: Codable, Equatable {
    /// 技能目录下的相对路径（`/` 分隔）。
    var path: String
    /// UTF-8 文本（技能几乎都是 Markdown）。
    var text: String?
    /// 非文本文件（图片等）的 base64。与 `text` 二选一。
    var dataBase64: String?
}

nonisolated enum SkillSync {
    /// 单条记录的上限，按载荷 JSON 编码后的字节数算：服务器单条 payload ≤ 256KB，
    /// 密文 base64 还要涨 1/3。超限的文件不同步（技能是提示词，正常远小于此）。
    static let maxEncodedBytes = 150_000

    /// 远端给的路径只能是目录内的相对路径：不认绝对路径、`.` / `..`、空段与反斜杠。
    static func isSafeRelativePath(_ path: String) -> Bool {
        guard !path.isEmpty, !path.hasPrefix("/"), !path.contains("\0"), !path.contains("\\") else {
            return false
        }
        return path.split(separator: "/", omittingEmptySubsequences: false)
            .allSatisfy { !$0.isEmpty && $0 != ".." && $0 != "." }
    }

    /// `file` 相对 `root` 的路径。两边先各自解析符号链接再比——封闭实例的数据目录在
    /// `/tmp`（实为 `/private/tmp`），目录枚举器给的是解析后的地址：按根路径长度硬截断
    /// 会得到 `S/skills/x.md` 这种残片（E2E 首跑抓到）。不在 `root` 之下返回 nil。
    static func relativePath(root: String, file: String) -> String? {
        let rootPath = (root as NSString).resolvingSymlinksInPath
        let filePath = (file as NSString).resolvingSymlinksInPath
        guard filePath.hasPrefix(rootPath), filePath.count > rootPath.count else { return nil }
        let relative = filePath.dropFirst(rootPath.count)
        guard relative.first == "/" else { return nil }
        return String(relative.dropFirst())
    }

    private static let utf8BOM: [UInt8] = [0xEF, 0xBB, 0xBF]

    /// 能按 UTF-8 解码且不含 NUL 的按文本存（同步后两端都读得出），其余原样 base64。
    /// 带 BOM 的也算二进制：`String(contentsOf:)` 解码时会把 BOM 吃掉，当文本存就改了文件。
    static func payload(path: String, data: Data) -> SkillFileSyncPayload? {
        guard isSafeRelativePath(path) else { return nil }
        if !data.starts(with: utf8BOM), let text = String(data: data, encoding: .utf8), !text.contains("\0") {
            return SkillFileSyncPayload(path: path, text: text, dataBase64: nil)
        }
        return SkillFileSyncPayload(path: path, text: nil, dataBase64: data.base64EncodedString())
    }

    static func data(_ payload: SkillFileSyncPayload) -> Data? {
        if let text = payload.text { return Data(text.utf8) }
        return payload.dataBase64.flatMap { Data(base64Encoded: $0) }
    }

    static func encodedBytes(_ payload: SkillFileSyncPayload) -> Int {
        (try? JSONEncoder().encode(payload))?.count ?? .max
    }
}

/// 本机一个技能文件的同步视图：相对路径 + 修改时间（整秒）。
struct SkillFileStamp: Equatable {
    var path: String
    var modifiedAt: Date
}

/// 合并入口保持默认的主线程隔离（同 `CredentialSync`）：`FlatSyncMerge` 与线路类型
/// 在应用里都是主线程隔离的。线路条目的 clientId 必须已经是记录键 / 相对路径
/// （调用方解密后回填）。
enum AgentItemSync {
    static func mergeProfiles(
        base: [ModelProfileSyncItem], remote: [SyncWireItem<ModelProfileSyncItem>]
    ) -> [ModelProfileSyncItem] {
        FlatSyncMerge.merge(
            base: base, remote: remote,
            idOf: { $0.recordKey }, updatedAtOf: { $0.updatedAt },
            make: { _, payload, at in
                var item = payload
                item.updatedAt = at
                return item
            },
            update: { item, payload, at in
                item = payload
                item.updatedAt = at
            })
    }

    static func mergeEngines(
        base: [SearchEngineSyncItem], remote: [SyncWireItem<SearchEngineSyncItem>]
    ) -> [SearchEngineSyncItem] {
        FlatSyncMerge.merge(
            base: base, remote: remote,
            idOf: { $0.recordKey }, updatedAtOf: { $0.updatedAt },
            make: { _, payload, at in
                var item = payload
                item.updatedAt = at
                return item
            },
            update: { item, payload, at in
                item = payload
                item.updatedAt = at
            })
    }

    struct SkillPlan {
        /// 远端赢了、要落盘的文件（带内容与新戳）。
        var writes: [SyncWireItem<SkillFileSyncPayload>]
        /// 没能留下来的本地路径（远端删了）。
        var deletes: [String]
    }

    /// 本地文件当作"没有载荷的记录"参与合并：合并后带载荷的 = 远端赢了要落盘；
    /// 没留下来的本地路径 = 被远端删了。本地更新的文件原样保留（载荷仍是 nil）。
    static func planSkillWrites(
        base: [SkillFileStamp], remote: [SyncWireItem<SkillFileSyncPayload>]
    ) -> SkillPlan {
        let local: [SyncWireItem<SkillFileSyncPayload>] = base.map {
            SyncWireItem(clientId: $0.path, clientUpdatedAt: $0.modifiedAt, deleted: false,
                         payload: nil, updatedAt: nil)
        }
        let merged = FlatSyncMerge.merge(
            base: local, remote: remote,
            idOf: { $0.clientId }, updatedAtOf: { $0.clientUpdatedAt },
            make: { _, payload, at in
                SyncWireItem(clientId: payload.path, clientUpdatedAt: at, deleted: false,
                             payload: payload, updatedAt: nil)
            },
            update: { item, payload, at in
                item.payload = payload
                item.clientUpdatedAt = at
            })
        let surviving = Set(merged.map(\.clientId))
        return SkillPlan(writes: merged.filter { $0.payload != nil },
                         deletes: local.map(\.clientId).filter { !surviving.contains($0) })
    }
}
