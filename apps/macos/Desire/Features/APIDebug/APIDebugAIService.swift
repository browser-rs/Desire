import Foundation

/// AI-assisted request generation and response explanation. Reuses the app's
/// active AI provider preference and streaming watchdog; no new provider config.
@MainActor
enum APIDebugAIService {
    enum Failure: LocalizedError {
        case noModel
        case emptyOutput

        var errorDescription: String? {
            switch self {
            case .noModel:
                return String(localized: "No AI model is configured. Configure a model provider in Settings → Agent to use AI assistance.")
            case .emptyOutput:
                return String(localized: "The AI returned an empty response.")
            }
        }
    }

    static func generateRequest(prompt: String) async throws -> APIDebugRequest {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw APIDebugFailure.invalidAIResponse }
        let pair = APIDebugAICore.requestMessages(prompt: trimmed)
        let output = try await stream(system: pair.system, user: pair.user) { _ in }
        switch APIDebugAICore.parseGeneratedRequest(output) {
        case .success(let request): return request
        case .failure(let failure): throw failure
        }
    }

    static func explainResponse(request: APIDebugRequest,
                                response: APIDebugResponse?,
                                streamItems: [APIDebugStreamItem],
                                onDelta: @escaping @MainActor (String) -> Void) async throws -> String {
        let pair = APIDebugAICore.responseMessages(
            request: request, response: response, streamItems: streamItems)
        return try await stream(system: pair.system, user: pair.user, onDelta: onDelta)
    }

    private static func stream(system: String, user: String,
                               onDelta: @escaping @MainActor (String) -> Void) async throws -> String {
        guard let prefs = AppState.live?.aiPreference else { throw Failure.noModel }
        let sidePrefs = prefs.bypassPreferences() ?? prefs
        let messages = [
            AgentMessage(role: .system, content: system),
            AgentMessage(role: .user, content: user),
        ]
        var output = ""
        for try await event in AgentStreamWatchdog.wrap(
            sidePrefs.provider.stream(messages: messages, tools: [], prefs: sidePrefs)) {
            try Task.checkCancellation()
            if case .text(let delta) = event {
                output += delta
                onDelta(output)
            }
        }
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw Failure.emptyOutput }
        return trimmed
    }
}
