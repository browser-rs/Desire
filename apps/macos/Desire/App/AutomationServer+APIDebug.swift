import AppKit
import Foundation
import SwiftUI

extension AutomationServer {
    // MARK: - Input mapping

    private static func apiDebugProtocol(_ raw: String?) -> APIDebugProtocol? {
        switch (raw ?? "http").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "http", "https": return .http
        case "sse": return .sse
        case "websocket", "ws", "wss": return .websocket
        default: return nil
        }
    }

    private static func apiDebugKeyValues(_ raw: Any?) -> [APIDebugKeyValue] {
        if let array = raw as? [[String: Any]] {
            return array.compactMap { item in
                let name = string(item, "name") ?? string(item, "key") ?? ""
                let value = string(item, "value") ?? ""
                guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                let enabled = (item["enabled"] as? Bool) ?? true
                return APIDebugKeyValue(name: name, value: value, enabled: enabled)
            }
        }
        if let dict = raw as? [String: Any] {
            return dict.keys.sorted().compactMap { key in
                guard let value = dict[key] as? String else { return nil }
                return APIDebugKeyValue(name: key, value: value)
            }
        }
        return []
    }

    private static func apiDebugAssertions(_ raw: Any?) -> [APIDebugAssertion] {
        guard let array = raw as? [[String: Any]] else { return [] }
        return array.prefix(40).compactMap { item in
            let targetRaw = (string(item, "target") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard let target = APIDebugAssertionTarget(rawValue: targetRaw) else { return nil }
            let comparisonRaw = (string(item, "comparison") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let comparison = APIDebugAssertionOperator(rawValue: comparisonRaw) ?? .equals
            let name = string(item, "name") ?? ""
            let expected = string(item, "expected") ?? ""
            let enabled = (item["enabled"] as? Bool) ?? true
            return APIDebugAssertion(enabled: enabled, target: target, name: name,
                                     comparison: comparison, expected: expected)
        }
    }

    private static func apiDebugRequestPayload(_ request: APIDebugRequest) -> [String: Any] {
        [
            "name": request.name,
            "protocol": request.protocolKind.rawValue,
            "method": request.method.rawValue,
            "url": request.url,
            "headers": request.headers.map { ["name": $0.name, "value": $0.value, "enabled": $0.enabled] },
            "bodyMode": request.bodyMode.rawValue,
            "body": request.bodyText,
            "formFields": request.formFields.map { ["name": $0.name, "value": $0.value, "enabled": $0.enabled] },
            "authType": request.authType.rawValue,
            "apiKeyLocation": request.apiKeyLocation.rawValue,
            "timeoutSeconds": request.timeoutSeconds,
            "assertions": request.assertions.map { item -> [String: Any] in
                ["id": item.id.uuidString, "enabled": item.enabled,
                 "target": item.target.rawValue, "name": item.name,
                 "comparison": item.comparison.rawValue, "expected": item.expected]
            },
        ]
    }

    private static func apiDebugRequestFromBody(_ body: [String: Any]) -> APIDebugRequest? {
        let request = APIDebugRequest()
        var out = request
        if let name = string(body, "name") { out.name = name }
        if let raw = string(body, "protocol") ?? string(body, "protocolKind") {
            guard let parsed = apiDebugProtocol(raw) else { return nil }
            out.protocolKind = parsed
        }
        if let raw = string(body, "method") {
            guard let parsed = APIDebugMethod(rawValue: raw.lowercased()) else { return nil }
            out.method = parsed
        }
        if let url = string(body, "url") { out.url = url }
        if body["headers"] != nil { out.headers = apiDebugKeyValues(body["headers"]) }
        if let raw = string(body, "bodyMode") {
            guard let parsed = APIDebugBodyMode(rawValue: raw.lowercased()) else { return nil }
            out.bodyMode = parsed
        }
        if let bodyText = string(body, "body") ?? string(body, "bodyText") { out.bodyText = bodyText }
        if body["formFields"] != nil { out.formFields = apiDebugKeyValues(body["formFields"]) }
        if let raw = string(body, "authType") {
            switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "none": out.authType = .none
            case "bearer": out.authType = .bearer
            case "basic": out.authType = .basic
            case "apikey", "api_key": out.authType = .apiKey
            default: return nil
            }
        }
        if let token = string(body, "authToken") { out.authToken = token }
        if let username = string(body, "authUsername") { out.authUsername = username }
        if let password = string(body, "authPassword") { out.authPassword = password }
        if let keyName = string(body, "apiKeyName") { out.apiKeyName = keyName }
        if let keyValue = string(body, "apiKeyValue") { out.apiKeyValue = keyValue }
        if let raw = string(body, "apiKeyLocation") {
            guard let parsed = APIDebugAPIKeyLocation(rawValue: raw.lowercased()) else { return nil }
            out.apiKeyLocation = parsed
        }
        if let timeout = body["timeoutSeconds"] as? Double {
            out.timeoutSeconds = timeout
        } else if let timeout = body["timeoutSeconds"] as? NSNumber {
            out.timeoutSeconds = timeout.doubleValue
        }
        if body["assertions"] != nil { out.assertions = apiDebugAssertions(body["assertions"]) }
        return out
    }

    private static func apiDebugResponsePayload(_ response: APIDebugResponse) -> [String: Any] {
        var out: [String: Any] = [
            "status": response.statusCode,
            "statusText": response.statusText,
            "headers": response.headers.map { ["name": $0.name, "value": $0.value] },
            "body": response.bodyText,
            "isBinary": response.isBinary,
            "truncated": response.truncated,
            "sizeBytes": response.sizeBytes,
            "durationMs": response.durationMs,
        ]
        if let timing = response.timing {
            var payload: [String: Any] = ["totalMs": timing.totalMs]
            if let dnsMs = timing.dnsMs { payload["dnsMs"] = dnsMs }
            if let connectMs = timing.connectMs { payload["connectMs"] = connectMs }
            if let tlsMs = timing.tlsMs { payload["tlsMs"] = tlsMs }
            if let ttfbMs = timing.ttfbMs { payload["ttfbMs"] = ttfbMs }
            if let downloadMs = timing.downloadMs { payload["downloadMs"] = downloadMs }
            out["timing"] = payload
        }
        return out
    }

    private static func apiDebugStatePayload() -> [String: Any] {
        let store = APIDebugStore.shared
        var out: [String: Any] = [
            "ok": true,
            "request": apiDebugRequestPayload(store.request),
            "isSending": store.isSending,
            "formattedResponseReady": store.formattedResponseBody != nil,
            "isStreaming": store.isStreaming,
            "streamConnected": store.streamConnected,
            "error": store.errorMessage ?? NSNull(),
            "streamItems": store.streamItems.map {
                ["kind": $0.kind.rawValue, "text": $0.text, "timestamp": $0.timestamp.timeIntervalSince1970]
            },
            "saved": store.savedRequests.map { entry -> [String: Any] in
                ["id": entry.id.uuidString, "name": entry.name, "method": entry.request.method.rawValue,
                 "protocol": entry.request.protocolKind.rawValue, "url": entry.request.url,
                 "folder": entry.folder ?? NSNull()]
            },
            "history": store.history.map { entry -> [String: Any] in
                var row: [String: Any] = [
                    "id": entry.id.uuidString,
                    "method": entry.request.method.rawValue,
                    "protocol": entry.request.protocolKind.rawValue,
                    "url": entry.request.url,
                    "timestamp": entry.timestamp.timeIntervalSince1970,
                ]
                if let status = entry.statusCode { row["status"] = status }
                if let duration = entry.durationMs { row["durationMs"] = duration }
                if let error = entry.errorMessage { row["error"] = error }
                return row
            },
            "environments": store.environments.map {
                ["id": $0.id.uuidString, "name": $0.name,
                 "variableCount": $0.variables.count]
            },
            "activeEnvironmentID": store.activeEnvironmentID?.uuidString ?? NSNull(),
            "selectedSavedID": store.selectedSavedID?.uuidString ?? NSNull(),
            "activeTabID": store.activeTabID.uuidString,
            "tabs": store.tabs.map { tab -> [String: Any] in
                var row: [String: Any] = [
                    "id": tab.id.uuidString,
                    "title": tab.request.name,
                    "method": tab.request.method.rawValue,
                    "protocol": tab.request.protocolKind.rawValue,
                    "url": tab.request.url,
                    "dirty": store.isDirty(tab.id),
                    "isSending": tab.isSending,
                    "isStreaming": tab.isStreaming,
                    "requestSection": tab.requestSection.rawValue,
                    "responseSection": tab.responseSection.rawValue,
                ]
                if let savedID = tab.savedID { row["savedID"] = savedID.uuidString }
                if let response = tab.response { row["status"] = response.statusCode }
                return row
            },
            "aiBusy": store.aiBusy,
            "aiError": store.aiError ?? NSNull(),
            "aiOutput": store.aiOutput,
        ]
        if let response = store.response {
            out["response"] = apiDebugResponsePayload(response)
        } else {
            out["response"] = NSNull()
        }
        return out
    }

    static func apiDebugSnapshot() async throws -> [String: Any] {
        let size = NSSize(width: 1440, height: 900)
        let host = NSHostingView(rootView: APIDebugView().appAccent(AppAccent.current)
            .frame(width: size.width, height: size.height))
        host.frame = NSRect(origin: .zero, size: size)
        host.appearance = NSApp.effectiveAppearance
        for _ in 0..<6 { host.layoutSubtreeIfNeeded(); try? await Task.sleep(for: .milliseconds(70)) }
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return ["error": "Error: bitmap-unavailable"] }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return ["error": "Error: png-unavailable"] }
        let path = AutomationOutput.path("api-debug-workspace.png")
        try png.write(to: URL(fileURLWithPath: path))
        return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh]
    }

    // MARK: - Handlers

    static func apiDebugState() -> [String: Any] {
        apiDebugStatePayload()
    }

    static func apiDebugSetRequest(_ body: [String: Any]) -> [String: Any] {
        guard let request = apiDebugRequestFromBody(body) else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        APIDebugStore.shared.replaceRequest(request)
        return ["ok": true, "request": apiDebugRequestPayload(request)]
    }

    static func apiDebugSend() async -> [String: Any] {
        let store = APIDebugStore.shared
        guard store.request.protocolKind == .http else {
            return ["ok": false, "code": "wrong-protocol",
                    "error": "Error: request protocol is not HTTP"]
        }
        let response = await store.performHTTPAwait()
        if let response {
            return ["ok": true, "response": apiDebugResponsePayload(response)]
        }
        return ["ok": false, "code": "request-failed",
                "error": "Error: \(store.errorMessage ?? "request failed")"]
    }

    static func apiDebugStartSSE() -> [String: Any] {
        let store = APIDebugStore.shared
        guard store.request.protocolKind == .sse else {
            return ["ok": false, "code": "wrong-protocol",
                    "error": "Error: request protocol is not SSE"]
        }
        _ = store.streamItems.count
        store.startSSE()
        if let error = store.errorMessage, store.streamItems.isEmpty, !store.isStreaming {
            return ["ok": false, "code": "request-failed", "error": "Error: \(error)"]
        }
        return ["ok": true]
    }

    static func apiDebugStop() -> [String: Any] {
        APIDebugStore.shared.stopStream()
        return ["ok": true]
    }

    static func apiDebugWSConnect() -> [String: Any] {
        let store = APIDebugStore.shared
        guard store.request.protocolKind == .websocket else {
            return ["ok": false, "code": "wrong-protocol",
                    "error": "Error: request protocol is not WebSocket"]
        }
        store.connectWebSocket()
        if let error = store.errorMessage, !store.isStreaming {
            return ["ok": false, "code": "request-failed", "error": "Error: \(error)"]
        }
        return ["ok": true]
    }

    static func apiDebugWSSend(_ body: [String: Any]) -> [String: Any] {
        let store = APIDebugStore.shared
        guard store.streamConnected else {
            return ["ok": false, "code": "not-connected", "error": "Error: WebSocket is not connected"]
        }
        guard let message = string(body, "message") ?? string(body, "text"), !message.isEmpty else {
            return ["ok": false, "code": "invalid-input", "error": "Error: missing message"]
        }
        store.sendWebSocketMessage(message)
        return ["ok": true]
    }

    static func apiDebugSave(_ body: [String: Any]) -> [String: Any] {
        let entry = APIDebugStore.shared.saveCurrent(name: string(body, "name"),
                                                     folder: string(body, "folder"))
        var out: [String: Any] = ["ok": true, "id": entry.id.uuidString, "name": entry.name]
        if let folder = entry.folder { out["folder"] = folder }
        return out
    }

    static func apiDebugDeleteSaved(_ body: [String: Any]) -> [String: Any] {
        guard let id = string(body, "id").flatMap(UUID.init(uuidString:)) else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        APIDebugStore.shared.deleteSaved(id)
        return ["ok": true]
    }

    static func apiDebugClearHistory() -> [String: Any] {
        APIDebugStore.shared.clearHistory()
        return ["ok": true]
    }

    static func apiDebugEnvironment(_ body: [String: Any]) -> [String: Any] {
        let store = APIDebugStore.shared
        let name = (string(body, "name") ?? "Automation").trimmingCharacters(in: .whitespacesAndNewlines)
        let variables = apiDebugKeyValues(body["variables"])
        if let existing = store.environments.first(where: { $0.name == name }) {
            store.setActiveEnvironment(existing.id)
            // Replace the variable list through the public edit API.
            for variable in existing.variables {
                store.removeEnvironmentVariable(environmentID: existing.id, variableID: variable.id)
            }
            for variable in variables {
                store.addEnvironmentVariable(environmentID: existing.id)
                if let added = store.environments.first(where: { $0.id == existing.id })?
                    .variables.last {
                    store.setEnvironmentVariable(environmentID: existing.id, variableID: added.id,
                                                 name: variable.name, value: variable.value,
                                                 enabled: variable.enabled)
                }
            }
            return ["ok": true, "id": existing.id.uuidString]
        }
        let id = store.addEnvironment()
        store.renameEnvironment(id, name: name.isEmpty ? "Automation" : name)
        for variable in variables {
            store.addEnvironmentVariable(environmentID: id)
            if let added = store.environments.first(where: { $0.id == id })?.variables.last {
                store.setEnvironmentVariable(environmentID: id, variableID: added.id,
                                             name: variable.name, value: variable.value,
                                             enabled: variable.enabled)
            }
        }
        return ["ok": true, "id": id.uuidString]
    }

    static func apiDebugAIGenerate(_ body: [String: Any]) async -> [String: Any] {
        let prompt = string(body, "prompt") ?? ""
        do {
            let generated = try await APIDebugAIService.generateRequest(prompt: prompt)
            return ["ok": true, "request": apiDebugRequestPayload(generated)]
        } catch {
            return ["ok": false, "code": "ai-failed", "error": "Error: \(error.localizedDescription)"]
        }
    }

    static func apiDebugAIExplain() async -> [String: Any] {
        let store = APIDebugStore.shared
        do {
            let output = try await APIDebugAIService.explainResponse(
                request: store.request, response: store.response,
                streamItems: store.streamItems) { _ in }
            return ["ok": true, "output": output]
        } catch {
            return ["ok": false, "code": "ai-failed", "error": "Error: \(error.localizedDescription)"]
        }
    }
}
