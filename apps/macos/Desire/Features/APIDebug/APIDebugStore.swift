import Combine
import Foundation

/// API Debugger state + business logic. Multi-tab local API workbench:
/// per-tab drafts/responses/streams, collections/history/environments and AI
/// helpers. Everything is local-only; no sync domain or external calls until
/// the user explicitly sends a request.
@MainActor
final class APIDebugStore: ObservableObject {
    static let shared = APIDebugStore()

    static let savedKey = "apiDebug.savedRequests"
    static let historyKey = "apiDebug.history"
    static let environmentsKey = "apiDebug.environments"
    static let activeEnvironmentKey = "apiDebug.activeEnvironmentID"
    static let workspaceKey = "apiDebug.workspace"
    static let maxSaved = 200
    static let maxHistory = 100
    static let maxEnvironments = 30
    static let maxTabs = 12
    static let maxHistoryBodyBytes = 64 * 1024

    @Published private(set) var tabs: [APIDebugWorkspaceTab] = []
    @Published private(set) var activeTabID: UUID = UUID()
    @Published private(set) var savedRequests: [APIDebugSavedRequest] = []
    @Published private(set) var history: [APIDebugHistoryEntry] = []
    @Published private(set) var environments: [APIDebugEnvironment] = []
    @Published var activeEnvironmentID: UUID?
    @Published var aiPrompt = ""
    @Published private(set) var aiOutput = ""
    @Published private(set) var aiBusy = false
    @Published var aiError: String?

    private var httpTasks: [UUID: Task<APIDebugResponse?, Never>] = [:]
    private var httpGenerations: [UUID: UUID] = [:]
    private var streamTasks: [UUID: Task<Void, Never>] = [:]
    private var streamGenerations: [UUID: UUID] = [:]
    private var wsClients: [UUID: APIDebugWebSocketClient] = [:]
    private var responseFormatTasks: [UUID: Task<Void, Never>] = [:]
    private var responseFormatGenerations: [UUID: UUID] = [:]
    private var workspacePersistTask: Task<Void, Never>?
    private var aiTask: Task<Void, Never>?

    private init() {
        load()
    }

    // MARK: - Active tab facade (bridge & existing call sites)

    private var activeIndex: Int {
        tabs.firstIndex(where: { $0.id == activeTabID }) ?? tabs.startIndex
    }

    var activeTab: APIDebugWorkspaceTab {
        tabs[activeIndex]
    }

    var request: APIDebugRequest {
        get { activeTab.request }
        set { replaceRequest(newValue, clearSaved: false) }
    }

    var response: APIDebugResponse? { activeTab.response }
    var formattedResponseBody: String? { activeTab.formattedResponseBody }
    var streamItems: [APIDebugStreamItem] { activeTab.streamItems }
    var isStreaming: Bool { activeTab.isStreaming }
    var streamConnected: Bool { activeTab.streamConnected }
    var isSending: Bool { activeTab.isSending }

    var errorMessage: String? {
        get { activeTab.errorMessage }
        set { mutateTab(id: activeTabID) { $0.errorMessage = newValue } }
    }

    var selectedSavedID: UUID? {
        get { activeTab.savedID }
        set { mutateTab(id: activeTabID) { $0.savedID = newValue } }
    }

    var activeEnvironment: APIDebugEnvironment? {
        guard let activeEnvironmentID else { return nil }
        return environments.first { $0.id == activeEnvironmentID }
    }

    private func mutateTab(id: UUID, _ body: (inout APIDebugWorkspaceTab) -> Void) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        var copy = tabs
        body(&copy[index])
        tabs = copy
        scheduleWorkspacePersist()
    }

    private func mutateActiveTab(_ body: (inout APIDebugWorkspaceTab) -> Void) {
        mutateTab(id: activeTabID, body)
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
        if let data = AppPrefs.defaults.data(forKey: Self.workspaceKey),
           let snapshot = try? decoder.decode(APIDebugWorkspaceSnapshot.self, from: data),
           let restored = APIDebugWorkspaceCore.restore(
               snapshot, validSavedIDs: Set(savedRequests.map(\.id)), maxTabs: Self.maxTabs) {
            tabs = restored.tabs
            activeTabID = restored.activeTabID
            return
        }
        let initial = APIDebugWorkspaceTab()
        tabs = [initial]
        activeTabID = initial.id
    }

    private func scheduleWorkspacePersist() {
        workspacePersistTask?.cancel()
        workspacePersistTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self else { return }
            self.workspacePersistTask = nil
            self.persistWorkspaceNow()
        }
    }

    private func persistWorkspaceNow() {
        let snapshot = APIDebugWorkspaceCore.snapshot(tabs: tabs, activeTabID: activeTabID,
                                                      maxTabs: Self.maxTabs)
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        AppPrefs.defaults.set(data, forKey: Self.workspaceKey)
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

    func setActiveEnvironment(_ id: UUID?) {
        activeEnvironmentID = id
        persistActiveEnvironment()
    }

    func isDirty(_ tabID: UUID) -> Bool {
        guard let tab = tabs.first(where: { $0.id == tabID }) else { return false }
        if tab.savedID == nil { return !isPristine(tab) }
        guard let baseline = tab.baselineRequest else { return true }
        return tab.request != baseline
    }

    // MARK: - Tabs / drafts

    private func defaultSection(for request: APIDebugRequest) -> APIDebugRequestSection {
        if request.protocolKind == .websocket { return .headers }
        if request.bodyMode != .none { return .body }
        if !APIDebugInspectCore.queryPairs(from: request.url).isEmpty { return .params }
        return .headers
    }

    private func isPristine(_ tab: APIDebugWorkspaceTab) -> Bool {
        tab.request == APIDebugRequest() && tab.response == nil && tab.streamItems.isEmpty
            && tab.savedID == nil && tab.errorMessage == nil
    }

    func newRequest() {
        if isPristine(activeTab), activeTab.savedID == nil {
            stopTransport(for: activeTabID, appendClosed: false)
            mutateActiveTab { tab in
                let blank = APIDebugRequest()
                tab.request = blank
                tab.baselineRequest = nil
                tab.response = nil
                tab.formattedResponseBody = nil
                tab.streamItems = []
                tab.errorMessage = nil
                tab.requestSection = .params
            }
            return
        }
        if tabs.count >= Self.maxTabs {
            if let index = tabs.firstIndex(where: { $0.id != activeTabID && $0.savedID == nil && !$0.isSending && !$0.isStreaming }) {
                stopTransport(for: tabs[index].id, appendClosed: false)
                tabs.remove(at: index)
            } else if let index = tabs.firstIndex(where: { $0.id != activeTabID }) {
                stopTransport(for: tabs[index].id, appendClosed: false)
                tabs.remove(at: index)
            }
        }
        let tab = APIDebugWorkspaceTab()
        tabs.append(tab)
        activeTabID = tab.id
        scheduleWorkspacePersist()
    }

    func selectTab(_ id: UUID) {
        guard tabs.contains(where: { $0.id == id }) else { return }
        activeTabID = id
        scheduleWorkspacePersist()
    }

    func duplicateTab(_ id: UUID) {
        guard let source = tabs.first(where: { $0.id == id }) else { return }
        if tabs.count >= Self.maxTabs {
            guard let index = tabs.firstIndex(where: {
                $0.id != activeTabID && $0.id != id && $0.savedID == nil
                    && !$0.isSending && !$0.isStreaming
            }) else { return }
            stopTransport(for: tabs[index].id, appendClosed: false)
            tabs.remove(at: index)
        }
        var duplicatedRequest = source.request
        duplicatedRequest.id = UUID()
        var copy = APIDebugWorkspaceTab(request: duplicatedRequest, savedID: nil,
                                        baselineRequest: nil, createdAt: Date())
        copy.requestSection = source.requestSection
        copy.responseSection = source.responseSection
        copy.bodyViewMode = source.bodyViewMode
        tabs.append(copy)
        activeTabID = copy.id
        scheduleWorkspacePersist()
    }

    func closeOtherTabs(keeping id: UUID) {
        guard let keep = tabs.first(where: { $0.id == id }) else { return }
        for tab in tabs where tab.id != id {
            stopTransport(for: tab.id, appendClosed: false)
        }
        tabs = [keep]
        activeTabID = id
        scheduleWorkspacePersist()
    }

    func closeTab(_ id: UUID) {
        guard tabs.count > 1, let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        stopTransport(for: id, appendClosed: false)
        tabs.remove(at: index)
        if activeTabID == id {
            activeTabID = tabs[min(index, tabs.count - 1)].id
        }
        scheduleWorkspacePersist()
    }

    func replaceRequest(_ new: APIDebugRequest, clearSaved: Bool = true) {
        let id = activeTabID
        stopTransport(for: id, appendClosed: false)
        cancelResponseFormatting(for: id)
        mutateTab(id: id) { tab in
            tab.request = new
            if clearSaved {
                tab.savedID = nil
                tab.baselineRequest = nil
            }
            tab.response = nil
            tab.formattedResponseBody = nil
            tab.streamItems = []
            tab.errorMessage = nil
            tab.requestSection = self.defaultSection(for: new)
        }
        aiError = nil
    }

    /// Apply an edit to the active tab's request. Changing protocol stops the
    /// active transport synchronously (same guard as the previous store).
    func mutateActiveRequest(_ transform: (inout APIDebugRequest) -> Void) {
        let id = activeTabID
        let oldProtocol = activeTab.request.protocolKind
        var updated = activeTab.request
        transform(&updated)
        if oldProtocol != updated.protocolKind {
            stopTransport(for: id, appendClosed: false)
        }
        mutateTab(id: id) { tab in
            tab.request = updated
            if oldProtocol != updated.protocolKind {
                if updated.protocolKind == .websocket {
                    tab.requestSection = .headers
                } else if tab.requestSection == .body && updated.protocolKind == .websocket {
                    tab.requestSection = .params
                }
            }
        }
    }

    func setRequestSection(_ section: APIDebugRequestSection) {
        mutateActiveTab { $0.requestSection = section }
    }

    func setResponseSection(_ section: APIDebugResponseSection) {
        mutateActiveTab { $0.responseSection = section }
    }

    func setBodyViewMode(_ mode: APIDebugBodyViewMode) {
        mutateActiveTab { $0.bodyViewMode = mode }
    }

    @discardableResult
    func saveCurrent(name: String? = nil, folder: String? = nil,
                     replaceFolder: Bool = false) -> APIDebugSavedRequest {
        let trimmed = (name ?? request.name).trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? String(localized: "Untitled Request") : trimmed
        let normalizedFolder: String? = {
            guard let folder else { return nil }
            let value = folder.trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : value
        }()
        var requestCopy = activeTab.request
        requestCopy.name = finalName
        let now = Date()
        let existingID = activeTab.savedID
        let entry: APIDebugSavedRequest
        if let existingID, let index = savedRequests.firstIndex(where: { $0.id == existingID }) {
            let mergedFolder = replaceFolder ? normalizedFolder : (normalizedFolder ?? savedRequests[index].folder)
            savedRequests[index].name = finalName
            savedRequests[index].request = requestCopy
            savedRequests[index].updatedAt = now
            savedRequests[index].folder = mergedFolder
            entry = savedRequests[index]
        } else {
            let created = APIDebugSavedRequest(name: finalName, request: requestCopy,
                                               updatedAt: now, folder: normalizedFolder)
            savedRequests.insert(created, at: 0)
            if savedRequests.count > Self.maxSaved {
                savedRequests = Array(savedRequests.prefix(Self.maxSaved))
            }
            entry = created
        }
        mutateTab(id: activeTabID) { tab in
            tab.request.name = finalName
            tab.savedID = entry.id
            tab.baselineRequest = requestCopy
        }
        persistSaved()
        return entry
    }

    /// Open a saved request in a tab (reuse an existing matching tab first).
    func loadSaved(_ entry: APIDebugSavedRequest) {
        if let existing = tabs.first(where: { $0.savedID == entry.id }) {
            if isPristine(existing) && existing.id != activeTabID {
                stopTransport(for: existing.id, appendClosed: false)
                mutateTab(id: existing.id) { tab in
                    tab.request = entry.request
                    tab.savedID = entry.id
                    tab.baselineRequest = entry.request
                    tab.response = nil
                    tab.formattedResponseBody = nil
                    tab.streamItems = []
                    tab.errorMessage = nil
                    tab.requestSection = self.defaultSection(for: entry.request)
                }
            }
            activeTabID = existing.id
            scheduleWorkspacePersist()
            return
        }
        let destinationID: UUID
        if isPristine(activeTab) {
            destinationID = activeTabID
        } else {
            if tabs.count >= Self.maxTabs {
                if let index = tabs.firstIndex(where: { $0.id != activeTabID && $0.savedID == nil && !$0.isSending && !$0.isStreaming }) {
                    stopTransport(for: tabs[index].id, appendClosed: false)
                    tabs.remove(at: index)
                }
            }
            let new = APIDebugWorkspaceTab()
            tabs.append(new)
            destinationID = new.id
        }
        stopTransport(for: destinationID, appendClosed: false)
        cancelResponseFormatting(for: destinationID)
        mutateTab(id: destinationID) { tab in
            tab.request = entry.request
            tab.savedID = entry.id
            tab.baselineRequest = entry.request
            tab.response = nil
            tab.formattedResponseBody = nil
            tab.streamItems = []
            tab.errorMessage = nil
            tab.requestSection = self.defaultSection(for: entry.request)
        }
        activeTabID = destinationID
        scheduleWorkspacePersist()
    }

    func deleteSaved(_ id: UUID) {
        savedRequests.removeAll { $0.id == id }
        var copy = tabs
        for index in copy.indices where copy[index].savedID == id {
            copy[index].savedID = nil
            copy[index].baselineRequest = nil
        }
        tabs = copy
        persistSaved()
        scheduleWorkspacePersist()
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
        mutateActiveRequest { $0.bodyText = pretty }
        errorMessage = nil
    }

    // MARK: - Key/value editing

    func addHeader() { mutateActiveRequest { $0.headers.append(APIDebugKeyValue()) } }
    func removeHeader(_ id: UUID) { mutateActiveRequest { $0.headers.removeAll { $0.id == id } } }
    func setHeader(id: UUID, name: String? = nil, value: String? = nil, enabled: Bool? = nil) {
        mutateActiveRequest { request in
            guard let index = request.headers.firstIndex(where: { $0.id == id }) else { return }
            if let name { request.headers[index].name = name }
            if let value { request.headers[index].value = value }
            if let enabled { request.headers[index].enabled = enabled }
        }
    }

    func addFormField() { mutateActiveRequest { $0.formFields.append(APIDebugKeyValue()) } }
    func removeFormField(_ id: UUID) { mutateActiveRequest { $0.formFields.removeAll { $0.id == id } } }
    func setFormField(id: UUID, name: String? = nil, value: String? = nil, enabled: Bool? = nil) {
        mutateActiveRequest { request in
            guard let index = request.formFields.firstIndex(where: { $0.id == id }) else { return }
            if let name { request.formFields[index].name = name }
            if let value { request.formFields[index].value = value }
            if let enabled { request.formFields[index].enabled = enabled }
        }
    }

    func addAssertion() {
        mutateActiveRequest { request in
            request.assertions.append(APIDebugAssertion(expected: "200"))
        }
    }

    func removeAssertion(_ id: UUID) {
        mutateActiveRequest { $0.assertions.removeAll { $0.id == id } }
    }

    func updateAssertion(_ id: UUID, _ transform: (inout APIDebugAssertion) -> Void) {
        mutateActiveRequest { request in
            guard let index = request.assertions.firstIndex(where: { $0.id == id }) else { return }
            transform(&request.assertions[index])
        }
    }

    // MARK: - Transport lifecycle

    private func prepareActive(for tabID: UUID) -> APIDebugPreparedRequest? {
        guard let tab = tabs.first(where: { $0.id == tabID }) else { return nil }
        switch APIDebugCore.prepare(tab.request, environment: activeEnvironment) {
        case .success(let prepared):
            return prepared
        case .failure(let failure):
            mutateTab(id: tabID) { $0.errorMessage = failure.message }
            return nil
        }
    }

    private func cancelResponseFormatting(for tabID: UUID) {
        responseFormatTasks[tabID]?.cancel()
        responseFormatTasks[tabID] = nil
        responseFormatGenerations[tabID] = UUID()
    }

    private func scheduleResponseFormatting(for tabID: UUID, response: APIDebugResponse?) {
        cancelResponseFormatting(for: tabID)
        guard let response, !response.isBinary, !response.truncated else { return }
        let generation = UUID()
        responseFormatGenerations[tabID] = generation
        let text = response.bodyText
        let worker = Task.detached(priority: .utility) {
            guard !Task.isCancelled else { return String?.none }
            return APIDebugCore.prettyJSON(text)
        }
        let task = Task { @MainActor [weak self] in
            let pretty = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard !Task.isCancelled, let self,
                  self.responseFormatGenerations[tabID] == generation else { return }
            self.mutateTab(id: tabID) { $0.formattedResponseBody = pretty }
            self.responseFormatTasks[tabID] = nil
        }
        responseFormatTasks[tabID] = task
    }

    private func stopTransport(for tabID: UUID, appendClosed: Bool) {
        httpGenerations[tabID] = UUID()
        httpTasks[tabID]?.cancel()
        httpTasks[tabID] = nil
        streamGenerations[tabID] = UUID()
        streamTasks[tabID]?.cancel()
        streamTasks[tabID] = nil
        wsClients[tabID]?.disconnect()
        wsClients[tabID] = nil
        mutateTab(id: tabID) { tab in
            if appendClosed, tab.isStreaming {
                tab.streamItems.append(APIDebugStreamItem(kind: .closed, text: String(localized: "Stopped")))
            }
            tab.isStreaming = false
            tab.streamConnected = false
            tab.isSending = false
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
        _ = beginHTTPSend(tabID: activeTabID)
    }

    /// UI and bridge share the same owned, cancellable per-tab request task.
    private func beginHTTPSend(tabID: UUID) -> Task<APIDebugResponse?, Never>? {
        guard let prepared = prepareActive(for: tabID),
              let startedTab = tabs.first(where: { $0.id == tabID }) else { return nil }
        let startedRequest = startedTab.request
        stopTransport(for: tabID, appendClosed: false)
        cancelResponseFormatting(for: tabID)
        mutateTab(id: tabID) { tab in
            tab.errorMessage = nil
            tab.response = nil
            tab.formattedResponseBody = nil
            tab.streamItems = []
            tab.isSending = true
        }
        let generation = UUID()
        httpGenerations[tabID] = generation
        let task = Task<APIDebugResponse?, Never> { @MainActor [weak self] in
            do {
                let received = try await APIDebugNetworkService.sendHTTP(prepared)
                try Task.checkCancellation()
                guard let self, self.httpGenerations[tabID] == generation else { return nil }
                self.httpTasks[tabID] = nil
                self.mutateTab(id: tabID) { tab in
                    tab.response = received
                    tab.isSending = false
                }
                self.scheduleResponseFormatting(for: tabID, response: received)
                self.recordHistory(request: startedRequest, statusCode: received.statusCode,
                                   durationMs: received.durationMs, error: nil)
                return received
            } catch {
                guard let self, self.httpGenerations[tabID] == generation else { return nil }
                self.httpTasks[tabID] = nil
                self.mutateTab(id: tabID) { $0.isSending = false }
                if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                    return nil
                }
                self.mutateTab(id: tabID) { $0.errorMessage = error.localizedDescription }
                self.recordHistory(request: startedRequest, statusCode: nil,
                                   durationMs: nil, error: error.localizedDescription)
                return nil
            }
        }
        httpTasks[tabID] = task
        return task
    }

    /// Await the active tab's owned task instead of doing a second, uncancellable transport.
    func performHTTPAwait() async -> APIDebugResponse? {
        let tabID = activeTabID
        guard let task = beginHTTPSend(tabID: tabID) else { return nil }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    func cancelHTTP() {
        let tabID = activeTabID
        httpGenerations[tabID] = UUID()
        httpTasks[tabID]?.cancel()
        httpTasks[tabID] = nil
        mutateTab(id: tabID) { $0.isSending = false }
    }

    func startSSE() {
        let tabID = activeTabID
        guard let prepared = prepareActive(for: tabID),
              let startedTab = tabs.first(where: { $0.id == tabID }) else { return }
        let startedRequest = startedTab.request
        stopTransport(for: tabID, appendClosed: false)
        cancelResponseFormatting(for: tabID)
        mutateTab(id: tabID) { tab in
            tab.errorMessage = nil
            tab.response = nil
            tab.formattedResponseBody = nil
            tab.streamItems = []
            tab.isStreaming = true
            tab.streamConnected = false
        }
        let generation = UUID()
        streamGenerations[tabID] = generation
        streamTasks[tabID] = Task { @MainActor [weak self] in
            do {
                try await APIDebugNetworkService.streamSSE(
                    prepared,
                    onOpen: { [weak self] open in
                        guard let self, self.streamGenerations[tabID] == generation else { return }
                        self.mutateTab(id: tabID) { tab in
                            tab.response = open
                            tab.streamConnected = true
                        }
                    },
                    onEvent: { [weak self] event in
                        guard let self, self.streamGenerations[tabID] == generation else { return }
                        self.appendStream(tabID: tabID, .received, APIDebugCore.formattedSSEEvent(event))
                    })
                guard let self, self.streamGenerations[tabID] == generation else { return }
                self.streamTasks[tabID] = nil
                self.appendStream(tabID: tabID, .closed, String(localized: "Stream closed"))
                self.mutateTab(id: tabID) { tab in
                    tab.isStreaming = false
                    tab.streamConnected = false
                }
                self.recordHistory(request: startedRequest, statusCode: self.tabs.first(where: { $0.id == tabID })?.response?.statusCode,
                                   durationMs: nil, error: nil)
            } catch {
                guard let self, self.streamGenerations[tabID] == generation else { return }
                self.streamTasks[tabID] = nil
                if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                    self.mutateTab(id: tabID) { tab in
                        tab.isStreaming = false
                        tab.streamConnected = false
                    }
                    return
                }
                self.appendStream(tabID: tabID, .error, error.localizedDescription)
                self.mutateTab(id: tabID) { tab in
                    tab.errorMessage = error.localizedDescription
                    tab.isStreaming = false
                    tab.streamConnected = false
                }
                self.recordHistory(request: startedRequest, statusCode: self.tabs.first(where: { $0.id == tabID })?.response?.statusCode,
                                   durationMs: nil, error: error.localizedDescription)
            }
        }
    }

    func connectWebSocket() {
        let tabID = activeTabID
        guard let prepared = prepareActive(for: tabID),
              let startedTab = tabs.first(where: { $0.id == tabID }) else { return }
        let startedRequest = startedTab.request
        stopTransport(for: tabID, appendClosed: false)
        cancelResponseFormatting(for: tabID)
        mutateTab(id: tabID) { tab in
            tab.errorMessage = nil
            tab.response = nil
            tab.formattedResponseBody = nil
            tab.streamItems = []
            tab.isStreaming = true
            tab.streamConnected = false
        }
        let generation = UUID()
        streamGenerations[tabID] = generation
        let client = APIDebugWebSocketClient(prepared: prepared) { [weak self] event in
            guard let self, self.streamGenerations[tabID] == generation else { return }
            switch event {
            case .connected:
                self.mutateTab(id: tabID) { tab in
                    tab.streamConnected = true
                    tab.streamItems.append(APIDebugStreamItem(kind: .info, text: String(localized: "Connected")))
                }
            case .sent(let text):
                self.appendStream(tabID: tabID, .sent, text)
            case .received(let text):
                self.appendStream(tabID: tabID, .received, text)
            case .failed(let message):
                self.appendStream(tabID: tabID, .error, message)
                self.mutateTab(id: tabID) { $0.errorMessage = message }
            case .closed:
                let wasStreaming = self.tabs.first(where: { $0.id == tabID })?.isStreaming ?? false
                if wasStreaming {
                    self.appendStream(tabID: tabID, .closed, String(localized: "Connection closed"))
                }
                self.mutateTab(id: tabID) { tab in
                    tab.isStreaming = false
                    tab.streamConnected = false
                }
                self.wsClients[tabID] = nil
                self.streamTasks[tabID] = nil
                let message = self.tabs.first(where: { $0.id == tabID })?.errorMessage
                self.recordHistory(request: startedRequest, statusCode: nil,
                                   durationMs: nil, error: message)
            }
        }
        wsClients[tabID] = client
        client.connect()
    }

    func sendWebSocketMessage(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard let client = wsClients[activeTabID] else {
            errorMessage = String(localized: "Connect a WebSocket before sending a message.")
            return
        }
        client.send(trimmed)
    }

    func stopStream() {
        stopTransport(for: activeTabID, appendClosed: true)
    }

    private func appendStream(tabID: UUID, _ kind: APIDebugStreamKind, _ text: String) {
        mutateTab(id: tabID) { tab in
            tab.streamItems.append(APIDebugStreamItem(kind: kind, text: text))
            if tab.streamItems.count > 800 {
                tab.streamItems.removeFirst(tab.streamItems.count - 800)
            }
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
        copy.assertions = Array(copy.assertions.prefix(40))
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
        let destinationID: UUID
        if isPristine(activeTab) {
            destinationID = activeTabID
        } else {
            if tabs.count >= Self.maxTabs {
                if let index = tabs.firstIndex(where: { $0.id != activeTabID && $0.savedID == nil && !$0.isSending && !$0.isStreaming }) {
                    stopTransport(for: tabs[index].id, appendClosed: false)
                    tabs.remove(at: index)
                }
            }
            let new = APIDebugWorkspaceTab()
            tabs.append(new)
            destinationID = new.id
        }
        stopTransport(for: destinationID, appendClosed: false)
        cancelResponseFormatting(for: destinationID)
        mutateTab(id: destinationID) { tab in
            tab.request = entry.request
            tab.savedID = nil
            tab.baselineRequest = nil
            tab.response = nil
            tab.formattedResponseBody = nil
            tab.streamItems = []
            tab.errorMessage = nil
            tab.requestSection = self.defaultSection(for: entry.request)
        }
        activeTabID = destinationID
        scheduleWorkspacePersist()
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
