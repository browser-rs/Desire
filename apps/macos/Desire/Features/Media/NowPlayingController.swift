import Foundation
import MediaPlayer

/// 系统「正在播放」+ 媒体键（v0.9.7 件 ⑤-1）。
///
/// 只允许一个活动播放器：后 `begin` 者接管（owner token 防旧播放器误清）；
/// 暂停保留元数据（媒体键可继续播放/拖动），JS 侧停止、切片段、播放器销毁
/// 或自然播完时 `end`。写入节流 1s（周期观察者 0.2/0.25s，不必每次都推）。
@MainActor
final class NowPlayingController {
    static let shared = NowPlayingController()

    struct Callbacks {
        var play: () -> Void
        var pause: () -> Void
        var toggle: () -> Void
        var seek: (Double) -> Void
    }

    private var owner: UUID?
    private var callbacks: Callbacks?
    private var lastUpdate = Date.distantPast

    private init() {
        configureCommands()
    }

    /// 开始/接管 Now Playing。metadata 已清洗；回调只在当前 owner 上生效。
    func begin(owner: UUID, metadata: NowPlayingCore.Metadata, callbacks: Callbacks) {
        self.owner = owner
        self.callbacks = callbacks
        let clean = NowPlayingCore.sanitized(metadata, fallbackTitle: String(localized: "Video"))
        var info = baseInfo(clean)
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = clean.elapsed
        info[MPNowPlayingInfoPropertyPlaybackRate] = clean.rate
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = NowPlayingCore.isPlaying(rate: clean.rate)
            ? .playing : .paused
        setCommandsEnabled(true)
        lastUpdate = Date()
    }

    /// 播放/暂停状态变化（保留元数据，媒体键仍可用）。
    func setPlayback(owner: UUID, playing: Bool, elapsed: Double, rate: Double) {
        guard self.owner == owner, var info = MPNowPlayingInfoCenter.default().nowPlayingInfo else { return }
        let duration = (info[MPMediaItemPropertyPlaybackDuration] as? Double) ?? 0
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = min(max(0, elapsed), max(duration, 0))
        info[MPNowPlayingInfoPropertyPlaybackRate] = playing ? max(0, rate) : 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = playing ? .playing : .paused
        lastUpdate = Date()
    }

    /// 进度更新（默认 1s 节流；force 用于 seek 之后）。
    func update(owner: UUID, elapsed: Double, duration: Double? = nil, rate: Double?,
                force: Bool = false) {
        guard self.owner == owner else { return }
        let now = Date()
        guard force || now.timeIntervalSince(lastUpdate) >= 0.95 else { return }
        guard var info = MPNowPlayingInfoCenter.default().nowPlayingInfo else { return }
        if let duration, duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        let total = (info[MPMediaItemPropertyPlaybackDuration] as? Double) ?? 0
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = min(max(0, elapsed), max(total, 0))
        if let rate {
            info[MPNowPlayingInfoPropertyPlaybackRate] = max(0, rate)
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        lastUpdate = now
    }

    /// 清理（仅当前 owner 能清；别的播放器接管后旧调用无效果）。
    func end(owner: UUID) {
        guard self.owner == owner else { return }
        self.owner = nil
        callbacks = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
        setCommandsEnabled(false)
    }

    /// 诊断（桥 `/diag/nowplaying` / E2E）：当前系统「正在播放」的只读快照。
    var debugState: [String: Any] {
        let info = MPNowPlayingInfoCenter.default().nowPlayingInfo
        return [
            "active": owner != nil,
            "title": info?[MPMediaItemPropertyTitle] as? String ?? "",
            "artist": info?[MPMediaItemPropertyArtist] as? String ?? "",
            "duration": info?[MPMediaItemPropertyPlaybackDuration] as? Double ?? 0,
            "elapsed": info?[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double ?? 0,
            "rate": info?[MPNowPlayingInfoPropertyPlaybackRate] as? Double ?? 0,
            "playbackState": String(describing: MPNowPlayingInfoCenter.default().playbackState),
            "commandsEnabled": MPRemoteCommandCenter.shared().playCommand.isEnabled,
        ]
    }

    // MARK: - 私有

    private func baseInfo(_ metadata: NowPlayingCore.Metadata) -> [String: Any] {
        [
            MPMediaItemPropertyTitle: metadata.title,
            MPMediaItemPropertyArtist: metadata.artist.isEmpty ? "Desire" : metadata.artist,
            MPMediaItemPropertyPlaybackDuration: metadata.duration,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyMediaType: metadata.isVideo
                ? MPNowPlayingInfoMediaType.video.rawValue
                : MPNowPlayingInfoMediaType.audio.rawValue,
        ]
    }

    private func configureCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.callbacks?.play() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.callbacks?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.callbacks?.toggle() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let position = event.positionTime
            Task { @MainActor in self?.callbacks?.seek(position) }
            return .success
        }
        setCommandsEnabled(false)
    }

    private func setCommandsEnabled(_ enabled: Bool) {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = enabled
        center.pauseCommand.isEnabled = enabled
        center.togglePlayPauseCommand.isEnabled = enabled
        center.changePlaybackPositionCommand.isEnabled = enabled
    }
}
