import Combine
import Foundation

/// 打开中的网页应用窗口（v0.8.95 件 2）：管理器与桥用它回答"这个应用现在开着吗"。
/// 只记 id，不持有视图——窗口生命周期仍由 SwiftUI 场景管。
@MainActor
final class WebAppWindowRegistry: ObservableObject {
    static let shared = WebAppWindowRegistry()

    @Published private(set) var open: Set<UUID> = []

    private init() {}

    func noteOpened(_ id: UUID) { open.insert(id) }
    func noteClosed(_ id: UUID) { open.remove(id) }
}
