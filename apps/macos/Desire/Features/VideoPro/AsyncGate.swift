import Foundation

/// 异步互斥门（v0.8.89）：把"重媒体写入"串行化。任务先来先服务。
///
/// 用途：AVFoundation 的写入器/编码器并发开多个会话会偶发失败——实测并发生成
/// 文字小视频（ProRes 4444）时 `startWriting`/`finishWriting` 间歇失败，返回 nil
/// 让文字层从合成里消失，导出以 -11838「不支持对此媒体执行该操作」拒绝（诊断日志
/// `tracks=[]` 实证）。串行化后不再出现。
nonisolated final class AsyncGate: @unchecked Sendable {
    private let lock = NSLock()
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    /// 同步作用域包一层（async 上下文里直接 lock/unlock 会吃
    /// "unavailable from asynchronous contexts"——见 AGENTS.md）。
    private func withLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    func acquire() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            withLock {
                if busy {
                    waiters.append(continuation)
                } else {
                    busy = true
                    continuation.resume()
                }
            }
        }
    }

    func release() {
        withLock {
            if waiters.isEmpty {
                busy = false
            } else {
                // 交接给下一个等待者（busy 保持 true）。
                let next = waiters.removeFirst()
                next.resume()
            }
        }
    }
}
