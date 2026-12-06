import Foundation

/// 系统命令白名单的预设与一次性并入。
///
/// 白名单内的二进制在审批闸里**免逐次审批**（`AgentSessionStore.gate` 的"命令级允许
/// 列表"），所以"让智能体直接用 grep"= 把它放进预设，不需要另开档位。
///
/// 存量安装已经存了一份白名单，不会自动拿到新预设——所以 2026-12-06 并入一次：
/// 并过之后用户再删掉的工具不会被加回来（靠 `alreadyMerged` 标记）。
nonisolated enum AllowlistDefaults {
    /// 2026-12-06 之前的预设：媒体 / 浏览器智能体常用的系统程序。
    static let legacy: Set<String> = [
        "ffmpeg", "ffprobe", "brew", "python3", "pip3", "node", "npm",
        "osascript", "say", "sips", "textutil", "curl", "git", "qlmanage",
    ]

    /// 常用只读工具（macOS 自带）。此前白名单里没有它们，搜文件 / 看文件只能借
    /// python3 或 git。都是纯读取：不写文件、不执行别的程序。
    static let readOnlyUtilities: Set<String> = [
        "grep", "find", "ls", "cat", "head", "tail", "wc", "file", "diff", "stat", "du", "which",
    ]

    /// 全新安装的预设。
    static var initial: Set<String> { legacy.union(readOnlyUtilities) }

    struct Resolution {
        let binaries: Set<String>
        /// 这次并入改动了名单，调用方要把名单落盘。
        let persistList: Bool
    }

    /// `stored` = 偏好里存的白名单（nil / 空 = 从未保存过）。
    static func resolve(stored: [String]?, alreadyMerged: Bool) -> Resolution {
        guard let stored, !stored.isEmpty else {
            return Resolution(binaries: initial, persistList: false)
        }
        let current = Set(stored)
        guard !alreadyMerged else {
            return Resolution(binaries: current, persistList: false)
        }
        let unified = current.union(readOnlyUtilities)
        return Resolution(binaries: unified, persistList: unified != current)
    }
}
