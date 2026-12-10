import Foundation

/// Rust 下载引擎的续传检查点（v0.8.98）：暂停时落盘，重启后从分片偏移继续。
///
/// 存 `download-resume/<id>.json`；完成/取消/删除时清掉。总大小用于检测资源
/// 是否变化（不一致就清分片从头下），`connections` 保证分段边界与分片文件一致。
nonisolated struct RustDownloadCheckpoint: Codable, Equatable {
    var version: Int = 1
    var url: String
    var path: String
    var total: Int64
    var connections: Int
    /// 自身限速（字节/秒；nil/0 = 不限；旧检查点没有这个键）。
    var speedLimit: Int? = nil
    /// v0.9.14 ①-2：资源验证器；旧检查点没有这些键，续传退回 total 校验。
    var etag: String? = nil
    var lastModified: String? = nil
    var contentLength: Int64? = nil

    var validator: DownloadBoundaryCore.Validator {
        DownloadBoundaryCore.Validator(etag: etag, lastModified: lastModified,
                                       contentLength: contentLength)
    }
}
