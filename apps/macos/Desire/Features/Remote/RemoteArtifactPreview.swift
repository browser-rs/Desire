import Foundation

/// **产物预览的分类与参数**（v0.8.92 件 4，Foundation-only 进 tests/run.sh）：
/// 跑 ffmpeg / textutil、截视频首帧这些 IO 在 `RemoteArtifactPreviewBuilder`，
/// 这里只有可以脱离进程验证的判定。帧通道单帧 ≤32KB，所以有体积的东西
/// （音视频片段、视频首帧）经 blob 送达，文件夹清单与 Office 文本内联在帧里。
nonisolated enum RemoteArtifactPreview {

    /// 预览类型：随产物帧下发（手机据此决定点开后的动作），也在预览回帧里回显。
    enum Kind: String {
        /// 音视频：Mac 用 ffmpeg 切 ≤60 秒、≤720p 的片段，经 blob 送达
        case clip
        /// 有视频但没有 ffmpeg：Mac 截一帧，经 blob 送达
        case thumbnail
        /// 文件夹：回直接子项清单（帧内）
        case folder
        /// docx / xlsx 等：抽成文本（帧内）
        case office
        /// 图片 / PDF / 文本：沿用 artifactRead 的内联预览
        case inline
        /// 没有预览
        case none
    }

    static let maxClipSeconds = 60
    static let maxClipHeight = 720
    /// 帧上限 32KB；UTF-8 文本经两层 base64（密文一层、载荷一层）约 ×1.88。
    static let officeTextByteLimit = 10_000
    /// 每条子项带完整路径，按每条 300 字节估：40 条在最坏情况下也装得进一帧。
    static let maxFolderEntries = 40

    static let videoExtensions: Set<String> = ["mp4", "mov", "mkv", "webm", "m4v", "ts"]
    static let audioExtensions: Set<String> = ["mp3", "m4a", "wav", "aac", "flac", "opus"]
    /// 系统 textutil 能抽成纯文本的
    static let officeTextExtensions: Set<String> = ["docx", "doc", "rtf", "odt"]
    static let officeSheetExtensions: Set<String> = ["xlsx"]
    static let inlineExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "pdf"]

    static func extensionOf(_ path: String) -> String {
        (path as NSString).pathExtension.lowercased()
    }

    static func isVideo(path: String) -> Bool {
        videoExtensions.contains(extensionOf(path))
    }

    static func previewKind(path: String, isDirectory: Bool, ffmpegAvailable: Bool) -> Kind {
        if isDirectory { return .folder }
        let ext = extensionOf(path)
        if videoExtensions.contains(ext) { return ffmpegAvailable ? .clip : .thumbnail }
        // 音频截不了帧：没有 ffmpeg 就没有预览
        if audioExtensions.contains(ext) { return ffmpegAvailable ? .clip : .none }
        if officeTextExtensions.contains(ext) || officeSheetExtensions.contains(ext) { return .office }
        if inlineExtensions.contains(ext) { return .inline }
        return .none
    }

    /// 预览目标的合法性：产物索引里的条目，或某个**文件夹产物的直接子项**
    /// （文件夹展开后逐个预览）。返回它的产物类型；nil = 不是产物。
    static func resolve(path: String, indexed: [String]) -> ArtifactIndex.Kind? {
        if indexed.contains(path) { return ArtifactIndex.classify(path: path) }
        for candidate in indexed
        where ArtifactIndex.classify(path: candidate) == .folder && isDirectChild(path: path, of: candidate) {
            return ArtifactIndex.classify(path: path)
        }
        return nil
    }

    /// `path` 必须是 `folder` 的直接子项：按词法比较前缀，不许 `..`、不跨层。
    /// 不解析符号链接——产物目录里若有人放了指向别处的链接，这里不放行它的目标。
    static func isDirectChild(path: String, of folder: String) -> Bool {
        guard !path.isEmpty, !path.contains("\0"), !folder.contains("\0") else { return false }
        let parent = folder.hasSuffix("/") ? String(folder.dropLast()) : folder
        guard !parent.isEmpty, path.hasPrefix(parent + "/") else { return false }
        let rest = path.dropFirst(parent.count + 1)
        return !rest.isEmpty && !rest.contains("/") && rest != "." && rest != ".."
    }

    // MARK: - 音视频

    /// ffmpeg 片段参数：不经 shell，直接交给 Process。输出 H.264 + AAC、≤60 秒；
    /// `-2` 让宽度按高度自动取偶数，`min(ih,720)` 把高度封顶（竖屏同样适用，
    /// 小视频不放大）。音频只保留音轨。
    static func clipArguments(source: String, output: String, isVideo: Bool) -> [String] {
        var arguments = ["-hide_banner", "-loglevel", "error", "-y",
                         "-i", source, "-t", "\(maxClipSeconds)"]
        if isVideo {
            arguments += ["-vf", "scale=-2:'min(ih,\(maxClipHeight))'",
                          "-c:v", "libx264", "-preset", "veryfast", "-crf", "28"]
        } else {
            arguments += ["-vn"]
        }
        arguments += ["-c:a", "aac", "-b:a", "128k", "-movflags", "+faststart", output]
        return arguments
    }

    static func clipMIME(isVideo: Bool) -> String {
        isVideo ? "video/mp4" : "audio/mp4"
    }

    /// 片段的文件名：`<原名>-clip.mp4` / `.m4a`（手机端保存与播放按扩展名认类型）。
    static func clipFileName(for path: String) -> String {
        let base = (path as NSString).lastPathComponent
        let stem = (base as NSString).deletingPathExtension
        return "\(stem)-clip.\(isVideo(path: path) ? "mp4" : "m4a")"
    }

    static let thumbnailMIME = "image/jpeg"

    /// 常见扩展名 → MIME（整份产物下发用；不认识给 octet-stream）。
    static func mimeType(forPath path: String) -> String {
        let ext = extensionOf(path)
        let table: [String: String] = [
            "pdf": "application/pdf", "png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg",
            "gif": "image/gif", "webp": "image/webp", "heic": "image/heic", "heif": "image/heif",
            "mp4": "video/mp4", "mov": "video/quicktime", "m4v": "video/mp4", "mkv": "video/x-matroska",
            "mp3": "audio/mpeg", "m4a": "audio/mp4", "wav": "audio/wav", "aac": "audio/aac",
            "txt": "text/plain", "md": "text/markdown", "json": "application/json",
            "csv": "text/csv", "tsv": "text/tab-separated-values", "html": "text/html",
            "docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
            "xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
            "pptx": "application/vnd.openxmlformats-officedocument.presentationml.presentation",
            "zip": "application/zip",
        ]
        return table[ext] ?? "application/octet-stream"
    }

    // MARK: - 文本

    /// 按 UTF-8 字节数截断，不劈开多字节字符。
    static func clippedText(_ text: String, limit: Int = officeTextByteLimit) -> (text: String, truncated: Bool) {
        guard limit > 0 else { return ("", !text.isEmpty) }
        var used = 0
        var end = text.startIndex
        var index = text.startIndex
        while index < text.endIndex {
            let width = text[index].utf8.count
            if used + width > limit { break }
            used += width
            index = text.index(after: index)
            end = index
        }
        return (String(text[..<end]), index < text.endIndex)
    }
}
