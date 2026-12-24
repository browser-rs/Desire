import Foundation

/// 后台任务的取消/重试分派（v0.8.39）：Agent 工具、自动化桥、Remote 共用
/// 一份实现，避免三处各写一套导致行为漂移。
@MainActor
enum JobControl {
    static func cancel(_ id: UUID) -> Result<String, CommandLaunchError> {
        guard let job = JobStore.shared.allJobs.first(where: { $0.id == id }) else {
            return .failure(CommandLaunchError(String(localized: "No background task with that id")))
        }
        if job.kind == .command {
            guard BackgroundCommandStore.shared.runningIDs.contains(id) else {
                return .failure(CommandLaunchError(
                    String(localized: "That command is not running (state: \(job.state.label))")))
            }
            BackgroundCommandStore.shared.cancel(id)
            return .success(String(localized: "Cancellation requested for \(job.title)."))
        }
        if job.source == "image-batch-edit" {
            guard job.state == .running,
                  ImageBatchEditStore.shared.cancel(jobID: id) else {
                return .failure(CommandLaunchError(
                    String(localized: "That batch is not running (state: \(job.state.label))")))
            }
            return .success(String(localized: "Cancellation requested for the batch edit."))
        }
        if job.source == "image-batch-watermark" {
            guard job.state == .running,
                  ImageBatchWatermarkStore.shared.cancel(jobID: id) else {
                return .failure(CommandLaunchError(
                    String(localized: "That batch is not running (state: \(job.state.label))")))
            }
            return .success(String(localized: "Cancellation requested for the batch watermark."))
        }
        if job.source == "office-batch" {
            guard job.state == .running,
                  OfficeBatchStore.shared.cancel(jobID: id) else {
                return .failure(CommandLaunchError(
                    String(localized: "That batch is not running (state: \(job.state.label))")))
            }
            return .success(String(localized: "Cancellation requested for the office batch."))
        }
        if job.source == "videoBatch" {
            guard job.state == .running,
                  VideoBatchStore.shared.cancel(jobID: id) else {
                return .failure(CommandLaunchError(
                    String(localized: "That batch is not running (state: \(job.state.label))")))
            }
            return .success(String(localized: "Cancellation requested for the video batch."))
        }
        // v0.9.53 V-25：VideoPro 导出队列条目取消（queued/running 可取消）。
        if job.source == "videopro" {
            guard let entry = VideoExportQueue.shared.entries.first(where: { $0.id == id }),
                  entry.state == "queued" || entry.state == "running" else {
                return .failure(CommandLaunchError(
                    String(localized: "That export is not running (state: \(job.state.label))")))
            }
            VideoExportQueue.shared.cancel(id)
            return .success(String(localized: "Cancellation requested for the export."))
        }
        let external = job.externalID ?? ""
        if job.source == "batchTool" {
            guard BatchToolStore.shared.jobID == id else {
                return .failure(CommandLaunchError(
                    String(localized: "That batch is not running (state: \(job.state.label))")))
            }
            BatchToolStore.shared.cancel()
            return .success(String(localized: "Cancellation requested for the batch."))
        }
        if external.hasPrefix("batch-"),
           let batchID = UUID(uuidString: String(external.dropFirst("batch-".count))) {
            BatchMediaExportStore.shared.cancel(batchID: batchID)
            return .success(String(localized: "Cancellation requested for the batch download."))
        }
        if external.hasPrefix("download-"),
           let downloadID = UUID(uuidString: String(external.dropFirst("download-".count))) {
            DownloadStore.live?.remove(id: downloadID)
            return .success(String(localized: "Download removed and transfer cancelled."))
        }
        if external.hasPrefix("export-"),
           let exportID = UUID(uuidString: String(external.dropFirst("export-".count))) {
            MediaExportStore.shared.cancel(id: exportID)
            return .success(String(localized: "Cancellation requested for the media export."))
        }
        return .failure(CommandLaunchError(
            String(localized: "This kind of task cannot be cancelled from here (state: \(job.state.label))")))
    }

    // MARK: - 暂停/恢复（v0.9.5 件 4-1）

    static func pause(_ id: UUID) -> Result<String, CommandLaunchError> {
        guard let job = JobStore.shared.allJobs.first(where: { $0.id == id }) else {
            return .failure(CommandLaunchError(String(localized: "No background task with that id")))
        }
        guard job.kind == .command else {
            return .failure(CommandLaunchError(
                String(localized: "Only background commands can be paused.")))
        }
        guard job.state == .running else {
            return .failure(CommandLaunchError(
                String(localized: "That command is not running (state: \(job.state.label))")))
        }
        guard BackgroundCommandStore.shared.pause(id) else {
            return .failure(CommandLaunchError(
                String(localized: "Could not pause that command (it may have just finished).")))
        }
        return .success(String(localized: "Paused \(job.title)."))
    }

    static func resume(_ id: UUID) -> Result<String, CommandLaunchError> {
        guard let job = JobStore.shared.allJobs.first(where: { $0.id == id }) else {
            return .failure(CommandLaunchError(String(localized: "No background task with that id")))
        }
        guard job.kind == .command else {
            return .failure(CommandLaunchError(
                String(localized: "Only background commands can be resumed.")))
        }
        guard job.state == .paused else {
            return .failure(CommandLaunchError(
                String(localized: "That command is not paused (state: \(job.state.label))")))
        }
        guard BackgroundCommandStore.shared.resume(id) else {
            return .failure(CommandLaunchError(
                String(localized: "Could not resume that command (it may have just finished).")))
        }
        return .success(String(localized: "Resumed \(job.title)."))
    }

    static func retry(_ id: UUID) async -> Result<UUID, CommandLaunchError> {        guard let job = JobStore.shared.allJobs.first(where: { $0.id == id }) else {
            return .failure(CommandLaunchError(String(localized: "No background task with that id")))
        }
        guard job.kind == .command else {
            return .failure(CommandLaunchError(
                String(localized: "Retry is not available for \(job.kind.label) tasks yet.")))
        }
        switch await BackgroundCommandStore.shared.retry(id) {
        case .success(let newID):
            return .success(newID)
        case .failure(let error):
            return .failure(error)
        }
    }
}
