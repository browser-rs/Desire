import Foundation

/// 只放行一次的续体门（防多回调重复 resume）。"完成"与"超时"两个来源可能
/// 先后到达，续体只能恢复一次——两个来源都经 `fire`，后到的被吞掉。
nonisolated final class OnceGate: @unchecked Sendable {
    private let lock = NSLock()
    private var fired = false

    private func withLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    func fire(_ action: () -> Void) {
        let shouldRun = withLock { () -> Bool in
            if fired { return false }
            fired = true
            return true
        }
        if shouldRun { action() }
    }
}
