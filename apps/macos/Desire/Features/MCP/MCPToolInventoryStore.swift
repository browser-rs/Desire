import Combine
import Foundation

/// MCP 工具清单基线与最新快照持久化（v0.9.40 A-11）。
///
/// 首次成功观察建立基线；后续更新 latest 并派生变更，不自动推进基线；
/// 只保存名称/摘要/注解风险，不保存工具描述/schema/密钥。
@MainActor
final class MCPToolInventoryStore: ObservableObject {
    static let shared = MCPToolInventoryStore()
    static let storageKey = "mcp.toolInventory"

    @Published private(set) var records: [UUID: MCPToolInventoryCore.Record] = [:]
    @Published private(set) var loadWarning: String?

    private init() {
        let fileURL = DiskStore.directory.appendingPathComponent("\(Self.storageKey).json")
        if FileManager.default.fileExists(atPath: fileURL.path) {
            if let file = DiskStore.load(MCPToolInventoryCore.File.self, key: Self.storageKey),
               file.version == MCPToolInventoryCore.schemaVersion {
                var map: [UUID: MCPToolInventoryCore.Record] = [:]
                for record in file.records {
                    map[record.serverID] = record
                }
                records = map
            } else {
                loadWarning = "corrupt-inventory"
            }
        }
    }

    func record(for serverID: UUID) -> MCPToolInventoryCore.Record? {
        records[serverID]
    }

    func diff(for serverID: UUID) -> MCPToolInventoryCore.Diff {
        guard let record = records[serverID], let latest = record.latest else {
            return MCPToolInventoryCore.Diff(
                baselinePresent: false, changes: [],
                counts: MCPToolInventoryCore.Counts(), truncated: false)
        }
        return MCPToolInventoryCore.diff(baseline: record.baseline, latest: latest)
    }

    func pendingCount(for serverID: UUID) -> Int {
        diff(for: serverID).changes.count
    }

    /// 每次成功获取/刷新工具表后调用。传入 nil 表示连接失败（不观察、不覆盖已有快照）。
    func observe(server: MCPServer, tools: [MCPTool]) {
        let inputs = tools.map { tool in
            MCPToolInventoryCore.Input(
                name: tool.name,
                description: tool.description,
                schemaJSON: tool.inputSchemaJSON,
                readOnlyHint: tool.readOnlyHint,
                destructiveHint: tool.destructiveHint)
        }
        let snapshot = MCPToolInventoryCore.makeSnapshot(inputs: inputs, capturedAt: Date())
        var record = records[server.id] ?? MCPToolInventoryCore.Record(
            serverID: server.id, serverName: server.name,
            baseline: nil, latest: nil,
            baselineCapturedAt: nil, latestCapturedAt: nil)
        record.serverName = server.name
        record.latest = snapshot
        record.latestCapturedAt = snapshot.capturedAt
        if record.baseline == nil {
            record.baseline = snapshot
            record.baselineCapturedAt = snapshot.capturedAt
        }
        records[server.id] = record
        save()
    }

    func remove(serverID: UUID) {
        guard records.removeValue(forKey: serverID) != nil else { return }
        save()
    }

    /// 显式确认后把 latest 设为新基线；不改工具启用/禁用或审批配置。
    func accept(serverID: UUID, confirm: Bool) -> [String: Any] {
        guard confirm else {
            return ["ok": false, "code": "confirm-required",
                    "error": "Error: confirm-required",
                    "message": String(localized: "Confirmation is required to accept the current tool inventory as the new baseline.")]
        }
        guard var record = records[serverID], let latest = record.latest else {
            return ["ok": false, "code": "no-snapshot",
                    "error": "Error: no-snapshot",
                    "message": String(localized: "No tool snapshot has been recorded for this server yet.")]
        }
        record.baseline = latest
        record.baselineCapturedAt = latest.capturedAt
        records[serverID] = record
        save()
        return ["ok": true, "cleared": true, "pending": false,
                "baselineAt": latest.capturedAt.timeIntervalSince1970]
    }

    private func save() {
        let sorted = records.values.sorted { $0.serverID.uuidString < $1.serverID.uuidString }
        let file = MCPToolInventoryCore.File(
            version: MCPToolInventoryCore.schemaVersion, records: sorted)
        DiskStore.save(file, key: Self.storageKey)
    }
}
