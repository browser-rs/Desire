import CoreGraphics
import Foundation

/// 本地视频播放器悬浮控制条与捏合缩放窗口的纯几何（Foundation/CoreGraphics-only）。
///
/// - 悬浮控制条不存绝对坐标：持久化 [0,1] 归一化锚点（在可活动区内的比例），
///   位置随媒体区尺寸推导；拖动结束写回归一化锚点，窗口变化时自动夹紧回界。
/// - 捏合缩放给定手势起点基线（窗口/视频面/屏幕可见区/最小窗口）与累计
///   magnification（1 = 100%），返回保持窗口中心、夹紧屏幕与最小尺寸的窗口 frame。
nonisolated enum MediaPlayerControlCore {
    static let anchorDefaultsKey = "media.controlsAnchor"
    static let defaultAnchor = CGPoint(x: 0.5, y: 1.0)
    static let defaultAnchorRaw = "0.5,1.0"
    static let panelMargin: CGFloat = 12
    static let panelMaxWidth: CGFloat = 752
    static let panelMinWidth: CGFloat = 280
    static let pinchScaleFloor: CGFloat = 0.25
    static let pinchScaleCeiling: CGFloat = 3.0

    // MARK: - 悬浮控制条锚点

    static func clampAnchor(_ anchor: CGPoint) -> CGPoint {
        CGPoint(x: clampUnit(anchor.x, fallback: defaultAnchor.x),
                y: clampUnit(anchor.y, fallback: defaultAnchor.y))
    }

    /// `"x,y"` → 锚点；缺键/坏格式/非有限值回落默认（底部中央），越界夹紧。
    static func decodeAnchor(_ raw: String?) -> CGPoint {
        guard let raw else { return defaultAnchor }
        let parts = raw.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let x = Double(parts[0].trimmingCharacters(in: .whitespaces)),
              let y = Double(parts[1].trimmingCharacters(in: .whitespaces)),
              x.isFinite, y.isFinite else { return defaultAnchor }
        return clampAnchor(CGPoint(x: x, y: y))
    }

    static func encodeAnchor(_ anchor: CGPoint) -> String {
        let point = clampAnchor(anchor)
        return "\(Double(point.x)),\(Double(point.y))"
    }

    static func panelWidth(mediaWidth: CGFloat,
                           maxWidth: CGFloat = panelMaxWidth,
                           minWidth: CGFloat = panelMinWidth,
                           margin: CGFloat = panelMargin) -> CGFloat {
        let available = max(0, mediaWidth - margin * 2)
        return max(minWidth, min(maxWidth, available))
    }

    /// 锚点在「控制条可活动区」（媒体区减去控制条与边距）内的左上角。
    static func panelOrigin(panelSize: CGSize, mediaSize: CGSize,
                            anchor: CGPoint, margin: CGFloat = panelMargin) -> CGPoint {
        let a = clampAnchor(anchor)
        let availW = max(0, mediaSize.width - panelSize.width - margin * 2)
        let availH = max(0, mediaSize.height - panelSize.height - margin * 2)
        return CGPoint(x: margin + availW * a.x, y: margin + availH * a.y)
    }

    /// 拖动后的控制条左上角 → 归一化锚点（可活动区为 0 的轴回落默认值）。
    static func anchor(panelOrigin: CGPoint, panelSize: CGSize, mediaSize: CGSize,
                       margin: CGFloat = panelMargin) -> CGPoint {
        let availW = max(0, mediaSize.width - panelSize.width - margin * 2)
        let availH = max(0, mediaSize.height - panelSize.height - margin * 2)
        let x = availW > 0 ? (panelOrigin.x - margin) / availW : defaultAnchor.x
        let y = availH > 0 ? (panelOrigin.y - margin) / availH : defaultAnchor.y
        return clampAnchor(CGPoint(x: x, y: y))
    }

    // MARK: - 捏合缩放窗口

    /// 手势起点基线：窗口 frame、视频命中面尺寸、屏幕可见区与窗口最小尺寸。
    struct WindowZoomBaseline: Equatable {
        let frame: CGRect
        let surfaceSize: CGSize
        let visibleFrame: CGRect
        let minWindowSize: CGSize
        let chromeWidth: CGFloat
        let chromeHeight: CGFloat
    }

    struct WindowZoomResult: Equatable {
        let frame: CGRect
        let scale: CGFloat
    }

    static func zoomBaseline(frame: CGRect, surfaceSize: CGSize,
                             visibleFrame: CGRect, minWindowSize: CGSize) -> WindowZoomBaseline? {
        guard frame.width > 0, frame.height > 0,
              surfaceSize.width > 0, surfaceSize.height > 0 else { return nil }
        let chromeWidth = max(0, frame.width - surfaceSize.width)
        let chromeHeight = max(0, frame.height - surfaceSize.height)
        return WindowZoomBaseline(frame: frame, surfaceSize: surfaceSize,
                                  visibleFrame: visibleFrame, minWindowSize: minWindowSize,
                                  chromeWidth: chromeWidth, chromeHeight: chromeHeight)
    }

    /// `magnification` 为手势累计量（0.25 = 放大 25%）；返回夹紧后的 frame 与实际 scale。
    static func pinchedWindow(baseline: WindowZoomBaseline,
                              magnification: CGFloat) -> WindowZoomResult {
        let surfaceW = baseline.surfaceSize.width
        let surfaceH = baseline.surfaceSize.height
        let visible = baseline.visibleFrame
        let minWindow = baseline.minWindowSize

        var minScale = pinchScaleFloor
        minScale = max(minScale, (minWindow.width - baseline.chromeWidth) / surfaceW)
        minScale = max(minScale, (minWindow.height - baseline.chromeHeight) / surfaceH)

        var maxScale = pinchScaleCeiling
        if visible.width > 0 {
            maxScale = min(maxScale, (visible.width - baseline.chromeWidth) / surfaceW)
        }
        if visible.height > 0 {
            maxScale = min(maxScale, (visible.height - baseline.chromeHeight) / surfaceH)
        }
        maxScale = max(pinchScaleFloor, maxScale)
        minScale = min(maxScale, max(pinchScaleFloor, minScale))

        let desired = 1 + (magnification.isFinite ? magnification : 0)
        let scale = min(max(desired, minScale), maxScale)

        var width = surfaceW * scale + baseline.chromeWidth
        var height = surfaceH * scale + baseline.chromeHeight
        if visible.width > 0 { width = min(width, visible.width) }
        if visible.height > 0 { height = min(height, visible.height) }
        let roundedW = width.rounded()
        let roundedH = height.rounded()

        var x = baseline.frame.midX - roundedW / 2
        var y = baseline.frame.midY - roundedH / 2
        if visible.width > 0 {
            x = min(max(x, visible.minX), max(visible.minX, visible.maxX - roundedW))
        }
        if visible.height > 0 {
            y = min(max(y, visible.minY), max(visible.minY, visible.maxY - roundedH))
        }
        return WindowZoomResult(frame: CGRect(x: x.rounded(), y: y.rounded(),
                                              width: roundedW, height: roundedH),
                                scale: scale)
    }

    static func zoomPercent(_ scale: CGFloat) -> Int {
        Int((max(0, scale) * 100).rounded())
    }

    private static func clampUnit(_ value: CGFloat, fallback: CGFloat) -> CGFloat {
        guard value.isFinite else { return fallback }
        return min(1, max(0, value))
    }
}
