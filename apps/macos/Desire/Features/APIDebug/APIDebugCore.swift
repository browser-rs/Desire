import Foundation

/// API 调试器纯逻辑（v0.9.44）：变量模板、URL/请求组装、鉴权、表单编码、
/// cURL 解析导出、JSON 美化与 SSE 解析。所有重活都在 Foundation-only 层，
/// 可进 harness 回归；网络与 UI 不在本文件。
nonisolated enum APIDebugFailure: Error, Equatable, Sendable {
    case missingURL
    case invalidURL
    case unsupportedScheme
    case invalidTimeout
    case invalidHeader
    case invalidBody
    case unresolvedVariables([String])
    case invalidAIResponse
    case emptyAIOutput

    var code: String {
        switch self {
        case .missingURL: return "missing-url"
        case .invalidURL: return "invalid-url"
        case .unsupportedScheme: return "unsupported-scheme"
        case .invalidTimeout: return "invalid-timeout"
        case .invalidHeader: return "invalid-header"
        case .invalidBody: return "invalid-body"
        case .unresolvedVariables: return "unresolved-variables"
        case .invalidAIResponse: return "invalid-ai-response"
        case .emptyAIOutput: return "empty-ai-output"
        }
    }

    var message: String {
        switch self {
        case .missingURL:
            return String(localized: "Enter a request URL.")
        case .invalidURL:
            return String(localized: "The request URL is not valid.")
        case .unsupportedScheme:
            return String(localized: "The URL scheme does not match the selected protocol.")
        case .invalidTimeout:
            return String(localized: "Timeout must be between 1 and 600 seconds.")
        case .invalidHeader:
            return String(localized: "A header name is invalid.")
        case .invalidBody:
            return String(localized: "The request body could not be encoded.")
        case .unresolvedVariables(let names):
            return String(format: String(localized: "Unresolved variables: %@"),
                          names.joined(separator: ", "))
        case .invalidAIResponse:
            return String(localized: "The AI response did not contain a valid API request.")
        case .emptyAIOutput:
            return String(localized: "The AI returned an empty response.")
        }
    }
}

nonisolated struct APIDebugPreparedRequest: Sendable {
    var protocolKind: APIDebugProtocol
    var method: String
    var url: URL
    var headers: [APIDebugKeyValue]
    var body: Data?
    var timeoutSeconds: Double
}

nonisolated enum APIDebugCore {
    static let defaultTimeout: Double = 30
    static let minimumTimeout: Double = 1
    static let maximumTimeout: Double = 600
    static let maxResponseBytes = 2 * 1024 * 1024

    // MARK: - Variables

    static func environmentValues(_ environment: APIDebugEnvironment?) -> [String: String] {
        guard let environment else { return [:] }
        var out: [String: String] = [:]
        for variable in environment.variables where variable.enabled {
            let name = variable.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            out[name] = variable.value
        }
        return out
    }

    /// Resolve `{{name}}` placeholders using environment variables plus Postman-like
    /// dynamic values (`{{$timestamp}}`, `{{$isoTimestamp}}`, `{{$guid}}`).
    /// Unknown placeholders stay intact and are reported in `missing`.
    static func resolveTemplates(_ text: String, variables: [String: String],
                                 now: Date = Date(), uuid: UUID = UUID())
        -> (text: String, missing: [String]) {
        guard text.contains("{{") else { return (text, []) }
        var builtins: [String: String] = [:]
        builtins["$timestamp"] = String(Int(now.timeIntervalSince1970))
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        builtins["$isoTimestamp"] = formatter.string(from: now)
        builtins["$guid"] = uuid.uuidString.lowercased()

        var output = ""
        var cursor = text.startIndex
        var missing: [String] = []
        var seenMissing = Set<String>()
        while cursor < text.endIndex,
              let open = text.range(of: "{{", range: cursor..<text.endIndex) {
            output += text[cursor..<open.lowerBound]
            guard let close = text.range(of: "}}", range: open.upperBound..<text.endIndex) else {
                output += text[open.lowerBound...]
                cursor = text.endIndex
                break
            }
            let rawName = String(text[open.upperBound..<close.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if rawName.count <= 80, !rawName.isEmpty,
               let replacement = builtins[rawName] ?? variables[rawName] {
                output += replacement
            } else {
                output += String(text[open.lowerBound..<close.upperBound])
                if seenMissing.insert(rawName).inserted { missing.append(rawName) }
            }
            cursor = close.upperBound
        }
        if cursor < text.endIndex { output += text[cursor...] }
        return (output, missing)
    }

    // MARK: - URL

    static func normalizedURLString(_ raw: String, protocolKind: APIDebugProtocol) -> String? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if !value.contains("://") {
            let lower = value.lowercased()
            let isLocal = lower.hasPrefix("localhost")
                || lower.hasPrefix("127.0.0.1")
                || lower.hasPrefix("0.0.0.0")
                || lower.hasPrefix("[::1]")
                || lower.hasPrefix("192.168.")
                || lower.hasPrefix("10.")
            if protocolKind == .websocket {
                value = (isLocal ? "ws://" : "wss://") + value
            } else {
                value = (isLocal ? "http://" : "https://") + value
            }
        }
        guard let schemeEnd = value.range(of: "://") else { return nil }
        let scheme = value[..<schemeEnd.lowerBound].lowercased()
        let rest = value[schemeEnd.upperBound...]
        switch protocolKind {
        case .http, .sse:
            guard scheme == "http" || scheme == "https" else { return nil }
            return "\(scheme)://\(rest)"
        case .websocket:
            if scheme == "http" { return "ws://\(rest)" }
            if scheme == "https" { return "wss://\(rest)" }
            guard scheme == "ws" || scheme == "wss" else { return nil }
            return "\(scheme)://\(rest)"
        }
    }

    // MARK: - Prepare request

    static func prepare(_ request: APIDebugRequest, environment: APIDebugEnvironment?,
                        now: Date = Date(), uuid: UUID = UUID())
        -> Result<APIDebugPreparedRequest, APIDebugFailure> {
        guard request.timeoutSeconds.isFinite,
              request.timeoutSeconds >= minimumTimeout,
              request.timeoutSeconds <= maximumTimeout else {
            return .failure(.invalidTimeout)
        }
        let variables = environmentValues(environment)
        var missing: [String] = []

        let urlRaw = request.url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !urlRaw.isEmpty else { return .failure(.missingURL) }
        let urlResolved = resolveTemplates(urlRaw, variables: variables, now: now, uuid: uuid)
        missing.append(contentsOf: urlResolved.missing)
        guard let normalized = normalizedURLString(urlResolved.text, protocolKind: request.protocolKind) else {
            return .failure(urlResolved.text.contains("://") ? .unsupportedScheme : .invalidURL)
        }
        let encodedURL = normalized.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? normalized
        guard var url = URL(string: encodedURL), let host = url.host, !host.isEmpty else {
            return .failure(.invalidURL)
        }

        var headers: [APIDebugKeyValue] = []
        for header in request.headers where header.enabled {
            let name = header.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            guard !name.contains("\r"), !name.contains("\n"), !name.contains(":") else {
                return .failure(.invalidHeader)
            }
            let resolved = resolveTemplates(header.value, variables: variables, now: now, uuid: uuid)
            missing.append(contentsOf: resolved.missing)
            headers.append(APIDebugKeyValue(name: name, value: resolved.text))
        }

        func setHeader(_ name: String, _ value: String) {
            headers.removeAll { $0.name.caseInsensitiveCompare(name) == .orderedSame }
            headers.append(APIDebugKeyValue(name: name, value: value))
        }
        func hasHeader(_ name: String) -> Bool {
            headers.contains { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        }

        let bodyMode = request.protocolKind == .websocket ? .none : request.bodyMode
        var bodyData: Data?
        switch bodyMode {
        case .none:
            bodyData = nil
        case .json:
            let resolved = resolveTemplates(request.bodyText, variables: variables, now: now, uuid: uuid)
            missing.append(contentsOf: resolved.missing)
            bodyData = Data(resolved.text.utf8)
            if !hasHeader("Content-Type") { setHeader("Content-Type", "application/json") }
        case .text:
            let resolved = resolveTemplates(request.bodyText, variables: variables, now: now, uuid: uuid)
            missing.append(contentsOf: resolved.missing)
            bodyData = Data(resolved.text.utf8)
            if !hasHeader("Content-Type") { setHeader("Content-Type", "text/plain; charset=utf-8") }
        case .form:
            var pairs: [(String, String)] = []
            for field in request.formFields where field.enabled {
                let name = field.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { continue }
                let value = resolveTemplates(field.value, variables: variables, now: now, uuid: uuid)
                let key = resolveTemplates(name, variables: variables, now: now, uuid: uuid)
                missing.append(contentsOf: value.missing)
                missing.append(contentsOf: key.missing)
                pairs.append((key.text, value.text))
            }
            let encoded = pairs.map { "\(percentEncode($0.0))=\(percentEncode($0.1))" }.joined(separator: "&")
            guard let data = encoded.data(using: .utf8) else { return .failure(.invalidBody) }
            bodyData = data
            if !hasHeader("Content-Type") {
                setHeader("Content-Type", "application/x-www-form-urlencoded")
            }
        }

        switch request.authType {
        case .none:
            break
        case .bearer:
            let resolved = resolveTemplates(request.authToken, variables: variables, now: now, uuid: uuid)
            missing.append(contentsOf: resolved.missing)
            let token = resolved.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !token.isEmpty { setHeader("Authorization", "Bearer \(token)") }
        case .basic:
            let user = resolveTemplates(request.authUsername, variables: variables, now: now, uuid: uuid)
            let password = resolveTemplates(request.authPassword, variables: variables, now: now, uuid: uuid)
            missing.append(contentsOf: user.missing)
            missing.append(contentsOf: password.missing)
            if !user.text.isEmpty || !password.text.isEmpty {
                let raw = Data("\(user.text):\(password.text)".utf8).base64EncodedString()
                setHeader("Authorization", "Basic \(raw)")
            }
        case .apiKey:
            let nameResolved = resolveTemplates(request.apiKeyName, variables: variables, now: now, uuid: uuid)
            let valueResolved = resolveTemplates(request.apiKeyValue, variables: variables, now: now, uuid: uuid)
            missing.append(contentsOf: nameResolved.missing)
            missing.append(contentsOf: valueResolved.missing)
            let name = nameResolved.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty, !valueResolved.text.isEmpty {
                if request.apiKeyLocation == .header {
                    guard !name.contains("\r"), !name.contains("\n"), !name.contains(":") else {
                        return .failure(.invalidHeader)
                    }
                    setHeader(name, valueResolved.text)
                } else if var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                    var items = components.queryItems ?? []
                    items.append(URLQueryItem(name: name, value: valueResolved.text))
                    components.queryItems = items
                    if let updated = components.url { url = updated }
                }
            }
        }

        if request.protocolKind == .sse, !hasHeader("Accept") {
            setHeader("Accept", "text/event-stream")
        }

        if !missing.isEmpty {
            var unique: [String] = []
            for name in missing where !unique.contains(name) { unique.append(name) }
            return .failure(.unresolvedVariables(unique))
        }

        let method = request.protocolKind == .websocket ? "GET" : request.method.rawValue.uppercased()
        return .success(APIDebugPreparedRequest(
            protocolKind: request.protocolKind,
            method: method,
            url: url,
            headers: headers,
            body: request.protocolKind == .websocket ? nil : bodyData,
            timeoutSeconds: request.timeoutSeconds))
    }

    static func percentEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    // MARK: - JSON / SSE helpers

    /// A preview boundary can cut a UTF-8 scalar. Only a valid incomplete
    /// trailing scalar may be removed; invalid bytes in the body stay binary.
    static func responsePreview(_ data: Data, truncated: Bool) -> (text: String, isBinary: Bool) {
        if let text = String(data: data, encoding: .utf8) { return (text, false) }
        if truncated, !data.isEmpty {
            for count in 1...min(3, data.count) {
                let suffix = Array(data.suffix(count))
                guard let first = suffix.first else { continue }
                let expected = first >= 0xC2 && first <= 0xDF ? 2
                    : (first >= 0xE0 && first <= 0xEF ? 3 : (first >= 0xF0 && first <= 0xF4 ? 4 : 0))
                if suffix.count > 1 {
                    let second = suffix[1]
                    if (first == 0xE0 && second < 0xA0) || (first == 0xED && second > 0x9F)
                        || (first == 0xF0 && second < 0x90) || (first == 0xF4 && second > 0x8F) { continue }
                }
                guard expected > count, suffix.dropFirst().allSatisfy({ (0x80...0xBF).contains($0) }),
                      let text = String(data: data.dropLast(count), encoding: .utf8) else { continue }
                return (text, false)
            }
        }
        return (data.base64EncodedString(), true)
    }

    static func prettyJSON(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return nil }
        guard let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              JSONSerialization.isValidJSONObject(object) else {
            return nil
        }
        guard let prettyData = try? JSONSerialization.data(withJSONObject: object,
                                                           options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed]),
              let output = String(data: prettyData, encoding: .utf8) else { return nil }
        return output
    }

    static func formattedSSEEvent(_ event: APIDebugSSEEvent) -> String {
        var lines: [String] = []
        if let name = event.event, !name.isEmpty { lines.append("event: \(name)") }
        if let id = event.id, !id.isEmpty { lines.append("id: \(id)") }
        if let retry = event.retry { lines.append("retry: \(retry)") }
        for line in event.data.split(separator: "\n", omittingEmptySubsequences: false) {
            lines.append("data: \(line)")
        }
        if event.data.isEmpty { lines.append("data:") }
        return lines.joined(separator: "\n")
    }

    // MARK: - cURL

    static func buildCurl(_ request: APIDebugRequest) -> String {
        var parts: [String] = ["curl"]
        let protocolKind = request.protocolKind
        if protocolKind == .websocket {
            parts.append("-N")
        } else {
            if request.method != .get {
                parts.append("-X \(request.method.rawValue.uppercased())")
            }
        }
        let url = request.url.trimmingCharacters(in: .whitespacesAndNewlines)
        if !url.isEmpty { parts.append(shellQuote(url)) }
        for header in request.headers where header.enabled {
            let name = header.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            parts.append("-H \(shellQuote("\(name): \(header.value)"))")
        }
        switch request.authType {
        case .none:
            break
        case .bearer:
            if !request.authToken.isEmpty {
                parts.append("-H \(shellQuote("Authorization: Bearer \(request.authToken)"))")
            }
        case .basic:
            if !request.authUsername.isEmpty || !request.authPassword.isEmpty {
                parts.append("-u \(shellQuote("\(request.authUsername):\(request.authPassword)"))")
            }
        case .apiKey:
            if !request.apiKeyName.isEmpty, !request.apiKeyValue.isEmpty,
               request.apiKeyLocation == .header {
                parts.append("-H \(shellQuote("\(request.apiKeyName): \(request.apiKeyValue)"))")
            }
        }
        if protocolKind != .websocket, request.bodyMode != .none {
            let body: String
            switch request.bodyMode {
            case .json, .text:
                body = request.bodyText
            case .form:
                body = request.formFields.filter(\.enabled).compactMap { field -> String? in
                    let name = field.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !name.isEmpty else { return nil }
                    return "\(percentEncode(name))=\(percentEncode(field.value))"
                }.joined(separator: "&")
            case .none:
                body = ""
            }
            parts.append("--data-raw \(shellQuote(body))")
        }
        return parts.joined(separator: " ")
    }

    static func shellQuote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func parseCurl(_ raw: String) -> Result<APIDebugRequest, APIDebugFailure> {
        let tokens = tokenizeShell(raw)
        guard !tokens.isEmpty else { return .failure(.missingURL) }
        var request = APIDebugRequest()
        var urlText: String?
        var method: APIDebugMethod?
        var dataText: String?
        var explicitUser: String?
        var index = 0
        if let first = tokens.first,
           first.lowercased() == "curl" || first.lowercased().hasSuffix("/curl") {
            index = 1
        }
        func nextValue(_ flag: String) -> String? {
            index += 1
            guard index < tokens.count else { return nil }
            _ = flag
            return tokens[index]
        }
        while index < tokens.count {
            let token = tokens[index]
            switch token {
            case "-X", "--request":
                guard let value = nextValue(token) else { return .failure(.missingURL) }
                method = APIDebugMethod(rawValue: value.lowercased())
            case "-H", "--header":
                guard let value = nextValue(token) else { return .failure(.invalidHeader) }
                guard let colon = value.firstIndex(of: ":") else { return .failure(.invalidHeader) }
                let name = String(value[..<colon]).trimmingCharacters(in: .whitespaces)
                let body = String(value[value.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                if !name.isEmpty {
                    request.headers.append(APIDebugKeyValue(name: name, value: body))
                }
            case "-d", "--data", "--data-raw", "--data-binary", "--data-urlencode":
                guard let value = nextValue(token) else { return .failure(.invalidBody) }
                if dataText == nil { dataText = value } else { dataText? += "&" + value }
            case "-u", "--user":
                guard let value = nextValue(token) else { return .failure(.invalidBody) }
                explicitUser = value
            case "--url":
                guard let value = nextValue(token) else { return .failure(.missingURL) }
                urlText = value
            case "-A", "--user-agent":
                guard let value = nextValue(token) else { return .failure(.invalidHeader) }
                request.headers.append(APIDebugKeyValue(name: "User-Agent", value: value))
            case "-e", "--referer":
                guard let value = nextValue(token) else { return .failure(.invalidHeader) }
                request.headers.append(APIDebugKeyValue(name: "Referer", value: value))
            case "-b", "--cookie":
                guard let value = nextValue(token) else { return .failure(.invalidHeader) }
                request.headers.append(APIDebugKeyValue(name: "Cookie", value: value))
            case "--connect-timeout", "--max-time", "-m", "--retry", "-o", "--output":
                _ = nextValue(token)
            default:
                if token.hasPrefix("-") {
                    // Unknown switch: boolean flags are ignored; value-taking flags
                    // are rare in hand-written curls, so leave them alone.
                    if token == "--compressed" || token == "-s" || token == "--silent"
                        || token == "-k" || token == "--insecure" || token == "-L"
                        || token == "--location" || token == "-i" || token == "--include"
                        || token == "-v" || token == "--verbose" || token == "-N"
                        || token == "--no-buffer" {
                        // Boolean flag: nothing to consume.
                    }
                } else if urlText == nil {
                    urlText = token
                }
            }
            index += 1
        }
        guard let rawURL = urlText?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawURL.isEmpty else { return .failure(.missingURL) }
        request.url = rawURL
        if rawURL.lowercased().hasPrefix("ws://") || rawURL.lowercased().hasPrefix("wss://") {
            request.protocolKind = .websocket
        } else {
            request.protocolKind = .http
        }
        if let dataText {
            let contentType = request.headers.first {
                $0.name.caseInsensitiveCompare("Content-Type") == .orderedSame
            }?.value.lowercased() ?? ""
            if contentType.contains("json") {
                request.bodyMode = .json
                request.bodyText = dataText
            } else if contentType.contains("x-www-form-urlencoded") {
                request.bodyMode = .form
                request.formFields = dataText.split(separator: "&", omittingEmptySubsequences: true).map { part in
                    let pieces = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                    let name = decodeQuery(String(pieces[0]))
                    let value = pieces.count > 1 ? decodeQuery(String(pieces[1])) : ""
                    return APIDebugKeyValue(name: name, value: value)
                }
            } else {
                request.bodyMode = .text
                request.bodyText = dataText
            }
        }
        if let explicitUser {
            let pieces = explicitUser.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            request.authType = .basic
            request.authUsername = pieces.first.map(String.init) ?? ""
            request.authPassword = pieces.count > 1 ? String(pieces[1]) : ""
        }
        if let method {
            request.method = method
        } else {
            request.method = dataText == nil ? .get : .post
        }
        return .success(request)
    }

    static func decodeQuery(_ raw: String) -> String {
        let spaced = raw.replacingOccurrences(of: "+", with: " ")
        return spaced.removingPercentEncoding ?? spaced
    }

    static func tokenizeShell(_ input: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var quote: Character?
        var escaping = false
        var hasToken = false
        for char in input {
            if escaping {
                current.append(char)
                escaping = false
                hasToken = true
                continue
            }
            if char == "\\" && quote != "'" {
                escaping = true
                hasToken = true
                continue
            }
            if let active = quote {
                if char == active {
                    quote = nil
                } else {
                    current.append(char)
                }
                continue
            }
            if char == "'" || char == "\"" {
                quote = char
                hasToken = true
                continue
            }
            if char.isWhitespace {
                if hasToken {
                    tokens.append(current)
                    current = ""
                    hasToken = false
                }
            } else {
                current.append(char)
                hasToken = true
            }
        }
        if hasToken { tokens.append(current) }
        return tokens
    }
}

/// Incremental SSE parser (spec-compatible line fields: event/data/id/retry).
nonisolated struct APIDebugSSEParser: Sendable {
    private var currentLine = ""
    private var skipNextLineFeed = false
    private var eventName: String?
    private var dataLines: [String] = []
    private var lastEventID: String?
    private var retry: Int?

    mutating func feed(_ chunk: String) -> [APIDebugSSEEvent] {
        var events: [APIDebugSSEEvent] = []
        for scalar in chunk.unicodeScalars {
            if skipNextLineFeed {
                skipNextLineFeed = false
                if scalar == "\n" { continue }
            }
            if scalar == "\r" {
                if let parsed = processLine(currentLine) { events.append(parsed) }
                currentLine = ""
                skipNextLineFeed = true
            } else if scalar == "\n" {
                if let parsed = processLine(currentLine) { events.append(parsed) }
                currentLine = ""
            } else {
                currentLine.unicodeScalars.append(scalar)
            }
        }
        return events
    }

    mutating func finish() -> [APIDebugSSEEvent] {
        skipNextLineFeed = false
        guard !currentLine.isEmpty else { return [] }
        let line = currentLine
        currentLine = ""
        if let event = processLine(line) { return [event] }
        return []
    }

    private mutating func processLine(_ line: String) -> APIDebugSSEEvent? {
        if line.isEmpty {
            guard !dataLines.isEmpty else {
                eventName = nil
                retry = nil
                return nil
            }
            let event = APIDebugSSEEvent(
                event: eventName,
                data: dataLines.joined(separator: "\n"),
                id: lastEventID,
                retry: retry)
            eventName = nil
            dataLines = []
            retry = nil
            return event
        }
        if line.hasPrefix(":") { return nil }
        let field: String
        var value: String
        if let colon = line.firstIndex(of: ":") {
            field = String(line[..<colon])
            value = String(line[line.index(after: colon)...])
            if value.hasPrefix(" ") { value.removeFirst() }
        } else {
            field = line
            value = ""
        }
        switch field {
        case "event": eventName = value
        case "data": dataLines.append(value)
        case "id":
            if !value.contains("\0") { lastEventID = value }
        case "retry":
            if let number = Int(value) { retry = number }
        default:
            break
        }
        return nil
    }
}
