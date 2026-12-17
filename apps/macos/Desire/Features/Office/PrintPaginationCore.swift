import Foundation

/// 文档打印分页纯逻辑（v0.9.35 O-08，Foundation-only 进 harness）。
/// 以原子块（段落/表格行/卡片等）的 top/bottom 为边界，贪心避免跨页切块；
/// 仅当原子高于一页且 allowSplit 时才切分并记录 id。渲染侧坐标不可信/超上限
/// 时调用 geometricPlan 退回固定几何切片并明确标注 fallback。
nonisolated enum PrintPaginationCore {
    static let maxAtomics = 2000

    enum Mode: String, Codable {
        case exact
        case geometricFallback = "geometric-fallback"
    }

    struct Atomic: Equatable {
        var id: String?
        var top: Double
        var bottom: Double
        var allowSplit: Bool

        init(id: String? = nil, top: Double, bottom: Double, allowSplit: Bool = false) {
            self.id = id
            self.top = top
            self.bottom = bottom
            self.allowSplit = allowSplit
        }
    }

    struct PageSlice: Equatable, Codable {
        var top: Double
        var height: Double
    }

    struct Plan: Equatable {
        var slices: [PageSlice]
        var splitAtomicIDs: [String]
        var avoidedSplits: Int
        var mode: Mode
        var fallbackReason: String?

        var totalPages: Int { slices.count }

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "mode": mode.rawValue,
                "pages": totalPages,
                "totalPages": totalPages,
                "avoidedSplits": avoidedSplits,
                "splitCount": splitAtomicIDs.count,
                "splitAtomicIDs": splitAtomicIDs,
                "slices": slices.map { ["top": $0.top, "height": $0.height] },
            ]
            if let fallbackReason { out["fallbackReason"] = fallbackReason }
            return out
        }
    }

    struct PaginationError: Error, Equatable {
        let code: String
        let message: String

        static let invalidParams = PaginationError(code: "invalid-params",
            message: String(localized: "Pagination parameters are invalid."))
        static let tooManyAtomics = PaginationError(code: "invalid-params",
            message: String(localized: "Too many pagination atoms — falling back to geometric slicing."))
    }

    static func geometricPlan(contentHeight: Double, pageHeight: Double,
                              reason: String? = nil) -> Plan {
        guard contentHeight > 0, contentHeight.isFinite,
              pageHeight > 0, pageHeight.isFinite else {
            return Plan(slices: [], splitAtomicIDs: [], avoidedSplits: 0,
                        mode: .geometricFallback, fallbackReason: reason)
        }
        var slices: [PageSlice] = []
        var top = 0.0
        while top < contentHeight - 0.000_001 {
            let remaining = contentHeight - top
            if remaining <= pageHeight + 0.000_001 {
                slices.append(PageSlice(top: top, height: remaining))
                break
            }
            slices.append(PageSlice(top: top, height: pageHeight))
            top += pageHeight
        }
        return Plan(slices: slices, splitAtomicIDs: [], avoidedSplits: 0,
                    mode: .geometricFallback, fallbackReason: reason)
    }

    static func plan(atomics rawAtomics: [Atomic], contentHeight: Double,
                     pageWidth: Double, pageHeight: Double) -> Result<Plan, PaginationError> {
        guard contentHeight >= 0, contentHeight.isFinite,
              pageWidth > 0, pageWidth.isFinite,
              pageHeight > 0, pageHeight.isFinite else {
            return .failure(.invalidParams)
        }
        guard rawAtomics.count <= maxAtomics else { return .failure(.tooManyAtomics) }
        var atoms: [Atomic] = []
        for atom in rawAtomics {
            guard atom.top.isFinite, atom.bottom.isFinite,
                  atom.top >= 0, atom.bottom > atom.top else {
                return .failure(.invalidParams)
            }
            var bottom = min(atom.bottom, contentHeight)
            if atom.top >= contentHeight { continue }
            if bottom <= atom.top { continue }
            if bottom > contentHeight { bottom = contentHeight }
            atoms.append(Atomic(id: atom.id, top: atom.top, bottom: bottom,
                                allowSplit: atom.allowSplit))
        }
        guard !atoms.isEmpty else {
            return .success(geometricPlan(contentHeight: contentHeight, pageHeight: pageHeight,
                                          reason: "no-atoms"))
        }
        atoms.sort { lhs, rhs in
            if lhs.top != rhs.top { return lhs.top < rhs.top }
            return lhs.bottom < rhs.bottom
        }
        if contentHeight <= 0 {
            return .success(Plan(slices: [], splitAtomicIDs: [], avoidedSplits: 0,
                                 mode: .exact, fallbackReason: nil))
        }
        let epsilon = 0.000_5
        var slices: [PageSlice] = []
        var splitIDs: [String] = []
        var avoided = 0
        var s = 0.0
        var guardCount = 0
        while s < contentHeight - epsilon && guardCount < 100_000 {
            guardCount += 1
            let limit = s + pageHeight
            if limit >= contentHeight - epsilon {
                slices.append(PageSlice(top: s, height: contentHeight - s))
                break
            }
            let candidates = atoms.filter { $0.bottom > s + epsilon }
            guard !candidates.isEmpty else {
                slices.append(PageSlice(top: s, height: min(pageHeight, contentHeight - s)))
                break
            }
            // Find the first atom that crosses the page limit.
            if let crossingIndex = candidates.firstIndex(where: { $0.top < limit - epsilon && $0.bottom > limit + epsilon }) {
                let crossing = candidates[crossingIndex]
                let height = crossing.bottom - crossing.top
                if crossing.top > s + epsilon {
                    // End page right before the crossing atom (no split).
                    let end = crossing.top
                    slices.append(PageSlice(top: s, height: end - s))
                    avoided += 1
                    s = end
                    continue
                }
                if height > pageHeight + epsilon && crossing.allowSplit {
                    slices.append(PageSlice(top: s, height: pageHeight))
                    if let id = crossing.id, !id.isEmpty { splitIDs.append(id) }
                    s = limit
                    continue
                }
                // Atomic starts at page top but does not fit and cannot split:
                // keep the page full and move on to guarantee progress.
                slices.append(PageSlice(top: s, height: min(pageHeight, contentHeight - s)))
                s = limit
                continue
            }
            // No crossing atom: fill the page to the limit or content end.
            let height = min(pageHeight, contentHeight - s)
            slices.append(PageSlice(top: s, height: height))
            s += height
        }
        if slices.isEmpty {
            return .success(geometricPlan(contentHeight: contentHeight, pageHeight: pageHeight,
                                          reason: "empty-result"))
        }
        return .success(Plan(slices: slices, splitAtomicIDs: splitIDs,
                             avoidedSplits: avoided, mode: .exact, fallbackReason: nil))
    }

    static func textBlocks(in htmlLike: String) -> [Atomic] {
        _ = htmlLike
        return []
    }
}
