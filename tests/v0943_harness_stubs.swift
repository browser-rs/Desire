import Foundation

/// Harness-only stub for the scheduled task value model (v0.9.43 W-15).
/// Mirrors `AgentScheduler.ScheduledTask` fields used by `TaskConfigHistoryCore`
/// and harness tests without pulling AppKit/Combine/Agent runtime into `tests/run.sh`.
enum AgentScheduler {
    struct ScheduledTask: Codable, Equatable, Identifiable {
        enum Recurrence: Codable, Equatable, Sendable {
            case everyMinutes(Int)
            case daily(hour: Int, minute: Int)
            case weekly(weekday: Int, hour: Int, minute: Int)
            case monthly(day: Int, hour: Int, minute: Int)
            case once(at: Date)
        }

        struct TaskTrigger: Codable, Equatable, Sendable {
            enum Kind: String, Codable, Equatable, Sendable {
                case folder, deeplink, feed, webhook
            }

            var kind: Kind
            var value: String
            var debounceSeconds: Int? = nil
            var minIntervalSeconds: Int? = nil
            var keywords: [String]? = nil
            var keywordMode: String? = nil
            var requireTimestamp: Bool? = nil
            var token: String? = nil
            var signingSecret: String? = nil
            var previousSigningSecret: String? = nil
            var previousSecretExpiresAt: Date? = nil
            var excludeKeywords: [String]? = nil
            var conditions: [TaskTriggerCondition]? = nil
            var lastSkipReason: String? = nil
        }

        var id: UUID
        var name: String
        var prompt: String
        var builtin: String? = nil
        var recurrence: Recurrence
        var isEnabled: Bool
        var createdAt: Date
        var lastFiredAt: Date? = nil
        var chainTo: String? = nil
        var deferInQuietHours: Bool? = nil
        var lastResult: String? = nil
        var targetSessionID: UUID? = nil
        var jobTemplate: String? = nil
        var retryLimit: Int? = nil
        var dailyTokenBudget: Int? = nil
        var lastBudgetNoticeDay: String? = nil
        var profileID: UUID? = nil
        var containerID: UUID? = nil
        var contextPackIDs: [UUID]? = nil
        var trigger: TaskTrigger? = nil
        var lastTriggeredAt: Date? = nil
        var timeZone: String? = nil
        var dependsOn: [String]? = nil
        var pendingSince: Date? = nil

        init(id: UUID = UUID(), name: String, prompt: String, builtin: String? = nil,
             recurrence: Recurrence, isEnabled: Bool = true,
             createdAt: Date = Date()) {
            self.id = id
            self.name = name
            self.prompt = prompt
            self.builtin = builtin
            self.recurrence = recurrence
            self.isEnabled = isEnabled
            self.createdAt = createdAt
        }
    }
}
