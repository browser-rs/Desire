import AppKit
import SwiftUI

/// 渠道交付包完整性校验 Sheet（v0.9.37 V-09）：只读；deep 默认开流式 SHA-256。
struct VideoChannelExportVerifySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent
    @State private var directory = StorageRoot.requiredDownloadsDirectory.path
    @State private var deep = true
    @State private var running = false
    @State private var report: [String: Any]?
    @State private var message: String?
    @State private var task: Task<Void, Never>?

    var body: some View {
        DesireSheetScaffold(
            icon: "checkmark.shield",
            title: String(localized: "Verify Delivery Pack"),
            subtitle: String(localized: "Read-only check of manifest status, file existence, byte counts and SHA-256. Never modifies or repairs files."),
            width: 680,
            height: 520,
            scrollsContent: false,
            actions: {
                Button(String(localized: "Close")) { cancel() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    DesireSectionCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                TextField(String(localized: "Pack folder"), text: $directory)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11, design: .monospaced))
                                    .accessibilityIdentifier("video.channelVerify.directory")
                                Button(String(localized: "Choose Folder…")) { chooseFolder() }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                            }
                            Toggle(String(localized: "Verify SHA-256 (deep)"), isOn: $deep)
                                .toggleStyle(.checkbox)
                                .font(.caption)
                                .disabled(running)
                                .accessibilityIdentifier("video.channelVerify.deep")
                        }
                    }
                    if let message {
                        DesireSheetNotice(kind: .info, message: message)
                            .accessibilityIdentifier("video.channelVerify.message")
                    }
                    if let report {
                        VideoDeliveryVerifyReportView(report: report)
                    } else {
                        Text(String(localized: "Choose a folder that directly contains manifest.json (the ChannelExports/<project>-<timestamp>/ folder)."))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            },
            footer: {
                HStack(spacing: 8) {
                    if running { ProgressView().controlSize(.small) }
                    Spacer()
                    if running {
                        Button(String(localized: "Cancel")) { cancel() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                    Button(String(localized: "Verify")) { run() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(running || directory.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityIdentifier("video.channelVerify.run")
                }
            }
        )
        .accessibilityIdentifier("video.channelVerify.sheet")
        .onDisappear { task?.cancel() }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            directory = url.path
        }
    }

    private func run() {
        guard !running else { return }
        running = true
        report = nil
        message = nil
        let target = directory
        let useDeep = deep
        task = Task { @MainActor in
            let result = await VideoDeliveryVerifyService.verify(directory: target, deep: useDeep)
            running = false
            if result["ok"] as? Bool == false, let code = result["code"] as? String {
                message = (result["message"] as? String) ?? String(localized: "Verification failed: \(code)")
                return
            }
            report = result
            message = result["summary"] as? String
        }
    }

    private func cancel() {
        task?.cancel()
        running = false
        dismiss()
    }
}

/// 共享只读报告视图（Sheet + 离屏夹具）。
struct VideoDeliveryVerifyReportView: View {
    let report: [String: Any]

    private var ok: Bool { (report["ok"] as? Bool) ?? false }
    private var issues: [[String: Any]] { (report["issues"] as? [[String: Any]]) ?? [] }
    private var summary: String { (report["summary"] as? String) ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: ok ? "checkmark.seal.fill" : "xmark.octagon.fill")
                    .foregroundStyle(ok ? Color.green : Color.orange)
                Text(summary)
                    .font(.system(size: 11, weight: .semibold))
                Spacer()
                Text("checked \(report["checkedFiles"] as? Int ?? 0)")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            .accessibilityIdentifier("video.channelVerify.result")
            if issues.isEmpty {
                Text(String(localized: "No issues found. Manifest hashes, byte counts and statuses match disk."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(issues.enumerated()), id: \.offset) { _, issue in
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 6) {
                                    Text((issue["severity"] as? String) ?? "error")
                                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                        .foregroundStyle((issue["severity"] as? String) == "error" ? Color.red : Color.orange)
                                    Text((issue["code"] as? String) ?? "")
                                        .font(.system(size: 10, design: .monospaced))
                                }
                                if let path = issue["path"] as? String {
                                    Text(path)
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                Text((issue["message"] as? String) ?? "")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 5)
                                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.35)))
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// 离屏快照夹具（`videochannelverify`）：固定通过 + 缺失 + 哈希不一致。
struct VideoChannelVerifyFixtureView: View {
    let report: [String: Any]

    init() {
        report = [
            "ok": false,
            "deep": true,
            "checkedFiles": 7,
            "missingCount": 1,
            "sizeMismatchCount": 0,
            "hashMismatchCount": 1,
            "unsafePathCount": 0,
            "statusIssueCount": 0,
            "errorCount": 2,
            "warningCount": 0,
            "summary": "2 problem(s) · 1 missing · 0 size · 1 hash",
            "issues": [
                ["code": "missing-file", "severity": "error", "path": "x/cover-50%.png",
                 "message": "cover 50% file is missing"],
                ["code": "hash-mismatch", "severity": "error", "path": "x/demo-1080p.mp4",
                 "message": "channel x SHA-256 differs from manifest"],
            ],
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.shield")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Verify Delivery Pack"))
                        .font(.headline)
                    Text("ChannelExports/launch-demo-20261217-090000/")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(String(localized: "Verify"))
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color(nsColor: .controlAccentColor).opacity(0.18)))
            }
            Text(String(localized: "Verify SHA-256 (deep)"))
                .font(.caption)
                .foregroundStyle(.secondary)
            Divider()
            VideoDeliveryVerifyReportView(report: report)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("video.channelVerify.fixture")
    }
}
