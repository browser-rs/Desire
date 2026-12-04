import Foundation

/// **存储根**（v0.8.75 批 3）：全局唯一真相——所有 "Desire/<子目录>" 路径都
/// 从这里出发，禁止各文件自行解析 applicationSupportDirectory（23 处散写是
/// 封闭测试做不了的根因）。
///
/// 启动参数 `--data-dir=/path` 重定向整个主目录：自动化/E2E 实例从此与用户
/// 存储零接触——套件不再恢复用户浏览会话、不碰用户记忆/档案/技能，闸门在
/// 任何环境下都封闭可跑。默认启动（无参数）的路径**逐字节不变**。
/// **构建来源**（v0.8.76 批 1）：诊断数据分源。开发实例（带 `--data-dir`，或从
/// Xcode 的 DerivedData 目录运行）与安装版共用 bundle id——系统交付的诊断不区分
/// 来源，"安装版的真实表现"因此无法回答。带来源标记后，体检与诊断只统计与
/// 当前实例同源的数据。
nonisolated enum BuildSource: String {
    case app
    case dev

    static var current: BuildSource {
        if StorageRoot.isOverridden { return .dev }
        if Bundle.main.bundlePath.contains("/DerivedData/") { return .dev }
        return .app
    }
}

nonisolated enum StorageRoot {

    /// `--data-dir=/path` 是否生效（封闭模式）。
    static let isOverridden: Bool = CommandLine.arguments.contains { $0.hasPrefix("--data-dir=") }

    /// Desire 主目录。静态 let：首次访问即解析 CommandLine——早于一切 store
    /// 单例的初始化。
    static let directory: URL = {
        for arg in CommandLine.arguments where arg.hasPrefix("--data-dir=") {
            let raw = String(arg.dropFirst("--data-dir=".count)).trimmingCharacters(in: .whitespaces)
            guard !raw.isEmpty else { continue }
            let url = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath,
                           isDirectory: true)
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Desire", isDirectory: true)
    }()

    /// 会话目录：历史路径 = AppSupport/me.siwi.Desire/conversations（**默认
    /// 启动保持逐字节不变**——迁移老会话是另一件事）；封闭模式下重定向到
    /// dataDir/conversations。
    static var conversationsDirectory: URL {
        if isOverridden {
            return directory.appendingPathComponent("conversations", isDirectory: true)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("me.siwi.Desire/conversations", isDirectory: true)
    }

    /// 下载目录（v0.8.91）：所有"保存到下载"类功能的默认去向（下载、整页截图、
    /// GIF、讲解视频、白板导出、研究简报……）都从这里取，不再各文件自己问
    /// FileManager。封闭模式下重定向到 dataDir/Downloads——此前"保存到下载"是
    /// 封闭模式唯一漏掉的旁路：E2E 的下载与导出照旧落进用户真实的 ~/Downloads，
    /// 而且无人值守时首次访问会卡在系统的"访问下载文件夹"授权窗上（adhoc 开发
    /// 构建每次重签都是新身份；窗口没人点，主线程停在内核的 sandbox extension
    /// 签发里，桥失联——190 套件因此两次假崩溃）。默认启动逐字节不变。
    /// 可选形态：调用点原本写 `.first` 的用这个。
    static var downloadsDirectory: URL? {
        if isOverridden {
            let url = directory.appendingPathComponent("Downloads", isDirectory: true)
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        }
        return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
    }

    /// 非可选形态：系统查不到下载目录时退回 ~/Downloads——调用点原本写 `[0]`
    /// 的用这个（同一种"查不到就不成立"的假设，但不必强解包）。
    static var requiredDownloadsDirectory: URL {
        downloadsDirectory
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads", isDirectory: true)
    }
}
