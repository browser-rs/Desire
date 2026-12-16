import Foundation

/// 运行 Trace 只读组装（v0.9.33 W-03）。
///
/// 只读现有 Store / 内存记录（AgentScheduler.runs、JobStore.allJobs、
/// JobChainRunner.runs、WorkflowStore.runs、ResidentJobStore 的 checkpoint/
/// unknownRecoveryItems）；不新读写文件，不读取 prompt/context/output/receipt/log。
@MainActor
final class RunTraceService {
    static let shared = RunTraceService()

    private init() {}

    func trace(params: [String: String]) -> Result<RunTraceCore.Trace, RunTraceCore.QueryError> {
        switch RunTraceCore.Query.parse(params) {
        case .failure(let error):
            return .failure(error)
        case .success(let query):
            return trace(query: query)
        }
    }

    func trace(runID: UUID? = nil, jobID: UUID? = nil,
               chainID: UUID? = nil,
               workflowRunID: UUID? = nil) -> Result<RunTraceCore.Trace, RunTraceCore.QueryError> {
        let candidates: [RunTraceCore.Query] = [
            runID.map { .run($0) },
            jobID.map { .job($0) },
            chainID.map { .chain($0) },
            workflowRunID.map { .workflowRun($0) },
        ].compactMap { $0 }
        guard candidates.count == 1, let query = candidates.first else {
            return .failure(.invalidQuery)
        }
        return trace(query: query)
    }

    func trace(query: RunTraceCore.Query) -> Result<RunTraceCore.Trace, RunTraceCore.QueryError> {
        let snapshot = buildSnapshot()
        guard let trace = RunTraceCore.resolve(query: query,
                                               records: snapshot.records,
                                               edges: snapshot.edges) else {
            return .failure(.notFound)
        }
        return .success(trace)
    }

    static func message(for error: RunTraceCore.QueryError) -> String {
        switch error {
        case .invalidQuery:
            return String(localized: "Run trace needs exactly one valid runID, jobID, chainID, or workflowRunID.")
        case .notFound:
            return String(localized: "No matching run trace was found.")
        }
    }

    // MARK: - 组装

    private struct Snapshot {
        let records: [RunTraceCore.Record]
        let edges: [RunTraceCore.Edge]
    }

    private func buildSnapshot() -> Snapshot {
        var records: [RunTraceCore.Record] = []
        var seenRecordIDs = Set<String>()
        var edges: [RunTraceCore.Edge] = []
        var seenEdges = Set<RunTraceCore.Edge>()

        func addRecord(_ record: RunTraceCore.Record) {
            guard seenRecordIDs.insert(record.id).inserted else { return }
            records.append(record)
        }
        func addEdge(_ from: String, _ to: String, _ relation: String) {
            guard !from.isEmpty, !to.isEmpty else { return }
            let edge = RunTraceCore.Edge(from: from, to: to, relation: relation)
            guard seenEdges.insert(edge).inserted else { return }
            edges.append(edge)
        }
        func addArtifact(_ path: String, traceID: UUID,
                         status: RunTraceCore.Status) -> String {
            let id = "artifact:\(path)"
            if !seenRecordIDs.contains(id) {
                let title = URL(fileURLWithPath: path).lastPathComponent
                addRecord(RunTraceCore.Record(
                    id: id, kind: .artifact, title: title.isEmpty ? path : title,
                    status: status, traceID: traceID,
                    refs: ["artifactPath": path]))
            }
            return id
        }

        // 1. 作业账本：job 节点、产物、审批与未知恢复。
        var jobsByID: [UUID: JobRecord] = [:]
        for job in JobStore.shared.allJobs where jobsByID[job.id] == nil {
            jobsByID[job.id] = job
        }
        var jobTraceIDs: [UUID: UUID] = [:]
        let unknownItems = ResidentJobStore.shared.unknownRecoveryItems
        var unknownByJob: [UUID: [UnknownRecoveryCore.Item]] = [:]
        for item in unknownItems {
            guard let raw = item.jobID, let jobUUID = UUID(uuidString: raw) else { continue }
            unknownByJob[jobUUID, default: []].append(item)
        }
        for job in jobsByID.values.sorted(by: { $0.createdAt < $1.createdAt }) {
            let traceID = job.traceID ?? job.id
            jobTraceIDs[job.id] = traceID
            let status = RunTraceCore.jobStatus(state: job.state.rawValue,
                                                interrupted: job.interrupted)
            let jobNodeID = "job:\(job.id.uuidString)"
            addRecord(RunTraceCore.Record(
                id: jobNodeID, kind: .job, title: job.title, status: status,
                traceID: traceID, startedAt: job.createdAt, finishedAt: job.finishedAt))
            if let retryOf = job.retryOf {
                addEdge(jobNodeID, "job:\(retryOf.uuidString)", "retry-of")
            }
            if let artifact = job.artifactURL, !artifact.isEmpty {
                let artifactID = addArtifact(artifact, traceID: traceID,
                                             status: job.state == .done ? .succeeded : status)
                addEdge(jobNodeID, artifactID, "produced")
            }
            let checkpoint = ResidentJobStore.shared.checkpoint(for: job.id)
            if job.state == .needsApproval || checkpoint?.phase == .needsApproval {
                let approvalID = "approval:\(job.id.uuidString)"
                addRecord(RunTraceCore.Record(
                    id: approvalID, kind: .approval,
                    title: String(localized: "Approval"),
                    status: .waitingApproval, traceID: traceID))
                addEdge(jobNodeID, approvalID, "awaiting-approval")
            }
            if checkpoint?.phase == .unknown && (unknownByJob[job.id] ?? []).isEmpty {
                let confirmationID = "approval:confirm:\(job.id.uuidString)"
                addRecord(RunTraceCore.Record(
                    id: confirmationID, kind: .approval,
                    title: String(localized: "Confirmation"),
                    status: .waitingConfirmation, traceID: traceID))
                addEdge(jobNodeID, confirmationID, "needs-confirmation")
            }
        }
        for item in unknownItems {
            guard let rawJobID = item.jobID, let jobUUID = UUID(uuidString: rawJobID) else {
                continue
            }
            let traceID = jobTraceIDs[jobUUID] ?? jobUUID
            let confirmationID = "approval:confirm:\(item.callID)"
            addRecord(RunTraceCore.Record(
                id: confirmationID, kind: .approval,
                title: String(localized: "Confirmation"),
                status: .waitingConfirmation, traceID: traceID,
                refs: ["source": "unknown-recovery"]))
            addEdge("job:\(jobUUID.uuidString)", confirmationID, "needs-confirmation")
        }

        // 2. 作业链：chain 节点 + 显式 step 边、步骤产物。
        for run in JobChainRunner.shared.runs {
            let traceID = run.traceID ?? run.id
            let status = RunTraceCore.chainStatus(state: run.state.rawValue)
            let chainNodeID = "chain:\(run.id.uuidString)"
            addRecord(RunTraceCore.Record(
                id: chainNodeID, kind: .chain, title: run.name, status: status,
                traceID: traceID, startedAt: run.createdAt,
                finishedAt: run.state == .running ? nil : run.updatedAt))
            for (index, rawJobID) in run.startedJobIDs.enumerated() {
                guard let jobID = rawJobID else { continue }
                addEdge(chainNodeID, "job:\(jobID.uuidString)", "step-\(index + 1)")
            }
            for (index, rawPath) in (run.stepArtifacts ?? []).enumerated() {
                guard let path = rawPath, !path.isEmpty else { continue }
                let jobPath = run.startedJobIDs.indices.contains(index)
                    ? run.startedJobIDs[index].flatMap { jobsByID[$0]?.artifactURL }
                    : nil
                if jobPath == path { continue }
                let artifactID = addArtifact(path, traceID: traceID,
                                             status: status == .succeeded ? .succeeded : status)
                addEdge(chainNodeID, artifactID, "produced")
            }
        }

        // 3. 工作流运行：workflow 节点 + 失败截图产物。
        for run in WorkflowStore.shared.runs {
            let traceID = run.traceID ?? run.id
            let status = RunTraceCore.workflowStatus(ok: run.ok)
            let nodeID = "workflow:\(run.id.uuidString)"
            var refs: [String: String] = [:]
            if !run.trigger.isEmpty { refs["trigger"] = run.trigger }
            addRecord(RunTraceCore.Record(
                id: nodeID, kind: .workflowRun, title: run.workflowName,
                status: status, traceID: traceID, startedAt: run.startedAt,
                finishedAt: run.startedAt.addingTimeInterval(Double(run.durationMs) / 1000),
                refs: refs))
            if let shot = run.screenshotPath, !shot.isEmpty {
                let artifactID = addArtifact(shot, traceID: traceID, status: status)
                addEdge(nodeID, artifactID, "produced")
            }
        }

        // 4. 定时任务触发记录。
        for run in AgentScheduler.shared.runs {
            let traceID = run.traceID ?? run.id
            let status = RunTraceCore.scheduledStatus(status: run.status,
                                                       success: run.success)
            var refs: [String: String] = [:]
            if let origin = run.origin, !origin.isEmpty { refs["origin"] = origin }
            addRecord(RunTraceCore.Record(
                id: "run:\(run.id.uuidString)", kind: .scheduledRun,
                title: run.taskName, status: status, traceID: traceID,
                startedAt: run.firedAt, finishedAt: run.finishedAt, refs: refs))
        }

        // 5. 触发记录 → 共享 traceID 的链 / 工作流 / 作业（显式 started 边）。
        let runs = records.filter { $0.kind == .scheduledRun }
        for run in runs {
            guard let traceID = run.traceID else { continue }
            var chainedJobIDs = Set<String>()
            for chain in JobChainRunner.shared.runs
            where (chain.traceID ?? chain.id) == traceID {
                for jobID in chain.startedJobIDs.compactMap({ $0 }) {
                    chainedJobIDs.insert("job:\(jobID.uuidString)")
                }
            }
            let grouped = records.filter { $0.traceID == traceID && $0.id != run.id }
            for record in grouped where record.kind == .chain || record.kind == .workflowRun {
                addEdge(run.id, record.id, "started")
            }
            for record in grouped where record.kind == .job {
                guard !chainedJobIDs.contains(record.id) else { continue }
                addEdge(run.id, record.id, "started")
            }
        }

        return Snapshot(records: records, edges: edges)
    }
}
