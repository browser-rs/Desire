import Foundation

/// 白板云同步（0.6.8 第九类，默认关）：**每会话一文档**的 KV 域——
/// client_id = HMAC(会话 id)，payload = 整板（密文）。与平铺列表域的差异：
/// ① 文档整体 LWW（块级合并不做——板是创作物，不是状态机）；② image 块的
/// data URI 在 collect 时剥成占位符（截图动辄数百 KB，服务端 payload ≤256KB；
/// 也避免每轮重传大图），apply 时按**块 UUID** 从本地板找同一块回填；
/// ③ 远端墓碑 payload 为 NULL，靠**正向 HMAC 匹配**本地会话 id 落地
/// （拉取侧跨设备删除——平铺域至今没做这件事，白板域是第一个做对的）。
enum WhiteboardSync {
    /// collect 时替换 image 块 content 的占位符（apply 凭它 + 块 UUID 回填）。
    /// **旧占位符**：图没进 blob（超限 / 没开图片同步）时用——只有本地有原图的
    /// 设备才回填得出来。
    static let imagePlaceholder = "__unsynced-image__"
    /// 新占位符（v0.8.93 件 2）：图片经 blob 送达，格式 `__blob:<id>:<sha256>:<mime>`。
    /// 别的设备拿到后下载、解密、校验 SHA-256 再回填。
    static let blobPlaceholderPrefix = "__blob:"
    /// 单板 payload 的软上限（编码后字节）：超出跳过并日志——服务端硬顶 256KB。
    static let maxPayloadChars = 180_000
    /// 单张图片进 blob 的上限与每板张数（超出的仍用旧占位符，日志点名）。
    static let maxImageBytes = 2 * 1024 * 1024
    static let maxImagesPerBoard = 4

    /// **blob 引用**（v0.8.94 件 4）：sha256 → (blob id, 大小, 上传时间)。
    /// 落盘跨重启——v0.8.93 时只在内存，每次重启后的第一轮把所有图片重传一遍
    ///（每板 ≤4 张、每张 ≤2MB），白占账号配额（1GB）。
    struct BlobRef: Codable, Equatable {
        var blob: String
        var sizeBytes: Int
        var uploadedAt: Double
    }

    /// 到期前续命的口径：blob 留 7 天，上传满 3.5 天续一次（一次很小的 POST，
    /// 不重传图片）。
    static let refreshAfter: Double = 3.5 * 86_400

    static func needsRefresh(_ ref: BlobRef, now: Double) -> Bool {
        now - ref.uploadedAt >= refreshAfter
    }

    /// 引用表限长（按上传时间保留最新的 N 条；漂移/遗留的旧条目自动淘汰）。
    static func pruneRefs(_ refs: [String: BlobRef], max: Int = 500) -> [String: BlobRef] {
        guard max >= 0, refs.count > max else { return refs }
        let ordered = refs.sorted { $0.value.uploadedAt > $1.value.uploadedAt }
        return Dictionary(uniqueKeysWithValues: ordered.prefix(max).map { ($0.key, $0.value) })
    }

    /// 载荷里的图片清单（apply 端与块 UUID 配对）。
    struct BlobImage: Codable, Equatable, Hashable {
        var uuid: String
        var sha256: String
        var sizeBytes: Int
        var blob: String
    }

    /// 块 content → 占位符。
    static func blobPlaceholder(blob: String, sha256: String, mime: String) -> String {
        "\(blobPlaceholderPrefix)\(blob):\(sha256):\(mime)"
    }

    /// 占位符 → (blob, sha256, mime)。不是占位符返回 nil。
    static func parseBlobPlaceholder(_ content: String) -> (blob: String, sha256: String, mime: String)? {
        guard content.hasPrefix(blobPlaceholderPrefix) else { return nil }
        let rest = content.dropFirst(blobPlaceholderPrefix.count)
        let parts = rest.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3, !parts[0].isEmpty, !parts[1].isEmpty, !parts[2].isEmpty else { return nil }
        return (String(parts[0]), String(parts[1]), String(parts[2]))
    }

    /// `data:image/…;base64,<…>` → 原始字节。
    static func dataURIBytes(_ content: String) -> Data? {
        guard content.hasPrefix("data:"), let comma = content.firstIndex(of: ",") else { return nil }
        return Data(base64Encoded: String(content[content.index(after: comma)...]))
    }

    /// `data:image/png;base64,<…>` → mime（解析不出给 image/png？不——返回 nil 表示不收）。
    static func dataURIMime(_ content: String) -> String? {
        guard content.hasPrefix("data:"), let semicolon = content.firstIndex(of: ";") else { return nil }
        let mime = String(content[content.index(content.startIndex, offsetBy: 5)..<semicolon])
        return mime.contains("/") ? mime : nil
    }

    struct Payload: Codable, Equatable {
        /// 真实会话 id（密文内部；线上 client_id 是 HMAC）。
        var conversationId: String
        var title: String
        var blocks: [WhiteboardBlock]
        /// 评论（v0.7.24）：随整板文档搭车同步；旧载荷缺键 → nil（可选解码）。
        var comments: [WhiteboardComment]?
        /// 板级更新时间（= 线上 client_updated_at，双写防口径漂移）。
        var updatedAt: Date
        /// 图片 blob 清单（v0.8.93 件 2）：旧载荷缺键 → nil。
        var images: [BlobImage]? = nil
    }

    /// collect：剥图 + 组 payload。`blobs` 按块 UUID 给出已上传的 blob 引用
    /// （没有引用的图仍用旧占位符）。返回 nil = 板超限/无戳，本轮跳过（日志由调用方给）。
    static func payload(for spec: WhiteboardSpec, conversationId: String, updatedAt: Date,
                        blobs: [String: BlobImage] = [:]) -> Payload? {
        var blocks = spec.blocks
        var images: [BlobImage] = []
        for i in blocks.indices where blocks[i].type == WhiteboardBlock.Kind.image {
            if let ref = blobs[blocks[i].id.uuidString],
               let mime = Self.dataURIMime(blocks[i].content) {
                blocks[i].content = Self.blobPlaceholder(blob: ref.blob, sha256: ref.sha256, mime: mime)
                images.append(ref)
            } else {
                blocks[i].content = Self.imagePlaceholder
            }
        }
        let payload = Payload(conversationId: conversationId, title: spec.title,
                              blocks: blocks, comments: spec.comments,
                              updatedAt: updatedAt,
                              images: images.isEmpty ? nil : images.sorted { $0.uuid < $1.uuid })
        // 体量护栏：超限整板跳过（绝不静默剥块——半块板比没有更误导）。
        guard JSONEncodeCount(payload) <= maxPayloadChars else { return nil }
        return payload
    }

    /// apply：远端文档 LWW 落地 + 墓碑（正向匹配好的真实会话 id → 时间）落地。
    /// 返回 (板, 戳)；调用方拿它走 WhiteboardStore.replaceForSync 逐键写入。
    static func apply(
        base boards: [String: WhiteboardSpec],
        base times: [String: Date],
        remote: [SyncWireItem<Payload>],
        tombstones: [String: Date]
    ) -> (boards: [String: WhiteboardSpec], times: [String: Date]) {
        var boards = boards
        var times = times

        // 远端墓碑：本端有同键板且板比墓碑旧（或无戳）才删；本端更新过 = 本端赢，
        // 保留（collect 会以新戳重推，服务端复活）。
        for (conversationId, deletedAt) in tombstones {
            if let localAt = times[conversationId], localAt > deletedAt { continue }
            boards[conversationId] = nil
            times[conversationId] = nil
        }

        // 远端文档：旧 → 忽略；同刻（含同一台设备重推）→ 忽略；新 → 盖写。
        let sorted = remote.sorted { $0.clientUpdatedAt < $1.clientUpdatedAt }
        for item in sorted {
            guard item.deleted != true, let payload = item.payload else { continue }
            let id = payload.conversationId
            let remoteAt = item.clientUpdatedAt
            if let localAt = times[id], localAt >= remoteAt { continue }
            var incoming = payload
            let localBlocks = boards[id]?.blocks ?? []
            // 图像回填：占位符块按 UUID 从本地板找回原图。blob 占位符同理——
            // 本地没有的话**保持占位符**，由 fill 钩子下载后 attachImage 回填。
            for i in incoming.blocks.indices {
                let content = incoming.blocks[i].content
                let isPlaceholder = content == Self.imagePlaceholder
                    || Self.parseBlobPlaceholder(content) != nil
                guard isPlaceholder else { continue }
                if let local = localBlocks.first(where: { $0.id == incoming.blocks[i].id }),
                   local.type == WhiteboardBlock.Kind.image,
                   local.content.hasPrefix("data:") {
                    incoming.blocks[i].content = local.content
                }
            }
            boards[id] = WhiteboardSpec(title: incoming.title, blocks: incoming.blocks,
                                        comments: incoming.comments)
            times[id] = remoteAt
        }
        times = times.filter { boards[$0.key] != nil }
        return (boards, times)
    }

    /// 编码后的字符数（体量护栏用；Foundation-only）。
    private static func JSONEncodeCount(_ payload: Payload) -> Int {
        guard let data = try? JSONEncoder().encode(payload) else { return .max }
        return data.count
    }
}
