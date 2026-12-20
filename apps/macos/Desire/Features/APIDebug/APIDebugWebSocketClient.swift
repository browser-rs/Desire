import Foundation

/// WebSocket session owned by `APIDebugStore`. Receives run on a detached task
/// (the same MainActor `receive()` caveat documented in `RemoteControlStore`).
@MainActor
final class APIDebugWebSocketClient: NSObject, URLSessionWebSocketDelegate {
    enum Event: Sendable {
        case connected
        case sent(String)
        case received(String)
        case failed(String)
        case closed
    }

    private let prepared: APIDebugPreparedRequest
    private let onEvent: (Event) -> Void
    private var session: URLSession?
    private var task: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var closed = false

    init(prepared: APIDebugPreparedRequest, onEvent: @escaping (Event) -> Void) {
        self.prepared = prepared
        self.onEvent = onEvent
        super.init()
    }

    func connect() {
        guard !closed else { return }
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.timeoutIntervalForRequest = prepared.timeoutSeconds
        config.timeoutIntervalForResource = 0
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        self.session = session
        var request = URLRequest(url: prepared.url)
        request.timeoutInterval = prepared.timeoutSeconds
        for header in prepared.headers where !header.name.isEmpty {
            request.addValue(header.value, forHTTPHeaderField: header.name)
        }
        let task = session.webSocketTask(with: request)
        self.task = task
        task.maximumMessageSize = APIDebugCore.maxResponseBytes
        task.resume()
        startReceiveLoop(task)
    }

    nonisolated func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                                didOpenWithProtocol protocol: String?) {
        Task { @MainActor [weak self] in
            guard let self, !self.closed, self.task === webSocketTask else { return }
            self.onEvent(.connected)
        }
    }

    nonisolated func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                                didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        Task { @MainActor [weak self] in
            guard let self, !self.closed, self.task === webSocketTask else { return }
            self.markClosed()
        }
    }

    func send(_ text: String) {
        guard let task, !closed else {
            onEvent(.failed(String(localized: "WebSocket is not connected.")))
            return
        }
        Task { @MainActor [weak self] in
            do {
                try await task.send(.string(text))
                guard let self, !self.closed else { return }
                self.onEvent(.sent(text))
            } catch {
                guard let self, !self.closed else { return }
                self.onEvent(.failed(error.localizedDescription))
            }
        }
    }

    func disconnect() {
        guard !closed else { return }
        closed = true
        receiveTask?.cancel()
        receiveTask = nil
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        session?.invalidateAndCancel()
        session = nil
    }

    private func startReceiveLoop(_ task: URLSessionWebSocketTask) {
        receiveTask = Task.detached(priority: .utility) { [weak self] in
            while !Task.isCancelled {
                do {
                    let message = try await task.receive()
                    let text: String
                    switch message {
                    case .string(let value):
                        text = value
                    case .data(let data):
                        text = String(data: data, encoding: .utf8)
                            ?? String(format: String(localized: "[binary message: %d bytes]"), data.count)
                    @unknown default:
                        continue
                    }
                    await MainActor.run { [weak self] in
                        guard let self, !self.closed, self.task === task else { return }
                        self.onEvent(.received(text))
                    }
                } catch {
                    await MainActor.run { [weak self] in
                        guard let self, !self.closed, self.task === task else { return }
                        let ns = error as NSError
                        if !(error is CancellationError), ns.code != NSURLErrorCancelled {
                            self.onEvent(.failed(error.localizedDescription))
                        }
                        self.markClosed()
                    }
                    break
                }
            }
        }
    }

    private func markClosed() {
        guard !closed else { return }
        closed = true
        receiveTask = nil
        task = nil
        session?.invalidateAndCancel()
        session = nil
        onEvent(.closed)
    }
}
