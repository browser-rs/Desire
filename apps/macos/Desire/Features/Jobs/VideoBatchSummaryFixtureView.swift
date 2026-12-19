import Foundation
import SwiftUI

/// 离屏快照夹具（`videobatchdetail`）：固定视频批量 manifest 摘要与失败补跑入口（v0.9.45 W-17）。
/// 数据全部在 init 备好，不访问 Store、manifest 文件或视频源。
struct VideoBatchSummaryFixtureView: View {
    private let summary: VideoBatchManifestCore.Summary
    private let failedItems: [VideoBatchManifestCore.Item]

    init() {
        let done1 = VideoBatchManifestCore.Item(
            id: UUID(uuidString: "11111111-1111-4111-8111-111111111111")!,
            sourceRelativePath: "clip-01.mp4",
            outputRelativePath: "clip-01-trimmed.mp4",
            state: .done, attempts: 1)
        let done2 = VideoBatchManifestCore.Item(
            id: UUID(uuidString: "22222222-2222-4222-8222-222222222222")!,
            sourceRelativePath: "clip-02.mov",
            outputRelativePath: "clip-02-trimmed.mp4",
            state: .done, attempts: 1)
        let done3 = VideoBatchManifestCore.Item(
            id: UUID(uuidString: "33333333-3333-4333-8333-333333333333")!,
            sourceRelativePath: "clip-03.mp4",
            outputRelativePath: "clip-03-trimmed.mp4",
            state: .done, attempts: 1)
        let failed1 = VideoBatchManifestCore.Item(
            id: UUID(uuidString: "44444444-4444-4444-8444-444444444444")!,
            sourceRelativePath: "clip-07.mp4",
            state: .failed, errorCode: .renderFailed, attempts: 1)
        let failed2 = VideoBatchManifestCore.Item(
            id: UUID(uuidString: "55555555-5555-4555-8555-555555555555")!,
            sourceRelativePath: "clip-08.mov",
            state: .failed, errorCode: .readFailed, attempts: 1)
        let items = [done1, done2, done3, failed1, failed2]
        failedItems = [failed1, failed2]
        summary = VideoBatchManifestCore.summary(
            VideoBatchManifestCore.Manifest(
                mode: .trim,
                options: VideoBatchManifestCore.Options(start: 1, end: 4, recursive: false),
                outputDirectoryName: "Trimmed",
                items: items,
                createdAt: Date(timeIntervalSince1970: 1_800_000_000),
                updatedAt: Date(timeIntervalSince1970: 1_800_000_060)))
    }

    var body: some View {
        VideoBatchSummaryView(
            summary: summary,
            mode: .trim,
            outputDirectoryName: "Trimmed",
            outputDir: "/Users/you/Movies/clips/Trimmed",
            manifestPath: "Trimmed/manifest.json",
            failedItems: failedItems,
            canRetry: true,
            onRetry: {})
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(nsColor: .windowBackgroundColor))
            .accessibilityIdentifier("jobs.videoBatch.fixture")
    }
}
