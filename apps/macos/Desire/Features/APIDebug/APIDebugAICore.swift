import Foundation

/// AI helpers for the API debugger: natural-language / cURL → request draft,
/// and response explanation prompts. Network calls stay in `APIDebugAIService`.
nonisolated enum APIDebugAICore {
    static let maxPromptBodyChars = 16_000
    static let maxStreamItems = 40

    static func requestMessages(prompt: String) -> (system: String, user: String) {
        let system = """
        You are an API request generator. Convert the user's natural-language request or cURL \
        command into ONE JSON object only. Do not include markdown or commentary.
        Schema:
        {"name":"short name","protocol":"http|sse|websocket","method":"GET|POST|PUT|PATCH|DELETE|HEAD|OPTIONS",\
        "url":"https://...","headers":[{"name":"...","value":"...","enabled":true}],\
        "bodyMode":"none|json|text|form","body":"raw string","formFields":[{"name":"...","value":"...","enabled":true}],\
        "auth":{"type":"none|bearer|basic|apiKey","token":"...","username":"...","password":"...",\
        "keyName":"...","keyValue":"...","keyIn":"header|query"},\
        "timeoutSeconds":30}
        Rules: keep URLs absolute; use environment placeholders like {{baseUrl}} only if the user asks for them; \
        emit valid JSON with double quotes; omit fields that are not needed. For SSE use protocol "sse"; \
        for WebSocket use "websocket" with a ws:// or wss:// URL.
        """
        let user = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        return (system, user)
    }

    static func parseGeneratedRequest(_ output: String) -> Result<APIDebugRequest, APIDebugFailure> {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.emptyAIOutput) }
        guard let start = trimmed.firstIndex(of: "{"),
              let end = trimmed.lastIndex(of: "}"),
              start < end else {
            return .failure(.invalidAIResponse)
        }
        let jsonText = String(trimmed[start...end])
        guard let data = jsonText.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              let dict = object as? [String: Any] else {
            return .failure(.invalidAIResponse)
        }
        var request = APIDebugRequest()
        if let name = dict["name"] as? String {
            request.name = String(name.prefix(120))
        }
        guard let rawURL = dict["url"] as? String,
              !rawURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(.invalidAIResponse)
        }
        request.url = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let proto = (dict["protocol"] as? String ?? dict["protocolKind"] as? String ?? "").lowercased()
        if proto == "sse" || proto == "event-stream" {
            request.protocolKind = .sse
        } else if proto == "websocket" || proto == "ws" || proto == "wss" {
            request.protocolKind = .websocket
        } else if proto == "http" || proto == "https" || proto.isEmpty {
            let lower = request.url.lowercased()
            request.protocolKind = (lower.hasPrefix("ws://") || lower.hasPrefix("wss://"))
                ? .websocket : .http
        } else {
            return .failure(.invalidAIResponse)
        }
        if let rawMethod = dict["method"] as? String,
           let parsed = APIDebugMethod(rawValue: rawMethod.lowercased()) {
            request.method = parsed
        } else if request.protocolKind == .websocket {
            request.method = .get
        }
        if let timeout = dict["timeoutSeconds"] as? Double, timeout.isFinite,
           timeout >= APIDebugCore.minimumTimeout, timeout <= APIDebugCore.maximumTimeout {
            request.timeoutSeconds = timeout
        } else if let number = dict["timeoutSeconds"] as? NSNumber {
            let value = number.doubleValue
            if value.isFinite, value >= APIDebugCore.minimumTimeout,
               value <= APIDebugCore.maximumTimeout {
                request.timeoutSeconds = value
            }
        }
        request.headers = parseKeyValues(dict["headers"])
        request.formFields = parseKeyValues(dict["formFields"])
        if let body = dict["body"] as? String {
            request.bodyText = body
        } else if let body = dict["body"], JSONSerialization.isValidJSONObject(body),
                  let encoded = try? JSONSerialization.data(withJSONObject: body, options: [.fragmentsAllowed]),
                  let text = String(data: encoded, encoding: .utf8) {
            request.bodyText = text
            request.bodyMode = .json
        }
        let declaredMode = (dict["bodyMode"] as? String ?? "").lowercased()
        switch declaredMode {
        case "json": request.bodyMode = .json
        case "text", "raw": request.bodyMode = .text
        case "form", "urlencoded": request.bodyMode = .form
        case "none": request.bodyMode = .none
        default:
            if !request.bodyText.isEmpty {
                let contentType = request.headers.first {
                    $0.name.caseInsensitiveCompare("Content-Type") == .orderedSame
                }?.value.lowercased() ?? ""
                request.bodyMode = contentType.contains("json") || looksLikeJSON(request.bodyText)
                    ? .json : .text
            }
        }
        let auth = dict["auth"] as? [String: Any] ?? [:]
        let authType = (auth["type"] as? String ?? dict["authType"] as? String ?? "none").lowercased()
        switch authType {
        case "bearer":
            request.authType = .bearer
            request.authToken = auth["token"] as? String ?? dict["authToken"] as? String ?? ""
        case "basic":
            request.authType = .basic
            request.authUsername = auth["username"] as? String ?? dict["authUsername"] as? String ?? ""
            request.authPassword = auth["password"] as? String ?? dict["authPassword"] as? String ?? ""
        case "apikey", "api_key":
            request.authType = .apiKey
            request.apiKeyName = auth["keyName"] as? String ?? auth["name"] as? String
                ?? dict["apiKeyName"] as? String ?? ""
            request.apiKeyValue = auth["keyValue"] as? String ?? auth["value"] as? String
                ?? dict["apiKeyValue"] as? String ?? ""
            let location = (auth["keyIn"] as? String ?? auth["location"] as? String
                ?? dict["apiKeyLocation"] as? String ?? "header").lowercased()
            request.apiKeyLocation = location == "query" ? .query : .header
        case "none", "":
            request.authType = .none
        default:
            request.authType = .none
        }
        return .success(request)
    }

    private static func parseKeyValues(_ raw: Any?) -> [APIDebugKeyValue] {
        if let dict = raw as? [String: Any] {
            var out: [APIDebugKeyValue] = []
            for key in dict.keys.sorted() {
                guard let value = dict[key] as? String else { continue }
                out.append(APIDebugKeyValue(name: key, value: value))
            }
            return out
        }
        guard let array = raw as? [[String: Any]] else { return [] }
        var out: [APIDebugKeyValue] = []
        for item in array {
            let name = item["name"] as? String ?? item["key"] as? String ?? ""
            let value = item["value"] as? String ?? ""
            let enabled = item["enabled"] as? Bool ?? true
            guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            out.append(APIDebugKeyValue(name: name, value: value, enabled: enabled))
        }
        return out
    }

    private static func looksLikeJSON(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first, let last = trimmed.last else { return false }
        return (first == "{" && last == "}") || (first == "[" && last == "]")
            || first == "\""
    }

    // MARK: - Explain response

    static func responseMessages(request: APIDebugRequest,
                                 response: APIDebugResponse?,
                                 streamItems: [APIDebugStreamItem])
        -> (system: String, user: String) {
        let system = """
        You are a concise API debugging assistant. Explain the response in plain language: \
        what succeeded or failed, likely causes (status/headers/body error messages), and concrete \
        next steps to verify or fix the request. Keep secrets redacted and do not invent response data. \
        Reply in the user's language.
        """
        var lines: [String] = []
        lines.append("Request: \(request.protocolKind.title) \(request.method.rawValue.uppercased()) \(request.url)")
        let headers = request.headers.filter(\.enabled).filter {
            !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }.map { "\($0.name): \(redactedValue(for: $0.name, value: $0.value))" }
        if !headers.isEmpty {
            lines.append("Request headers:\n" + headers.joined(separator: "\n"))
        }
        if request.bodyMode != .none, !request.bodyText.isEmpty {
            lines.append("Request body:\n" + String(request.bodyText.prefix(maxPromptBodyChars)))
        }
        if let response {
            lines.append("Response status: \(response.statusCode) \(response.statusText)")
            lines.append("Duration: \(Int(response.durationMs.rounded())) ms; size: \(response.sizeBytes) bytes")
            let responseHeaders = response.headers.prefix(40).map { header -> String in
                let value = redactedValue(for: header.name, value: header.value)
                return "\(header.name): \(value)"
            }
            if !responseHeaders.isEmpty {
                lines.append("Response headers:\n" + responseHeaders.joined(separator: "\n"))
            }
            if !response.bodyText.isEmpty {
                lines.append("Response body:\n" + String(response.bodyText.prefix(maxPromptBodyChars)))
            }
        }
        if !streamItems.isEmpty {
            let recent = streamItems.suffix(maxStreamItems).map { item in
                "[\(item.kind.rawValue)] \(String(item.text.prefix(2_000)))"
            }
            lines.append("Recent stream messages:\n" + recent.joined(separator: "\n"))
        }
        if response == nil, streamItems.isEmpty {
            lines.append("No response has been received yet. Explain what to check before sending.")
        }
        return (system, lines.joined(separator: "\n\n"))
    }

    static func redactedValue(for name: String, value: String) -> String {
        let lower = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let sensitive = ["authorization", "proxy-authorization", "cookie", "set-cookie",
                         "x-api-key", "api-key", "x-auth-token", "token"]
        if sensitive.contains(where: { lower == $0 || lower.contains($0) }) {
            return "<redacted>"
        }
        return value
    }
}
