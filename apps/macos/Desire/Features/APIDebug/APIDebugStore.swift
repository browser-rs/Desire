import Combine
import Foundation

/// API Debugger state + business logic (v0.9.44). A small Postman-like local
/// workspace: collections, history, environments, HTTP/SSE/WebSocket sessions
/// and AI helpers. Everything is local-only; no sync domain or external calls
/// until the user explicitly sends a request.
@MainActor
final class APIDebugStore: ObservableObject {
    static let shared = APIDebugStore()

    static let savedKey = "apiDebug.savedRequests"
    static let historyKey = "apiDebug.history"
    static let environmentsKey = "apiDebug.environments"
    static let activeEnvironmentKey = "apiDebug.activeEnvironmentID"
    static let maxSaved = 200
    static let maxHistory = 100
    static let maxEnvironments = 30
    static let maxHistoryBodyBytes = 64 * 1024

    @Published var request = APIDebugRequest()
    @Published private(set) var response: APIDebugResponse?
    @Published private(set) var streamItems: [APIDebugStreamItem] = []
    @Published private(set) var isStreaming = false
    @Published private(set) var streamConnected = false
    @Published private(set) var isSending = false
    @Published var errorMessage: String?
    @Published private(set) var savedRequests: [APIDebugSavedRequest] = []
    @Published private(set) var history: [APIDebugHistoryEntry] = []
    @Published private(set) var environments: [APIDebugEnvironment] = []
    @Published var activeEnvironmentID: UUID?
    @Published var selectedSavedID: UUID?
    @Published var aiPrompt = ""
    @Published private(set) var aiOutput = ""
    @Published private(set) var aiBusy = false
    @Published var aiError: String?

    private var requestTask: Task<Void, Never>?
    private var streamTask: Task<Void, Never>?
    private var wsClient: APIDebugWebSocketClient?
    private var streamGeneration = UUID()
    private var aiTask: Task<Void, Never>?

    private init() {
        load()
    }

    // MARK: - Persistence

    private func load() {
        let decoder = JSONDecoder()
        if let data = AppPrefs.defaults.data(forKey: Self.savedKey),
           let items = try? decoder.decode([APIDebugSavedRequest].self, from: data) {
            savedRequests = Array(items.prefix(Self.maxSaved))
        }
        if let data = AppPrefs.defaults.data(forKey: Self.historyKey),
           let items = try? decoder.decode([APIDebugHistoryEntry].self, from: data) {
            history = Array(items.prefix(Self.maxHistory))
        }
        if let data = AppPrefs.defaults.data(forKey: Self.environmentsKey),
           let items = try? decoder.decode([APIDebugEnvironment].self, from: data) {
            environments = Array(items.prefix(Self.maxEnvironments))
        } else {
            // First run: provide an empty starter environment so {{baseUrl}} is
            // discoverable without forcing the user to create one first.
            environments = [APIDebugEnvironment(name: "Local", variables: [
                APIDebugKeyValue(name: "baseUrl", value: "http://127.0.0.1:8080"),
            ])]
            persistEnvironments()
        }
        if let raw = AppPrefs.defaults.string(forKey: Self.activeEnvironmentKey),
           let id = UUID(uuidString: raw), environments.contains(where: { $0.id == id }) {
            activeEnvironmentID = id
        }
    }

    private func persistSaved() {
        if let data = try? JSONEncoder().encode(savedRequests) {
            AppPrefs.defaults.set(data, forKey: Self.savedKey)
        }
    }

    private func persistHistory() {
        if let data = try? JSONEncoder().encode(history) {
            AppPrefs.defaults.set(data, forKey: Self.historyKey)
        }
    }

    private func persistEnvironments() {
        if let data = try? JSONEncoder().encode(environments) {
            AppPrefs.defaults.set(data, forKey: Self.environmentsKey)
        }
    }

    private func persistActiveEnvironment() {
        if let activeEnvironmentID {
            AppPrefs.defaults.set(activeEnvironmentID.uuidString, forKey: Self.activeEnvironmentKey)
        } else {
            AppPrefs.defaults.removeObject(forKey: Self.activeEnvironmentKey)
        }
    }

    var activeEnvironment: APIDebugEnvironment? {
        guard let activeEnvironmentID else { return nil }
        return environments.first { $0.id == activeEnvironmentID }
    }

    func setActiveEnvironment(_ id: UUID?) {
        activeEnvironmentID = id
        persistActiveEnvironment()
    }

    // MARK: - Draft / collections

    func newRequest() {
        stopActive()
        request = APIDebugRequest()
        selectedSavedID = nil
        response = nil
        streamItems = []
        errorMessage = nil
        aiError = nil
    }

    func replaceRequest(_ new: APIDebugRequest, clearSaved: Bool = true) {
        stopActive()
        request = new
        if clearSaved { selectedSavedID = nil }
        response = nil
        streamItems = []
        errorMessage = nil
        aiError = nil
    }

    @discardableResult
    func saveCurrent(name: String? = nil) -> APIDebugSavedRequest {
        let trimmed = (name ?? request.name).trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? String(localized: "Untitled Request") : trimmed
        request.name = finalName
        let now = Date()
        if let selectedSavedID,
           let index = savedRequests.firstIndex(where: { $0.id == selectedSavedID }) {
            savedRequests[index].name = finalName
            savedRequests[index].request = request
            savedRequests[index].updatedAt = now
            persistSaved()
            return savedRequests[index]
        }
        let entry = APIDebugSavedRequest(name: finalName, request: request, updatedAt: now)
        savedRequests.insert(entry, at: 0)
        if savedRequests.count > Self.maxSaved { savedRequests = Array(savedRequests.prefix(Self.maxSaved)) }
        selectedSavedID = entry.id
        persistSaved()
        return entry
    }

    func loadSaved(_ entry: APIDebugSavedRequest) {
        stopActive()
        request = entry.request
        selectedSavedID = entry.id
        response = nil
        streamItems = []
        errorMessage = nil
        aiError = nil
    }

    func deleteSaved(_ id: UUID) {
        savedRequests.removeAll { $0.id == id }
        if selectedSavedID == id { selectedSavedID = nil }
        persistSaved()
    }

    func importCurl(_ raw: String) -> Bool {
        switch APIDebugCore.parseCurl(raw) {
        case .success(let parsed):
            replaceRequest(parsed)
            return true
        case .failure(let failure):
            errorMessage = failure.message
            return false
        }
    }

    func formatJSONBody() {
        guard let pretty = APIDebugCore.prettyJSON(request.bodyText) else {
            errorMessage = String(localized: "The body is not valid JSON.")
            return
        }
        request.bodyText = pretty
        errorMessage = nil
    }

    // MARK: - Key/value editing

    func addHeader() { request.headers.append(APIDebugKeyValue()) }
    func removeHeader(_ id: UUID) { request.headers.removeAll { $0.id == id } }
    func setHeader(id: UUID, name: String? = nil, value: String? = nil, enabled: Bool? = nil) {
        guard let index = request.headers.firstIndex(where: { $0.id == id }) else { return }
        if let name { request.headers[index].name = name }
        if let value { request.headers[index].value = value }
        if let enabled { request.headers[index].enabled = enabled }
    }

    func addFormField() { request.formFields.append(APIDebugKeyValue()) }
    func removeFormField(_ id: UUID) { request.formFields.removeAll { $0.id == id } }
    func setFormField(id: UUID, name: String? = nil, value: String? = nil, enabled: Bool? = nil) {
        guard let index = request.formFields.firstIndex(where: { $0.id == id }) else { return }
        if let name { request.formFields[index].name = name }
        if let value { request.formFields[index].value = value }
        if let enabled { request.formFields[index].enabled = enabled }
    }

    // MARK: - HTTP / SSE / WebSocket

    private func prepareActive() -> APIDebugPreparedRequest? {
        switch APIDebugCore.prepare(request, environment: activeEnvironment) {
        case .success(let prepared):
            return prepared
        case .failure(let failure):
            errorMessage = failure.message
            return nil
        }
    }

    /// Protocol-aware primary action: send HTTP, start/stop SSE or connect/disconnect WS.
    func performPrimaryAction() {
        switch request.protocolKind {
        case .http:
            sendHTTP()
        case .sse:
            if isStreaming { stopStream() } else { startSSE() }
        case .websocket:
            if isStreaming { stopStream() } else { connectWebSocket() }
        }
    }

    func sendHTTP() {
        guard let prepared = prepareActive() else { return }
        stopActive()
        errorMessage = nil
        response = nil
        streamItems = []
        isSending = true
        let startedRequest = request
        requestTask = Task { @MainActor [weak self] in
            do {
                let received = try await APIDebugNetworkService.sendHTTP(prepared)
                try Task.checkCancellation()
                guard let self else { return }
                self.response = received
                self.isSending = false
                self.requestTask = nil
                self.recordHistory(request: startedRequest, statusCode: received.statusCode,
                                   durationMs: received.durationMs, error: nil)
            } catch is CancellationError {
                self?.finishHTTPSend()
            } catch {
                if Task.isCancelled || (error as? URLError)?.code == .cancelled {
                    self?.finishHTTPSend()
                    return
                }
                guard let self else { return }
                self.finishHTTPSend()
                self.errorMessage = error.localizedDescription
                self.recordHistory(request: startedRequest, statusCode: nil,
                                   durationMs: nil, error: error.localizedDescription)
            }
        }
    }

    private func finishHTTPSend() {
        isSending = false
        requestTask = nil
    }

    /// Blocking HTTP send used by the automation bridge (the UI uses `sendHTTP`).
    func performHTTPAwait() async -> APIDebugResponse? {
        guard let prepared = prepareActive() else { return nil }
        stopActive()
        errorMessage = nil
        response = nil
        streamItems = []
        isSending = true
        let startedRequest = request
        do {
            let received = try await APIDebugNetworkService.sendHTTP(prepared)
            isSending = false
            response = received
            recordHistory(request: startedRequest, statusCode: received.statusCode,
                          durationMs: received.durationMs, error: nil)
            return received
        } catch {
            isSending = false
            if (error as? URLError)?.code == .cancelled { return nil }
            errorMessage = error.localizedDescription
            recordHistory(request: startedRequest, statusCode: nil,
                          durationMs: nil, error: error.localizedDescription)
            return nil
        }
    }

    func cancelHTTP() {
        guard isSending else { return }
        requestTask?.cancel()
        requestTask = nil
        isSending = false
    }

    func startSSE() {
        guard let prepared = prepareActive() else { return }
        stopActive()
        errorMessage = nil
        response = nil
        streamItems = []
        isStreaming = true
        streamConnected = false
        let generation = UUID()
        streamGeneration = generation
        let startedRequest = request
        streamTask = Task { @MainActor [weak self] in
            do {
                try await APIDebugNetworkService.streamSSE(
                    prepared,
                    onOpen: { [weak self] open in
                        guard let self, self.streamGeneration == generation else { return }
                        self.response = open
                        self.streamConnected = true
                    },
                    onEvent: { [weak self] event in
                        guard let self, self.streamGeneration == generation else { return }
                        self.appendStream(.received, APIDebugCore.formattedSSEEvent(event))
                    })
                guard let self, self.streamGeneration == generation else { return }
                self.appendStream(.closed, String(localized: "Stream closed"))
                self.isStreaming = false
                self.streamConnected = false
                self.streamTask = nil
                self.recordHistory(request: startedRequest, statusCode: self.response?.statusCode,
                                   durationMs: nil, error: nil)
            } catch is CancellationError {
                self?.finishHTTPSend()
            } catch {
                if Task.isCancelled || (error as? URLError)?.code == .cancelled {
                    self?.finishHTTPSend()
                    return
                }
                guard let self, self.streamGeneration == generation else { return }
                self.appendStream(.error, error.localizedDescription)
                self.errorMessage = error.localizedDescription
                self.isStreaming = false
                self.streamConnected = false
                self.streamTask = nil
                self.recordHistory(request: startedRequest, statusCode: self.response?.statusCode,
                                   durationMs: nil, error: error.localizedDescription)
            }
        }
    }

    func connectWebSocket() {
        guard let prepared = prepareActive() else { return }
        stopActive()
        errorMessage = nil
        response = nil
        streamItems = []
        isStreaming = true
        streamConnected = false
        let generation = UUID()
        streamGeneration = generation
        let startedRequest = request
        let client = APIDebugWebSocketClient(prepared: prepared) { [weak self] event in
            guard let self, self.streamGeneration == generation else { return }
            switch event {
            case .connected:
                self.streamConnected = true
                self.appendStream(.info, String(localized: "Connected"))
            case .sent(let text):
                self.appendStream(.sent, text)
            case .received(let text):
                self.appendStream(.received, text)
            case .failed(let message):
                self.appendStream(.error, message)
                self.errorMessage = message
            case .closed:
                if self.isStreaming {
                    self.appendStream(.closed, String(localized: "Connection closed"))
                }
                self.isStreaming = false
                self.streamConnected = false
                self.wsClient = nil
                self.streamTask = nil
                self.recordHistory(request: startedRequest, statusCode: nil,
                                   durationMs: nil, error: self.errorMessage)
            }
        }
        wsClient = client
        client.connect()
    }

    func sendWebSocketMessage(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard let wsClient else {
            errorMessage = String(localized: "Connect a WebSocket before sending a message.")
            return
        }
        wsClient.send(trimmed)
    }

    func stopStream() {
        stopActive(appendClosed: true)
    }

    private func stopActive(appendClosed: Bool = false) {
        streamGeneration = UUID()
        requestTask?.cancel()
        requestTask = nil
        isSending = false
        if isStreaming, appendClosed {
            appendStream(.closed, String(localized: "Stopped"))
        }
        streamTask?.cancel()
        streamTask = nil
        wsClient?.disconnect()
        wsClient = nil
        isStreaming = false
        streamConnected = false
    }

    private func appendStream(_ kind: APIDebugStreamKind, _ text: String) {
        streamItems.append(APIDebugStreamItem(kind: kind, text: text))
        if streamItems.count > 800 {
            streamItems.removeFirst(streamItems.count - 800)
        }
    }

    // MARK: - History

    private func historySnapshot(_ source: APIDebugRequest) -> APIDebugRequest {
        var copy = source
        if copy.bodyText.utf8.count > Self.maxHistoryBodyBytes {
            copy.bodyText = String(copy.bodyText.prefix(Self.maxHistoryBodyBytes))
        }
        copy.headers = Array(copy.headers.prefix(60))
        copy.formFields = Array(copy.formFields.prefix(60))
        return copy
    }

    private func recordHistory(request source: APIDebugRequest, statusCode: Int?,
                               durationMs: Double?, error: String?) {
        let entry = APIDebugHistoryEntry(
            request: historySnapshot(source), statusCode: statusCode,
            durationMs: durationMs, errorMessage: error)
        history.insert(entry, at: 0)
        if history.count > Self.maxHistory { history = Array(history.prefix(Self.maxHistory)) }
        persistHistory()
    }

    func loadHistory(_ entry: APIDebugHistoryEntry) {
        stopActive()
        request = entry.request
        selectedSavedID = nil
        response = nil
        streamItems = []
        errorMessage = nil
        aiError = nil
    }

    func clearHistory() {
        history = []
        persistHistory()
    }

    // MARK: - Environments

    @discardableResult
    func addEnvironment() -> UUID {
        let env = APIDebugEnvironment(name: String(localized: "New Environment"))
        environments.append(env)
        if environments.count > Self.maxEnvironments {
            environments = Array(environments.prefix(Self.maxEnvironments))
        }
        activeEnvironmentID = env.id
        persistEnvironments()
        persistActiveEnvironment()
        return env.id
    }

    func deleteEnvironment(_ id: UUID) {
        environments.removeAll { $0.id == id }
        if activeEnvironmentID == id {
            activeEnvironmentID = environments.first?.id
            persistActiveEnvironment()
        }
        persistEnvironments()
    }

    func renameEnvironment(_ id: UUID, name: String) {
        guard let index = environments.firstIndex(where: { $0.id == id }) else { return }
        environments[index].name = name
        environments[index].updatedAt = Date()
        persistEnvironments()
    }

    func addEnvironmentVariable(environmentID: UUID) {
        guard let index = environments.firstIndex(where: { $0.id == environmentID }) else { return }
        environments[index].variables.append(APIDebugKeyValue())
        environments[index].updatedAt = Date()
        persistEnvironments()
    }

    func removeEnvironmentVariable(environmentID: UUID, variableID: UUID) {
        guard let index = environments.firstIndex(where: { $0.id == environmentID }) else { return }
        environments[index].variables.removeAll { $0.id == variableID }
        environments[index].updatedAt = Date()
        persistEnvironments()
    }

    func setEnvironmentVariable(environmentID: UUID, variableID: UUID,
                                name: String? = nil, value: String? = nil,
                                enabled: Bool? = nil) {
        guard let envIndex = environments.firstIndex(where: { $0.id == environmentID }),
              let varIndex = environments[envIndex].variables.firstIndex(where: { $0.id == variableID }) else { return }
        if let name { environments[envIndex].variables[varIndex].name = name }
        if let value { environments[envIndex].variables[varIndex].value = value }
        if let enabled { environments[envIndex].variables[varIndex].enabled = enabled }
        environments[envIndex].updatedAt = Date()
        persistEnvironments()
    }

    // MARK: - AI

    func generateWithAI() {
        let prompt = aiPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else {
            aiError = String(localized: "Describe the request you want to generate.")
            return
        }
        aiTask?.cancel()
        aiBusy = true
        aiError = nil
        aiOutput = ""
        aiTask = Task { @MainActor [weak self] in
            do {
                let generated = try await APIDebugAIService.generateRequest(prompt: prompt)
                try Task.checkCancellation()
                guard let self else { return }
                self.aiBusy = false
                self.aiTask = nil
                self.replaceRequest(generated)
                self.aiOutput = String(localized: "Request applied to the editor.")
            } catch is CancellationError {
                self?.finishAI()
            } catch {
                guard let self else { return }
                self.finishAI()
                if (error as? URLError)?.code == .cancelled { return }
                self.aiError = error.localizedDescription
            }
        }
    }

    func explainWithAI() {
        aiTask?.cancel()
        aiBusy = true
        aiError = nil
        aiOutput = ""
        let currentRequest = request
        let currentResponse = response
        let currentItems = streamItems
        aiTask = Task { @MainActor [weak self] in
            do {
                _ = try await APIDebugAIService.explainResponse(
                    request: currentRequest, response: currentResponse,
                    streamItems: currentItems) { [weak self] output in
                    self?.aiOutput = output
                }
                try Task.checkCancellation()
                self?.finishAI()
            } catch is CancellationError {
                self?.finishAI()
            } catch {
                guard let self else { return }
                self.finishAI()
                if (error as? URLError)?.code == .cancelled { return }
                self.aiError = error.localizedDescription
            }
        }
    }

    func cancelAI() {
        guard aiBusy else { return }
        aiTask?.cancel()
        aiTask = nil
        aiBusy = false
    }

    private func finishAI() {
        aiBusy = false
        aiTask = nil
    }
}
