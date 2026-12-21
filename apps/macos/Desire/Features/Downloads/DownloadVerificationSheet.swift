import AppKit
import SwiftUI

/// 下载文件完整性核验 Sheet（v0.9.38 B-09）：展示基线/实际字节与 SHA-256，
/// 只在无 hash 基线时允许显式记录基线；绝不修改下载文件或列表状态。
struct DownloadVerificationSheet: View {
    let filename: String
    let run: (@MainActor (Bool) async -> DownloadVerificationService.Outcome)?
    let revealURL: URL?
    @Environment(\.dismiss) private var dismiss
    @State private var outcome: DownloadVerificationService.Outcome?
    @State private var busy = false
    @State private var errorText: String?

    init(filename: String,
         initialOutcome: DownloadVerificationService.Outcome? = nil,
         run: (@MainActor (Bool) async -> DownloadVerificationService.Outcome)? = nil,
         revealURL: URL? = nil) {
        self.filename = filename
        self.run = run
        self.revealURL = revealURL
        _outcome = State(initialValue: initialOutcome)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "checkmark.shield",
            title: String(localized: "File Integrity Check"),
            subtitle: filename,
            accent: accentForState,
            width: 540,
            height: 400,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                    } else if let outcome, let state = outcome.state {
                        HStack(spacing: 6) {
                            Text(stateLabel(state))
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(accentForState)
                                .accessibilityIdentifier("downloads.verify.state")
                            if !outcome.ok, let code = outcome.code {
                                Text(code)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.orange)
                            }
                        }
                        DesireSectionCard(padding: 10) {
                            VStack(alignment: .leading, spacing: 6) {
                                labeled(String(localized: "Expected bytes"), bytesText(outcome.expectedBytes))
                                labeled(String(localized: "Expected SHA-256"),
                                        outcome.expectedSHA256 ?? String(localized: "Not recorded"))
                                Divider()
                                labeled(String(localized: "Actual bytes"), bytesText(outcome.actualBytes))
                                labeled(String(localized: "Actual SHA-256"),
                                        outcome.actualSHA256 ?? String(localized: "Not recorded"))
                            }
                        }
                        if outcome.code == nil {
                            Text(outcome.canRecordBaseline
                                 ? String(localized: "No content hash baseline yet. Record it to verify future changes.")
                                 : String(localized: "This check reads the file only and never modifies it."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } else if busy {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(String(localized: "Verifying…"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    if let revealURL, FileManager.default.fileExists(atPath: revealURL.path) {
                        Button(String(localized: "Reveal in Finder")) {
                            NSWorkspace.shared.activateFileViewerSelecting([revealURL])
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    Spacer()
                    if let outcome, outcome.canRecordBaseline {
                        Button(String(localized: "Record Baseline")) {
                            Task { await verify(recordBaseline: true) }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(busy)
                        .accessibilityIdentifier("downloads.verify.record")
                    }
                    if run != nil {
                        Button(String(localized: "Recheck")) {
                            Task { await verify(recordBaseline: false) }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(busy)
                        .accessibilityIdentifier("downloads.verify.recheck")
                    }
                    Button(String(localized: "Close")) { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
        )
        .accessibilityIdentifier("downloads.verify.sheet")
        .task {
            if outcome == nil { await verify(recordBaseline: false) }
        }
    }

    private var accentForState: Color {
        switch outcome?.state {
        case .verified, .sizeOnly: return .green
        case .noBaseline: return .orange
        case .missing, .sizeMismatch, .digestMismatch, .unreadable: return .red
        case nil: return .secondary
        }
    }

    private func stateLabel(_ state: DownloadVerificationCore.State) -> String {
        switch state {
        case .verified: return String(localized: "Verified")
        case .sizeOnly: return String(localized: "Size matches (no content SHA-256 baseline)")
        case .noBaseline: return String(localized: "No baseline recorded")
        case .missing: return String(localized: "File missing")
        case .sizeMismatch: return String(localized: "File size changed")
        case .digestMismatch: return String(localized: "File content changed")
        case .unreadable: return String(localized: "File unreadable")
        }
    }

    private func bytesText(_ bytes: Int64?) -> String {
        guard let bytes else { return String(localized: "Not recorded") }
        return "\(bytes) (\(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)))"
    }

    private func labeled(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 120, alignment: .leading)
            Text(value)
                .font(.system(size: 10.5, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func verify(recordBaseline: Bool) async {
        guard let run, !busy else { return }
        busy = true
        errorText = nil
        let result = await run(recordBaseline)
        busy = false
        outcome = result
        if !result.ok, let code = result.code {
            errorText = String(localized: "Could not verify this file (\(code))")
        }
    }
}

/// 离屏快照夹具（`downloadverify`）：固定 digest-mismatch 结果，数据在 init 备好。
struct DownloadVerificationFixtureView: View {
    let outcome: DownloadVerificationService.Outcome

    init() {
        outcome = DownloadVerificationService.Outcome(
            ok: true, code: nil, state: .digestMismatch,
            expectedBytes: 12_345_678,
            expectedSHA256: String(repeating: "7d3e", count: 16),
            actualBytes: 12_345_678,
            actualSHA256: String(repeating: "9a11", count: 16),
            baselineRecorded: false)
    }

    var body: some View {
        DownloadVerificationSheet(filename: "installer.dmg", initialOutcome: outcome)
    }
}
