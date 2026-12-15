import Foundation

/// 导出编码预设（v0.8.89）：容器/编码/分辨率/帧率/码率。纯数据（Foundation-only，
/// 进 harness）。`height = 0` 表示源分辨率，`frameRate = 0` 表示源帧率。
nonisolated struct VideoExportPreset: Codable, Equatable, Identifiable, Sendable {
    enum Codec: String, Codable, CaseIterable, Sendable {
        case h264, hevc, prores422, prores4444, audio
    }

    var id: UUID = UUID()
    var name: String
    var codec: Codec = .h264
    var height: Int = 1080
    var frameRate: Int = 0
    var videoBitrateKbps: Int = 8000
    var audioBitrateKbps: Int = 128

    /// 容器扩展名（ProRes 用 .mov，音频 .m4a，其余 .mp4）。
    var fileExtension: String {
        switch codec {
        case .prores422, .prores4444: return "mov"
        case .audio: return "m4a"
        case .h264, .hevc: return "mp4"
        }
    }

    func clamped() -> VideoExportPreset {
        var p = self
        p.name = String(name.prefix(60))
        p.height = p.height == 0 ? 0 : min(8192, max(144, p.height))
        p.frameRate = min(120, max(0, p.frameRate))
        // **0 = "不定码率"（ProRes/纯音频）的哨兵值，不能被钳成 500**——ProRes 收到
        // AverageBitRate 会抛 NSInvalidArgumentException（lldb 实证 "not supported for
        // video codec type apcn"），沿 async 帧上行 = 主 actor 僵尸。
        // v0.9.27 ⑤-1：ProRes 4444 同属无码率族，强制 0。
        if p.codec == .prores4444 {
            p.videoBitrateKbps = 0
        } else {
            p.videoBitrateKbps = p.videoBitrateKbps == 0
                ? 0 : min(200_000, max(500, p.videoBitrateKbps))
        }
        p.audioBitrateKbps = min(512, max(32, p.audioBitrateKbps))
        return p
    }

    /// 内置预设。
    static let builtins: [VideoExportPreset] = [
        VideoExportPreset(name: "H.264 1080p", codec: .h264, height: 1080,
                          videoBitrateKbps: 8000, audioBitrateKbps: 128),
        VideoExportPreset(name: "HEVC 1080p", codec: .hevc, height: 1080,
                          videoBitrateKbps: 6000, audioBitrateKbps: 128),
        VideoExportPreset(name: "ProRes 422", codec: .prores422, height: 0,
                          videoBitrateKbps: 0, audioBitrateKbps: 192),
        VideoExportPreset(name: "ProRes 4444 (Alpha)", codec: .prores4444, height: 0,
                          videoBitrateKbps: 0, audioBitrateKbps: 192),
        VideoExportPreset(name: "Audio Only", codec: .audio, height: 0,
                          videoBitrateKbps: 0, audioBitrateKbps: 192),
    ]
}
