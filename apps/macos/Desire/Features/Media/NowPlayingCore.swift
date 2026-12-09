import Foundation

/// Now Playing 元数据纯逻辑（v0.9.7 件 ⑤-1，Foundation-only）。
/// 系统侧写入在 `NowPlayingController`；这里只做可测的清洗：
/// 空标题回退、时长非负、进度夹紧到 [0, duration]、速率非负。
nonisolated enum NowPlayingCore {
    struct Metadata: Equatable, Sendable {
        var title: String
        var artist: String
        var duration: Double
        var elapsed: Double
        var rate: Double
        var isVideo: Bool

        init(title: String, artist: String = "Desire", duration: Double,
             elapsed: Double = 0, rate: Double = 1, isVideo: Bool = true) {
            self.title = title
            self.artist = artist
            self.duration = duration
            self.elapsed = elapsed
            self.rate = rate
            self.isVideo = isVideo
        }
    }

    static func sanitized(_ metadata: Metadata, fallbackTitle: String) -> Metadata {
        var result = metadata
        let title = metadata.title.trimmingCharacters(in: .whitespacesAndNewlines)
        result.title = title.isEmpty ? fallbackTitle : title
        result.artist = metadata.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        result.duration = max(0, metadata.duration.isFinite ? metadata.duration : 0)
        let elapsed = metadata.elapsed.isFinite ? metadata.elapsed : 0
        result.elapsed = min(max(0, elapsed), result.duration)
        let rate = metadata.rate.isFinite ? metadata.rate : 0
        result.rate = max(0, rate)
        return result
    }

    static func isPlaying(rate: Double) -> Bool { rate > 0.001 }
}
