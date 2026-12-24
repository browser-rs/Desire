import AppKit
import SwiftUI

/// 任务详情（v0.8.40）：状态/进度/退出码/产物/日志尾部与操作。
struct JobDetailView: View {
    @ObservedObject private var jobs = JobStore.shared
    @ObservedObject private var watches = JobWatchStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent: Color
    let jobID: UUID
    @State private var logTail = ""
    @State private var message: String?
    @State private var tracePresentation: RunTraceSheet.Presentation?
    @State private var imageBatchView: ImageBatchEditStore.ManifestView?
    @State private var imageBatchMessage: String?
    @State private var showImageBatchOverrides = false
    @State private var imageBatchWatermarkView: ImageBatchWatermarkStore.ManifestView?
    @State private var imageBatchWatermarkMessage: String?
    @State private var officeBatchView: OfficeBatchStore.ManifestView?
    @State private var officeBatchMessage: String?
    @State private var videoBatchView: VideoBatchStore.ManifestView?
    @State private var videoBatchMessage: String?

    private var job: JobRecord? {
        jobs.allJobs.first { $0.id == jobID }
    }

    private var watch: JobWatch? {
        watches.active.first { $0.jobIDs.contains(jobID.uuidString) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: job?.kind.icon ?? "square.stack.3d.up")
                    .foregroundStyle(appAccent)
                Text(job?.title ?? String(localized: "Job"))
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                Spacer()
                Button(String(localized: "Run Trace")) {
                    tracePresentation = RunTraceSheet.presentation(
                        title: String(localized: "Run Trace"),
                        result: RunTraceService.shared.trace(jobID: jobID))
                }
                .controlSize(.small)
                .accessibilityIdentifier("jobs.trace")
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.borderless)
            }

            if let job {
                HStack(spacing: 10) {
                    Text(job.kind.label)
                    Text(job.state.label)
                        .foregroundStyle(color(for: job.state))
                    if let progress = job.progress, job.state == .running {
                        ProgressView(value: progress)
                            .frame(width: 100)
                        Text("\(Int((progress * 100).rounded()))%")
                            .font(.system(size: 10, design: .monospaced))
                    }
                    if let exit = job.exitCode {
                        Text("exit \(exit)")
                            .font(.system(size: 10, design: .monospaced))
                    }
                    Spacer()
                }
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)

                if !job.detail.isEmpty {
                    Text(job.detail)
                        .font(.system(size: 11))
                }
                if let error = job.error, !error.isEmpty {
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                }
                if let artifact = job.artifactURL, !artifact.isEmpty {
                    HStack(spacing: 6) {
                        Text(String(localized: "Output: "))
                            .foregroundStyle(.secondary)
                        Text(artifact)
                            .font(.system(size: 10, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button(String(localized: "Open")) { open(artifact) }
                            .controlSize(.small)
                    }
                    .font(.system(size: 10.5))
                }
                if job.source == "image-batch-edit", let imageBatchView {
                    ImageBatchEditSummaryView(
                        summary: imageBatchView.summary,
                        outputDir: imageBatchView.outputDir,
                        manifestPath: imageBatchView.outputDir + "/manifest.json",
                        canRetry: !job.state.isActive && imageBatchView.summary.failed > 0,
                        onRetry: retryImageBatch,
                        canResume: !job.state.isActive
                            && (imageBatchView.summary.cancelled + imageBatchView.summary.pending) > 0,
                        onResume: resumeImageBatch,
                        onOverrides: { showImageBatchOverrides = true })
                    if let imageBatchMessage {
                        Text(imageBatchMessage)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                if job.source == "image-batch-watermark", let imageBatchWatermarkView {
                    ImageBatchWatermarkSummaryView(
                        summary: imageBatchWatermarkView.manifest.summary,
                        outputDir: imageBatchWatermarkView.outputDir.path,
                        manifestPath: ImageBatchWatermarkStore.manifestURL(
                            outputDir: imageBatchWatermarkView.outputDir).path,
                        failedItems: imageBatchWatermarkView.manifest.items.filter { $0.state == .failed },
                        canRetry: !job.state.isActive && imageBatchWatermarkView.manifest.summary.failed > 0,
                        onRetry: retryImageBatchWatermark)
                    if let imageBatchWatermarkMessage {
                        Text(imageBatchWatermarkMessage)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                if job.source == "office-batch", let officeBatchView {
                    OfficeBatchSummaryView(
                        summary: officeBatchView.summary,
                        outputDir: officeBatchView.outputDir,
                        manifestPath: officeBatchView.outputDir + "/manifest.json",
                        canRetry: !job.state.isActive && officeBatchView.summary.failed > 0,
                        onRetry: retryOfficeBatch)
                    if let officeBatchMessage {
                        Text(officeBatchMessage)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                if job.source == "videoBatch", let videoBatchView {
                    VideoBatchSummaryView(
                        summary: videoBatchView.summary,
                        mode: videoBatchView.mode,
                        outputDirectoryName: videoBatchView.outputDirectoryName,
                        outputDir: videoBatchView.outputDir,
                        manifestPath: videoBatchView.manifestRelativePath,
                        failedItems: videoBatchView.failedItems,
                        canRetry: !job.state.isActive
                            && videoBatchView.mode != .concat
                            && videoBatchView.summary.failed > 0,
                        isRunning: job.state.isActive,
                        progress: job.progress,
                        onRetry: retryVideoBatch)
                    if let videoBatchMessage {
                        Text(videoBatchMessage)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                if let watch {
                    HStack(spacing: 6) {
                        Image(systemName: "bell.badge")
                        Text(String(localized: "Watching: \(JobWatchCore.conditionDescription(watch.effectiveCondition))"))
                        if watch.mode == .resume { Text(String(localized: "· resume")) }
                    }
                    .font(.system(size: 10.5))
                    .foregroundStyle(appAccent)
                }
                if let logFile = job.logFile, !logFile.isEmpty {
                    HStack(spacing: 6) {
                        Text(String(localized: "Log"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(String(localized: "Show in Finder")) {
                            NSWorkspace.shared.activateFileViewerSelecting(
                                [URL(fileURLWithPath: logFile)])
                        }
                        .controlSize(.small)
                        Button(String(localized: "Refresh")) { reloadLog() }
                            .controlSize(.small)
                    }
                    ScrollView {
                        Text(logTail.isEmpty ? String(localized: "No log output yet.") : logTail)
                            .font(.system(size: 10.5, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .padding(6)
                    }
                    .frame(maxHeight: 240)
                    .background(RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: .textBackgroundColor)))
                }

                HStack(spacing: 8) {
                    if job.kind == .command && job.state == .running {
                        Button(String(localized: "Pause")) {
                            switch JobControl.pause(job.id) {
                            case .success(let text): message = text
                            case .failure(let error): message = error.message
                            }
                        }
                        .controlSize(.small)
                    } else if job.kind == .command && job.state == .paused {
                        Button(String(localized: "Resume")) {
                            switch JobControl.resume(job.id) {
                            case .success(let text): message = text
                            case .failure(let error): message = error.message
                            }
                        }
                        .controlSize(.small)
                    }
                    if job.state.isActive {
                        Button(String(localized: "Cancel")) {
                            switch JobControl.cancel(job.id) {
                            case .success(let text): message = text
                            case .failure(let error): message = error.message
                            }
                        }
                        .controlSize(.small)
                    }
                    if job.kind == .command && (job.state == .failed || job.state == .cancelled) {
                        Button(String(localized: "Retry")) {
                            Task { @MainActor in
                                switch await JobControl.retry(job.id) {
                                case .success(let id): message = String(localized: "Retry started as job \(id.uuidString).")
                                case .failure(let error): message = error.message
                                }
                            }
                        }
                        .controlSize(.small)
                    }
                    if watch == nil && job.state.isActive {
                        Button(String(localized: "Notify")) {
                            _ = JobWatchStore.shared.register(
                                jobIDs: [job.id.uuidString],
                                conversationID: job.conversationID,
                                mode: .notify,
                                reason: String(localized: "From job detail"))
                        }
                        .controlSize(.small)
                    }
                    if let message {
                        Text(message)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                }
            } else {
                Text(String(localized: "This job is no longer in the ledger."))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
        .sheet(item: $tracePresentation) { presentation in
            RunTraceSheet(presentation: presentation)
        }
        .sheet(isPresented: $showImageBatchOverrides) {
            ImageBatchEditOverridesSheet()
        }
        .padding(18)
        .frame(width: 640, height: 560)
        // 运行中的作业自动跟日志（v0.9.2 件 11）：每秒读一次尾部，终态即停。
        // 终态后再补读一次——最后一秒内写入的行不能因为退出循环而漏掉。
        .task(id: job?.state) {
            reloadImageBatchManifest()
            reloadImageBatchWatermarkManifest()
            reloadOfficeBatchManifest()
            reloadVideoBatchManifest()
        }
        .task(id: jobID) {
            reloadLog()
            while !Task.isCancelled {
                guard let job, job.state.isActive else { break }
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { break }
                reloadLog()
            }
            reloadLog()
        }
    }

    private func reloadOfficeBatchManifest() {
        guard let job, job.source == "office-batch" else {
            officeBatchView = nil
            return
        }
        switch OfficeBatchStore.shared.manifestView(jobID: jobID) {
        case .success(let view):
            officeBatchView = view
        case .failure:
            officeBatchView = nil
        }
    }

    private func reloadImageBatchWatermarkManifest() {
        guard let job, job.source == "image-batch-watermark" else {
            imageBatchWatermarkView = nil
            return
        }
        switch ImageBatchWatermarkStore.shared.manifestView(jobID: jobID) {
        case .success(let view):
            imageBatchWatermarkView = view
        case .failure:
            imageBatchWatermarkView = nil
        }
    }

    private func retryImageBatchWatermark() {
        switch ImageBatchWatermarkStore.shared.retryFailed(jobID: jobID) {
        case .success(let outcome):
            imageBatchWatermarkMessage = String(localized: "Retry started as job \(outcome.jobID.uuidString).")
        case .failure(let error):
            imageBatchWatermarkMessage = error.localizedDescription
        }
    }

    private func reloadVideoBatchManifest() {
        guard let job, job.source == "videoBatch" else {
            videoBatchView = nil
            return
        }
        switch VideoBatchStore.shared.manifestView(jobID: jobID) {
        case .success(let view):
            videoBatchView = view
        case .failure:
            videoBatchView = nil
        }
    }

    private func retryVideoBatch() {
        switch VideoBatchStore.shared.retryFailed(jobID: jobID) {
        case .success(let outcome):
            videoBatchMessage = String(localized: "Retry started as job \(outcome.jobID.uuidString).")
        case .failure(let error):
            videoBatchMessage = error.message
        }
    }

    private func retryOfficeBatch() {
        switch OfficeBatchStore.shared.retryFailed(jobID: jobID) {
        case .success(let outcome):
            officeBatchMessage = String(localized: "Retry started as job \(outcome.jobID.uuidString).")
        case .failure(let error):
            officeBatchMessage = error.message
        }
    }

    private func reloadImageBatchManifest() {
        guard let job, job.source == "image-batch-edit" else {
            imageBatchView = nil
            return
        }
        switch ImageBatchEditStore.shared.manifestView(jobID: jobID) {
        case .success(let view):
            imageBatchView = view
        case .failure:
            imageBatchView = nil
        }
    }

    private func retryImageBatch() {
        switch ImageBatchEditStore.shared.retryFailed(jobID: jobID) {
        case .success(let outcome):
            imageBatchMessage = String(localized: "Retry started as job \(outcome.jobID.uuidString).")
        case .failure(let error):
            imageBatchMessage = error.message
        }
    }

    private func resumeImageBatch() {
        switch ImageBatchEditStore.shared.resume(jobID: jobID) {
        case .success(let outcome):
            imageBatchMessage = String(localized: "Resume started as job \(outcome.jobID.uuidString).")
        case .failure(let error):
            imageBatchMessage = error.message
        }
    }

    private func reloadLog() {
        guard let path = job?.logFile else { logTail = ""; return }
        logTail = BackgroundCommandStore.readTail(path: path, maxLines: 200)
    }

    private func open(_ path: String) {
        if path.hasPrefix("http://") || path.hasPrefix("https://") {
            TabSessionCoordinator.shared.activeTabManager?.addTab(url: path)
        } else {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        }
    }

    private func color(for state: JobRecord.State) -> Color {
        switch state {
        case .done: .green
        case .failed: .red
        case .needsReview, .needsApproval: .orange
        case .cancelled: .secondary
        default: appAccent
        }
    }
}
