import Foundation

/// Pure helpers added for the redesigned API debugger: query-string editing,
/// Set-Cookie parsing, declarative response assertions, code snippets and a
/// bounded structured JSON preview tree. Foundation-only so harness tests can
/// exercise every branch without a network or UI.
nonisolated enum APIDebugInspectCore {

    // MARK: - Query parameters

    static func queryPairs(from url: String) -> [APIDebugQueryPair] {
        guard let queryStart = url.firstIndex(of: "?") else { return [] }
        let afterQuery = url[url.index(after: queryStart)...]
        let rawQuery = afterQuery.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
        guard !rawQuery.isEmpty else { return [] }
        return rawQuery.split(separator: "&", omittingEmptySubsequences: false).map { component in
            let pieces = component.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let name = decodeQueryComponent(String(pieces[0]))
            let value = pieces.count > 1 ? decodeQueryComponent(String(pieces[1])) : ""
            return APIDebugQueryPair(name: name, value: value)
        }
    }

    static func setQueryPairs(in url: String, pairs: [APIDebugQueryPair]) -> String {
        let fragment: String
        var base = url
        if let hash = base.firstIndex(of: "#") {
            fragment = String(base[base.index(after: hash)...])
            base = String(base[..<hash])
        } else {
            fragment = ""
        }
        if let q = base.firstIndex(of: "?") {
            base = String(base[..<q])
        }
        let query = pairs.map { pair in
            "\(encodeQueryComponent(pair.name))=\(encodeQueryComponent(pair.value))"
        }.joined(separator: "&")
        let withQuery = query.isEmpty ? base : "\(base)?\(query)"
        return fragment.isEmpty ? withQuery : "\(withQuery)#\(fragment)"
    }

    static func updatingQuery(in url: String, index: Int, name: String? = nil, value: String? = nil) -> String {
        var pairs = queryPairs(from: url)
        guard index >= 0, index < pairs.count else { return url }
        if let name { pairs[index].name = name }
        if let value { pairs[index].value = value }
        return setQueryPairs(in: url, pairs: pairs)
    }

    static func removingQuery(in url: String, index: Int) -> String {
        var pairs = queryPairs(from: url)
        guard index >= 0, index < pairs.count else { return url }
        pairs.remove(at: index)
        return setQueryPairs(in: url, pairs: pairs)
    }

    private static func decodeQueryComponent(_ raw: String) -> String {
        let plus = raw.replacingOccurrences(of: "+", with: " ")
        return plus.removingPercentEncoding ?? plus
    }

    private static func encodeQueryComponent(_ raw: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+#?")
        return raw.addingPercentEncoding(withAllowedCharacters: allowed) ?? raw
    }

    // MARK: - Cookies

    static func parseSetCookies(_ headers: [APIDebugKeyValue]) -> [APIDebugCookie] {
        var cookies: [APIDebugCookie] = []
        for header in headers where header.name.caseInsensitiveCompare("Set-Cookie") == .orderedSame {
            for raw in splitCombinedSetCookieHeader(header.value) {
                if let cookie = parseCookie(raw) { cookies.append(cookie) }
            }
        }
        return cookies
    }

    /// Multiple Set-Cookie headers are normally separate in URLSession, but a
    /// proxy may fold them into one comma-separated value. A comma begins a new
    /// cookie only when the next non-space run looks like `name=` (no spaces in
    /// the name), so commas inside an Expires date stay untouched.
    private static func splitCombinedSetCookieHeader(_ value: String) -> [String] {
        guard value.contains(",") else { return [value] }
        var result: [String] = []
        var start = value.startIndex
        var index = value.startIndex
        while index < value.endIndex {
            if value[index] == "," {
                var look = value.index(after: index)
                while look < value.endIndex, value[look].isWhitespace { look = value.index(after: look) }
                var probe = look
                var foundEquals = false
                var validName = probe < value.endIndex
                while probe < value.endIndex {
                    let ch = value[probe]
                    if ch == "=" { foundEquals = true; break }
                    if ch == ";" || ch == "," || ch.isWhitespace { validName = false; break }
                    probe = value.index(after: probe)
                }
                if foundEquals, validName, probe > look {
                    result.append(String(value[start..<index]).trimmingCharacters(in: .whitespacesAndNewlines))
                    start = look
                    index = look
                    continue
                }
            }
            index = value.index(after: index)
        }
        result.append(String(value[start...]).trimmingCharacters(in: .whitespacesAndNewlines))
        return result.filter { !$0.isEmpty }
    }

    private static func parseCookie(_ raw: String) -> APIDebugCookie? {
        let pieces = raw.split(separator: ";", omittingEmptySubsequences: true).map {
            String($0).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let first = pieces.first, !first.isEmpty else { return nil }
        guard let equals = first.firstIndex(of: "=") else { return nil }
        let name = String(first[..<equals]).trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }
        let value = String(first[first.index(after: equals)...]).trimmingCharacters(in: .whitespaces)
        var domain: String?
        var path: String?
        var expires: String?
        var httpOnly = false
        var secure = false
        var sameSite: String?
        for attribute in pieces.dropFirst() {
            let parts = attribute.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let key = String(parts[0]).trimmingCharacters(in: .whitespaces).lowercased()
            let attrValue = parts.count > 1
                ? String(parts[1]).trimmingCharacters(in: .whitespaces)
                : ""
            switch key {
            case "domain": domain = attrValue
            case "path": path = attrValue
            case "expires": expires = attrValue
            case "httponly": httpOnly = true
            case "secure": secure = true
            case "samesite": sameSite = attrValue
            default: break
            }
        }
        return APIDebugCookie(name: name, value: value, domain: domain, path: path,
                              expires: expires, httpOnly: httpOnly, secure: secure,
                              sameSite: sameSite)
    }

    // MARK: - Declarative assertions

    static func evaluate(assertions: [APIDebugAssertion], response: APIDebugResponse)
        -> [APIDebugAssertionResult] {
        assertions.filter(\.enabled).map { assertion in
            evaluate(assertion: assertion, response: response)
        }
    }

    static func evaluate(assertion: APIDebugAssertion, response: APIDebugResponse)
        -> APIDebugAssertionResult {
        var actual = ""
        var exists = true
        var numeric = false
        switch assertion.target {
        case .statusCode:
            actual = String(response.statusCode)
            numeric = true
        case .durationMs:
            actual = formattedMilliseconds(response.durationMs)
            numeric = true
        case .header:
            let name = assertion.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if let header = response.headers.first(where: {
                $0.name.caseInsensitiveCompare(name) == .orderedSame
            }) {
                actual = header.value
            } else {
                exists = false
            }
        case .jsonPath:
            let path = assertion.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if let data = response.bodyText.data(using: .utf8),
               let root = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
               let value = jsonPathValue(path, in: root) {
                actual = stringifyJSONValue(value)
            } else {
                exists = false
            }
        case .bodyContains:
            actual = response.bodyText
        }
        let expected = resolveExpected(assertion.expected, response: response)
        let passed: Bool
        var detail: String?
        switch assertion.comparison {
        case .exists:
            passed = exists && (assertion.target == .bodyContains ? !actual.isEmpty : true)
            if !exists { detail = String(localized: "Value not found") }
        case .equals, .notEquals, .contains, .lessThan, .greaterThan:
            if !exists {
                passed = false
                detail = String(localized: "Value not found")
            } else {
                switch assertion.comparison {
                case .equals:
                    if numeric, let lhs = Double(actual), let rhs = Double(expected) {
                        passed = lhs == rhs
                    } else {
                        passed = actual == expected
                    }
                case .notEquals:
                    if numeric, let lhs = Double(actual), let rhs = Double(expected) {
                        passed = lhs != rhs
                    } else {
                        passed = actual != expected
                    }
                case .contains:
                    passed = actual.localizedCaseInsensitiveContains(expected)
                case .lessThan:
                    if let lhs = Double(actual), let rhs = Double(expected) {
                        passed = lhs < rhs
                    } else {
                        passed = actual.localizedCompare(expected) == .orderedAscending
                    }
                case .greaterThan:
                    if let lhs = Double(actual), let rhs = Double(expected) {
                        passed = lhs > rhs
                    } else {
                        passed = actual.localizedCompare(expected) == .orderedDescending
                    }
                case .exists:
                    passed = exists
                }
            }
        }
        return APIDebugAssertionResult(
            assertion: assertion, passed: passed,
            actual: exists ? actual : String(localized: "Not found"),
            detail: detail)
    }

    private static func resolveExpected(_ expected: String, response: APIDebugResponse) -> String {
        var trimmed = expected.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count >= 2, trimmed.hasPrefix("\""), trimmed.hasSuffix("\"") {
            trimmed.removeFirst()
            trimmed.removeLast()
        }
        return trimmed
    }

    private static func formattedMilliseconds(_ ms: Double) -> String {
        if ms.rounded() == ms { return String(Int(ms)) }
        return String(format: "%.1f", ms)
    }

    // MARK: - JSON path

    enum JSONPathToken: Equatable {
        case key(String)
        case index(Int)
    }

    static func parseJSONPath(_ raw: String) -> [JSONPathToken]? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if text.hasPrefix("$") { text.removeFirst() }
        var tokens: [JSONPathToken] = []
        var i = text.startIndex
        while i < text.endIndex {
            let char = text[i]
            if char == "." {
                i = text.index(after: i)
                guard i < text.endIndex else { return nil }
                if text[i] == "[" { continue }
                let start = i
                while i < text.endIndex, text[i] != ".", text[i] != "[" {
                    i = text.index(after: i)
                }
                let key = String(text[start..<i])
                guard !key.isEmpty else { return nil }
                tokens.append(.key(key))
            } else if char == "[" {
                let next = text.index(after: i)
                guard next < text.endIndex else { return nil }
                let closing = text[next...].firstIndex(of: "]")
                guard let closing else { return nil }
                let inside = String(text[next..<closing]).trimmingCharacters(in: .whitespaces)
                if (inside.hasPrefix("\"") && inside.hasSuffix("\""))
                    || (inside.hasPrefix("'") && inside.hasSuffix("'")), inside.count >= 2 {
                    let key = String(inside.dropFirst().dropLast())
                    tokens.append(.key(key))
                } else if let index = Int(inside), index >= 0 {
                    tokens.append(.index(index))
                } else {
                    return nil
                }
                i = text.index(after: closing)
            } else if tokens.isEmpty {
                let start = i
                while i < text.endIndex, text[i] != ".", text[i] != "[" {
                    i = text.index(after: i)
                }
                let key = String(text[start..<i])
                guard !key.isEmpty else { return nil }
                tokens.append(.key(key))
            } else {
                return nil
            }
        }
        return tokens.isEmpty ? nil : tokens
    }

    static func jsonPathValue(_ path: String, in root: Any) -> Any? {
        guard let tokens = parseJSONPath(path) else { return nil }
        var current: Any = root
        for token in tokens {
            switch token {
            case .key(let key):
                guard let dict = current as? [String: Any], let next = dict[key] else { return nil }
                current = next
            case .index(let index):
                guard let array = current as? [Any], index < array.count else { return nil }
                current = array[index]
            }
        }
        return current
    }

    private static func stringifyJSONValue(_ value: Any) -> String {
        if value is NSNull { return "null" }
        if let string = value as? String { return string }
        if let number = value as? NSNumber {
            if String(cString: number.objCType) == "c" {
                return number.boolValue ? "true" : "false"
            }
            return number.stringValue
        }
        if JSONSerialization.isValidJSONObject(value),
           let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]),
           let text = String(data: data, encoding: .utf8) {
            return text
        }
        return String(describing: value)
    }

    // MARK: - Code snippets

    static func resolvedRequest(_ request: APIDebugRequest, environment: APIDebugEnvironment?,
                                now: Date = Date(), uuid: UUID = UUID()) -> APIDebugRequest {
        let variables = APIDebugCore.environmentValues(environment)
        func resolved(_ text: String) -> String {
            APIDebugCore.resolveTemplates(text, variables: variables, now: now, uuid: uuid).text
        }
        var out = request
        out.url = resolved(request.url)
        out.headers = request.headers.map {
            var value = $0
            value.name = resolved($0.name)
            value.value = resolved($0.value)
            return value
        }
        out.formFields = request.formFields.map {
            var value = $0
            value.name = resolved($0.name)
            value.value = resolved($0.value)
            return value
        }
        out.bodyText = resolved(request.bodyText)
        out.authToken = resolved(request.authToken)
        out.authUsername = resolved(request.authUsername)
        out.authPassword = resolved(request.authPassword)
        out.apiKeyName = resolved(request.apiKeyName)
        out.apiKeyValue = resolved(request.apiKeyValue)
        return out
    }

    static func codeSnippet(_ language: APIDebugCodeLanguage, request: APIDebugRequest,
                            environment: APIDebugEnvironment?,
                            now: Date = Date(), uuid: UUID = UUID()) -> String {
        let resolved = resolvedRequest(request, environment: environment, now: now, uuid: uuid)
        switch language {
        case .curl:
            if resolved.protocolKind == .websocket {
                let headers = resolved.headers.filter(\.enabled).filter {
                    !$0.name.trimmingCharacters(in: .whitespaces).isEmpty
                }.map { "-H \(APIDebugCore.shellQuote("\($0.name): \($0.value)"))" }
                return (["websocat \(APIDebugCore.shellQuote(resolved.url))"] + headers).joined(separator: " \\\n  ")
            }
            return APIDebugCore.buildCurl(resolved)
        case .fetch:
            return fetchSnippet(resolved)
        case .swift:
            return swiftSnippet(resolved)
        case .python:
            return pythonSnippet(resolved)
        }
    }

    private static func requestHeaderPairs(_ request: APIDebugRequest) -> [(String, String)] {
        var headers = request.headers.filter(\.enabled).compactMap { header -> (String, String)? in
            let name = header.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            return (name, header.value)
        }
        func setHeader(_ name: String, _ value: String) {
            headers.removeAll { $0.0.caseInsensitiveCompare(name) == .orderedSame }
            headers.append((name, value))
        }
        switch request.authType {
        case .none:
            break
        case .bearer:
            if !request.authToken.isEmpty { setHeader("Authorization", "Bearer \(request.authToken)") }
        case .basic:
            if !request.authUsername.isEmpty || !request.authPassword.isEmpty {
                let raw = Data("\(request.authUsername):\(request.authPassword)".utf8).base64EncodedString()
                setHeader("Authorization", "Basic \(raw)")
            }
        case .apiKey:
            if !request.apiKeyName.isEmpty, !request.apiKeyValue.isEmpty,
               request.apiKeyLocation == .header {
                setHeader(request.apiKeyName, request.apiKeyValue)
            }
        }
        if request.protocolKind == .http || request.protocolKind == .sse {
            let hasType = headers.contains { $0.0.caseInsensitiveCompare("Content-Type") == .orderedSame }
            if !hasType, request.bodyMode != .none {
                switch request.bodyMode {
                case .json: setHeader("Content-Type", "application/json")
                case .text: setHeader("Content-Type", "text/plain; charset=utf-8")
                case .form: setHeader("Content-Type", "application/x-www-form-urlencoded")
                case .none: break
                }
            }
        }
        return headers
    }

    private static func requestBodyText(_ request: APIDebugRequest) -> String? {
        guard request.protocolKind != .websocket, request.bodyMode != .none else { return nil }
        switch request.bodyMode {
        case .none: return nil
        case .json, .text: return request.bodyText
        case .form:
            return request.formFields.filter(\.enabled).compactMap { field -> String? in
                let name = field.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return nil }
                return "\(APIDebugCore.percentEncode(name))=\(APIDebugCore.percentEncode(field.value))"
            }.joined(separator: "&")
        }
    }

    private static func jsString(_ value: String) -> String {
        var escaped = ""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": escaped += "\\\""
            case "\\": escaped += "\\\\"
            case "\n": escaped += "\\n"
            case "\r": escaped += "\\r"
            case "\t": escaped += "\\t"
            default:
                if scalar.value < 0x20 {
                    escaped += String(format: "\\u%04x", scalar.value)
                } else {
                    escaped.unicodeScalars.append(scalar)
                }
            }
        }
        return "\"\(escaped)\""
    }

    private static func fetchSnippet(_ request: APIDebugRequest) -> String {
        if request.protocolKind == .websocket {
            return """
            const ws = new WebSocket(\(jsString(request.url)));
            ws.onopen = () => ws.send(JSON.stringify({ type: "ping" }));
            ws.onmessage = (event) => console.log(event.data);
            """
        }
        let headers = requestHeaderPairs(request)
        let headersBody = headers.map { "    \(jsString($0.0)): \(jsString($0.1))" }.joined(separator: ",\n")
        let body = requestBodyText(request)
        let bodyLine = body.map { ",\n  body: \(jsString($0))" } ?? ""
        return """
        const response = await fetch(\(jsString(request.url)), {
          method: \(jsString(request.method.rawValue.uppercased())),
          headers: {
        \(headersBody)
          }\(bodyLine)
        });
        console.log(response.status, await response.text());
        """
    }

    private static func swiftSnippet(_ request: APIDebugRequest) -> String {
        if request.protocolKind == .websocket {
            return """
            let task = URLSession.shared.webSocketTask(with: URL(string: \(jsString(request.url)))!)
            task.resume()
            try await task.send(.string("{\\"type\\":\\"ping\\"}"))
            let message = try await task.receive()
            print(message)
            """
        }
        var lines: [String] = []
        lines.append("var request = URLRequest(url: URL(string: \(jsString(request.url)))!)")
        lines.append("request.httpMethod = \(jsString(request.method.rawValue.uppercased()))")
        for (name, value) in requestHeaderPairs(request) {
            lines.append("request.setValue(\(jsString(value)), forHTTPHeaderField: \(jsString(name)))")
        }
        if let body = requestBodyText(request) {
            lines.append("request.httpBody = Data(\(jsString(body)).utf8)")
        }
        lines.append("let (data, response) = try await URLSession.shared.data(for: request)")
        lines.append("print((response as? HTTPURLResponse)?.statusCode ?? 0, String(data: data, encoding: .utf8) ?? \"\")")
        return lines.joined(separator: "\n")
    }

    private static func pythonSnippet(_ request: APIDebugRequest) -> String {
        if request.protocolKind == .websocket {
            return """
            import asyncio, websockets

            async def main():
                async with websockets.connect(\(jsString(request.url))) as ws:
                    await ws.send('{"type":"ping"}')
                    print(await ws.recv())

            asyncio.run(main())
            """
        }
        let headers = requestHeaderPairs(request)
        let pairs = headers.map { "    \(jsString($0.0)): \(jsString($0.1))" }.joined(separator: ",\n")
        let body = requestBodyText(request)
        let dataArg = body.map { ",\n    data=\(jsString($0))" } ?? ""
        return """
        import requests

        response = requests.request(
            \(jsString(request.method.rawValue.uppercased())),
            \(jsString(request.url)),
            headers={
        \(pairs)
            }\(dataArg)
        )
        print(response.status_code, response.text)
        """
    }

    // MARK: - Structured JSON preview

    static let maxPreviewNodes = 600

    static func jsonTree(_ text: String, maxNodes: Int = maxPreviewNodes) -> APIDebugJSONNode? {
        guard maxNodes > 0,
              let data = text.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return nil
        }
        var remaining = maxNodes
        var truncated = false
        func build(_ value: Any, key: String, path: String, depth: Int) -> APIDebugJSONNode {
            if remaining <= 0 {
                truncated = true
                return APIDebugJSONNode(id: path, key: key, kind: .string("…"))
            }
            remaining -= 1
            if let string = value as? String {
                return APIDebugJSONNode(id: path, key: key, kind: .string(string))
            }
            if value is NSNull {
                return APIDebugJSONNode(id: path, key: key, kind: .null)
            }
            if let number = value as? NSNumber {
                if String(cString: number.objCType) == "c" {
                    return APIDebugJSONNode(id: path, key: key, kind: .bool(number.boolValue))
                }
                return APIDebugJSONNode(id: path, key: key, kind: .number(number.stringValue))
            }
            if let array = value as? [Any] {
                guard depth < 24 else {
                    truncated = true
                    return APIDebugJSONNode(id: path, key: key, kind: .string("…"))
                }
                var children: [APIDebugJSONNode] = []
                for (index, item) in array.enumerated() {
                    if remaining <= 0 { truncated = true; break }
                    children.append(build(item, key: String(index),
                                          path: "\(path)[\(index)]", depth: depth + 1))
                }
                if truncated && !children.isEmpty {
                    children.append(APIDebugJSONNode(id: "\(path).…", key: "…", kind: .string(String(localized: "Preview truncated"))))
                }
                return APIDebugJSONNode(id: path, key: key, kind: .array(children))
            }
            if let dict = value as? [String: Any] {
                guard depth < 24 else {
                    truncated = true
                    return APIDebugJSONNode(id: path, key: key, kind: .string("…"))
                }
                var children: [APIDebugJSONNode] = []
                for childKey in dict.keys.sorted() {
                    if remaining <= 0 { truncated = true; break }
                    children.append(build(dict[childKey] as Any, key: childKey,
                                          path: "\(path).\(childKey)", depth: depth + 1))
                }
                if truncated {
                    children.append(APIDebugJSONNode(id: "\(path).…", key: "…", kind: .string(String(localized: "Preview truncated"))))
                }
                return APIDebugJSONNode(id: path, key: key, kind: .object(children))
            }
            return APIDebugJSONNode(id: path, key: key, kind: .string(String(describing: value)))
        }
        return build(root, key: "root", path: "$", depth: 0)
    }
}
