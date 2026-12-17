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
    @State private var directory = StorageRoot.requiredDownloadsDirectory.path
    @State private var running = false
    @State private var result: [String: Any]?
    @State private var message: String?
    @State private var task: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "rectangle.stack.badge.plus")
                    .foregroundStyle(appAccent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Channel Export Pack"))
                        .font(.headline)
                    Text(String(localized: "Sequential local export of channel canvases and covers into ChannelExports/<project>-<timestamp>/ with manifest.json."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(running)
            }
            Text(String(localized: "Built-in channel sizes are local defaults, not official platform specifications."))
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
            VStack(alignment: .leading, spacing: 4) {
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
            }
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
            if let message, !message.isEmpty {
                Text(message)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("video.channelExport.message")
            }
            if let result {
                resultList(result)
            }
            Spacer(minLength: 0)
            HStack {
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
        .padding(16)
        .frame(width: 620, height: 520)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("video.channelExport.sheet")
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
        let storeRef = store
        task = Task { @MainActor in
            let response = await VideoChannelExportService.run([
                "directory": dir, "channels": channels, "covers": includeCovers,
            ], store: storeRef)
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
        VStack(alignment: .leading, spacing: 4) {
            if let path = response["manifestPath"] as? String {
                Text(path)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .textSelection(.enabled)
                    .lineLimit(1)
            }
            ScrollView {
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
            .frame(maxHeight: 150)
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
            estimatedOutputs: 6, projectChangedDuringRun: false, cancelled: false)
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
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("video.channelExport.fixture")
    }
}
