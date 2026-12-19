import SwiftUI

/// 离屏快照夹具（`taskconfighistory`）：固定任务/版本/diff，不读取真实 Store。
struct TaskConfigHistoryFixtureView: View {
    private let taskID: UUID
    private let task: AgentScheduler.ScheduledTask
    private let entries: [TaskConfigHistoryCore.Snapshot]

    init() {
        let id = UUID(uuidString: "11111111-2222-4333-8444-555555555555") ?? UUID()
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let currentPrompt = "Summarize today's changes, open questions and next steps for the nightly report."
        let olderPrompt = "Summarize today's changes for the nightly report."
        let condition = TaskTriggerCondition(path: "event", op: "equals", value: "deploy")
        let currentConfig = TaskConfigHistoryCore.Config(
            name: "Nightly report",
            prompt: currentPrompt,
            builtin: nil,
            recurrence: .daily(hour: 9, minute: 0),
            isEnabled: true,
            chainTo: "digest",
            deferInQuietHours: nil,
            targetSessionID: nil,
            jobTemplate: nil,
            retryLimit: nil,
            dailyTokenBudget: 120_000,
            profileID: nil,
            containerID: nil,
            contextPackIDs: nil,
            timeZone: "Asia/Shanghai",
            dependsOn: ["collect"],
            trigger: TaskConfigHistoryCore.TriggerConfig(
                kind: "webhook",
                value: "",
                debounceSeconds: nil,
                minIntervalSeconds: nil,
                keywords: nil,
                keywordMode: nil,
                excludeKeywords: nil,
                requireTimestamp: true,
                conditions: [condition]))
        var olderConfig = currentConfig
        olderConfig.prompt = olderPrompt
        olderConfig.recurrence = .daily(hour: 8, minute: 30)
        olderConfig.chainTo = nil
        olderConfig.dailyTokenBudget = nil
        olderConfig.timeZone = nil
        olderConfig.dependsOn = nil
        olderConfig.trigger?.conditions = nil
        let currentSnapshot = TaskConfigHistoryCore.Snapshot(
            taskID: id, capturedAt: base, reason: .change, config: currentConfig,
            configHash: TaskConfigHistoryCore.contentHash(currentConfig),
            promptBytes: currentPrompt.utf8.count)
        let olderSnapshot = TaskConfigHistoryCore.Snapshot(
            taskID: id, capturedAt: base.addingTimeInterval(-3600), reason: .create,
            config: olderConfig,
            configHash: TaskConfigHistoryCore.contentHash(olderConfig),
            promptBytes: olderPrompt.utf8.count)
        var fixtureTask = AgentScheduler.ScheduledTask(
            id: id, name: currentConfig.name, prompt: currentPrompt,
            recurrence: currentConfig.recurrence, isEnabled: currentConfig.isEnabled,
            createdAt: base.addingTimeInterval(-86_400))
        fixtureTask.chainTo = currentConfig.chainTo
        fixtureTask.dailyTokenBudget = currentConfig.dailyTokenBudget
        fixtureTask.timeZone = currentConfig.timeZone
        fixtureTask.dependsOn = currentConfig.dependsOn
        fixtureTask.lastFiredAt = base.addingTimeInterval(-3_600)
        fixtureTask.lastResult = "delivered"
        var trigger = AgentScheduler.ScheduledTask.TaskTrigger(kind: .webhook, value: "")
        trigger.requireTimestamp = true
        trigger.conditions = [condition]
        trigger.token = "fixture-token"
        trigger.signingSecret = String(repeating: "ab", count: 16)
        fixtureTask.trigger = trigger
        taskID = id
        task = fixtureTask
        entries = [currentSnapshot, olderSnapshot]
    }

    var body: some View {
        TaskConfigHistorySheet(taskID: taskID, injectedTask: task,
                               injectedEntries: entries)
    }
}
