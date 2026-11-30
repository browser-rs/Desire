import AppKit
import CoreText
import Foundation

/// 标题烧录（v0.8.89）：把文字片段按 `TitleStyle` 画进 CGContext（ProRes 4444 小视频
/// 的逐帧渲染）。纯绘制、无状态；测量/定位用无障碍的 CoreText framesetter。
/// 预览与导出共用（同一份小视频进合成）。
nonisolated enum TitleRenderer {

    /// 用样式画出文字（`opacity` = 烘焙淡入淡出系数）。
    static func draw(_ clip: TimelineCore.Clip, in context: CGContext,
                     renderSize: CGSize, opacity: Double) {
        let text = clip.text ?? ""
        guard !text.isEmpty, opacity > 0, renderSize.width > 0, renderSize.height > 0 else {
            return
        }
        let style = (clip.titleStyle ?? .legacy).clamped()
        let fontSize = CGFloat(style.size) * renderSize.height
        let font = makeFont(style: style, size: fontSize)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = switch style.alignment {
        case .leading: .left
        case .center: .center
        case .trailing: .right
        }
        paragraph.lineBreakMode = .byWordWrapping
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color(style.color),
            .paragraphStyle: paragraph,
        ]
        if style.strokeWidth != 0 {
            attributes[kCTStrokeWidthAttributeName as NSAttributedString.Key] = style.strokeWidth
            attributes[kCTStrokeColorAttributeName as NSAttributedString.Key] = color(style.strokeColor)
        }
        let attributed = NSAttributedString(string: text, attributes: attributes)
        let boxWidth = CGFloat(TimelineCore.TitleLayoutCore.textBoxWidth(
            renderWidth: Double(renderSize.width), style: style))
        let framesetter = CTFramesetterCreateWithAttributedString(attributed)
        let suggested = CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter, CFRange(location: 0, length: 0), nil,
            CGSize(width: boxWidth, height: .greatestFiniteMagnitude), nil)
        // 留 2% 余量给描边/阴影的伸出部分，避免边缘被裁。
        let blockWidth = min(boxWidth, ceil(suggested.width) + fontSize * 0.06)
        let blockHeight = ceil(suggested.height) + fontSize * 0.04
        let origin = TimelineCore.TitleLayoutCore.origin(
            blockWidth: Double(blockWidth), blockHeight: Double(blockHeight),
            renderWidth: Double(renderSize.width), renderHeight: Double(renderSize.height),
            style: style)
        let block = CGRect(x: origin.x, y: origin.y, width: blockWidth, height: blockHeight)

        context.saveGState()
        defer { context.restoreGState() }
        // 背景（无阴影）：内边距按字号比例；圆角取内边距的 60%。
        if style.background > 0 {
            let pad = CGFloat(style.backgroundPadding) * fontSize
            let rect = block.insetBy(dx: -pad, dy: -pad * 0.7)
            let radius = min(rect.height / 2, pad * 0.6)
            let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius,
                              transform: nil)
            context.setFillColor(color(style.backgroundColor)
                .withAlphaComponent(CGFloat(style.background) * CGFloat(opacity)).cgColor)
            context.addPath(path)
            context.fillPath()
        }
        // 文字（可选阴影）：阴影作用在绘制调用上，不影响已画的背景。
        if style.shadow > 0 {
            let shadowColor = NSColor.black.withAlphaComponent(CGFloat(style.shadow) * CGFloat(opacity))
            context.setShadow(offset: CGSize(width: 0, height: -fontSize * 0.05),
                              blur: fontSize * 0.12,
                              color: shadowColor.cgColor)
        }
        context.setAlpha(CGFloat(opacity))
        let path = CGPath(rect: block, transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0),
                                             path, nil)
        CTFrameDraw(frame, context)
    }

    /// 字体：家族名 + 字重（0 regular … 3 bold）。找不到家族时退回系统字体。
    static func makeFont(style: TimelineCore.TitleStyle, size: CGFloat) -> CTFont {
        let name = style.font.isEmpty ? "PingFang SC" : style.font
        var font = CTFontCreateWithName(name as CFString, size, nil)
        let weights: [CGFloat] = [0, 0.23, 0.3, 0.4]
        let weight = weights[min(3, max(0, style.weight))]
        let traits: [CFString: Any] = [kCTFontWeightTrait: weight]
        let attributes: [CFString: Any] = [kCTFontTraitsAttribute: traits]
        let descriptor = CTFontDescriptorCreateWithAttributes(attributes as CFDictionary)
        font = CTFontCreateCopyWithAttributes(font, size, nil, descriptor)
        return font
    }

    /// NSColor → "#RRGGBB"（取 sRGB 分量；非法退回白色）。
    static func hex(_ color: NSColor) -> String {
        guard let rgb = color.usingColorSpace(.sRGB) else { return "#FFFFFF" }
        let r = Int((min(1, max(0, rgb.redComponent)) * 255).rounded())
        let g = Int((min(1, max(0, rgb.greenComponent)) * 255).rounded())
        let b = Int((min(1, max(0, rgb.blueComponent)) * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    /// "#RRGGBB" → NSColor（非法退回白色）。
    static func color(_ hex: String) -> NSColor {
        var value = hex.trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.count == 6, let rgb = UInt32(value, radix: 16) else { return .white }
        return NSColor(srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255,
                       green: CGFloat((rgb >> 8) & 0xFF) / 255,
                       blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }
}
