//
//  WindowPickCore.swift
//  Desire
//
//  窗口拾取的纯规则（v0.8.91 件 3）。不依赖 ScreenCaptureKit，进 tests/run.sh：
//  拾取器与桥把窗口列表摊成 frame / title 数组再来问它。
//

import CoreGraphics
import Foundation

nonisolated enum WindowPickCore {

    /// 点命中：取包含该点的**最小**窗口——面板/弹窗优先于它的父窗；
    /// 面积相同取靠前的（列表顺序即前后顺序）。
    static func pickIndex(_ frames: [CGRect], containing point: CGPoint) -> Int? {
        var best: (index: Int, area: CGFloat)?
        for (index, frame) in frames.enumerated() where frame.contains(point) {
            let area = frame.width * frame.height
            if let current = best {
                if area < current.area { best = (index, area) }
            } else {
                best = (index, area)
            }
        }
        return best?.index
    }

    /// 标题子串（不区分大小写）+ 可选 bundle 精确匹配，取最前面的一个。
    /// `bundle` 为 nil 或空串 = 不限定应用。
    static func matchIndex(titles: [String], bundles: [String?], title: String, bundle: String?) -> Int? {
        for index in titles.indices {
            let titleMatches = title.isEmpty || titles[index].localizedCaseInsensitiveContains(title)
            let bundleMatches = bundle?.isEmpty != false || bundles[index] == bundle
            if titleMatches && bundleMatches { return index }
        }
        return nil
    }

    /// 拾取器绘制用的换算：全局屏幕 frame（左下原点）→ 覆盖层视图（左上原点）。
    static func localRect(for global: CGRect, on screen: CGRect) -> CGRect {
        CGRect(x: global.minX - screen.minX,
               y: screen.maxY - global.maxY,
               width: global.width, height: global.height)
    }
}
