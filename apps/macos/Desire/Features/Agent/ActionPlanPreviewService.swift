import Foundation

/// 四个高风险写工具的变更预演/票据服务（v0.9.50 A-21）。
/// 只读当前 Store 构造脱敏预览；批准时重算 planHash；执行前核对并消费一次性票据。
@MainActor
final class ActionPlanPreviewService {
    static let shared = ActionPlanPreviewService()

    private struct Pending {
        var toolCallID: String
        var snapshot: ActionPlanPreviewCore.Snapshot
    }

    private var pending: [String: Pending] = [:]
    private var tickets: [String: ActionPlanPreviewCore.Ticket] = [:]

    private init() {}

    private func argsDictionary(_ call: AgentToolCall) -> Result<[String: Any], ActionPlanPreviewCore.Failure> {
        guard let data = call.function.arguments.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .failure(.invalidArguments("tool arguments are not valid JSON"))
        }
        return .success(obj)
    }

    private func normalizedJSON(_ args: [String: Any]) -> String {
        guard JSONSerialization.isValidJSONObject(args),
              let data = try? JSONSerialization.data(withJSONObject: args, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }

    private func makeSnapshot(_ preview: ActionPlanPreviewCore.Preview, now: Date = Date()) -> ActionPlanPreviewCore.Snapshot {
        ActionPlanPreviewCore.Snapshot(preview: preview, shownAt: now)
    }

    // MARK: - Preview builders

    private func buildPreview(for call: AgentToolCall, now: Date = Date())
        -> Result<ActionPlanPreviewCore.Preview, ActionPlanPreviewCore.Failure> {
        let argsResult = argsDictionary(call)
        guard case .success(let args) = argsResult else {
            if case .failure(let failure) = argsResult { return .failure(failure) }
            return .failure(.invalidArguments("invalid arguments"))
        }
        switch call.function.name {
        case "scheduleWorkflow": return buildScheduleWorkflow(call: call, args: args, now: now)
        case "scheduleTask": return buildScheduleTask(call: call, args: args, now: now)
        case "saveSkill": return buildSaveSkill(call: call, args: args, now: now)
        case "remember": return buildRemember(call: call, args: args, now: now)
        default: return .failure(.invalidArguments("tool is not preview-capable"))
        }
    }

    private func buildScheduleWorkflow(call: AgentToolCall, args: [String: Any], now: Date)
        -> Result<ActionPlanPreviewCore.Preview, ActionPlanPreviewCore.Failure> {
        guard let rawWorkflow = args["workflow"] as? String, !rawWorkflow.isEmpty else {
            return .failure(.invalidArguments("Missing workflow"))
        }
        guard let workflow = WorkflowStore.shared.workflows.first(where: {
            $0.name.caseInsensitiveCompare(rawWorkflow) == .orderedSame
                || $0.id.uuidString.caseInsensitiveCompare(rawWorkflow) == .orderedSame
        }) else {
            return .failure(.targetMissing("No workflow named \(rawWorkflow)"))
        }
        if workflow.steps.contains(where: { $0.sensitive }) {
            return .failure(.invalidArguments("Workflow has sensitive steps and cannot run on a schedule"))
        }
        let schedule: String
        if let daily = args["dailyAt"] as? String {
            let parts = daily.split(separator: ":")
            guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]),
                  (0...23).contains(h), (0...59).contains(m) else {
                return .failure(.invalidArguments("Invalid dailyAt — expected HH:MM"))
            }
            schedule = String(format: "%02d:%02d daily", h, m)
        } else if let raw = args["everyMinutes"] as? String, let n = Int(raw), n >= 5 {
            schedule = "every \(n) min"
        } else if let n = args["everyMinutes"] as? Int, n >= 5 {
            schedule = "every \(n) min"
        } else {
            return .failure(.invalidArguments("Provide everyMinutes (>= 5) or dailyAt (HH:MM)"))
        }
        var zoneUpdate: String?
        var zoneWarning: [String] = []
        if let rawZone = args["timeZone"] as? String {
            switch ScheduleTimeZoneCore.validatedTimeZone(rawZone) {
            case .failure:
                return .failure(.invalidArguments("Invalid IANA time zone"))
            case .success(let zone):
                zoneUpdate = zone ?? ""
            }
        }
        var inputs: [String: String] = [:]
        if let rawInputs = args["inputs"] as? [String: Any] {
            for (k, v) in rawInputs {
                if let s = v as? String { inputs[k] = s }
                else if let n = v as? NSNumber { inputs[k] = n.stringValue }
            }
            switch WorkflowScheduleInputCore.normalizedOverrides(workflow, overrides: inputs) {
            case .failure(let failure):
                return .failure(.invalidArguments(failure.message))
            case .success:
                break
            }
        }
        let existing = AgentScheduler.shared.workflowSchedule(for: workflow.id)
        var changes: [ActionPlanPreviewCore.Change] = []
        let existingSchedule = existing?.recurrenceText ?? "none"
        changes.append(.init(field: "Schedule", before: existing == nil ? nil : existingSchedule,
                             after: schedule, kind: existing == nil ? "add" : "change", sensitive: false))
        if let existing {
            changes.append(.init(field: "Target", before: existing.name, after: workflow.name,
                                 kind: existing.name == workflow.name ? "unchanged" : "change", sensitive: false))
        }
        if !inputs.isEmpty {
            let summaries = inputs.keys.sorted().map { key -> String in
                let val = inputs[key] ?? ""
                return "\(key)=\(ActionPlanPreviewCore.redact(val, maxLength: 60))"
            }.joined(separator: ", ")
            changes.append(.init(field: "Inputs", before: existing?.workflowInputs == nil ? nil : "saved values",
                                 after: summaries, kind: "change", sensitive: false))
        }
        if let rawZone = args["timeZone"] as? String {
            let normalized = TaskCalendar.resolvedTimeZone(rawZone).identifier
            changes.append(.init(field: "Time zone", before: existing?.timeZone ?? "This Mac",
                                 after: rawZone.isEmpty ? "This Mac" : normalized, kind: "change", sensitive: false))
            if !rawZone.isEmpty, !TaskCalendar.resolvedTimeZone(rawZone).valid {
                zoneWarning.append("Unknown time zone would fall back to this Mac")
            }
        }
        let warnings = zoneWarning
        let fingerprint = [
            workflow.id.uuidString, workflow.name, schedule, zoneUpdate ?? "<keep>",
            inputs.keys.sorted().map { "\($0)=\(ActionPlanPreviewCore.sha256Hex(inputs[$0] ?? ""))" }.joined(separator: ","),
            existing?.id.uuidString ?? "none", existing?.recurrenceText ?? "", existing?.timeZone ?? "",
            existing?.workflowInputSignature ?? "",
        ].joined(separator: "|")
        let preview = ActionPlanPreviewCore.preview(
            toolName: call.function.name, action: "schedule-workflow",
            target: workflow.name, summary: existing == nil ? "Create scheduled workflow" : "Update scheduled workflow",
            changes: changes, warnings: warnings, basis: ["request arguments", "current workflow/schedule"],
            argumentsJSON: normalizedJSON(args), currentFingerprint: fingerprint, now: now)
        return .success(preview)
    }

    private func buildScheduleTask(call: AgentToolCall, args: [String: Any], now: Date)
        -> Result<ActionPlanPreviewCore.Preview, ActionPlanPreviewCore.Failure> {
        guard let name = args["name"] as? String, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let prompt = args["prompt"] as? String, !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(.invalidArguments("Missing name or prompt"))
        }
        let schedule: String
        if let daily = args["dailyAt"] as? String {
            let parts = daily.split(separator: ":")
            guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]),
                  (0...23).contains(h), (0...59).contains(m) else {
                return .failure(.invalidArguments("Invalid dailyAt — expected HH:MM"))
            }
            schedule = String(format: "%02d:%02d daily", h, m)
        } else if let n = args["everyMinutes"] as? Int, n >= 5 {
            schedule = "every \(n) min"
        } else if let raw = args["everyMinutes"] as? String, let n = Int(raw), n >= 5 {
            schedule = "every \(n) min"
        } else {
            return .failure(.invalidArguments("Provide everyMinutes (>= 5) or dailyAt (HH:MM)"))
        }
        let existing = AgentScheduler.shared.tasks.first { $0.name.lowercased() == name.lowercased() }
        let changes: [ActionPlanPreviewCore.Change] = [
            .init(field: "Schedule", before: existing?.recurrenceText, after: schedule,
                  kind: existing == nil ? "add" : "change", sensitive: false),
            .init(field: "Prompt", before: existing.map { ActionPlanPreviewCore.redact($0.prompt, maxLength: 80) },
                  after: ActionPlanPreviewCore.redact(prompt, maxLength: 80),
                  kind: existing == nil ? "add" : "change", sensitive: false),
        ]
        let warnings: [String] = existing == nil ? []
            : ["A task with this name already exists; a new task will be added with the same name."]
        let fingerprint = [
            name.lowercased(), prompt, schedule,
            existing?.id.uuidString ?? "none", existing?.recurrenceText ?? "",
            existing?.prompt ?? "", existing?.timeZone ?? "",
        ].joined(separator: "|")
        let preview = ActionPlanPreviewCore.preview(
            toolName: call.function.name, action: "schedule-task",
            target: name, summary: existing == nil ? "Create scheduled task" : "Update scheduled task",
            changes: changes, warnings: warnings, basis: ["request arguments", "current scheduled tasks"],
            argumentsJSON: normalizedJSON(args), currentFingerprint: fingerprint, now: now)
        return .success(preview)
    }

    private func buildSaveSkill(call: AgentToolCall, args: [String: Any], now: Date)
        -> Result<ActionPlanPreviewCore.Preview, ActionPlanPreviewCore.Failure> {
        guard let name = args["name"] as? String, !name.isEmpty,
              let description = args["description"] as? String, !description.isEmpty,
              let instructions = args["instructions"] as? String,
              !instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(.invalidArguments("Missing name, description or instructions"))
        }
        let fileName = FilePathing.sanitizeFileName(name) + ".md"
        let url = SkillStore.directory.appendingPathComponent(fileName)
        let markdown = SkillAuthoring.markdown(name: name, description: description, instructions: instructions)
        let data = Data(markdown.utf8)
        let existingData = try? Data(contentsOf: url)
        let existingHash = existingData.map { ActionPlanPreviewCore.sha256Hex(String(decoding: $0, as: UTF8.self)) }
        let newHash = ActionPlanPreviewCore.sha256Hex(markdown)
        let riskSummary = SkillScanner.summary(for: markdown)
        var changes: [ActionPlanPreviewCore.Change] = [
            .init(field: "File", before: existingData == nil ? nil : fileName, after: fileName,
                  kind: existingData == nil ? "add" : "change", sensitive: false),
            .init(field: "Content", before: existingHash.map { "sha \($0.prefix(12))" },
                  after: "sha \(newHash.prefix(12)) · \(data.count) bytes",
                  kind: existingData == nil ? "add" : "change", sensitive: false),
        ]
        if let riskSummary {
            changes.append(.init(field: "Risk summary", before: nil,
                                 after: ActionPlanPreviewCore.redact(riskSummary, maxLength: 120),
                                 kind: "add", sensitive: false))
        }
        let warnings = existingData == nil ? [] : ["An existing skill with this name will be overwritten."]
        let fingerprint = "\(fileName)|\(existingHash ?? "none")|\(newHash)"
        let preview = ActionPlanPreviewCore.preview(
            toolName: call.function.name, action: "save-skill",
            target: name, summary: existingData == nil ? "Save new skill" : "Overwrite existing skill",
            changes: changes, warnings: warnings, basis: ["request arguments", "current skill file"],
            argumentsJSON: normalizedJSON(args), currentFingerprint: fingerprint, now: now)
        return .success(preview)
    }

    private func buildRemember(call: AgentToolCall, args: [String: Any], now: Date)
        -> Result<ActionPlanPreviewCore.Preview, ActionPlanPreviewCore.Failure> {
        guard let fact = args["fact"] as? String else {
            return .failure(.invalidArguments("Missing fact"))
        }
        let trimmed = fact.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 4 else {
            return .failure(.invalidArguments("Fact too short — phrase it as a standalone statement"))
        }
        let categoryRaw = (args["category"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let known: Set<String> = ["preference", "habit", "fact", "correction"]
        let category = categoryRaw.flatMap { known.contains($0) ? $0 : nil } ?? "fact"
        let scope = MemoryModels.normalizeScope(args["scope"] as? String)
        let normalized = MemoryModels.normalizeFact(trimmed)
        let facts = AgentMemoryStore.shared.factsSnapshot
        let duplicate = facts.contains {
            MemoryModels.areNearDuplicates(MemoryModels.normalizeFact($0.content), normalized)
        }
        let after: String
        if ActionPlanPreviewCore.isSensitiveText(trimmed) {
            after = ActionPlanPreviewCore.redact(trimmed, maxLength: 120)
        } else {
            after = ActionPlanPreviewCore.redact(trimmed, maxLength: 120)
        }
        let changes: [ActionPlanPreviewCore.Change] = [
            .init(field: "Content", before: nil, after: after, kind: "add",
                  sensitive: ActionPlanPreviewCore.isSensitiveText(trimmed)),
            .init(field: "Category / scope", before: nil, after: "\(category) · \(scope)", kind: "add", sensitive: false),
        ]
        let warnings = duplicate ? ["A near-duplicate memory already exists; no change will be written."] : []
        let fingerprint = [
            normalized, category, scope,
            ActionPlanPreviewCore.sha256Hex(facts.map(\.content).joined(separator: "\n")),
        ].joined(separator: "|")
        let preview = ActionPlanPreviewCore.preview(
            toolName: call.function.name, action: "remember",
            target: "\(category) · \(scope)", summary: duplicate ? "Memory already exists" : "Add memory fact",
            changes: changes, warnings: warnings, basis: ["request arguments", "current memory store"],
            argumentsJSON: normalizedJSON(args), currentFingerprint: fingerprint, now: now)
        return .success(preview)
    }

    // MARK: - Pending preview / approval ticket

    func preparePreview(for call: AgentToolCall, now: Date = Date())
        -> Result<ActionPlanPreviewCore.Snapshot, ActionPlanPreviewCore.Failure> {
        guard ActionPlanPreviewCore.enforcedTools.contains(call.function.name) else {
            return .failure(.invalidArguments("tool is not preview-capable"))
        }
        switch buildPreview(for: call, now: now) {
        case .failure(let failure): return .failure(failure)
        case .success(let preview):
            let snapshot = makeSnapshot(preview, now: now)
            pending[call.id] = Pending(toolCallID: call.id, snapshot: snapshot)
            tickets.removeValue(forKey: call.id)
            return .success(snapshot)
        }
    }

    func previewForDiagnostics(tool: String, arguments: String, now: Date = Date())
        -> Result<ActionPlanPreviewCore.Preview, ActionPlanPreviewCore.Failure> {
        let call = AgentToolCall(id: "diag-\(UUID().uuidString)", type: "function",
                                 function: AgentToolFunction(name: tool, arguments: arguments))
        guard ActionPlanPreviewCore.enforcedTools.contains(tool) else {
            return .failure(.invalidArguments("tool is not preview-capable"))
        }
        return buildPreview(for: call, now: now)
    }

    func issueTicket(for call: AgentToolCall, snapshot: ActionPlanPreviewCore.Snapshot,
                     now: Date = Date()) -> Result<ActionPlanPreviewCore.Ticket, ActionPlanPreviewCore.Failure> {
        switch buildPreview(for: call, now: now) {
        case .failure:
            return .failure(.planStale)
        case .success(let fresh):
            guard fresh.planHash == snapshot.preview.planHash else {
                return .failure(.planStale)
            }
            let ticket = ActionPlanPreviewCore.issueTicket(toolCallID: call.id,
                                                          planHash: fresh.planHash, now: now)
            tickets[call.id] = ticket
            return .success(ticket)
        }
    }

    /// nil = allowed to execute (not plan-backed, or ticket valid & now consumed).
    func beginExecution(toolCall: AgentToolCall, now: Date = Date()) -> String? {
        guard let pendingEntry = pending[toolCall.id] else { return nil }
        guard var ticket = tickets[toolCall.id] else {
            return "Error: action-plan-ticket-invalid (ticket-missing) — no write performed"
        }
        switch buildPreview(for: toolCall, now: now) {
        case .failure:
            return "Error: action-plan-ticket-invalid (plan-stale) — no write performed"
        case .success(let fresh):
            guard fresh.planHash == pendingEntry.snapshot.preview.planHash else {
                return "Error: action-plan-ticket-invalid (plan-stale) — no write performed"
            }
            if let failure = ActionPlanPreviewCore.consumeTicket(
                &ticket, toolCallID: toolCall.id, planHash: fresh.planHash, now: now) {
                return "Error: action-plan-ticket-invalid (\(failure.code)) — no write performed"
            }
            tickets[toolCall.id] = ticket
            return nil
        }
    }

    func discardPreview(for callID: String) {
        pending.removeValue(forKey: callID)
        tickets.removeValue(forKey: callID)
    }

    func hasPendingPreview(for callID: String) -> Bool {
        pending[callID] != nil
    }

    func snapshotJSON(_ snapshot: ActionPlanPreviewCore.Snapshot) -> [String: Any] {
        let p = snapshot.preview
        return [
            "schema": p.schema,
            "toolName": p.toolName,
            "action": p.action,
            "target": p.target,
            "summary": p.summary,
            "planHash": p.planHash,
            "changes": p.changes.map { item -> [String: Any] in
                var row: [String: Any] = ["field": item.field, "kind": item.kind,
                                          "sensitive": item.sensitive]
                if let b = item.before { row["before"] = b }
                if let a = item.after { row["after"] = a }
                return row
            },
            "warnings": p.warnings,
            "basis": p.basis,
            "shownAt": snapshot.shownAt.timeIntervalSince1970,
        ]
    }

    #if DEBUG
    func resetForTesting() {
        pending.removeAll()
        tickets.removeAll()
    }
    #endif
}
