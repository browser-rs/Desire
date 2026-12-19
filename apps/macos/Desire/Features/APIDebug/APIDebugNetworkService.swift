import Foundation

/// HTTP / SSE transport for the API debugger. Ephemeral sessions (no browser
/// cookies/cache), explicit timeouts, bounded response preview, no shared app state.
@MainActor
enum APIDebugNetworkService {
    enum Failure: LocalizedError {
        case nonHTTP
        case httpStatus(Int)

        var errorDescription: String? {
            switch self {
            case .nonHTTP:
                return String(localized: "The server returned a non-HTTP response.")
            case .httpStatus(let code):
                return String(format: String(localized: "The server returned HTTP status %d."), code)
            }
        }
    }

    static func makeRequest(_ prepared: APIDebugPreparedRequest) -> URLRequest {
        var request = URLRequest(url: prepared.url)
        request.httpMethod = prepared.method
        request.timeoutInterval = prepared.timeoutSeconds
        request.cachePolicy = .reloadIgnoringLocalCacheData
        for header in prepared.headers where !header.name.isEmpty {
            request.addValue(header.value, forHTTPHeaderField: header.name)
        }
        request.httpBody = prepared.body
        return request
    }

    private static func session(timeout: Double, resourceTimeout: Double? = nil) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = resourceTimeout ?? timeout
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.connectionProxyDictionary = [:]
        return URLSession(configuration: config)
    }

    static func sendHTTP(_ prepared: APIDebugPreparedRequest) async throws -> APIDebugResponse {
        let urlSession = session(timeout: prepared.timeoutSeconds)
        defer { urlSession.finishTasksAndInvalidate() }
        let request = makeRequest(prepared)
        let start = Date()
        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw Failure.nonHTTP }
        let duration = max(0, Date().timeIntervalSince(start) * 1000)
        let bytes = data.count
        let prefix = data.prefix(APIDebugCore.maxResponseBytes)
        let utf8 = String(data: Data(prefix), encoding: .utf8)
        let bodyText = utf8 ?? Data(prefix).base64EncodedString()
        var headers: [APIDebugKeyValue] = []
        for (key, value) in http.allHeaderFields {
            headers.append(APIDebugKeyValue(name: String(describing: key),
                                            value: String(describing: value)))
        }
        headers.sort {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        return APIDebugResponse(
            statusCode: http.statusCode,
            statusText: HTTPURLResponse.localizedString(forStatusCode: http.statusCode),
            headers: headers,
            bodyText: bodyText,
            isBinary: utf8 == nil,
            truncated: bytes > APIDebugCore.maxResponseBytes,
            sizeBytes: bytes,
            durationMs: duration,
            receivedAt: Date())
    }

    static func streamSSE(_ prepared: APIDebugPreparedRequest,
                          onOpen: (APIDebugResponse) -> Void,
                          onEvent: (APIDebugSSEEvent) -> Void) async throws {
        let urlSession = session(timeout: prepared.timeoutSeconds,
                                 resourceTimeout: max(prepared.timeoutSeconds, 3600))
        defer { urlSession.invalidateAndCancel() }
        let request = makeRequest(prepared)
        let start = Date()
        let (bytes, response) = try await urlSession.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw Failure.nonHTTP }
        var headers: [APIDebugKeyValue] = []
        for (key, value) in http.allHeaderFields {
            headers.append(APIDebugKeyValue(name: String(describing: key),
                                            value: String(describing: value)))
        }
        headers.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        onOpen(APIDebugResponse(
            statusCode: http.statusCode,
            statusText: HTTPURLResponse.localizedString(forStatusCode: http.statusCode),
            headers: headers, bodyText: "", isBinary: false, truncated: false,
            sizeBytes: 0, durationMs: max(0, Date().timeIntervalSince(start) * 1000),
            receivedAt: Date()))
        guard (200..<300).contains(http.statusCode) else {
            throw Failure.httpStatus(http.statusCode)
        }
        var parser = APIDebugSSEParser()
        // `bytes.lines` may silently drop blank separator lines in some
        // URLSession builds (noted in MCPEventStream), so parse raw bytes
        // ourselves to preserve SSE event boundaries (including multi-line data).
        var lineBytes: [UInt8] = []
        for try await byte in bytes {
            try Task.checkCancellation()
            if byte == 0x0A {
                if lineBytes.last == 0x0D { lineBytes.removeLast() }
                let line = String(decoding: lineBytes, as: UTF8.self)
                lineBytes.removeAll(keepingCapacity: true)
                for event in parser.feed(line + "\n") {
                    onEvent(event)
                }
            } else {
                lineBytes.append(byte)
            }
        }
        try Task.checkCancellation()
        if !lineBytes.isEmpty {
            if lineBytes.last == 0x0D { lineBytes.removeLast() }
            let line = String(decoding: lineBytes, as: UTF8.self)
            for event in parser.feed(line + "\n") {
                onEvent(event)
            }
        }
        for event in parser.finish() {
            onEvent(event)
        }
    }
}
