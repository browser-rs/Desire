import Foundation

/// Collects URLSession task metrics for the API debugger response timeline.
/// Delegate callbacks arrive off the main actor; the snapshot is lock-protected
/// and read after the async download completes.
nonisolated final class APIDebugNetworkMetricsCollector: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var collected: URLSessionTaskMetrics?

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask,
                                didFinishCollecting metrics: URLSessionTaskMetrics) {
        lock.lock()
        collected = metrics
        lock.unlock()
    }

    nonisolated func timing() -> APIDebugTiming? {
        lock.lock()
        let metrics = collected
        lock.unlock()
        guard let metrics else { return nil }
        let transactions = metrics.transactionMetrics
        guard !transactions.isEmpty else { return nil }
        func interval(_ start: Date?, _ end: Date?) -> Double? {
            guard let start, let end else { return nil }
            return max(0, end.timeIntervalSince(start) * 1000)
        }
        func sum(_ pick: (URLSessionTaskTransactionMetrics) -> Double?) -> Double? {
            let values = transactions.compactMap(pick)
            guard !values.isEmpty else { return nil }
            return values.reduce(0, +)
        }
        let dns = sum { interval($0.domainLookupStartDate, $0.domainLookupEndDate) }
        let connect = sum { interval($0.connectStartDate, $0.connectEndDate) }
        let tls = sum { interval($0.secureConnectionStartDate, $0.secureConnectionEndDate) }
        let last = transactions.last
        let ttfb = last.flatMap { interval($0.requestStartDate, $0.responseStartDate) }
        let download = last.flatMap { interval($0.responseStartDate, $0.responseEndDate) }
        let total = max(0, metrics.taskInterval.duration * 1000)
        guard total > 0 || dns != nil || connect != nil || ttfb != nil || download != nil else {
            return nil
        }
        return APIDebugTiming(totalMs: total, dnsMs: dns, connectMs: connect, tlsMs: tls,
                              ttfbMs: ttfb, downloadMs: download)
    }
}
