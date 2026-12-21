import Foundation

/// 多轨时间线纯逻辑（v0.8.27 剪辑批）：轨道/片段模型与全部编辑操作——
/// 纯 Foundation、可编码（工程文件 .dtl）、进 tests/run.sh。
/// 执行（合成重构/预览/导出）在 VideoEditorStore。
///
/// 不变量：
/// - 同一轨道内片段**不重叠**（移动/裁边失败返回 nil，调用方保持原状——
///   拖拽 UX 是"松手提交，不合法弹回"）。
/// - 片段 `start` 是时间线位置；`sourceStart` 是源内入点；时长同时约束两端。
nonisolated enum TimelineCore {

    static let minClipDuration = 0.1

    // MARK: - 模型

    enum TrackKind: String, Codable, CaseIterable {
        case text, video, audio
    }

    struct Clip: Identifiable, Codable, Equatable {
        var id: UUID = UUID()
        var start: Double
        var duration: Double
        /// 源内入点（文字片段不用）。
        var sourceStart: Double = 0
        /// 源文件（文字片段 nil）。**不用空路径 URL 当哨兵**——它是有相对表示
        /// 的退化值，编解码往返不等（工程文件实测）。
        var sourceURL: URL?
        var label: String = ""
        /// 文字片段内容。
        var text: String?
        // ---- 片段效果（v0.8.27 剪辑深化批）----
        /// 速度倍率（0.25–4；1=原速）。duration 是时间线时长，源消耗 =
        /// duration × speed。预览/导出经 scaleTimeRange 重定时。
        var speed: Double = 1
        /// 音量增益（0–2；1=原声）。音频经 AVMutableAudioMix 自动化生效。
        var volume: Double = 1
        /// 淡入/淡出时长（秒，钳到片段时长一半以内）。
        var fadeIn: Double = 0
        var fadeOut: Double = 0
        /// 旋转（90° 的倍数：0/1/2/3 = 0°/90°/180°/270° 顺时针）。
        var quarterTurns: Int = 0
        /// 音量包络（空 = 走简单音量/淡变；进度小数点，裁边稳健）。
        var volumeEnvelope: [VolumePoint] = []
        /// 关键帧（v0.8.89）：可选，旧工程缺键解码为 nil；时间 = 片段内偏移（秒）。
        var keyframes: [Keyframe]?
        /// 调色（v0.8.89）：可选；nil = 不调色（走内置合成器）。中性参数一律归一为 nil。
        var colorGrade: ColorGrade?
        /// 去闪烁（v0.9.24 ⑤-1）：nil = 不处理；gains 为分析结果（旧工程缺键安全）。
        var deflicker: DeflickerSettings? = nil
        /// 绿幕抠像（v0.9.5 件 5-1）：nil = 不抠。参与自定义合成器判定。
        var chromaKey: ChromaKey?
        /// 音频处理链（v0.9.19 ⑤-1）：nil = 不处理（旧工程缺键安全）。
        var audioFX: AudioFXSettings? = nil
        /// 标题样式（v0.8.89）：文字片段专用；nil = 默认样式（旧工程不变）。
        var titleStyle: TitleStyle?
        /// 音频归一化目标（dBFS；nil = 不归一化）。构建混音时按源峰值算增益。
        var normalizeDBFS: Double?
        /// 响度归一化目标（LUFS，v0.8.90；nil = 不启用）。与 normalizeDBFS 互斥：
        /// 两者都设时 LUFS 优先。增益受真峰值 ≤ −1 dBTP 约束，不做限幅。
        var loudnessTarget: Double?
        /// 闪避（ducking）：本片段（音乐）在其他音频片段出声时自动压低。
        var ducking: Ducking?
        /// 速度曲线（v0.8.89）：片段从 speed 线性过渡到该值（nil = 恒定速度）。
        var speedRampTo: Double?
        // ---- 构图（v0.8.90）----
        /// 适配模式：fit = 等比留边（nil 同）、fill = 等比铺满裁边、stretch = 拉伸。
        var fit: FitMode? = nil
        /// 镜像（显示空间：旋转之后再翻）。可选 + nil = 否——**非可选 Bool 即使有默认值
        /// 也会让缺键的旧工程解码失败**（合成的 Codable 对非可选属性要求键存在）。
        var flipH: Bool? = nil
        var flipV: Bool? = nil
        var isFlippedH: Bool { flipH ?? false }
        var isFlippedV: Bool { flipV ?? false }
        /// 裁切（源画面比例）；nil/全零 = 不裁。
        var crop: CropEdges? = nil
        /// 形状/主体蒙版（v0.9.16 ⑤-1）；nil = 无蒙版（旧工程缺键安全）。
        var mask: ClipMaskCore.Mask? = nil
        /// 混合模式（叠在下方内容/画布底色上）；nil/normal = 普通叠加（source-over）。
        var blend: BlendMode? = nil
        /// 图片片段（v0.8.90）：sourceURL 指向静态图（PNG/JPEG/HEIC），按 duration
        /// 烘焙成静帧小视频段；sourceStart 无意义。nil = 否（旧工程缺键）。
        var isStill: Bool? = nil
        var still: Bool { isStill ?? false }
        /// 进入本片段的转场类型（v0.8.90；交叠区间由 `crossDissolve(after:)` 决定）；
        /// nil = 交叉溶解。
        var incomingTransition: TransitionType? = nil
        /// 已倒放（v0.8.90）：sourceURL 指向倒放产物（ProRes，无音轨）。
        var reversed: Bool? = nil
        /// 联动组（v0.9.23 ⑤-1）：同 linkID 的片段一起移动/裁边/分割/删除；
        /// nil = 独立。旧工程缺键安全。
        var linkID: UUID? = nil

        /// 闪避参数：压低幅度（dB，负值）、进入/退出过渡时长（秒）。
        struct Ducking: Codable, Equatable, Sendable {
            var amountDB: Double = -12
            var attack: Double = 0.25
            var release: Double = 0.4
        }
        var end: Double { start + duration }

        /// 关键帧属性（在 time 处的值；无关键帧取默认）。
        func keyedValue(_ property: Keyframe.Property, at time: Double) -> Double {
            Keyframe.value(in: keyframes ?? [], property: property, at: time,
                           defaultValue: property.defaultValue)
        }

        /// 源内出点（= 入点 + 时间线时长 × 速度；速度曲线按平均速度折算）。
        var sourceEnd: Double { sourceStart + duration * effectiveAverageSpeed }

        /// 平均速度：恒定 = speed；1→x 的线性曲线 = (speed + x)/2。
        var effectiveAverageSpeed: Double {
            guard let ramp = speedRampTo, ramp > 0 else { return max(speed, 0.01) }
            return max(0.01, (max(speed, 0.01) + ramp) / 2)
        }

        /// 钳制后的淡入淡出（各不超过时长一半）。
        var clampedFadeIn: Double { min(max(0, fadeIn), duration / 2) }
        var clampedFadeOut: Double { min(max(0, fadeOut), duration / 2) }
    }

    struct Track: Identifiable, Codable, Equatable {
        var id: UUID = UUID()
        var kind: TrackKind
        var name: String = ""
        var clips: [Clip] = []
        /// 轨道静音（音频/视频轨在 buildComposition 静音；text 忽略）。
        var muted: Bool = false
        /// 轨道独奏（v0.9.29 ⑤-1）：nil/旧工程 = false；任一有声轨 solo 时只保留 solo 轨。
        var solo: Bool? = nil
        /// 轨道增益（dB，v0.9.29 ⑤-1）：nil/旧工程 = 0；范围 -60…+12。
        var gainDB: Double? = nil
    }

    static let minTrackGainDB = -60.0
    static let maxTrackGainDB = 12.0

    /// 轨道增益钳制（非有限值回落 0）。
    static func clampTrackGainDB(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, minTrackGainDB), maxTrackGainDB)
    }

    /// 线性增益（dB → 10^(dB/20)）。
    static func trackGainLinear(_ track: Track) -> Double {
        pow(10, clampTrackGainDB(track.gainDB ?? 0) / 20)
    }

    /// 切换轨道静音。
    static func toggleTrackMute(_ project: Project, trackID: UUID) -> Project? {
        guard let index = project.tracks.firstIndex(where: { $0.id == trackID }) else { return nil }
        var updated = project
        updated.tracks[index].muted.toggle()
        return updated
    }

    /// 切换轨道独奏（不自动清其他轨；旧 nil 视为 false）。
    static func toggleTrackSolo(_ project: Project, trackID: UUID) -> Project? {
        guard let index = project.tracks.firstIndex(where: { $0.id == trackID }) else { return nil }
        var updated = project
        updated.tracks[index].solo = !(updated.tracks[index].solo ?? false)
        return updated
    }

    /// 设置轨道增益：nil 清除回 0；非有限值拒绝（返回 nil）；数值钳到 -60…+12；
    /// 0 dB 归一为 nil，旧工程/往返保持干净。
    static func setTrackGainDB(_ project: Project, trackID: UUID, gainDB: Double?) -> Project? {
        guard let index = project.tracks.firstIndex(where: { $0.id == trackID }) else { return nil }
        var updated = project
        guard let gainDB else {
            updated.tracks[index].gainDB = nil
            return updated
        }
        guard gainDB.isFinite else { return nil }
        let clamped = clampTrackGainDB(gainDB)
        updated.tracks[index].gainDB = abs(clamped) < 0.0001 ? nil : clamped
        return updated
    }

    // MARK: - 轨道排序（v0.8.29 批次二）

    /// 轨道相邻交换（up=true 与上一条换）。
    static func moveTrack(_ project: Project, trackID: UUID, up: Bool) -> Project? {
        guard let index = project.tracks.firstIndex(where: { $0.id == trackID }) else { return nil }
        let target = up ? index - 1 : index + 1
        guard project.tracks.indices.contains(target) else { return nil }
        var updated = project
        updated.tracks.swapAt(index, target)
        return updated
    }

    // MARK: - 音频分离（v0.8.30 追加批）

    /// 剪映式「音频分离」：把视频片段的音轨复制成同位置音频轨片段
    /// （同源同入点同时长），原视频片段静音。返回 (新工程, 新片段 id)。
    static func detachAudio(_ project: Project, clipID: UUID) -> (Project, UUID)? {
        guard let (_, clip) = clip(project, withID: clipID),
              clip.sourceURL != nil,
              let audioTrack = project.tracks.first(where: { $0.kind == .audio }) else { return nil }
        var detached = clip
        detached.id = UUID()
        detached.linkID = nil
        detached.volumeEnvelope = []
        detached.keyframes = nil
        detached.volume = 1
        detached.fadeIn = 0
        detached.fadeOut = 0
        let start = makeInsertStart(project: project, trackID: audioTrack.id,
                                    at: clip.start, duration: clip.duration)
        detached.start = start
        guard let updated = withAudioDetached(project, clipID: clipID,
                                               inserted: detached, into: audioTrack.id) else {
            return nil
        }
        return (updated, detached.id)
    }

    /// detachAudio 的落位实现（静音原片段 + 音频轨插段）。
    private static func withAudioDetached(_ project: Project, clipID: UUID,
                                          inserted: Clip, into trackID: UUID) -> Project? {
        var updated = project
        guard let videoIndex = updated.tracks.firstIndex(where: {
            $0.clips.contains { $0.id == clipID }
        }), let audioIndex = updated.tracks.firstIndex(where: { $0.id == trackID }),
            !hasConflict(updated, clipID: inserted.id, trackID: trackID,
                         start: inserted.start, duration: inserted.duration) else { return nil }
        if let clipIndex = updated.tracks[videoIndex].clips.firstIndex(where: { $0.id == clipID }) {
            updated.tracks[videoIndex].clips[clipIndex].volume = 0
        }
        updated.tracks[audioIndex].clips.append(inserted)
        updated.tracks[audioIndex].clips.sort { $0.start < $1.start }
        return updated
    }

    // MARK: - 关键帧（v0.8.89）

    /// 关键帧：片段内偏移时间 + 属性值 + 缓动（缓动属于"进入本帧"的那一段）。
    struct Keyframe: Codable, Equatable, Identifiable {
        enum Property: String, Codable, CaseIterable, Sendable {
            case positionX, positionY, scale, rotation, opacity

            var defaultValue: Double {
                switch self {
                case .positionX, .positionY: return 0
                case .scale: return 1
                case .rotation: return 0
                case .opacity: return 1
                }
            }

            /// 写入值域：位置按渲染像素（±10000 够 8K 内安全）、缩放 0.05–8、
            /// 旋转 ±3600°（多圈）、不透明度 0–1。命令/编辑器/Agent 共用。
            func clamped(_ value: Double) -> Double {
                switch self {
                case .positionX, .positionY: return min(10000, max(-10000, value))
                case .scale: return min(8, max(0.05, value))
                case .rotation: return min(3600, max(-3600, value))
                case .opacity: return min(1, max(0, value))
                }
            }
        }

        enum Easing: String, Codable, CaseIterable, Sendable {
            case linear, easeIn, easeOut, easeInOut, hold
            /// 过冲/回弹（v0.8.90）：back 先越过终点再回来，bounce 落地弹几下，
            /// elastic 弹簧振荡收敛。三者都可能短暂超出 0…1——不透明度在采样时钳制。
            case back, bounce, elastic

            /// 归一化进度 → 缓动后的进度。
            func apply(_ t: Double) -> Double {
                let x = max(0, min(1, t))
                switch self {
                case .linear: return x
                case .easeIn: return x * x
                case .easeOut: return 1 - (1 - x) * (1 - x)
                case .easeInOut: return x < 0.5 ? 2 * x * x : 1 - 2 * (1 - x) * (1 - x)
                case .hold: return 0
                case .back:
                    // easeOutBack（c1 = 1.70158，c3 = c1 + 1）；端点显式钉死——多项式
                    // 在 0/1 处有 ~1e-16 的浮点残差，端点契约（harness）要求精确 0/1。
                    if x <= 0 { return 0 }
                    if x >= 1 { return 1 }
                    let c1 = 1.70158, c3 = c1 + 1
                    return 1 + c3 * pow(x - 1, 3) + c1 * pow(x - 1, 2)
                case .bounce:
                    // easeOutBounce：四段抛物线（端点同样显式钉死）
                    if x <= 0 { return 0 }
                    if x >= 1 { return 1 }
                    let n1 = 7.5625, d1 = 2.75
                    if x < 1 / d1 { return n1 * x * x }
                    if x < 2 / d1 { let u = x - 1.5 / d1; return n1 * u * u + 0.75 }
                    if x < 2.5 / d1 { let u = x - 2.25 / d1; return n1 * u * u + 0.9375 }
                    let u = x - 2.625 / d1
                    return n1 * u * u + 0.984375
                case .elastic:
                    if x <= 0 { return 0 }
                    if x >= 1 { return 1 }
                    // easeOutElastic
                    return pow(2, -10 * x) * sin((x * 10 - 0.75) * (2 * Double.pi / 3)) + 1
                }
            }
        }

        var id: UUID = UUID()
        var time: Double
        var property: Property
        var value: Double
        var easing: Easing = .linear

        /// 求值：按时间排序，找包围 time 的两帧；hold 取前一帧值。
        static func value(in keyframes: [Keyframe], property: Property,
                         at time: Double, defaultValue: Double) -> Double {
            let frames = keyframes.filter { $0.property == property }
                .sorted { $0.time < $1.time }
            guard frames.isEmpty == false else { return defaultValue }
            if time <= frames.first!.time { return frames.first!.value }
            if time >= frames.last!.time { return frames.last!.value }
            for index in 1..<frames.count {
                let a = frames[index - 1], b = frames[index]
                if time >= a.time, time <= b.time {
                    if b.easing == .hold { return a.value }
                    let span = max(1e-9, b.time - a.time)
                    let t = b.easing.apply((time - a.time) / span)
                    return a.value + (b.value - a.value) * t
                }
            }
            return frames.last!.value
        }
    }

    /// 关键帧增删（同一属性同一时间覆盖；最多 500 条）。
    static func setKeyframe(_ project: Project, clipID: UUID,
                            keyframe: Keyframe) -> Project? {
        guard let (track, clip) = clip(project, withID: clipID) else { return nil }
        var updated = clip
        var frames = updated.keyframes ?? []
        frames.removeAll {
            $0.property == keyframe.property
                && abs($0.time - keyframe.time) < 1e-4
        }
        frames.append(keyframe)
        if frames.count > 500 { frames.removeFirst(frames.count - 500) }
        updated.keyframes = frames
        return upsertClip(project, trackID: track.id, clip: updated)
    }

    static func removeKeyframe(_ project: Project, clipID: UUID,
                              keyframeID: UUID) -> Project? {
        guard let (track, clip) = clip(project, withID: clipID),
              var frames = clip.keyframes else { return nil }
        let before = frames.count
        frames.removeAll { $0.id == keyframeID }
        guard frames.count != before else { return nil }
        var updated = clip
        updated.keyframes = frames.isEmpty ? nil : frames
        return upsertClip(project, trackID: track.id, clip: updated)
    }

    /// 关键帧随裁切重定基（关键帧钉在**源内容**上，裁头后整体前移）：
    /// 整体平移 delta，裁掉范围外的帧，并在新边缘补一帧求值结果——动画在
    /// 切点处不跳变；补在尾缘的帧沿用被裁掉的后继帧的缓动。
    static func rebased(_ frames: [Keyframe]?, by delta: Double,
                        duration: Double) -> [Keyframe]? {
        guard let frames, frames.isEmpty == false else { return nil }
        let shifted = frames.map { frame -> Keyframe in
            var moved = frame
            moved.time -= delta
            return moved
        }
        var kept = shifted.filter { $0.time >= -1e-6 && $0.time <= duration + 1e-6 }
        for property in Keyframe.Property.allCases
        where frames.contains(where: { $0.property == property }) {
            let cutBefore = shifted.contains { $0.property == property && $0.time < -1e-6 }
            let cutAfter = shifted.contains { $0.property == property && $0.time > duration + 1e-6 }
            for (edge, needed) in [(0.0, cutBefore), (duration, cutAfter)] where needed {
                guard kept.contains(where: {
                    $0.property == property && abs($0.time - edge) < 1e-4
                }) == false else { continue }
                let successor = shifted.first {
                    $0.property == property && $0.time > duration + 1e-6
                }
                kept.append(Keyframe(
                    time: edge, property: property,
                    value: Keyframe.value(in: shifted, property: property, at: edge,
                                         defaultValue: property.defaultValue),
                    easing: edge == 0 ? .linear : (successor?.easing ?? .linear)))
            }
        }
        kept.sort { $0.time < $1.time }
        return kept.isEmpty ? nil : kept
    }

    // MARK: - 音量包络（v0.8.29 批次一）

    /// 包络点：offset 是**片段内的小数进度**（0…1，对裁边稳健——裁剪后包络
    /// 跟着百分比走），volume 0…2。
    struct VolumePoint: Codable, Equatable {
        var offset: Double
        var volume: Double
    }

    /// 设置片段包络（空数组 = 回退简单音量/淡变）。归一化：排序、钳 0…1/0…2、
    /// 去重相邻同 offset。
    static func setVolumeEnvelope(_ project: Project, clipID: UUID,
                                  points: [VolumePoint]) -> Project? {
        guard let (track, clip) = clip(project, withID: clipID) else { return nil }
        let normalized = points
            .map { VolumePoint(offset: min(1, max(0, $0.offset)),
                               volume: min(2, max(0, $0.volume))) }
            .sorted { $0.offset < $1.offset }
        var deduped: [VolumePoint] = []
        for point in normalized where deduped.last?.offset != point.offset {
            deduped.append(point)
        }
        var updated = clip
        updated.volumeEnvelope = deduped
        return upsertClip(project, trackID: track.id, clip: updated)
    }

    /// 包络在进度处的音量（线性插值；首点前=首点值，末点后=末点值；空包络
    /// 返回 nil=调用方走简单音量）。
    static func envelopeVolume(at fraction: Double, envelope: [VolumePoint]) -> Double? {
        guard !envelope.isEmpty else { return nil }
        let f = min(1, max(0, fraction))
        if f <= envelope[0].offset { return envelope[0].volume }
        if f >= envelope[envelope.count - 1].offset { return envelope[envelope.count - 1].volume }
        for index in 0..<(envelope.count - 1) {
            let a = envelope[index], b = envelope[index + 1]
            if f >= a.offset, f <= b.offset {
                let span = b.offset - a.offset
                if span <= 0 { return b.volume }
                let t = (f - a.offset) / span
                return a.volume + (b.volume - a.volume) * t
            }
        }
        return envelope[envelope.count - 1].volume
    }

    /// 片段的音量自动化 ramp 序列（绝对时间线秒）：有包络 = 相邻点连坡；
    /// 无包络 = 简单基线 + 淡入淡出坡。合成（预览/导出共用）按它调
    /// setVolumeRamp。
    /// 片段的有效音量自动化（预览/导出共用一条）：包络/淡变 × 归一化增益 ×
    /// 闪避（sidechain 区间，带进入/退出过渡）。断点采样后分段线性——乘积曲线在
    /// 过渡段用线性近似，听感无差。
    static func audioRamps(for clip: Clip, gain: Double = 1,
                           duckIntervals: [(start: Double, end: Double)] = [],
                           crossfadeIn: Double = 0,
                           crossfadeOut: Double = 0)
        -> [(start: Double, end: Double, from: Double, to: Double)] {
        let base = volumeRamps(for: clip)
        guard !base.isEmpty else { return [] }
        // 转场自动交叉淡化（v0.9.6 件 ⑤）：入 0→1、出 1→0；判定（只有同轨相邻
        // 交叠、无用户 envelope/淡变）在 autoCrossfade，这里只把它乘进曲线。
        let fadeIn = min(max(0, crossfadeIn), clip.duration / 2)
        let fadeOut = min(max(0, crossfadeOut), clip.duration / 2)
        func transitionFactor(at t: Double) -> Double {
            var factor = 1.0
            if fadeIn > 0, t < clip.start + fadeIn {
                factor *= min(1, max(0, (t - clip.start) / fadeIn))
            }
            if fadeOut > 0, t > clip.end - fadeOut {
                factor *= min(1, max(0, (clip.end - t) / fadeOut))
            }
            return factor
        }
        // 增益上限 64×（36 dB）：很轻的素材（−45 LUFS）归一到 −18 要 27 dB，旧的 16×
        // 上限会把它硬截在 −20.7（E63 实测）；仍保留上限防失控。
        let gain = min(64, max(0.05, gain))
        let duck = clip.ducking
        let clipped: [(start: Double, end: Double)] = duck == nil ? [] :
            duckIntervals.compactMap { interval -> (start: Double, end: Double)? in
                let a = max(clip.start, interval.start)
                let b = min(clip.end, interval.end)
                return b > a + 1e-6 ? (a, b) : nil
            }
        func baseVolume(at t: Double) -> Double {
            for ramp in base where t >= ramp.start - 1e-6 && t <= ramp.end + 1e-6 {
                let span = max(1e-9, ramp.end - ramp.start)
                let f = min(1, max(0, (t - ramp.start) / span))
                return ramp.from + (ramp.to - ramp.from) * f
            }
            return base.first?.from ?? 1
        }
        func duckFactor(at t: Double) -> Double {
            guard let duck, !clipped.isEmpty else { return 1 }
            let factor = pow(10, min(0, duck.amountDB) / 20)
            var f = 1.0
            for interval in clipped {
                if t <= interval.start - duck.attack || t >= interval.end + duck.release { continue }
                if t < interval.start {
                    let progress = (t - (interval.start - duck.attack)) / max(1e-9, duck.attack)
                    f *= 1 + (factor - 1) * progress
                } else if t <= interval.end {
                    f *= factor
                } else {
                    let progress = (t - interval.end) / max(1e-9, duck.release)
                    f *= factor + (1 - factor) * progress
                }
            }
            return f
        }
        var times: Set<Int> = []
        func add(_ t: Double) {
            times.insert(Int((min(max(t, clip.start), clip.end) * 1000).rounded()))
        }
        for ramp in base { add(ramp.start); add(ramp.end) }
        if fadeIn > 0 { add(clip.start); add(clip.start + fadeIn) }
        if fadeOut > 0 { add(clip.end - fadeOut); add(clip.end) }
        if let duck {
            for interval in clipped {
                add(interval.start - duck.attack)
                add(interval.start)
                add(interval.end)
                add(interval.end + duck.release)
            }
        }
        let ticks = times.sorted()
        guard ticks.count >= 2 else { return [] }
        var ramps: [(start: Double, end: Double, from: Double, to: Double)] = []
        for index in 0..<(ticks.count - 1) {
            let start = Double(ticks[index]) / 1000
            let end = Double(ticks[index + 1]) / 1000
            guard end > start + 1e-6 else { continue }
            let from = baseVolume(at: start) * gain * duckFactor(at: start)
                * transitionFactor(at: start)
            let to = baseVolume(at: end) * gain * duckFactor(at: end)
                * transitionFactor(at: end)
            ramps.append((start, end, from, to))
        }
        return ramps
    }

    static func volumeRamps(for clip: Clip) -> [(start: Double, end: Double, from: Double, to: Double)] {
        let start = clip.start
        let end = clip.end
        guard end > start else { return [] }
        if !clip.volumeEnvelope.isEmpty {
            var ramps: [(Double, Double, Double, Double)] = []
            var cursor = start
            var lastVolume = clip.volumeEnvelope[0].volume
            for point in clip.volumeEnvelope {
                let at = start + point.offset * clip.duration
                if at > cursor {
                    ramps.append((cursor, at, lastVolume, point.volume))
                    cursor = at
                }
                lastVolume = point.volume
            }
            if end > cursor {
                ramps.append((cursor, end, lastVolume, lastVolume))
            }
            return ramps.map { (start: $0.0, end: $0.1, from: $0.2, to: $0.3) }
        }
        // 简单模式：基线音量 + 淡入淡出（与 0.8.28 行为一致）。
        var ramps: [(Double, Double, Double, Double)] = []
        let fadeInEnd = start + clip.clampedFadeIn
        let fadeOutStart = end - clip.clampedFadeOut
        if clip.clampedFadeIn > 0 {
            ramps.append((start, fadeInEnd, 0, clip.volume))
        }
        if fadeOutStart > max(start, fadeInEnd) + 0.01 {
            ramps.append((max(start, fadeInEnd), fadeOutStart, clip.volume, clip.volume))
        }
        if clip.clampedFadeOut > 0 {
            ramps.append((fadeOutStart, end, clip.volume, 0))
        }
        if ramps.isEmpty {
            ramps.append((start, end, clip.volume, clip.volume))
        }
        return ramps.map { (start: $0.0, end: $0.1, from: $0.2, to: $0.3) }
    }

    /// 媒体池素材快照（v0.9.9 ⑤-1）：只存路径/元数据，不存像素。旧工程缺键
    /// 时由 Store 从时间线片段重建。
    struct SourceRef: Codable, Equatable, Sendable {
        var path: String
        var displayName: String
        var duration: Double
        var hasVideo: Bool
        var width: Double?
        var height: Double?
        var displayWidth: Double?
        var displayHeight: Double?
        var frameRate: Double = 0
        var isStill: Bool = false
        var addedAt: Date = Date()
        /// 素材文件大小（v0.9.39 V-11）：旧工程缺键 nil；nil 时不编码保持旧输出。
        var fileSizeBytes: Int64? = nil

        private enum CodingKeys: String, CodingKey {
            case path, displayName, duration, hasVideo
            case width, height, displayWidth, displayHeight
            case frameRate, isStill, addedAt, fileSizeBytes
        }

        init(path: String, displayName: String, duration: Double, hasVideo: Bool,
             width: Double? = nil, height: Double? = nil,
             displayWidth: Double? = nil, displayHeight: Double? = nil,
             frameRate: Double = 0, isStill: Bool = false,
             addedAt: Date = Date(), fileSizeBytes: Int64? = nil) {
            self.path = path
            self.displayName = displayName
            self.duration = duration
            self.hasVideo = hasVideo
            self.width = width
            self.height = height
            self.displayWidth = displayWidth
            self.displayHeight = displayHeight
            self.frameRate = frameRate
            self.isStill = isStill
            self.addedAt = addedAt
            self.fileSizeBytes = fileSizeBytes
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            path = try c.decode(String.self, forKey: .path)
            displayName = try c.decode(String.self, forKey: .displayName)
            duration = try c.decode(Double.self, forKey: .duration)
            hasVideo = try c.decode(Bool.self, forKey: .hasVideo)
            width = try c.decodeIfPresent(Double.self, forKey: .width)
            height = try c.decodeIfPresent(Double.self, forKey: .height)
            displayWidth = try c.decodeIfPresent(Double.self, forKey: .displayWidth)
            displayHeight = try c.decodeIfPresent(Double.self, forKey: .displayHeight)
            frameRate = try c.decodeIfPresent(Double.self, forKey: .frameRate) ?? 0
            isStill = try c.decodeIfPresent(Bool.self, forKey: .isStill) ?? false
            addedAt = try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? Date()
            fileSizeBytes = try c.decodeIfPresent(Int64.self, forKey: .fileSizeBytes)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(path, forKey: .path)
            try c.encode(displayName, forKey: .displayName)
            try c.encode(duration, forKey: .duration)
            try c.encode(hasVideo, forKey: .hasVideo)
            try c.encodeIfPresent(width, forKey: .width)
            try c.encodeIfPresent(height, forKey: .height)
            try c.encodeIfPresent(displayWidth, forKey: .displayWidth)
            try c.encodeIfPresent(displayHeight, forKey: .displayHeight)
            try c.encode(frameRate, forKey: .frameRate)
            try c.encode(isStill, forKey: .isStill)
            try c.encode(addedAt, forKey: .addedAt)
            try c.encodeIfPresent(fileSizeBytes, forKey: .fileSizeBytes)
        }
    }

    struct Project: Codable, Equatable {
        var title: String = "未命名工程"
        /// 媒体池（v0.9.9 ⑤-1）：nil = 旧工程，打开时从 clips 重建。
        var sources: [SourceRef]? = nil
        /// 标记/章节（v0.8.89）：时间线位置（秒）+ 名字。
        var markers: [Marker] = []
        /// 工程画布（v0.8.90）：nil = **自动**（按首段视频素材，旧行为；旧工程
        /// 缺键解码为 nil，导出字节不变）。
        var canvas: Canvas? = nil
        /// 整条混音的响度目标（LUFS，v0.8.90；nil = 不启用）。导出时两遍：先测混音
        /// 再整体加增益（预览不应用）。
        var loudnessTarget: Double? = nil
        /// 多机位组（v0.9.11 ⑤-1）：nil = 旧工程/未建组；拍平后仍保留，
        /// 用户可改切点后重建。Optional 保证旧 `.dtl` 解码安全。
        var multicam: MulticamCore.Group? = nil
        var tracks: [TimelineCore.Track] = [
            Track(kind: .text, name: "文字"),
            Track(kind: .video, name: "主视频"),
            Track(kind: .audio, name: "音频 1"),
        ]
        /// 项目内轨道混音方案（v0.9.30 ⑤-1）：nil = 旧工程/无方案；封装保留
        /// 未知/损坏条目的 opaque 内容，编码时原位写回。
        var mixSnapshots: VideoMixSnapshotCollection? = nil
        /// 时间线导出范围（v0.9.46 V-18）：绝对秒；两端齐备且合法才生效。
        /// Optional + decodeIfPresent：旧 `.dtl` 缺键为 nil（全片导出）。
        var rangeStart: Double? = nil
        var rangeEnd: Double? = nil
        /// 工程内自定义调色 Look（v0.9.47 V-19）：Optional；无 Look 时不写键。
        var colorLooks: [ColorLook]? = nil

        private enum CodingKeys: String, CodingKey {
            case title, sources, markers, canvas, loudnessTarget, multicam, tracks, mixSnapshots
            case rangeStart, rangeEnd, colorLooks
        }

        init(title: String = "未命名工程",
             sources: [SourceRef]? = nil,
             markers: [Marker] = [],
             canvas: Canvas? = nil,
             loudnessTarget: Double? = nil,
             multicam: MulticamCore.Group? = nil,
             tracks: [TimelineCore.Track] = [
                 Track(kind: .text, name: "文字"),
                 Track(kind: .video, name: "主视频"),
                 Track(kind: .audio, name: "音频 1"),
             ],
             mixSnapshots: VideoMixSnapshotCollection? = nil,
             rangeStart: Double? = nil,
             rangeEnd: Double? = nil,
             colorLooks: [ColorLook]? = nil) {
            self.title = title
            self.sources = sources
            self.markers = markers
            self.canvas = canvas
            self.loudnessTarget = loudnessTarget
            self.multicam = multicam
            self.tracks = tracks
            self.mixSnapshots = mixSnapshots
            self.rangeStart = rangeStart
            self.rangeEnd = rangeEnd
            self.colorLooks = ColorLookCore.sanitized(colorLooks)
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            title = try c.decodeIfPresent(String.self, forKey: .title) ?? "未命名工程"
            sources = try c.decodeIfPresent([SourceRef].self, forKey: .sources)
            markers = try c.decodeIfPresent([Marker].self, forKey: .markers) ?? []
            canvas = try c.decodeIfPresent(Canvas.self, forKey: .canvas)
            loudnessTarget = try c.decodeIfPresent(Double.self, forKey: .loudnessTarget)
            multicam = try c.decodeIfPresent(MulticamCore.Group.self, forKey: .multicam)
            tracks = try c.decodeIfPresent([TimelineCore.Track].self, forKey: .tracks) ?? [
                Track(kind: .text, name: "文字"),
                Track(kind: .video, name: "主视频"),
                Track(kind: .audio, name: "音频 1"),
            ]
            mixSnapshots = try c.decodeIfPresent(VideoMixSnapshotCollection.self,
                                                 forKey: .mixSnapshots)
            rangeStart = try c.decodeIfPresent(Double.self, forKey: .rangeStart)
            rangeEnd = try c.decodeIfPresent(Double.self, forKey: .rangeEnd)
            colorLooks = ColorLookCore.sanitized(try? c.decodeIfPresent([ColorLook].self, forKey: .colorLooks))
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(title, forKey: .title)
            try c.encodeIfPresent(sources, forKey: .sources)
            try c.encode(markers, forKey: .markers)
            try c.encodeIfPresent(canvas, forKey: .canvas)
            try c.encodeIfPresent(loudnessTarget, forKey: .loudnessTarget)
            try c.encodeIfPresent(multicam, forKey: .multicam)
            try c.encode(tracks, forKey: .tracks)
            try c.encodeIfPresent(mixSnapshots, forKey: .mixSnapshots)
            try c.encodeIfPresent(rangeStart, forKey: .rangeStart)
            try c.encodeIfPresent(rangeEnd, forKey: .rangeEnd)
            try c.encodeIfPresent(ColorLookCore.sanitized(colorLooks), forKey: .colorLooks)
        }
    }

    // MARK: - 构图（v0.8.90）

    enum FitMode: String, Codable, CaseIterable, Sendable {
        case fit, fill, stretch
    }

    /// 裁切边（源画面比例）。各边 0…`maxEdge`，**对边之和必须 < 0.5**（裁完还有画面）。
    struct CropEdges: Codable, Equatable, Sendable {
        var left: Double = 0
        var top: Double = 0
        var right: Double = 0
        var bottom: Double = 0

        static let maxEdge = 0.45

        var isValid: Bool {
            [left, top, right, bottom].allSatisfy { $0 >= 0 && $0 <= Self.maxEdge }
                && left + right < 0.5 && top + bottom < 0.5
        }

        var isEmpty: Bool { left == 0 && top == 0 && right == 0 && bottom == 0 }

        /// 裁切后的源区域（像素）。
        func rect(width: Double, height: Double) -> (x: Double, y: Double, width: Double, height: Double) {
            (left * width, top * height,
             max(1, width * (1 - left - right)), max(1, height * (1 - top - bottom)))
        }
    }

    /// 构图缩放（纯函数，harness 可测）：裁切后区域（已按旋转换向）→ 渲染尺寸。
    /// fit 取两边比例的 min（留边）、fill 取 max（铺满裁边）、stretch 各自缩放。
    static func framingScales(region: (width: Double, height: Double),
                              render: (width: Double, height: Double),
                              fit: FitMode) -> (x: Double, y: Double) {
        guard region.width > 0, region.height > 0, render.width > 0, render.height > 0 else {
            return (1, 1)
        }
        let sx = render.width / region.width
        let sy = render.height / region.height
        switch fit {
        case .fit: let scale = min(sx, sy); return (scale, scale)
        case .fill: let scale = max(sx, sy); return (scale, scale)
        case .stretch: return (sx, sy)
        }
    }

    // MARK: - 标题动画（v0.8.90）

    /// 标题入场动画（作用在前 0.8s；淡入淡出仍由烘焙管线负责）。
    enum TitleAnimation: String, Codable, CaseIterable, Sendable {
        case none, typewriter, slideUp, pop
    }

    // MARK: - 转场库（v0.8.90）

    /// 转场类型：前片段尾部与后片段交叠期间的效果。dissolve = 后层淡入（旧行为）。
    enum TransitionType: String, Codable, CaseIterable, Sendable {
        case dissolve, dipToBlack, dipToWhite, wipeLeft, wipeRight, pushUp, pushDown, zoom

        /// 转场期间指令底色（闪黑/闪白的中点全透明时露出来）；nil = 画布底色。
        var backgroundColor: (red: Double, green: Double, blue: Double)? {
            switch self {
            case .dipToBlack: return (0, 0, 0)
            case .dipToWhite: return (1, 1, 1)
            default: return nil
            }
        }

        var needsWipe: Bool { self == .wipeLeft || self == .wipeRight }
    }

    /// 转场在进度 `progress`（0…1）时两层的状态。偏移以画布宽/高为单位（push），
    /// 擦除比例 = 后层露出的宽度占比（从左/右起），缩放只作用于后层（zoom）。
    struct TransitionFrame: Equatable, Sendable {
        var outgoingOpacity: Double = 1
        var incomingOpacity: Double = 1
        var incomingOffsetX: Double = 0
        var incomingOffsetY: Double = 0
        var outgoingOffsetX: Double = 0
        var outgoingOffsetY: Double = 0
        var incomingScale: Double = 1
        var incomingWipe: Double?
        var incomingOffset: (x: Double, y: Double) { (incomingOffsetX, incomingOffsetY) }
        var outgoingOffset: (x: Double, y: Double) { (outgoingOffsetX, outgoingOffsetY) }
    }

    /// 纯函数（harness 可测）。
    static func transitionFrame(_ type: TransitionType, progress raw: Double) -> TransitionFrame {
        let p = max(0, min(1, raw.isFinite ? raw : 0))
        var frame = TransitionFrame()
        switch type {
        case .dissolve:
            frame.incomingOpacity = p
        case .dipToBlack, .dipToWhite:
            // 前半把前层压没、后半把后层起来；中点两层全透明 → 露底色。
            frame.outgoingOpacity = p < 0.5 ? 1 - 2 * p : 0
            frame.incomingOpacity = p < 0.5 ? 0 : 2 * p - 1
        case .wipeLeft, .wipeRight:
            frame.incomingWipe = p
        case .pushUp:
            frame.incomingOffsetY = 1 - p
            frame.outgoingOffsetY = -p
        case .pushDown:
            frame.incomingOffsetY = -(1 - p)
            frame.outgoingOffsetY = p
        case .zoom:
            frame.incomingScale = 1 + 0.3 * (1 - p)
            frame.incomingOpacity = p
        }
        return frame
    }

    /// 直接改片段的入场转场类型（**不走 upsertClip**：转场交叠形成后，右片段与左片段
    /// 重叠，upsertClip 会把它当冲突拒绝——E2E 实测后写类型全部丢失）。找不到 → nil。
    static func setIncomingTransition(_ project: Project, clipID: UUID,
                                      type: TransitionType?) -> Project? {
        var updated = project
        for index in updated.tracks.indices {
            if let clipIndex = updated.tracks[index].clips.firstIndex(where: { $0.id == clipID }) {
                updated.tracks[index].clips[clipIndex].incomingTransition = type
                return updated
            }
        }
        return nil
    }

    /// 擦除矩形（有效源坐标）：从左/右起露出 `fraction` 的宽度；≥1 = 全露（nil）。
    static func wipeRect(fraction: Double?, type: TransitionType,
                         width: Double, height: Double) -> (x: Double, y: Double, width: Double, height: Double)? {
        guard let fraction, type.needsWipe, fraction < 1 else { return nil }
        let w = max(1, width * max(0, fraction))
        return type == .wipeLeft ? (0, 0, w, height) : (width - w, 0, w, height)
    }

    // MARK: - 出片配方（v0.8.90）

    /// 出片配方：画幅 + 构图 + 转场 + 标题样式 + 响度 + 导出预设的一组设置。
    /// `applying(_:to:)` **只改设置、不重排时间线**（幂等、可撤销）。
    struct Recipe: Codable, Equatable, Identifiable, Sendable {
        var id: UUID = UUID()
        var name: String
        var canvas: Canvas?
        /// 应用到所有视频片段的适配模式（nil = 不动）。
        var fit: FitMode?
        /// 相邻视频片段之间的转场（nil = 不动；overlap 秒）。
        var transition: TransitionType?
        var transitionOverlap: Double = 0.8
        /// 应用到**尚未设样式**的文字片段（nil = 不动）。
        var title: TitleStyle?
        /// 整条混音响度（LUFS；nil = 不动）。
        var loudnessTarget: Double?
        /// 导出预设名（存在才选中；nil = 不动）。
        var exportPreset: String?

        static func builtIn(named name: String) -> Recipe? {
            builtins.first { $0.name == name || $0.id.uuidString == name }
        }

        /// 内置四款：竖屏社媒 / 播客视频 / 产品演示 / YouTube 1080p。
        static let builtins: [Recipe] = [
            Recipe(id: UUID(uuidString: "A0B0C0D0-0000-4000-8000-000000000001")!,
                   name: "vertical-social", canvas: .vertical, fit: .fill,
                   transition: .dipToBlack, transitionOverlap: 0.6,
                   title: TitleStyle.applying(preset: .verticalCover, to: nil).withAnimation(.pop),
                   loudnessTarget: -14, exportPreset: "H.264 1080p"),
            Recipe(id: UUID(uuidString: "A0B0C0D0-0000-4000-8000-000000000002")!,
                   name: "podcast-video", canvas: .hd1080, fit: .fit,
                   transition: .dissolve, transitionOverlap: 0.8,
                   title: TitleStyle.applying(preset: .lowerThird, to: nil),
                   loudnessTarget: -16, exportPreset: "H.264 1080p"),
            Recipe(id: UUID(uuidString: "A0B0C0D0-0000-4000-8000-000000000003")!,
                   name: "product-demo", canvas: .hd1080, fit: .fill,
                   transition: .wipeLeft, transitionOverlap: 0.5,
                   title: TitleStyle.applying(preset: .title, to: nil).withAnimation(.slideUp),
                   loudnessTarget: -14, exportPreset: "HEVC 1080p"),
            Recipe(id: UUID(uuidString: "A0B0C0D0-0000-4000-8000-000000000004")!,
                   name: "youtube-1080p", canvas: .hd1080, fit: .fit,
                   transition: .dissolve, transitionOverlap: 0.8,
                   title: TitleStyle.applying(preset: .title, to: nil),
                   loudnessTarget: -14, exportPreset: "H.264 1080p"),
        ]
    }

    /// 把配方应用到工程（纯函数）：返回新工程与导出预设名（配方给了但找不到的预设 → nil）。
    static func applying(_ recipe: Recipe, to project: Project,
                         presetExists: (String) -> Bool) -> (project: Project, exportPreset: String?) {
        var updated = project
        if let canvas = recipe.canvas { updated.canvas = canvas.clamped() }
        if let target = recipe.loudnessTarget {
            updated.loudnessTarget = clampLoudnessTarget(target)
        }
        // 转场先做（交叠形成后再改 fit 会被 upsertClip 拒绝 → 直写数组）
        if let type = recipe.transition, recipe.transitionOverlap >= 0.1 {
            for track in updated.tracks where track.kind == .video {
                let sorted = track.clips.sorted { $0.start < $1.start }
                for pair in zip(sorted, sorted.dropFirst()) {
                    guard abs(pair.0.end - pair.1.start) < 0.05 else { continue }   // 只给相邻片段加
                    if let overlapped = setCrossDissolve(updated, leftID: pair.0.id,
                                                          rightID: pair.1.id, overlap: recipe.transitionOverlap),
                       let typed = setIncomingTransition(overlapped, clipID: pair.1.id, type: type) {
                        updated = typed
                    }
                }
            }
        }
        // 构图 / 标题：直写数组（片段此时可能已交叠）
        for trackIndex in updated.tracks.indices {
            for clipIndex in updated.tracks[trackIndex].clips.indices {
                if updated.tracks[trackIndex].kind == .video, let fit = recipe.fit {
                    updated.tracks[trackIndex].clips[clipIndex].fit = fit
                }
                if updated.tracks[trackIndex].kind == .text, let title = recipe.title,
                   updated.tracks[trackIndex].clips[clipIndex].titleStyle == nil {
                    updated.tracks[trackIndex].clips[clipIndex].titleStyle = title.clamped()
                }
            }
        }
        let preset = recipe.exportPreset.flatMap { presetExists($0) ? $0 : nil }
        return (updated, preset)
    }

    // MARK: - 响度（v0.8.90）

    /// 响度目标钳制（LUFS）：−40…−5；非有限值 → nil。
    static func clampLoudnessTarget(_ value: Double?) -> Double? {
        guard let value, value.isFinite else { return nil }
        return min(-5, max(-40, value))
    }

    // MARK: - 混合模式（v0.8.90）

    /// 图层与下方内容的混合方式（与 ImagePro 同名同义；normal = source-over）。
    enum BlendMode: String, Codable, CaseIterable, Sendable {
        case normal, multiply, screen, overlay, darken, lighten, add, softLight, hardLight
    }

    // MARK: - 工程画布（v0.8.90）

    /// 工程画布：渲染尺寸、帧率、背景色。片段一律**适配**进画布（fit：等比、
    /// 居中、留边），所以横屏素材进竖屏画布只会留边，不会被拉伸。
    struct Canvas: Codable, Equatable, Sendable {
        var width: Int
        var height: Int
        /// 24/25/30/50/60；其余值在 `clamped()` 里归到最近档。
        var frameRate: Int
        /// 背景色 `#RRGGBB`（留边区域）或 `"transparent"` 哨兵；nil = 黑。
        var background: String?

        static let frameRates: [Int] = [24, 25, 30, 50, 60]
        static let minEdge = 256
        static let maxEdge = 8192

        static let hd1080 = Canvas(width: 1920, height: 1080, frameRate: 30, background: nil)
        static let uhd4K = Canvas(width: 3840, height: 2160, frameRate: 30, background: nil)
        static let vertical = Canvas(width: 1080, height: 1920, frameRate: 30, background: nil)
        static let square = Canvas(width: 1080, height: 1080, frameRate: 30, background: nil)

        /// 预设名（别名大小写不敏感）：1080p / 4k / vertical（9:16）/ square（1:1）。
        static func preset(named name: String) -> Canvas? {
            switch name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "1080p", "hd", "hd1080", "1920x1080": return .hd1080
            case "4k", "uhd", "uhd4k", "2160p": return .uhd4K
            case "vertical", "9:16", "portrait", "1080x1920": return .vertical
            case "square", "1:1", "1080x1080": return .square
            default: return nil
            }
        }

        /// 钳到合法值：边长偶数且 256…8192、帧率归到最近档、背景色规范化
        /// （非法色 → nil = 黑）。
        func clamped() -> Canvas {
            var updated = self
            updated.width = Self.clampEdge(width)
            updated.height = Self.clampEdge(height)
            updated.frameRate = Self.nearestFrameRate(frameRate)
            updated.background = Self.normalizedBackground(background)
            return updated
        }

        /// 边长取偶：**向上**取（1081→1082，不丢像素），再钳到 256…8192。
        static func clampEdge(_ value: Int) -> Int {
            max(minEdge, min(maxEdge, (value + 1) / 2 * 2))
        }

        static func nearestFrameRate(_ value: Int) -> Int {
            guard value > 0 else { return 30 }
            return frameRates.min { abs($0 - value) < abs($1 - value) } ?? 30
        }

        /// `#RRGGBB` 规范化；`"transparent"`（大小写不敏感）归一为小写哨兵；空/非法 → nil。
        static func normalizedBackground(_ hex: String?) -> String? {
            guard let raw = hex?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty else { return nil }
            if raw.lowercased() == "transparent" { return "transparent" }
            var text = raw
            if text.hasPrefix("#") { text.removeFirst() }
            guard text.count == 6, text.allSatisfy(\.isHexDigit) else { return nil }
            return "#" + text.uppercased()
        }

        /// 背景是否为透明哨兵（大小写不敏感）。
        var isTransparent: Bool {
            background?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "transparent"
        }

        var backgroundIsTransparent: Bool { isTransparent }

        /// 背景色的 0…1 分量（黑/透明 = nil）。
        var backgroundComponents: (red: Double, green: Double, blue: Double)? {
            guard !isTransparent, var hex = background else { return nil }
            if hex.hasPrefix("#") { hex.removeFirst() }
            guard hex.count == 6 else { return nil }
            var value: UInt64 = 0
            guard Scanner(string: hex).scanHexInt64(&value) else { return nil }
            return (Double((value >> 16) & 0xFF) / 255, Double((value >> 8) & 0xFF) / 255,
                    Double(value & 0xFF) / 255)
        }

        /// 新工程首次添加视频时**采纳素材画幅**：边长取偶数（封顶 maxEdge）、帧率
        /// 归档（23.976→24、29.97→30；0/未知 → 30）。非法尺寸 → nil。
        static func adopted(width: Int, height: Int, frameRate: Double) -> Canvas? {
            guard width > 0, height > 0 else { return nil }
            let rate = frameRate > 0 ? Int(frameRate.rounded()) : 30
            return Canvas(width: evenCapped(width), height: evenCapped(height),
                          frameRate: nearestFrameRate(rate), background: nil)
        }

        static func evenCapped(_ value: Int) -> Int {
            max(2, min(maxEdge, (value + 1) / 2 * 2))
        }

        /// 导出尺寸：`presetHeight` 是**短边**目标（横竖屏一致；0 = 画布原尺寸），
        /// **只缩不放**——预设比画布大时按画布原尺寸导出。
        func exportSize(presetHeight: Int) -> (width: Int, height: Int) {
            let short = min(width, height)
            guard presetHeight > 0, presetHeight < short else { return (width, height) }
            let scale = Double(presetHeight) / Double(short)
            return (Self.even(Double(width) * scale), Self.even(Double(height) * scale))
        }

        static func even(_ value: Double) -> Int {
            max(2, Int((value / 2).rounded()) * 2)
        }

        var isPortrait: Bool { height > width }
    }

    /// 定格（v0.8.90）：在 `time` 处切开所在片段，插入一段静帧片段（`imageURL`，时长
    /// `duration`），同轨上从该时刻起的片段整体后移（ripple）。返回新工程与定格片段
    /// id；`time` 不在任何视频片段的可切位置 → nil。
    static func freezeFrame(in project: Project, at time: Double, duration: Double,
                            imageURL: URL) -> (project: Project, clipID: UUID)? {
        guard duration >= minClipDuration else { return nil }
        var target: (track: Track, clip: Clip)?
        for track in project.tracks where track.kind == .video {
            if let hit = track.clips.first(where: {
                $0.start + minClipDuration < time && $0.end - minClipDuration > time
            }) {
                target = (track, hit)
                break
            }
        }
        guard let (track, clip) = target,
              let split = splitClip(project, clipID: clip.id, at: time) else { return nil }
        var updated = split
        let still = Clip(start: time, duration: duration, sourceURL: imageURL,
                         label: clip.label, speed: 1, volume: 0, isStill: true)
        guard let index = updated.tracks.firstIndex(where: { $0.id == track.id }) else { return nil }
        for clipIndex in updated.tracks[index].clips.indices
        where updated.tracks[index].clips[clipIndex].start >= time - 1e-6 {
            updated.tracks[index].clips[clipIndex].start += duration
        }
        updated.tracks[index].clips.append(still)
        updated.tracks[index].clips.sort { $0.start < $1.start }
        return (updated, still.id)
    }

    /// 图片序列（v0.9.23 ⑤-2）：把 frames 以 1/fps 的等长 still 片段首尾相接，
    /// 追加到指定视频轨末尾（一次返回新工程 = 调用方一步撤销）。
    static func appendImageSequence(_ project: Project, trackID: UUID, frames: [URL],
                                    fps: Double) -> Project? {
        guard let index = project.tracks.firstIndex(where: { $0.id == trackID }),
              project.tracks[index].kind == .video,
              !frames.isEmpty, fps >= 1, fps <= 60 else { return nil }
        var updated = project
        var start = updated.tracks[index].clips.map(\.end).max() ?? 0
        let duration = 1.0 / fps
        for url in frames {
            var clip = Clip(start: start, duration: duration, sourceURL: url,
                            label: url.lastPathComponent, speed: 1, volume: 0)
            clip.isStill = true
            updated.tracks[index].clips.append(clip)
            start += duration
        }
        updated.tracks[index].clips.sort { $0.start < $1.start }
        return updated
    }

    /// 按 id 原位改片段（任意字段），返回新工程；找不到 → nil。构图层等
    /// "改一两个字段"的入口都走它，避免每个字段写一个 set 函数。
    static func updateClip(in project: Project, clipID: UUID,
                           _ mutate: (inout Clip) -> Void) -> Project? {
        for track in project.tracks {
            if let index = track.clips.firstIndex(where: { $0.id == clipID }) {
                var updated = project
                var clip = track.clips[index]
                mutate(&clip)
                guard let next = upsertClip(updated, trackID: track.id, clip: clip) else { return nil }
                updated = next
                return updated
            }
        }
        return nil
    }

    /// 新工程首次插入视频**之前**的画布采纳判定（纯函数，harness 可测）：画布自动
    /// 且时间线还没有视频片段时才采纳——已含片段的旧工程永远不会被改画幅。
    static func canvasToAdopt(in project: Project, width: Int, height: Int,
                              frameRate: Double) -> Canvas? {
        guard project.canvas == nil,
              !project.tracks.contains(where: { $0.kind == .video && !$0.clips.isEmpty }) else {
            return nil
        }
        return Canvas.adopted(width: width, height: height, frameRate: frameRate)
    }

    // MARK: - 标记/章节（v0.8.89）

    struct Marker: Codable, Equatable, Identifiable, Sendable {
        var id: UUID = UUID()
        var time: Double
        var name: String = ""
    }

    /// 加标记（名字缺省 = "标记 N"；同位置去重）。
    static func addMarker(_ project: Project, at time: Double, name: String? = nil) -> Project {
        var updated = project
        let clamped = max(0, time)
        if updated.markers.contains(where: { abs($0.time - clamped) < 1e-3 }) { return updated }
        let fallback = "标记 \(updated.markers.count + 1)"
        updated.markers.append(Marker(time: clamped,
                                      name: (name?.isEmpty == false ? name! : fallback)))
        updated.markers.sort { $0.time < $1.time }
        return updated
    }

    @discardableResult
    static func removeMarker(_ project: Project, id: UUID) -> Project {
        var updated = project
        updated.markers.removeAll { $0.id == id }
        return updated
    }

    static func renameMarker(_ project: Project, id: UUID, name: String) -> Project? {
        guard let index = project.markers.firstIndex(where: { $0.id == id }) else { return nil }
        var updated = project
        updated.markers[index].name = name
        return updated
    }

    /// 章节文本（YouTube 风格 "MM:SS 名称"，按时间排序）。
    static func chaptersText(_ project: Project) -> String {
        project.markers.sorted { $0.time < $1.time }.map { marker in
            let total = Int(marker.time.rounded())
            return String(format: "%d:%02d %@", total / 60, total % 60, marker.name)
        }.joined(separator: "\n") + (project.markers.isEmpty ? "" : "\n")
    }

    // MARK: - 精剪：ripple delete / ripple trim / roll / slip（v0.8.89）

    /// 删除片段并把**同轨后续片段整体前移**（不留空档）。
    static func rippleDelete(_ project: Project, clipID: UUID) -> Project? {
        guard let (track, clip) = clip(project, withID: clipID) else { return nil }
        var updated = project
        guard let trackIndex = updated.tracks.firstIndex(where: { $0.id == track.id }) else { return nil }
        updated.tracks[trackIndex].clips.removeAll { $0.id == clipID }
        for index in updated.tracks[trackIndex].clips.indices
        where updated.tracks[trackIndex].clips[index].start >= clip.start - 1e-6 {
            updated.tracks[trackIndex].clips[index].start =
                max(0, updated.tracks[trackIndex].clips[index].start - clip.duration)
        }
        updated.tracks[trackIndex].clips.sort { $0.start < $1.start }
        return updated
    }

    /// 从任意轨道移除一个时间线区间（`exceptTrackID` 不动）：区间后的片段
    /// 左移、区间内的片段裁掉或拆开。智能剪辑用它让字幕/音频轨跟随视频 ripple。
    static func removeTimelineRange(_ project: Project, range: ClosedRange<Double>,
                                    exceptTrackID: UUID?) -> Project {
        let a = range.lowerBound
        let b = range.upperBound
        guard b > a else { return project }
        let epsilon = 1e-6
        var updated = project
        for ti in updated.tracks.indices where updated.tracks[ti].id != exceptTrackID {
            var out: [Clip] = []
            for clip in updated.tracks[ti].clips {
                let start = clip.start
                let end = clip.end
                if end <= a + epsilon { out.append(clip); continue }
                if start >= b - epsilon {
                    var shifted = clip
                    shifted.start = max(0, start - (b - a))
                    out.append(shifted)
                    continue
                }
                if start >= a - epsilon && end <= b + epsilon { continue }
                if start < a - epsilon && end > b + epsilon {
                    // 跨删除区：左段保留，右段接到 a（源内入点跳过删除时长）。
                    var left = clip
                    left.duration = a - start
                    left.keyframes = rebased(left.keyframes, by: 0, duration: left.duration)
                    out.append(left)
                    var right = clip
                    right.id = UUID()
                    right.start = a
                    right.sourceStart = clip.sourceStart + (b - start)
                    right.duration = end - b
                    right.keyframes = rebased(clip.keyframes, by: b - start,
                                              duration: right.duration)
                    out.append(right)
                    continue
                }
                if start < a - epsilon {
                    var trimmed = clip
                    trimmed.duration = a - start
                    trimmed.keyframes = rebased(trimmed.keyframes, by: 0,
                                                duration: trimmed.duration)
                    out.append(trimmed)
                    continue
                }
                // 起点在删除区内、尾部在区间后：左端收到 a，源内入点跳过删除段。
                var shifted = clip
                let delta = b - start
                shifted.start = a
                shifted.sourceStart = clip.sourceStart + delta
                shifted.duration = end - b
                shifted.keyframes = rebased(clip.keyframes, by: delta,
                                            duration: shifted.duration)
                out.append(shifted)
            }
            updated.tracks[ti].clips = out.sorted { $0.start < $1.start }
        }
        return updated
    }

    /// 智能剪辑的单段删除（v0.9.3 件 5-1）：把 `range` 从指定片段上切掉并
    /// ripple。头段 / 尾段 / 中间段三种情况都走 split + rippleDelete；
    /// 区间贴边不足一个最短片段、或拆分失败返回 nil。
    static func smartCutDelete(_ project: Project, clipID: UUID,
                               range: ClosedRange<Double>) -> Project? {
        guard let (track, clip) = clip(project, withID: clipID) else { return nil }
        let a = range.lowerBound
        let b = range.upperBound
        guard b - a > minClipDuration else { return nil }
        let epsilon = 1e-6
        if a <= clip.start + epsilon {
            // 头：切掉 [clip.start, b]（左段 = 原 id），ripple 后右段顶到片头。
            guard b < clip.end - minClipDuration,
                  let split = splitClip(project, clipID: clipID, at: b),
                  let ripped = rippleDelete(split, clipID: clipID) else { return nil }
            return removeTimelineRange(ripped, range: range, exceptTrackID: track.id)
        }
        if b >= clip.end - epsilon {
            // 尾：切掉 [a, clip.end]（右段是新 id）。
            guard a > clip.start + minClipDuration,
                  let split = splitClip(project, clipID: clipID, at: a),
                  let right = split.tracks.first(where: { $0.id == track.id })?
                    .clips.first(where: { abs($0.start - a) < epsilon && $0.id != clipID }),
                  let ripped = rippleDelete(split, clipID: right.id)
            else { return nil }
            return removeTimelineRange(ripped, range: range, exceptTrackID: track.id)
        }
        // 中间：先切 b 再切 a，删中间段。
        guard let splitB = splitClip(project, clipID: clipID, at: b),
              let splitA = splitClip(splitB, clipID: clipID, at: a),
              let middle = splitA.tracks.first(where: { $0.id == track.id })?
                .clips.first(where: { abs($0.start - a) < epsilon && $0.id != clipID }),
              let ripped = rippleDelete(splitA, clipID: middle.id)
        else { return nil }
        return removeTimelineRange(ripped, range: range, exceptTrackID: track.id)
    }

    /// 尾部裁切 + 后续同轨片段跟着位移（ripple trim）。
    static func rippleTrim(_ project: Project, clipID: UUID, newDuration: Double) -> Project? {
        guard let (track, clip) = clip(project, withID: clipID),
              newDuration >= minClipDuration else { return nil }
        let delta = newDuration - clip.duration
        var updated = project
        guard let trackIndex = updated.tracks.firstIndex(where: { $0.id == track.id }),
              let clipIndex = updated.tracks[trackIndex].clips.firstIndex(where: { $0.id == clipID }) else {
            return nil
        }
        var trimmed = updated.tracks[trackIndex].clips[clipIndex]
        trimmed.duration = newDuration
        trimmed.keyframes = rebased(trimmed.keyframes, by: 0, duration: newDuration)
        updated.tracks[trackIndex].clips[clipIndex] = trimmed
        for index in updated.tracks[trackIndex].clips.indices
        where updated.tracks[trackIndex].clips[index].id != clipID
            && updated.tracks[trackIndex].clips[index].start >= clip.end - 1e-6 {
            updated.tracks[trackIndex].clips[index].start =
                max(0, updated.tracks[trackIndex].clips[index].start + delta)
        }
        updated.tracks[trackIndex].clips.sort { $0.start < $1.start }
        return updated
    }

    /// Roll：移动两段之间的剪辑点。left 时长 +delta，right 起点/入点 +delta。
    static func rollEditPoint(_ project: Project, leftID: UUID, delta: Double) -> Project? {
        guard let (track, left) = clip(project, withID: leftID),
              let right = track.clips.filter({ $0.start > left.start + 1e-6 })
                .min(by: { $0.start < $1.start }) else { return nil }
        guard abs(right.start - left.end) < 1e-3 else { return nil }   // 必须相邻
        let newLeftDuration = left.duration + delta
        let newRightDuration = right.duration - delta
        let newRightSource = right.sourceStart + delta * max(right.speed, 0.01)
        guard newLeftDuration >= minClipDuration, newRightDuration >= minClipDuration,
              newRightSource >= 0 else { return nil }
        var updated = project
        guard let trackIndex = updated.tracks.firstIndex(where: { $0.id == track.id }),
              let leftIndex = updated.tracks[trackIndex].clips.firstIndex(where: { $0.id == left.id }),
              let rightIndex = updated.tracks[trackIndex].clips.firstIndex(where: { $0.id == right.id }) else {
            return nil
        }
        updated.tracks[trackIndex].clips[leftIndex].duration = newLeftDuration
        updated.tracks[trackIndex].clips[leftIndex].keyframes =
            rebased(left.keyframes, by: 0, duration: newLeftDuration)
        updated.tracks[trackIndex].clips[rightIndex].start = right.start + delta
        updated.tracks[trackIndex].clips[rightIndex].duration = newRightDuration
        updated.tracks[trackIndex].clips[rightIndex].sourceStart = newRightSource
        updated.tracks[trackIndex].clips[rightIndex].keyframes =
            rebased(right.keyframes, by: delta, duration: newRightDuration)
        return updated
    }

    /// Slip：只改源内入点（起点/时长不动）。`maxSourceStart` 由调用方按素材时长给出。
    static func slip(_ project: Project, clipID: UUID, delta: Double,
                     maxSourceStart: Double? = nil) -> Project? {
        guard let (track, clip) = clip(project, withID: clipID), clip.sourceURL != nil else { return nil }
        var updated = project
        guard let trackIndex = updated.tracks.firstIndex(where: { $0.id == track.id }),
              let clipIndex = updated.tracks[trackIndex].clips.firstIndex(where: { $0.id == clipID }) else {
            return nil
        }
        let upper = max(0, maxSourceStart ?? (clip.sourceStart + max(0, delta)))
        let next = min(max(0, clip.sourceStart + delta), upper)
        guard abs(next - clip.sourceStart) > 1e-6 else { return nil }
        updated.tracks[trackIndex].clips[clipIndex].sourceStart = next
        return updated
    }

    // MARK: - 查询

    // MARK: - 时间线导出范围（v0.9.46 V-18）

    /// 有效时间线范围（两端齐备且合法）；无效/缺失 = nil（全片导出）。
    static func projectRange(_ project: Project) -> (start: Double, end: Double)? {
        TimelineRangeCore.effective(start: project.rangeStart, end: project.rangeEnd,
                                    duration: projectDuration(project))
    }

    static func withRange(_ project: Project, start: Double, end: Double) -> Project {
        var updated = project
        updated.rangeStart = start
        updated.rangeEnd = end
        return updated
    }

    static func clearingRange(_ project: Project) -> Project {
        var updated = project
        updated.rangeStart = nil
        updated.rangeEnd = nil
        return updated
    }

    static func projectDuration(_ project: Project) -> Double {
        project.tracks.flatMap { $0.clips }.map { $0.end }.max() ?? 0
    }

    static func track(_ project: Project, withID id: UUID) -> TimelineCore.Track? {
        project.tracks.first { $0.id == id }
    }

    static func clip(_ project: Project, withID id: UUID) -> (TimelineCore.Track, Clip)? {
        for track in project.tracks {
            if let clip = track.clips.first(where: { $0.id == id }) {
                return (track, clip)
            }
        }
        return nil
    }

    static func isOverlapping(_ a: Clip, _ b: Clip) -> Bool {
        a.start < b.end - 1e-6 && b.start < a.end - 1e-6
    }

    /// 目标轨道上（除自身外）是否与既有片段冲突。
    static func hasConflict(_ project: Project, clipID: UUID, trackID: UUID,
                            start: Double, duration: Double) -> Bool {
        guard let target = track(project, withID: trackID) else { return true }
        let candidate = Clip(id: clipID, start: start, duration: duration)
        return target.clips.contains { $0.id != clipID && isOverlapping(candidate, $0) }
    }

    // MARK: - 操作（失败返回 nil = 保持原状）

    static func upsertClip(_ project: Project, trackID: UUID, clip: Clip) -> Project? {
        guard !hasConflict(project, clipID: clip.id, trackID: trackID,
                           start: clip.start, duration: clip.duration),
              clip.duration >= minClipDuration else { return nil }
        var project = project
        guard let index = project.tracks.firstIndex(where: { $0.id == trackID }) else { return nil }
        var track = project.tracks[index]
        track.clips.removeAll { $0.id == clip.id }
        track.clips.append(clip)
        track.clips.sort { $0.start < $1.start }
        project.tracks[index] = track
        return project
    }

    // MARK: - 联动组（v0.9.23 ⑤-1）

    /// 把一组片段设为同一联动组（≥2 条且都存在，否则 nil）。
    static func linkClips(_ project: Project, ids: [UUID]) -> Project? {
        var unique: [UUID] = []
        for id in ids where !unique.contains(id) && clip(project, withID: id) != nil {
            unique.append(id)
        }
        guard unique.count >= 2 else { return nil }
        let linkID = UUID()
        var updated = project
        for index in updated.tracks.indices {
            for clipIndex in updated.tracks[index].clips.indices
            where unique.contains(updated.tracks[index].clips[clipIndex].id) {
                updated.tracks[index].clips[clipIndex].linkID = linkID
            }
        }
        return updated
    }

    /// 解散 clip 所在的整组（所有同 linkID 的片段清回独立）。
    static func unlinkClips(_ project: Project, clipID: UUID) -> Project {
        guard let (_, clip) = clip(project, withID: clipID), let linkID = clip.linkID else {
            return project
        }
        var updated = project
        for index in updated.tracks.indices {
            for clipIndex in updated.tracks[index].clips.indices
            where updated.tracks[index].clips[clipIndex].linkID == linkID {
                updated.tracks[index].clips[clipIndex].linkID = nil
            }
        }
        return updated
    }

    /// 与 clipID 同组的所有片段 id（含自身；未联动 = 空）。
    static func linkedIDs(_ project: Project, clipID: UUID) -> [UUID] {
        guard let (_, clip) = clip(project, withID: clipID), let linkID = clip.linkID else {
            return []
        }
        return project.tracks.flatMap(\.clips).filter { $0.linkID == linkID }.map(\.id)
    }

    /// 同组的完整片段（含自身；未联动 = 空）。
    private static func linkedGroup(_ project: Project, clipID: UUID) -> [Clip] {
        guard let (_, clip) = clip(project, withID: clipID), let linkID = clip.linkID else {
            return []
        }
        return project.tracks.flatMap(\.clips).filter { $0.linkID == linkID }
    }

    private static func groupMembers(_ clips: [Clip]) -> [LinkedClipCore.Member] {
        clips.map {
            LinkedClipCore.Member(id: $0.id, start: $0.start, duration: $0.duration,
                                  sourceStart: $0.sourceStart, minDuration: minClipDuration)
        }
    }

    /// 把整组从工程里摘出来再逐个落位——组内成员改位时不会互相挡冲突。
    private static func stagingWithout(_ project: Project, ids: Set<UUID>) -> Project {
        var staging = project
        for index in staging.tracks.indices {
            staging.tracks[index].clips.removeAll { ids.contains($0.id) }
        }
        return staging
    }

    static func moveClip(_ project: Project, clipID: UUID, toTrack trackID: UUID,
                         start newStart: Double) -> Project? {
        guard let (origin, clip) = clip(project, withID: clipID) else { return nil }
        // 跨轨移动要求同类别（视频片段进音频轨没有意义）。
        guard track(project, withID: trackID)?.kind == origin.kind else { return nil }
        let group = linkedGroup(project, clipID: clipID)
        if group.count > 1 {
            guard let plans = LinkedClipCore.move(members: groupMembers(group),
                                                  anchorID: clipID, newStart: newStart) else {
                return nil
            }
            var updated = stagingWithout(project, ids: Set(group.map(\.id)))
            for member in group {
                guard let plan = plans.first(where: { $0.id == member.id }) else { return nil }
                let destination: UUID
                if member.id == clipID {
                    destination = trackID
                } else if let (memberTrack, _) = TimelineCore.clip(project, withID: member.id) {
                    destination = memberTrack.id
                } else { return nil }
                var copy = member
                copy.start = plan.start
                guard let next = upsertClip(updated, trackID: destination, clip: copy) else {
                    return nil
                }
                updated = next
            }
            return updated
        }
        var moved = clip
        moved.start = max(0, newStart)
        return upsertClip(project, trackID: trackID, clip: moved)
    }

    /// 裁边：newStart/newDuration 任传其一；sourceStart 随左缘联动（不越源头）。
    /// 联动组：同一裁量应用到整组，钳到组内最紧约束（最短时长/时间线 0 点/源入点 0）。
    static func trimClip(_ project: Project, clipID: UUID,
                         newStart: Double? = nil, newDuration: Double? = nil) -> Project? {
        guard let (originTrack, clip) = clip(project, withID: clipID) else { return nil }
        let group = linkedGroup(project, clipID: clipID)
        if group.count > 1 {
            let members = groupMembers(group)
            let plans: [LinkedClipCore.Plan]?
            if let newStart {
                plans = LinkedClipCore.trimLeft(members: members, anchorID: clipID,
                                                newStart: newStart)
            } else if let newDuration {
                plans = LinkedClipCore.trimRight(members: members, anchorID: clipID,
                                                 newDuration: newDuration)
            } else {
                return project
            }
            guard let plans else { return nil }
            var updated = stagingWithout(project, ids: Set(group.map(\.id)))
            for member in group {
                guard let plan = plans.first(where: { $0.id == member.id }),
                      let (memberTrack, _) = TimelineCore.clip(project, withID: member.id) else {
                    return nil
                }
                var copy = member
                let timeDelta = plan.start - member.start
                copy.start = plan.start
                copy.duration = plan.duration
                copy.sourceStart = plan.sourceStart
                if newStart != nil {
                    copy.keyframes = rebased(member.keyframes, by: timeDelta,
                                             duration: plan.duration)
                } else if newDuration != nil {
                    copy.keyframes = rebased(member.keyframes, by: 0, duration: plan.duration)
                }
                guard let next = upsertClip(updated, trackID: memberTrack.id, clip: copy) else {
                    return nil
                }
                updated = next
            }
            return updated
        }
        var trimmed = clip
        if let newStart {
            let delta = max(0, newStart) - clip.start
            trimmed.sourceStart = max(0, clip.sourceStart + delta)
            trimmed.start = max(0, newStart)
            trimmed.duration = clip.duration - (trimmed.start - clip.start)
            trimmed.keyframes = rebased(clip.keyframes, by: delta,
                                        duration: trimmed.duration)
        }
        if let newDuration {
            trimmed.duration = newDuration
            trimmed.keyframes = rebased(trimmed.keyframes, by: 0, duration: newDuration)
        }
        guard trimmed.duration >= minClipDuration else { return nil }
        return upsertClip(project, trackID: originTrack.id, clip: trimmed)
    }

    /// 播放头处分割：左右两段（右段 sourceStart 顺延）；不落在片段内返回 nil。
    /// 联动组：跨越切点的同组成员成对分裂——左段留原组，右段共享一个新 linkID。
    static func splitClip(_ project: Project, clipID: UUID, at time: Double) -> Project? {
        guard let (track, clip) = clip(project, withID: clipID),
              time > clip.start + minClipDuration,
              time < clip.end - minClipDuration else { return nil }
        let group = linkedGroup(project, clipID: clipID)
        let newLinkID: UUID? = group.count > 1 ? UUID() : nil
        let leftDuration = time - clip.start
        var left = clip
        left.duration = leftDuration
        left.keyframes = rebased(clip.keyframes, by: 0, duration: leftDuration)
        var right = clip
        right.id = UUID()
        right.start = time
        right.duration = clip.end - time
        right.sourceStart = clip.sourceStart + leftDuration
        right.keyframes = rebased(clip.keyframes, by: leftDuration, duration: right.duration)
        if let newLinkID { right.linkID = newLinkID }
        var project = project
        guard let index = project.tracks.firstIndex(where: { $0.id == track.id }) else { return nil }
        project.tracks[index].clips.removeAll { $0.id == clipID }
        project.tracks[index].clips.append(contentsOf: [left, right])
        project.tracks[index].clips.sort { $0.start < $1.start }
        if let newLinkID {
            for member in group where member.id != clipID {
                guard time > member.start + minClipDuration,
                      time < member.end - minClipDuration,
                      let (memberTrack, _) = TimelineCore.clip(project, withID: member.id),
                      let memberTrackIndex = project.tracks.firstIndex(where: {
                          $0.id == memberTrack.id
                      }),
                      let memberIndex = project.tracks[memberTrackIndex].clips.firstIndex(
                          where: { $0.id == member.id }) else { continue }
                let memberLeftDuration = time - member.start
                var mLeft = member
                mLeft.duration = memberLeftDuration
                mLeft.keyframes = rebased(member.keyframes, by: 0,
                                          duration: memberLeftDuration)
                var mRight = member
                mRight.id = UUID()
                mRight.start = time
                mRight.duration = member.end - time
                mRight.sourceStart = member.sourceStart + memberLeftDuration
                mRight.linkID = newLinkID
                mRight.keyframes = rebased(member.keyframes, by: memberLeftDuration,
                                           duration: mRight.duration)
                project.tracks[memberTrackIndex].clips.remove(at: memberIndex)
                project.tracks[memberTrackIndex].clips.append(contentsOf: [mLeft, mRight])
                project.tracks[memberTrackIndex].clips.sort { $0.start < $1.start }
            }
        }
        return project
    }

    @discardableResult
    static func deleteClip(_ project: Project, clipID: UUID) -> Project {
        deleteClips(project, ids: [clipID])
    }

    static func addTrack(_ project: Project, kind: TrackKind) -> Project {
        var project = project
        let sameKindCount = project.tracks.filter { $0.kind == kind }.count
        let name: String
        switch kind {
        case .audio: name = "音频 \(sameKindCount + 1)"
        case .video: name = "视频 \(sameKindCount + 1)"
        case .text: name = "文字 \(sameKindCount + 1)"
        }
        project.tracks.append(Track(kind: kind, name: name))
        return project
    }

    @discardableResult
    static func removeTrack(_ project: Project, trackID: UUID) -> Project {
        var project = project
        // 主视频轨保留（至少一条视频轨是导出的前提）；文字/音频可删。
        guard let track = track(project, withID: trackID), track.kind != .video else { return project }
        project.tracks.removeAll { $0.id == trackID }
        return project
    }

    /// 新建片段（素材插入）：起点=播放头，与既有片段冲突则顺延到空位。
    static func makeInsertStart(project: Project, trackID: UUID,
                                at playhead: Double, duration: Double) -> Double {
        guard let target = track(project, withID: trackID) else { return max(0, playhead) }
        var start = max(0, playhead)
        // 片段按起点升序：顺延到 A.end 不会与更早的片段冲突，向后逐个避让即可。
        for clip in target.clips.sorted(by: { $0.start < $1.start }) {
            if isOverlapping(Clip(start: start, duration: duration), clip) {
                start = clip.end
            }
        }
        return start
    }

    // MARK: - 片段效果（v0.8.27 剪辑深化批）

    /// 改速度：**时间线时长不变**（画面节奏变了、占的排程不变），源消耗按
    /// 倍率换算；源消耗超出源长则拒绝（返回 nil）。
    static func setSpeed(_ project: Project, clipID: UUID, speed: Double) -> Project? {
        guard let (track, clip) = clip(project, withID: clipID), clip.sourceURL != nil else { return nil }
        let clamped = min(4, max(0.25, speed))
        guard clip.duration * clamped <= clip.duration * 4 else { return nil }
        var updated = clip
        updated.speed = clamped
        return upsertClip(project, trackID: track.id, clip: updated)
    }

    /// 音量/淡变（音频与视频轨的伴音都走同一入口；钳制在 Clip 属性里做）。
    static func setAudioEffects(_ project: Project, clipID: UUID,
                                volume: Double? = nil, fadeIn: Double? = nil,
                                fadeOut: Double? = nil) -> Project? {
        guard let (track, clip) = clip(project, withID: clipID) else { return nil }
        var updated = clip
        if let volume { updated.volume = min(2, max(0, volume)) }
        if let fadeIn { updated.fadeIn = max(0, fadeIn) }
        if let fadeOut { updated.fadeOut = max(0, fadeOut) }
        return upsertClip(project, trackID: track.id, clip: updated)
    }

    // MARK: - 撤销（快照栈，纯函数部分）

    /// 撤销栈辅助：压栈前判重（连续同状态不重复压）。上限由调用方管。
    static func shouldPushUndo(_ stack: [Project], _ project: Project) -> Bool {
        stack.last != project
    }

    // MARK: - 转场（v0.8.27 剪辑深化批二）

    /// 转场 = 视频轨上**相邻两片段的交叠**（交叉溶解）：右片段的入点提前
    /// overlap 秒。设置转场不改变两片段总时长——左片段不动、右片段前移
    /// overlap 并同步截短（源消耗不变，靠裁右片段的时间线时长）。
    /// 合法性：两片段同一视频轨、左片段尾部余量 ≥ overlap、右片段时长余量
    /// ≥ overlap、与更早/更晚的片段不产生新冲突。
    static func setCrossDissolve(_ project: Project, leftID: UUID, rightID: UUID,
                                 overlap: Double) -> Project? {
        guard overlap >= 0.1 else {
            // overlap 归零 = 移除转场：右片段推回贴住左片段尾部，后续片段
            // 随右片段一起移动（保持相对间隙，不留黑缝）。
            guard let (lt, left) = clip(project, withID: leftID),
                  let (rt, right) = clip(project, withID: rightID),
                  lt.id == rt.id else { return nil }
            return shiftClipAndFollowers(project, trackID: rt.id, clip: right,
                                         newStart: left.end)
        }
        guard let (lt, left) = clip(project, withID: leftID),
              let (rt, right) = clip(project, withID: rightID),
              lt.id == rt.id, lt.kind == .video,
              overlap <= left.duration / 2, overlap <= right.duration / 2 else { return nil }
        // 左片段尾部到右片段起点的余量必须够交叠（相邻=余量 0 不够；重叠布局
        // 本来就非法）。交叠直接把右片段左移：newRightStart = left.end - overlap，
        // 要求不与更早的片段冲突。
        let newRightStart = left.end - overlap
        guard newRightStart >= left.start + overlap else { return nil }
        // 不走 upsertClip（它把与左片段的交叠当冲突拒绝——转场交叠是唯一
        // 合法的重叠形态），直接改轨道；后续片段随右片段 ripple，避免
        // 中间片段后留下黑缝。
        return shiftClipAndFollowers(project, trackID: rt.id, clip: right,
                                     newStart: newRightStart,
                                     allowedOverlapWith: leftID)
    }

    private static func shiftClipAndFollowers(
        _ project: Project, trackID: UUID, clip: Clip,
        newStart: Double, allowedOverlapWith: UUID? = nil
    ) -> Project? {
        guard newStart >= 0, newStart.isFinite,
              let index = project.tracks.firstIndex(where: { $0.id == trackID })
        else { return nil }
        let delta = newStart - clip.start
        var clips = project.tracks[index].clips
        for i in clips.indices {
            if clips[i].id == clip.id {
                clips[i].start = newStart
            } else if clips[i].start > clip.start + 1e-6 {
                clips[i].start += delta
                guard clips[i].start >= 0 else { return nil }
            }
        }
        clips.sort { $0.start < $1.start }
        for i in 0..<clips.count {
            for j in (i + 1)..<clips.count {
                let a = clips[i], b = clips[j]
                if let allowed = allowedOverlapWith,
                   (a.id == allowed && b.id == clip.id)
                    || (b.id == allowed && a.id == clip.id) {
                    continue
                }
                if isOverlapping(a, b) { return nil }
            }
        }
        var project = project
        project.tracks[index].clips = clips
        return project
    }

    /// 查询：视频轨上某片段与后一片段的交叠（转场时长）；无则 0。
    static func crossDissolve(after clipID: UUID, in project: Project) -> Double {
        guard let (track, clip) = clip(project, withID: clipID), track.kind == .video,
              let next = track.clips.filter({ $0.start > clip.start + 1e-6 })
                  .min(by: { $0.start < $1.start }),
              clip.end > next.start + 1e-6 else { return 0 }
        return min(clip.end - next.start, next.duration / 2)
    }

    static let minTransitionDuration = 0.1
    static let maxTransitionDuration = 2.0

    /// 转场时长钳制（v0.9.6 件 ⑤）：0.1s…2s，且不超过两侧片段各自一半
    /// （`setCrossDissolve` 的合法性条件）。
    static func clampedTransitionDuration(_ desired: Double,
                                          left: Clip, right: Clip) -> Double {
        min(max(minTransitionDuration, desired), maxTransitionDuration,
            left.duration / 2, right.duration / 2)
    }

    /// 自动交叉淡化（v0.9.6 件 ⑤）：同轨相邻片段有交叠时，出片段尾 1→0、
    /// 入片段头 0→1。只在**该侧没有用户自动化**时给：有 envelope 整体跳过，
    /// 显式 fadeIn/fadeOut 各自跳过对应一侧。
    static func autoCrossfade(for clip: Clip, in project: Project)
        -> (incoming: Double, outgoing: Double) {
        guard clip.volumeEnvelope.isEmpty,
              let (track, _) = TimelineCore.clip(project, withID: clip.id),
              track.kind == .video else { return (0, 0) }
        let sorted = track.clips.sorted { $0.start < $1.start }
        guard let index = sorted.firstIndex(where: { $0.id == clip.id }) else { return (0, 0) }
        var incoming = 0.0
        var outgoing = 0.0
        if index > 0, clip.clampedFadeIn <= 0 {
            let previous = sorted[index - 1]
            let overlap = previous.end - clip.start
            if overlap > 1e-3 {
                incoming = min(overlap, clip.duration / 2)
            }
        }
        if index + 1 < sorted.count, clip.clampedFadeOut <= 0 {
            let next = sorted[index + 1]
            let overlap = clip.end - next.start
            if overlap > 1e-3 {
                outgoing = min(overlap, clip.duration / 2)
            }
        }
        return (incoming, outgoing)
    }

    /// 旋转：quarterTurns 顺时针步进（wrap 4）。
    static func rotate(_ project: Project, clipID: UUID, turns: Int) -> Project? {
        guard let (track, clip) = clip(project, withID: clipID) else { return nil }
        var updated = clip
        updated.quarterTurns = ((clip.quarterTurns + turns) % 4 + 4) % 4
        return upsertClip(project, trackID: track.id, clip: updated)
    }

    // MARK: - 调色（v0.8.89）

    /// 内置滤镜：**只是参数预设**——选中时把预设值写进各滑杆并记名；之后动任何
    /// 滑杆就变成 `.custom`。合成管线只看参数，不看名字。
    enum ColorPreset: String, Codable, CaseIterable, Sendable {
        case none, mono, warm, cool, film, clarity, custom

        /// 预设参数（相对中性值的偏移）。
        func parameters() -> (exposure: Double, contrast: Double, saturation: Double, warmth: Double,
                              tint: Double, highlights: Double, shadows: Double, sharpen: Double,
                              vignette: Double) {
            switch self {
            case .none, .custom: return (0, 0, 0, 0, 0, 0, 0, 0, 0)
            case .mono: return (0, 0.15, -1, 0, 0, 0, 0.1, 0, 0)
            case .warm: return (0.1, 0.05, 0.1, 0.45, 0.05, 0, 0.05, 0, 0)
            case .cool: return (0, 0.05, 0.05, -0.45, -0.05, 0.05, 0, 0, 0)
            case .film: return (-0.1, 0.25, -0.2, 0.2, 0.08, -0.2, 0.25, 0, 0.35)
            case .clarity: return (0.1, 0.2, 0.1, 0, 0, 0.1, -0.1, 0.45, 0)
            }
        }
    }

    /// 片段级调色：全部是"相对中性值的偏移"（0 = 不变），范围统一 ±1（曝光为 EV ±3）。
    /// 绿幕抠像参数（v0.9.5 件 5-1）：key 颜色 + 相似度/柔边/溢色抑制。
    /// Optional 存放（`Clip.chromaKey`），旧工程缺键解码为 nil。
    struct ChromaKey: Codable, Equatable, Sendable {
        var enabled: Bool = true
        /// key 颜色（#RRGGBB）。
        var colorHex: String = "#00FF00"
        /// 0…1：色度距离 ≤ similarity×0.5 完全透明。
        var similarity: Double = 0.4
        /// 0…1：透明→不透明的柔边宽度。
        var smoothness: Double = 0.1
        /// 0…1：主色通道溢色抑制强度。
        var spill: Double = 0.5

        func clamped() -> ChromaKey {
            var key = self
            key.similarity = min(1, max(0, similarity))
            key.smoothness = min(1, max(0, smoothness))
            key.spill = min(1, max(0, spill))
            if VideoChromaCore.Key(hex: colorHex) == nil { key.colorHex = "#00FF00" }
            return key
        }

        /// 纹理参数未变时预览/导出结果一致（缓存键）。
        var cacheKey: String {
            "\(colorHex.lowercased())|\(String(format: "%.3f", similarity))|"
                + "\(String(format: "%.3f", smoothness))|\(String(format: "%.3f", spill))"
        }
    }

    struct ColorGrade: Codable, Equatable, Sendable {
        /// 曝光（EV，−3…3）。
        var exposure: Double = 0
        /// 对比（−1…1 → CIColorControls 0…2）。
        var contrast: Double = 0
        /// 饱和（−1…1 → 0…2）。
        var saturation: Double = 0
        /// 色温（−1 冷 … +1 暖）。
        var warmth: Double = 0
        /// 色调（−1 绿 … +1 洋红）。
        var tint: Double = 0
        /// 高光（−1 压暗 … +1 提亮）。
        var highlights: Double = 0
        /// 阴影（−1 压暗 … +1 提亮）。
        var shadows: Double = 0
        /// 锐化（0…1）。
        var sharpen: Double = 0
        /// 暗角（0…1）。
        var vignette: Double = 0
        /// 记名的内置滤镜（只影响 UI 高亮）。
        var preset: ColorPreset = .none
        /// .cube LUT 文件路径（空 = 不用）。
        var lutPath: String = ""
        /// LUT 混合强度（0…1）。
        var lutIntensity: Double = 1

        /// 钳到合法范围；没有任何效果的分量归零。
        func clamped() -> ColorGrade {
            var g = self
            g.exposure = min(3, max(-3, exposure))
            let bounded: [WritableKeyPath<ColorGrade, Double>] = [
                \ColorGrade.contrast, \ColorGrade.saturation, \ColorGrade.warmth,
                \ColorGrade.tint, \ColorGrade.highlights, \ColorGrade.shadows,
            ]
            for keyPath in bounded {
                g[keyPath: keyPath] = min(1, max(-1, g[keyPath: keyPath]))
            }
            g.sharpen = min(1, max(0, sharpen))
            g.vignette = min(1, max(0, vignette))
            g.lutIntensity = min(1, max(0, lutIntensity))
            return g
        }

        /// 全部中性且没有 LUT = 不调色（合成走内置路径）。
        var isNeutral: Bool {
            exposure == 0 && contrast == 0 && saturation == 0 && warmth == 0 && tint == 0
                && highlights == 0 && shadows == 0 && sharpen == 0 && vignette == 0
                && (lutPath.isEmpty || lutIntensity == 0)
        }

        /// 规范化：钳制；中性则 nil（保证"没调色"的工程不进自定义合成器）。
        static func normalize(_ grade: ColorGrade?) -> ColorGrade? {
            guard let grade else { return nil }
            let clamped = grade.clamped()
            return clamped.isNeutral ? nil : clamped
        }

        /// 套内置滤镜：预设值写进各滑杆并记名（LUT 不动）。
        static func applying(preset: ColorPreset, to grade: ColorGrade?) -> ColorGrade {
            var g = grade ?? ColorGrade()
            let p = preset.parameters()
            g.exposure = p.exposure; g.contrast = p.contrast; g.saturation = p.saturation
            g.warmth = p.warmth; g.tint = p.tint; g.highlights = p.highlights
            g.shadows = p.shadows; g.sharpen = p.sharpen; g.vignette = p.vignette
            g.preset = preset
            return g
        }

        /// 改任一滑杆 = 自定义（去掉预设名）。
        mutating func slide(_ keyPath: WritableKeyPath<ColorGrade, Double>, to value: Double) {
            self[keyPath: keyPath] = value
            preset = .custom
        }
    }

    /// `.cube` 3D LUT（纯逻辑：解析 → 顶点数组；CI 数据在 ColorGrading 组装）。
    /// 只认标准顺序（红最快、绿次之、蓝最慢）；1D LUT 展开成对角 3D 立方体。
    struct ColorLUT: Equatable, Sendable {
        var title: String
        var dimension: Int
        /// RGBA Float 顶点，按 CIColorCube 顺序：index = (b·n + g)·n + r。
        var rgba: [Float]
        var domainMin: Double
        var domainMax: Double

        enum ParseError: Error, Equatable {
            case missingSize, unsupportedSize(Int), badLine(Int), wrongCount(expected: Int, got: Int)
        }

        static let minDimension = 2
        static let maxDimension = 64

        /// `.cube` 文本写出（v0.9.28 ⑤-1）：标准头 + 红最快顶点顺序，
        /// 每行 `%.6f %.6f %.6f`；TITLE 去引号/换行/控制字符、限 60 字。
        /// dimension 非法或 rgba 数量不匹配返回空串（调用方已验证）。
        static func cubeText(title: String, dimension: Int, rgba: [Float]) -> String {
            guard (minDimension...maxDimension).contains(dimension) else { return "" }
            let cubeCount = dimension * dimension * dimension
            guard rgba.count >= cubeCount * 4 else { return "" }
            let safeTitle = sanitizedCubeTitle(title)
            var lines: [String] = []
            lines.reserveCapacity(cubeCount + 4)
            lines.append("TITLE \"\(safeTitle)\"")
            lines.append("LUT_3D_SIZE \(dimension)")
            lines.append("DOMAIN_MIN 0 0 0")
            lines.append("DOMAIN_MAX 1 1 1")
            let posix = Locale(identifier: "en_US_POSIX")
            for index in 0..<cubeCount {
                let base = index * 4
                let r = min(1, max(0, Double(rgba[base])))
                let g = min(1, max(0, Double(rgba[base + 1])))
                let b = min(1, max(0, Double(rgba[base + 2])))
                lines.append(String(format: "%.6f %.6f %.6f", locale: posix, r, g, b))
            }
            return lines.joined(separator: "\n") + "\n"
        }

        /// TITLE 清理：去双引号/常见空白控制字符与 #（会截断 parser 注释），
        /// trim 后限 60 字符；空标题回退 Desire Grade。
        static func sanitizedCubeTitle(_ raw: String) -> String {
            var out = ""
            for ch in raw {
                if ch == "\"" || ch == "#" || ch.isNewline || ch == "\t" || ch == "\0" {
                    out.append(" ")
                } else {
                    out.append(ch)
                }
            }
            var trimmed = out.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            if trimmed.count > 60 {
                trimmed = String(trimmed.prefix(60))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return trimmed.isEmpty ? "Desire Grade" : trimmed
        }

        /// 解析 .cube 文本。
        static func parse(_ text: String) -> Result<ColorLUT, ParseError> {
            var size3D = 0, size1D = 0
            var title = ""
            var domainMin = 0.0, domainMax = 1.0
            var values: [Double] = []
            for (index, rawLine) in text.components(separatedBy: .newlines).enumerated() {
                // omittingEmptySubsequences 必须 false：整行注释以 # 开头，默认会把空前缀丢掉、
                // 把注释正文当成数据行。
                let line = rawLine.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
                    .first.map(String.init)?
                    .trimmingCharacters(in: .whitespaces) ?? ""
                guard !line.isEmpty else { continue }
                let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
                guard let head = parts.first else { continue }
                let upper = head.uppercased()
                switch upper {
                case "TITLE":
                    title = parts.dropFirst().joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                case "LUT_3D_SIZE":
                    size3D = Int(parts.count > 1 ? parts[1] : "") ?? 0
                case "LUT_1D_SIZE":
                    size1D = Int(parts.count > 1 ? parts[1] : "") ?? 0
                case "DOMAIN_MIN":
                    let v = parts.dropFirst().compactMap { Double($0) }
                    if v.count == 3 { domainMin = v[0] }
                case "DOMAIN_MAX":
                    let v = parts.dropFirst().compactMap { Double($0) }
                    if v.count == 3 { domainMax = v[0] }
                default:
                    let numbers = parts.compactMap { Double($0) }
                    guard numbers.count == 3 else { return .failure(.badLine(index + 1)) }
                    values.append(contentsOf: numbers)
                }
            }
            if size3D > 0 {
                guard size3D <= maxDimension else { return .failure(.unsupportedSize(size3D)) }
                let expected = size3D * size3D * size3D
                guard values.count == expected * 3 else {
                    return .failure(.wrongCount(expected: expected, got: values.count / 3))
                }
                return .success(build(values: values, dimension: size3D, title: title,
                                      domainMin: domainMin, domainMax: domainMax))
            }
            if size1D > 0 {
                guard size1D <= maxDimension else { return .failure(.unsupportedSize(size1D)) }
                guard values.count == size1D * 3 else {
                    return .failure(.wrongCount(expected: size1D, got: values.count / 3))
                }
                // 1D：输入强度 → RGB；展开成 n³ 对角立方体 cube[r,g,b] = (LUT[r].r, LUT[g].g, LUT[b].b)
                var expanded: [Double] = []
                expanded.reserveCapacity(size1D * size1D * size1D * 3)
                for b in 0..<size1D {
                    for g in 0..<size1D {
                        for r in 0..<size1D {
                            expanded.append(values[r * 3])
                            expanded.append(values[g * 3 + 1])
                            expanded.append(values[b * 3 + 2])
                        }
                    }
                }
                return .success(build(values: expanded, dimension: size1D, title: title,
                                      domainMin: domainMin, domainMax: domainMax))
            }
            return .failure(.missingSize)
        }

        /// 浮点三元组 → RGBA 顶点（红最快）。
        private static func build(values: [Double], dimension: Int, title: String,
                                  domainMin: Double, domainMax: Double) -> ColorLUT {
            var rgba = [Float]()
            rgba.reserveCapacity(dimension * dimension * dimension * 4)
            // 输出值原样存储；输入域（DOMAIN_MIN/MAX）由管线在查表前折算（见 ColorGrading）。
            for index in 0..<(values.count / 3) {
                for channel in 0..<3 {
                    rgba.append(Float(min(1, max(0, values[index * 3 + channel]))))
                }
                rgba.append(1)
            }
            return ColorLUT(title: title, dimension: dimension, rgba: rgba,
                            domainMin: domainMin, domainMax: domainMax)
        }

        /// 单位 LUT（输入 = 输出）：E2E 的"identity 差异 ≈ 0"对照用，也用于自检。
        static func identity(dimension: Int = 2) -> ColorLUT {
            let step = Double(dimension - 1)
            var values: [Double] = []
            for b in 0..<dimension {
                for g in 0..<dimension {
                    for r in 0..<dimension {
                        values.append(Double(r) / step)
                        values.append(Double(g) / step)
                        values.append(Double(b) / step)
                    }
                }
            }
            return build(values: values, dimension: dimension, title: "identity", domainMin: 0, domainMax: 1)
        }
    }

    /// 归一化目标（dBFS）：钳到 −30…0；nil = 关闭。
    static func setNormalize(_ project: Project, clipID: UUID, targetDBFS: Double?) -> Project? {
        guard let (track, clip) = clip(project, withID: clipID), clip.sourceURL != nil else { return nil }
        var updated = clip
        updated.normalizeDBFS = targetDBFS.map { min(0, max(-30, $0)) }
        return upsertClip(project, trackID: track.id, clip: updated)
    }

    /// 闪避：amountDB 钳到 −30…0；nil = 关闭。
    static func setDucking(_ project: Project, clipID: UUID, ducking: Clip.Ducking?) -> Project? {
        guard let (track, clip) = clip(project, withID: clipID), clip.sourceURL != nil else { return nil }
        var updated = clip
        if var value = ducking {
            value.amountDB = min(0, max(-30, value.amountDB))
            value.attack = min(2, max(0, value.attack))
            value.release = min(3, max(0, value.release))
            updated.ducking = value
        } else {
            updated.ducking = nil
        }
        return upsertClip(project, trackID: track.id, clip: updated)
    }

    /// 速度曲线：从当前 speed 线性过渡到 `to`（0.25…4；nil = 恒定）。
    static func setSpeedRamp(_ project: Project, clipID: UUID, to: Double?) -> Project? {
        guard let (track, clip) = clip(project, withID: clipID),
              track.kind == .video, clip.sourceURL != nil else { return nil }
        var updated = clip
        updated.speedRampTo = to.map { min(4, max(0.25, $0)) }
        return upsertClip(project, trackID: track.id, clip: updated)
    }

    /// 设置/清除片段调色（nil/中性 = 清除）。
    static func setColorGrade(_ project: Project, clipID: UUID,
                              grade: ColorGrade?) -> Project? {
        guard let (track, clip) = clip(project, withID: clipID) else { return nil }
        var updated = clip
        updated.colorGrade = ColorGrade.normalize(grade)
        return upsertClip(project, trackID: track.id, clip: updated)
    }

    /// 写去闪烁设置（v0.9.24 ⑤-1）；nil/strength≤0 清除。gains 由分析器写入。
    static func setDeflicker(_ project: Project, clipID: UUID,
                             settings: DeflickerSettings?) -> Project? {
        guard let (track, clip) = clip(project, withID: clipID) else { return nil }
        var updated = clip
        if let settings, settings.strength > 0.001 {
            var next = settings
            next.strength = min(1, max(0, settings.strength))
            next.sampleInterval = min(2, max(0.1, settings.sampleInterval))
            updated.deflicker = next
        } else {
            updated.deflicker = nil
        }
        return upsertClip(project, trackID: track.id, clip: updated)
    }

    /// 写绿幕参数；enabled=false / nil 都从自定义合成器里退出。
    static func setChromaKey(_ project: Project, clipID: UUID,
                             key: ChromaKey?) -> Project? {
        guard let (track, clip) = clip(project, withID: clipID) else { return nil }
        var updated = clip
        if let key, key.enabled {
            updated.chromaKey = key.clamped()
        } else {
            updated.chromaKey = nil
        }
        return upsertClip(project, trackID: track.id, clip: updated)
    }

    /// 有画面片段启用绿幕（决定走自定义合成器）。
    static func hasChromaKeys(_ project: Project) -> Bool {
        project.tracks.filter { $0.kind != .audio }
            .flatMap(\.clips)
            .contains { ($0.chromaKey?.enabled ?? false) }
    }

    /// 工程里是否有任何画面片段带调色（决定走自定义合成器）。
    static func hasColorGrades(_ project: Project) -> Bool {
        project.tracks.filter { $0.kind != .audio }
            .flatMap(\.clips)
            .contains { $0.colorGrade != nil }
    }

    /// 有片段用非普通混合模式（v0.8.90）。
    static func hasBlendModes(_ project: Project) -> Bool {
        project.tracks.filter { $0.kind != .audio }
            .flatMap(\.clips)
            .contains { ($0.blend ?? .normal) != .normal }
    }

    /// 是否必须走自定义合成器：调色、混合模式或绿幕任一存在。
    static func needsCustomCompositor(_ project: Project) -> Bool {
        hasColorGrades(project) || hasBlendModes(project) || hasChromaKeys(project)
    }

    // MARK: - 标题设计器（v0.8.89）

    /// 标题预设：像调色预设一样，选中时把参数写进各字段并记名（之后再改就变 `.custom`）。
    enum TitlePreset: String, Codable, CaseIterable, Sendable {
        case none, lowerThird, subtitle, title, verticalCover, custom
    }

    /// 文字片段的排版样式：字号/文本框宽度/位置都是**渲染尺寸的比例**（1080p 与 4K
    /// 同一份工程出片比例一致）。坐标原点左下（与 CG 绘制一致）。
    struct TitleStyle: Codable, Equatable, Sendable {
        /// 字体名（空 = 默认 PingFang SC）。
        var font: String = ""
        /// 字重：0 regular / 1 medium / 2 semibold / 3 bold。
        var weight: Int = 2
        /// 字号 = size × 渲染高度。
        var size: Double = 0.055
        /// 文字颜色（#RRGGBB）。
        var color: String = "#FFFFFF"
        /// 描边宽度（CTStrokeWidth，占字号百分比）：0 = 无描边，正 = 只描边，
        /// 负 = 填充+描边（标题一般用负值）。
        var strokeWidth: Double = 0
        var strokeColor: String = "#000000"
        /// 阴影不透明度（0…1；0 = 无阴影）。
        var shadow: Double = 0
        /// 背景不透明度（0…1；0 = 无背景）。
        var background: Double = 0
        var backgroundColor: String = "#000000"
        /// 背景内边距（相对字号）。
        var backgroundPadding: Double = 0.35
        enum Alignment: String, Codable, CaseIterable, Sendable {
            case leading, center, trailing
        }
        var alignment: Alignment = .center
        /// 锚点：x 按对齐方式取块中心/左/右，y 取文本块**底边**；都是画面比例。
        var positionX: Double = 0.5
        var positionY: Double = 0.08
        /// 文本框宽度上限（画面比例；超宽自动换行）。
        var maxWidth: Double = 0.84
        /// 位置与尺寸限制在 90% 安全区内。
        var safeArea: Bool = true
        /// 记名的预设（只影响 UI 高亮）。
        var preset: TitlePreset = .none
        /// 入场动画（v0.8.90）：nil = 无（淡入淡出照旧）。
        var animation: TitleAnimation? = nil

        /// 钳到合法范围。
        func clamped() -> TitleStyle {
            var t = self
            t.weight = min(3, max(0, weight))
            t.size = min(0.4, max(0.01, size))
            t.strokeWidth = min(20, max(-20, strokeWidth))
            t.shadow = min(1, max(0, shadow))
            t.background = min(1, max(0, background))
            t.backgroundPadding = min(2, max(0, backgroundPadding))
            t.positionX = min(1, max(0, positionX))
            t.positionY = min(1, max(0, positionY))
            t.maxWidth = min(1, max(0.1, maxWidth))
            return t
        }

        /// 选中预设时写入的参数（不动字体/颜色等外观项中的未定义部分——预设给出整套）。
        static func applying(preset: TitlePreset, to style: TitleStyle?) -> TitleStyle {
            var t = style ?? TitleStyle()
            switch preset {
            case .none, .custom:
                return t
            case .lowerThird:
                t.size = 0.05; t.weight = 2; t.color = "#FFFFFF"
                t.strokeWidth = 0; t.shadow = 0.5
                t.background = 0.55; t.backgroundColor = "#000000"; t.backgroundPadding = 0.4
                t.alignment = .leading; t.positionX = 0.1; t.positionY = 0.12
                t.maxWidth = 0.6; t.safeArea = true
            case .subtitle:
                t.size = 0.045; t.weight = 2; t.color = "#FFFFFF"
                t.strokeWidth = -4; t.strokeColor = "#000000"
                t.shadow = 0; t.background = 0
                t.alignment = .center; t.positionX = 0.5; t.positionY = 0.06
                t.maxWidth = 0.8; t.safeArea = true
            case .title:
                t.size = 0.12; t.weight = 3; t.color = "#FFFFFF"
                t.strokeWidth = 0; t.shadow = 0.6
                t.background = 0; t.alignment = .center
                t.positionX = 0.5; t.positionY = 0.42; t.maxWidth = 0.8; t.safeArea = true
            case .verticalCover:
                t.size = 0.09; t.weight = 3; t.color = "#FFFFFF"
                t.strokeWidth = 0; t.shadow = 0.4
                t.background = 0; t.alignment = .center
                t.positionX = 0.5; t.positionY = 0.52; t.maxWidth = 0.78; t.safeArea = true
            }
            t.preset = preset
            return t
        }

        /// 渲染缓存键的一部分：任一字段变了就要重烧小视频。
        func withAnimation(_ animation: TitleAnimation?) -> TitleStyle {
            var updated = self
            updated.animation = animation
            return updated
        }

        var cacheKey: String {
            [font, String(weight), String(format: "%.4f", size), color,
             String(format: "%.2f", strokeWidth), strokeColor,
             String(format: "%.3f", shadow), String(format: "%.3f", background), backgroundColor,
             String(format: "%.3f", backgroundPadding), alignment.rawValue,
             String(format: "%.4f", positionX), String(format: "%.4f", positionY),
             String(format: "%.4f", maxWidth), safeArea ? "1" : "0",
             (animation ?? .none).rawValue]
                .joined(separator: "|")
        }

        /// 文档默认样式（旧工程没有 titleStyle 时即此样式——与历史渲染一致：
        /// PingFang Semibold、白字黑描边 −3、底边 8%、宽 84%）。
        static let legacy = TitleStyle(strokeWidth: -3, strokeColor: "#000000",
                                       positionY: 0.08, maxWidth: 0.84)
    }

    /// 标题排版（纯逻辑，进 harness；**只用 Double，不引 CoreGraphics**——本文件
    /// 是 Foundation-only 的受测文件）：文本块尺寸 → 左下角绘制原点（画面比例锚点 +
    /// 90% 安全区钳制）。
    enum TitleLayoutCore {
        static let safeInset: Double = 0.05

        /// 返回文本块左下角（CG 绘制坐标，原点左下）。
        static func origin(blockWidth: Double, blockHeight: Double,
                           renderWidth: Double, renderHeight: Double,
                           style: TitleStyle) -> (x: Double, y: Double) {
            guard renderWidth > 0, renderHeight > 0 else { return (0, 0) }
            let w = blockWidth, h = blockHeight
            var x: Double
            switch style.alignment {
            case .leading: x = style.positionX * renderWidth
            case .center: x = style.positionX * renderWidth - w / 2
            case .trailing: x = style.positionX * renderWidth - w
            }
            var y = style.positionY * renderHeight
            if style.safeArea {
                let insetX = renderWidth * safeInset
                let insetY = renderHeight * safeInset
                x = min(max(x, insetX), max(insetX, renderWidth - w - insetX))
                y = min(max(y, insetY), max(insetY, renderHeight - h - insetY))
            } else {
                x = min(max(x, 0), max(0, renderWidth - w))
                y = min(max(y, 0), max(0, renderHeight - h))
            }
            return (x, y)
        }

        /// 文本框宽度（像素）：maxWidth × 渲染宽（不小于一个字宽以外的下限）。
        static func textBoxWidth(renderWidth: Double, style: TitleStyle) -> Double {
            max(16, renderWidth * style.maxWidth)
        }
    }

    // MARK: - 批量操作（多选）

    /// 批量删除：一组片段 id 一次移除（跨轨安全）。联动组（v0.9.23 ⑤-1）：
    /// 删组内任意一条会带上同组全部成员。
    static func deleteClips(_ project: Project, ids: [UUID]) -> Project {
        var expanded = Set(ids)
        let all = project.tracks.flatMap(\.clips)
        for id in ids {
            if let clip = all.first(where: { $0.id == id }), let linkID = clip.linkID {
                for other in all where other.linkID == linkID { expanded.insert(other.id) }
            }
        }
        var project = project
        for index in project.tracks.indices {
            project.tracks[index].clips.removeAll { expanded.contains($0.id) }
        }
        return project
    }

    /// 分割全部轨道（razor all）：播放头压着的每个片段各切一刀。
    static func splitAllAtPlayhead(_ project: Project, at time: Double) -> Project {
        var project = project
        for track in project.tracks {
            for clip in track.clips where time > clip.start + minClipDuration
                && time < clip.end - minClipDuration {
                if let split = splitClip(project, clipID: clip.id, at: time) {
                    project = split
                }
            }
        }
        return project
    }

    // MARK: - 贴齐（v0.8.28 批次一）

    /// 拖移候选的吸附：把 `time` 吸到容差内最近的参考点。参考点 = 播放头、
    /// 其他片段两端（不含正在拖的片段）、整秒刻度（仅缩放足够时）。
    /// 返回吸附后的时间；无命中原样返回。tolerance 与时间同单位（秒）。
    static func snapped(time: Double,
                        movingClipID: UUID?,
                        project: Project,
                        playhead: Double,
                        tolerance: Double,
                        snapToIntegers: Bool = true) -> Double {
        var candidates: [Double] = [playhead]
        for track in project.tracks {
            for clip in track.clips where clip.id != movingClipID {
                candidates.append(clip.start)
                candidates.append(clip.end)
            }
        }
        if snapToIntegers, tolerance >= 0.05 {
            let second = time.rounded()
            candidates.append(second)
        }
        var best = time
        var bestDistance = tolerance
        for candidate in candidates {
            let distance = abs(candidate - time)
            if distance < bestDistance {
                bestDistance = distance
                best = candidate
            }
        }
        return max(0, best)
    }

    /// 多选辅助：⇧/⌘ 点选的区间选择（同轨两片段之间全部选中）。
    static func clipIDs(in project: Project, between firstID: UUID, and secondID: UUID) -> [UUID] {
        guard let (firstTrack, first) = clip(project, withID: firstID),
              let (secondTrack, second) = clip(project, withID: secondID),
              firstTrack.id == secondTrack.id else { return [secondID] }
        let lower = min(first.start, second.start)
        let upper = max(first.end, second.end)
        return firstTrack.clips
            .filter { $0.end > lower - 1e-6 && $0.start < upper + 1e-6 }
            .map { $0.id }
    }
}

/// 轨道混音可闻判定（v0.9.29 ⑤-1）：纯逻辑，预览与导出共用。
/// 真值表：anySolo=false → audio/video 看 muted；anySolo=true → 只有 solo 轨可闻
/// （solo 覆盖 muted）；text 永不参与音频。anySolo 只由「有声且非空且 solo」触发。
nonisolated enum AudioMixCore {
    static func anySolo(in project: TimelineCore.Project) -> Bool {
        project.tracks.contains { track in
            (track.kind == .audio || track.kind == .video)
                && !track.clips.isEmpty
                && track.solo == true
        }
    }

    static func isAudible(track: TimelineCore.Track, anySolo: Bool) -> Bool {
        guard track.kind == .audio || track.kind == .video else { return false }
        if anySolo { return track.solo == true }
        return !track.muted
    }

    static func effectiveGainDB(track: TimelineCore.Track) -> Double {
        TimelineCore.clampTrackGainDB(track.gainDB ?? 0)
    }
}
