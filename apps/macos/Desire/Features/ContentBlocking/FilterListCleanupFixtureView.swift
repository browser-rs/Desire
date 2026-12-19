import Foundation
import SwiftUI

/// 离屏快照夹具（`filterlistcleanup`，v0.9.44 B-15）：固定 ABP 样本在 init
/// 生成报告，不读 Store/文件/网络。
struct FilterListCleanupFixtureView: View {
    private let options: FilterListCleanupCore.Options
    private let report: FilterListCleanupCore.Report
    private let sourceName = "EasyList China custom"
    private let sourceBytes: Int

    init() {
        let raw = """
        ! EasyList China custom
        [Adblock Plus 2.0]

        ||ads.example.com^$third-party,script
        ||ads.example.com^$third-party,script
        ##.sponsored-box
        example.com##.ad-banner
        @@||trusted.example.com^
        ||tracker.example.com^$foo
        /banner-[0-9]+/
        # trailing comment
        """
        let fixtureOptions = FilterListCleanupCore.Options()
        options = fixtureOptions
        sourceBytes = raw.utf8.count
        if case .success(let value) = FilterListCleanupCore.clean(raw, options: fixtureOptions) {
            report = value
        } else {
            report = FilterListCleanupCore.Report(
                stats: FilterListCleanupCore.Stats(
                    inputLines: 0, kept: 0, comments: 0, blank: 0,
                    duplicates: 0, unsupported: 0, customCosmetic: 0, unknown: 0),
                cleanedText: "", samples: [], warnings: [], samplesTruncated: false)
        }
    }

    var body: some View {
        FilterListCleanupContent(
            options: .constant(options),
            sourceName: sourceName,
            sourceLineCount: report.stats.inputLines,
            sourceBytes: sourceBytes,
            report: report,
            busy: false,
            errorMessage: nil,
            resultMessage: nil,
            previewExpanded: false,
            onTogglePreview: {},
            onSaveFile: {},
            onSaveList: {},
            onCancel: {})
        .frame(width: 620, height: 620)
        .accessibilityIdentifier("filters.cleanup.fixture")
    }
}
