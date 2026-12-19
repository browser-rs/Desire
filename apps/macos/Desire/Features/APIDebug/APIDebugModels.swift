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

    init() {}

    private enum CodingKeys: String, CodingKey {
        case id, name, protocolKind, method, url, headers
        case bodyMode, bodyText, formFields, authType
        case authToken, authUsername, authPassword
        case apiKeyName, apiKeyValue, apiKeyLocation, timeoutSeconds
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
    }
}

nonisolated struct APIDebugSavedRequest: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var name: String
    var request: APIDebugRequest
    var updatedAt: Date

    init(id: UUID = UUID(), name: String, request: APIDebugRequest, updatedAt: Date = Date()) {
        self.id = id
        self.name = name
        self.request = request
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey { case id, name, request, updatedAt }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        request = try c.decodeIfPresent(APIDebugRequest.self, forKey: .request) ?? APIDebugRequest()
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date(timeIntervalSince1970: 0)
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
