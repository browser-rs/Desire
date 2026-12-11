import Foundation

/// 跨回合来源污点（v0.9.15 ③-2，Foundation-only）。
///
/// 只记录“哪条消息来自页面/工具/子代理/crew”，不存正文；敏感动作在污点
/// 未衰减时多加一次确认。普通 click/fill/scroll 不触发，避免审批疲劳。
nonisolated enum TaintCore {
    enum Source: String, Codable, Sendable {
        case page
        case toolResult
        case subagent
        case crew
    }

    struct Record: Equatable, Sendable {
        var messageID: UUID
        var source: Source
        var tool: String?
        var turn: Int
        var fingerprint: String

        init(messageID: UUID, source: Source, tool: String?,
             turn: Int, fingerprint: String) {
            self.messageID = messageID
            self.source = source
            self.tool = tool
            self.turn = turn
            self.fingerprint = fingerprint
        }
    }

    struct State: Equatable, Sendable {
        var records: [Record] = []
        var currentTurn: Int = 0
    }

    static let defaultWindowTurns = 3

    /// 只对不可逆/出站/购买/系统动作追加确认。
    static let sensitiveTools: Set<String> = [
        "sendEmail", "composeEmail", "placeOrder", "pageAction", "fillLogin",
        "runCommand", "submitPayment", "submitForm",
    ]

    static func register(_ state: inout State,
                         messageID: UUID,
                         source: Source,
                         tool: String?,
                         fingerprint: String,
                         turn: Int? = nil) {
        let at = turn ?? state.currentTurn
        state.records.removeAll {
            $0.messageID == messageID && $0.fingerprint == fingerprint
        }
        state.records.append(Record(
            messageID: messageID, source: source, tool: tool,
            turn: at, fingerprint: fingerprint))
        decay(&state, at: at)
    }

    /// 当前回合向前保留 window 回合；同一 fingerprint 保留最新。
    static func decay(_ state: inout State,
                      at turn: Int? = nil,
                      window: Int = defaultWindowTurns) {
        let now = turn ?? state.currentTurn
        state.currentTurn = max(state.currentTurn, now)
        var seen = Set<String>()
        state.records = state.records
            .filter { now - $0.turn <= window }
            .reversed()
            .filter { seen.insert($0.fingerprint).inserted }
            .reversed()
    }

    static func active(_ state: State,
                       at turn: Int? = nil,
                       window: Int = defaultWindowTurns) -> [Record] {
        let now = turn ?? state.currentTurn
        return state.records
            .filter { now - $0.turn <= window }
            .sorted { $0.turn > $1.turn }
    }

    /// 命中时返回触发确认的记录（最新一条）；nil = 不额外确认。
    static func trigger(_ state: State,
                        tool: String,
                        risk: String,
                        turn: Int? = nil,
                        window: Int = defaultWindowTurns) -> Record? {
        let now = turn ?? state.currentTurn
        // **只认之前回合**（v0.9.15 190 实测）：同回合读页面再 executeJS 是
        // 普通工作流，已由 InjectionGuardCore 的同回合扫描负责；跨回合污点
        // 若把同回合也算进来，full access 下每个“读页面 → 执行”都会弹审批。
        let records = active(state, at: now, window: window)
            .filter { $0.turn < now }
        guard !records.isEmpty else { return nil }
        let risky = risk == "dangerous" || risk == "outbound" || risk == "purchase"
            || sensitiveTools.contains(tool)
        guard risky else { return nil }
        return records.first
    }

    static func clear(_ state: inout State) {
        state.records.removeAll()
    }

    static func summary(_ state: State,
                        at turn: Int? = nil) -> [String: Any] {
        let records = active(state, at: turn)
        return [
            "active": !records.isEmpty,
            "count": records.count,
            "sources": Array(Set(records.map(\.source.rawValue))).sorted(),
            "tools": Array(Set(records.compactMap(\.tool))).sorted(),
            "newestTurn": (records.first?.turn as Any?) ?? NSNull(),
        ]
    }
}
