import Foundation

/// ImagePro 外部格式导出降级摘要（v0.9.32 I-02，Foundation-only，进 harness）。
///
/// 只把 PSD/OpenRaster 导出已有的跳过/展平/降级事实归一为稳定通知码；
/// 不改变像素、图层顺序、蒙版、裁剪或压缩行为，也不在报告里带图层名/路径。
nonisolated enum ImageExportIntegrityCore {
    enum Format: String, Codable, Equatable, Sendable {
        case psd
        case ora
    }

    enum NoticeCode: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
        case bitDepthDowngraded = "bit-depth-downgraded"
        case layerSkipped = "layer-skipped"
        case adjustmentSkipped = "adjustment-skipped"
        case groupFlattened = "group-flattened"
        case vectorMaskFlattened = "vector-mask-flattened"
        case blendModeFallback = "blend-mode-fallback"
        case maskOmitted = "mask-omitted"
        case cropLayerSkipped = "crop-layer-skipped"
    }

    /// 稳定输出顺序（UI/桥/测试共用）。
    static let noticeOrder: [NoticeCode] = [
        .bitDepthDowngraded, .layerSkipped, .adjustmentSkipped,
        .groupFlattened, .vectorMaskFlattened, .blendModeFallback,
        .maskOmitted, .cropLayerSkipped,
    ]

    struct Notice: Codable, Equatable, Hashable, Sendable {
        var code: NoticeCode
        var count: Int
    }

    struct Report: Codable, Equatable, Sendable {
        var format: Format
        var layers: Int
        var groups: Int
        var skipped: Int
        var flattenedGroups: Int
        var flattenedVectorMasks: Int
        var downgradedTo8Bit: Bool
        var notices: [Notice]

        var hasLoss: Bool { !notices.isEmpty }

        var bridgeJSON: [String: Any] {
            [
                "format": format.rawValue,
                "layers": layers,
                "groups": groups,
                "skipped": skipped,
                "flattenedGroups": flattenedGroups,
                "flattenedVectorMasks": flattenedVectorMasks,
                "downgradedTo8Bit": downgradedTo8Bit,
                "notices": notices.map { ["code": $0.code.rawValue, "count": $0.count] },
                "hasLoss": hasLoss,
            ]
        }
    }

    /// 把逐条通知码计数合并、过滤 0/负并按规定顺序输出。
    static func aggregate(_ codes: [NoticeCode]) -> [Notice] {
        var counts: [NoticeCode: Int] = [:]
        for code in codes { counts[code, default: 0] += 1 }
        return noticeOrder.compactMap { code in
            guard let count = counts[code], count > 0 else { return nil }
            return Notice(code: code, count: count)
        }
    }

    static func normalized(_ notices: [Notice]) -> [Notice] {
        var counts: [NoticeCode: Int] = [:]
        for notice in notices where notice.count > 0 {
            counts[notice.code, default: 0] += notice.count
        }
        return noticeOrder.compactMap { code in
            guard let count = counts[code], count > 0 else { return nil }
            return Notice(code: code, count: count)
        }
    }

    static func psdNotices(skipped: Int, downgradedTo8Bit: Bool,
                           flattenedGroups: Int, flattenedVectorMasks: Int) -> [Notice] {
        var codes: [NoticeCode] = []
        if downgradedTo8Bit { codes.append(.bitDepthDowngraded) }
        if skipped > 0 { codes.append(contentsOf: Array(repeating: .layerSkipped, count: skipped)) }
        if flattenedGroups > 0 {
            codes.append(contentsOf: Array(repeating: .groupFlattened, count: flattenedGroups))
        }
        if flattenedVectorMasks > 0 {
            codes.append(contentsOf: Array(repeating: .vectorMaskFlattened,
                                           count: flattenedVectorMasks))
        }
        return aggregate(codes)
    }

    static func psdReport(layers: Int, skipped: Int, downgradedTo8Bit: Bool,
                          groups: Int, flattenedGroups: Int,
                          flattenedVectorMasks: Int) -> Report {
        Report(format: .psd, layers: max(0, layers), groups: max(0, groups),
               skipped: max(0, skipped), flattenedGroups: max(0, flattenedGroups),
               flattenedVectorMasks: max(0, flattenedVectorMasks),
               downgradedTo8Bit: downgradedTo8Bit,
               notices: psdNotices(skipped: skipped, downgradedTo8Bit: downgradedTo8Bit,
                                   flattenedGroups: flattenedGroups,
                                   flattenedVectorMasks: flattenedVectorMasks))
    }

    static func oraReport(layers: Int, groups: Int, skipped: Int, flattenedGroups: Int,
                          downgradedTo8Bit: Bool, noticeCodes: [NoticeCode]) -> Report {
        var codes = noticeCodes
        if downgradedTo8Bit, !codes.contains(.bitDepthDowngraded) {
            codes.insert(.bitDepthDowngraded, at: 0)
        }
        return Report(format: .ora, layers: max(0, layers), groups: max(0, groups),
                      skipped: max(0, skipped), flattenedGroups: max(0, flattenedGroups),
                      flattenedVectorMasks: 0, downgradedTo8Bit: downgradedTo8Bit,
                      notices: aggregate(codes))
    }
}
