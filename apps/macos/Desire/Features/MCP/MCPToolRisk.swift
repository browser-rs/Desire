import Foundation

/// MCP 工具的注解 → 风险分级（v0.8.99）。
///
/// 规范注解：`readOnlyHint`（只读）、`destructiveHint`（破坏性，缺省视为 true）。
/// 没有注解的服务器维持现状（每次审批）；服务器可显式要求"每个工具都审批"。
nonisolated enum MCPToolRisk {
    static func classify(readOnlyHint: Bool?, destructiveHint: Bool?,
                         requireApproval: Bool) -> ToolRisk {
        if requireApproval {
            return .dangerous
        }
        if readOnlyHint == true {
            return .readonly
        }
        if destructiveHint == false {
            return .sideEffect
        }
        return .dangerous
    }

    /// UI/桥用的短标签。
    static func label(_ risk: ToolRisk) -> String {
        switch risk {
        case .readonly: "read-only"
        case .sideEffect: "asks once"
        case .dangerous: "asks every time"
        }
    }
}

/// 桥接工具名 → 风险/服务器名的进程级登记表。
///
/// `ToolRisk.classify` 是非隔离的（回合推进/护栏在后台路径上也会查），所以用
/// 一把锁的登记表，由 `MCPStore.rebuildTools` 在工具表重建时整体替换。
nonisolated enum MCPToolRiskRegistry {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var risks: [String: ToolRisk] = [:]
    nonisolated(unsafe) private static var serverNames: [String: String] = [:]

    static func replace(_ entries: [(name: String, risk: ToolRisk, server: String)]) {
        lock.lock()
        defer { lock.unlock() }
        risks.removeAll(keepingCapacity: true)
        serverNames.removeAll(keepingCapacity: true)
        for entry in entries {
            risks[entry.name] = entry.risk
            serverNames[entry.name] = entry.server
        }
    }

    static func risk(for name: String) -> ToolRisk? {
        lock.lock()
        defer { lock.unlock() }
        return risks[name]
    }

    static func serverName(for name: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return serverNames[name]
    }
}
