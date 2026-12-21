import AppKit
import SwiftUI

/// 渠道多画幅导出 Sheet（v0.9.35 V-07）：选择渠道/封面/输出目录，顺序导出
/// 并显示每个渠道的 manifest 结果（本地验证，不宣称平台官方规格）。
struct VideoChannelExportSheet: View {
    @ObservedObject var store: VideoEditorStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent
    @State private var selectedChannels: Set<String> = Set(VideoChannelExportCore.defaultChannelSlugs)
    @State private var covers = true
    @State private var includeSubtitles = false
    @State private var includeChapters = false
    @State private var subtitleFormat = "srt"
    @State private var subtitleTracks = "all"
    @State private var directory = StorageRoot.requiredDownloadsDirectory.path
    @State private var running = false
    @State private var result: [String: Any]?
    @State private var message: String?
    @State private var task: Task<Void, Never>?
    @State private var showVerify = false

    var body: some View {
        DesireSheetScaffold(
            icon: "rectangle.stack.badge.plus",
            title: String(localized: "Channel Export Pack"),
            subtitle: String(localized: "Sequential local export of channel canvases and covers into ChannelExports/<project>-<timestamp>/ with manifest.json."),
            width: 620,
            height: 520,
            actions: {
                Button(String(localized: "Verify Existing Pack…")) { showVerify = true }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(running)
                    .accessibilityIdentifier("video.channelExport.verify")
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(running)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    Text(String(localized: "Built-in channel sizes are local defaults, not official platform specifications."))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                    DesireSectionCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(String(localized: "Channels"))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                            ForEach(VideoChannelExportCore.builtins, id: \.slug) { profile in
                                Toggle(isOn: Binding(
                                    get: { selectedChannels.contains(profile.slug) },
                                    set: { on in
                                        if on { selectedChannels.insert(profile.slug) }
                                        else { selectedChannels.remove(profile.slug) }
                                    })) {
                                    Text("\(profile.displayName) · \(profile.recommendedFor)")
                                        .font(.system(size: 10.5))
                                }
                                .toggleStyle(.checkbox)
                                .accessibilityIdentifier("video.channelExport.channel.\(profile.slug)")
                            }
                            Toggle(String(localized: "Cover frames (15% / 50% / 85%)"), isOn: $covers)
                                .toggleStyle(.checkbox)
                                .font(.system(size: 10.5))
                                .accessibilityIdentifier("video.channelExport.covers")
                            HStack(spacing: 12) {
                                Toggle(String(localized: "Include subtitles"), isOn: $includeSubtitles)
                                    .toggleStyle(.checkbox)
                                    .font(.system(size: 10.5))
                                    .accessibilityIdentifier("video.channelExport.subtitles")
                                Picker("", selection: $subtitleFormat) {
                                    Text("SRT").tag("srt")
                                    Text("VTT").tag("vtt")
                                    Text("ASS").tag("ass")
                                }
                                .labelsHidden()
                                .controlSize(.small)
                                .frame(width: 74)
                                .disabled(!includeSubtitles)
                                Picker("", selection: $subtitleTracks) {
                                    Text(String(localized: "All text tracks")).tag("all")
                                    Text(String(localized: "Bilingual")).tag("bilingual")
                                }
                                .labelsHidden()
                                .controlSize(.small)
                                .frame(width: 118)
                                .disabled(!includeSubtitles)
                                Toggle(String(localized: "Include chapters"), isOn: $includeChapters)
                                    .toggleStyle(.checkbox)
                                    .font(.system(size: 10.5))
                                    .accessibilityIdentifier("video.channelExport.chapters")
                            }
                        }
                    }
                    DesireSectionCard(padding: 10) {
                        HStack(spacing: 6) {
                            Text(String(localized: "Output directory"))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                            TextField("", text: $directory)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 10.5, design: .monospaced))
                                .accessibilityIdentifier("video.channelExport.directory")
                            Button(String(localized: "Choose…")) { chooseDirectory() }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(running)
                        }
                    }
                    if let message, !message.isEmpty {
                        DesireSheetNotice(kind: .info, message: message)
                            .accessibilityIdentifier("video.channelExport.message")
                    }
                    if let result {
                        resultList(result)
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    if running {
                        ProgressView().controlSize(.small)
                        Button(String(localized: "Cancel")) {
                            task?.cancel()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("video.channelExport.cancel")
                    } else {
                        Button(String(localized: "Start Export")) { start() }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(selectedChannels.isEmpty
                                      || directory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                      || store.projectDuration <= 0)
                            .accessibilityIdentifier("video.channelExport.start")
                    }
                }
            }
        )
        .accessibilityIdentifier("video.channelExport.sheet")
        .sheet(isPresented: $showVerify) {
            VideoChannelExportVerifySheet()
        }
    }

    private func chooseDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: directory, isDirectory: true)
        if panel.runModal() == .OK, let url = panel.url { directory = url.path }
    }

    private func start() {
        guard !running else { return }
        running = true
        message = nil
        result = nil
        let channels = VideoChannelExportCore.builtins.map(\.slug).filter { selectedChannels.contains($0) }
        let dir = directory
        let includeCovers = covers
        let includeSubtitlesValue = includeSubtitles
        let includeChaptersValue = includeChapters
        let formatValue = subtitleFormat
        let tracksValue = subtitleTracks
        let storeRef = store
        task = Task { @MainActor in
            var body: [String: Any] = [
                "directory": dir, "channels": channels, "covers": includeCovers,
                "chapters": includeChaptersValue,
            ]
            if includeSubtitlesValue {
                body["subtitles"] = ["format": formatValue, "tracks": tracksValue]
            }
            let response = await VideoChannelExportService.run(body, store: storeRef)
            running = false
            result = response
            if (response["ok"] as? Bool) == true {
                message = String(localized: "Channel export completed.")
            } else {
                let code = (response["code"] as? String) ?? "export-failed"
                message = String(localized: "Channel export did not complete: \(code)")
            }
        }
    }

    @ViewBuilder
    private func resultList(_ response: [String: Any]) -> some View {
        let manifest = response["manifest"] as? [String: Any] ?? [:]
        let records = manifest["records"] as? [[String: Any]] ?? []
        VStack(alignment: .leading, spacing: 5) {
            if let path = response["manifestPath"] as? String {
                Text(path)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .textSelection(.enabled)
                    .lineLimit(1)
            }
            DesireSectionCard(padding: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(records.enumerated()), id: \.offset) { _, row in
                        HStack(spacing: 6) {
                            Text((row["channelSlug"] as? String) ?? "")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            Text(String(format: "%d×%d", row["width"] as? Int ?? 0,
                                        row["height"] as? Int ?? 0))
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Text((row["status"] as? String) ?? "")
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle((row["status"] as? String) == "done" ? Color.secondary : Color.orange)
                            if let code = row["errorCode"] as? String {
                                Text(code).font(.system(size: 9, design: .monospaced)).foregroundStyle(.red)
                            }
                            Spacer(minLength: 0)
                        }
                        .accessibilityIdentifier("video.channelExport.record")
                    }
                }
            }
            if let sides = manifest["sidecars"] as? [[String: Any]], !sides.isEmpty {
                Text(String(localized: "Sidecars"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                ForEach(Array(sides.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 6) {
                        Text((row["kind"] as? String) ?? "")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        Text((row["file"] as? String) ?? "")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Text((row["status"] as? String) ?? "")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle((row["status"] as? String) == "done" ? Color.secondary : Color.orange)
                        if let code = row["errorCode"] as? String {
                            Text(code).font(.system(size: 9, design: .monospaced)).foregroundStyle(.red)
                        }
                        Spacer(minLength: 0)
                    }
                    .accessibilityIdentifier("video.channelExport.sidecar")
                }
            }
        }
    }

}

/// 离屏快照夹具（`videochannelexport`）：固定 manifest 摘要。
struct VideoChannelExportFixtureView: View {
    let manifest: VideoChannelExportCore.Manifest

    init() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        manifest = VideoChannelExportCore.Manifest(
            projectName: "launch-demo", projectFingerprint: "abcdef0123456789",
            sourcePath: nil, canvasWidth: 640, canvasHeight: 360, frameRate: 30,
            duration: 2.0, presetName: "H.264 1080p", startedAt: now,
            finishedAt: now.addingTimeInterval(2), status: "done",
            records: [
                .init(channelSlug: "x", displayName: "X", width: 640, height: 360,
                      duration: 2.0, file: "x/launch-demo-x.mp4",
                      sha256: "1111111111111111111111111111111111111111111111111111111111111111",
                      byteCount: 184_320,
                      coverFiles: [.init(label: "50%", time: 1.0, path: "x/cover-50%.png",
                                         sha256: "2222222222222222222222222222222222222222222222222222222222222222")],
                      status: "done", errorCode: nil),
                .init(channelSlug: "xiaohongshu", displayName: "小红书", width: 360, height: 640,
                      duration: 2.0, file: "xiaohongshu/launch-demo-xiaohongshu.mp4",
                      sha256: "3333333333333333333333333333333333333333333333333333333333333333",
                      byteCount: 142_000, coverFiles: [], status: "failed",
                      errorCode: "output-exists"),
            ],
            estimatedOutputs: 6, projectChangedDuringRun: false, cancelled: false,
            sidecars: [
                .init(kind: "subtitles", format: "srt", file: "sidecars/subtitles.srt",
                      status: "done", cueCount: 2, markerCount: nil,
                      byteCount: 128, sha256: "4444444444444444444444444444444444444444444444444444444444444444",
                      errorCode: nil),
                .init(kind: "chapters", format: "txt", file: "sidecars/chapters.txt",
                      status: "done", cueCount: nil, markerCount: 1,
                      byteCount: 18, sha256: "5555555555555555555555555555555555555555555555555555555555555555",
                      errorCode: nil),
            ])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "Channel Export Pack")).font(.headline)
            Text("ChannelExports/launch-demo-20261217-090000/manifest.json")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.tertiary)
            ForEach(Array(manifest.records.enumerated()), id: \.offset) { _, record in
                HStack(spacing: 6) {
                    Text(record.channelSlug).font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    Text("\(record.width)×\(record.height)").font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                    Text(record.status).font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(record.status == "done" ? Color.secondary : Color.orange)
                    if let code = record.errorCode {
                        Text(code).font(.system(size: 9.5, design: .monospaced)).foregroundStyle(.red)
                    }
                    Spacer()
                }
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
            }
            if let sidecars = manifest.sidecars {
                ForEach(Array(sidecars.enumerated()), id: \.offset) { _, side in
                    HStack(spacing: 6) {
                        Text(side.kind).font(.system(size: 10, weight: .semibold, design: .monospaced))
                        Text(side.file).font(.system(size: 9.5, design: .monospaced)).foregroundStyle(.secondary)
                        Text(side.status).font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(side.status == "done" ? Color.secondary : Color.orange)
                        Spacer()
                    }
                    .padding(4)
                    .background(RoundedRectangle(cornerRadius: 5)
                        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.35)))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("video.channelExport.fixture")
    }
}
