import Foundation

/// 桥端点里"落盘到主目录"类输出的基准目录（v0.8.92 件 9）。
///
/// 整页 PDF / 自动化截图 / 面板快照 / 记忆导出此前都写死 `NSHomeDirectory()`：
/// 封闭实例（`--data-dir`）的存储、偏好、钥匙串都隔离了，这几样却照旧落进用户
/// 真实的主目录——每跑一轮回归留一批 `~/desire_*.png`（2026-12-05 实测：
/// `~/desire_fullpage.pdf` 就是回归套件留下的）。封闭模式下改落
/// `<dataDir>/Automation/`，随实例数据目录一起清理；默认启动的路径逐字节不变。
nonisolated enum AutomationOutput {

    static var directory: URL {
        if StorageRoot.isOverridden {
            let url = StorageRoot.directory.appendingPathComponent("Automation", isDirectory: true)
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        }
        return URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
    }

    /// `directory/<name>`（调用点原本写 `NSHomeDirectory() + "/x"`）。
    static func path(_ name: String) -> String {
        directory.appendingPathComponent(name).path
    }
}
