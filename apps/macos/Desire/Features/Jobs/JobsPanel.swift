import AppKit
import SwiftUI

extension Notification.Name {
    /// 收件箱/其他面板请求打开 Jobs（Toolbar 拥有 sheet 状态）。
    static let openJobsPanel = Notification.Name("desire.jobs.open")
}

/// 统一作业面板（v0.8.2）：发布准备、提及扫描等作业的状态、产物与回执。
/// 不声称能取消底层任务——活动作业的按钮是 Dismiss（从视图移除）。
struct JobsPanel: View {
    @ObservedObject private var store = JobStore.shared
    @ObservedObject private var watches = JobWatchStore.shared
    @ObservedObject private var residentStore = ResidentJobStore.shared
    @ObservedObject private var queueStore = ResidentQueueStore.shared
    @ObservedObject private var eventJournal = DPPEventJournalStore.shared
    /// 作业链（v0.9.21 ④-1）：面板顶部的「作业链」段与续跑确认。
    @ObservedObject private var chains = JobChainRunner.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent: Color

    /// 三栏并行看板（v0.8.11）：false = 传统纵向列表。
    @State private var laneLayout = false
    /// 类型筛选（v0.8.39）。
    @State private var kindFilter: JobRecord.Kind?
    /// 命令模板面板（v0.8.40）。
    @State private var showTemplates = false
    @State private var detailJobID: UUID?
    /// 搜索与批量取消（v0.9.4 件 4-1）。
    @State private var searchText = ""
    @State private var selected = Set<UUID>()
    @State private var batchNote: String?
    /// 续跑确认打开的是哪条链；`chainNote` 是续跑 / 取消被拒时的原因（写在链段下面）。
    @State private var resumeChain: JobChainRunner.Snapshot?
    @State private var chainNote: String?
    @State private var queueNote: String?
    /// 链段内容的高度（量出来的；面板高度固定，链段超过上限就自己滚）。
    @State private var chainContentHeight: CGFloat = 0

    private func filtered(_ jobs: [JobRecord]) -> [JobRecord] {
        var rows = jobs
        if let kindFilter { rows = rows.filter { $0.kind == kindFilter } }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !query.isEmpty {
            rows = rows.filter { job in
                [job.title, job.detail, job.error ?? "", job.receipt ?? ""]
                    .contains { $0.lowercased().contains(query) }
            }
        }
        return rows
    }

    private var queuedOnly: [JobRecord] { filtered(store.active.filter { $0.state == .queued }) }
    private var runningOnly: [JobRecord] { filtered(store.active.filter { $0.state == .running || $0.state == .paused }) }

    private var lanesView: some View {
        HStack(alignment: .top, spacing: 12) {
            lane(String(localized: "Queued"), jobs: queuedOnly, tint: .secondary)
            lane(String(localized: "Running"), jobs: runningOnly, tint: appAccent)
            lane(String(localized: "Done Today"), jobs: finished, tint: .green)
        }
    }

    private func lane(_ title: String, jobs: [JobRecord], tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)
                Text("\(jobs.count)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            ForEach(jobs.prefix(12)) { job in
                row(job)
            }
            if jobs.count > 12 {
                Text("+\(jobs.count - 12)")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor).opacity(0.45)))
    }

    private var running: [JobRecord] {
        filtered(store.allJobs.filter {
            $0.state == .queued || $0.state == .running || $0.state == .paused
        })
    }

    private var review: [JobRecord] { filtered(store.needsReview) }
    private var interrupted: [JobRecord] { filtered(store.interrupted) }
    private var failed: [JobRecord] {
        filtered(store.failed.filter { $0.interrupted != true })
    }
    private var finished: [JobRecord] { Array(filtered(store.finished).prefix(20)) }

    private var residentSpecs: [ResidentJobSpec] {
        residentStore.specs.filter { spec in
            guard let checkpoint = residentStore.checkpoint(for: spec.id) else { return false }
            return !JobCheckpointCore.isTerminal(checkpoint)
        }
    }

    private var unknownRecoveryItems: [UnknownRecoveryCore.Item] {
        residentStore.unknownRecoveryItems
    }

    private func unknownReasonLabel(_ reason: UnknownRecoveryCore.Reason) -> String {
        switch reason {
        case .inFlightAtQuit:
            return String(localized: "Job interrupted while a tool call was in flight")
        case .unconfirmedSideEffect:
            return String(localized: "Side effect could not be confirmed after restart")
        case .startedWithoutCompletion:
            return String(localized: "Tool call started but did not record completion")
        }
    }

    @ViewBuilder
    private var waitingQueueSection: some View {
        if queueStore.isPaused || !queueStore.entries.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ResidentQueueRowsView(
                    rows: queueStore.statusRows(),
                    cap: ResidentQueueControlCore.cap,
                    paused: queueStore.isPaused,
                    onCancel: { id in
                        switch queueStore.cancel(id) {
                        case .success:
                            queueNote = nil
                        case .failure(let error):
                            queueNote = error.rawValue
                        }
                    },
                    onClear: {
                        let summary = queueStore.clearCancellable()
                        queueNote = summary.skippedRunning + summary.skippedActive > 0
                            ? String(localized: "Removed \(summary.removed); kept \(summary.skippedRunning) running and \(summary.skippedActive) claimed")
                            : (summary.removed > 0 ? String(localized: "Queue cleared") : nil)
                    },
                    onTogglePause: { paused in
                        queueStore.setPaused(paused)
                        queueNote = nil
                    },
                    onReorder: { id, direction in
                        switch queueStore.reorder(id: id, direction: direction) {
                        case .success:
                            queueNote = nil
                        case .failure(let error):
                            queueNote = error.rawValue
                        }
                    },
                    pausedSources: queueStore.pausedSources,
                    onToggleSourcePause: { source, paused in
                        switch queueStore.setSourcePaused(source, paused: paused) {
                        case .success:
                            queueNote = nil
                        case .failure(let error):
                            queueNote = error.rawValue
                        }
                    },
                    onCancelSource: { source in
                        switch queueStore.cancelPending(sourceKey: source, confirm: true) {
                        case .success(let result):
                            queueNote = String(format: String(localized: "Removed %lld; kept %lld running and %lld claimed for %@"),
                                               Int64(result.removed), Int64(result.skippedRunning),
                                               Int64(result.skippedActive), result.sourceKey)
                        case .failure(let error):
                            queueNote = error.rawValue
                        }
                    })
                if let queueNote {
                    Text(queueNote)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.orange)
                        .accessibilityIdentifier("jobs.queue.note")
                }
            }
        }
    }

    @ViewBuilder
    private var residentSection: some View {
        if !residentSpecs.isEmpty || !unknownRecoveryItems.isEmpty
            || !eventJournal.deadLetters().isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "moon.stars")
                        .font(.system(size: 11))
                        .foregroundStyle(appAccent)
                    Text("Continues after quit")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text("\(residentSpecs.count)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                ForEach(residentSpecs.prefix(3)) { spec in
                    HStack(spacing: 6) {
                        Text(spec.title)
                            .font(.system(size: 11))
                            .lineLimit(1)
                        Text(residentStore.checkpoint(for: spec.id)?.phase.rawValue ?? "—")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                        Spacer()
                    }
                }
                if !unknownRecoveryItems.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 5) {
                            Image(systemName: "questionmark.circle.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(.orange)
                            Text(String(localized: "Unknown side effects — check before retrying"))
                                .font(.system(size: 10.5, weight: .semibold))
                            Text("\(unknownRecoveryItems.count)")
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(.tertiary)
                        }
                        ForEach(unknownRecoveryItems.prefix(3), id: \.callID) { item in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(item.jobTitle ?? item.tool)
                                        .font(.system(size: 10.5, weight: .medium))
                                        .lineLimit(1)
                                    Text(item.tool)
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text(unknownReasonLabel(item.reason))
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(.orange)
                                        .lineLimit(1)
                                }
                                Text(String(localized: "No external result was recorded — verify before choosing. This action never replays automatically."))
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                                HStack(spacing: 6) {
                                    Button(String(localized: "Completed and Continue")) {
                                        _ = residentStore.resolveUnknown(
                                            callID: item.callID, jobID: item.jobID,
                                            action: .completed, source: "ui")
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.mini)
                                    .accessibilityIdentifier("jobs.unknown.\(item.callID).completed")
                                    Button(String(localized: "Allow Retry")) {
                                        _ = residentStore.resolveUnknown(
                                            callID: item.callID, jobID: item.jobID,
                                            action: .retry, source: "ui")
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                    .accessibilityIdentifier("jobs.unknown.\(item.callID).retry")
                                    Button(String(localized: "Cancel Task")) {
                                        _ = residentStore.resolveUnknown(
                                            callID: item.callID, jobID: item.jobID,
                                            action: .cancel, source: "ui")
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                    .accessibilityIdentifier("jobs.unknown.\(item.callID).cancel")
                                }
                            }
                            .padding(6)
                            .background(RoundedRectangle(cornerRadius: 6)
                                .fill(Color.orange.opacity(0.06)))
                        }
                    }
                    .padding(.top, 4)
                }
                if !eventJournal.deadLetters().isEmpty {
                    HStack(spacing: 6) {
                        Text("\(eventJournal.deadLetters().count) DPP event(s) failed")
                            .font(.system(size: 10))
                            .foregroundStyle(.orange)
                        Spacer()
                        Button(String(localized: "Retry")) {
                            eventJournal.retry(ids: Set(eventJournal.deadLetters().map(\.id)))
                        }
                        .controlSize(.small)
                    }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.35)))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Jobs")
                        .font(.system(size: 16, weight: .semibold))
                    let metrics = JobMetricsCore.today(store.allJobs)
                    Text("\(store.active.count) active · \(review.count) need review · \(failed.count) failed")
                    if metrics.total > 0 {
                        Text(String(localized: "Today: \(metrics.done) done · \(metrics.failed) failed")
                            + " · "
                            + (metrics.successRate.map {
                                String(localized: "\(Int(($0 * 100).rounded()))% success")
                            } ?? String(localized: "—"))
                            + (metrics.averageDuration.map {
                                " · " + String(localized: "avg \(Int($0.rounded()))s")
                            } ?? ""))
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    }
                    Button {
                        laneLayout.toggle()
                    } label: {
                        Image(systemName: laneLayout ? "list.bullet" : "rectangle.split.3x1")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                    .help(laneLayout ? "List view" : "Board view (3 lanes)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Menu {
                    Button(String(localized: "All kinds")) { kindFilter = nil }
                    Divider()
                    ForEach(JobRecord.Kind.allCases, id: \.self) { kind in
                        Button(kind.label) { kindFilter = kind }
                    }
                } label: {
                    Label(kindFilter?.label ?? String(localized: "All kinds"),
                          systemImage: kindFilter?.icon ?? "line.3.horizontal.decrease")
                        .font(.system(size: 11))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                    TextField(String(localized: "Search jobs"), text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11))
                        .frame(width: 150)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
                Button(String(localized: "Templates")) {
                    showTemplates = true
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Button(String(localized: "Clear Finished")) {
                    store.clearFinished()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(finished.isEmpty)
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }

            if !selected.isEmpty {
                HStack(spacing: 8) {
                    Text("\(selected.count) selected")
                        .font(.system(size: 11, weight: .medium))
                    if let batchNote {
                        Text(batchNote).font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(String(localized: "Cancel Selected")) { cancelSelected() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    Button(String(localized: "Clear Selection")) { selected.removeAll(); batchNote = nil }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }

            chainSection
            if store.allJobs.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "square.stack.3d.up")
                        .font(.system(size: 24))
                        .foregroundStyle(.tertiary)
                    Text("No jobs yet")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("Publish preparation, mention scans and campaign work show up here.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else if laneLayout {
                ScrollView { lanesView }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        waitingQueueSection
                        residentSection
                        section(String(localized: "Needs review"), jobs: review)
                        section(String(localized: "Running"), jobs: running)
                        section(String(localized: "Interrupted"), jobs: interrupted)
                        section(String(localized: "Failed"), jobs: failed)
                        section(String(localized: "Finished"), jobs: finished)
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 640, height: 560)
        .sheet(isPresented: $showTemplates) {
            JobTemplatesPanel()
        }
        .sheet(isPresented: Binding(
            get: { detailJobID != nil },
            set: { if !$0 { detailJobID = nil } })) {
            if let detailJobID {
                JobDetailView(jobID: detailJobID)
            }
        }
        .sheet(isPresented: Binding(
            get: { resumeChain != nil },
            set: { if !$0 { resumeChain = nil } })) {
            if let chain = resumeChain {
                JobChainResumeSheet(chain: chain) { drafts in
                    resumeChain = nil
                    guard let drafts else { return }
                    // 跳出 sheet 的收起事务再动 store。
                    Task { @MainActor in
                        if case .failure(let error) = await chains.resume(runID: chain.id,
                                                                         stepDraft: drafts) {
                            chainNote = error.message
                        } else {
                            chainNote = nil
                        }
                    }
                }
            }
        }
    }

    /// 链段最多占多高。面板是固定的 640×560：链段不设上限时，几条链加一次"显示步骤"
    /// 就把上面的统计挤变形、下面的作业列表挤成一行（2026-12-13 截图实踩）。
    private static let chainSectionMaxHeight: CGFloat = 210

    /// 作业链段（v0.9.21 ④-1）：有链才出现。内容不足上限时贴着内容，超过了在段内滚动。
    @ViewBuilder
    private var chainSection: some View {
        if !chains.snapshots.isEmpty || chainNote != nil {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    JobChainSection(
                        chains: chains.snapshots,
                        onResume: { resumeChain = $0 },
                        onCancel: { chain in
                            chainNote = chains.cancel(runID: chain.id)
                        },
                        onOpenJob: { detailJobID = $0 })
                    if let chainNote {
                        Text(chainNote)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                    chainContentHeight = $0
                }
            }
            .frame(height: min(chainContentHeight, Self.chainSectionMaxHeight))
        }
    }

    @ViewBuilder
    private func section(_ title: String, jobs: [JobRecord]) -> some View {
        if !jobs.isEmpty {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            VStack(spacing: 0) {
                ForEach(jobs) { job in
                    row(job)
                    Divider().opacity(0.35)
                }
            }
        }
    }

    private func cancelSelected() {
        let activeCommands = store.allJobs.filter {
            selected.contains($0.id) && $0.kind == .command && $0.state.isActive
        }
        for job in activeCommands {
            BackgroundCommandStore.shared.cancel(job.id)
        }
        let skipped = selected.count - activeCommands.count
        batchNote = String(format: String(localized: "Cancelled %lld"), activeCommands.count)
            + (skipped > 0
               ? " · " + String(format: String(localized: "%lld not cancellable"), skipped)
               : "")
        selected.removeAll()
    }

    private func row(_ job: JobRecord) -> some View {
        HStack(alignment: .top, spacing: 10) {
            if job.kind == .command, job.state.isActive {
                Button {
                    if selected.contains(job.id) { selected.remove(job.id) }
                    else { selected.insert(job.id) }
                } label: {
                    Image(systemName: selected.contains(job.id)
                          ? "checkmark.square.fill" : "square")
                        .font(.system(size: 12))
                        .foregroundStyle(selected.contains(job.id) ? appAccent : Color.secondary)
                }
                .buttonStyle(.plain)
                .help(String(localized: "Select for batch cancel"))
            }
            Image(systemName: job.state.icon)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(color(for: job.state))
                .frame(width: 18)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(job.title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                HStack(spacing: 8) {
                    Text(job.kind.label)
                        .font(.system(size: 10))
                        .foregroundStyle(appAccent)
                    if !job.detail.isEmpty {
                        Text(job.detail)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Text(relative(job.updatedAt))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
                if let receipt = job.receipt, !receipt.isEmpty {
                    Text(receipt)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                if let error = job.error, !error.isEmpty {
                    Text(error)
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 4)
            Button(String(localized: "Details")) { detailJobID = job.id }
                .controlSize(.small)
            if let logFile = job.logFile, !logFile.isEmpty {
                Button(String(localized: "Log")) { open(logFile) }
                    .controlSize(.small)
            }
            if job.kind == .command && job.state == .running {
                Button(String(localized: "Pause")) {
                    _ = BackgroundCommandStore.shared.pause(job.id)
                }
                .controlSize(.small)
            } else if job.kind == .command && job.state == .paused {
                Button(String(localized: "Resume")) {
                    _ = BackgroundCommandStore.shared.resume(job.id)
                }
                .controlSize(.small)
            }
            if job.interrupted == true && job.resumable == true {
                Button(String(localized: "Resume")) {
                    Task { _ = await JobControl.retry(job.id) }
                }
                .controlSize(.small)
            } else if job.kind == .command && job.state.isActive {
                Button(String(localized: "Cancel")) {
                    BackgroundCommandStore.shared.cancel(job.id)
                }
                .controlSize(.small)
            } else if job.kind == .command && job.state == .failed {
                Button(String(localized: "Retry")) {
                    Task { _ = await BackgroundCommandStore.shared.retry(job.id) }
                }
                .controlSize(.small)
            }
            if job.state.isActive {
                if let watch = watchFor(job) {
                    // 等解锁（v0.8.63）：处置回合挂起等前台恢复。
                    if JobEventCenter.shared.pendingHandleWatchIDs.contains(watch.id) {
                        Text(String(localized: "Waiting for unlock"))
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.orange.opacity(0.12)))
                            .help(String(localized: "The handle turn is queued — it starts automatically when the session unlocks"))
                    }
                    // 模式菜单（v0.8.60）：通知 / 汇报（空闲自动汇报结果）/
                    // 处置（空闲自主重试-调参-放弃并简报）。
                    Menu {
                        ForEach([JobWatch.Mode.notify, .resume, .handle], id: \.self) { mode in
                            Button(mode.label) {
                                JobWatchStore.shared.setMode(mode, for: watch.id)
                            }
                        }
                    } label: {
                        Text(watch.mode.label)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(appAccent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(appAccent.opacity(0.12)))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.visible)
                    .controlSize(.small)
                    .help(String(localized: "Watch mode"))
                } else {
                    Button(String(localized: "Notify")) {
                        _ = JobWatchStore.shared.register(
                            jobIDs: [job.id.uuidString],
                            conversationID: job.conversationID,
                            mode: .notify,
                            reason: String(localized: "From Jobs panel"))
                    }
                    .controlSize(.small)
                }
            }
            if let artifact = job.artifactURL, !artifact.isEmpty {
                Button(String(localized: "Open")) { open(artifact) }
                    .controlSize(.small)
                // 产物中心（v0.8.57）：跨 Job 视图直达。
                Button(String(localized: "Artifacts")) {
                    NotificationCenter.default.post(name: .openArtifactsPanel, object: nil)
                }
                .controlSize(.small)
                .help(String(localized: "Show in Artifacts"))
                // 任务产出统一出件（v0.8.15）：本地 md/txt/csv 产物一键转
                // docx/rtf 正式文件（exportDocument 管道），转好在 Finder 选中。
                if isExportableArtifact(artifact) {
                    Menu {
                        Button(String(localized: "Word (.docx)")) { exportArtifact(artifact, format: "docx") }
                        Button(String(localized: "RTF (.rtf)")) { exportArtifact(artifact, format: "rtf") }
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .controlSize(.small)
                    .help(String(localized: "Convert to a shareable document"))
                }
            }
            if job.state == .needsApproval {
                Button(String(localized: "Approve")) {
                    BackgroundAgentRunner.shared.resolveApproval(jobID: job.id, decision: .allowOnce)
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                Button(String(localized: "Deny"), role: .destructive) {
                    BackgroundAgentRunner.shared.resolveApproval(jobID: job.id, decision: .deny)
                }
                .controlSize(.small)
            } else if job.source == "activity" {
                Button(String(localized: "Activity")) {
                    CommandBus.shared.send(.showActivity)
                    dismiss()
                }
                .controlSize(.small)
            } else if job.canDismiss {
                Button(String(localized: "Dismiss")) { store.dismiss(job.id) }
                    .controlSize(.small)
            } else {
                Button {
                    store.delete(job.id)
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 7)
    }

    private func color(for state: JobRecord.State) -> Color {
        switch state {
        case .done: .green
        case .failed: .red
        case .needsReview, .needsApproval: .orange
        case .cancelled: Color.secondary
        case .queued, .running, .paused: appAccent
        }
    }

    private func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    /// 该任务当前活跃的订阅（模式菜单用；nil = 未订阅）。
    private func watchFor(_ job: JobRecord) -> JobWatch? {
        watches.active.first { $0.jobIDs.contains(job.id.uuidString) }
    }

    private func isWatched(_ job: JobRecord) -> Bool {
        watches.active.contains { $0.jobIDs.contains(job.id.uuidString) }
    }

    private func open(_ artifact: String) {
        if let url = URL(string: artifact),
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            TabSessionCoordinator.shared.activeTabManager?.addTab(url: artifact)
            dismiss()
        } else {
            NSWorkspace.shared.open(URL(fileURLWithPath: artifact))
        }
    }

    private func isExportableArtifact(_ artifact: String) -> Bool {
        guard artifact.hasPrefix("/") else { return false }
        return ["md", "txt", "csv"].contains(
            (artifact as NSString).pathExtension.lowercased())
    }

    private func exportArtifact(_ artifact: String, format: String) {
        let src = URL(fileURLWithPath: artifact)
        guard let content = try? String(contentsOf: src, encoding: .utf8) else { return }
        let dest = src.deletingPathExtension().appendingPathExtension(format)
        guard DocumentText.exportDocument(content: content, format: format, to: dest) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([dest])
    }
}
