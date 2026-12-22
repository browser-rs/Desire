import Foundation

// API Debugger models (v0.9.44-style new feature). Persisted models keep
// optional/backward-compatible decoding so old local files never break.

nonisolated enum APIDebugProtocol: String, Codable, CaseIterable, Identifiable, Sendable {
    case http
    case sse
    case websocket

    var id: String { rawValue }

    var title: String {
        switch self {
        case .http: return "HTTP"
        case .sse: return "SSE"
        case .websocket: return "WebSocket"
        }
    }

    var symbol: String {
        switch self {
        case .http: return "globe"
        case .sse: return "dot.radiowaves.left.and.right"
        case .websocket: return "bolt.horizontal.circle"
        }
    }
}

nonisolated enum APIDebugMethod: String, Codable, CaseIterable, Identifiable, Sendable {
    case get, post, put, patch, delete, head, options

    var id: String { rawValue }
    var title: String { rawValue.uppercased() }
}

nonisolated enum APIDebugBodyMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case none, json, text, form

    var id: String { rawValue }
}

nonisolated enum APIDebugAuthType: String, Codable, CaseIterable, Identifiable, Sendable {
    case none, bearer, basic, apiKey

    var id: String { rawValue }
}

nonisolated enum APIDebugAPIKeyLocation: String, Codable, CaseIterable, Identifiable, Sendable {
    case header, query

    var id: String { rawValue }
}

nonisolated struct APIDebugKeyValue: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var name: String
    var value: String
    var enabled: Bool

    init(id: UUID = UUID(), name: String = "", value: String = "", enabled: Bool = true) {
        self.id = id
        self.name = name
        self.value = value
        self.enabled = enabled
    }

    private enum CodingKeys: String, CodingKey { case id, name, value, enabled }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        value = try c.decodeIfPresent(String.self, forKey: .value) ?? ""
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(value, forKey: .value)
        try c.encode(enabled, forKey: .enabled)
    }
}

nonisolated struct APIDebugRequest: Identifiable, Codable, Equatable, Sendable {
    var id: UUID = UUID()
    var name: String = ""
    var protocolKind: APIDebugProtocol = .http
    var method: APIDebugMethod = .get
    var url: String = ""
    var headers: [APIDebugKeyValue] = []
    var bodyMode: APIDebugBodyMode = .none
    var bodyText: String = ""
    var formFields: [APIDebugKeyValue] = []
    var authType: APIDebugAuthType = .none
    var authToken: String = ""
    var authUsername: String = ""
    var authPassword: String = ""
    var apiKeyName: String = ""
    var apiKeyValue: String = ""
    var apiKeyLocation: APIDebugAPIKeyLocation = .header
    var timeoutSeconds: Double = 30
    var assertions: [APIDebugAssertion] = []

    init() {}

    private enum CodingKeys: String, CodingKey {
        case id, name, protocolKind, method, url, headers
        case bodyMode, bodyText, formFields, authType
        case authToken, authUsername, authPassword
        case apiKeyName, apiKeyValue, apiKeyLocation, timeoutSeconds
        case assertions
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        protocolKind = try c.decodeIfPresent(APIDebugProtocol.self, forKey: .protocolKind) ?? .http
        method = try c.decodeIfPresent(APIDebugMethod.self, forKey: .method) ?? .get
        url = try c.decodeIfPresent(String.self, forKey: .url) ?? ""
        headers = try c.decodeIfPresent([APIDebugKeyValue].self, forKey: .headers) ?? []
        bodyMode = try c.decodeIfPresent(APIDebugBodyMode.self, forKey: .bodyMode) ?? .none
        bodyText = try c.decodeIfPresent(String.self, forKey: .bodyText) ?? ""
        formFields = try c.decodeIfPresent([APIDebugKeyValue].self, forKey: .formFields) ?? []
        authType = try c.decodeIfPresent(APIDebugAuthType.self, forKey: .authType) ?? .none
        authToken = try c.decodeIfPresent(String.self, forKey: .authToken) ?? ""
        authUsername = try c.decodeIfPresent(String.self, forKey: .authUsername) ?? ""
        authPassword = try c.decodeIfPresent(String.self, forKey: .authPassword) ?? ""
        apiKeyName = try c.decodeIfPresent(String.self, forKey: .apiKeyName) ?? ""
        apiKeyValue = try c.decodeIfPresent(String.self, forKey: .apiKeyValue) ?? ""
        apiKeyLocation = try c.decodeIfPresent(APIDebugAPIKeyLocation.self, forKey: .apiKeyLocation) ?? .header
        timeoutSeconds = try c.decodeIfPresent(Double.self, forKey: .timeoutSeconds) ?? 30
        assertions = try c.decodeIfPresent([APIDebugAssertion].self, forKey: .assertions) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(protocolKind, forKey: .protocolKind)
        try c.encode(method, forKey: .method)
        try c.encode(url, forKey: .url)
        try c.encode(headers, forKey: .headers)
        try c.encode(bodyMode, forKey: .bodyMode)
        try c.encode(bodyText, forKey: .bodyText)
        try c.encode(formFields, forKey: .formFields)
        try c.encode(authType, forKey: .authType)
        try c.encode(authToken, forKey: .authToken)
        try c.encode(authUsername, forKey: .authUsername)
        try c.encode(authPassword, forKey: .authPassword)
        try c.encode(apiKeyName, forKey: .apiKeyName)
        try c.encode(apiKeyValue, forKey: .apiKeyValue)
        try c.encode(apiKeyLocation, forKey: .apiKeyLocation)
        try c.encode(timeoutSeconds, forKey: .timeoutSeconds)
        if !assertions.isEmpty { try c.encode(assertions, forKey: .assertions) }
    }
}

nonisolated struct APIDebugSavedRequest: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var name: String
    var request: APIDebugRequest
    var updatedAt: Date
    var folder: String?

    init(id: UUID = UUID(), name: String, request: APIDebugRequest,
         updatedAt: Date = Date(), folder: String? = nil) {
        self.id = id
        self.name = name
        self.request = request
        self.updatedAt = updatedAt
        self.folder = folder
    }

    private enum CodingKeys: String, CodingKey { case id, name, request, updatedAt, folder }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        request = try c.decodeIfPresent(APIDebugRequest.self, forKey: .request) ?? APIDebugRequest()
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date(timeIntervalSince1970: 0)
        folder = try c.decodeIfPresent(String.self, forKey: .folder)
    }
}

nonisolated struct APIDebugEnvironment: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var name: String
    var variables: [APIDebugKeyValue]
    var updatedAt: Date

    init(id: UUID = UUID(), name: String, variables: [APIDebugKeyValue] = [], updatedAt: Date = Date()) {
        self.id = id
        self.name = name
        self.variables = variables
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey { case id, name, variables, updatedAt }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        variables = try c.decodeIfPresent([APIDebugKeyValue].self, forKey: .variables) ?? []
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date(timeIntervalSince1970: 0)
    }
}

nonisolated struct APIDebugHistoryEntry: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var request: APIDebugRequest
    var timestamp: Date
    var statusCode: Int?
    var durationMs: Double?
    var errorMessage: String?

    init(id: UUID = UUID(), request: APIDebugRequest, timestamp: Date = Date(),
         statusCode: Int? = nil, durationMs: Double? = nil, errorMessage: String? = nil) {
        self.id = id
        self.request = request
        self.timestamp = timestamp
        self.statusCode = statusCode
        self.durationMs = durationMs
        self.errorMessage = errorMessage
    }

    private enum CodingKeys: String, CodingKey {
        case id, request, timestamp, statusCode, durationMs, errorMessage
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        request = try c.decodeIfPresent(APIDebugRequest.self, forKey: .request) ?? APIDebugRequest()
        timestamp = try c.decodeIfPresent(Date.self, forKey: .timestamp) ?? Date(timeIntervalSince1970: 0)
        statusCode = try c.decodeIfPresent(Int.self, forKey: .statusCode)
        durationMs = try c.decodeIfPresent(Double.self, forKey: .durationMs)
        errorMessage = try c.decodeIfPresent(String.self, forKey: .errorMessage)
    }
}

nonisolated struct APIDebugResponse: Equatable, Sendable {
    var statusCode: Int
    var statusText: String
    var headers: [APIDebugKeyValue]
    var bodyText: String
    var isBinary: Bool
    var truncated: Bool
    var sizeBytes: Int
    var durationMs: Double
    var receivedAt: Date
    var timing: APIDebugTiming?

    init(statusCode: Int, statusText: String, headers: [APIDebugKeyValue],
         bodyText: String, isBinary: Bool, truncated: Bool, sizeBytes: Int,
         durationMs: Double, receivedAt: Date, timing: APIDebugTiming? = nil) {
        self.statusCode = statusCode
        self.statusText = statusText
        self.headers = headers
        self.bodyText = bodyText
        self.isBinary = isBinary
        self.truncated = truncated
        self.sizeBytes = sizeBytes
        self.durationMs = durationMs
        self.receivedAt = receivedAt
        self.timing = timing
    }
}

nonisolated struct APIDebugTiming: Equatable, Sendable {
    var totalMs: Double
    var dnsMs: Double?
    var connectMs: Double?
    var tlsMs: Double?
    var ttfbMs: Double?
    var downloadMs: Double?

    init(totalMs: Double, dnsMs: Double? = nil, connectMs: Double? = nil,
         tlsMs: Double? = nil, ttfbMs: Double? = nil, downloadMs: Double? = nil) {
        self.totalMs = totalMs
        self.dnsMs = dnsMs
        self.connectMs = connectMs
        self.tlsMs = tlsMs
        self.ttfbMs = ttfbMs
        self.downloadMs = downloadMs
    }
}

nonisolated struct APIDebugCookie: Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    var value: String
    var domain: String?
    var path: String?
    var expires: String?
    var httpOnly: Bool
    var secure: Bool
    var sameSite: String?

    init(name: String, value: String, domain: String? = nil, path: String? = nil,
         expires: String? = nil, httpOnly: Bool = false, secure: Bool = false,
         sameSite: String? = nil) {
        self.id = [name, domain ?? "", path ?? ""].joined(separator: "|")
        self.name = name
        self.value = value
        self.domain = domain
        self.path = path
        self.expires = expires
        self.httpOnly = httpOnly
        self.secure = secure
        self.sameSite = sameSite
    }
}

nonisolated enum APIDebugStreamKind: String, Sendable {
    case info, sent, received, error, closed
}

nonisolated struct APIDebugStreamItem: Identifiable, Equatable, Sendable {
    var id: UUID
    var kind: APIDebugStreamKind
    var text: String
    var timestamp: Date

    init(id: UUID = UUID(), kind: APIDebugStreamKind, text: String, timestamp: Date = Date()) {
        self.id = id
        self.kind = kind
        self.text = text
        self.timestamp = timestamp
    }
}

nonisolated struct APIDebugSSEEvent: Equatable, Sendable {
    var event: String?
    var data: String
    var id: String?
    var retry: Int?
}

nonisolated struct APIDebugQueryPair: Equatable, Sendable {
    var name: String
    var value: String
}


nonisolated enum APIDebugAssertionTarget: String, Codable, CaseIterable, Identifiable, Sendable {
    case statusCode
    case durationMs
    case header
    case jsonPath
    case bodyContains

    var id: String { rawValue }
}

nonisolated enum APIDebugAssertionOperator: String, Codable, CaseIterable, Identifiable, Sendable {
    case equals
    case notEquals
    case contains
    case exists
    case lessThan
    case greaterThan

    var id: String { rawValue }
}

nonisolated struct APIDebugAssertion: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var enabled: Bool
    var target: APIDebugAssertionTarget
    var name: String
    var comparison: APIDebugAssertionOperator
    var expected: String

    init(id: UUID = UUID(), enabled: Bool = true, target: APIDebugAssertionTarget = .statusCode,
         name: String = "", comparison: APIDebugAssertionOperator = .equals, expected: String = "200") {
        self.id = id
        self.enabled = enabled
        self.target = target
        self.name = name
        self.comparison = comparison
        self.expected = expected
    }

    private enum CodingKeys: String, CodingKey {
        case id, enabled, target, name, comparison, expected
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        target = try c.decodeIfPresent(APIDebugAssertionTarget.self, forKey: .target) ?? .statusCode
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        comparison = try c.decodeIfPresent(APIDebugAssertionOperator.self, forKey: .comparison) ?? .equals
        expected = try c.decodeIfPresent(String.self, forKey: .expected) ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(target, forKey: .target)
        try c.encode(name, forKey: .name)
        try c.encode(comparison, forKey: .comparison)
        try c.encode(expected, forKey: .expected)
    }
}

nonisolated struct APIDebugAssertionResult: Identifiable, Equatable, Sendable {
    var id: UUID
    var assertion: APIDebugAssertion
    var passed: Bool
    var actual: String
    var detail: String?

    init(id: UUID = UUID(), assertion: APIDebugAssertion, passed: Bool,
         actual: String, detail: String? = nil) {
        self.id = id
        self.assertion = assertion
        self.passed = passed
        self.actual = actual
        self.detail = detail
    }
}

nonisolated enum APIDebugBodyViewMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case pretty, raw, preview

    var id: String { rawValue }
}

nonisolated enum APIDebugRequestSection: String, Codable, CaseIterable, Identifiable, Sendable {
    case params, headers, body, auth, tests

    var id: String { rawValue }
}

nonisolated enum APIDebugResponseSection: String, Codable, CaseIterable, Identifiable, Sendable {
    case body, headers, cookies, timeline, tests

    var id: String { rawValue }
}

nonisolated enum APIDebugCodeLanguage: String, CaseIterable, Identifiable, Sendable {
    case curl, fetch, swift, python

    var id: String { rawValue }
}

nonisolated struct APIDebugWorkspaceTab: Identifiable, Equatable, Sendable {
    var id: UUID
    var request: APIDebugRequest
    var savedID: UUID?
    var baselineRequest: APIDebugRequest?
    var response: APIDebugResponse?
    var formattedResponseBody: String?
    var streamItems: [APIDebugStreamItem]
    var isStreaming: Bool
    var streamConnected: Bool
    var isSending: Bool
    var errorMessage: String?
    var requestSection: APIDebugRequestSection
    var responseSection: APIDebugResponseSection
    var bodyViewMode: APIDebugBodyViewMode
    var createdAt: Date

    init(id: UUID = UUID(), request: APIDebugRequest = APIDebugRequest(),
         savedID: UUID? = nil, baselineRequest: APIDebugRequest? = nil,
         createdAt: Date = Date()) {
        self.id = id
        self.request = request
        self.savedID = savedID
        self.baselineRequest = baselineRequest
        self.response = nil
        self.formattedResponseBody = nil
        self.streamItems = []
        self.isStreaming = false
        self.streamConnected = false
        self.isSending = false
        self.errorMessage = nil
        self.requestSection = request.protocolKind == .websocket ? .headers : .params
        self.responseSection = .body
        self.bodyViewMode = .pretty
        self.createdAt = createdAt
    }
}

nonisolated struct APIDebugJSONNode: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case string(String)
        case number(String)
        case bool(Bool)
        case null
        case object([APIDebugJSONNode])
        case array([APIDebugJSONNode])
    }

    var id: String
    var key: String
    var kind: Kind

    var children: [APIDebugJSONNode]? {
        switch kind {
        case .object(let items), .array(let items): return items
        default: return nil
        }
    }
}


nonisolated struct APIDebugPersistedTab: Codable, Equatable, Sendable {
    var id: UUID
    var request: APIDebugRequest
    var savedID: UUID?
    var baselineRequest: APIDebugRequest?
    var requestSection: APIDebugRequestSection
    var responseSection: APIDebugResponseSection
    var bodyViewMode: APIDebugBodyViewMode
    var createdAt: Date

    init(id: UUID = UUID(), request: APIDebugRequest, savedID: UUID? = nil,
         baselineRequest: APIDebugRequest? = nil,
         requestSection: APIDebugRequestSection = .params,
         responseSection: APIDebugResponseSection = .body,
         bodyViewMode: APIDebugBodyViewMode = .pretty,
         createdAt: Date = Date()) {
        self.id = id
        self.request = request
        self.savedID = savedID
        self.baselineRequest = baselineRequest
        self.requestSection = requestSection
        self.responseSection = responseSection
        self.bodyViewMode = bodyViewMode
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, request, savedID, baselineRequest, requestSection, responseSection, bodyViewMode, createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        request = try c.decodeIfPresent(APIDebugRequest.self, forKey: .request) ?? APIDebugRequest()
        savedID = try c.decodeIfPresent(UUID.self, forKey: .savedID)
        baselineRequest = try c.decodeIfPresent(APIDebugRequest.self, forKey: .baselineRequest)
        let requestRaw = try c.decodeIfPresent(String.self, forKey: .requestSection)
        requestSection = requestRaw.flatMap(APIDebugRequestSection.init(rawValue:)) ?? .params
        let responseRaw = try c.decodeIfPresent(String.self, forKey: .responseSection)
        responseSection = responseRaw.flatMap(APIDebugResponseSection.init(rawValue:)) ?? .body
        let viewRaw = try c.decodeIfPresent(String.self, forKey: .bodyViewMode)
        bodyViewMode = viewRaw.flatMap(APIDebugBodyViewMode.init(rawValue:)) ?? .pretty
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date(timeIntervalSince1970: 0)
    }
}

nonisolated struct APIDebugWorkspaceSnapshot: Codable, Equatable, Sendable {
    var version: Int
    var activeTabID: UUID?
    var tabs: [APIDebugPersistedTab]

    init(version: Int = 1, activeTabID: UUID? = nil, tabs: [APIDebugPersistedTab] = []) {
        self.version = version
        self.activeTabID = activeTabID
        self.tabs = tabs
    }

    private enum CodingKeys: String, CodingKey { case version, activeTabID, tabs }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        activeTabID = try c.decodeIfPresent(UUID.self, forKey: .activeTabID)
        tabs = try c.decodeIfPresent([APIDebugPersistedTab].self, forKey: .tabs) ?? []
    }
}
