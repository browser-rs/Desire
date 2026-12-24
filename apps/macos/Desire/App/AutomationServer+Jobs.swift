import AppKit
import Foundation
import os
import WebKit

/// `AutomationServer` 的Job/模板/维护端点实现（v0.9.10 ⑧-1 按域拆分）。
/// 仅搬移原 `AutomationServer.swift` 的同名方法；行为、路由和响应不变。
extension AutomationServer {
    static func jobsList(limit: Int, query rawQuery: String? = nil) -> [String: Any] {
        let store = JobStore.shared
        var all = store.allJobs
        let needle = (rawQuery ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !needle.isEmpty {
            all = all.filter { job in
                [job.title, job.detail, job.error ?? "", job.receipt ?? ""]
                    .contains { $0.lowercased().contains(needle) }
            }
        }
        let capped = all.prefix(max(1, min(limit, 300)))
        return [
            "jobs": capped.map(jobJSON),
            "summary": ["total": all.count,
                        "active": store.active.count,
                        "needsReview": store.needsReview.count,
                        "failed": store.failed.count,
                        "interrupted": store.interrupted.count,
                        "finished": store.finished.count],
        ]
    }

    static func jobJSON(_ job: JobRecord) -> [String: Any] {
        var out: [String: Any] = [
            "id": job.id.uuidString,
            "title": job.title,
            "kind": job.kind.rawValue,
            "state": job.state.rawValue,
            "detail": job.detail,
            "createdAt": ISO.string(from: job.createdAt),
            "updatedAt": ISO.string(from: job.updatedAt),
        ]
        if job.interrupted == true { out["interrupted"] = true }
        if let resumable = job.resumable { out["resumable"] = resumable }
        if let progress = job.progress { out["progress"] = progress }
        if let artifact = job.artifactURL { out["artifactURL"] = artifact }
        if let receipt = job.receipt { out["receipt"] = receipt }
        if let error = job.error { out["error"] = error }
        if let source = job.source { out["source"] = source }
        if let external = job.externalID { out["externalID"] = external }
        if let conversation = job.conversationID { out["conversationID"] = conversation.uuidString }
        if let logFile = job.logFile { out["logFile"] = logFile }
        if let exitCode = job.exitCode { out["exitCode"] = exitCode }
        if let retryOf = job.retryOf { out["retryOf"] = retryOf.uuidString }
        if let traceID = job.traceID { out["traceID"] = traceID.uuidString }
        if let finished = job.finishedAt { out["finishedAt"] = ISO.string(from: finished) }
        return out
    }

    static func jobsAction(_ body: [String: Any]) -> [String: Any] {
        let action = (string(body, "action") ?? "").lowercased()
        let store = JobStore.shared
        switch action {
        case "clearfinished":
            let before = store.jobs.count
            store.clearFinished()
            return ["ok": true, "removed": before - store.jobs.count]
        case "dismiss", "delete":
            guard let raw = string(body, "id"), let id = UUID(uuidString: raw) else {
                return ["error": "missing or invalid id"]
            }
            if action == "dismiss" { store.dismiss(id) } else { store.delete(id) }
            return ["ok": true, "id": id.uuidString]
        case "approve", "deny":
            guard let raw = string(body, "id"), let id = UUID(uuidString: raw) else {
                return ["error": "missing or invalid id"]
            }
            let decision: ApprovalDecision = action == "approve" ? .allowOnce : .deny
            guard BackgroundAgentRunner.shared.resolveApproval(jobID: id,
                                                                decision: decision) else {
                return ["error": "job has no pending approval"]
            }
            return ["ok": true, "id": id.uuidString, "decision": action]
        default:
            return ["error": "action must be dismiss | delete | clearFinished | approve | deny"]
        }
    }

    static func jobsRun(_ body: [String: Any]) async -> [String: Any] {
        guard let tool = string(body, "tool"), !tool.isEmpty else {
            return ["error": "tool is required"]
        }
        let args = (body["args"] as? [String]) ?? []
        let report: JobWatch.Mode? = {
            switch (body["report"] as? String ?? "notify").lowercased() {
            case "none": return nil
            case "resume": return .resume
            default: return .notify
            }
        }()
        let conversationID = (body["conversationId"] as? String)
            .flatMap(UUID.init(uuidString:))
        let after = ((body["after"] as? [String]) ?? []).compactMap(UUID.init(uuidString:))
        let result = await BackgroundCommandStore.shared.start(
            tool: tool, args: args,
            title: body["title"] as? String,
            cwd: body["cwd"] as? String,
            timeoutMinutes: body["timeoutMinutes"] as? Double ?? 60,
            conversationID: conversationID,
            report: report,
            after: after,
            maxAttempts: min(max(Int(body["maxAttempts"] as? Double ?? 1), 1), 5),
            retryOn: (body["retryOn"] as? String ?? "nonZero"),
            priority: (body["priority"] as? String ?? "normal"))
        switch result {
        case .success(let id):
            return ["ok": true, "jobID": id.uuidString]
        case .failure(let error):
            return ["error": error.message]
        }
    }

    static func jobsWatch(_ body: [String: Any]) -> [String: Any] {
        let rawIDs = (body["ids"] as? [String]) ?? []
        let ids = rawIDs.compactMap(UUID.init(uuidString:))
        if ids.count != rawIDs.count {
            return ["error": "invalid job id"]
        }
        let kind = (body["kind"] as? String)?.lowercased()
        let modeRaw = (body["mode"] as? String)?.lowercased() ?? "notify"
        let mode: JobWatch.Mode
        switch modeRaw {
        case "resume": mode = .resume
        case "handle": mode = .handle
        default: mode = .notify
        }
        if let error = JobWatchCore.validationError(ids: ids, kind: kind, mode: mode) {
            return ["error": error]
        }
        let targets = JobWatchCore.snapshot(ids: ids, kind: kind,
                                            jobs: JobStore.shared.allJobs)
        guard !targets.isEmpty else {
            return ["error": "no matching jobs"]
        }
        let conversationID = (body["conversationId"] as? String)
            .flatMap(UUID.init(uuidString:))
        let conditionName = (body["condition"] as? String ?? "terminal").lowercased()
        let condition: JobWatchCondition
        switch conditionName {
        case "terminal", "done", "finish":
            condition = .terminal
        case "failed", "failure":
            condition = JobWatchCondition(kind: .failed)
        case "progress":
            let value = body["progress"] as? Double ?? 0.5
            guard value > 0, value <= 1 else { return ["error": "progress must be 0-1"] }
            condition = JobWatchCondition(kind: .progress, value: value)
        case "logmatch", "log", "pattern":
            guard let pattern = body["logPattern"] as? String, !pattern.isEmpty else {
                return ["error": "logPattern is required"]
            }
            condition = JobWatchCondition(kind: .logMatch, pattern: pattern)
        case "heartbeat", "progress-report":
            let minutes = Int(body["heartbeatMinutes"] as? Double ?? 10)
            guard minutes >= 1, minutes <= 120 else {
                return ["error": "heartbeatMinutes must be 1-120"]
            }
            condition = JobWatchCondition(kind: .heartbeat, minutes: minutes)
        case "failurerate", "failure-rate":
            let value = body["failureRate"] as? Double ?? 0.3
            guard value > 0, value <= 1 else { return ["error": "failureRate must be 0-1"] }
            condition = JobWatchCondition(kind: .failureRate, value: value)
        case "stalled":
            let minutes = Int(body["stalledMinutes"] as? Double ?? 10)
            guard minutes >= 1, minutes <= 240 else {
                return ["error": "stalledMinutes must be 1-240"]
            }
            condition = JobWatchCondition(kind: .stalled, minutes: minutes)
        default:
            return ["error": "condition must be terminal|failed|progress|logMatch|heartbeat|failureRate|stalled"]
        }
        let watch = JobWatchStore.shared.register(
            jobIDs: targets.map(\.id.uuidString),
            conversationID: conversationID, mode: mode,
            reason: body["reason"] as? String, condition: condition)
        return ["ok": true,
                "watchId": watch.id.uuidString,
                "jobIDs": targets.map(\.id.uuidString),
                "mode": mode.rawValue,
                "condition": condition.kind.rawValue]
    }

    static func officeBatch(_ body: [String: Any]) -> [String: Any] {
        guard let folder = string(body, "folder"),
              let format = string(body, "format") else {
            return ["error": "folder and format are required"]
        }
        let result = OfficeBatchStore.shared.start(
            folder: URL(fileURLWithPath: (folder as NSString).expandingTildeInPath),
            format: format,
            recursive: (body["recursive"] as? Bool) ?? true,
            conversationID: nil,
            report: nil)
        switch result {
        case .success(let id):
            return ["ok": true, "jobID": id.uuidString]
        case .failure(let error):
            return ["error": error.message]
        }
    }

    static func jobsTemplateList() -> [String: Any] {
        [
            "templates": JobTemplateStore.shared.templates.map { template -> [String: Any] in
                var row: [String: Any] = [
                    "id": template.id.uuidString,
                    "name": template.name,
                    "tool": template.tool,
                    "args": template.args,
                    "timeoutMinutes": template.timeoutMinutes,
                    "maxAttempts": template.maxAttempts,
                    "retryOn": template.retryOn,
                    "priority": template.priority,
                    "createdAt": ISO.string(from: template.createdAt),
                ]
                if let cwd = template.cwd { row["cwd"] = cwd }
                return row
            },
        ]
    }

    static func jobsTemplateAction(_ body: [String: Any]) async -> [String: Any] {
        let action = (string(body, "action") ?? "save").lowercased()
        switch action {
        case "export":
            let templates = JobTemplateStore.shared.templates
            let data: Data
            do {
                data = try JobTemplateShareCore.encode(templates)
            } catch {
                return ["error": (error as? LocalizedError)?.errorDescription ?? "\(error)"]
            }
            let url = exportURL(explicit: string(body, "path"))
            guard !FileManager.default.fileExists(atPath: url.path) else {
                return ["error": "output already exists: \(url.path)"]
            }
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                return ["error": "could not write: \(error.localizedDescription)"]
            }
            // 只回计数/名称，不回显 argv（可能含本机路径）。
            return ["ok": true, "path": url.path, "count": templates.count,
                    "names": templates.map(\.name)]
        case "import":
            guard let rawPath = string(body, "path") else {
                return ["error": "path is required"]
            }
            let url = URL(fileURLWithPath:
                (rawPath as NSString).expandingTildeInPath).standardizedFileURL
            guard FileManager.default.fileExists(atPath: url.path) else {
                return ["error": "file not found"]
            }
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard values?.isRegularFile == true,
                  let size = values?.fileSize, size <= 5 * 1_024 * 1_024 else {
                return ["error": "not a regular JSON file (or larger than 5 MB)"]
            }
            guard let data = try? Data(contentsOf: url) else {
                return ["error": "could not read the file"]
            }
            let mode = JobTemplateShareCore.Mode(
                rawValue: (string(body, "mode") ?? "keep").lowercased()) ?? .keep
            let decoded: JobTemplateShareCore.Result
            do {
                decoded = try JobTemplateShareCore.decode(
                    data, existing: JobTemplateStore.shared.templates, mode: mode)
            } catch {
                return ["error": (error as? LocalizedError)?.errorDescription ?? "\(error)"]
            }
            var imported = 0
            for template in decoded.templates
            where JobTemplateStore.shared.save(template) {
                imported += 1
            }
            return ["ok": true, "imported": imported,
                    "skipped": decoded.skipped.count,
                    "names": decoded.templates.map(\.name),
                    "skippedDetails": decoded.skipped,
                    "warnings": decoded.warnings,
                    "mode": mode.rawValue]
        case "delete":
            if let raw = string(body, "id"), let id = UUID(uuidString: raw) {
                JobTemplateStore.shared.delete(id)
                return ["ok": true]
            }
            if let name = string(body, "name"),
               let template = JobTemplateStore.shared.template(named: name) {
                JobTemplateStore.shared.delete(template.id)
                return ["ok": true]
            }
            return ["error": "missing id/name"]
        case "run":
            guard let name = string(body, "name"),
                  let template = JobTemplateStore.shared.template(named: name) else {
                return ["error": "no such template"]
            }
            let report: JobWatch.Mode? = {
                switch (body["report"] as? String ?? "notify").lowercased() {
                case "none": return nil
                case "resume": return .resume
                default: return .notify
                }
            }()
            let conversationID = (body["conversationId"] as? String)
                .flatMap(UUID.init(uuidString:))
            // 作业链（v0.8.57 批 2）：steps 非空走链推进引擎。
            if !(template.steps ?? []).isEmpty {
                let chain = await JobChainRunner.shared.start(
                    template: template, conversationID: conversationID)
                switch chain {
                case .success(let chainID):
                    // 第一步没起来：链记录留着（stopped、带停因），照实回——调用方按 chainID 续跑。
                    if let run = JobChainRunner.shared.chain(id: chainID), run.state == .stopped {
                        return ["ok": false, "chainID": chainID.uuidString,
                                "steps": template.chainSteps.count,
                                "error": "chain did not start — \(run.stopReason ?? "")"]
                    }
                    return ["ok": true, "chainID": chainID.uuidString,
                            "steps": template.chainSteps.count]
                case .failure(let error):
                    return ["error": error.message]
                }
            }
            let result = await BackgroundCommandStore.shared.start(
                tool: template.tool, args: template.args, title: template.name,
                cwd: template.cwd, timeoutMinutes: template.timeoutMinutes,
                conversationID: conversationID, report: report,
                maxAttempts: template.maxAttempts, retryOn: template.retryOn,
                priority: template.priority)
            switch result {
            case .success(let id):
                return ["ok": true, "jobID": id.uuidString]
            case .failure(let error):
                return ["error": error.message]
            }
        default:
            // 作业链（v0.8.57 批 2）：steps 非空 = 链模板（tool 免填）。
            let stepsRaw = body["steps"] as? [[String: Any]] ?? []
            var chainSteps: [JobChainCore.Step] = []
            for (index, raw) in stepsRaw.enumerated() {
                let kindRaw = raw["kind"] as? String ?? "command"
                guard let kind = JobChainCore.StepKind.parse(kindRaw) else {
                    return ["error": "step \(index + 1): unknown kind \(kindRaw)"]
                }
                guard let params = raw["params"] as? [String: String] else {
                    return ["error": "step \(index + 1): params must be string->string"]
                }
                chainSteps.append(JobChainCore.Step(kind: kind, params: params))
            }
            let name = string(body, "name")
            let tool = string(body, "tool")
            if chainSteps.isEmpty {
                guard name != nil, tool != nil else {
                    return ["error": "name and tool are required"]
                }
            } else {
                guard name != nil else {
                    return ["error": "name is required"]
                }
                if let error = JobChainCore.validationError(steps: chainSteps) {
                    return ["error": error]
                }
            }
            let args = (body["args"] as? [String]) ?? []
            let existing = JobTemplateStore.shared.template(named: string(body, "name") ?? "")
            let template = JobTemplate(
                id: existing?.id ?? UUID(), name: string(body, "name") ?? "",
                tool: tool ?? "true",
                args: args, cwd: body["cwd"] as? String,
                timeoutMinutes: body["timeoutMinutes"] as? Double ?? 60,
                maxAttempts: Int(body["maxAttempts"] as? Double ?? 1),
                retryOn: (body["retryOn"] as? String ?? "nonZero"),
                priority: (body["priority"] as? String ?? "normal"),
                createdAt: existing?.createdAt ?? Date(),
                steps: chainSteps.isEmpty ? nil : chainSteps)
            guard JobTemplateStore.shared.save(template) else {
                return ["error": "invalid template"]
            }
            return ["ok": true, "id": template.id.uuidString]
        }
    }

    /// 导出位置：显式路径优先；否则 Downloads（封闭实例放 Automation 目录）。
    private static func exportURL(explicit: String?) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmm"
        let name = "Desire-JobTemplates-\(formatter.string(from: Date())).json"
        if let explicit, !explicit.trimmingCharacters(in: .whitespaces).isEmpty {
            return URL(fileURLWithPath:
                (explicit as NSString).expandingTildeInPath).standardizedFileURL
        }
        if StorageRoot.isOverridden {
            return AutomationOutput.directory.appendingPathComponent(name)
        }
        let downloads = FileManager.default.urls(for: .downloadsDirectory,
                                                 in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
        return downloads.appendingPathComponent(name)
    }

    static func jobsCancel(_ body: [String: Any]) -> [String: Any] {
        // 批量（v0.9.4 件 4-1）：ids 数组 → 逐条结果；单条保持旧回执。
        if let many = body["ids"] as? [String] {
            let ids = many.compactMap(UUID.init(uuidString:))
            guard !ids.isEmpty else { return ["error": "ids required"] }
            var results: [[String: Any]] = []
            for id in ids {
                switch JobControl.cancel(id) {
                case .success(let message):
                    results.append(["id": id.uuidString, "ok": true, "message": message])
                case .failure(let error):
                    results.append(["id": id.uuidString, "ok": false, "error": error.message])
                }
            }
            return ["ok": true,
                    "cancelled": results.filter { $0["ok"] as? Bool == true }.count,
                    "results": results]
        }
        guard let raw = string(body, "id"), let id = UUID(uuidString: raw) else {
            return ["error": "missing or invalid id"]
        }
        switch JobControl.cancel(id) {
        case .success(let message): return ["ok": true, "id": raw, "message": message]
        case .failure(let message): return ["error": message.message]
        }
    }

    static func jobsPauseResume(_ body: [String: Any], resume: Bool) -> [String: Any] {
        guard let raw = string(body, "id"), let id = UUID(uuidString: raw) else {
            return ["error": "missing or invalid id"]
        }
        let result = resume ? JobControl.resume(id) : JobControl.pause(id)
        switch result {
        case .success(let message):
            return ["ok": true, "id": raw, "state": resume ? "running" : "paused",
                    "message": message]
        case .failure(let message):
            return ["error": message.message]
        }
    }

    static func jobsRetry(_ body: [String: Any]) async -> [String: Any] {
        guard let raw = string(body, "id"), let id = UUID(uuidString: raw) else {
            return ["error": "missing or invalid id"]
        }
        switch await JobControl.retry(id) {
        case .success(let newID):
            return ["ok": true, "jobID": newID.uuidString, "retryOf": raw]
        case .failure(let message):
            return ["error": message.message]
        }
    }

    // MARK: - 作业链（v0.9.21 ④-1）

    /// 一条链的 JSON：状态、停因、每一步的状态与 jobID、续跑点（1 起；不能续 = null）。
    static func jobChainJSON(_ snapshot: JobChainRunner.Snapshot) -> [String: Any] {
        let run = snapshot.run
        var json: [String: Any] = [
            "chainID": run.id.uuidString,
            "name": run.name,
            "state": run.state.rawValue,
            "steps": run.steps.enumerated().map { offset, step -> [String: Any] in
                var item: [String: Any] = [
                    "step": offset + 1,
                    "kind": step.kind.rawValue,
                    "status": snapshot.statuses[offset].rawValue,
                    "params": step.params,
                ]
                if offset < run.startedJobIDs.count, let jobID = run.startedJobIDs[offset] {
                    item["jobID"] = jobID.uuidString
                }
                return item
            },
            "stepArtifacts": (run.stepArtifacts ?? []).map { path -> Any in
                path != nil ? path! : NSNull()
            },
            "resumeFrom": snapshot.resumeFrom != nil ? snapshot.resumeFrom! : NSNull(),
        ]
        if let traceID = run.traceID { json["traceID"] = traceID.uuidString }
        if let reason = run.stopReason {
            json["stopReason"] = reason
        } else {
            json["stopReason"] = NSNull()
        }
        return json
    }

    static func jobChainsList() -> [String: Any] {
        ["ok": true, "chains": JobChainRunner.shared.snapshots.map(jobChainJSON)]
    }

    /// `POST /jobs/chains/resume`：从第一个没完成的步骤接着跑（已成功的不重跑）。
    static func jobChainsResume(_ body: [String: Any]) async -> [String: Any] {
        let patch = body["patch"] as? [String: [String: String]]
        guard body["patch"] == nil || patch != nil else {
            return ["error": "patch must map step numbers to {parameter: value}"]
        }
        let runner = JobChainRunner.shared
        guard let run = runner.chain(id: string(body, "chainID"), name: string(body, "name")) else {
            return ["error": "no chain with that id or name"]
        }
        switch await runner.resume(runID: run.id, patch: patch) {
        case .success(let step):
            var json = jobChainJSON(runner.snapshot(of: runner.chain(id: run.id) ?? run))
            json["ok"] = true
            json["resumedFrom"] = step + 1
            return json
        case .failure(let error):
            var json = jobChainJSON(runner.snapshot(of: runner.chain(id: run.id) ?? run))
            json["error"] = error.message
            return json
        }
    }

    /// `POST /jobs/chains/cancel`：链不再推进；当前步骤是命令作业的一并取消。
    static func jobChainsCancel(_ body: [String: Any]) -> [String: Any] {
        guard let raw = string(body, "chainID"), let id = UUID(uuidString: raw) else {
            return ["error": "chainID is required"]
        }
        if let error = JobChainRunner.shared.cancel(runID: id) {
            return ["error": error]
        }
        return ["ok": true, "chainID": raw]
    }

    static func jobsLog(_ query: [String: String]) -> [String: Any] {
        guard let raw = string(query, "id"), let id = UUID(uuidString: raw),
              let job = JobStore.shared.job(id: id) else {
            return ["error": "no such job"]
        }
        guard let path = job.logFile, !path.isEmpty else {
            return ["error": "job has no log file"]
        }
        let lines = min(max(Int(string(query, "lines") ?? "") ?? 40, 1), 200)
        return ["id": raw, "logFile": path,
                "tail": BackgroundCommandStore.readTail(path: path, maxLines: lines)]
    }

    static func jobsWatches() -> [String: Any] {
        let watches = JobWatchStore.shared.watches
        return [
            "active": watches.filter { !$0.isDone }.count,
            "watches": watches.prefix(50).map { watch -> [String: Any] in
                var out: [String: Any] = [
                    "id": watch.id.uuidString,
                    "jobIDs": watch.jobIDs,
                    "mode": watch.mode.rawValue,
                    "createdAt": ISO.string(from: watch.createdAt),
                    "resumeUsed": watch.resumeUsed,
                    "condition": watch.effectiveCondition.kind.rawValue,
                ]
                if let conversation = watch.conversationID {
                    out["conversationID"] = conversation.uuidString
                }
                if let delivered = watch.deliveredAt {
                    out["deliveredAt"] = ISO.string(from: delivered)
                }
                if let reason = watch.reason { out["reason"] = reason }
                if let triggered = watch.triggeredAt {
                    out["triggeredAt"] = ISO.string(from: triggered)
                }
                if let fired = watch.firedConditionKinds { out["firedConditions"] = fired }
                return out
            },
        ]
    }

    static func playbooksList() -> [String: Any] {
        let store = PlaybookStore.shared
        return ["playbooks": store.playbooks.map { playbook -> [String: Any] in
            var row: [String: Any] = [
                "id": playbook.id.uuidString,
                "name": playbook.name,
                "summary": playbook.summary,
                "output": playbook.output.rawValue,
                "parameters": playbook.parameters.map { parameter -> [String: Any] in
                    ["key": parameter.key, "label": parameter.label,
                     "required": parameter.required,
                     "default": parameter.defaultValue,
                     "choices": parameter.choices]
                },
            ]
            if let skill = playbook.skillName { row["skill"] = skill }
            return row
        }]
    }

    static func playbookRun(_ body: [String: Any]) -> [String: Any] {
        guard let raw = string(body, "id"), let id = UUID(uuidString: raw) else {
            return ["error": "missing or invalid id"]
        }
        var values: [String: String] = [:]
        if let dict = body["values"] as? [String: Any] {
            for (key, value) in dict {
                values[key] = String(describing: value)
            }
        }
        guard let prompt = PlaybookStore.shared.compose(id: id, values: values) else {
            return ["error": "unknown playbook or missing required parameters"]
        }
        guard let session = AgentScheduler.shared.deliveryTarget else {
            return ["error": "no live agent session — open the Agent panel first"]
        }
        session.sendMessage(prompt, recordHistory: false)
        return ["ok": true, "playbook": PlaybookStore.shared.playbook(id: id)?.name ?? "",
                "prompt": prompt]
    }

    static func playbookSchedule(_ body: [String: Any]) -> [String: Any] {
        guard let raw = string(body, "id"), let id = UUID(uuidString: raw),
              let playbook = PlaybookStore.shared.playbook(id: id) else {
            return ["error": "unknown playbook id"]
        }
        if (string(body, "action") ?? "schedule").lowercased() == "remove" {
            PlaybookStore.shared.unschedule(playbook)
            return ["ok": true, "scheduled": false]
        }
        let recurrence: AgentScheduler.ScheduledTask.Recurrence
        if let dailyAt = string(body, "dailyAt") {
            let parts = dailyAt.split(separator: ":")
            guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
                  (0...23).contains(hour), (0...59).contains(minute) else {
                return ["error": "invalid dailyAt — expected HH:MM"]
            }
            recurrence = .daily(hour: hour, minute: minute)
        } else if let minutes = (body["everyMinutes"] as? Int)
                    ?? (string(body, "everyMinutes")).flatMap(Int.init) {
            recurrence = .everyMinutes(max(5, minutes))
        } else {
            return ["error": "provide dailyAt (HH:MM) or everyMinutes (>= 5)"]
        }
        guard PlaybookStore.shared.schedule(playbook, recurrence: recurrence) else {
            return ["error": "playbook has required parameters without defaults — edit it first"]
        }
        return ["ok": true, "scheduled": true,
                "task": PlaybookStore.shared.taskName(for: playbook)]
    }

    /// 请求体 → DatasetSpec（`/dataset/collect` 与 `/dataset/specs` 共用）。
    static func datasetSpec(from body: [String: Any]) -> DatasetSpec? {
        guard let url = string(body, "url"), !url.isEmpty,
              let rowSelector = string(body, "rowSelector"), !rowSelector.isEmpty else {
            return nil
        }
        var fields: [DatasetSpec.Field] = []
        if let raw = body["fields"] as? [[String: String]] {
            fields = raw.compactMap { row in
                guard let key = row["key"], let selector = row["selector"],
                      !key.isEmpty, !selector.isEmpty else { return nil }
                return DatasetSpec.Field(key: key, selector: selector)
            }
        } else if let text = string(body, "fieldsText") {
            fields = DatasetSpec.parseFields(text)
        }
        guard !fields.isEmpty else { return nil }
        let context = OffscreenProfileContext.current()
        return DatasetSpec(
            startURL: url,
            rowSelector: rowSelector,
            fields: fields,
            pagination: DatasetSpec.parsePagination(string(body, "pagination") ?? "none"),
            nextSelector: string(body, "nextSelector"),
            urlTemplate: string(body, "urlTemplate"),
            maxPages: (body["maxPages"] as? Int) ?? 10,
            maxRows: (body["maxRows"] as? Int) ?? 2000,
            dedupeKey: string(body, "dedupeKey"),
            profileID: context.profileID,
            containerID: context.containerID)
    }

    static func datasetPayload(_ result: DatasetCollector.Result) -> [String: Any] {
        ["ok": result.ok,
         "rows": result.rowCount,
         "pages": result.pageCount,
         "path": result.path ?? "",
         "errors": result.errors,
         "jobID": result.jobID.uuidString]
    }

    /// 命名规格采集（v0.9.3 件 4-1）：采完与上一份快照比较，记差异与基线。
    static func collectNamedDataset(_ named: DatasetSpecStore.NamedSpec,
                                            fileName: String?) async -> [String: Any] {
        let result = await DatasetCollector.collect(named.spec, fileName: fileName)
        var payload = datasetPayload(result)
        guard result.ok else { return payload }
        let previous = DatasetSpecStore.shared.snapshot(for: named.id)
        var snapshot = DatasetDiffCore.Snapshot(
            path: result.path ?? "", rowCount: result.rowCount, at: Date(),
            keys: result.identities, truncated: result.identitiesTruncated,
            added: nil, removed: nil)
        if let previous, !previous.truncated, !result.identitiesTruncated {
            let diff = DatasetDiffCore.diff(previous: previous.keys,
                                            current: result.identities)
            snapshot.added = diff.added
            snapshot.removed = diff.removed
            payload["added"] = diff.added
            payload["removed"] = diff.removed
        } else if previous == nil {
            payload["baseline"] = true
        } else {
            payload["diffUnavailable"] = true
        }
        DatasetSpecStore.shared.record(snapshot, for: named.id)
        return payload
    }

    static func datasetCollect(_ body: [String: Any]) async -> [String: Any] {
        // 命名规格：直接跑保存的 spec 并做快照差异。
        if let name = string(body, "name"), !name.isEmpty {
            guard let named = DatasetSpecStore.shared.specs.first(where: { $0.name == name }) else {
                return ["error": "no such dataset spec"]
            }
            return await collectNamedDataset(named, fileName: string(body, "fileName"))
        }
        guard let spec = datasetSpec(from: body) else {
            return ["error": "missing url, rowSelector or fields"]
        }
        let result = await DatasetCollector.collect(spec, fileName: string(body, "fileName"))
        return datasetPayload(result)
    }

    static func promotionGoalAdd(_ body: [String: Any]) -> [String: Any] {
        guard let title = string(body, "title"), !title.isEmpty else { return ["error": "missing title"] }
        let target = (body["targetPosts"] as? Int) ?? (body["targetPosts"] as? Double).map(Int.init)
        let domain = (string(body, "domain")).flatMap { OperationDomain(rawValue: $0.lowercased()) } ?? .promotion
        guard let goal = PromotionStore.shared.addGoal(
            title: title,
            objective: string(body, "objective") ?? "",
            domain: domain,
            platforms: (body["platforms"] as? [String]) ?? [],
            targetPosts: target,
            dueDate: promotionDate(string(body, "dueDate"))) else {
            return ["error": "title is empty"]
        }
        return ["ok": true, "goal": goalJSON(goal)]
    }

    static func promotionGoalSetActive(_ body: [String: Any]) -> [String: Any] {
        guard let id = string(body, "id"), let uuid = UUID(uuidString: id) else {
            return ["error": "missing or invalid id"]
        }
        let active = (body["active"] as? Bool) ?? ((body["active"] as? Int).map { $0 != 0 }) ?? true
        guard PromotionStore.shared.goals.contains(where: { $0.id == uuid }) else {
            return ["error": "no such goal"]
        }
        PromotionStore.shared.setGoalActive(uuid, active: active)
        return ["ok": true, "active": active]
    }

    static func promotionGoalRemove(_ body: [String: Any]) -> [String: Any] {
        guard let id = string(body, "id"), let uuid = UUID(uuidString: id) else {
            return ["error": "missing or invalid id"]
        }
        let existed = PromotionStore.shared.goals.contains { $0.id == uuid }
        PromotionStore.shared.removeGoal(uuid)
        return ["ok": existed]
    }

    static func promotionPostSave(_ body: [String: Any]) -> [String: Any] {
        let statusRaw = (string(body, "status") ?? "draft").lowercased()
        guard let status = PromotionPost.Status(rawValue: statusRaw) else {
            return ["error": "status must be idea, draft or published"]
        }
        var plannedFor: Date?? = nil
        if let plannedRaw = body["plannedFor"] as? String {
            if plannedRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                plannedFor = .some(nil)
            } else if let parsed = promotionDate(plannedRaw) {
                plannedFor = .some(parsed)
            } else {
                return ["error": "plannedFor must be yyyy-MM-dd (or ISO8601)"]
            }
        }
        // 带 id = 更新既有帖子（选题→草稿、改排期、补 URL）。
        let variantText = string(body, "variant")
        let evidenceRaw: [String]? = (body["evidenceRefs"] as? [String])
            ?? (string(body, "evidenceRefs")).map { raw in
                raw.split(whereSeparator: { $0 == "\n" || $0 == "," }).map(String.init)
            }
        if let idRaw = string(body, "id"), !idRaw.isEmpty {
            guard let uuid = UUID(uuidString: idRaw) else { return ["error": "invalid id"] }
            let goalText = string(body, "goal")
            guard let updated = PromotionStore.shared.updatePost(
                id: uuid,
                goalText: goalText.map { Optional($0) },
                platform: string(body, "platform"),
                title: string(body, "title"),
                body: string(body, "body"),
                status: status,
                url: string(body, "url"),
                plannedFor: plannedFor,
                variantLabel: variantText.map { Optional($0) },
                evidenceRefs: evidenceRaw.map { Optional($0) }) else {
                return ["error": "no post matches \(idRaw)"]
            }
            return ["ok": true, "id": updated.id.uuidString, "status": updated.status.rawValue,
                    "post": postJSON(updated)]
        }
        guard let platform = string(body, "platform"), !platform.isEmpty else { return ["error": "missing platform"] }
        guard let title = string(body, "title"), !title.isEmpty else { return ["error": "missing title"] }
        let text = string(body, "body") ?? ""
        if status != .idea, text.isEmpty { return ["error": "missing body (required for draft/published)"] }
        let outcome = PromotionStore.shared.savePost(
            goalText: string(body, "goal"), platform: platform, title: title,
            body: text, status: status, url: string(body, "url"),
            plannedFor: plannedFor.flatMap { $0 },
            variantLabel: variantText,
            evidenceRefs: evidenceRaw)
        var out: [String: Any] = [
            "ok": true, "id": outcome.post.id.uuidString,
            "status": outcome.post.status.rawValue, "post": postJSON(outcome.post),
        ]
        if let goal = outcome.matchedGoalTitle { out["goalTitle"] = goal }
        if outcome.goalMissed { out["goalMissed"] = true }
        return out
    }

    static func promotionReportFreeze(_ body: [String: Any]) -> [String: Any] {
        let days = (body["periodDays"] as? Int)
            ?? (body["periodDays"] as? Double).map(Int.init)
            ?? (body["periodDays"] as? String).flatMap(Int.init) ?? 7
        let include = (body["includeMarkdown"] as? Bool) ?? false
        return PromotionReportArchiveService.freeze(periodDays: days, includeMarkdown: include)
    }

    static func promotionReportDetail(_ query: [String: String]) -> [String: Any] {
        guard let id = query["id"], !id.isEmpty else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        let include = query["includeMarkdown"] != "0"
        return PromotionReportArchiveService.detail(id: id, includeMarkdown: include)
    }

    static func promotionReportExport(_ body: [String: Any]) -> [String: Any] {
        guard let id = string(body, "id"), let directory = string(body, "directory") else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        return PromotionReportArchiveService.export(id: id, directory: directory)
    }

    static func promotionReportDelete(_ body: [String: Any]) -> [String: Any] {
        guard let id = string(body, "id") else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        return PromotionReportArchiveService.delete(id: id)
    }

    static func promotionReportVerifyPack(_ body: [String: Any]) -> [String: Any] {
        guard let directory = string(body, "directory"), !directory.isEmpty else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        let report = PromotionReportPackVerifyService.verifyReport(directory: directory)
        return PromotionReportPackVerifyService.payload(for: report)
    }

    /// 运营周报（与 promotionReport 工具、面板复制同源）。
    static func promotionReport(_ query: [String: String]) -> [String: Any] {
        let store = PromotionStore.shared
        let days = Int(query["periodDays"] ?? "") ?? 7
        let markdown = PromotionReport.markdown(
            goals: store.goals, posts: store.posts,
            accounts: store.accounts, lessons: store.lessons,
            interactions: store.interactions,
            experiments: store.experiments,
            periodDays: max(1, days))
        return ["markdown": markdown]
    }

    static func promotionMetricsSave(_ body: [String: Any]) -> [String: Any] {
        guard let idOrURL = string(body, "idOrURL"), !idOrURL.isEmpty else {
            return ["ok": false, "code": "invalid-input", "error": "Error: missing idOrURL"]
        }
        let views = (body["views"] as? Int) ?? (body["views"] as? Double).map(Int.init)
        let likes = (body["likes"] as? Int) ?? (body["likes"] as? Double).map(Int.init)
        let comments = (body["comments"] as? Int) ?? (body["comments"] as? Double).map(Int.init)
        guard views != nil || likes != nil || comments != nil else {
            return ["ok": false, "code": "invalid-input",
                    "error": "Error: provide at least one of views/likes/comments"]
        }
        let parsed = metricProvenanceFromBody(body)
        if let code = parsed.code {
            return ["ok": false, "code": code, "error": "Error: \(parsed.message ?? code)"]
        }
        guard let post = PromotionStore.shared.recordMetrics(
            idOrURL: idOrURL, views: views, likes: likes, comments: comments,
            provenance: parsed.provenance) else {
            if parsed.provenance?.windowStart != nil || parsed.provenance?.windowEnd != nil {
                return ["ok": false, "code": "window-inverted", "error": "Error: invalid window"]
            }
            return ["ok": false, "code": "post-not-found", "error": "Error: no post matches \(idOrURL)"]
        }
        return ["ok": true, "post": postJSON(post)]
    }

    /// 解析可选指标 provenance 字段；非法来源/日期/窗口返回稳定错误码。
    static func metricProvenanceFromBody(_ body: [String: Any])
        -> (provenance: PromotionPost.MetricProvenance?, code: String?, message: String?) {
        var kind: String?
        if let raw = body["sourceKind"] as? String,
           !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let canonical = MetricProvenanceCore.canonicalSource(raw) else {
                return (nil, "unsupported-source", "unsupported-source")
            }
            kind = canonical
        }
        let label = string(body, "sourceLabel").map { String($0.prefix(120)) }
        let note = string(body, "note").map { String($0.prefix(200)) }
        func date(_ key: String) -> (Date?, Bool) {
            guard let raw = body[key], !(raw is NSNull) else { return (nil, false) }
            if let text = raw as? String,
               text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return (nil, false) }
            guard let parsed = MetricProvenanceCore.parseDate(raw) else { return (nil, true) }
            return (parsed, false)
        }
        let obs = date("observedAt")
        if obs.1 { return (nil, "invalid-date", "invalid-date(observedAt)") }
        let start = date("windowStart")
        if start.1 { return (nil, "invalid-date", "invalid-date(windowStart)") }
        let end = date("windowEnd")
        if end.1 { return (nil, "invalid-date", "invalid-date(windowEnd)") }
        if (start.0 == nil) != (end.0 == nil) {
            return (nil, "invalid-input", "windowStart and windowEnd must be provided together")
        }
        if let s = start.0, let e = end.0, s > e {
            return (nil, "window-inverted", "window-inverted")
        }
        if kind == nil && label == nil && note == nil && obs.0 == nil && start.0 == nil {
            return (nil, nil, nil)
        }
        return (PromotionPost.MetricProvenance(
            sourceKind: kind, sourceLabel: label, observedAt: obs.0,
            windowStart: start.0, windowEnd: end.0, note: note), nil, nil)
    }

    static func promotionMetricsImport(_ body: [String: Any]) -> [String: Any] {
        guard let text = string(body, "text"), !text.isEmpty else {
            return ["ok": false, "code": "invalid-input", "error": "Error: missing text"]
        }
        let apply = (body["apply"] as? Bool) ?? false
        let parsed = PromotionMetricsImport.parse(text: text)
        let matches = parsed.rows.map { row in
            (row, PromotionMetricsImport.match(row: row, posts: PromotionStore.shared.posts))
        }
        let unmatched = matches.filter { $0.1 == nil }.count
        let matched = matches.count - unmatched
        // v0.9.53 P-25：预览附旧→新 diff/动作（保留旧字段）。
        let built = PromotionMetricsImportPlanCore.buildEntries(parsed: parsed, posts: PromotionStore.shared.posts)
        let byRow = Dictionary(built.entries.map { ($0.rowIndex, $0) }, uniquingKeysWith: { first, _ in first })
        var preview: [[String: Any]] = []
        for (rowIndex, pair) in matches.enumerated().prefix(200) {
            let (row, post) = pair
            var item: [String: Any] = ["provenance": metricProvenanceJSON(row.provenance)]
            if let url = row.url { item["url"] = url }
            if let title = row.title { item["title"] = title }
            if let views = row.views { item["views"] = views }
            if let likes = row.likes { item["likes"] = likes }
            if let comments = row.comments { item["comments"] = comments }
            if let date = row.date { item["date"] = date.timeIntervalSince1970 }
            if let post { item["matchedPostID"] = post.id.uuidString; item["matchedTitle"] = post.title }
            if let entry = byRow[rowIndex] {
                item["action"] = entry.action.rawValue
                item["before"] = snapshotForBridge(entry.before)
                item["after"] = snapshotForBridge(entry.after)
                item["notes"] = entry.notes
            }
            preview.append(item)
        }
        if !apply {
            var out: [String: Any] = ["ok": true, "applied": false, "rows": parsed.rows.count,
                                      "matched": matched, "unmatched": unmatched,
                                      "skipped": parsed.skippedRows, "errors": parsed.errors,
                                      "delimiter": parsed.delimiter, "preview": preview]
            if case .success(let plan) = PromotionMetricsImportService.shared.preview(text: text) {
                out["planID"] = plan.planID.uuidString
                out["planHash"] = plan.planHash
                out["expiresAt"] = plan.expiresAt.timeIntervalSince1970
                out["counts"] = ["replace": plan.counts.replace, "append": plan.counts.append,
                                 "unchanged": plan.counts.unchanged, "invalid": plan.counts.invalid]
            }
            return out
        }
        switch PromotionMetricsImportService.shared.applyLegacy(text: text) {
        case .failure(let failure):
            return ["ok": true, "applied": true, "rows": parsed.rows.count,
                    "imported": 0, "matched": matched, "unmatched": unmatched,
                    "skipped": parsed.skippedRows + unmatched, "failed": 0,
                    "errors": parsed.errors, "delimiter": parsed.delimiter,
                    "undoAvailable": false, "code": failure.code]
        case .success(let receipt):
            return ["ok": true, "applied": true, "rows": parsed.rows.count,
                    "imported": receipt.imported, "matched": matched, "unmatched": unmatched,
                    "skipped": parsed.skippedRows + unmatched,
                    "failed": receipt.failed, "errors": parsed.errors,
                    "delimiter": parsed.delimiter,
                    "replaced": receipt.replaced, "appended": receipt.appended,
                    "unchanged": receipt.unchanged, "undoAvailable": receipt.undoAvailable]
        }
    }

    private static func snapshotForBridge(_ snapshot: PromotionMetricsImportPlanCore.Snapshot?) -> Any {
        guard let snapshot else { return NSNull() }
        var out: [String: Any] = [:]
        if let v = snapshot.views { out["views"] = v }
        if let v = snapshot.likes { out["likes"] = v }
        if let v = snapshot.comments { out["comments"] = v }
        if let v = snapshot.sourceKind { out["sourceKind"] = v }
        if let v = snapshot.sourceLabel { out["sourceLabel"] = v }
        if let v = snapshot.windowStart { out["windowStart"] = v.timeIntervalSince1970 }
        if let v = snapshot.windowEnd { out["windowEnd"] = v.timeIntervalSince1970 }
        if let v = snapshot.at { out["at"] = v.timeIntervalSince1970 }
        return out
    }

    static func promotionMetricsCoverage(_ query: [String: String]) -> [String: Any] {
        let days = max(1, min(3650, Int(query["periodDays"] ?? "") ?? 7))
        let now = Date()
        let from = now.addingTimeInterval(-Double(days) * 86_400)
        let coverage = MetricProvenanceCore.coverage(
            posts: PromotionStore.shared.posts, from: from, to: now)
        return ["ok": true, "periodDays": days, "generatedAt": now.timeIntervalSince1970,
                "coverage": coverage.bridgeJSON]
    }

    static func promotionPostRemove(_ body: [String: Any]) -> [String: Any] {
        guard let id = string(body, "id"), let uuid = UUID(uuidString: id) else {
            return ["error": "missing or invalid id"]
        }
        let existed = PromotionStore.shared.posts.contains { $0.id == uuid }
        PromotionStore.shared.removePost(uuid)
        return ["ok": existed]
    }

    static func promotionAccountSave(_ body: [String: Any]) -> [String: Any] {
        guard let platform = string(body, "platform"), !platform.isEmpty else { return ["error": "missing platform"] }
        guard let handle = string(body, "handle"), !handle.isEmpty else { return ["error": "missing handle"] }
        let domain = (string(body, "domain")).flatMap { OperationDomain(rawValue: $0.lowercased()) } ?? .media
        guard let account = PromotionStore.shared.saveAccount(
            domain: domain, platform: platform, handle: handle,
            url: string(body, "url"), note: string(body, "note") ?? "") else {
            return ["error": "platform and handle must not be empty"]
        }
        return ["ok": true, "account": promotionAccountJSON(account)]
    }

    static func promotionAccountMetricsSave(_ body: [String: Any]) -> [String: Any] {
        guard let idOrHandle = string(body, "idOrHandle"), !idOrHandle.isEmpty else {
            return ["error": "missing idOrHandle"]
        }
        let followers = (body["followers"] as? Int) ?? (body["followers"] as? Double).map(Int.init)
        let views = (body["views"] as? Int) ?? (body["views"] as? Double).map(Int.init)
        let likes = (body["likes"] as? Int) ?? (body["likes"] as? Double).map(Int.init)
        guard followers != nil || views != nil || likes != nil else {
            return ["error": "provide at least one of followers/views/likes"]
        }
        guard let account = PromotionStore.shared.recordAccountMetrics(
            idOrHandle: idOrHandle, followers: followers, views: views, likes: likes) else {
            return ["error": "no account matches \(idOrHandle)"]
        }
        return ["ok": true, "account": promotionAccountJSON(account)]
    }

    static func promotionAccountRemove(_ body: [String: Any]) -> [String: Any] {
        guard let id = string(body, "id"), let uuid = UUID(uuidString: id) else {
            return ["error": "missing or invalid id"]
        }
        let existed = PromotionStore.shared.accounts.contains { $0.id == uuid }
        PromotionStore.shared.removeAccount(uuid)
        return ["ok": existed]
    }

    static func promotionLessonAdd(_ body: [String: Any]) -> [String: Any] {
        guard let text = string(body, "text"), !text.isEmpty else { return ["error": "missing text"] }
        let domain = (string(body, "domain")).flatMap { OperationDomain(rawValue: $0.lowercased()) }
        guard let lesson = PromotionStore.shared.addLesson(
            text: text, domain: domain, platform: string(body, "platform"), source: .agent) else {
            return ["ok": false, "skipped": "empty or duplicate"]
        }
        return ["ok": true, "lesson": promotionLessonJSON(lesson)]
    }

    static func promotionLessonRemove(_ body: [String: Any]) -> [String: Any] {
        guard let id = string(body, "id"), let uuid = UUID(uuidString: id) else {
            return ["error": "missing or invalid id"]
        }
        let existed = PromotionStore.shared.lessons.contains { $0.id == uuid }
        PromotionStore.shared.removeLesson(uuid)
        return ["ok": existed]
    }

    /// 运营定时任务：kind=dailyCollect|weeklyReview（默认 weeklyReview），
    /// action=schedule（默认，幂等重建）/ remove。名字与提示词走
    /// PromotionAutomation 单一定义（面板同源）。
    static func promotionReview(_ body: [String: Any]) -> [String: Any] {
        let kindRaw = string(body, "kind") ?? "weeklyReview"
        if kindRaw == "operationsLoop" || kindRaw == "dailyLoop" {
            let remove = (string(body, "action") ?? "schedule") == "remove"
            if remove {
                OperationsLoop.shared.unschedule()
                return ["ok": true, "scheduled": false, "kind": "operationsLoop"]
            }
            guard OperationsLoop.shared.schedule() else { return ["error": "failed to schedule"] }
            let task = AgentScheduler.shared.tasks.first { $0.name == OperationsLoop.taskName }
            return ["ok": true, "scheduled": true, "kind": "operationsLoop",
                    "task": OperationsLoop.taskName, "recurrence": task?.recurrenceText ?? ""]
        }
        guard let kind = PromotionAutomation.Kind(rawValue: kindRaw) else {
            return ["error": "kind must be dailyCollect | weeklyReview | dailyTopics | mentionScan | operationsLoop"]
        }
        if (string(body, "action") ?? "schedule") == "remove" {
            PromotionAutomation.remove(kind)
            return ["ok": true, "scheduled": false, "kind": kind.rawValue]
        }
        guard PromotionAutomation.schedule(kind) else {
            return ["error": "failed to schedule"]
        }
        let task = AgentScheduler.shared.tasks.first { $0.name == kind.taskName }
        return ["ok": true, "scheduled": true, "kind": kind.rawValue,
                "task": kind.taskName, "recurrence": task?.recurrenceText ?? ""]
    }

    static func promotionAccountJSON(_ account: PromotionAccount) -> [String: Any] {
        var out: [String: Any] = [
            "id": account.id.uuidString, "domain": account.domain.rawValue,
            "platform": account.platform, "handle": account.handle,
            "note": account.note, "isActive": account.isActive,
            "createdAt": account.createdAt.timeIntervalSince1970,
            "snapshots": account.snapshots.count,
        ]
        if let url = account.url { out["url"] = url }
        if let latest = account.latest {
            var latestJSON: [String: Any] = ["at": latest.at.timeIntervalSince1970]
            if let f = latest.followers { latestJSON["followers"] = f }
            if let v = latest.views { latestJSON["views"] = v }
            if let l = latest.likes { latestJSON["likes"] = l }
            out["latest"] = latestJSON
        }
        if let growth = account.followersGrowth { out["followersGrowth"] = growth }
        return out
    }

    /// 互动登记：单条（顶层字段）或批量（items 数组）——批量是巡检主路径。
    static func promotionInteractionLog(_ body: [String: Any]) -> [String: Any] {
        var drafts: [PromotionInteraction] = []
        if let items = body["items"] as? [[String: Any]] {
            for (idx, item) in items.prefix(50).enumerated() {
                guard let platform = string(item, "platform"), !platform.isEmpty else {
                    return ["error": "items[\(idx)] missing platform"]
                }
                guard let text = string(item, "text"), !text.isEmpty else {
                    return ["error": "items[\(idx)] missing text"]
                }
                drafts.append(promotionInteractionDraft(item, platform: platform, text: text))
            }
        } else {
            guard let platform = string(body, "platform"), !platform.isEmpty else {
                return ["error": "missing platform (or items array)"]
            }
            guard let text = string(body, "text"), !text.isEmpty else {
                return ["error": "missing text"]
            }
            drafts.append(promotionInteractionDraft(body, platform: platform, text: text))
        }
        let added = PromotionStore.shared.logInteractions(drafts)
        return ["ok": true, "added": added, "skipped": drafts.count - added,
                "pending": PromotionStore.shared.pendingInteractionCount]
    }

    static func promotionInteractionDraft(_ item: [String: Any], platform: String,
                                                  text: String) -> PromotionInteraction {
        let kind = (string(item, "kind")).flatMap { PromotionInteraction.Kind(rawValue: $0.lowercased()) } ?? .comment
        let parsedKind = InteractionEvidenceCore.parseEvidenceKind(string(item, "evidenceKind"))
        return PromotionInteraction(
            kind: kind, platform: platform,
            accountHandle: string(item, "accountHandle"),
            postTitle: string(item, "postTitle"),
            postURL: string(item, "postURL"),
            author: string(item, "author") ?? "",
            text: text,
            url: string(item, "url"),
            accountID: string(item, "accountID").flatMap(UUID.init(uuidString:)),
            threadURL: string(item, "threadURL"),
            parentURL: string(item, "parentURL"),
            platformObjectID: string(item, "platformObjectID"),
            parentObjectID: string(item, "parentObjectID"),
            authorHandle: string(item, "authorHandle"),
            sourceLabel: string(item, "sourceLabel"),
            observedAt: promotionInteractionDate(item["observedAt"]),
            evidenceKind: parsedKind?.rawValue)
    }

    static func promotionInteractionDate(_ raw: Any?) -> Date? {
        if let number = raw as? NSNumber { return Date(timeIntervalSince1970: number.doubleValue) }
        guard let text = raw as? String, !text.isEmpty else { return nil }
        if let number = Double(text) { return Date(timeIntervalSince1970: number) }
        return ISO8601DateFormatter().date(from: text)
    }

    static func promotionInteractionReply(_ body: [String: Any]) async -> [String: Any] {
        guard let id = string(body, "id"), let uuid = UUID(uuidString: id) else {
            return ["ok": false, "error": "Error: missing or invalid id", "code": "invalid-interaction"]
        }
        var evidenceKind: InteractionEvidenceCore.ReplyEvidence.Kind?
        if let rawKind = string(body, "evidenceKind"), !rawKind.isEmpty {
            guard let parsed = InteractionEvidenceCore.bridgeEvidenceKind(rawKind) else {
                return ["ok": false, "error": "Error: invalid-input", "code": "invalid-input"]
            }
            evidenceKind = parsed
        }
        let accountID = string(body, "accountID").flatMap(UUID.init(uuidString:))
        if (body["fill"] as? Bool) == true {
            guard let item = PromotionStore.shared.interactions.first(where: { $0.id == uuid }) else {
                return ["ok": false, "error": "Error: invalid-interaction", "code": "invalid-interaction"]
            }
            guard let accountID else {
                return ["ok": false, "error": "Error: account-context-required", "code": "account-context-required"]
            }
            let text = string(body, "reply") ?? item.reply ?? ""
            let outcome = await PromotionReplyHelper.prepare(
                interaction: item, accountID: accountID, text: text)
            var out: [String: Any] = [
                "ok": outcome.ok,
                "filled": outcome.filled,
                "source": outcome.source,
                "selector": outcome.selector ?? "",
                "message": outcome.message,
                "code": outcome.code ?? "",
                "platformVerified": false,
            ]
            if let mode = outcome.contextMode { out["contextMode"] = mode }
            if let receipt = outcome.contextReceipt { out["contextReceipt"] = receipt.bridgeJSON }
            if outcome.ok {
                let kind: InteractionEvidenceCore.ReplyEvidence.Kind =
                    outcome.source == "dpp" ? .dppFill : .fallbackFill
                if let updated = PromotionStore.shared.recordReplyEvidence(
                    id: item.id, kind: kind, accountID: accountID,
                    selector: outcome.selector, uniqueTarget: true, source: outcome.source) {
                    out["interaction"] = promotionInteractionJSON(updated)
                }
            }
            if !outcome.ok, let code = outcome.code, !code.isEmpty { out["code"] = code }
            return out
        }
        var status: PromotionInteraction.Status?
        if let statusRaw = string(body, "status") {
            guard let parsed = PromotionInteraction.Status(rawValue: statusRaw.lowercased()) else {
                return ["ok": false, "error": "Error: status must be replied, ignored or pending",
                        "code": "invalid-input"]
            }
            status = parsed
        }
        let effectiveKind: InteractionEvidenceCore.ReplyEvidence.Kind? =
            status == .replied ? (evidenceKind ?? .manualMark)
                : (status == .ignored ? .ignored : nil)
        guard let updated = PromotionStore.shared.replyInteraction(
            id: uuid, reply: string(body, "reply"), status: status,
            evidenceKind: effectiveKind, accountID: accountID, source: "user") else {
            return ["ok": false, "error": "Error: no interaction matches \(id)", "code": "invalid-interaction"]
        }
        return ["ok": true, "platformVerified": false, "interaction": promotionInteractionJSON(updated)]
    }

    static func promotionInteractionRemove(_ body: [String: Any]) -> [String: Any] {
        guard let id = string(body, "id"), let uuid = UUID(uuidString: id) else {
            return ["error": "missing or invalid id"]
        }
        let existed = PromotionStore.shared.interactions.contains { $0.id == uuid }
        PromotionStore.shared.removeInteraction(uuid)
        return ["ok": existed]
    }

    static func promotionInteractionJSON(_ item: PromotionInteraction) -> [String: Any] {
        var out: [String: Any] = [
            "id": item.id.uuidString, "kind": item.kind.rawValue,
            "platform": item.platform, "author": item.author, "text": item.text,
            "status": item.status.rawValue,
            "createdAt": item.createdAt.timeIntervalSince1970,
            "platformVerified": false,
        ]
        if let v = item.accountHandle { out["accountHandle"] = v }
        if let v = item.postTitle { out["postTitle"] = v }
        if let v = item.postURL { out["postURL"] = v }
        if let v = item.url { out["url"] = v }
        if let v = item.reply { out["reply"] = v }
        if let v = item.repliedAt { out["repliedAt"] = v.timeIntervalSince1970 }
        if let v = item.accountID { out["accountID"] = v.uuidString }
        if let v = item.threadURL { out["threadURL"] = v }
        if let v = item.parentURL { out["parentURL"] = v }
        if let v = item.platformObjectID { out["platformObjectID"] = v }
        if let v = item.parentObjectID { out["parentObjectID"] = v }
        if let v = item.authorHandle { out["authorHandle"] = v }
        if let v = item.sourceLabel { out["sourceLabel"] = v }
        if let v = item.observedAt { out["observedAt"] = v.timeIntervalSince1970 }
        if let v = item.evidenceKind { out["evidenceKind"] = v }
        if let v = item.replyEvidence { out["replyEvidence"] = v.bridgeJSON }
        out["contextAssessment"] = PromotionStore.shared.contextAssessment(for: item).bridgeJSON
        return out
    }

    static func promotionLessonJSON(_ lesson: PromotionLesson) -> [String: Any] {
        var out: [String: Any] = [
            "id": lesson.id.uuidString, "text": lesson.text,
            "source": lesson.source.rawValue,
            "createdAt": lesson.createdAt.timeIntervalSince1970,
        ]
        if let domain = lesson.domain { out["domain"] = domain.rawValue }
        if let platform = lesson.platform { out["platform"] = platform }
        return out
    }

    static func goalJSON(_ goal: PromotionGoal) -> [String: Any] {
        var out: [String: Any] = [
            "id": goal.id.uuidString, "title": goal.title, "objective": goal.objective,
            "domain": goal.domain.rawValue,
            "platforms": goal.platforms, "isActive": goal.isActive,
            "createdAt": goal.createdAt.timeIntervalSince1970,
        ]
        if let target = goal.targetPosts { out["targetPosts"] = target }
        if let due = goal.dueDate { out["dueDate"] = due.timeIntervalSince1970 }
        return out
    }

    static func metricProvenanceJSON(_ provenance: PromotionPost.MetricProvenance?) -> [String: Any] {
        var out: [String: Any] = [
            "sourceClass": MetricProvenanceCore.sourceClass(provenance).rawValue,
            "sourceDisplay": MetricProvenanceCore.sourceDisplay(provenance),
        ]
        if let kind = provenance?.sourceKind, !kind.isEmpty { out["sourceKind"] = kind }
        if let label = provenance?.sourceLabel, !label.isEmpty { out["sourceLabel"] = label }
        if let at = provenance?.observedAt { out["observedAt"] = at.timeIntervalSince1970 }
        if let start = provenance?.windowStart { out["windowStart"] = start.timeIntervalSince1970 }
        if let end = provenance?.windowEnd { out["windowEnd"] = end.timeIntervalSince1970 }
        if let note = provenance?.note, !note.isEmpty { out["note"] = note }
        return out
    }

    static func postJSON(_ post: PromotionPost) -> [String: Any] {
        var out: [String: Any] = [
            "id": post.id.uuidString, "platform": post.platform, "title": post.title,
            "status": post.status.rawValue, "createdAt": post.createdAt.timeIntervalSince1970,
            // body 进 JSON（v0.7.18）：选题/草稿的正文（切入角度 + 来源链接）在
            // 这里——桥端集成与 E2E 断言需要；面板读 store、不受影响。
            "body": post.body,
        ]
        if let goalID = post.goalID { out["goalID"] = goalID.uuidString }
        if let campaignID = post.campaignID { out["campaignID"] = campaignID.uuidString }
        if let variant = post.variantLabel { out["variant"] = variant }
        if let refs = post.evidenceRefs, !refs.isEmpty { out["evidenceRefs"] = refs }
        if let url = post.url { out["url"] = url }
        if let published = post.publishedAt { out["publishedAt"] = published.timeIntervalSince1970 }
        if let planned = post.plannedFor { out["plannedFor"] = planned.timeIntervalSince1970 }
        if let m = post.metrics {
            var metrics: [String: Any] = [:]
            if let v = m.views { metrics["views"] = v }
            if let l = m.likes { metrics["likes"] = l }
            if let c = m.comments { metrics["comments"] = c }
            if let at = m.collectedAt { metrics["collectedAt"] = at.timeIntervalSince1970 }
            metrics["provenance"] = metricProvenanceJSON(m.provenance)
            out["metrics"] = metrics
        }
        out["metricsProvenance"] = metricProvenanceJSON(post.latestProvenance)
        if !post.metricHistory.isEmpty {
            out["metricHistory"] = post.metricHistory.map { snapshot -> [String: Any] in
                var row: [String: Any] = ["at": snapshot.at.timeIntervalSince1970]
                if let v = snapshot.views { row["views"] = v }
                if let l = snapshot.likes { row["likes"] = l }
                if let c = snapshot.comments { row["comments"] = c }
                row["provenance"] = metricProvenanceJSON(snapshot.provenance)
                return row
            }
        }
        if let growth = post.viewsGrowth { out["viewsGrowth"] = growth }
        if let comparison = MetricProvenanceCore.growth(for: post) {
            out["viewsGrowthComparison"] = comparison.bridgeJSON
        }
        return out
    }

    /// dueDate 接受 ISO8601（"2026-11-01T00:00:00Z"）或 "yyyy-MM-dd"。
    static func promotionDate(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        if let d = ISO8601DateFormatter().date(from: raw) { return d }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.date(from: raw)
    }

    /// 广告候选（给 AI 识别广告用）：跑同一份 `ad-candidates.js`，
    /// 面板/工具都没有额外逻辑，桥拿到的就是模型拿到的东西。
    static func adCandidates(index: Int?) async throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        let script = UserScriptLoader.load("ad-candidates")
        guard !script.isEmpty else { return ["error": "ad-candidates script missing"] }
        do {
            let raw = try await tab.browser.webView.callAsyncJavaScript(
                script,
                arguments: ["maxItems": 25],
                in: nil,
                contentWorld: .page
            ) as? String
            guard let raw, let data = raw.data(using: .utf8),
                  let payload = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return ["error": "could not read candidates"]
            }
            return payload
        } catch {
            return ["error": error.localizedDescription]
        }
    }

    /// 批量屏蔽元素（与 `blockElements` 工具同一条路径）：写 ElementBlockStore
    /// 规则 + 立刻把隐藏 CSS 注进当前页面；`requests` 额外加网络拦截规则。
    static func adBlock(selectors: [String], urlPattern: String?, requests: [String], index: Int?) async throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        guard !selectors.isEmpty else { return ["error": "selectors required"] }
        let host = tab.browser.webView.url?.host ?? ""
        let pattern = (urlPattern?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? urlPattern! : (host.isEmpty ? "*" : host))
        var applied: [String] = []
        for selector in selectors.prefix(40) {
            let trimmed = selector.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            guard !app.elementBlockStore.rules.contains(where: { $0.cssSelector == trimmed && $0.urlPattern == pattern }) else { continue }
            app.elementBlockStore.add(cssSelector: trimmed, urlPattern: pattern)
            applied.append(trimmed)
        }
        if !applied.isEmpty {
            let css = applied.map { "\($0) { display: none !important; }" }.joined()
            let escaped = css
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "'", with: "\\'")
                .replacingOccurrences(of: "\n", with: " ")
            _ = try? await tab.browser.webView.callAsyncJavaScript("""
            (function() {
                var style = document.getElementById('desire-blocked-selectors') || document.createElement('style');
                style.id = 'desire-blocked-selectors';
                style.textContent = (style.textContent || '') + '\(escaped)';
                if (!style.parentNode) document.head.appendChild(style);
                return 'ok';
            })();
            """, arguments: [:], in: nil, contentWorld: .page)
        }
        var blocked: [String] = []
        for filter in requests.prefix(20) where !filter.trimmingCharacters(in: .whitespaces).isEmpty {
            InterceptStore.shared.add(urlFilter: filter, kind: .block, payload: nil)
            blocked.append(filter)
        }
        return [
            "ok": true,
            "applied": applied,
            "urlPattern": pattern,
            "blockedRequests": blocked,
            "rulesTotal": app.elementBlockStore.rules.count,
        ]
    }

    /// Toolbox 可编程工具目录（与 runToolboxTool 同一个注册表）。
    static func toolboxCatalog() -> [String: Any] {
        [
            "count": ToolboxRuntimeCore.specs.count,
            "tools": ToolboxRuntimeCore.specs.map { spec in
                ["name": spec.name, "summary": spec.summary, "arguments": spec.arguments]
            },
        ]
    }

    /// 社区过滤列表（EasyList / EasyList China）的状态：开关、上次更新时间、
    /// 规则数、以及**失败原因**（面板上那句"更新失败"背后的原始错误）。
    static func filterLists() -> [String: Any] {
        let store = FilterListStore.shared
        return [
            "lists": store.lists.map { list -> [String: Any] in
                var row: [String: Any] = [
                    "id": list.id,
                    "name": list.name,
                    "enabled": list.isEnabled,
                    "updating": list.isUpdating,
                    "source": list.sourceURL.absoluteString,
                    "custom": list.isCustom,
                    "kind": list.customKind?.rawValue ?? "builtin",
                ]
                if let last = list.lastUpdated { row["lastUpdated"] = ISO.string(from: last) }
                if let count = list.ruleCount { row["ruleCount"] = count }
                if let error = list.errorText { row["error"] = error }
                return row
            },
        ]
    }

    /// 自定义过滤列表（v0.9.29 ①-1）：url / path / abp 三选一；校验失败
    /// ok=false，定义创建成功但编译失败 ok=true, compiled=false, error。
    static func filterListsCustomAdd(body: [String: Any]) async -> [String: Any] {
        let store = FilterListStore.shared
        let name = Self.string(body, "name")
        let sources = ["url", "path", "abp"].filter { body[$0] != nil }
        guard sources.count == 1 else {
            return ["ok": false, "error": "provide exactly one of url, path or abp"]
        }
        let result: FilterListCore.AddResult
        if let rawURL = Self.string(body, "url") {
            switch FilterListCore.validateURL(rawURL) {
            case .success(let url):
                result = await store.addCustomList(name: name, url: url)
            case .failure(let failure):
                return ["ok": false, "error": failure.message]
            }
        } else if let path = Self.string(body, "path") {
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            guard let data = try? Data(contentsOf: url) else {
                return ["ok": false, "error": "could not read file"]
            }
            result = await store.importCustomList(name: name, text: data,
                                                  fileName: url.lastPathComponent)
        } else if let abp = Self.string(body, "abp") {
            result = await store.importCustomList(name: name, text: Data(abp.utf8),
                                                  fileName: "Inline rules.txt")
        } else {
            return ["ok": false, "error": "provide exactly one of url, path or abp"]
        }
        guard result.created else {
            return ["ok": false, "error": result.error ?? "could not add filter list"]
        }
        var payload: [String: Any] = [
            "ok": true,
            "id": result.id,
            "name": result.name,
            "kind": result.kind.rawValue,
            "compiled": result.compiled,
        ]
        if let count = result.ruleCount { payload["ruleCount"] = count }
        if let error = result.error { payload["error"] = error }
        return payload
    }

    static func filterListsCustomRemove(id: String) async -> [String: Any] {
        guard FilterListCore.isValidID(id) else {
            return ["ok": false, "error": "invalid custom filter list id"]
        }
        guard await FilterListStore.shared.removeCustomList(id: id) else {
            return ["ok": false, "error": "custom filter list not found"]
        }
        return ["ok": true, "removed": true]
    }

    /// 过滤订阅清单导出（v0.9.30 ①-1）：只含 URL 来源的 name/url/enabled，
    /// 不导出缓存/更新时间/编译产物/本机 id/路径；本地列表以数量提示另导入。
    static func filterListManifestExport() -> [String: Any] {
        let exported = FilterListStore.shared.manifestExportEntries()
        return [
            "ok": true,
            "schemaVersion": FilterListManifestCore.schemaVersion,
            "subscriptions": exported.entries.map { entry -> [String: Any] in
                ["name": entry.name, "url": entry.url, "enabled": entry.enabled]
            },
            "omittedLocalCount": exported.omittedLocalCount,
        ]
    }

    private static func manifestPreviewPayload(_ preview: FilterListManifestCore.ManifestPreview)
        -> [String: Any] {
        let formatter = ISO8601DateFormatter()
        return [
            "ok": true,
            "planID": preview.planID,
            "digest": preview.digest,
            "baseRevision": preview.baseRevision,
            "expiresAt": formatter.string(from: preview.expiresAt),
            "omittedLocalCount": preview.omittedLocalCount,
            "new": preview.newCount,
            "duplicateExisting": preview.duplicateExistingCount,
            "duplicateInFile": preview.duplicateInFileCount,
            "invalid": preview.invalidCount,
            "entries": preview.entries.map { entry -> [String: Any] in
                var row: [String: Any] = [
                    "entryID": entry.entryID,
                    "index": entry.index,
                    "name": entry.name,
                    "url": entry.url,
                    "sourceEnabled": entry.sourceEnabled,
                    "classification": entry.classification.rawValue,
                    "selectable": entry.selectable,
                ]
                if let value = entry.resolvedName { row["resolvedName"] = value }
                if let value = entry.resolvedURL { row["resolvedURL"] = value }
                if let value = entry.code { row["code"] = value }
                if let value = entry.existingName { row["existingName"] = value }
                return row
            },
        ]
    }

    private static func manifestData(from body: [String: Any]) -> (data: Data?, error: String?) {
        if let manifest = body["manifest"] {
            guard JSONSerialization.isValidJSONObject(manifest),
                  let data = try? JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys])
            else { return (nil, "manifest must be a JSON object") }
            return (data, nil)
        }
        if let text = Self.string(body, "text") ?? Self.string(body, "json") {
            return (Data(text.utf8), nil)
        }
        if let path = Self.string(body, "path"), !path.isEmpty {
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
               let size = attrs[.size] as? NSNumber,
               size.intValue > FilterListManifestCore.maxBytes {
                return (nil, FilterListManifestCore.Failure.tooManyBytes.message)
            }
            guard let data = try? Data(contentsOf: url) else {
                return (nil, "could not read manifest file")
            }
            return (data, nil)
        }
        return (nil, "provide manifest, text/json or path")
    }

    /// 订阅清单预览/应用（v0.9.30 ①-1）。preview 不落盘不联网；apply 只按
    /// planID+selectedEntryIDs+enableImported 从原计划重算，stale-plan 拒绝。
    static func filterListManifest(body: [String: Any]) async -> [String: Any] {
        let op = (Self.string(body, "op") ?? "preview").lowercased()
        let store = FilterListStore.shared
        switch op {
        case "preview":
            let extracted = manifestData(from: body)
            if let error = extracted.error { return ["ok": false, "error": error] }
            guard let data = extracted.data else { return ["ok": false, "error": "manifest required"] }
            switch store.previewManifest(data: data) {
            case .failure(let failure):
                return ["ok": false, "code": failure.code, "error": failure.message]
            case .success(let preview):
                return manifestPreviewPayload(preview)
            }
        case "apply":
            guard let planID = Self.string(body, "planID"), !planID.isEmpty else {
                return ["ok": false, "code": "stale-plan", "error": "planID required"]
            }
            let rawSelected = body["selectedEntryIDs"]
            let selectedIDs: [String]
            if rawSelected == nil {
                selectedIDs = []
            } else if let list = rawSelected as? [String] {
                selectedIDs = list
            } else if let list = rawSelected as? [NSNumber] {
                selectedIDs = list.map { $0.stringValue }
            } else {
                return ["ok": false, "code": "invalid-selection",
                        "error": "selectedEntryIDs must be an array of strings"]
            }
            let enableImported = (body["enableImported"] as? Bool) ?? false
            let outcome = await store.applyManifest(
                planID: planID, digest: Self.string(body, "digest"),
                selectedEntryIDs: selectedIDs, enableImported: enableImported)
            if !outcome.ok {
                return ["ok": false,
                        "code": outcome.code ?? "apply-failed",
                        "error": outcome.error ?? "could not apply manifest"]
            }
            return ["ok": true,
                    "applied": outcome.applied,
                    "enabled": outcome.enabled,
                    "newIDs": outcome.newIDs,
                    "enabledIDs": outcome.enabledIDs]
        default:
            return ["ok": false, "error": "op must be preview or apply"]
        }
    }

    static func filterListsToggle(id: String, enabled: Bool) -> [String: Any] {
        let store = FilterListStore.shared
        guard store.lists.contains(where: { $0.id == id }) else {
            return ["ok": false, "error": "filter list not found"]
        }
        store.setEnabled(enabled, for: id)
        return ["ok": true, "id": id, "enabled": enabled]
    }

    /// 直接编译若干条 url-filter 正则（隔离试验用：到底哪种构造 WebKit 不收）。
    static func filterProbeRegexes(_ regexes: [String]) async -> [String: Any] {
        guard let store = WKContentRuleListStore.default() else { return ["error": "no store"] }
        var results: [[String: Any]] = []
        for (index, regex) in regexes.enumerated() {
            let rule: [[String: Any]] = [["trigger": ["url-filter": regex], "action": ["type": "block"]]]
            guard let data = try? JSONSerialization.data(withJSONObject: rule),
                  let json = String(data: data, encoding: .utf8) else { continue }
            let identifier = "probe-r-\(index)-" + UUID().uuidString.prefix(6)
            var row: [String: Any] = ["regex": regex]
            do {
                _ = try await store.compileContentRuleList(forIdentifier: identifier, encodedContentRuleList: json)
                row["ok"] = true
            } catch {
                row["ok"] = false
                row["error"] = ((error as NSError).userInfo["NSHelpAnchor"] as? String) ?? error.localizedDescription
            }
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                store.removeContentRuleList(forIdentifier: identifier) { _ in continuation.resume() }
            }
            results.append(row)
        }
        return ["results": results]
    }

    /// 把若干条 ABP 规则转成 content-blocker JSON 并真的交给 WebKit 编译，
    /// 回report 每条的结果与错误。用来定位"哪条规则让整份列表编译失败"。
    static func filterProbe(abp: String, includeHiding: Bool) async -> [String: Any] {
        let lines = abp.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
        guard !lines.isEmpty else { return ["error": "abp required"] }
        guard let store = WKContentRuleListStore.default() else { return ["error": "no store"] }
        var results: [[String: Any]] = []
        for (index, line) in lines.enumerated() {
            let converted = ABPRuleConverter.convert(line, includeHiding: includeHiding)
            var row: [String: Any] = ["line": line, "rules": converted.ruleCount, "json": String(converted.json.prefix(300))]
            let identifier = "probe-\(index)-" + UUID().uuidString.prefix(6)
            do {
                _ = try await store.compileContentRuleList(forIdentifier: identifier, encodedContentRuleList: converted.json)
                row["ok"] = true
            } catch {
                row["ok"] = false
                row["error"] = ((error as NSError).userInfo["NSHelpAnchor"] as? String) ?? error.localizedDescription
            }
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                store.removeContentRuleList(forIdentifier: identifier) { _ in continuation.resume() }
            }
            results.append(row)
        }
        return ["results": results]
    }

    static func filterListsRefresh(id: String?, force: Bool) -> [String: Any] {
        let store = FilterListStore.shared
        let targets = id.map { [$0] } ?? store.lists.map(\.id)
        for target in targets {
            store.refresh(id: target, force: force)
        }
        return ["ok": true, "refreshed": targets]
    }

    /// 后台媒体导出（downloadMedia）的任务列表与取消。
    static func mediaExports() -> [String: Any] {
        let jobs = MediaExportStore.shared.jobs
        return [
            "active": MediaExportStore.shared.activeCount,
            "jobs": jobs.suffix(20).map { job -> [String: Any] in
                var row: [String: Any] = [
                    "id": job.id.uuidString,
                    "title": job.title,
                    "state": job.state.rawValue,
                    "url": job.url.absoluteString,
                    "startedAt": ISO.string(from: job.startedAt),
                ]
                if let summary = job.summary { row["summary"] = summary }
                if let finished = job.finishedAt { row["finishedAt"] = ISO.string(from: finished) }
                // 研判与测速（v0.8.77 批 6）：为什么走这个引擎、连接数怎么定的。
                if !job.plan.isEmpty { row["plan"] = job.plan }
                return row
            },
        ]
    }

    /// 下载方式探测（v0.8.77 批 6，只读）：与智能体工具 `probeDownload` 同一份回执。
    static func mediaProbe(_ report: DownloadProbeReport) -> [String: Any] {
        var out: [String: Any] = [
            "text": report.text,
            "facts": report.decision.facts,
            "rule": report.decision.rule,
            "method": report.decision.summary,
        ]
        if let speed = report.speed {
            out["speed"] = ["singleBytesPerSecond": speed.singleBytesPerSecond,
                            "parallelBytesPerSecond": speed.parallelBytesPerSecond,
                            "gain": speed.gain,
                            "connectionsTested": speed.connectionsTested]
        }
        if let bytes = report.estimatedBytes { out["estimatedBytes"] = bytes }
        if let note = report.failure { out["note"] = note }
        return out
    }

    static func mediaExportCancel(id: String) -> [String: Any] {
        guard let uuid = UUID(uuidString: id) else { return ["error": "bad id"] }
        MediaExportStore.shared.cancel(id: uuid)
        return ["ok": true]
    }

    // MARK: 批量视频下载（BatchMediaExportStore）

    /// 启动批量下载。mode=page：当前（或 index 指定）标签页嗅探到的媒体
    /// 全部入队；mode=list：`urls` 里的详情页逐个交给隐藏解析器。
    static func startMediaBatch(body: [String: Any]) throws -> [String: Any] {
        let mode = Self.string(body, "mode") ?? "page"
        let folderName = Self.string(body, "folderName")
        let naming = Self.string(body, "naming")
        let force = body["force"] as? Bool ?? false
        let directory = Self.string(body, "directory")
        let index = body["index"] as? Int
        switch mode {
        case "page":
            guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
            let media = tab.browser.detectedMedia
            guard !media.isEmpty else {
                return ["error": "no media sniffed on that tab (play the videos once, or use mode=list)"]
            }
            let batch = BatchMediaExportStore.shared.startPageBatch(
                candidates: media.map { ($0.url, $0.kind.rawValue, $0.mime, $0.isBlob) },
                referer: tab.browser.webView.url,
                userAgent: tab.browser.webView.customUserAgent,
                folderName: folderName,
                naming: naming,
                force: force,
                directory: directory,
                splitEvery: (body["splitEvery"] as? Int)
            )
            Self.applyBatchWindow(body: body, batchID: batch.id)
            return ["ok": true, "batchId": batch.id.uuidString, "folder": batch.folderName,
                    "queued": batch.items.filter { $0.state == .pending }.count,
                    "skipped": batch.items.filter { $0.state == .skipped }.count]
        case "list":
            let urls = (body["urls"] as? [String]) ?? []
            guard !urls.isEmpty else { return ["error": "missing urls"] }
            guard urls.count <= BatchMediaExportStore.maxItemsPerBatch else {
                return ["error": "too many urls (cap \(BatchMediaExportStore.maxItemsPerBatch))"]
            }
            // host 垫层只给默认流：显式 directory = 根目录直落，不嵌套
            // （与工具层 downloadVideoList 同一规矩）。
            let trimmedDir = directory?.trimmingCharacters(in: .whitespacesAndNewlines)
            let hasDirectory = trimmedDir != nil && !(trimmedDir!.isEmpty) && trimmedDir! != "/"
            let hostFallback: String? = (folderName?.isEmpty == false)
                ? folderName
                : (hasDirectory ? nil : URL(string: urls[0])?.host)
            let batch = BatchMediaExportStore.shared.startListBatch(
                pageURLs: urls,
                userAgent: nil,
                folderName: hostFallback,
                naming: naming,
                force: force,
                directory: directory,
                splitEvery: (body["splitEvery"] as? Int)
            )
            Self.applyBatchWindow(body: body, batchID: batch.id)
            return ["ok": true, "batchId": batch.id.uuidString, "folder": batch.folderName,
                    "queued": batch.items.filter { $0.state == .pending }.count,
                    "skipped": batch.items.filter { $0.state == .skipped }.count]
        default:
            return ["error": "mode must be page or list"]
        }
    }

    /// 本应用在屏窗口清单。`number` 可直接喂给 `screencapture -l<number>`，
    /// 替代此前"swift 脚本查 CGWindowList"的 shell 往返。
    static func windowsList() -> [String: Any] {
        let windows = NSApp.windows.compactMap { window -> [String: Any]? in
            guard window.isVisible else { return nil }
            let frame = window.frame
            return [
                "number": window.windowNumber,
                "title": window.title,
                "frame": [
                    "x": frame.origin.x, "y": frame.origin.y,
                    "w": frame.width, "h": frame.height,
                ] as [String: Double],
                "isKey": window.isKeyWindow,
                "isFullScreen": window.styleMask.contains(.fullScreen),
                "isPopup": String(describing: type(of: window)).contains("Popup"),
                "isSheet": window.isSheet,
            ]
        }
        return ["count": windows.count, "windows": windows]
    }

    /// 会话清单（最新在前）：测试后清理的配套——id/title/首条摘要直接给，
    /// 不用再翻盘上文件。配合 POST /conversations/delete 使用。
    static func conversationsList(limit: Int) -> [String: Any] {
        let store = AppState.live?.conversationStore ?? ConversationStore()
        let rows = store.conversations.prefix(max(1, limit)).map { conv -> [String: Any] in
            let first = conv.messages.first(where: { $0.role == .user })?.content ?? ""
            var row: [String: Any] = [
                "id": conv.id.uuidString,
                "title": conv.title,
                "updatedAt": ISO.string(from: conv.updatedAt),
                "messages": conv.messages.count,
                "firstMessage": String(first.prefix(80)),
                "profileID": conv.profileID?.uuidString ?? "",
            ]
            if let origin = conv.forkOrigin {
                row["forkParentID"] = origin.parentConversationID.uuidString
                if let parentMessageID = origin.parentMessageID {
                    row["forkOriginMessageID"] = parentMessageID.uuidString
                }
            }
            return row
        }
        return ["count": rows.count, "conversations": Array(rows)]
    }

    static func logTime(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: date)
    }

    /// 批次管理（桥直达，不再必须经智能体工具）：pause/resume/cancel/skip。
    /// batchId 支持 8 位短前缀（与 listBatchDownloads 展示一致）。
    static func batchManage(body: [String: Any]) -> [String: Any] {
        let store = BatchMediaExportStore.shared
        guard let rawID = Self.string(body, "batchId"), !rawID.isEmpty else {
            return ["error": "missing batchId (see GET /media/batch)"]
        }
        let lowered = rawID.lowercased()
        let hits = store.batches.filter {
            $0.id.uuidString == rawID || $0.id.uuidString.lowercased().hasPrefix(lowered)
        }
        guard hits.count == 1, let batch = hits.first else {
            return ["error": hits.isEmpty
                ? "no batch matches '\(rawID)'"
                : "'\(rawID)' matches \(hits.count) batches — use a longer prefix"]
        }
        let batchID = batch.id
        guard let action = Self.string(body, "action")?.lowercased() else {
            return ["error": "missing action (pause/resume/cancel/skip/remove)"]
        }
        switch action {
        case "pause":
            store.pause(batchID: batchID)
            return ["ok": true, "action": "paused", "batch": batchID.uuidString]
        case "resume":
            store.resume(batchID: batchID)
            return ["ok": true, "action": "resumed", "batch": batchID.uuidString]
        case "cancel":
            store.cancel(batchID: batchID)
            return ["ok": true, "action": "cancelled", "batch": batchID.uuidString]
        case "remove":
            // 仅已结束批次：从面板列表移除（running 先 cancel）。
            store.removeSettled(batchID: batchID)
            return ["ok": true, "action": "removed", "batch": batchID.uuidString]
        case "add":
            // 追加任务的**最新参数同步进批次**（并发/分卷）——否则旧批次
            // 的遗留参数（并发 1、分卷 2）绑架后续 12 部，模型只能逐项
            // skip + 重建队列（用户实测的"骚操作"链）。
            if let mc = body["maxConcurrent"] as? Int, (1...16).contains(mc) {
                BatchMediaPreferences.maxConcurrent = mc
            }
            if let se = body["splitEvery"] as? Int {
                store.setSplitEvery(batchID: batchID, se)
            }
            guard let urls = body["urls"] as? [String], !urls.isEmpty else {
                return ["error": "add needs urls (array)"]
            }
            let result = store.addItems(
                batchID: batchID,
                pageURLs: batch.mode == .list ? urls : [],
                mediaURLs: batch.mode == .page ? urls : [],
                referer: nil
            )
            return ["ok": true, "added": result.added, "duplicates": result.duplicates,
                    "maxConcurrent": BatchMediaPreferences.maxConcurrent,
                    "splitEvery": batch.splitEvery ?? 0]
        case "skip":
            guard let rawItem = Self.string(body, "itemId") else {
                return ["error": "skip needs itemId (from GET /media/batch items)"]
            }
            let itemHits = batch.items.filter {
                $0.id.uuidString == rawItem || $0.id.uuidString.lowercased().hasPrefix(rawItem.lowercased())
            }
            guard itemHits.count == 1, let item = itemHits.first else {
                return ["error": itemHits.isEmpty
                    ? "no item matches '\(rawItem)'"
                    : "'\(rawItem)' matches \(itemHits.count) items — use a longer prefix"]
            }
            store.skip(batchID: batchID, itemID: item.id)
            return ["ok": true, "action": "skipped", "item": item.id.uuidString]
        default:
            return ["error": "unknown action '\(action)' (pause/resume/cancel/skip/remove)"]
        }
    }

    /// 批次快照（全部或按 id）：批次级聚合（各状态计数、暂停/挂起态）+
    /// 逐项进度（done/total/单位）。
    static func batchMediaSnapshot(id: String?) throws -> [String: Any] {
        let store = BatchMediaExportStore.shared
        var batches = store.batches
        if let id, let uuid = UUID(uuidString: id) {
            batches = batches.filter { $0.id == uuid }
        }
        return ["batches": batches.map { batch -> [String: Any] in
            var counts: [String: Int] = [:]
            for item in batch.items { counts[item.state.rawValue, default: 0] += 1 }
            // 落点按批次真实 saveRoot 拼接（folder 空 = 目录直存）。
            let dest = batch.saveRoot ?? BatchMediaPreferences.resolvedBaseDirectory
            let leaf = batch.folderName.isEmpty ? "" : "/" + batch.folderName
            var row: [String: Any] = [
                "id": batch.id.uuidString,
                "mode": batch.mode.rawValue,
                "state": batch.state.rawValue,
                "folder": batch.folderName,
                "destination": dest + leaf,
                "finished": batch.finishedCount,
                "total": batch.items.count,
                "counts": counts,
                "createdAt": ISO.string(from: batch.createdAt),
                "paused": store.isPaused(batch.id),
            ]
            if let split = batch.splitEvery, split > 0 { row["splitEvery"] = split }
            if let window = batch.window {
                row["window"] = ["start": window.startText, "end": window.endText,
                                 "maxMinutes": window.maxDurationMinutes,
                                 "maxConcurrent": window.maxConcurrent,
                                 "summary": window.summary,
                                 "open": window.isOpen(at: Date())]
            }
            if let reason = store.suspensionReason(batch.id) { row["suspended"] = reason }
            row["items"] = batch.items.map { item -> [String: Any] in
                var itemRow: [String: Any] = [
                    "id": item.id.uuidString,
                    "state": item.state.rawValue,
                    "source": item.sourceURL.absoluteString,
                    "attempts": item.attempts,
                ]
                if let media = item.mediaURL { itemRow["media"] = media.absoluteString }
                if !item.title.isEmpty { itemRow["title"] = item.title }
                if let summary = item.summary { itemRow["summary"] = summary }
                if let progress = store.progress(for: item.id) {
                    itemRow["progress"] = [
                        "done": progress.done,
                        "total": progress.total,
                        "unit": progress.unit.rawValue,
                    ]
                }
                return itemRow
            }
            return row
        }]
    }

    /// 手动暂停 / 恢复整批。
    static func batchMediaPause(id: String, paused: Bool) -> [String: Any] {
        guard let uuid = UUID(uuidString: id) else { return ["error": "bad id"] }
        if paused {
            BatchMediaExportStore.shared.pause(batchID: uuid)
        } else {
            BatchMediaExportStore.shared.resume(batchID: uuid)
        }
        return ["ok": true]
    }

    /// 创建批次时顺带设置窗口（v0.8.80 批 5；body 带 windowStart/windowEnd）。
    static func applyBatchWindow(body: [String: Any], batchID: UUID) {
        let start = (Self.string(body, "windowStart") ?? "").trimmingCharacters(in: .whitespaces)
        let end = (Self.string(body, "windowEnd") ?? "").trimmingCharacters(in: .whitespaces)
        guard !start.isEmpty, !end.isEmpty,
              let window = BatchDownloadWindow(
                  start: start, end: end,
                  maxDurationMinutes: body["maxMinutes"] as? Int ?? 0,
                  maxConcurrent: body["maxConcurrent"] as? Int ?? 0) else { return }
        BatchMediaExportStore.shared.setWindow(batchID: batchID, window: window)
    }

    /// 时段窗口（v0.8.80 批 5）：start/end 为空 = 清除。
    static func batchMediaWindow(body: [String: Any]) -> [String: Any] {
        guard let id = Self.string(body, "id"), let uuid = UUID(uuidString: id) else {
            return ["error": "bad id"]
        }
        let start = (Self.string(body, "start") ?? "").trimmingCharacters(in: .whitespaces)
        let end = (Self.string(body, "end") ?? "").trimmingCharacters(in: .whitespaces)
        if start.isEmpty || end.isEmpty {
            BatchMediaExportStore.shared.setWindow(batchID: uuid, window: nil)
            return ["ok": true, "window": NSNull()]
        }
        guard let window = BatchDownloadWindow(
            start: start, end: end,
            maxDurationMinutes: body["maxMinutes"] as? Int ?? 0,
            maxConcurrent: body["maxConcurrent"] as? Int ?? 0) else {
            return ["error": "start/end must be HH:mm"]
        }
        BatchMediaExportStore.shared.setWindow(batchID: uuid, window: window)
        return ["ok": true, "window": ["start": window.startText, "end": window.endText,
                                       "maxMinutes": window.maxDurationMinutes,
                                       "maxConcurrent": window.maxConcurrent,
                                       "summary": window.summary,
                                       "open": window.isOpen(at: Date())]]
    }

    /// 向既有批次追加任务。kind=list（默认）→ urls 是详情页；kind=media →
    /// urls 是媒体地址（仅 page 模式批次）。返回实际追加数与重复数。
    static func batchMediaAdd(id: String, urls: [String], kind: String, referer: String?) -> [String: Any] {
        guard let uuid = UUID(uuidString: id), !urls.isEmpty else { return ["error": "bad id or missing urls"] }
        guard urls.count <= BatchMediaExportStore.maxItemsPerBatch else {
            return ["error": "too many urls (cap \(BatchMediaExportStore.maxItemsPerBatch))"]
        }
        let refererURL = referer.flatMap { URL(string: $0) }
        let result = BatchMediaExportStore.shared.addItems(
            batchID: uuid,
            pageURLs: kind == "list" ? urls : [],
            mediaURLs: kind == "media" ? urls : [],
            referer: refererURL
        )
        return ["ok": true, "added": result.added, "duplicates": result.duplicates]
    }

    /// 已下载历史（索引的只读视图，最新在前）——供 Agent/外部回答
    /// "之前下过什么"。
    static func downloadHistory() -> [String: Any] {
        let entries = BatchDownloadedIndex.snapshot()
            .sorted { $0.value.at > $1.value.at }
            .prefix(200)
        return ["history": entries.map { url, entry -> [String: Any] in
            ["url": url, "file": entry.file, "at": ISO.string(from: entry.at)]
        }]
    }

    /// 广告拦截统计（与面板同源 AdBlockStatsStore）。
    static func adBlockStats() -> [String: Any] {
        let stats = AdBlockStatsStore.shared
        return [
            "total": stats.total,
            "today": stats.todayCount,
            "perDomain": stats.perDomain,
            "recent": stats.recent.prefix(20).map { event in
                [
                    "at": event.at.timeIntervalSince1970,
                    "site": event.site,
                    "count": event.count,
                    "action": event.action,
                ] as [String: Any]
            },
        ]
    }

    /// 批量下载的人性化配置（预留空间 / 命名 / 保存位置）。
    static func batchMediaConfig() -> [String: Any] {
        [
            "reserveGB": BatchMediaPreferences.reserveGB,
            "naming": BatchMediaPreferences.namingStyle.rawValue,
            "baseDirectory": BatchMediaPreferences.baseDirectory ?? NSNull(),
            "saveRoot": BatchMediaPreferences.resolvedBaseDirectory,
            "skipDownloaded": BatchMediaPreferences.skipDownloaded,
            "maxConcurrent": BatchMediaPreferences.maxConcurrent,
            "splitEvery": BatchMediaPreferences.splitEvery ?? 0,
            "exportTimeoutMinutes": BatchMediaPreferences.exportTimeoutMinutes,
        ]
    }

    static func setBatchMediaConfig(body: [String: Any]) -> [String: Any] {
        if let reserve = body["reserveGB"] as? Int {
            BatchMediaPreferences.reserveGB = reserve
        }
        if let split = body["splitEvery"] as? Int {
            BatchMediaPreferences.splitEvery = split > 0 ? split : nil
        }
        if let timeout = body["exportTimeoutMinutes"] as? Int {
            BatchMediaPreferences.exportTimeoutMinutes = timeout
        }
        if let naming = Self.string(body, "naming"),
           let style = BatchMediaPlan.NamingStyle(rawValue: naming.lowercased()) {
            BatchMediaPreferences.namingStyle = style
        }
        if body["baseDirectory"] is NSNull {
            BatchMediaPreferences.baseDirectory = nil
        } else if let base = Self.string(body, "baseDirectory") {
            guard base.hasPrefix("/") else { return ["error": "baseDirectory must be an absolute path"] }
            BatchMediaPreferences.baseDirectory = base
        }
        if let skip = body["skipDownloaded"] as? Bool {
            BatchMediaPreferences.skipDownloaded = skip
        }
        if let concurrent = body["maxConcurrent"] as? Int {
            BatchMediaPreferences.maxConcurrent = concurrent
        }
        return batchMediaConfig()
    }

    static func batchMediaCancel(id: String) -> [String: Any] {
        guard let uuid = UUID(uuidString: id) else { return ["error": "bad id"] }
        BatchMediaExportStore.shared.cancel(batchID: uuid)
        return ["ok": true]
    }

    static func batchMediaSkip(id: String, itemID: String) -> [String: Any] {
        guard let uuid = UUID(uuidString: id), let itemUUID = UUID(uuidString: itemID) else {
            return ["error": "bad id"]
        }
        BatchMediaExportStore.shared.skip(batchID: uuid, itemID: itemUUID)
        return ["ok": true]
    }

    static func batchMediaRetry(id: String) -> [String: Any] {
        guard let uuid = UUID(uuidString: id) else { return ["error": "bad id"] }
        BatchMediaExportStore.shared.retryFailed(uuid)
        return ["ok": true]
    }

    /// 往会话追加一条 system 备注（后台任务完成等）。面板不渲染 system 消息，
    /// 但下一轮请求会把它并进开头的 system 提示（**不能留在对话中间**：OpenAI
    /// 兼容服务要求 system 只能在开头）。
    static func agentNote(text: String, window: String?) throws -> [String: Any] {
        guard !text.isEmpty else { return ["error": "missing text"] }
        guard let session = resolveSession(window) else { return ["error": "no live agent session"] }
        session.appendExternalNote(text)
        return ["ok": true]
    }

    /// 当前挂起的提问（agent askUser / 批量下载低空间询问共用一个通道）。
    static func pendingPrompt() -> [String: Any] {
        guard let pending = UserPromptCenter.shared.pending else {
            return ["pending": false]
        }
        return [
            "pending": true,
            "id": pending.id.uuidString,
            "question": pending.question,
        ]
    }

    /// 回答挂起的提问（引擎的磁盘询问经这里驱动；answer 幂等保护在
    /// PendingUserQuestion.resume 内部）。
    static func answerPendingPrompt(text: String) -> [String: Any] {
        guard UserPromptCenter.shared.pending != nil else { return ["error": "no pending prompt"] }
        UserPromptCenter.shared.answer(text)
        return ["ok": true]
    }

    /// 停掉正在跑的一轮（等价于面板里的 Esc / Stop）。
    static func agentCancel(window: String?) throws -> [String: Any] {        guard let session = resolveSession(window) else {
            return ["error": "no live agent session"]
        }
        let wasBusy = session.isProcessing
        session.cancel()
        return ["ok": true, "wasBusy": wasBusy, "window": window ?? "newest"]
    }

    static func agentSend(_ text: String?, window: String?,
                          attachmentPaths: [String] = [],
                          recordHistory: Bool = false,
                          quote: QuotedMessage? = nil) async throws -> [String: Any] {
        let body = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var attachments: [AttachmentCore.Attachment] = []
        for raw in attachmentPaths.prefix(AttachmentCore.maxCount) {
            let url: URL?
            if raw.hasPrefix("/") {
                url = URL(fileURLWithPath: raw)
            } else {
                switch AgentWorkspace.shared.resolve(raw, write: false) {
                case .granted(let resolved): url = resolved
                case .denied: url = nil
                }
            }
            guard let url, FileManager.default.fileExists(atPath: url.path) else { continue }
            if let attachment = await AttachmentService.extract(from: url) {
                attachments.append(attachment)
            }
        }
        guard !body.isEmpty || !attachments.isEmpty else { return ["error": "missing text"] }
        guard let session = resolveSession(window) else {
            return ["error": "no live agent session"]
        }
        session.sendMessage(body, attachments: attachments, recordHistory: recordHistory,
                            quote: quote)
        return ["ok": true, "window": window ?? "newest",
                "attachments": attachments.map { ["name": $0.name, "kind": $0.kind.rawValue,
                                                   "chars": $0.text.count,
                                                   "truncated": $0.truncated] }]
    }

    // MARK: Scheduled agent tasks

    static func agentTasksCalendar(from: String?, to: String?, count: Int) -> [String: Any] {
        let iso = ISO8601DateFormatter()
        let start = from.flatMap { iso.date(from: $0) } ?? Date()
        let end = to.flatMap { iso.date(from: $0) }
            ?? Calendar.current.date(byAdding: .day, value: 7, to: start)
            ?? start
        let limit = max(1, min(count, 20))
        let rows: [[String: Any]] = AgentScheduler.shared.tasks.filter(\.isEnabled).map { task in
            let next = AgentScheduler.shared.upcomingRuns(for: task, after: start, count: limit)
                .filter { $0 <= end }
            let status = AgentScheduler.shared.chainStatus(startingAt: task.name)
            var row: [String: Any] = [
                "name": task.name,
                "recurrence": task.recurrenceText,
                "next": next.map { iso.string(from: $0) },
                "chainPath": status.path,
            ]
            if let failed = status.failedStep { row["failedStep"] = failed }
            return row
        }
        return ["from": iso.string(from: start), "to": iso.string(from: end),
                "tasks": rows]
    }

}
