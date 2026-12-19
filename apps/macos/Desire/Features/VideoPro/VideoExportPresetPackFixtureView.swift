import SwiftUI

/// 离屏快照夹具（`videoexportpresetpack`）：固定导出预设包冲突预览（v0.9.44 V-16）。
/// 数据全部在 init 备好，不访问 Store/文件系统/网络。
struct VideoExportPresetPackFixtureView: View {
    private let state: VideoExportPresetPackImportViewState

    init() {
        let existing: [VideoExportPreset] = VideoExportPreset.builtins + [
            VideoExportPreset(name: "My Phone 4K", codec: .h264, height: 2160,
                              videoBitrateKbps: 20000, audioBitrateKbps: 192),
        ]
        let incoming: [VideoExportPresetPackageCore.PackPreset] = [
            VideoExportPresetPackageCore.PackPreset(
                name: "H.264 1080p", codec: "h264", height: 1080, frameRate: 0,
                videoBitrateKbps: 8000, audioBitrateKbps: 128),
            VideoExportPresetPackageCore.PackPreset(
                name: "Podcast 720", codec: "hevc", height: 720, frameRate: 30,
                videoBitrateKbps: 6000, audioBitrateKbps: 128),
            VideoExportPresetPackageCore.PackPreset(
                name: "My Phone 4K", codec: "h264", height: 2160, frameRate: 30,
                videoBitrateKbps: 20000, audioBitrateKbps: 192),
            VideoExportPresetPackageCore.PackPreset(
                name: "Archive 4K", codec: "hevc", height: 2160, frameRate: 0,
                videoBitrateKbps: 18000, audioBitrateKbps: 192),
            VideoExportPresetPackageCore.PackPreset(
                name: "ProRes 422", codec: "prores422", height: 0, frameRate: 0,
                videoBitrateKbps: 0, audioBitrateKbps: 192),
            VideoExportPresetPackageCore.PackPreset(
                name: "Audio Only", codec: "audio", height: 0, frameRate: 0,
                videoBitrateKbps: 0, audioBitrateKbps: 192),
        ]
        var items: [VideoExportPresetPackageCore.PlanItem] = []
        var counts = VideoExportPresetPackageCore.PlanCounts()
        if case .success(let plan) = VideoExportPresetPackageCore.conflictPlan(
            existing: existing, incoming: incoming, policy: .rename) {
            items = plan.items
            counts = plan.counts
            if let index = items.firstIndex(where: {
                $0.state == .conflict && $0.normalizedPreset.name == "My Phone 4K"
            }) {
                items[index].action = .replace
                items[index].finalName = items[index].existingPreset?.name ?? "My Phone 4K"
                counts.rename = max(0, counts.rename - 1)
                counts.replace += 1
            }
        }
        let plan = VideoExportPresetPackageCore.Plan(
            policy: .replace, items: items, counts: counts)
        state = VideoExportPresetPackImportViewState(
            path: "/Users/me/Downloads/VideoPresetPack-20261220-101500Z",
            plan: plan,
            packHash: String(repeating: "4f2c9a1be7d3c65a", count: 4),
            verified: true,
            warnings: [],
            bytes: 2431,
            errorText: nil,
            resultText: nil,
            busy: false)
    }

    var body: some View {
        VideoExportPresetPackImportContent(
            state: .constant(state),
            policy: .constant(.replace),
            confirmReplace: .constant(false),
            actions: VideoExportPresetPackActions())
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("video.presets.pack.fixture")
    }
}
