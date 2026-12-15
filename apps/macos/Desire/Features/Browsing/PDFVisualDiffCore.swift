import Foundation

/// PDF 页面渲染级视觉对比纯逻辑（v0.9.28 ⑦-1，Foundation-only，进 harness/run.sh）：
/// 输入为同尺寸 RGBA8 位图（服务层渲染后传入）；比较同 index 页面像素差异，
/// 输出 changedPixels/changedFraction/差异包围盒（归一化 0…1，左上原点）与状态。
nonisolated enum PDFVisualDiffCore {
    struct Options: Equatable, Sendable {
        var maxPages: Int = 100
        var longEdge: Int = 800
        var channelThreshold: Int = 24
        var maxBoxes: Int = 8
        var minChangedFraction: Double = 0.0005

        static let longEdgeRange = 400...1200
    }

    struct Bitmap: Equatable, Sendable {
        let width: Int
        let height: Int
        /// RGBA8，行序 top→bottom，列序 left→right。
        let rgba: [UInt8]

        init(width: Int, height: Int, rgba: [UInt8]) {
            self.width = width
            self.height = height
            self.rgba = rgba
        }

        static func solid(width: Int, height: Int, r: UInt8 = 255, g: UInt8 = 255,
                          b: UInt8 = 255, a: UInt8 = 255) -> Bitmap {
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            for index in 0..<(width * height) {
                bytes[index * 4] = r
                bytes[index * 4 + 1] = g
                bytes[index * 4 + 2] = b
                bytes[index * 4 + 3] = a
            }
            return Bitmap(width: width, height: height, rgba: bytes)
        }
    }

    struct Box: Equatable, Sendable {
        let x: Double
        let y: Double
        let width: Double
        let height: Double
    }

    enum Status: String, Equatable, Sendable {
        case same, changed, added, removed, unavailable, skipped
    }

    struct PageVisual: Equatable, Sendable {
        let index: Int
        let status: Status
        let changedPixels: Int
        let changedFraction: Double
        let boxes: [Box]
        let boxesOverflow: Bool

        static func skipped(index: Int) -> PageVisual {
            PageVisual(index: index, status: .skipped, changedPixels: 0,
                       changedFraction: 0, boxes: [], boxesOverflow: false)
        }

        static func unavailable(index: Int) -> PageVisual {
            PageVisual(index: index, status: .unavailable, changedPixels: 0,
                       changedFraction: 0, boxes: [], boxesOverflow: false)
        }
    }

    struct Summary: Equatable, Sendable {
        let same: Int
        let changed: Int
        let added: Int
        let removed: Int
        let unavailable: Int
        let skipped: Int

        var total: Int {
            same + changed + added + removed + unavailable + skipped
        }
    }

    struct Report: Equatable, Sendable {
        let pages: [PageVisual]
        let summary: Summary
        let maxPages: Int
        let longEdge: Int
    }

    static func clampedLongEdge(_ value: Int) -> Int {
        min(Options.longEdgeRange.upperBound,
            max(Options.longEdgeRange.lowerBound, value))
    }

    static func comparePage(index: Int, a: Bitmap?, b: Bitmap?,
                            options: Options = Options()) -> PageVisual {
        let threshold = max(0, options.channelThreshold)
        switch (a, b) {
        case (nil, nil):
            return .unavailable(index: index)
        case (nil, let b?):
            guard isValid(b) else { return .unavailable(index: index) }
            let total = b.width * b.height
            return PageVisual(index: index, status: .added, changedPixels: total,
                              changedFraction: total > 0 ? 1 : 0,
                              boxes: [Box(x: 0, y: 0, width: 1, height: 1)],
                              boxesOverflow: false)
        case (let a?, nil):
            guard isValid(a) else { return .unavailable(index: index) }
            let total = a.width * a.height
            return PageVisual(index: index, status: .removed, changedPixels: total,
                              changedFraction: total > 0 ? 1 : 0,
                              boxes: [Box(x: 0, y: 0, width: 1, height: 1)],
                              boxesOverflow: false)
        case (let a?, let b?):
            guard isValid(a), isValid(b) else { return .unavailable(index: index) }
            if a.width != b.width || a.height != b.height {
                let total = max(a.width * a.height, b.width * b.height)
                return PageVisual(index: index, status: .changed, changedPixels: total,
                                  changedFraction: 1,
                                  boxes: [Box(x: 0, y: 0, width: 1, height: 1)],
                                  boxesOverflow: false)
            }
            return compareBitmaps(index: index, a: a, b: b, threshold: threshold,
                                  options: options)
        }
    }

    private static func isValid(_ bitmap: Bitmap) -> Bool {
        bitmap.width > 0 && bitmap.height > 0
            && bitmap.rgba.count == bitmap.width * bitmap.height * 4
    }

    private static func compareBitmaps(index: Int, a: Bitmap, b: Bitmap,
                                       threshold: Int, options: Options) -> PageVisual {
        let width = a.width
        let height = a.height
        let total = width * height
        var mask = [UInt8](repeating: 0, count: total)
        var changedCount = 0
        for offset in 0..<total {
            let pixel = offset * 4
            let dr = abs(Int(a.rgba[pixel]) - Int(b.rgba[pixel]))
            let dg = abs(Int(a.rgba[pixel + 1]) - Int(b.rgba[pixel + 1]))
            let db = abs(Int(a.rgba[pixel + 2]) - Int(b.rgba[pixel + 2]))
            let da = abs(Int(a.rgba[pixel + 3]) - Int(b.rgba[pixel + 3]))
            if dr > threshold || dg > threshold || db > threshold || da > threshold {
                mask[offset] = 1
                changedCount += 1
            }
        }
        let fraction = total > 0 ? Double(changedCount) / Double(total) : 0
        let required = max(1.0, max(0, options.minChangedFraction) * Double(total))
        let isChanged = Double(changedCount) >= required && changedCount > 0
        guard isChanged else {
            return PageVisual(index: index, status: .same, changedPixels: changedCount,
                              changedFraction: fraction, boxes: [], boxesOverflow: false)
        }
        let components = connectedComponents(mask: &mask, width: width, height: height,
                                            maxBoxes: max(0, options.maxBoxes))
        let sorted = components.boxes.sorted { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            if lhs.minY != rhs.minY { return lhs.minY < rhs.minY }
            return lhs.minX < rhs.minX
        }
        let limit = max(0, options.maxBoxes)
        let kept = Array(sorted.prefix(limit))
        let boxes = kept.map { component -> Box in
            let x = Double(component.minX) / Double(width)
            let y = Double(component.minY) / Double(height)
            let w = Double(component.maxX - component.minX + 1) / Double(width)
            let h = Double(component.maxY - component.minY + 1) / Double(height)
            return Box(x: x, y: y, width: w, height: h)
        }
        return PageVisual(index: index, status: .changed, changedPixels: changedCount,
                          changedFraction: fraction, boxes: boxes,
                          boxesOverflow: sorted.count > limit)
    }

    private struct Component {
        var minX: Int
        var maxX: Int
        var minY: Int
        var maxY: Int
        var count: Int
    }

    /// 8 连通域 → 包围盒；mask 会被原地清空（访问标记）。
    private static func connectedComponents(mask: inout [UInt8], width: Int, height: Int,
                                            maxBoxes: Int)
        -> (boxes: [Component], total: Int) {
        var boxes: [Component] = []
        var queue: [Int] = []
        for y in 0..<height {
            for x in 0..<width {
                let start = y * width + x
                guard mask[start] == 1 else { continue }
                mask[start] = 0
                queue.removeAll(keepingCapacity: true)
                queue.append(start)
                var head = 0
                var component = Component(minX: x, maxX: x, minY: y, maxY: y, count: 0)
                while head < queue.count {
                    let current = queue[head]
                    head += 1
                    let cx = current % width
                    let cy = current / width
                    component.minX = min(component.minX, cx)
                    component.maxX = max(component.maxX, cx)
                    component.minY = min(component.minY, cy)
                    component.maxY = max(component.maxY, cy)
                    component.count += 1
                    for dy in -1...1 {
                        let ny = cy + dy
                        guard ny >= 0, ny < height else { continue }
                        for dx in -1...1 {
                            if dx == 0 && dy == 0 { continue }
                            let nx = cx + dx
                            guard nx >= 0, nx < width else { continue }
                            let neighbor = ny * width + nx
                            if mask[neighbor] == 1 {
                                mask[neighbor] = 0
                                queue.append(neighbor)
                            }
                        }
                    }
                }
                boxes.append(component)
            }
        }
        return (boxes, boxes.count)
    }

    static func summarize(_ pages: [PageVisual]) -> Summary {
        var same = 0, changed = 0, added = 0, removed = 0, unavailable = 0, skipped = 0
        for page in pages {
            switch page.status {
            case .same: same += 1
            case .changed: changed += 1
            case .added: added += 1
            case .removed: removed += 1
            case .unavailable: unavailable += 1
            case .skipped: skipped += 1
            }
        }
        return Summary(same: same, changed: changed, added: added, removed: removed,
                       unavailable: unavailable, skipped: skipped)
    }

    static func report(pages: [PageVisual], maxPages: Int = 100,
                       longEdge: Int = 800) -> Report {
        Report(pages: pages, summary: summarize(pages), maxPages: maxPages,
               longEdge: longEdge)
    }

    /// 工具/报告附带的视觉摘要（文本，不返回二进制）。无差异页不逐条列出。
    static func markdown(_ report: Report) -> String {
        var lines: [String] = []
        lines.append("## Visual Comparison")
        let s = report.summary
        lines.append("- Visual summary: \(s.same) same, \(s.changed) changed, +\(s.added) added, -\(s.removed) removed, \(s.unavailable) unavailable, \(s.skipped) skipped (max \(report.maxPages) pages rendered at \(report.longEdge)px)")
        let interesting = report.pages.filter {
            $0.status == .changed || $0.status == .added || $0.status == .removed
                || $0.status == .unavailable
        }
        for page in interesting {
            switch page.status {
            case .changed:
                let percent = String(format: "%.2f%%", page.changedFraction * 100)
                let boxes = page.boxes.map { box in
                    String(format: "%.0f%%,%.0f%% %.0f%%x%.0f%%", box.x * 100, box.y * 100,
                           box.width * 100, box.height * 100)
                }.joined(separator: ", ")
                lines.append("- Page \(page.index) — changed \(percent), \(page.changedPixels) px"
                             + (boxes.isEmpty ? "" : ", boxes: \(boxes)")
                             + (page.boxesOverflow ? " (more boxes omitted)" : ""))
            case .added:
                lines.append("- Page \(page.index) — added (no page in A)")
            case .removed:
                lines.append("- Page \(page.index) — removed (no page in B)")
            case .unavailable:
                lines.append("- Page \(page.index) — unavailable (render failed)")
            default:
                break
            }
        }
        return lines.joined(separator: "\n")
    }
}
