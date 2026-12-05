import Foundation

/// **差量更新清单**（v0.8.94 件 2，Foundation-only 进 tests/run.sh）。
///
/// 由 `scripts/build-update-delta.py` 生成、客户端回放。语义：
/// - `same`：与已装包逐字节相同（客户端从已装包克隆，不走网络）。
/// - `patch`：`p/*.bspatch` 是 BSDIFF40 补丁（系统 `/usr/bin/bspatch` 回放）。
/// - `add`：新增或替换，原文在 `a/*`。
/// - `remove`：从克隆里删除。
/// - `link`：符号链接（记录目标）。
///
/// 安全口径：清单里的路径一律当**不可信输入**——只接受相对路径、不许 `..`；
/// 每个文件回放后还要过 SHA-256 与代码签名（签名是最终闸门：多一个少一个文件
/// 都过不了）。
nonisolated struct UpdateDeltaManifest: Codable, Equatable {
    enum Kind: String, Codable {
        case same, patch, add, remove, link
    }

    struct Entry: Codable, Equatable {
        let path: String
        let kind: Kind
        /// 回放后的期望内容（`same` / `patch` / `add`）。
        let sha256: String?
        /// 打补丁前的基线（`patch` 必须核对，防止对错版本硬打）。
        let oldSha256: String?
        /// 权限位，八进制字符串（如 `0755`）。
        let mode: String?
        /// 清单内的补丁/原文文件路径（`p/3.bspatch` / `a/4`）。
        let patch: String?
        let content: String?
        /// `link` 的目标。
        let link: String?
    }

    let from: String
    let to: String
    let arch: String
    let files: [Entry]
}

nonisolated enum UpdateDelta {

    /// 差量资产名：`Desire-v<已装>-to-v<目标>-<arch>.delta.zip`。
    static func assetName(installed: String, latestTag: String, arch: String) -> String {
        "Desire-v\(installed)-to-\(latestTag)-\(arch).delta.zip"
    }

    /// 从 release 资产清单里选差量包；没有匹配的返回 nil（走全量）。
    static func resolve(assets: [(name: String, url: String)],
                        installed: String, latestTag: String, arch: String) -> (name: String, url: String)? {
        let wanted = assetName(installed: installed, latestTag: latestTag, arch: arch)
        return assets.first { $0.name == wanted }
    }

    /// 全量资产选择（v0.8.95 件 3 修复）：**必须排除 `.delta.zip`**——差量包名
    /// 也以 .zip 结尾且带架构标记，旧实现 `first(where: hasSuffix(".zip") &&
    /// contains(arch))` 会在"差量失败回退全量"时把差量包当全量解包
    /// （真实 v0.8.94 包实测：Couldn't unpack the update）。
    static func fullAsset(assets: [(name: String, url: String)],
                          arch: String) -> (name: String, url: String)? {
        assets.first {
            $0.name.hasSuffix(".zip")
                && !$0.name.contains(".delta.")
                && $0.name.contains(arch)
        }
    }

    /// 清单与"已装版本 / 目标标签 / 架构"是否匹配。标签（`v0.8.94`）与清单里的
    /// 裸版本（`0.8.94`）在这里对齐。
    static func matches(_ manifest: UpdateDeltaManifest,
                        installed: String, latestTag: String, arch: String) -> Bool {
        var tagVersion = latestTag
        if tagVersion.hasPrefix("v") || tagVersion.hasPrefix("V") {
            tagVersion.removeFirst()
        }
        return manifest.from == installed && manifest.to == tagVersion && manifest.arch == arch
    }

    /// 清单 / 补丁里的相对路径必须安全：非空、非绝对、无空段、无 `.` / `..`。
    static func isSafeRelativePath(_ path: String) -> Bool {
        guard !path.isEmpty, !path.hasPrefix("/") else { return false }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return false }
        for part in parts where part.isEmpty || part == "." || part == ".." {
            return false
        }
        return true
    }

    /// 权限位解析（`0755` → 0o755）；非法返回 nil。
    static func mode(from octal: String?) -> Int? {
        guard let octal, !octal.isEmpty else { return nil }
        return Int(octal, radix: 8)
    }
}
