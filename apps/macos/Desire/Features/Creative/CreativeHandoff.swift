//
//  CreativeHandoff.swift
//  Desire
//
//  素材互通的纯逻辑（v0.8.91 件 10）：一类素材能去哪儿，以及一组图片进了 VideoPro
//  怎么排成幻灯片。"去向"表只有这一份——截图工具条、白板面板、贴图右键、图片右键、
//  ImagePro 导出菜单都按它出菜单；动作在 CreativeHandoffActions。
//  纯 Foundation、进 tests/run.sh。
//

import Foundation

nonisolated enum CreativeHandoff {
    /// 素材从哪来——决定哪些去向说得通。
    enum Source: CaseIterable, Equatable {
        /// 磁盘上的图片文件（下载目录、工作区、拖进来的文件）。
        case imageFile
        /// 刚截的图（内存里，带标注）。
        case screenshot
        /// 白板的一块（已渲染成 PNG）。
        case whiteboardBlock
        /// 白板整板。
        case whiteboardBoard
        /// ImagePro 里正在编辑的文档（导出面板）。
        case imageProDocument
        /// 剪贴板里的图片。
        case clipboardImage
    }

    /// 去向。rawValue 即桥 `/creative/handoff` 的 `destination`。
    enum Destination: String, CaseIterable, Identifiable {
        case imagePro, whiteboard, videoPro, pin, phone, saveAs
        var id: String { rawValue }
    }

    /// 去向表（顺序 = 菜单顺序）。`hasRemoteURL`：素材有 http(s) 地址才谈得上
    /// "发到手机"——手机通道只传文本与链接，不传文件。
    static func destinations(for source: Source, hasRemoteURL: Bool = false) -> [Destination] {
        var list: [Destination] = [.imagePro, .whiteboard, .videoPro, .pin, .phone, .saveAs]
        if !hasRemoteURL { list.removeAll { $0 == .phone } }
        switch source {
        case .imageFile:
            list.removeAll { $0 == .saveAs }         // 已经是文件
        case .whiteboardBlock, .whiteboardBoard:
            list.removeAll { $0 == .whiteboard }     // 人就在白板里
        case .imageProDocument:
            list.removeAll { $0 == .imagePro }       // 人就在 ImagePro 里
        case .screenshot, .clipboardImage:
            break
        }
        return list
    }

    /// 菜单条目：宿主已经把某去向做成一级按钮的（截图工具条的贴图/存储），用
    /// `excluding` 排掉，不在菜单里重复。
    static func menu(for source: Source, hasRemoteURL: Bool = false,
                     excluding: Set<Destination> = []) -> [Destination] {
        destinations(for: source, hasRemoteURL: hasRemoteURL).filter { !excluding.contains($0) }
    }

    /// 去向文案（英文源串，译文在 Localizable.xcstrings）。
    static func title(for destination: Destination) -> String {
        switch destination {
        case .imagePro: String(localized: "Edit with Desire")
        case .whiteboard: String(localized: "Add to Whiteboard")
        case .videoPro: String(localized: "Add to VideoPro")
        case .pin: String(localized: "Pin to Screen")
        case .phone: String(localized: "Send to Phone")
        case .saveAs: String(localized: "Save As…")
        }
    }

    // MARK: - 白板进 VideoPro

    /// 白板进 VideoPro 的两种成片模式。
    enum BoardMode: String, CaseIterable {
        /// 整板一张（带标题头的分享卡）。
        case whole
        /// 逐块一张：每块一个图片片段，排成幻灯片。
        case perBlock
    }

    /// 幻灯片的镜头运动（Ken Burns）：相邻两段方向不同，才看得出换了页。
    enum Motion: String, CaseIterable {
        case none, zoomIn, zoomOut, panLeft, panRight
    }

    /// 一张图在时间线上的排法。
    struct ClipPlan: Equatable {
        /// 片段时长（秒）。
        var duration: Double
        var motion: Motion
        /// 入点转场（VideoPro `TransitionType` 的 rawValue）；第一段没有前一段，为 nil。
        var transitionIn: String?
    }

    static let slideshowClipSeconds = 3.0
    static let slideshowTransition = "wipeLeft"
    static let slideshowOverlap = 0.5
    /// 运动镜头的缩放幅度：1 = 刚好放进画布，1.08 = 裁掉边缘 4%。
    static let kenBurnsScale = 1.08

    /// N 张图 → N 个图片片段的排法。`motion` 关掉只给时长与转场——验收做像素比对时
    /// 用它：运动镜头的中间帧已经缩放，和原图逐像素对不上。
    static func slideshowPlan(count: Int, motion: Bool = true,
                              clipSeconds: Double = slideshowClipSeconds) -> [ClipPlan] {
        guard count > 0 else { return [] }
        let cycle: [Motion] = [.zoomIn, .panLeft, .zoomOut, .panRight]
        return (0..<count).map { index in
            ClipPlan(duration: clipSeconds,
                     motion: motion ? cycle[index % cycle.count] : .none,
                     transitionIn: index == 0 ? nil : slideshowTransition)
        }
    }

    /// 关键帧表里的一个值：`property` 是 VideoPro 的属性名，`time` 是片段内相对秒数。
    struct Key: Equatable {
        var time: Double
        var property: String
        var value: Double
    }

    /// 运动镜头的关键帧（片段相对时间 0…duration）。`panOffset` 是画布像素，必须 ≤
    /// 缩放后每侧多出来的宽度（`panOffset(canvasWidth:)` 保证），否则会露出画布底。
    static func keyframes(for motion: Motion, duration: Double, panOffset: Double = 0) -> [Key] {
        let end = max(0, duration)
        let zoom = kenBurnsScale
        switch motion {
        case .none:
            return []
        case .zoomIn:
            return [Key(time: 0, property: "scale", value: 1), Key(time: end, property: "scale", value: zoom)]
        case .zoomOut:
            return [Key(time: 0, property: "scale", value: zoom), Key(time: end, property: "scale", value: 1)]
        case .panLeft:
            return [Key(time: 0, property: "scale", value: zoom),
                    Key(time: 0, property: "positionX", value: panOffset),
                    Key(time: end, property: "positionX", value: 0)]
        case .panRight:
            return [Key(time: 0, property: "scale", value: zoom),
                    Key(time: 0, property: "positionX", value: -panOffset),
                    Key(time: end, property: "positionX", value: 0)]
        }
    }

    /// 平移量 = 画布宽的 3%（≤ 缩放后每侧多出的 4%）。
    static func panOffset(canvasWidth: Double) -> Double {
        max(0, canvasWidth) * 0.03
    }
}
