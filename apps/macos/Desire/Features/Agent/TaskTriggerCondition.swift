import Foundation

/// 任务事件触发条件（v0.9.26 ④-1）：path / op / value / caseSensitive。
/// `path` 为点/方括号路径；`op` 取值见 `TaskConditionCore.Op`；旧任务缺键安全。
nonisolated struct TaskTriggerCondition: Codable, Equatable, Sendable {
    var path: String
    var op: String
    var value: String?
    var caseSensitive: Bool? = nil

    init(path: String, op: String, value: String? = nil, caseSensitive: Bool? = nil) {
        self.path = path
        self.op = op
        self.value = value
        self.caseSensitive = caseSensitive
    }
}
