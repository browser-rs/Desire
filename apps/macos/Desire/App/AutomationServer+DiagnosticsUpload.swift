import Foundation

/// 诊断上传桥（v0.9.11 ⑧-2）：配置状态 + dry-run 打包 + 显式确认上传。
extension AutomationServer {
    static func diagnosticsUploadState() -> [String: Any] {
        let store = DiagnosticsUploadStore.shared
        return [
            "ok": true,
            "enabled": store.enabled,
            "endpoint": store.endpoint,
            "configured": store.validatedEndpoint() != nil,
            "hasToken": store.hasToken,
            "lastStatus": store.lastStatus,
            "lastUploadAt": store.lastUploadAt.map {
                ISO8601DateFormatter().string(from: $0)
            } ?? NSNull(),
        ]
    }

    static func diagnosticsUpload(_ body: [String: Any]) async -> [String: Any] {
        let store = DiagnosticsUploadStore.shared
        if body["dryRun"] as? Bool == true {
            guard let prepared = store.prepareArchive() else {
                return ["ok": false, "error": "could not create a diagnostics archive"]
            }
            return [
                "ok": true,
                "dryRun": true,
                "configured": store.validatedEndpoint() != nil,
                "archive": prepared.url.lastPathComponent,
                "bytes": prepared.bytes,
            ]
        }
        guard body["confirm"] as? Bool == true else {
            return ["ok": false, "error": "confirm:true is required (nothing is uploaded automatically)"]
        }
        guard store.validatedEndpoint() != nil else {
            return ["ok": false, "error": "configure an HTTPS endpoint first"]
        }
        do {
            let result = try await store.upload()
            return ["ok": true, "result": result,
                    "lastStatus": store.lastStatus]
        } catch {
            return ["ok": false, "error": error.localizedDescription,
                    "lastStatus": store.lastStatus]
        }
    }
}
