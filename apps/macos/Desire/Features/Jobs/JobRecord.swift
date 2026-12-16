import Foundation

/// 统一作业账本的一条记录（v0.8.2）。只记录**本应用发起的可交付工作**：
/// 发布准备、提及扫描、战役生成、后续的后台 Agent/数据采集/文件整理等。
///
/// 纯数据结构（Foundation-only，进 harness）。已有下载/批量/定时等子系统
/// 继续做自己的状态真相；Job 账本只保存跨子系统的交付视图，不复制状态。
nonisolated struct JobRecord: Identifiable, Codable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        case publish
        case mentionScan
        case campaign
        case dataset
        case scheduled
        case download
        case media
        case command
        case office
        case pdf
        case agent
        case research
        case other

        /// 跨版本同步兼容（v0.8.39）：旧客户端不认识 `media`/`command` 时，
        /// 不能让整条 jobs 域记录解码失败——未知 kind 降级成 `.other`，
        /// 新客户端仍按 rawValue 读写。
        init(from decoder: Decoder) throws {
            let raw = try decoder.singleValueContainer().decode(String.self)
            self = Kind(rawValue: raw) ?? .other
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(rawValue)
        }

        var label: String {
            switch self {
            case .publish: String(localized: "Publish")
            case .mentionScan: String(localized: "Mention scan")
            case .campaign: String(localized: "Campaign")
            case .dataset: String(localized: "Data collection")
            case .scheduled: String(localized: "Scheduled task")
            case .download: String(localized: "Download")
            case .media: String(localized: "Media")
            case .command: String(localized: "Command")
            case .office: String(localized: "Office")
            case .pdf: String(localized: "PDF")
            case .agent: String(localized: "Agent task")
            case .research: String(localized: "Research")
            case .other: String(localized: "Job")
            }
        }

        var icon: String {
            switch self {
            case .publish: "paperplane"
            case .mentionScan: "dot.radiowaves.left.and.right"
            case .campaign: "flag.checkered"
            case .dataset: "tablecells"
            case .scheduled: "clock.arrow.circlepath"
            case .download: "arrow.down.circle"
            case .media: "film"
            case .command: "terminal"
            case .office: "doc.on.doc"
            case .pdf: "doc.richtext"
            case .agent: "sparkles"
            case .research: "doc.text.magnifyingglass"
            case .other: "square.stack.3d.up"
            }
        }
    }

    enum State: String, Codable, CaseIterable {
        case queued
        case running
        case paused
        case needsReview
        case needsApproval
        case done
        case failed
        case cancelled

        var isActive: Bool {
            switch self {
            case .queued, .running, .paused, .needsReview, .needsApproval: true
            case .done, .failed, .cancelled: false
            }
        }

        var label: String {
            switch self {
            case .queued: String(localized: "Queued")
            case .running: String(localized: "Running")
            case .paused: String(localized: "Paused")
            case .needsReview: String(localized: "Needs review")
            case .needsApproval: String(localized: "Needs approval")
            case .done: String(localized: "Done")
            case .failed: String(localized: "Failed")
            case .cancelled: String(localized: "Cancelled")
            }
        }

        var icon: String {
            switch self {
            case .queued: "clock"
            case .running: "arrow.triangle.2.circlepath"
            case .paused: "pause.circle"
            case .needsReview: "eye"
            case .needsApproval: "hand.raised"
            case .done: "checkmark.circle.fill"
            case .failed: "exclamationmark.triangle.fill"
            case .cancelled: "xmark.circle"
            }
        }
    }

    let id: UUID
    var title: String
    var kind: Kind
    var state: State
    var detail: String
    var progress: Double?
    /// 产物：http(s) URL 或本地文件路径。
    var artifactURL: String?
    /// 结果证据 / 说明（做了什么、填了哪些字段、扫描了多少来源）。
    var receipt: String?
    var error: String?
    /// 来源（operations / campaign:<uuid> / scheduler …）。
    var source: String?
    /// 外部对象 id（post uuid / conversation id），用于回写状态。
    var externalID: String?
    /// 发起任务的会话（v0.8.39：完成备注/通知回到这里）。
    var conversationID: UUID?
    /// 命令/长任务的日志文件（JobLogs/<id>.log）。
    var logFile: String?
    /// 命令退出码（非命令任务为 nil）。
    var exitCode: Int32?
    /// 重试来源（v0.8.39）。
    var retryOf: UUID?
    /// 运行 Trace 关联（v0.9.33 W-03）：同一次触发共享的 traceID；Optional 旧记录缺键为 nil。
    var traceID: UUID? = nil
    let createdAt: Date
    var updatedAt: Date
    var finishedAt: Date?
    /// 上次退出时被中断（v0.9.8 件 ④-2）：仍按 failed 展示，但可给出 Resume。
    var interrupted: Bool? = nil
    /// 有可恢复的执行参数（目前 = 有持久化 CommandSpec 的命令作业）。
    var resumable: Bool? = nil

    init(id: UUID = UUID(), title: String, kind: Kind, state: State = .queued,
         detail: String = "", progress: Double? = nil, artifactURL: String? = nil,
         receipt: String? = nil, error: String? = nil, source: String? = nil,
         externalID: String? = nil, conversationID: UUID? = nil,
         logFile: String? = nil, exitCode: Int32? = nil, retryOf: UUID? = nil,
         createdAt: Date = Date(),
         updatedAt: Date = Date(), finishedAt: Date? = nil,
         interrupted: Bool? = nil, resumable: Bool? = nil,
         traceID: UUID? = nil) {
        self.id = id
        self.title = title
        self.kind = kind
        self.state = state
        self.detail = detail
        self.progress = progress
        self.artifactURL = artifactURL
        self.receipt = receipt
        self.error = error
        self.source = source
        self.externalID = externalID
        self.conversationID = conversationID
        self.logFile = logFile
        self.exitCode = exitCode
        self.retryOf = retryOf
        self.traceID = traceID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.finishedAt = finishedAt
        self.interrupted = interrupted
        self.resumable = resumable
    }

    var isTerminal: Bool { !state.isActive }
    var canDismiss: Bool { state.isActive }
}
