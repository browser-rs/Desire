import Foundation

func testAPIDebugCore() {
    let utf8Cut = APIDebugCore.responsePreview(Data([0x41, 0xE4, 0xB8]), truncated: true)
    check("API 预览：截断UTF8不误判二进制", utf8Cut.text == "A" && !utf8Cut.isBinary)
    check("API 预览：完整UTF8保留", APIDebugCore.responsePreview(Data("中文😀".utf8), truncated: false).text == "中文😀")
    check("API 预览：未截断的坏UTF8仍为二进制", APIDebugCore.responsePreview(Data([0x41,0xE4]), truncated: false).isBinary)
    check("API 预览：正文坏字节不被尾部修复吞掉", APIDebugCore.responsePreview(Data([0xFF,0xE4]), truncated: true).isBinary)
    check("API 预览：过长UTF8前缀保持二进制", APIDebugCore.responsePreview(Data([0xE0,0x80]), truncated: true).isBinary)
    check("API 预览：空响应可处理", APIDebugCore.responsePreview(Data(), truncated: true).text.isEmpty)
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let uuid = UUID(uuidString: "11111111-2222-4333-8444-555555555555")!
    let env = APIDebugEnvironment(name: "Test", variables: [
        APIDebugKeyValue(name: "baseUrl", value: "https://api.example.com"),
        APIDebugKeyValue(name: "token", value: "secret-token"),
        APIDebugKeyValue(name: "name", value: "Alice"),
    ])
    let vars = APIDebugCore.environmentValues(env)
    let resolved = APIDebugCore.resolveTemplates(
        "{{baseUrl}}/users/{{name}}?ts={{$timestamp}}&id={{$guid}}",
        variables: vars, now: now, uuid: uuid)
    check("API 变量：环境变量与内置 $timestamp/$guid 替换",
          resolved.text == "https://api.example.com/users/Alice?ts=1700000000&id=11111111-2222-4333-8444-555555555555"
            && resolved.missing.isEmpty, resolved.text)
    let missing = APIDebugCore.resolveTemplates(
        "{{baseUrl}}/{{missing}}/{{missing}}", variables: vars)
    check("API 变量：缺失占位符保留并去重报告",
          missing.text == "https://api.example.com/{{missing}}/{{missing}}"
            && missing.missing == ["missing"], "\(missing.text) \(missing.missing)")

    check("API URL：协议归一化与自动补全",
          APIDebugCore.normalizedURLString("example.com/path", protocolKind: .http) == "https://example.com/path"
            && APIDebugCore.normalizedURLString("127.0.0.1:8080/x", protocolKind: .http) == "http://127.0.0.1:8080/x"
            && APIDebugCore.normalizedURLString("127.0.0.1:9000/ws", protocolKind: .websocket) == "ws://127.0.0.1:9000/ws"
            && APIDebugCore.normalizedURLString("https://example.com/ws", protocolKind: .websocket) == "wss://example.com/ws"
            && APIDebugCore.normalizedURLString("ws://example.com/ws", protocolKind: .websocket) == "ws://example.com/ws"
            && APIDebugCore.normalizedURLString("ws://example.com/ws", protocolKind: .http) == nil
            && APIDebugCore.normalizedURLString("   ", protocolKind: .http) == nil)

    var req = APIDebugRequest()
    req.url = "{{baseUrl}}/items?limit=2"
    req.method = .get
    req.headers = [APIDebugKeyValue(name: "X-Trace", value: "{{token}}")]
    req.authType = .bearer
    req.authToken = "{{token}}"
    req.timeoutSeconds = 12
    switch APIDebugCore.prepare(req, environment: env) {
    case .success(let prepared):
        let auth = prepared.headers.first { $0.name == "Authorization" }?.value
        let trace = prepared.headers.first { $0.name == "X-Trace" }?.value
        check("API prepare GET：模板/请求头/Bearer/timeout",
              prepared.method == "GET"
                && prepared.url.absoluteString == "https://api.example.com/items?limit=2"
                && auth == "Bearer secret-token" && trace == "secret-token"
                && prepared.body == nil && prepared.timeoutSeconds == 12
                && prepared.headers.allSatisfy { $0.enabled }, "\(prepared.url) \(prepared.headers)")
    case .failure(let failure):
        check("API prepare GET：模板/请求头/Bearer/timeout", false, failure.code)
    }

    req.headers[0].value = "{{nope}}"
    if case .failure(let failure) = APIDebugCore.prepare(req, environment: env) {
        check("API prepare：未解析变量失败", failure == .unresolvedVariables(["nope"]), failure.code)
    } else {
        check("API prepare：未解析变量失败", false)
    }
    req.headers[0].value = "{{token}}"
    req.timeoutSeconds = 0
    if case .failure(let failure) = APIDebugCore.prepare(req, environment: env) {
        check("API prepare：非法超时", failure == .invalidTimeout, failure.code)
    } else {
        check("API prepare：非法超时", false)
    }
    req.timeoutSeconds = 30
    req.url = ""
    if case .failure(let failure) = APIDebugCore.prepare(req, environment: env) {
        check("API prepare：空 URL", failure == .missingURL, failure.code)
    } else {
        check("API prepare：空 URL", false)
    }
    req.url = "ftp://example.com/a"
    if case .failure(let failure) = APIDebugCore.prepare(req, environment: env) {
        check("API prepare：不支持协议", failure == .unsupportedScheme, failure.code)
    } else {
        check("API prepare：不支持协议", false)
    }

    var post = APIDebugRequest()
    post.method = .post
    post.url = "https://api.example.com/items"
    post.bodyMode = .json
    post.bodyText = "{\"name\":\"{{name}}\"}"
    post.headers = [APIDebugKeyValue(name: "X-Trace", value: "1")]
    post.authType = .apiKey
    post.apiKeyName = "api_key"
    post.apiKeyValue = "k1"
    post.apiKeyLocation = .query
    switch APIDebugCore.prepare(post, environment: env) {
    case .success(let prepared):
        let body = prepared.body.flatMap { String(data: $0, encoding: .utf8) }
        let contentType = prepared.headers.first {
            $0.name.caseInsensitiveCompare("Content-Type") == .orderedSame
        }?.value
        check("API prepare POST JSON + API key query",
              prepared.method == "POST"
                && body == "{\"name\":\"Alice\"}"
                && contentType == "application/json"
                && prepared.url.absoluteString.contains("api_key=k1")
                && prepared.url.absoluteString.contains("items")
                && prepared.headers.first { $0.name.caseInsensitiveCompare("api_key") == .orderedSame } == nil,
              "\(String(describing: prepared.url)) \(String(describing: body)) \(prepared.headers)")
    case .failure(let failure):
        check("API prepare POST JSON + API key query", false, failure.code)
    }

    var form = APIDebugRequest()
    form.method = .post
    form.url = "https://api.example.com/form"
    form.bodyMode = .form
    form.formFields = [
        APIDebugKeyValue(name: "a", value: "1"),
        APIDebugKeyValue(name: "b", value: "two words"),
        APIDebugKeyValue(name: "off", value: "x", enabled: false),
    ]
    form.authType = .basic
    form.authUsername = "user"
    form.authPassword = "pass"
    switch APIDebugCore.prepare(form, environment: env) {
    case .success(let prepared):
        let body = prepared.body.flatMap { String(data: $0, encoding: .utf8) }
        let auth = prepared.headers.first { $0.name == "Authorization" }?.value
        let contentType = prepared.headers.first { $0.name == "Content-Type" }?.value
        check("API prepare form + Basic auth",
              body == "a=1&b=two%20words"
                && auth == "Basic dXNlcjpwYXNz"
                && contentType == "application/x-www-form-urlencoded", "\(String(describing: body)) \(prepared.headers)")
    case .failure(let failure):
        check("API prepare form + Basic auth", false, failure.code)
    }

    var sse = APIDebugRequest()
    sse.protocolKind = .sse
    sse.url = "http://127.0.0.1:9999/events"
    switch APIDebugCore.prepare(sse, environment: nil) {
    case .success(let prepared):
        let accept = prepared.headers.first { $0.name == "Accept" }?.value
        check("API prepare SSE：默认 Accept 且 GET",
              accept == "text/event-stream" && prepared.method == "GET" && prepared.body == nil,
              "\(prepared.headers)")
    case .failure(let failure):
        check("API prepare SSE：默认 Accept 且 GET", false, failure.code)
    }

    var ws = APIDebugRequest()
    ws.protocolKind = .websocket
    ws.url = "https://example.com/stream"
    ws.method = .post
    ws.bodyMode = .json
    ws.bodyText = "ignored"
    switch APIDebugCore.prepare(ws, environment: nil) {
    case .success(let prepared):
        check("API prepare WebSocket：https→wss、GET、无 body",
              prepared.url.scheme == "wss" && prepared.method == "GET" && prepared.body == nil,
              "\(prepared.url) \(prepared.method)")
    case .failure(let failure):
        check("API prepare WebSocket：https→wss、GET、无 body", false, failure.code)
    }

    let curl = #"curl -X POST 'https://api.example.com/items?x=1' -H 'Content-Type: application/json' -H 'Authorization: Bearer tok' -d '{"a":1}' -u user:pass"#
    switch APIDebugCore.parseCurl(curl) {
    case .success(let parsed):
        let built = APIDebugCore.buildCurl(parsed)
        check("API cURL 解析：方法/URL/头/体/Basic",
              parsed.method == .post
                && parsed.protocolKind == .http
                && parsed.url == "https://api.example.com/items?x=1"
                && parsed.headers.count == 2
                && parsed.bodyMode == .json && parsed.bodyText == "{\"a\":1}"
                && parsed.authType == .basic
                && parsed.authUsername == "user" && parsed.authPassword == "pass",
              "\(parsed.method) \(parsed.url) \(parsed.headers) \(parsed.bodyMode)")
        check("API cURL 导出：含方法/URL/头/体/凭据",
              built.contains("-X POST")
                && built.contains("api.example.com/items?x=1")
                && built.contains("Content-Type: application/json")
                && built.contains("Authorization: Bearer tok")
                && built.contains("--data-raw")
                && built.contains("-u 'user:pass'"), built)
    case .failure(let failure):
        check("API cURL 解析：方法/URL/头/体/Basic", false, failure.code)
    }

    switch APIDebugCore.parseCurl("curl -N ws://localhost:9000/ws -H 'X-Test: 1'") {
    case .success(let parsed):
        check("API cURL 解析：WebSocket",
              parsed.protocolKind == .websocket && parsed.url == "ws://localhost:9000/ws"
                && parsed.method == .get && parsed.headers.first?.name == "X-Test", "\(parsed)")
    case .failure(let failure):
        check("API cURL 解析：WebSocket", false, failure.code)
    }

    switch APIDebugCore.parseCurl("curl -X POST https://x/form -H 'Content-Type: application/x-www-form-urlencoded' -d 'a=1&b=two+words'") {
    case .success(let parsed):
        check("API cURL 解析：表单字段",
              parsed.bodyMode == .form && parsed.formFields.count == 2
                && parsed.formFields[1].name == "b" && parsed.formFields[1].value == "two words",
              "\(parsed.formFields)")
    case .failure(let failure):
        check("API cURL 解析：表单字段", false, failure.code)
    }

    if case .failure(let failure) = APIDebugCore.parseCurl("curl -H bad https://x") {
        check("API cURL 解析：坏头报错", failure == .invalidHeader, failure.code)
    } else {
        check("API cURL 解析：坏头报错", false)
    }
    if case .failure(let failure) = APIDebugCore.parseCurl("curl -X POST") {
        check("API cURL 解析：缺 URL", failure == .missingURL, failure.code)
    } else {
        check("API cURL 解析：缺 URL", false)
    }

    let pretty = APIDebugCore.prettyJSON("{\"b\":2,\"a\":1}")
    check("API JSON：美化并排序键",
          pretty?.contains("\n") == true && pretty?.contains("\"a\"") == true
            && pretty?.contains("\"b\"") == true
            && APIDebugCore.prettyJSON("not-json") == nil
            && APIDebugCore.prettyJSON("") == nil, "\(String(describing: pretty))")

    var parser = APIDebugSSEParser()
    let first = parser.feed("event: greeting\r\ndata: hello\r\n\r\n")
    let second = parser.feed("data: line1\ndata: line2\n\n")
    let third = parser.feed("id: 7\nretry: 1500\ndata: done\n\n")
    check("API SSE 解析：event/data/多行/id/retry",
          first.count == 1 && first[0].event == "greeting" && first[0].data == "hello"
            && second.count == 1 && second[0].data == "line1\nline2"
            && third.count == 1 && third[0].id == "7" && third[0].retry == 1500
            && third[0].data == "done", "\(first) \(second) \(third)")
    let splitA = parser.feed(": comment\nevent: chunk\ndata: par")
    let splitB = parser.feed("tial\n\n")
    check("API SSE 解析：注释/跨块",
          splitA.isEmpty && splitB.count == 1 && splitB[0].event == "chunk"
            && splitB[0].data == "partial", "\(splitB)")
    let formatted = APIDebugCore.formattedSSEEvent(
        APIDebugSSEEvent(event: "greeting", data: "hello", id: "7", retry: 1500))
    check("API SSE 格式化：包含各字段",
          formatted.contains("event: greeting") && formatted.contains("id: 7")
            && formatted.contains("retry: 1500") && formatted.contains("data: hello"), formatted)

    let aiRaw = #"{"protocol":"websocket","url":"wss://x.example/ws","headers":{"X-A":"1"},"bodyMode":"json","body":"{\"a\":1}","auth":{"type":"bearer","token":"tok"}}"#
    switch APIDebugAICore.parseGeneratedRequest("```json\n\(aiRaw)\n```") {
    case .success(let generated):
        check("API AI 解析：协议/URL/头/体/auth",
              generated.protocolKind == .websocket && generated.url == "wss://x.example/ws"
                && generated.headers.first?.name == "X-A" && generated.headers.first?.value == "1"
                && generated.bodyMode == .json && generated.bodyText == "{\"a\":1}"
                && generated.authType == .bearer && generated.authToken == "tok",
              "\(generated)")
    case .failure(let failure):
        check("API AI 解析：协议/URL/头/体/auth", false, failure.code)
    }
    if case .failure(let failure) = APIDebugAICore.parseGeneratedRequest("not a request") {
        check("API AI 解析：无 JSON 报错", failure == .invalidAIResponse, failure.code)
    } else {
        check("API AI 解析：无 JSON 报错", false)
    }
    if case .failure(let failure) = APIDebugAICore.parseGeneratedRequest("   ") {
        check("API AI 解析：空输出报错", failure == .emptyAIOutput, failure.code)
    } else {
        check("API AI 解析：空输出报错", false)
    }

    var sensitive = APIDebugRequest()
    sensitive.url = "https://api.example.com/secret"
    sensitive.headers = [
        APIDebugKeyValue(name: "Authorization", value: "Bearer leak-me"),
        APIDebugKeyValue(name: "X-Normal", value: "visible"),
    ]
    let response = APIDebugResponse(
        statusCode: 200, statusText: "OK",
        headers: [
            APIDebugKeyValue(name: "Set-Cookie", value: "sid=secret"),
            APIDebugKeyValue(name: "Content-Type", value: "application/json"),
        ],
        bodyText: "{\"ok\":true}", isBinary: false, truncated: false,
        sizeBytes: 11, durationMs: 4, receivedAt: Date())
    let aiMessages = APIDebugAICore.responseMessages(
        request: sensitive, response: response, streamItems: [])
    check("API AI 解读：脱敏并包含状态/正文",
          aiMessages.user.contains("<redacted>")
            && !aiMessages.user.contains("leak-me")
            && !aiMessages.user.contains("sid=secret")
            && aiMessages.user.contains("visible")
            && aiMessages.user.contains("200 OK")
            && aiMessages.user.contains("{\"ok\":true}"),
          aiMessages.user)
    let genMessages = APIDebugAICore.requestMessages(prompt: "  GET /health  ")
    check("API AI 生成提示：包含 schema 与用户输入",
          genMessages.system.contains("protocol") && genMessages.system.contains("headers")
            && genMessages.user == "GET /health", genMessages.user)

    let minimal = Data("{}".utf8)
    if let decoded = try? JSONDecoder().decode(APIDebugRequest.self, from: minimal) {
        check("API 模型：旧/缺键 JSON 解码默认值",
              decoded.protocolKind == .http && decoded.method == .get
                && decoded.bodyMode == .none && decoded.authType == .none
                && decoded.timeoutSeconds == 30 && decoded.headers.isEmpty, "\(decoded)")
    } else {
        check("API 模型：旧/缺键 JSON 解码默认值", false)
    }
    let saved = APIDebugSavedRequest(name: "Saved", request: req)
    if let data = try? JSONEncoder().encode(saved),
       let round = try? JSONDecoder().decode(APIDebugSavedRequest.self, from: data) {
        check("API 模型：保存请求/环境 roundtrip",
              round == saved
                && (try? JSONDecoder().decode(APIDebugHistoryEntry.self, from: Data("{}".utf8)))?.request.method == .get,
              "\(round)")
    } else {
        check("API 模型：保存请求/环境 roundtrip", false)
    }
}
