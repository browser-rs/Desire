import Foundation

/// 网页应用窗口的大小与位置（v0.8.96 件 2）：按应用记，重开恢复。
/// 存 `WebApp.windowFrame`（合成 Codable，旧文件缺键 = nil）。
nonisolated struct WebAppWindowFrame: Codable, Equatable, Sendable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double
}
