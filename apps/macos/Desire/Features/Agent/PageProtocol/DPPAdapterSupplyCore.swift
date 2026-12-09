import CryptoKit
import Foundation

/// DPP 适配包供应链纯逻辑（v0.9.7 可选轨道 ⑩，Foundation + CryptoKit）。
///
/// 社区包没有签名体系，本版做三件事：**校验和**（URL 可带 `?sha256=` /
/// `#sha256=`，下载后比对原始字节）、**版本比较**（包内 `version`，旧包 nil）、
/// **同名更新确认**（内容摘要变化一律要用户/调用方显式确认；只做差异说明，
/// 不自动覆盖）。
nonisolated enum DPPAdapterSupplyCore {
    enum VersionRelation: String, Sendable {
        case newer, same, older, unknown
    }

    struct Diff: Equatable, Sendable {
        var addedHosts: [String] = []
        var removedHosts: [String] = []
        var addedActions: [String] = []
        var removedActions: [String] = []
        var versionRelation: VersionRelation = .unknown

        var isEmpty: Bool {
            addedHosts.isEmpty && removedHosts.isEmpty
                && addedActions.isEmpty && removedActions.isEmpty
        }

        var summary: String {
            var parts: [String] = []
            if !addedHosts.isEmpty { parts.append("+ hosts: \(addedHosts.joined(separator: ", "))") }
            if !removedHosts.isEmpty { parts.append("- hosts: \(removedHosts.joined(separator: ", "))") }
            if !addedActions.isEmpty { parts.append("+ actions: \(addedActions.joined(separator: ", "))") }
            if !removedActions.isEmpty { parts.append("- actions: \(removedActions.joined(separator: ", "))") }
            return parts.isEmpty ? "package contents changed" : parts.joined(separator: "; ")
        }
    }

    /// 下载/导入的原始字节哈希（hex）。
    static func rawDigest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// 从 URL 的查询串或 fragment 里取期望校验和（`sha256=<64 hex>`）。
    static func expectedChecksum(in urlString: String) -> String? {
        guard let components = URLComponents(string: urlString) else { return nil }
        var candidates: [String] = []
        candidates += (components.queryItems ?? []).compactMap { item in
            item.name.lowercased() == "sha256" ? item.value : nil
        }
        let fragment = components.fragment ?? ""
        for piece in fragment.split(separator: "&") {
            let pair = piece.split(separator: "=", maxSplits: 1).map(String.init)
            if pair.count == 2, pair[0].lowercased() == "sha256" {
                candidates.append(pair[1])
            }
        }
        return candidates.first { $0.count == 64 }
    }

    static func versionRelation(local: Int?, remote: Int?) -> VersionRelation {
        guard let local, let remote else { return .unknown }
        if remote > local { return .newer }
        if remote == local { return .same }
        return .older
    }

    static func diff(local: DPPAdapter, remote: DPPAdapter) -> Diff {
        let localHosts = Set(local.hosts.map { $0.lowercased() })
        let remoteHosts = Set(remote.hosts.map { $0.lowercased() })
        let localActions = Set(local.protocolBody.actions.map(\.name))
        let remoteActions = Set(remote.protocolBody.actions.map(\.name))
        return Diff(
            addedHosts: remoteHosts.subtracting(localHosts).sorted(),
            removedHosts: localHosts.subtracting(remoteHosts).sorted(),
            addedActions: remoteActions.subtracting(localActions).sorted(),
            removedActions: localActions.subtracting(remoteActions).sorted(),
            versionRelation: versionRelation(local: local.version, remote: remote.version))
    }

    /// 同名包内容是否变化（元数据忽略；version 计入摘要）。
    static func contentChanged(local: DPPAdapter, remote: DPPAdapter) -> Bool {
        let localDigest = DPPAdapterUpdateCore.digest(local)
        return !localDigest.isEmpty && localDigest != DPPAdapterUpdateCore.digest(remote)
    }
}
