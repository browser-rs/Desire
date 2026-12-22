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
    let saved = APIDebugSavedRequest(name: "Saved", request: req, folder: "Payments")
    if let data = try? JSONEncoder().encode(saved),
       let round = try? JSONDecoder().decode(APIDebugSavedRequest.self, from: data) {
        check("API 模型：保存请求/环境 roundtrip",
              round == saved && round.folder == "Payments"
                && (try? JSONDecoder().decode(APIDebugHistoryEntry.self, from: Data("{}".utf8)))?.request.method == .get,
              "\(round)")
    } else {
        check("API 模型：保存请求/环境 roundtrip", false)
    }

    // Query parameter sync
    let queryURL = "https://api.example.com/items?limit=2&q=hello+world&flag=#frag"
    let pairs = APIDebugInspectCore.queryPairs(from: queryURL)
    check("API 查询参数：解析查询串/加号/空值/片段",
          pairs.count == 3 && pairs[0].name == "limit" && pairs[0].value == "2"
            && pairs[1].value == "hello world" && pairs[2].name == "flag" && pairs[2].value.isEmpty,
          "\(pairs)")
    let updated = APIDebugInspectCore.updatingQuery(in: queryURL, index: 1, value: "a&b c")
    let reparsed = APIDebugInspectCore.queryPairs(from: updated)
    check("API 查询参数：更新值并编码保留片段",
          reparsed[1].value == "a&b c" && updated.contains("#frag")
            && updated.contains("q=a%26b%20c"), updated)
    let added = APIDebugInspectCore.setQueryPairs(in: "https://api.example.com/items",
                                                  pairs: [APIDebugQueryPair(name: "x", value: "1")])
    let removed = APIDebugInspectCore.removingQuery(in: queryURL, index: 0)
    check("API 查询参数：新增/删除与 URL 同步",
          added == "https://api.example.com/items?x=1"
            && APIDebugInspectCore.queryPairs(from: removed).map(\.name) == ["q", "flag"],
          "\(added) \(removed)")

    // Cookies
    let cookieHeaders = [
        APIDebugKeyValue(name: "Set-Cookie", value: "sid=abc; Path=/; Domain=example.com; HttpOnly; Secure; SameSite=Lax"),
        APIDebugKeyValue(name: "Set-Cookie", value: "__cf=xyz; Expires=Tue, 23 Dec 2026 00:14:22 GMT; Path=/; HttpOnly"),
        APIDebugKeyValue(name: "Content-Type", value: "application/json"),
    ]
    let cookies = APIDebugInspectCore.parseSetCookies(cookieHeaders)
    check("API Cookie：解析多个 Set-Cookie 与属性",
          cookies.count == 2 && cookies[0].name == "sid" && cookies[0].value == "abc"
            && cookies[0].domain == "example.com" && cookies[0].httpOnly && cookies[0].secure
            && cookies[0].sameSite == "Lax"
            && cookies[1].name == "__cf" && cookies[1].expires?.contains("GMT") == true,
          "\(cookies)")
    let foldedCookies = APIDebugInspectCore.parseSetCookies([
        APIDebugKeyValue(name: "set-cookie",
                         value: "a=1; Path=/, b=2; Expires=Tue, 23 Dec 2026 00:14:22 GMT; Secure; SameSite=Strict")
    ])
    check("API Cookie：折叠头逗号与 Expires 日期区分",
          foldedCookies.count == 2 && foldedCookies[0].name == "a"
            && foldedCookies[1].name == "b" && foldedCookies[1].secure
            && foldedCookies[1].expires?.contains("23 Dec 2026") == true,
          "\(foldedCookies)")

    // Declarative assertions
    let assertResponse = APIDebugResponse(
        statusCode: 201, statusText: "Created",
        headers: [
            APIDebugKeyValue(name: "Content-Type", value: "application/json; charset=utf-8"),
            APIDebugKeyValue(name: "X-Trace", value: "abc-123"),
        ],
        bodyText: "{\"status\":\"succeeded\",\"amount\":12900,\"nested\":{\"ok\":true},\"items\":[{\"id\":\"a\"},{\"id\":\"b\"}]}",
        isBinary: false, truncated: false, sizeBytes: 94, durationMs: 184,
        receivedAt: Date())
    let assertions: [APIDebugAssertion] = [
        APIDebugAssertion(target: .statusCode, comparison: .equals, expected: "201"),
        APIDebugAssertion(target: .durationMs, comparison: .lessThan, expected: "800"),
        APIDebugAssertion(target: .header, name: "content-type", comparison: .contains, expected: "json"),
        APIDebugAssertion(target: .jsonPath, name: "$.status", comparison: .equals, expected: "\"succeeded\""),
        APIDebugAssertion(target: .jsonPath, name: "$.items[1].id", comparison: .equals, expected: "b"),
        APIDebugAssertion(target: .jsonPath, name: "$.nested.ok", comparison: .exists, expected: ""),
        APIDebugAssertion(target: .bodyContains, comparison: .contains, expected: "\"amount\":12900"),
        APIDebugAssertion(target: .statusCode, comparison: .equals, expected: "404"),
        APIDebugAssertion(target: .jsonPath, name: "$.missing", comparison: .exists, expected: ""),
        APIDebugAssertion(enabled: false, target: .statusCode, comparison: .equals, expected: "500"),
    ]
    let results = APIDebugInspectCore.evaluate(assertions: assertions, response: assertResponse)
    let passFlags = results.map(\.passed)
    check("API 断言：状态/耗时/头/JSONPath/正文/失败与禁用过滤",
          results.count == 9
            && passFlags == [true, true, true, true, true, true, true, false, false]
            && results[2].actual == "application/json; charset=utf-8"
            && results[3].actual == "succeeded"
            && results[8].actual == "Not found",
          "\(results.map { "\($0.passed):\($0.actual)" })")
    if let jsonRoot = try? JSONSerialization.jsonObject(with: Data(assertResponse.bodyText.utf8)) {
        let missing = APIDebugInspectCore.jsonPathValue("$.items[5].id", in: jsonRoot)
        let quoted = APIDebugInspectCore.jsonPathValue("$['nested'].ok", in: jsonRoot)
        check("API JSONPath：越界与带引号键",
              missing == nil && (quoted as? NSNumber)?.boolValue == true, "\(String(describing: quoted))")
    } else {
        check("API JSONPath：越界与带引号键", false)
    }
    check("API JSONPath：语法非法返回 nil",
          APIDebugInspectCore.parseJSONPath("") == nil
            && APIDebugInspectCore.parseJSONPath("$.a[bad]") == nil
            && APIDebugInspectCore.parseJSONPath("$.a..b") == nil)

    // Code snippets
    let snippetEnv = APIDebugEnvironment(name: "Test", variables: [
        APIDebugKeyValue(name: "baseUrl", value: "https://api.example.com"),
        APIDebugKeyValue(name: "tenantId", value: "t1"),
        APIDebugKeyValue(name: "token", value: "tok"),
        APIDebugKeyValue(name: "amount", value: "100"),
    ])
    var snippetRequest = APIDebugRequest()
    snippetRequest.method = .post
    snippetRequest.url = "{{baseUrl}}/v1/payments"
    snippetRequest.headers = [
        APIDebugKeyValue(name: "Content-Type", value: "application/json"),
        APIDebugKeyValue(name: "X-Tenant-ID", value: "{{tenantId}}"),
    ]
    snippetRequest.bodyMode = .json
    snippetRequest.bodyText = "{\"amount\":{{amount}}}"
    snippetRequest.authType = .bearer
    snippetRequest.authToken = "{{token}}"
    let curlSnippet = APIDebugInspectCore.codeSnippet(.curl, request: snippetRequest, environment: snippetEnv)
    let fetchSnippet = APIDebugInspectCore.codeSnippet(.fetch, request: snippetRequest, environment: snippetEnv)
    let swiftSnippet = APIDebugInspectCore.codeSnippet(.swift, request: snippetRequest, environment: snippetEnv)
    let pythonSnippet = APIDebugInspectCore.codeSnippet(.python, request: snippetRequest, environment: snippetEnv)
    check("API 代码片段：cURL 解析环境值/头/auth/正文",
          curlSnippet.contains("https://api.example.com/v1/payments")
            && curlSnippet.contains("X-Tenant-ID: t1")
            && curlSnippet.contains("Authorization: Bearer tok")
            && curlSnippet.contains("\"amount\":100"), curlSnippet)
    check("API 代码片段：fetch/Swift/Python 包含 URL/头/auth/正文",
          fetchSnippet.contains("fetch(\"https://api.example.com/v1/payments\"")
            && fetchSnippet.contains("\"X-Tenant-ID\": \"t1\"")
            && fetchSnippet.contains("Bearer tok")
            && fetchSnippet.contains("body: \"{\\\"amount\\\":100}\"")
            && swiftSnippet.contains("URLRequest(url: URL(string: \"https://api.example.com/v1/payments\")!)")
            && swiftSnippet.contains("forHTTPHeaderField: \"X-Tenant-ID\"")
            && pythonSnippet.contains("requests.request")
            && pythonSnippet.contains("\"Authorization\": \"Bearer tok\""),
          "\(fetchSnippet) \(swiftSnippet) \(pythonSnippet)")
    var wsSnippetRequest = APIDebugRequest()
    wsSnippetRequest.protocolKind = .websocket
    wsSnippetRequest.url = "{{baseUrl}}/events"
    let wsCurlSnippet = APIDebugInspectCore.codeSnippet(.curl, request: wsSnippetRequest,
                                                       environment: snippetEnv)
    let rawSnippet = APIDebugInspectCore.codeSnippet(.curl, request: snippetRequest, environment: nil)
    check("API 代码片段：WebSocket 与缺失变量保留占位符",
          wsCurlSnippet.hasPrefix("websocat ") && wsCurlSnippet.contains("https://api.example.com/events")
            && rawSnippet.contains("{{baseUrl}}"), "\(wsCurlSnippet) \(rawSnippet)")

    // JSON preview tree
    let treeText = "{\"a\":1,\"b\":[true,null,\"x\"],\"c\":{\"d\":2.5}}"
    let tree = APIDebugInspectCore.jsonTree(treeText)
    let treeChildren: [APIDebugJSONNode]
    if case .object(let items) = tree?.kind { treeChildren = items } else { treeChildren = [] }
    let bChildren: [APIDebugJSONNode]
    if treeChildren.count > 1, case .array(let items) = treeChildren[1].kind { bChildren = items } else { bChildren = [] }
    check("API JSON 预览：对象/数组/布尔/数字/字符串/空值",
          treeChildren.map(\.key) == ["a", "b", "c"]
            && treeChildren[0].kind == .number("1")
            && bChildren.count == 3 && bChildren[0].kind == .bool(true)
            && bChildren[1].kind == .null && bChildren[2].kind == .string("x"),
          "\(treeChildren)")
    check("API JSON 预览：非法 JSON 返回 nil",
          APIDebugInspectCore.jsonTree("not-json") == nil
            && APIDebugInspectCore.jsonTree("") == nil)
    let cappedTree = APIDebugInspectCore.jsonTree("{\"a\":[1,2,3,4,5]}", maxNodes: 2)
    check("API JSON 预览：节点上限截断不清空", cappedTree != nil, "\(String(describing: cappedTree))")

    // New persisted fields stay optional for old data.
    var stored = APIDebugRequest()
    stored.assertions = [APIDebugAssertion(target: .jsonPath, name: "$.ok", expected: "true")]
    if let storedData = try? JSONEncoder().encode(stored),
       let storedRound = try? JSONDecoder().decode(APIDebugRequest.self, from: storedData) {
        check("API 模型：断言随请求 roundtrip 且旧 JSON 默认为空",
              storedRound.assertions.count == 1 && storedRound.assertions[0].name == "$.ok"
                && (try? JSONDecoder().decode(APIDebugRequest.self, from: minimal))?.assertions.isEmpty == true,
              "\(storedRound.assertions)")
    } else {
        check("API 模型：断言随请求 roundtrip 且旧 JSON 默认为空", false)
    }
    let timedResponse = APIDebugResponse(
        statusCode: 200, statusText: "OK", headers: [], bodyText: "{}", isBinary: false,
        truncated: false, sizeBytes: 2, durationMs: 14, receivedAt: Date(),
        timing: APIDebugTiming(totalMs: 14, dnsMs: 1, connectMs: 2, tlsMs: 3,
                               ttfbMs: 6, downloadMs: 2))
    check("API 模型：响应耗时细分可选字段",
          timedResponse.timing?.totalMs == 14 && timedResponse.timing?.ttfbMs == 6
            && response.timing == nil, "\(String(describing: timedResponse.timing))")

    // Workspace snapshot persistence / repair.
    var wsReqA = APIDebugRequest()
    wsReqA.name = "Create payment"
    wsReqA.method = .post
    wsReqA.url = "https://api.example.com/v1/payments"
    wsReqA.bodyMode = .json
    wsReqA.bodyText = "{\"amount\":1}"
    var wsTabA = APIDebugWorkspaceTab(request: wsReqA, savedID: UUID(),
                                      baselineRequest: wsReqA)
    wsTabA.requestSection = .body
    wsTabA.responseSection = .tests
    wsTabA.bodyViewMode = .preview
    var wsTabB = APIDebugWorkspaceTab(request: req)
    wsTabB.requestSection = .params
    let snap = APIDebugWorkspaceCore.snapshot(tabs: [wsTabA, wsTabB, wsTabB],
                                              activeTabID: wsTabB.id)
    check("API 工作区：快照去重/保留活动标签与分区/编解码往返",
          snap.tabs.count == 2 && snap.activeTabID == wsTabB.id
            && snap.tabs[0].request.name == "Create payment"
            && snap.tabs[0].requestSection == .body
            && snap.tabs[0].responseSection == .tests
            && snap.tabs[0].bodyViewMode == .preview
            && snap.tabs[0].savedID == wsTabA.savedID,
          "\(snap.tabs.count) \(String(describing: snap.activeTabID))")
    if let snapData = try? JSONEncoder().encode(snap),
       let snapDecoded = try? JSONDecoder().decode(APIDebugWorkspaceSnapshot.self, from: snapData),
       let restored = APIDebugWorkspaceCore.restore(snapDecoded, validSavedIDs: [wsTabA.savedID!]) {
        check("API 工作区：恢复保留草稿/区段/基线并修复协议分区",
              restored.tabs.count == 2 && restored.activeTabID == wsTabB.id
                && restored.tabs[0].request.bodyText == "{\"amount\":1}"
                && restored.tabs[0].requestSection == .body
                && restored.tabs[0].savedID == wsTabA.savedID
                && restored.tabs[0].baselineRequest == wsReqA,
              "\(restored.tabs.count) \(restored.tabs[0].requestSection)")
    } else {
        check("API 工作区：恢复保留草稿/区段/基线并修复协议分区", false)
    }
    let staleSaved = UUID()
    var staleStored = APIDebugPersistedTab(request: wsReqA, savedID: staleSaved,
                                            baselineRequest: wsReqA)
    staleStored.requestSection = .body
    var wsProto = wsReqA
    wsProto.protocolKind = .websocket
    var wsStoredProto = APIDebugPersistedTab(request: wsProto)
    wsStoredProto.requestSection = .body
    let staleSnap = APIDebugWorkspaceSnapshot(activeTabID: UUID(), tabs: [staleStored, wsStoredProto])
    if let staleRestored = APIDebugWorkspaceCore.restore(staleSnap, validSavedIDs: []) {
        check("API 工作区：失效 savedID 清空/WebSocket body 分区修复/活动回退",
              staleRestored.tabs[0].savedID == nil && staleRestored.tabs[0].baselineRequest == nil
                && staleRestored.tabs[1].requestSection == .headers
                && staleRestored.activeTabID == staleRestored.tabs[0].id,
              "\(staleRestored.tabs[0].requestSection) \(staleRestored.activeTabID)")
    } else {
        check("API 工作区：失效 savedID 清空/WebSocket body 分区修复/活动回退", false)
    }
    let manyTabs = (0..<14).map { index -> APIDebugWorkspaceTab in
        var r = APIDebugRequest()
        r.name = "Request \(index)"
        return APIDebugWorkspaceTab(request: r)
    }
    let cappedSnap = APIDebugWorkspaceCore.snapshot(tabs: manyTabs,
                                                    activeTabID: manyTabs[13].id)
    if let cappedRestore = APIDebugWorkspaceCore.restore(cappedSnap) {
        check("API 工作区：标签上限 12 且活动回退到首个保留标签",
              cappedSnap.tabs.count == 12 && cappedRestore.tabs.count == 12
                && cappedSnap.activeTabID == manyTabs[0].id
                && cappedRestore.activeTabID == manyTabs[0].id,
              "\(cappedSnap.tabs.count) \(String(describing: cappedSnap.activeTabID))")
    } else {
        check("API 工作区：标签上限 12 且活动回退到首个保留标签", false)
    }
    let legacySnap = #"{"tabs":[{"request":{"url":"https://legacy.test"}}]}"#
    if let legacyData = legacySnap.data(using: .utf8),
       let decodedSnap = try? JSONDecoder().decode(APIDebugWorkspaceSnapshot.self, from: legacyData),
       let legacyRestored = APIDebugWorkspaceCore.restore(decodedSnap) {
        check("API 工作区：旧/缺键快照默认值兼容",
              decodedSnap.version == 1 && legacyRestored.tabs.count == 1
                && legacyRestored.tabs[0].request.url == "https://legacy.test"
                && legacyRestored.tabs[0].requestSection == .params
                && legacyRestored.tabs[0].responseSection == .body
                && legacyRestored.tabs[0].bodyViewMode == .pretty
                && legacyRestored.activeTabID == legacyRestored.tabs[0].id,
              "\(decodedSnap.version) \(legacyRestored.tabs[0].request.url)")
    } else {
        check("API 工作区：旧/缺键快照默认值兼容", false)
    }
    let futureSnap = APIDebugWorkspaceSnapshot(version: 99, tabs: [staleStored])
    check("API 工作区：未来版本快照拒绝",
          APIDebugWorkspaceCore.restore(futureSnap) == nil)

    // Command palette item building and search.
    var palReq = APIDebugRequest()
    palReq.name = "Create payment"
    palReq.method = .post
    palReq.url = "https://api.example.com/v1/payments"
    var palReq2 = APIDebugRequest()
    palReq2.name = "List customers"
    palReq2.method = .get
    palReq2.url = "https://api.example.com/v1/customers"
    let palTab1 = APIDebugWorkspaceTab(request: palReq)
    let palTab2 = APIDebugWorkspaceTab(request: palReq2)
    var palSavedReq = APIDebugRequest()
    palSavedReq.name = "Saved health"
    palSavedReq.method = .get
    palSavedReq.url = "https://api.example.com/health"
    let palSaved = APIDebugSavedRequest(name: "List payments", request: palSavedReq, folder: "Payments")
    let palHistory = APIDebugHistoryEntry(request: palReq2, statusCode: 200, durationMs: 12)
    let palEnv = APIDebugEnvironment(name: "Staging", variables: [
        APIDebugKeyValue(name: "baseUrl", value: "https://api.example.com"),
        APIDebugKeyValue(name: "token", value: "x"),
    ])
    let palItems = APIDebugPaletteCore.buildItems(
        tabs: [palTab1, palTab2], activeTabID: palTab1.id, saved: [palSaved],
        history: [palHistory], environments: [palEnv])
    check("API 命令面板：条目分组/动作/id 唯一",
          palItems.count == 13
            && palItems.filter { $0.group == .command }.count == 8
            && palItems.filter { $0.group == .openTabs }.count == 2
            && palItems.filter { $0.group == .collections }.count == 1
            && palItems.filter { $0.group == .history }.count == 1
            && palItems.filter { $0.group == .environments }.count == 1
            && Set(palItems.map(\.id)).count == palItems.count
            && palItems.contains { $0.action == .selectTab(palTab2.id) }
            && palItems.contains { $0.action == .openSaved(palSaved.id) }
            && palItems.contains { $0.action == .loadHistory(palHistory.id) }
            && palItems.contains { $0.action == .selectEnvironment(palEnv.id) }
            && palItems.contains { $0.action == .copyCurl },
          "\(Dictionary(grouping: palItems, by: \.group).mapValues(\.count))")
    let searchPayments = APIDebugPaletteCore.search("PAYMENTS", items: palItems)
    let searchStaging = APIDebugPaletteCore.search("staging", items: palItems)
    let searchNewReq = APIDebugPaletteCore.search("new req", items: palItems)
    let searchNone = APIDebugPaletteCore.search("zzzz-not-found", items: palItems)
    check("API 命令面板：大小写/多词/动作/无结果检索",
          searchPayments.contains { $0.action == .openSaved(palSaved.id) }
            && searchStaging.contains { $0.action == .selectEnvironment(palEnv.id) }
            && searchNewReq.first?.action == .newRequest
            && searchNone.isEmpty,
          "\(searchPayments.map(\.title)) \(searchStaging.map(\.title)) \(searchNewReq.map(\.title))")
    let grouped = APIDebugPaletteCore.grouped(palItems)
    let emptyQuery = APIDebugPaletteCore.search("   ", items: palItems)
    check("API 命令面板：分组顺序与空查询",
          grouped.map(\.group) == [.command, .openTabs, .collections, .history, .environments]
            && grouped.map(\.items.count) == [8, 2, 1, 1, 1]
            && emptyQuery.count == palItems.count,
          "\(grouped.map(\.group))")
}
