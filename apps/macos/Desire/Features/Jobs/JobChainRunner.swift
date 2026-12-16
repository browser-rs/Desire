import Combine
import Foundation
import os

/// 链失败（Result 的 Error 侧——String 不符合 Error）。
struct ChainFailure: Error {
    let message: String
}

/// 作业链运行器（v0.8.57 批 2）：链模板（JobTemplate.chainSteps）按序推进。
/// 挂点 = `JobEventCenter.recordTerminal`（每步终态回调这里推进）。
/// v0.9.21 ④-1：链记录落盘（DiskStore `ops.jobs.chains`，**本地键，不是同步域**）——
/// 看得见（每一步的状态、停因）、断了能续（`resume` 从第一个没完成的步骤接着跑，
/// 已成功的步骤不重跑）。每一步在作业台账里仍是普通作业（`_chain` 日志可回溯）。
@MainActor
final class JobChainRunner: ObservableObject {
    static let shared = JobChainRunner()
    private let log = Logger(subsystem: "me.siwi.Desire", category: "jobs")

    private static let storageKey = "ops.jobs.chains"
    private static let maxRuns = 20
    private static let retentionDays = 7

    private init() {
        runs = DiskStore.load([JobChainRun].self, key: Self.storageKey) ?? []
    }

    /// 给界面与桥看的一条链：记录 + 派生的步骤态 + 续跑点。
    struct Snapshot: Identifiable {
        let run: JobChainRun
        let statuses: [JobChainCore.StepStatus]
        /// 能续的话从哪一步（1 起）；不能续 = nil。
        let resumeFrom: Int?

        var id: UUID { run.id }
    }

    /// 最近的在前。
    @Published private(set) var runs: [JobChainRun] = []

    func snapshot(of run: JobChainRun) -> Snapshot {
        let states = statuses(of: run)
        var resumeFrom: Int?
        if run.state == .stopped, case .at(let index) = JobChainCore.resumePoint(states) {
            resumeFrom = index + 1
        }
        return Snapshot(run: run, statuses: states, resumeFrom: resumeFrom)
    }

    var snapshots: [Snapshot] { runs.map(snapshot(of:)) }

    // MARK: - 启动

    /// 启动一条链：校验 → 起第一步。返回错误文案或链 id（第一步没起来时链记录
    /// 仍在——`stopped`、带着停因，修好后续跑）。
    @discardableResult
    func start(template: JobTemplate, conversationID: UUID?,
               traceID: UUID? = nil) async -> Result<UUID, ChainFailure> {
        let steps = template.chainSteps
        if let error = JobChainCore.validationError(steps: steps) {
            return .failure(ChainFailure(message: error))
        }
        let runID = UUID()
        let run = JobChainRun(id: runID, name: template.name, steps: steps, state: .running,
                              conversationID: conversationID, templateID: template.id,
                              traceID: traceID ?? runID)
        runs.insert(run, at: 0)
        persist()
        log.info("chain '\(template.name, privacy: .public)': starting step 1/\(steps.count)")
        _ = await launchStep(at: 0, of: run, notify: false)
        return .success(run.id)
    }

    // MARK: - 推进

    /// 终态回调（JobEventCenter.recordTerminal 调）：找到持有该 jobID 的链并推进。
    /// 只有"链最靠后的一步"的终态能推动链——更早步骤的重复回调（调试端点 / 轮询
    /// 兜底）不会把后面某一步再起一遍。
    func jobDidFinish(jobID: UUID) {
        guard let runIndex = runs.firstIndex(where: {
            $0.state == .running && $0.startedJobIDs.contains(where: { $0 == jobID })
        }) else { return }
        let jobIDs = runs[runIndex].startedJobIDs
        guard let stepIndex = jobIDs.firstIndex(of: jobID), stepIndex == jobIDs.count - 1 else { return }
        let job = JobStore.shared.job(id: jobID)
        if let artifact = job?.artifactURL, !artifact.isEmpty {
            setArtifact(artifact, at: stepIndex, of: runIndex)
        }
        advance(runIndex: runIndex, stepIndex: stepIndex,
                state: job?.state.rawValue ?? "failed", failure: job?.error)
    }

    /// prompt / notify 步骤没有 JobStore 作业（v0.9.22 ④-2）：按回执直接推进。
    /// 与 jobDidFinish 同一条"只有最靠后一格能推进"的守卫。
    private func finishSyntheticStep(runID: UUID, index: Int, success: Bool, failure: String?) {
        guard let runIndex = runs.firstIndex(where: { $0.id == runID && $0.state == .running }) else { return }
        guard runs[runIndex].startedJobIDs.count - 1 == index else { return }
        advance(runIndex: runIndex, stepIndex: index,
                state: success ? "done" : "failed", failure: failure)
    }

    private func advance(runIndex: Int, stepIndex: Int, state: String, failure: String?) {
        let runName = runs[runIndex].name
        let total = runs[runIndex].steps.count
        switch JobChainCore.advance(stepCount: total,
                                    finishedStepIndex: stepIndex,
                                    state: state) {
        case .finished:
            runs[runIndex].state = .finished
            touch(runIndex)
            persist()
            log.info("chain '\(runName, privacy: .public)': finished (\(total) steps)")
        case .stopped:
            let error = failure ?? runs[runIndex].stopReason
            let reason = JobChainCore.stopReason(stepIndex: stepIndex, state: state, error: error)
            runs[runIndex].state = .stopped
            runs[runIndex].stopReason = reason
            touch(runIndex)
            persist()
            log.error("chain '\(runName, privacy: .public)': stopped — \(reason, privacy: .public)")
            JobEventCenter.shared.recordChainStopped(runs[runIndex], stepIndex: stepIndex)
            // 链停了要能看见（v0.9.22 ④-2）：无人值守时用户不在屏幕前。
            ProactiveNotificationStore.shared.deliver(
                title: String(localized: "Job chain stopped"),
                body: "\(runName): \(reason)",
                tier: .routine)
        case .start(let next):
            log.info("chain '\(runName, privacy: .public)': step \(stepIndex + 1)/\(total) done → starting \(next + 1)")
            // 先同步占住下一格，再起下一步：这一步的终态到此已经处理完，重复回调
            // 落在"最后一格"判断之外。
            while runs[runIndex].startedJobIDs.count <= next {
                runs[runIndex].startedJobIDs.append(nil)
            }
            touch(runIndex)
            persist()
            let snapshot = runs[runIndex]
            Task { @MainActor [weak self] in
                guard let self else { return }
                _ = await self.launchStep(at: next, of: snapshot, notify: true)
            }
        }
    }

    /// 启动第 `index` 步；占位符按链记录里上一步的产物替换。
    /// `notify`：这一步起不来时要不要往发起会话写备注——自动推进时要（模型那边早就不等了）；
    /// `start` / `resume` 的调用方当场拿到失败回执，不重复写。
    private func launchStep(at index: Int, of run: JobChainRun,
                            notify: Bool) async -> Result<UUID, ChainFailure> {
        guard run.steps.indices.contains(index) else {
            return stop(run.id, stepIndex: index, notify: notify,
                        reason: String(localized: "Step \(index + 1) does not exist."))
        }
        let step = run.steps[index]
        // 上一步的产物：链记录里拍的快照（台账里那条作业被清掉也还在）。
        let artifact = index > 0 ? (run.stepArtifacts?[index - 1] ?? "") : ""
        if index > 0, JobChainCore.referencesPreviousArtifact(step), artifact.isEmpty {
            return stop(run.id, stepIndex: index, notify: notify,
                        reason: String(localized: "Step \(index + 1) needs the previous step's artifact, but its path was not recorded."))
        }
        let (params, unresolved) = JobChainCore.substitute(step.params, artifactPath: artifact)
        if !unresolved.isEmpty {
            let keys = unresolved.sorted().joined(separator: ", ")
            return stop(run.id, stepIndex: index, notify: notify,
                        reason: String(localized: "Step \(index + 1) could not resolve its placeholders") + " (\(keys))")
        }
        let launch: Result<UUID, ChainFailure>
        var synthetic: (() -> Void)? = nil
        switch step.kind {
        case .command:
            let tool = params["tool"] ?? ""
            let args = JobChainEncoding.decodeArray(params["args"] ?? "[]")
            let timeout = Double(params["timeoutMinutes"] ?? "") ?? 60
            // 步骤级重试（v0.9.22 ④-2）：此前写死 1 次，网络/瞬时失败直接停链。
            let attempts = max(1, min(5, Int(params["attempts"] ?? "") ?? 1))
            let retryOn = params["retryOn"].flatMap { $0.isEmpty ? nil : $0 } ?? "nonZero"
            let inner = await BackgroundCommandStore.shared.start(
                tool: tool, args: args, title: "\(run.name) · step \(index + 1)",
                cwd: (params["cwd"] ?? "").isEmpty ? nil : params["cwd"],
                timeoutMinutes: timeout, conversationID: run.conversationID,
                report: nil, after: [], maxAttempts: attempts, retryOn: retryOn,
                priority: "normal", traceID: run.traceID)
            switch inner {
            case .success(let id): launch = .success(id)
            case .failure(let error): launch = .failure(ChainFailure(message: error.message))
            }
        case .officeBatch:
            guard let folder = params["folder"], !folder.isEmpty else {
                return stop(run.id, stepIndex: index, notify: notify,
                            reason: String(localized: "Step \(index + 1) is missing its folder"))
            }
            switch OfficeBatchStore.shared.start(
                folder: URL(fileURLWithPath: folder),
                format: params["format"] ?? "pdf",
                recursive: params["recursive"] != "false",
                conversationID: run.conversationID, report: nil,
                traceID: run.traceID) {
            case .success(let id): launch = .success(id)
            case .failure(let error): launch = .failure(ChainFailure(message: error.message))
            }
        case .imageBatch:
            guard let folder = params["folder"], !folder.isEmpty else {
                return stop(run.id, stepIndex: index, notify: notify,
                            reason: String(localized: "Step \(index + 1) is missing its folder"))
            }
            let longEdge = Int(params["longEdge"] ?? "") ?? 0
            switch ImageBatchEditStore.shared.start(
                folder: URL(fileURLWithPath: folder),
                format: params["format"] ?? "jpeg",
                quality: Double(params["quality"] ?? "") ?? 0.9,
                longEdge: longEdge >= 16 ? longEdge : nil,
                recursive: params["recursive"] != "false",
                presetName: (params["preset"] ?? "").isEmpty ? nil : params["preset"],
                conversationID: run.conversationID, traceID: run.traceID) {
            case .success(let id): launch = .success(id)
            case .failure(let error): launch = .failure(ChainFailure(message: error.message))
            }
        case .prompt:
            let text = params["prompt"] ?? ""
            let title = "\(run.name) · step \(index + 1)"
            let runID = run.id
            synthetic = { [weak self] in
                Task { @MainActor in
                    let outcome = await BackgroundAgentRunner.shared.run(
                        prompt: text, taskName: title, traceID: run.traceID)
                    self?.finishSyntheticStep(
                        runID: runID, index: index,
                        success: outcome.ok, failure: outcome.error)
                }
            }
            launch = .success(UUID())
        case .notify:
            let title = (params["title"] ?? "").isEmpty
                ? String(localized: "Job chain") : params["title"]!
            let body = params["body"] ?? ""
            ProactiveNotificationStore.shared.deliver(title: title, body: body, tier: .routine)
            let runID = run.id
            synthetic = { [weak self] in
                Task { @MainActor in
                    self?.finishSyntheticStep(runID: runID, index: index,
                                              success: true, failure: nil)
                }
            }
            launch = .success(UUID())
        }
        switch launch {
        case .success(let jobID):
            record(jobID, at: index, of: run.id)
            synthetic?()
            // 启动即失败（可执行文件解析不到、process.run() 抛错）：终态回调在登记之前
            // 就到了、链没接上——这里补一次，否则链会永远停在"运行中、这一步待执行"。
            if let job = JobStore.shared.job(id: jobID), job.isTerminal {
                jobDidFinish(jobID: jobID)
            }
            return .success(jobID)
        case .failure(let failure):
            log.error("chain '\(run.name, privacy: .public)': step \(index + 1) failed to start — \(failure.message, privacy: .public)")
            return stop(run.id, stepIndex: index, notify: notify,
                        reason: String(localized: "Step \(index + 1) failed to start") + ": " + failure.message)
        }
    }

    // MARK: - 续跑 / 取消

    /// 每一步的当前状态（作业状态从台账现查；查不到 = unknown）。
    /// 停住的链上，起不来的那一步显示成失败。
    func statuses(of run: JobChainRun) -> [JobChainCore.StepStatus] {
        let jobStates = run.startedJobIDs.map { jobID in
            jobID.flatMap { JobStore.shared.job(id: $0)?.state.rawValue }
        }
        var states = JobChainCore.markingLaunchFailure(
            JobChainCore.stepStates(stepCount: run.steps.count,
                                    startedJobIDs: run.startedJobIDs, jobStates: jobStates),
            at: run.state == .stopped ? run.launchFailedStep : nil)
        // prompt / notify 步骤没有 JobStore 行（v0.9.22 ④-2）：按链的推进位置补状态，
        // 否则面板会显示 "unknown"。
        let lastStarted = run.startedJobIDs.lastIndex(where: { $0 != nil })
        for (index, step) in run.steps.enumerated()
        where (step.kind == .prompt || step.kind == .notify)
            && run.startedJobIDs.indices.contains(index)
            && run.startedJobIDs[index] != nil {
            let laterStarted = run.startedJobIDs.indices.contains {
                $0 > index && run.startedJobIDs[$0] != nil
            }
            if run.state == .finished || laterStarted {
                states[index] = .done
            } else if run.state == .running {
                states[index] = .running
            } else if run.state == .stopped {
                states[index] = lastStarted == index ? .failed : .done
            }
        }
        return states
    }

    /// 现在能不能续、从哪一步续（只看步骤状态；链本身的状态由调用方再判）。
    func resumeDecision(of run: JobChainRun) -> JobChainCore.ResumeDecision {
        JobChainCore.resumePoint(statuses(of: run))
    }

    func chain(id: UUID) -> JobChainRun? {
        runs.first { $0.id == id }
    }

    /// 同名里最近的一条停住的链（模型按名字续跑时用）。
    func resumableChain(named name: String) -> JobChainRun? {
        runs.first { $0.name == name && $0.state == .stopped }
    }

    /// 按 id 或名字找到要续跑的链。
    func chain(id rawID: String?, name: String?) -> JobChainRun? {
        if let rawID, let id = UUID(uuidString: rawID) { return chain(id: id) }
        if let rawID, !rawID.isEmpty { return resumableChain(named: rawID) }
        if let name, !name.isEmpty { return resumableChain(named: name) }
        return nil
    }

    /// 从第一个没完成的步骤接着跑。`patch`（键 = 1 起的步号）只改续跑点及之后步骤的参数。
    /// 成功时返回从哪一步（下标）继续。
    func resume(runID: UUID, patch: [String: [String: String]]? = nil) async -> Result<Int, ChainFailure> {
        guard let index = runs.firstIndex(where: { $0.id == runID }) else {
            return .failure(ChainFailure(message: String(localized: "No chain with that id.")))
        }
        if runs[index].state == .running {
            return .failure(ChainFailure(message: String(localized: "That chain is still running — nothing to resume.")))
        }
        if runs[index].state == .finished {
            return .failure(ChainFailure(message: String(localized: "That chain already finished.")))
        }
        let point: Int
        switch resumeDecision(of: runs[index]) {
        case .busy:
            return .failure(ChainFailure(message: String(localized: "That chain is still running — nothing to resume.")))
        case .finished:
            // 台账里其实全做完了（停链之后作业又被补成完成）：把链记录补成完成。
            runs[index].state = .finished
            runs[index].stopReason = nil
            touch(index)
            persist()
            return .failure(ChainFailure(message: String(localized: "That chain already finished.")))
        case .at(let at):
            point = at
        }
        if let patch {
            let parsed = JobChainCore.parsePatch(patch)
            if let error = parsed.error { return .failure(ChainFailure(message: error)) }
            if let error = JobChainCore.patchError(steps: runs[index].steps, from: point,
                                                    patch: parsed.patch) {
                return .failure(ChainFailure(message: error))
            }
            let patched = JobChainCore.applying(patch: parsed.patch, to: runs[index].steps)
            if let error = JobChainCore.validationError(steps: patched) {
                return .failure(ChainFailure(message: error))
            }
            runs[index].steps = patched
        }
        runs[index].state = .running
        runs[index].stopReason = nil
        runs[index].launchFailedStep = nil
        touch(index)
        persist()
        let snapshot = runs[index]
        log.info("chain '\(snapshot.name, privacy: .public)': resuming at step \(point + 1)/\(snapshot.steps.count)")
        switch await launchStep(at: point, of: snapshot, notify: false) {
        case .success:
            // 续跑点那一步启动即失败（链又停了）：照实回停因，调用方修了再续。
            if let current = runs.first(where: { $0.id == runID }), current.state == .stopped {
                return .failure(ChainFailure(message: current.stopReason ?? ""))
            }
            return .success(point)
        case .failure(let error):
            return .failure(error)
        }
    }

    /// 从界面来：续跑点那一步改后的全部参数——只把改动的键当补丁，没改就原样续跑。
    func resume(runID: UUID, stepDraft drafts: [String: String]) async -> Result<Int, ChainFailure> {
        guard let run = chain(id: runID), let resumeFrom = snapshot(of: run).resumeFrom,
              run.steps.indices.contains(resumeFrom - 1) else {
            return await resume(runID: runID, patch: nil)
        }
        let original = run.steps[resumeFrom - 1].params
        let changed = drafts.filter { original[$0.key] != $0.value }
        return await resume(runID: runID,
                            patch: changed.isEmpty ? nil : ["\(resumeFrom)": changed])
    }

    /// 取消一条运行中的链：不再推进；当前步骤要是命令作业就一并取消（其余类型没有
    /// 取消口——那一步可能还会跑完，但链不会再往下走）。
    func cancel(runID: UUID) -> String? {
        guard let index = runs.firstIndex(where: { $0.id == runID }) else {
            return String(localized: "No chain with that id.")
        }
        guard runs[index].state == .running else {
            return String(localized: "That chain is not running.")
        }
        let name = runs[index].name
        for jobID in runs[index].startedJobIDs.compactMap({ $0 }) {
            if let job = JobStore.shared.job(id: jobID), job.kind == .command, job.state.isActive {
                BackgroundCommandStore.shared.cancel(jobID)
            }
        }
        runs[index].state = .stopped
        runs[index].stopReason = String(localized: "Cancelled")
        touch(index)
        persist()
        log.info("chain '\(name, privacy: .public)': cancelled")
        return nil
    }

    /// 启动对账：落盘时还在跑的链，步骤作业在退出时已被标 interrupted——全停链并写明
    /// 原因；台账里其实已全部完成的补成完成。在 `JobEventCenter.reconcileAtLaunch` 里调
    /// （那时作业的中断标记已经写好）。
    func reconcileAtLaunch() {
        var changed = false
        for index in runs.indices where runs[index].state == .running {
            switch resumeDecision(of: runs[index]) {
            case .finished:
                runs[index].state = .finished
            case .busy:
                continue
            case .at:
                runs[index].state = .stopped
                runs[index].stopReason = String(localized: "Interrupted by app restart.")
            }
            runs[index].updatedAt = Date()
            changed = true
        }
        if changed { persist() }
    }

    // MARK: - 内部

    private func record(_ jobID: UUID, at index: Int, of runID: UUID) {
        guard let runIndex = runs.firstIndex(where: { $0.id == runID }) else { return }
        while runs[runIndex].startedJobIDs.count <= index {
            runs[runIndex].startedJobIDs.append(nil)
        }
        runs[runIndex].startedJobIDs[index] = jobID
        touch(runIndex)
        persist()
    }

    private func setArtifact(_ path: String, at index: Int, of runIndex: Int) {
        var artifacts = runs[runIndex].stepArtifacts ?? []
        while artifacts.count <= index { artifacts.append(nil) }
        artifacts[index] = path
        runs[runIndex].stepArtifacts = artifacts
    }

    private func stop(_ runID: UUID, stepIndex: Int, notify: Bool,
                      reason: String) -> Result<UUID, ChainFailure> {
        if let index = runs.firstIndex(where: { $0.id == runID }) {
            runs[index].state = .stopped
            runs[index].stopReason = reason
            runs[index].launchFailedStep = stepIndex
            touch(index)
            persist()
            if notify {
                JobEventCenter.shared.recordChainStopped(runs[index], stepIndex: stepIndex)
            }
        }
        return .failure(ChainFailure(message: reason))
    }

    private func touch(_ index: Int) {
        runs[index].updatedAt = Date()
    }

    private func persist() {
        let kept = JobChainCore.pruned(runs, now: Date(), limit: Self.maxRuns, days: Self.retentionDays)
        if kept != runs { runs = kept }
        DiskStore.save(runs, key: Self.storageKey)
    }
}
