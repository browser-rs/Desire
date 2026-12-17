import Foundation

/// 白板 `.board` 导入/合并纯逻辑（v0.9.34 O-06 补，Foundation-only 进 harness）。
/// 本地文件、社区模板与桥 `POST /whiteboard action=import` 共用同一语义，
/// 避免三处各写一套。
enum WhiteboardImportCore {
    enum Mode: String, CaseIterable {
        case new
        case replace
        case append
    }

    enum Failure: Error, Equatable {
        case unsupportedSchema(String)
        case invalidFile
        case invalidMode(String)
        case boardNotEmpty
        case tooManyBlocks(Int)

        var code: String {
            switch self {
            case .unsupportedSchema: "unsupported-schema"
            case .invalidFile: "invalid-board-file"
            case .invalidMode: "invalid-mode"
            case .boardNotEmpty: "board-not-empty"
            case .tooManyBlocks: "too-many-blocks"
            }
        }

        var message: String {
            switch self {
            case .unsupportedSchema(let version):
                "schema \(version) is newer than supported (\(WhiteboardSpec.boardSchemaVersion))"
            case .invalidFile:
                "not a valid .board file"
            case .invalidMode(let raw):
                "mode must be new | replace | append (got \(raw))"
            case .boardNotEmpty:
                "mode=new requires an empty current board; use replace or append"
            case .tooManyBlocks(let max):
                "Board would exceed \(max) blocks"
            }
        }
    }

    struct Outcome: Equatable {
        var board: WhiteboardSpec
        var mode: Mode
        /// 本次新追加的块数（new/replace 为导入板块数）。
        var blocksAdded: Int
        /// 保留/写入的导入评论数（new/replace 为导入评论总数）。
        var commentsPreserved: Int
        /// 丢弃的导入评论数（块未追加或无主/重复 id）。
        var commentsSkipped: Int
        var skippedReasons: [String]

        var bridgeJSON: [String: Any] {
            [
                "mode": mode.rawValue,
                "title": board.title,
                "blocks": board.blocks.count,
                "blocksAdded": blocksAdded,
                "comments": board.comments?.count ?? 0,
                "commentsPreserved": commentsPreserved,
                "commentsSkipped": commentsSkipped,
                "skippedReasons": skippedReasons,
            ]
        }
    }

    /// 解码 `.board` 数据：JSON 无效/非对象 → invalidFile；schema 版本不等于当前
    /// → unsupportedSchema（宁拒不静默丢字段，沿用面板既有语义）。
    static func decode(_ data: Data) -> Result<WhiteboardSpec, Failure> {
        if let spec = try? JSONDecoder().decode(WhiteboardSpec.self, from: data) {
            if let version = spec.schemaVersion, version != WhiteboardSpec.boardSchemaVersion {
                return .failure(.unsupportedSchema(version))
            }
            return .success(spec)
        }
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let version = object["schemaVersion"] as? String,
           version != WhiteboardSpec.boardSchemaVersion {
            return .failure(.unsupportedSchema(version))
        }
        return .failure(.invalidFile)
    }

    /// 合并导入板：
    /// - new：仅允许当前板为空；整板导入（标题/块/评论/schema）。
    /// - replace：整板替换（标题/块/评论/schema）。
    /// - append：保留现有块/评论/顺序；仅追加有效块，只带走绑定到本次追加块
    ///   或整板的评论，按 id 去重并报告跳过原因；标题优先保留现有非空标题。
    static func apply(current: WhiteboardSpec, incoming: WhiteboardSpec,
                      mode: Mode, maxBlocks: Int? = nil) -> Result<Outcome, Failure> {
        switch mode {
        case .new, .replace:
            if mode == .new, !current.blocks.isEmpty {
                return .failure(.boardNotEmpty)
            }
            let board = WhiteboardSpec(title: incoming.title, blocks: incoming.blocks,
                                       schemaVersion: incoming.schemaVersion,
                                       comments: incoming.comments)
            return .success(Outcome(
                board: board, mode: mode, blocksAdded: incoming.blocks.count,
                commentsPreserved: incoming.comments?.count ?? 0,
                commentsSkipped: 0, skippedReasons: []))
        case .append:
            let valid = incoming.blocks.filter(\.isValid)
            if let maxBlocks, current.blocks.count + valid.count > maxBlocks {
                return .failure(.tooManyBlocks(maxBlocks))
            }
            var merged = current
            if merged.title.isEmpty, !incoming.title.isEmpty { merged.title = incoming.title }
            merged.blocks.append(contentsOf: valid)
            let validIDs = Set(valid.map(\.id))
            var seenCommentIDs = Set((merged.comments ?? []).map(\.id))
            var preserved = 0
            var skipped = 0
            var reasons: [String] = []
            for comment in incoming.comments ?? [] {
                if let blockID = comment.blockID, !validIDs.contains(blockID) {
                    skipped += 1
                    reasons.append("comment \(comment.id.uuidString): target block was not appended")
                    continue
                }
                if seenCommentIDs.contains(comment.id) {
                    skipped += 1
                    reasons.append("comment \(comment.id.uuidString): duplicate id")
                    continue
                }
                seenCommentIDs.insert(comment.id)
                merged.comments = (merged.comments ?? []) + [comment]
                preserved += 1
            }
            return .success(Outcome(
                board: merged, mode: .append, blocksAdded: valid.count,
                commentsPreserved: preserved, commentsSkipped: skipped,
                skippedReasons: reasons))
        }
    }
}
