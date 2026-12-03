//
//  PinGeometry.swift
//  Desire
//
//  贴图的几何规则（v0.8.91 件 2）：初始位置、以光标为锚缩放、边界钳制。
//  纯函数，进 tests/run.sh。
//

import CoreGraphics
import Foundation

nonisolated enum PinGeometry {

    static let minScale: CGFloat = 0.1
    static let maxScale: CGFloat = 8
    static let minOpacity: Double = 0.15
    static let defaultOpacity: Double = 1

    /// 收起态的边长（屏幕点）。
    static let collapsedSide: CGFloat = 64

    static func clampedScale(_ scale: CGFloat) -> CGFloat {
        guard scale.isFinite else { return 1 }
        return min(maxScale, max(minScale, scale))
    }

    static func clampedOpacity(_ opacity: Double) -> Double {
        guard opacity.isFinite else { return defaultOpacity }
        return min(1, max(minOpacity, opacity))
    }

    /// 贴图的初始 frame：按图片的点尺寸 1:1 显示，长边不超过屏幕的 80%；
    /// 默认落在屏幕中央（给了 `center` 就以它为中心）。
    static func initialFrame(imageSize: CGSize, screen: CGRect, center: CGPoint?) -> CGRect {
        var width = max(1, imageSize.width.isFinite ? imageSize.width : 1)
        var height = max(1, imageSize.height.isFinite ? imageSize.height : 1)
        let maxSide = max(1, min(screen.width, screen.height) * 0.8)
        let longest = max(width, height)
        if longest > maxSide {
            let ratio = maxSide / longest
            width *= ratio
            height *= ratio
        }
        let anchor = center ?? CGPoint(x: screen.midX, y: screen.midY)
        let origin = CGPoint(x: anchor.x - width / 2, y: anchor.y - height / 2)
        return CGRect(origin: origin, size: CGSize(width: width, height: height))
    }

    /// 以光标为锚缩放：光标在图内的相对位置保持不动（光标指着的那块内容不跑）。
    /// - Parameters:
    ///   - anchorInFrame: 光标在 frame 内的位置（frame 坐标，左下原点）。
    static func zoomed(frame: CGRect, anchorInFrame: CGPoint, newScale: CGFloat, oldScale: CGFloat) -> CGRect {
        guard oldScale > 0, frame.width > 0, frame.height > 0 else { return frame }
        let ratio = newScale / oldScale
        let width = frame.width * ratio
        let height = frame.height * ratio
        let anchorX = min(max(anchorInFrame.x, 0), frame.width)
        let anchorY = min(max(anchorInFrame.y, 0), frame.height)
        let x = frame.minX + anchorX - anchorX * ratio
        let y = frame.minY + anchorY - anchorY * ratio
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// 把 frame 收成边缘小方块（左下角位置不变）。
    static func collapsedFrame(of frame: CGRect) -> CGRect {
        CGRect(x: frame.minX, y: frame.minY, width: collapsedSide, height: collapsedSide)
    }

    /// 旋转 90° 的整数倍之后 frame 的宽高对调（奇数个 90°）。
    static func rotatedSize(_ size: CGSize, degrees: Double) -> CGSize {
        let turns = (degrees / 90).rounded()
        let quarterTurns = turns.isFinite ? Int(min(max(turns, -1_000_000), 1_000_000)) : 0
        return abs(quarterTurns % 2) == 1 ? CGSize(width: size.height, height: size.width) : size
    }

    /// 把 frame 留在屏幕可见范围内：至少露出一角（宽高各留 40 点）。
    static func keptVisible(_ frame: CGRect, screen: CGRect) -> CGRect {
        let margin: CGFloat = 40
        var origin = frame.origin
        origin.x = min(max(origin.x, screen.minX - frame.width + margin), screen.maxX - margin)
        origin.y = min(max(origin.y, screen.minY - frame.height + margin), screen.maxY - margin)
        return CGRect(origin: origin, size: frame.size)
    }
}
