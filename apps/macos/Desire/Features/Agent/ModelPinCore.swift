import Foundation

/// 会话级模型钉选的状态判定（v0.9.19 ②-2，纯逻辑进 harness）。
///
/// 钉选本身随 `Conversation.modelProfileID` 落盘；档案被删/改名后要能
/// 如实显示"跟随默认"还是"钉住的档案已不存在"，而不是静默换模型。
nonisolated enum ModelPinCore {
    enum Status: Equatable {
        case followsDefault
        case pinned(id: UUID, name: String)
        case missing(id: UUID)
    }

    static func status(pinned: UUID?, profiles: [(id: UUID, name: String)]) -> Status {
        guard let pinned else { return .followsDefault }
        guard let match = profiles.first(where: { $0.id == pinned }) else {
            return .missing(id: pinned)
        }
        return .pinned(id: pinned, name: match.name)
    }
}
