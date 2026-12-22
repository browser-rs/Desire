import Foundation

/// Web App organization endpoints: edit an app's name/start URL and persist
/// manual floating-ball ordering.
extension AutomationServer {
    static func webAppsOrganizeEndpoint(method: String, path: String,
                                        query: [String: String],
                                        body: [String: Any]) async -> [String: Any]? {
        switch (method, path) {
        case ("POST", "/webapps/edit"):
            return webAppsEdit(body: body)
        case ("POST", "/webapps/reorder"):
            return webAppsReorder(body: body)
        default:
            return nil
        }
    }

    private static func webAppsEdit(body: [String: Any]) -> [String: Any] {
        guard let rawID = Self.string(body, "id"), let id = UUID(uuidString: rawID) else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        guard let existing = WebAppStore.shared.app(id: id) else {
            return ["ok": false, "code": WebAppEditFailure.notFound.code,
                    "error": "Error: \(WebAppEditFailure.notFound.code)"]
        }
        let name = Self.string(body, "name") ?? existing.name
        let startURL = Self.string(body, "url") ?? Self.string(body, "startURL") ?? existing.startURL
        switch WebAppStore.shared.editApp(id: id, name: name, startURL: startURL) {
        case .success(let app):
            return ["ok": true, "app": webAppDict(app)]
        case .failure(let failure):
            var out: [String: Any] = ["ok": false, "code": failure.code,
                                      "error": "Error: \(failure.code)"]
            out["message"] = failure.message
            return out
        }
    }

    private static func webAppsReorder(body: [String: Any]) -> [String: Any] {
        guard let rawIDs = body["ids"] as? [String], !rawIDs.isEmpty else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        var ids: [UUID] = []
        for raw in rawIDs {
            guard let id = UUID(uuidString: raw) else {
                return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
            }
            guard WebAppStore.shared.app(id: id) != nil else {
                return ["ok": false, "code": "webapp-not-found", "error": "Error: webapp-not-found"]
            }
            ids.append(id)
        }
        guard Set(ids).count == ids.count else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        WebAppStore.shared.applyWebAppOrder(ids)
        return ["ok": true, "apps": WebAppStore.shared.apps.map(webAppDict)]
    }

    static func webAppsOrganizeEndpointCatalog() -> [[String: Any]] {
        var eps: [[String: Any]] = []
        func ep(_ method: String, _ path: String, _ description: String,
                params: [String], example: String) {
            var entry: [String: Any] = ["method": method, "path": path, "description": description]
            entry["params"] = params
            entry["example"] = example
            eps.append(entry)
        }
        ep("POST", "/webapps/edit",
           "Edit an installed Web App's display name and start URL; changing origin clears cached manifest/icon/history while keeping id/sign-in data (2026-12-23 webapp organize)",
           params: ["id:uuid", "name?:string", "url?:string", "startURL?:string"],
           example: #"-d '{"id":"<uuid>","name":"Docs","url":"https://example.com/app"}'"#)
        ep("POST", "/webapps/reorder",
           "Persist manual floating-ball grid order for Web Apps (also reflected by GET /webapps order); missing apps are appended (2026-12-23 webapp organize)",
           params: ["ids:[uuid]"], example: #"-d '{"ids":["<uuid-a>","<uuid-b>"]}'"#)
        return eps
    }
}
