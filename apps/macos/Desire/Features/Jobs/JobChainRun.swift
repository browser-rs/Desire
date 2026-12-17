import Foundation

/// 一条作业链的运行记录（v0.8.57 批 2 起在内存里；v0.9.21 ④-1 起落盘、看得见、断了能续）。
/// 纯数据：每一步的状态与续跑点由 `JobChainCore` 派生，推进在 `JobChainRunner`。
/// 落在 DiskStore 的 `ops.jobs.chains`——**本地键，不是同步域**（同步域白名单在服务端）。
nonisolated struct JobChainRun: Codable, Equatable, Identifiable, Sendable {
    nonisolated enum State: String, Codable, Sendable {
        case running, finished, stopped

        /// 界面上的名字。
        var label: String {
            switch self {
            case .running: String(localized: "Running")
            case .finished: String(localized: "Finished")
            case .stopped: String(localized: "Stopped")
            }
        }
    }

    let id: UUID
    let name: String
    /// 续跑时可以带补丁改掉续跑点及之后步骤的参数（`JobChainRunner.resume`），所以是 var。
    var steps: [JobChainCore.Step]
    /// 已启动步骤的 jobID（下标 = 步骤下标）。nil = 这一步还没启动成功、没留下 jobID。
    var startedJobIDs: [UUID?]
    var state: State
    var conversationID: UUID?

    // v0.9.21 ④-1 新增——全部 Optional，旧记录缺键照常解得开。

    /// 来自哪个模板（工具 / 桥直接起链时为 nil）。
    var templateID: UUID?
    /// 停因（`stopped` 时给界面与模型看的一句话；续跑时清掉）。
    var stopReason: String?
    var createdAt: Date?
    var updatedAt: Date?
    /// 每一步完成时的产物路径（下标 = 步骤下标；nil = 那一步没有产物）。
    /// 续跑靠它取 `{prev.artifact}`，不再依赖作业台账还留着上一步那条作业。
    var stepArtifacts: [String?]?
    /// 起不来的那一步（下标）。它没留 jobID，光看台账只能算"待执行"；停住的链上
    /// 靠这个字段把它显示成失败。续跑时清掉。
    var launchFailedStep: Int?
    /// 运行 Trace 关联（v0.9.33 W-03；Optional，旧记录缺键 nil）。
    var traceID: UUID? = nil

    init(id: UUID = UUID(), name: String, steps: [JobChainCore.Step],
         startedJobIDs: [UUID?] = [], state: State, conversationID: UUID? = nil,
         templateID: UUID? = nil, stopReason: String? = nil,
         createdAt: Date? = Date(), updatedAt: Date? = Date(),
         stepArtifacts: [String?]? = nil, launchFailedStep: Int? = nil,
         traceID: UUID? = nil) {
        self.id = id
        self.name = name
        self.steps = steps
        self.startedJobIDs = startedJobIDs
        self.state = state
        self.conversationID = conversationID
        self.templateID = templateID
        self.stopReason = stopReason
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.stepArtifacts = stepArtifacts
        self.launchFailedStep = launchFailedStep
        self.traceID = traceID
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, steps, startedJobIDs, state, conversationID
        case templateID, stopReason, createdAt, updatedAt, stepArtifacts, launchFailedStep
        case traceID
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        steps = try container.decode([JobChainCore.Step].self, forKey: .steps)
        startedJobIDs = try container.decodeIfPresent([UUID?].self, forKey: .startedJobIDs) ?? []
        state = try container.decode(State.self, forKey: .state)
        // 下面这些是后加的：缺键 = 没有。
        conversationID = try container.decodeIfPresent(UUID.self, forKey: .conversationID)
        templateID = try container.decodeIfPresent(UUID.self, forKey: .templateID)
        stopReason = try container.decodeIfPresent(String.self, forKey: .stopReason)
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
        stepArtifacts = try container.decodeIfPresent([String?].self, forKey: .stepArtifacts)
        launchFailedStep = try container.decodeIfPresent(Int.self, forKey: .launchFailedStep)
        traceID = try container.decodeIfPresent(UUID.self, forKey: .traceID)
    }

    /// 最近一次变动的时间（老记录没有就当最早）。
    var stamp: Date { updatedAt ?? createdAt ?? .distantPast }
}
