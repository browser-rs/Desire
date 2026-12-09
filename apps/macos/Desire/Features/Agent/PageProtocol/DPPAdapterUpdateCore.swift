import CryptoKit
import Foundation

/// 适配包更新的纯逻辑（v0.9.3 可选轨道 ①；Foundation-only 进 harness）：
/// 规范化（忽略安装/核对时间与来源字段）→ 排序 JSON → SHA-256。
/// 远程包没有版本号，摘要就是"内容是否变了"的稳定判据。
nonisolated enum DPPAdapterUpdateCore {
    static func normalized(_ adapter: DPPAdapter) -> DPPAdapter {
        var copy = adapter
        copy.installedAt = nil
        copy.verifiedAt = nil
        copy.sourceURL = nil
        copy.packageHash = nil
        return copy
    }

    static func digest(_ adapter: DPPAdapter) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(normalized(adapter)) else { return "" }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// 摘要不同 = 远端内容有变化（upToDate / updateAvailable）。
    static func hasUpdate(local: DPPAdapter, remote: DPPAdapter) -> Bool {
        let localDigest = digest(local)
        return !localDigest.isEmpty && localDigest != digest(remote)
    }
}
