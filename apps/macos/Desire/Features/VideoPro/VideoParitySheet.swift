import SwiftUI

/// 导出对齐报告 Sheet（v0.9.34 V-01）：只读展示 ParityReport；可重新运行。
struct VideoParitySheet: View {
    @ObservedObject var store: VideoEditorStore
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var errorText: String?

    var body: some View {
        DesireSheetScaffold(
            icon: "checkmark.shield",
            title: String(localized: "Export Parity"),
            width: 600,
            height: 420,
            actions: {
                Button(String(localized: "Run Again")) { run() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(busy)
                    .accessibilityIdentifier("video.parity.run")
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    Text(String(localized: "Reference: export-equivalent (full resolution, proxy disabled, export loudness). Preview differences are listed separately and are not failures."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if busy {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text(String(localized: "Running…"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                            .accessibilityIdentifier("video.parity.error")
                    }
                    if let report = store.lastParity {
                        DesireSectionCard(padding: 10) {
                            VideoParityReportView(report: report)
                        }
                    } else {
                        DesireSheetEmptyState(
                            symbol: "checkmark.shield",
                            title: String(localized: "No parity report yet. Run the check after a successful export."))
                    }
                }
            },
            footer: {
                HStack {
                    Spacer()
                    Button(String(localized: "Done")) { dismiss() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .keyboardShortcut(.defaultAction)
                }
            }
        )
        .accessibilityIdentifier("video.parity.sheet")
    }

    private func run() {
        guard !busy else { return }
        busy = true
        errorText = nil
        Task { @MainActor in
            defer { busy = false }
            do {
                _ = try await store.runParityCheck()
            } catch let error as VideoParityCore.VideoParityError {
                errorText = error.message
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}

/// 报告渲染（Sheet 与离屏快照共用）。
struct VideoParityReportView: View {
    let report: VideoParityCore.Report

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: report.passed ? "checkmark.circle.fill" : "xmark.octagon.fill")
                    .foregroundStyle(report.passed ? .green : .red)
                Text(report.passed ? String(localized: "Parity Passed") : String(localized: "Parity Failed"))
                    .font(.system(size: 12, weight: .semibold))
                Text(URL(fileURLWithPath: report.destination).lastPathComponent)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
            }
            .accessibilityIdentifier("video.parity.summary")
            Text(String(localized: "Frame thresholds: mean ≤ \(String(format: "%.1f", report.thresholds.maxMeanAbsDiff)) · audio Δ ≤ \(String(format: "%.1f", report.thresholds.maxAudioDeltaDB)) dB"))
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            if !report.frames.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Frames"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    ForEach(Array(report.frames.enumerated()), id: \.offset) { index, frame in
                        HStack(spacing: 8) {
                            Text(String(format: "%.2fs", frame.timestamp))
                                .font(.system(size: 9.5, design: .monospaced))
                                .frame(width: 52, alignment: .leading)
                            Text("\(frame.exportWidth)×\(frame.exportHeight)")
                                .font(.system(size: 9.5, design: .monospaced))
                                .frame(width: 80, alignment: .leading)
                            if let mean = frame.meanAbsDiff {
                                Text(String(format: String(localized: "mean %.2f · p99 %.1f · max %.0f"), mean, frame.p99AbsDiff ?? 0, frame.maxAbsDiff ?? 0))
                                    .font(.system(size: 9.5, design: .monospaced))
                            } else {
                                Text(frame.failureCode ?? "failed")
                                    .font(.system(size: 9.5, design: .monospaced))
                            }
                            Spacer()
                            Text(frame.passed ? String(localized: "Pass") : String(localized: "Fail"))
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(frame.passed ? .green : .red)
                        }
                        .accessibilityIdentifier("video.parity.frame.\(index)")
                    }
                }
            }
            if let audio = report.audio {
                Text(audioSummary(audio))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(audio.passed ? Color.secondary : Color.red)
                    .accessibilityIdentifier("video.parity.audio")
            }
            if !report.declaredPreviewDifferences.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Preview ↔ Export differences (declared, not failures)"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    ForEach(report.declaredPreviewDifferences, id: \.self) { key in
                        Text("· " + VideoParityCore.differenceDescription(key))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("video.parity.differences")
            }
            if !report.failureCodes.isEmpty {
                Text(report.failureCodes.joined(separator: " · "))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.red)
            }
            Text(report.semanticNote)
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func audioSummary(_ audio: VideoParityCore.AudioSample) -> String {
        if audio.skipped {
            return audio.passed ? String(localized: "Audio: skipped (no audio)")
                : String(localized: "Audio: track mismatch")
        }
        let ref = String(format: "%.2f", audio.referenceIntegratedLUFS ?? 0)
        let exp = String(format: "%.2f", audio.exportIntegratedLUFS ?? 0)
        let delta = String(format: "%.2f", audio.deltaLU ?? 0)
        return String(localized: "Audio: reference \(ref) LUFS · export \(exp) LUFS · Δ \(delta) dB") + " · "
            + (audio.passed ? String(localized: "Pass") : String(localized: "Fail"))
    }
}

/// 离屏快照 fixture：固定报告数据，init 备好，不访问工程/媒体。
struct VideoParityFixtureView: View {
    private let report: VideoParityCore.Report

    init() {
        let thresholds = VideoParityCore.Thresholds()
        let frames = [
            VideoParityCore.FrameSample(timestamp: 0.6, referenceWidth: 1920,
                                        referenceHeight: 1080, exportWidth: 1920,
                                        exportHeight: 1080, meanAbsDiff: 1.8,
                                        p99AbsDiff: 9, maxAbsDiff: 31, failureCode: nil,
                                        passed: true),
            VideoParityCore.FrameSample(timestamp: 3.0, referenceWidth: 1920,
                                        referenceHeight: 1080, exportWidth: 1920,
                                        exportHeight: 1080, meanAbsDiff: 2.1,
                                        p99AbsDiff: 10, maxAbsDiff: 28, failureCode: nil,
                                        passed: true),
            VideoParityCore.FrameSample(timestamp: 5.4, referenceWidth: 1920,
                                        referenceHeight: 1080, exportWidth: 1920,
                                        exportHeight: 1080, meanAbsDiff: 1.9,
                                        p99AbsDiff: 8, maxAbsDiff: 24, failureCode: nil,
                                        passed: true),
        ]
        let audio = VideoParityCore.AudioSample(
            skipped: false, skipReason: nil, referenceIntegratedLUFS: -14.2,
            exportIntegratedLUFS: -14.1, deltaLU: 0.1, referenceTruePeak: -1.0,
            exportTruePeak: -1.0, deltaTruePeakDB: 0, passed: true, failureCode: nil)
        report = VideoParityCore.makeReport(
            destination: URL(fileURLWithPath: "/tmp/clip-export.mp4"),
            context: "last-export", stale: false, thresholds: thresholds,
            frames: frames, audio: audio,
            declaredDifferences: ["proxy", "preview-resolution-cap", "preview-skips-loudness"])
    }

    var body: some View {
        SettingsContainer {
            VideoParityReportView(report: report)
                .padding(16)
        }
        .frame(width: 660, height: 520)
    }
}
