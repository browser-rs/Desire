import Foundation

/// 下载续传的边界判定（v0.9.14 ①-2，Foundation-only）。
///
/// 只回答“这次启动该用 resumeData、Range、还是从头/不支持”；真正发请求与
/// 写文件在 `DownloadStore`。WebKit 没有进程外断点，永远 unsupported。
nonisolated enum DownloadBoundaryCore {
    enum Engine: String, Codable, Sendable {
        case directHTTP
        case webKit
        case rust
    }

    struct Validator: Equatable, Sendable {
        var etag: String?
        var lastModified: String?
        var contentLength: Int64?

        init(etag: String? = nil, lastModified: String? = nil,
             contentLength: Int64? = nil) {
            self.etag = etag
            self.lastModified = lastModified
            self.contentLength = contentLength
        }
    }

    enum Action: Equatable, Sendable {
        case useResumeData
        case rangeRequest
        case restart(String)
        case unsupported
    }

    /// 服务器不支持 Range/验证器不匹配时不能假装续传。
    static func plan(engine: Engine,
                     hasResumeData: Bool,
                     stored: Validator?,
                     remote: Validator?) -> Action {
        if engine == .webKit { return .unsupported }
        if hasResumeData { return .useResumeData }
        guard let stored, let remote else {
            return .restart("no stored or remote validator")
        }
        if let a = stored.etag, let b = remote.etag, !a.isEmpty, a == b {
            return .rangeRequest
        }
        if let a = stored.lastModified, let b = remote.lastModified,
           !a.isEmpty, a == b {
            return .rangeRequest
        }
        if let a = stored.contentLength, let b = remote.contentLength,
           a > 0, a == b, stored.etag == nil, remote.etag == nil,
           stored.lastModified == nil, remote.lastModified == nil {
            return .restart("no strong validator")
        }
        return .restart("resource changed")
    }

    /// 启动清理：活动行/暂停行的 checkpoint 不能删；只有完成/取消才清。
    static func cleanupKeepsCheckpoint(state: String, engine: Engine) -> Bool {
        guard engine != .webKit else { return false }
        return state == "inProgress" || state == "paused"
    }

    /// 本地代理/系统代理下不切 background URLSession（代理配置不可靠）。
    static func canUseBackgroundSession(proxyActive: Bool) -> Bool {
        !proxyActive
    }
}
