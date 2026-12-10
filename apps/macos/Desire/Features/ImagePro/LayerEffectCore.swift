import CoreGraphics
import Foundation

/// 图层效果的纯逻辑（v0.9.13 ⑥-1，Foundation + CoreGraphics）。
///
/// 只做参数钳制、效果扩边/裁回、缓存 key；实际像素合成仍在
/// `ImageEditorRaster.styled()`。
nonisolated enum LayerEffectCore {
    static func sanitized(_ style: ImageLayerStyle) -> ImageLayerStyle {
        var next = style
        next.shadowRadius = clamp(style.shadowRadius, 0, 200)
        next.shadowOpacity = clamp(style.shadowOpacity, 0, 1)
        next.shadowOffsetX = clamp(style.shadowOffsetX, -1000, 1000)
        next.shadowOffsetY = clamp(style.shadowOffsetY, -1000, 1000)
        next.shadowColor = normalizedHex(style.shadowColor, fallback: "#000000")
        next.strokeWidth = clamp(style.strokeWidth, 0, 100)
        next.strokeColor = normalizedHex(style.strokeColor, fallback: "#FFFFFF")
        next.glowRadius = clamp(style.glowRadius, 0, 200)
        next.glowOpacity = clamp(style.glowOpacity, 0, 1)
        next.glowColor = normalizedHex(style.glowColor, fallback: "#FF4245")
        next.innerShadowRadius = clamp(style.innerShadowRadius, 0, 200)
        next.innerShadowOpacity = clamp(style.innerShadowOpacity, 0, 1)
        next.innerShadowOffsetX = clamp(style.innerShadowOffsetX, -1000, 1000)
        next.innerShadowOffsetY = clamp(style.innerShadowOffsetY, -1000, 1000)
        next.innerShadowColor = normalizedHex(style.innerShadowColor, fallback: "#000000")
        next.colorOverlayColor = normalizedHex(style.colorOverlayColor, fallback: "#FF4245")
        next.colorOverlayOpacity = clamp(style.colorOverlayOpacity, 0, 1)
        next.bevelSize = clamp(style.bevelSize, 0, 50)
        next.bevelDepth = clamp(style.bevelDepth, 0, 50)
        next.bevelAngle = clamp(style.bevelAngle, -360, 360)
        next.bevelHighlightColor = normalizedHex(style.bevelHighlightColor, fallback: "#FFFFFF")
        next.bevelShadowColor = normalizedHex(style.bevelShadowColor, fallback: "#000000")
        return next
    }

    /// 效果面需要向外扩多少（内阴影不扩）。
    static func padding(_ style: ImageLayerStyle) -> CGFloat {
        var pad: Double = 0
        if style.shadowEnabled {
            pad = max(pad, style.shadowRadius
                      + max(abs(style.shadowOffsetX), abs(style.shadowOffsetY)))
        }
        if style.glowEnabled { pad = max(pad, style.glowRadius) }
        if style.strokeEnabled { pad = max(pad, style.strokeWidth / 2) }
        if style.bevelEnabled { pad = max(pad, style.bevelSize + style.bevelDepth) }
        return CGFloat(max(0, pad.rounded(.up))) + (pad > 0 ? 2 : 0)
    }

    static func renderSize(layerSize: CGSize,
                           style: ImageLayerStyle) -> CGSize {
        let pad = padding(style)
        return CGSize(width: max(1, layerSize.width + pad * 2),
                      height: max(1, layerSize.height + pad * 2))
    }

    /// 样式缓存 key：位图 revision + 全部样式参数；不含图层几何。
    static func cacheKey(style: ImageLayerStyle, revision: Int) -> String {
        [
            String(revision),
            "\(style.shadowEnabled),\(style.shadowRadius),\(style.shadowOpacity),\(style.shadowOffsetX),\(style.shadowOffsetY),\(style.shadowColor)",
            "\(style.strokeEnabled),\(style.strokeWidth),\(style.strokeColor)",
            "\(style.glowEnabled),\(style.glowRadius),\(style.glowOpacity),\(style.glowColor)",
            "\(style.innerShadowEnabled),\(style.innerShadowRadius),\(style.innerShadowOpacity),\(style.innerShadowOffsetX),\(style.innerShadowOffsetY),\(style.innerShadowColor)",
            "\(style.colorOverlayEnabled),\(style.colorOverlayColor),\(style.colorOverlayOpacity),\(style.colorOverlayBlend)",
            "\(style.bevelEnabled),\(style.bevelSize),\(style.bevelDepth),\(style.bevelAngle),\(style.bevelHighlightColor),\(style.bevelShadowColor)"
        ].joined(separator: "|")
    }

    static func normalizedHex(_ raw: String, fallback: String) -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard text.count == 7, text.hasPrefix("#"),
              text.dropFirst().allSatisfy({ $0.isHexDigit }) else {
            return fallback
        }
        return text
    }

    private static func clamp(_ value: Double, _ lower: Double, _ upper: Double) -> Double {
        guard value.isFinite else { return lower }
        return min(upper, max(lower, value))
    }
}
