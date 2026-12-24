import AppKit
import Foundation
import CoreFoundation
import os
import WebKit

/// `AutomationServer` 的Agent 记忆/技能/任务数据端点实现（v0.9.10 ⑧-1 按域拆分）。
/// 仅搬移原 `AutomationServer.swift` 的同名方法；行为、路由和响应不变。
extension AutomationServer {
    static func forecastDict(_ forecast: TaskCostForecastCore.Forecast) -> [String: Any] {
        var row: [String: Any] = [
            "samples": forecast.samples,
            "medianTokens": forecast.medianTokens,
            "medianPromptTokens": forecast.medianPromptTokens,
            "medianCompletionTokens": forecast.medianCompletionTokens,
            "hasUnpriced": forecast.hasUnpriced,
            "todayTokens": forecast.todayTokens,
            "willExceedDailyBudget": forecast.willExceedDailyBudget,
        ]
        row["estimatedUSDPerRun"] = forecast.estimatedUSDPerRun ?? NSNull()
        row["dailyBudget"] = forecast.dailyBudget ?? NSNull()
        row["remainingTokens"] = forecast.remainingTokens ?? NSNull()
        return row
    }

    /// 工作区全文搜索（v0.9.26 ②-1）：与 `searchFiles` 工具同一套纯逻辑与访问闸门。
    static func workspaceSearch(body: [String: Any]) -> [String: Any] {
        let text = Self.string(body, "query") ?? Self.string(body, "text") ?? ""
        let rawPath = Self.string(body, "path") ?? ""
        let target: URL
        switch AgentWorkspace.shared.resolve(rawPath, write: false) {
        case .denied(let reason):
            return ["ok": false, "error": reason]
        case .granted(let url):
            target = rawPath.isEmpty ? AgentWorkspace.shared.directory : url
        }
        var query = WorkspaceSearchCore.Query(text: text)
        if let modeRaw = Self.string(body, "mode"), !modeRaw.isEmpty {
            guard let mode = WorkspaceSearchCore.Mode(rawValue: modeRaw.lowercased()) else {
                return ["ok": false, "error": "mode must be literal or regex"]
            }
            query.mode = mode
        }
        if let glob = Self.string(body, "glob"), !glob.isEmpty { query.glob = glob }
        query.caseSensitive = body["caseSensitive"] as? Bool ?? false
        query.wholeWord = body["wholeWord"] as? Bool ?? false
        if let context = body["context"] as? Int { query.contextLines = context }
        if let maxResults = body["maxResults"] as? Int { query.maxResults = maxResults }
        do {
            try query.validate()
            let result = try WorkspaceSearchCore.search(root: target, query: query)
            let rows: [[String: Any]] = result.matches.map { match in
                ["path": match.path, "line": match.line, "column": match.column,
                 "text": match.text, "before": match.before, "after": match.after]
            }
            return ["ok": true, "root": target.path, "matches": rows,
                    "filesScanned": result.filesScanned,
                    "filesSkipped": result.filesSkipped,
                    "binarySkipped": result.binarySkipped,
                    "bytesScanned": result.bytesScanned,
                    "truncated": result.truncated,
                    "matchesTruncated": result.matchesTruncated,
                    "filesTruncated": result.filesTruncated]
        } catch let failure as WorkspaceSearchCore.Failure {
            return ["ok": false, "error": failure.rawValue]
        } catch {
            return ["ok": false, "error": error.localizedDescription]
        }
    }

    static func readerTypographyJSON(_ values: ReaderTypographyCore.Values) -> [String: Any] {
        let palette = values.customPalette
        return ["fontFamily": values.fontFamily.rawValue,
                "pageWidth": values.pageWidth.rawValue,
                "maxWidth": values.pageWidth.maxWidth,
                "textAlign": values.textAlign.rawValue,
                "fontSize": values.fontSize,
                "lineSpacing": values.lineSpacing,
                "theme": values.theme,
                "fontFamilyCSS": values.fontFamily.css,
                "cssVariables": ReaderTypographyCore.cssVariables(values),
                "customColors": ["background": palette.background,
                                 "text": palette.text,
                                 "accent": palette.accent,
                                 "contrast": ReaderThemeCore.contrastRatio(
                                    text: palette.text, background: palette.background)]]
    }

    static func readerSettingsGet(query: [String: Any]) -> [String: Any] {
        let host = (Self.string(query, "host") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let global = ReaderSettings.load().values
        var effective = global
        var overrides: [String: String] = [:]
        if !host.isEmpty {
            overrides = ReaderSettings.siteOverrides(host: host)
            effective = ReaderTypographyCore.effective(global: global, overrides: overrides)
        }
        return ["ok": true, "host": host,
                "global": readerTypographyJSON(global),
                "effective": readerTypographyJSON(effective),
                "siteOverride": overrides]
    }

    static func readerSettingsPost(body: [String: Any], query: [String: Any]) -> [String: Any] {
        let host = (Self.string(body, "host") ?? Self.string(query, "host") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let forSite = body["forSite"] as? Bool ?? false
        if forSite && host.isEmpty {
            return ["ok": false, "error": "host is required when forSite is true"]
        }
        var values = forSite ? ReaderSettings.load(host: host).values
            : ReaderSettings.load().values
        if let raw = Self.string(body, "fontFamily") {
            guard let family = ReaderTypographyCore.FontFamily(rawValue: raw) else {
                return ["ok": false, "error": "fontFamily must be system|serif|sans|mono"]
            }
            values.fontFamily = family
        }
        if let raw = Self.string(body, "pageWidth") {
            guard let width = ReaderTypographyCore.PageWidth(rawValue: raw) else {
                return ["ok": false, "error": "pageWidth must be narrow|normal|wide"]
            }
            values.pageWidth = width
        }
        if let raw = Self.string(body, "textAlign") {
            guard let align = ReaderTypographyCore.TextAlign(rawValue: raw) else {
                return ["ok": false, "error": "textAlign must be left|justify"]
            }
            values.textAlign = align
        }
        if let raw = Self.string(body, "theme") {
            guard ReaderTypographyCore.allowedThemes.contains(raw) else {
                return ["ok": false, "error": "theme must be auto|light|sepia|dark|custom"]
            }
            values.theme = raw
        }
        let customDict = body["customColors"] as? [String: Any]
        func customRaw(_ key: String) -> String? {
            Self.string(body, key) ?? customDict.flatMap { Self.string($0, key) }
        }
        if let raw = customRaw("customBackground") {
            guard let normalized = ReaderThemeCore.normalizeHex(raw) else {
                return ["ok": false, "error": "customBackground must be #RGB or #RRGGBB"]
            }
            values.customPalette.background = normalized
        }
        if let raw = customRaw("customText") {
            guard let normalized = ReaderThemeCore.normalizeHex(raw) else {
                return ["ok": false, "error": "customText must be #RGB or #RRGGBB"]
            }
            values.customPalette.text = normalized
        }
        if let raw = customRaw("customAccent") {
            guard let normalized = ReaderThemeCore.normalizeHex(raw) else {
                return ["ok": false, "error": "customAccent must be #RGB or #RRGGBB"]
            }
            values.customPalette.accent = normalized
        }
        if let size = body["fontSize"] as? Int {
            guard (12...36).contains(size) else {
                return ["ok": false, "error": "fontSize must be between 12 and 36"]
            }
            values.fontSize = size
        }
        if let spacing = body["lineSpacing"] as? Double {
            guard spacing.isFinite, (1.0...3.0).contains(spacing) else {
                return ["ok": false, "error": "lineSpacing must be between 1.0 and 3.0"]
            }
            values.lineSpacing = spacing
        } else if let spacing = body["lineSpacing"] as? Int {
            let d = Double(spacing)
            guard (1.0...3.0).contains(d) else {
                return ["ok": false, "error": "lineSpacing must be between 1.0 and 3.0"]
            }
            values.lineSpacing = d
        }
        let settings = ReaderSettings.from(values)
        if forSite {
            settings.saveForSite(host)
        } else {
            settings.save()
        }
        return readerSettingsGet(query: ["host": host])
    }

    static func readerSettingsClearSite(body: [String: Any]) -> [String: Any] {
        let host = (Self.string(body, "host") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else { return ["ok": false, "error": "host is required"] }
        ReaderSettings.clearSiteOverride(host)
        return readerSettingsGet(query: ["host": host])
    }

    static func notificationHistoryGet(query: [String: Any]) -> [String: Any] {
        let store = NotificationHistoryStore.shared
        let queryText = Self.string(query, "q") ?? ""
        let tier = Self.string(query, "tier").flatMap { $0.isEmpty ? nil : $0 }
        let outcome = Self.string(query, "outcome").flatMap { $0.isEmpty ? nil : $0 }
        let rawLimit = Self.string(query, "limit").flatMap(Int.init)
            ?? (query["limit"] as? Int)
            ?? NotificationHistoryCore.defaultLimit
        let limit = min(max(rawLimit, 1), NotificationHistoryCore.cap)
        let rows = NotificationHistoryCore.filter(store.records, query: queryText,
                                                  tier: tier, outcome: outcome, limit: limit)
        let formatter = ISO8601DateFormatter()
        let payload: [[String: Any]] = rows.map { record in
            var row: [String: Any] = [
                "id": record.id.uuidString,
                "title": record.title,
                "body": record.body,
                "tier": record.tier,
                "outcome": record.outcome,
                "createdAt": formatter.string(from: record.createdAt),
            ]
            if let source = record.source { row["source"] = source }
            return row
        }
        return ["ok": true, "total": store.records.count, "records": payload]
    }

    static func notificationHistoryClear(body: [String: Any]) -> [String: Any] {
        let store = NotificationHistoryStore.shared
        if let days = body["olderThanDays"] as? Double {
            let remaining = store.clear(olderThanDays: days)
            return ["ok": true, "remaining": remaining]
        }
        if let days = body["olderThanDays"] as? Int {
            let remaining = store.clear(olderThanDays: Double(days))
            return ["ok": true, "remaining": remaining]
        }
        store.clearAll()
        return ["ok": true, "remaining": 0]
    }

    static func agentTasks() throws -> [String: Any] {
        let tasks = AgentScheduler.shared.tasks.map { t -> [String: Any] in
            var row: [String: Any] = ["id": t.id.uuidString, "name": t.name, "prompt": t.prompt,
                                      "enabled": t.isEnabled,
                                      "recurrence": t.recurrenceText,
                                      "lastResult": t.lastResult ?? ""]
            row["chainTo"] = t.chainTo ?? NSNull()
            row["chainPath"] = AgentScheduler.shared.chainPath(startingAt: t.name)
            row["retries"] = t.retryLimit ?? NSNull()
            row["builtin"] = t.builtin ?? NSNull()
            row["jobTemplate"] = t.jobTemplate ?? NSNull()
            row["dailyTokenBudget"] = t.dailyTokenBudget ?? NSNull()
            // 事件触发（v0.9.19 ④-1）：Kind/value/lastTriggeredAt 给桥与设置页。
            if let trigger = t.trigger {
                var triggerRow: [String: Any] = [
                    "kind": trigger.kind.rawValue, "value": trigger.value,
                    "debounceSeconds": trigger.debounceSeconds ?? 5,
                    "minIntervalSeconds": trigger.minIntervalSeconds ?? 60,
                ]
                if let keywords = trigger.keywords {
                    triggerRow["keywords"] = keywords
                    triggerRow["keywordMode"] = trigger.keywordMode ?? "any"
                }
                if let exclude = trigger.excludeKeywords, !exclude.isEmpty {
                    triggerRow["excludeKeywords"] = exclude
                }
                if let conditions = trigger.conditions, !conditions.isEmpty {
                    triggerRow["conditions"] = taskTriggerConditionRows(conditions)
                }
                if let skip = trigger.lastSkipReason {
                    triggerRow["lastSkipReason"] = skip
                }
                row["trigger"] = triggerRow
            }
            if let zone = t.timeZone, !zone.isEmpty {
                let resolved = TaskCalendar.resolvedTimeZone(zone)
                row["timeZone"] = resolved.identifier
                row["timeZoneValid"] = resolved.valid
            }
            if let dropped = AgentScheduler.shared.feedDropCounts[t.id], dropped > 0 {
                row["feedDropped"] = dropped
            }
            row["lastTriggeredAt"] = t.lastTriggeredAt.map { $0.timeIntervalSince1970 } ?? NSNull()
            if let deps = t.dependsOn, !deps.isEmpty {
                row["dependsOn"] = deps
                row["dependencyState"] = t.pendingSince != nil ? "waiting" : "idle"
                if let pendingSince = t.pendingSince {
                    row["pendingSince"] = pendingSince.timeIntervalSince1970
                }
            }
            let today = AgentScheduler.shared.spendToday(for: t.name)
            let month = AgentScheduler.shared.spend(for: t.name)
            row["todayTokens"] = today.totalTokens
            row["monthTokens"] = month.totalTokens
            row["monthRuns"] = month.runs
            row.merge(OffscreenProfileContext.payload(profileID: t.profileID,
                                                      containerID: t.containerID)) { _, new in new }
            if let preference = AppState.live?.aiPreference,
               let cost = TaskSpend.cost(rows: AgentScheduler.shared.spendRows,
                                         taskName: t.name,
                                         since: Date().addingTimeInterval(-30 * 86_400),
                                         prices: preference.modelPrices) {
                row["cost30d"] = cost
            }
            if let preference = AppState.live?.aiPreference,
               let forecast = AgentScheduler.shared.forecast(
                   for: t.name, prices: preference.modelPrices,
                   budget: t.dailyTokenBudget) {
                row.merge(Self.forecastDict(forecast)) { _, new in new }
            }
            return row
        }
        let format = ISO8601DateFormatter()
        let runs: [[String: Any]] = AgentScheduler.shared.runs.prefix(20).map { run in
            var row: [String: Any] = [
                "task": run.taskName,
                "firedAt": format.string(from: run.firedAt),
                "status": run.status,
                "attempts": run.attempts,
                "catchUp": run.catchUp == true,
            ]
            if let scheduled = run.scheduledFor { row["scheduledFor"] = format.string(from: scheduled) }
            if let prompt = run.prompt { row["prompt"] = String(prompt.prefix(600)) }
            if let output = run.output { row["output"] = String(output.prefix(1200)) }
            if let tokens = run.promptTokens { row["promptTokens"] = tokens }
            if let tokens = run.completionTokens { row["completionTokens"] = tokens }
            if let model = run.model { row["model"] = model }
            return row
        }
        return ["tasks": tasks, "runs": runs]
    }

    static func parseTaskTriggerConditions(_ raw: Any?) -> [TaskTriggerCondition]? {
        guard let rows = raw as? [[String: Any]] else { return nil }
        let parsed: [TaskTriggerCondition] = rows.map { row in
            let path = (Self.string(row, "path") ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let op = (Self.string(row, "op") ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let value = Self.string(row, "value")
            let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
            let cs = row["caseSensitive"] as? Bool
            let opValue = (op == "exists" || op == "notExists")
                ? nil : ((trimmed ?? "").isEmpty ? nil : trimmed)
            return TaskTriggerCondition(path: path, op: op, value: opValue,
                                        caseSensitive: cs == true ? true : nil)
        }
        return parsed.isEmpty ? nil : parsed
    }

    static func parseTaskExcludeKeywords(_ raw: Any?) -> [String]? {
        guard let rows = raw as? [String] else { return nil }
        let cleaned = rows.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return cleaned.isEmpty ? nil : cleaned
    }

    static func applyTaskConditionConfig(_ trigger: inout AgentScheduler.ScheduledTask.TaskTrigger,
                                         from row: [String: Any]) {
        if let conditions = parseTaskTriggerConditions(row["conditions"]) {
            trigger.conditions = conditions
        }
        if let exclude = parseTaskExcludeKeywords(row["excludeKeywords"]) {
            trigger.excludeKeywords = exclude
        }
    }

    static func taskTriggerConditionRows(_ conditions: [TaskTriggerCondition]?) -> [[String: Any]] {
        (conditions ?? []).map { rule -> [String: Any] in
            var item: [String: Any] = ["path": rule.path, "op": rule.op]
            if let value = rule.value { item["value"] = value }
            if let cs = rule.caseSensitive { item["caseSensitive"] = cs }
            return item
        }
    }

    static func taskConditionsTest(body: [String: Any]) -> [String: Any] {
        guard let name = Self.string(body, "name"), !name.isEmpty,
              let task = AgentScheduler.shared.tasks.first(where: {
                  $0.name.lowercased() == name.lowercased()
              }), let trigger = task.trigger else {
            return ["ok": false, "error": "no such task with trigger"]
        }
        let conditions = trigger.conditions ?? []
        if let feed = body["feed"] as? [String: Any] {
            let item = TaskConditionCore.FeedItemInput(
                title: Self.string(feed, "title") ?? "",
                link: Self.string(feed, "link"),
                summary: Self.string(feed, "summary"),
                author: Self.string(feed, "author"),
                publishedAt: Self.string(feed, "publishedAt"))
            let mode = EventTriggerCore.KeywordMode(rawValue: trigger.keywordMode ?? "any") ?? .any
            let result = TaskConditionCore.evaluateFeed(
                items: [item], keywords: trigger.keywords, keywordMode: mode,
                excludeKeywords: trigger.excludeKeywords, conditions: trigger.conditions)
            return ["ok": true, "matched": !result.kept.isEmpty,
                    "failures": result.reasons]
        }
        let payload = body["payload"]
        let evaluation: TaskConditionCore.Evaluation
        if let raw = payload as? String {
            evaluation = TaskConditionCore.evaluateWebhook(
                conditions: conditions, body: raw, contentType: "application/json")
        } else if let object = payload as? [String: Any] {
            evaluation = TaskConditionCore.evaluate(conditions: conditions, payload: object)
        } else if let array = payload as? [Any] {
            evaluation = TaskConditionCore.evaluate(conditions: conditions, payload: array)
        } else if payload == nil || payload is NSNull {
            evaluation = TaskConditionCore.evaluate(conditions: conditions, payload: [String: Any]())
        } else {
            return ["ok": false, "error": "payload must be an object or a JSON string"]
        }
        return ["ok": true, "matched": evaluation.matched, "failures": evaluation.failures]
    }

    static func taskConditionsSet(body: [String: Any]) -> [String: Any] {
        guard let name = Self.string(body, "name"), !name.isEmpty,
              let task = AgentScheduler.shared.tasks.first(where: {
                  $0.name.lowercased() == name.lowercased()
              }), var trigger = task.trigger else {
            return ["ok": false, "error": "no such task with trigger"]
        }
        if body["conditions"] != nil {
            trigger.conditions = parseTaskTriggerConditions(body["conditions"])
        }
        if body["excludeKeywords"] != nil {
            trigger.excludeKeywords = parseTaskExcludeKeywords(body["excludeKeywords"])
        }
        if let failure = TaskConditionCore.validate(
            conditions: trigger.conditions, exclude: trigger.excludeKeywords) {
            return ["ok": false, "error": failure.rawValue]
        }
        trigger.lastSkipReason = nil
        AgentScheduler.shared.setTrigger(trigger, for: task.id)
        return ["ok": true, "name": task.name,
                "conditions": taskTriggerConditionRows(trigger.conditions),
                "excludeKeywords": trigger.excludeKeywords ?? []]
    }

    static func createAgentTask(name: String, prompt: String, minutes: Int?, hour: Int?, minute: Int?, weekday: Int?, lastFiredAt: String?, retries: Int?, window: String?, jobTemplate: String? = nil, builtin: String? = nil, dailyTokenBudget: Int? = nil, contextPackIDs: [String]? = nil, trigger: [String: Any]? = nil,
                   timeZone: String? = nil, monthlyDay: Int? = nil,
                   onceAt: String? = nil, dependsOn: [String]? = nil) throws -> [String: Any] {
        // 多前驱依赖（v0.9.23 ④-2）：创建后校验并写入；失败把刚建的任务删掉。
        func applyDependencies(_ payload: inout [String: Any]) -> [String: Any]? {
            guard let dependsOn, !dependsOn.isEmpty else { return nil }
            let result = AgentScheduler.shared.setDependencies(from: name, to: dependsOn)
            if result.hasPrefix("Error:") {
                _ = AgentScheduler.shared.remove(named: name)
                payload = ["error": String(result.dropFirst("Error: ".count))]
                return payload
            }
            payload["dependsOn"] = AgentScheduler.shared.dependencies(of: name)
            return nil
        }
        // webhook 签名密钥显式传入时必须合法（v0.9.27 ④-1）；requireSignature 自动生成。
        if let trigger, (trigger["kind"] as? String) == "webhook",
           let rawSecret = trigger["signingSecret"] as? String,
           !rawSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           WebhookSignatureCore.normalizedSecret(rawSecret) == nil {
            return ["error": "invalid signingSecret (32-128 hex chars)"]
        }
        // 事件触发（v0.9.19 ④-1）：folder（目录路径）或 deeplink（触发名）。
        let parsedTrigger: AgentScheduler.ScheduledTask.TaskTrigger? = {
            guard let trigger,
                  let rawKind = trigger["kind"] as? String,
                  let kind = AgentScheduler.ScheduledTask.TaskTrigger.Kind(rawValue: rawKind) else {
                return nil
            }
            let rawValue = ((trigger["value"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if kind != .webhook, rawValue.isEmpty { return nil }
            var step = AgentScheduler.ScheduledTask.TaskTrigger(
                kind: kind, value: rawValue,
                debounceSeconds: trigger["debounceSeconds"] as? Int,
                minIntervalSeconds: trigger["minIntervalSeconds"] as? Int)
            // 订阅关键词（v0.9.21 ④-2）：只对 feed 有意义，别的类型静默忽略。
            if kind == .feed {
                let keywords = (trigger["keywords"] as? [String] ?? [])
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                step.keywords = keywords.isEmpty ? nil : keywords
                step.keywordMode = (trigger["keywordMode"] as? String) ?? "any"
            }
            if kind == .webhook {
                let supplied = (trigger["token"] as? String).flatMap {
                    WebhookTriggerCore.normalizedToken($0)
                }
                step.token = supplied ?? WebhookTriggerCore.newToken()
                if let raw = trigger["signingSecret"] as? String,
                   let normalized = WebhookSignatureCore.normalizedSecret(raw) {
                    step.signingSecret = normalized
                } else if (trigger["requireSignature"] as? Bool) == true
                            || (trigger["requireTimestamp"] as? Bool) == true {
                    step.signingSecret = WebhookSignatureCore.newSecret()
                }
                if (trigger["requireTimestamp"] as? Bool) == true {
                    step.requireTimestamp = true
                }
            }
            applyTaskConditionConfig(&step, from: trigger)
            return step
        }()
        func attachSigning(_ payload: inout [String: Any]) {
            guard let parsedTrigger, parsedTrigger.kind == .webhook,
                  let secret = parsedTrigger.signingSecret, !secret.isEmpty else { return }
            payload["signingRequired"] = true
            payload["signingSecret"] = secret
            payload["signingSecretHint"] = WebhookSignatureCore.secretHint(secret)
            payload["requireTimestamp"] = parsedTrigger.requireTimestamp == true
        }
        if let parsedTrigger,
           let failure = TaskConditionCore.validate(conditions: parsedTrigger.conditions,
                                                    exclude: parsedTrigger.excludeKeywords) {
            return ["error": failure.rawValue]
        }
        // 订阅源触发（v0.9.20 ④-1）：只接受已订阅的源，否则静默不触发。
        if let parsedTrigger, parsedTrigger.kind == .feed,
           FeedStore.shared.feed(url: parsedTrigger.value) == nil {
            return ["error": "feed trigger needs a subscribed feed — subscribe to it first"]
        }
        let recurrence: AgentScheduler.ScheduledTask.Recurrence
        if let onceAt, !onceAt.isEmpty {
            // 一次性（v0.9.23 ④-1）：ISO-8601 时刻。
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            guard let at = formatter.date(from: onceAt) ?? ISO8601DateFormatter().date(from: onceAt) else {
                return ["error": "onceAt must be ISO-8601"]
            }
            recurrence = .once(at: at)
        } else if let monthlyDay, let hour, let minute {
            // 每月（v0.9.23 ④-1）：day 1–28（避开月末歧义）。
            guard (1...28).contains(monthlyDay) else {
                return ["error": "monthlyDay must be 1–28"]
            }
            recurrence = .monthly(day: monthlyDay, hour: hour, minute: minute)
        } else if let minutes {
            recurrence = .everyMinutes(minutes)
        } else if let hour, let minute, let weekday {
            recurrence = .weekly(weekday: weekday, hour: hour, minute: minute)
        } else if let hour, let minute {
            recurrence = .daily(hour: hour, minute: minute)
        } else {
            return ["error": "need minutes, hour+minute (weekly adds weekday; monthly adds monthlyDay), or onceAt"]
        }
        // E2E 回填：把 lastFiredAt 锚到过去，验证补跑判定（正常调用不传）。
        var seededLastFired: Date?
        if let lastFiredAt, !lastFiredAt.isEmpty {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            seededLastFired = formatter.date(from: lastFiredAt)
                ?? ISO8601DateFormatter().date(from: lastFiredAt)
            guard seededLastFired != nil else {
                return ["error": "lastFiredAt must be ISO-8601"]
            }
        }
        if let jobTemplate {
            guard JobTemplateStore.shared.template(named: jobTemplate) != nil else {
                return ["error": "unknown jobTemplate: \(jobTemplate)"]
            }
            let targetID = resolveSession(window)?.registryID
            guard let task = AgentScheduler.shared.addTemplate(
                name: name, templateName: jobTemplate, recurrence: recurrence) else {
                return ["error": "invalid name"]
            }
            if let timeZone { AgentScheduler.shared.setTimeZone(timeZone, for: task.id) }
            if let targetID { AgentScheduler.shared.setTarget(targetID, for: task.id) }
            if let retries { AgentScheduler.shared.setRetryLimit(retries, for: task.id) }
            if let parsedTrigger { AgentScheduler.shared.setTrigger(parsedTrigger, for: task.id) }
            var payload: [String: Any] = ["ok": true, "name": name,
                                          "jobTemplate": jobTemplate]
            if let targetID { payload["target"] = targetID.uuidString }
            attachSigning(&payload)
            if let failure = applyDependencies(&payload) { return failure }
            return payload
        }
        if let builtin {
            // 内置流水线任务（v0.7.24 起；v0.7.25 泛化）：weeklyReport | dailyBrief。
            guard ["weeklyReport", "dailyBrief"].contains(builtin) else {
                return ["error": "unknown builtin: \(builtin)"]
            }
            let targetID = resolveSession(window)?.registryID
            guard AgentScheduler.shared.addBuiltin(
                name: name, recurrence: recurrence, kind: builtin,
                targetSessionID: targetID) != nil else {
                return ["error": "invalid name"]
            }
            if let task = AgentScheduler.shared.tasks.first(where: { $0.name == name }) {
                if let parsedTrigger {
                    AgentScheduler.shared.setTrigger(parsedTrigger, for: task.id)
                }
                if let timeZone { AgentScheduler.shared.setTimeZone(timeZone, for: task.id) }
            }
            var payload: [String: Any] = ["ok": true, "name": name, "builtin": builtin]
            if let targetID { payload["target"] = targetID.uuidString }
            attachSigning(&payload)
            if let failure = applyDependencies(&payload) { return failure }
            return payload
        }
        // 多窗口联动：window = 调度器注册 id（见 GET /agent/windows）；缺省 =
        // 跟随最新注册的活会话。
        let targetID = resolveSession(window)?.registryID
        guard let task = AgentScheduler.shared.add(
            name: name, prompt: prompt, recurrence: recurrence,
            targetSessionID: targetID, lastFiredAt: seededLastFired,
            retryLimit: retries) else {
            return ["error": "invalid name or prompt"]
        }
        if let timeZone { AgentScheduler.shared.setTimeZone(timeZone, for: task.id) }
        if let dailyTokenBudget {
            AgentScheduler.shared.setDailyTokenBudget(dailyTokenBudget, for: task.id)
        }
        if let contextPackIDs {
            AgentScheduler.shared.setContextPacks(
                contextPackIDs.compactMap { UUID(uuidString: $0) }, for: task.id)
        }
        if let parsedTrigger { AgentScheduler.shared.setTrigger(parsedTrigger, for: task.id) }
        var payload: [String: Any] = ["ok": true, "name": name]
        if let targetID { payload["target"] = targetID.uuidString }
        attachSigning(&payload)
        if let failure = applyDependencies(&payload) { return failure }
        return payload
    }

    static func removeAgentTask(name: String) throws -> [String: Any] {
        guard AgentScheduler.shared.remove(named: name) else {
            return ["error": "no such task"]
        }
        return ["ok": true]
    }

    static func fireAgentTask(name: String) throws -> [String: Any] {
        guard AgentScheduler.shared.fireNow(named: name) else {
            return ["error": "no such task"]
        }
        return ["ok": true]
    }

    // MARK: Media

    /// Sniffed/on-page media resources of a tab (listPageVideos' data).
    static func detectedMedia(index: Int?) throws -> [String: Any] {
        guard let tab = shared.resolveIndex(index) else { return ["error": "no such tab"] }
        return ["media": tab.browser.detectedMedia.map { m -> [String: Any] in
            ["url": m.url, "kind": m.kind, "mime": m.mime, "source": m.source]
        }]
    }

    /// Kicks off a MediaExporter download WITHOUT blocking the caller —
    /// results land in ~/Downloads and the downloads flow. MCP clients must
    /// not hang for 30-minute HLS exports.
    static func mediaVariants(url: String, referer: String?) async throws -> [String: Any] {
        guard let sourceURL = URL(string: url), !url.isEmpty else { return ["error": "bad url"] }
        let ref = referer.flatMap { URL(string: $0) }
        let variants = try await MediaExporter.listVariants(url: sourceURL, referer: ref, userAgent: nil)
        return ["variants": variants]
    }

    /// `directory` / `connections`（v0.8.77 批 3）：落点目录与每路分片并发——自动化
    /// 把测试片下到隔离目录里，不写进用户真实的"下载"文件夹。
    static func downloadMedia(url: String, referer: String?, fileNameHint: String?, maxBandwidth: Int?,
                                      directory: String? = nil, connections: Int? = nil,
                                      method: DownloadRouting.EnginePreference? = nil) throws -> [String: Any] {
        guard !url.isEmpty, let sourceURL = URL(string: url) else {
            return ["error": "missing or invalid url"]
        }
        let refererURL = referer.flatMap { URL(string: $0) }
        let trimmedDirectory = directory?.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseDirectory = (trimmedDirectory?.isEmpty == false) ? trimmedDirectory : nil
        // 站点规则（v0.8.79）：显式参数 > 适配器规则；实测画像跳过测速——与智能体工具同一套。
        let site = DPPAdapterStore.shared.downloadRules(for: refererURL ?? sourceURL)
        // 走 MediaExportStore（与 agent 工具同路径）：面板可见、/media/exports
        // 可查完成回执（verified 分辨率/音轨 + 源变体清单）。此前裸调
        // MediaExporter.download，回执只进日志、任务在任何列表里都不存在。
        let id = MediaExportStore.shared.start(
                url: sourceURL, referer: refererURL, userAgent: nil,
                fileNameHint: fileNameHint, folderName: nil, baseDirectory: baseDirectory,
                maxBandwidth: maxBandwidth, notify: false,
                connections: connections ?? site?.rules.connections,
                cachedSpeed: site?.rules.cachedEvidence(),
                method: method ?? site?.rules.enginePreference,
                completion: { outcome in
                    guard case .finished(let result) = outcome,
                          let evidence = result.speedEvidence,
                          let adapter = site?.adapter else { return }
                    DPPAdapterStore.shared.recordMeasured(adapterName: adapter.name, evidence: evidence)
                })
        Log.agent.info("media download started: \(url, privacy: .public) job=\(id.uuidString, privacy: .public)")
        var response: [String: Any] = ["ok": true, "started": url, "id": id.uuidString]
        if let site {
            response["siteRule"] = site.adapter.name
            if let engine = site.rules.enginePreference { response["method"] = engine.rawValue }
            if let measured = site.rules.measured { response["measuredSamples"] = measured.samples }
        }
        return response
    }

    static func batchDownload(urls: [String]) throws -> [String: Any] {
        guard let store = DownloadStore.live else { return ["error": "store not ready"] }
        var started = 0
        for url in urls {
            guard !url.isEmpty, let sourceURL = URL(string: url) else { continue }
            let filename = sourceURL.lastPathComponent.isEmpty ? "download" : sourceURL.lastPathComponent
            store.startURLSessionDownload(sourceURL: sourceURL, filename: filename)
            started += 1
        }
        return ["ok": true, "started": started]
    }

    static func startDownload(url: String) throws -> [String: Any] {
        guard let store = DownloadStore.live, !url.isEmpty,
              let sourceURL = URL(string: url) else { return ["error": "bad url"] }
        let filename = sourceURL.lastPathComponent.isEmpty ? "download" : sourceURL.lastPathComponent
        store.startURLSessionDownload(sourceURL: sourceURL, filename: filename)
        return ["ok": true]
    }


    func setActiveProfile(name: String) throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        guard let tm = try tabManager else { return ["error": "no tab manager"] }
        if name.isEmpty || name.lowercased() == "default" {
            tm.profileDataStore = nil
            tm.profileID = nil
            app.applyProfile(nil)
            return ["ok": true, "profile": "default"]
        }
        guard let profile = ProfileStore.shared.profile(named: name) else {
            return ["error": "no such profile"]
        }
        tm.profileDataStore = ProfileStore.shared.dataStore(for: profile.id)
        // v0.9.3 件 3-1：离屏任务从窗口捕获档案，桥切档必须与 UI 切档一样
        // 同步 profileID（此前只换了 data store，捕获会拿到旧值/nil）。
        tm.profileID = profile.id
        app.applyProfile(profile.id)
        return ["ok": true, "profile": profile.name]
    }

    // MARK: Profiles (0.2.9)

    static func profiles() throws -> [String: Any] {
        let store = ProfileStore.shared
        return ["profiles": store.profiles.map { p -> [String: Any] in
            ["id": p.id.uuidString, "name": p.name, "color": p.colorName]
        }]
    }

    static func addProfile(name: String) throws -> [String: Any] {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ["error": "missing name"] }
        let profile = ProfileStore.shared.addProfile(name: trimmed)
        return ["ok": true, "id": profile.id.uuidString, "name": profile.name]
    }

    static func removeProfile(name: String) throws -> [String: Any] {
        guard let profile = ProfileStore.shared.profile(named: name) else {
            return ["error": "no such profile"]
        }
        ProfileStore.shared.removeProfile(id: profile.id)
        return ["ok": true]
    }

    // MARK: Page watches

    static func watchDigest() -> [String: Any] {
        let store = PageWatchStore.shared
        let summary = PageWatchDigest.make(watches: store.watches)
        return ["text": summary.text,
                "changed": summary.changed,
                "errors": summary.errors,
                "alerts": summary.alerts,
                "digestEnabled": store.digestEnabled,
                "digestHour": store.digestHour,
                "lastDigestDay": AppPrefs.defaults.string(
                    forKey: "pageWatch.digest.lastDay") ?? ""]
    }

    static func listWatches() throws -> [String: Any] {        let store = PageWatchStore.shared
        let iso = ISO8601DateFormatter()
        return ["watches": store.watches.map { w -> [String: Any] in
            var row: [String: Any] = [
                "name": w.name, "url": w.url, "selector": w.selector ?? "",
                "minutes": w.intervalMinutes, "enabled": w.isEnabled,
                "changeCount": w.changeCount, "lastError": w.lastError ?? "",
                "aiAnalysis": w.wantsAIAnalysis, "lastAnalysis": w.lastAnalysis ?? "",
                "dppEvents": w.dppEventsEnabled == true,
            ]
            row.merge(OffscreenProfileContext.payload(profileID: w.profileID,
                                                      containerID: w.containerID)) { _, new in new }
            if let numericSelector = w.numericSelector {
                row["numericSelector"] = numericSelector
                row["valueCount"] = w.valueHistory?.count ?? 0
                if let latest = w.latestValue { row["latestValue"] = latest }
                if let above = w.alertAbove { row["alertAbove"] = above }
                if let below = w.alertBelow { row["alertBelow"] = below }
                if let alert = w.lastAlert { row["lastAlert"] = alert }
                if let at = w.lastAlertAt { row["lastAlertAt"] = iso.string(from: at) }
            }
            if let action = w.action {
                row["actionKind"] = action.kind.rawValue
                row["actionValue"] = String(action.value.prefix(500))
                row["actionMode"] = action.mode.rawValue
                if let at = w.lastActionAt { row["lastActionAt"] = iso.string(from: at) }
                if let count = w.actionCount { row["actionCount"] = count }
                if let result = w.lastActionResult { row["lastActionResult"] = result }
            }
            return row
        }]
    }

    /// 变更历史（v0.9.1 件 5）：单 watch 的最近 12 条增删摘要。
    /// `GET /watches` 保持轻量，不把历史塞进每一行。
    static func watchHistory(name: String) -> [String: Any] {
        guard !name.isEmpty, let watch = PageWatchStore.shared.find(named: name) else {
            return ["error": "no such watch"]
        }
        let iso = ISO8601DateFormatter()
        let rows = (watch.history ?? []).reversed().map { record -> [String: Any] in
            var row: [String: Any] = [
                "at": iso.string(from: record.at),
                "addedLines": record.addedLines,
                "removedLines": record.removedLines,
                "addedChars": record.addedChars,
                "removedChars": record.removedChars,
                "excerpt": record.excerpt,
            ]
            if let value = record.value { row["value"] = value }
            return row
        }
        return ["name": watch.name,
                "url": watch.url,
                "changeCount": watch.changeCount,
                "history": Array(rows)]
    }

    static func addWatch(name: String, url: String, selector: String?, minutes: Int, aiAnalysis: Bool?,
                                 numericSelector: String? = nil, alertAbove: Double? = nil,
                                 alertBelow: Double? = nil,
                                 actionKind: String? = nil, actionValue: String? = nil,
                                 actionMode: String? = nil,
                                 dppEventsEnabled: Bool = false) throws -> [String: Any] {
        var action: PageWatchAction?
        if let actionKind, !actionKind.isEmpty {
            guard let kind = PageWatchAction.Kind(rawValue: actionKind) else {
                return ["error": "actionKind must be prompt|jobTemplate|workflow"]
            }
            let value = (actionValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { return ["error": "actionValue required with actionKind"] }
            let mode = PageWatchAction.Mode(rawValue: actionMode ?? "suggest") ?? .suggest
            action = PageWatchAction(kind: kind, value: value, mode: mode)
        }
        guard PageWatchStore.shared.add(name: name, url: url, selector: selector, minutes: minutes,
                                        aiAnalysis: aiAnalysis ?? false,
                                        numericSelector: numericSelector,
                                        alertAbove: alertAbove,
                                        alertBelow: alertBelow,
                                        action: action,
                                        dppEventsEnabled: dppEventsEnabled) != nil else {
            return ["error": "invalid name/url"]
        }
        return ["ok": true, "name": name]
    }

    static func removeWatch(name: String) throws -> [String: Any] {
        guard PageWatchStore.shared.remove(named: name) else { return ["error": "no such watch"] }
        return ["ok": true]
    }

    static func setWatchEnabled(name: String, enabled: Bool?) throws -> [String: Any] {
        guard let watch = PageWatchStore.shared.find(named: name) else { return ["error": "no such watch"] }
        PageWatchStore.shared.setEnabled(enabled ?? !watch.isEnabled, for: name)
        return ["ok": true, "enabled": enabled ?? !watch.isEnabled]
    }

    /// Forces a watch check now (async — loads the page offscreen).
    static func checkWatch(name: String) async throws -> [String: Any] {
        guard PageWatchStore.shared.find(named: name) != nil else {
            return ["error": "no such watch"]
        }
        let changed = await PageWatchStore.shared.check(named: name)
        var result: [String: Any] = ["ok": true, "name": name, "changed": changed]
        if let updated = PageWatchStore.shared.find(named: name) {
            if let latest = updated.latestValue { result["latestValue"] = latest }
            if let alert = updated.lastAlert { result["lastAlert"] = alert }
            if let err = updated.lastError { result["lastError"] = err }
            // 诊断/回归：抓到的归一化文本头（不含全量，避免桥输出过大）。
            if let text = updated.previousText {
                result["textLength"] = text.count
                result["preview"] = String(text.prefix(200))
            }
        }
        return result
    }

    // MARK: Memory + skills management (0.1.15)

    static func searchMemory(query: String) throws -> [String: Any] {
        let results = AgentMemoryStore.shared.searchFacts(query: query)
        return ["results": results.map { f -> [String: Any] in
            ["id": f.id.uuidString, "content": f.content, "category": f.category,
             "pinned": f.pinned, "scope": f.scope, "updatedAt": ISO.string(from: f.updatedAt)]
        }]
    }

    /// 端上句向量探针（0.7.1 阶段二链路验证）：单条文本 → 维度/范数/耗时。
    static func embedProbe(text: String) async -> [String: Any] {
        guard BGEEmbedder.isAvailable else { return ["available": false] }
        guard !text.isEmpty else { return ["available": true, "error": "missing text"] }
        let start = Date()
        let vector = await Task.detached(priority: .userInitiated) {
            BGEEmbedder.embed(text)
        }.value
        let ms = Date().timeIntervalSince(start) * 1000
        guard let vector else { return ["available": true, "embedded": false] }
        return ["available": true, "dim": vector.count, "ms": ms,
                "head": Array(vector.prefix(4))]
    }

    /// 向量检索回归（应用内 30×15 验收集跑法）：body 带
    /// `facts: [{content, category}]` 与 `queries: [{q, expect}]`，
    /// 返回逐查询的 top-5 位次与汇总命中率——与 tools/vector-spike 的
    /// 离线探针同一套对照集、同一决策语义（rankWithVectors）。
    static func retrievalEval(body: [String: Any]) async -> [String: Any] {
        guard BGEEmbedder.isAvailable else { return ["available": false] }
        let factBody = body["facts"] as? [[String: Any]] ?? []
        let queryBody = body["queries"] as? [[String: Any]] ?? []
        guard !factBody.isEmpty, !queryBody.isEmpty else {
            return ["available": true, "error": "missing facts/queries"]
        }
        let memFacts = factBody.map {
            MemoryFact(content: $0["content"] as? String ?? "",
                       category: $0["category"] as? String ?? "fact")
        }
        let evalQueries: [(String, Int)] = queryBody.compactMap {
            guard let q = $0["q"] as? String else { return nil }
            return (q, $0["expect"] as? Int ?? 0)
        }
        let indexByID = Dictionary(uniqueKeysWithValues:
            memFacts.enumerated().map { ($1.id, $0) })
        let vectors = await Task.detached(priority: .userInitiated) {
            var result: [UUID: [Double]] = [:]
            for fact in memFacts {
                if let v = BGEEmbedder.embedFact(fact.content) {
                    result[fact.id] = v
                }
            }
            return result
        }.value
        var results: [[String: Any]] = []
        var top1 = 0, top3 = 0
        for (q, expect) in evalQueries {
            let queryVector = await Task.detached(priority: .userInitiated) {
                BGEEmbedder.embedQuery(q)
            }.value
            let ranked = MemoryRetrieval.rankWithVectors(
                facts: memFacts, query: q, queryVector: queryVector, vectorsByFactID: vectors)
            let order = ranked.compactMap { indexByID[$0.id] }
            let pos = order.firstIndex(of: expect).map { $0 + 1 } ?? -1
            if pos == 1 { top1 += 1 }
            if pos >= 1 && pos <= 3 { top3 += 1 }
            results.append(["q": q, "expect": expect, "rank": pos,
                            "top5": Array(order.prefix(5))])
        }
        return ["available": true, "total": evalQueries.count, "top1": top1,
                "top3": top3, "results": results]
    }

    static func exportMemory() throws -> [String: Any] {
        let json = AgentMemoryStore.shared.exportJSON()
        let path = AutomationOutput.path("desire-memory-export.json")
        try json.write(to: URL(fileURLWithPath: path), atomically: true, encoding: .utf8)
        return ["path": path, "bytes": json.count, "format": "json", "schema": MemoryPortableCore.schema]
    }

    /// v0.9.53 A-24：inline JSON 备份（不写文件；供桥自检/迁移）。
    static func exportMemoryInline() -> [String: Any] {
        let json = AgentMemoryStore.shared.exportJSON()
        let count = ((try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any])?["count"] as? Int ?? 0
        return ["ok": true, "format": "json", "schema": MemoryPortableCore.schema,
                "json": json, "bytes": json.utf8.count, "count": count]
    }

    static func decayMemory(olderThanDays days: Int) throws -> [String: Any] {
        let removed = AgentMemoryStore.shared.decayOldFacts(olderThanDays: days)
        return ["ok": true, "removed": removed]
    }

    static func memorySnapshot() -> [String: Any] {
        let store = AgentMemoryStore.shared
        let profiles = ProfileStore.shared
        let conversations = AppState.live?.conversationStore
        return [
            "profile": [
                "name": store.profileSnapshot.name, "language": store.profileSnapshot.language,
                "style": store.profileSnapshot.style, "customInstructions": store.profileSnapshot.customInstructions,
            ],
            "facts": store.factsSnapshot.map { f -> [String: Any] in
                let origin = MemoryProvenanceCore.deriveOrigin(explicit: f.origin, source: f.source)
                let profileName = profiles.profile(for: f.profileID)?.name ?? "Default"
                var row: [String: Any] = [
                    "id": f.id.uuidString, "content": f.content, "category": f.category,
                    "pinned": f.pinned, "scope": f.scope,
                    "profileID": f.profileID?.uuidString ?? "",
                    "profileName": profileName,
                    "source": f.source ?? "",
                    "origin": origin.rawValue,
                    "sourceConversationID": f.sourceConversationID?.uuidString ?? "",
                    "updatedAt": ISO.string(from: f.updatedAt),
                ]
                if let cid = f.sourceConversationID,
                   let conversation = conversations?.conversation(for: cid) {
                    row["sourceConversationTitle"] = conversation.title
                }
                return row
            },
            "summaryRefs": store.archive.summaries.map { summary -> [String: Any] in
                let profileName = profiles.profile(for: summary.profileID)?.name ?? "Default"
                let title = conversations?.conversation(for: summary.conversationId)?.title ?? ""
                return [
                    "id": summary.id.uuidString,
                    "conversationID": summary.conversationId.uuidString,
                    "profileID": summary.profileID?.uuidString ?? "",
                    "profileName": profileName,
                    "title": title,
                    "createdAt": ISO.string(from: summary.createdAt),
                ]
            },
            "summaries": store.summariesCount,
        ]
    }

    static func addMemoryFact(content: String, category: String, scope: String,
                              profileID: UUID? = nil, origin: String? = nil,
                              source: String? = nil,
                              sourceConversationID: UUID? = nil) throws -> [String: Any] {
        guard !content.isEmpty else { return ["error": "missing content"] }
        let resolvedOrigin = origin ?? "user"
        guard MemoryProvenanceCore.parseOrigin(resolvedOrigin) != nil else {
            return ["ok": false, "code": "invalid-origin", "error": "invalid origin"]
        }
        let resolved = MemoryWriteCore.resolveProfileID(
            requested: profileID, session: nil,
            active: ProfileStore.shared.activeProfileID)
        let normalizedScope = MemoryProvenanceCore.normalizedScope(scope) ?? "global"
        AgentMemoryStore.shared.addFact(
            content: content, category: category, scope: normalizedScope,
            source: source, profileID: resolved, origin: resolvedOrigin,
            sourceConversationID: sourceConversationID)
        return ["ok": true, "profileID": resolved?.uuidString ?? "",
                "origin": MemoryProvenanceCore.deriveOrigin(explicit: resolvedOrigin, source: source).rawValue,
                "scope": normalizedScope]
    }

    static func setMemoryFactScope(id: String, scope: String) -> [String: Any] {
        guard let uuid = UUID(uuidString: id) else {
            return ["ok": false, "code": "fact-not-found", "error": "invalid id"]
        }
        switch AgentMemoryStore.shared.setFactScope(uuid, to: scope) {
        case .failure(let error):
            let message: String
            switch error {
            case .invalidScope: message = "invalid scope"
            case .unchanged: message = "scope unchanged"
            case .factMissing: message = "fact not found"
            }
            return ["ok": false, "code": error.rawValue, "error": message]
        case .success(let value):
            return ["ok": true, "id": uuid.uuidString, "scope": value]
        }
    }

    /// 站点记忆遗忘：先预览计数，confirm=true 才删；global 永不参与。
    static func forgetMemorySite(host: String, confirm: Bool) -> [String: Any] {
        let facts = AgentMemoryStore.shared.factsSnapshot.map {
            MemoryWriteCore.FactRef(id: $0.id, scope: $0.scope,
                                    content: $0.content)
        }
        let plan = MemoryWriteCore.forgetPlan(facts: facts, host: host)
        if confirm {
            for id in plan.matchedIDs {
                AgentMemoryStore.shared.removeFact(id)
            }
        }
        return ["ok": true, "host": host, "confirmed": confirm,
                "matched": plan.matchedCount, "global": plan.globalCount,
                "samples": plan.samples]
    }

    /// 评估集导出（v0.7.22）：👍 回合 → JSONL（复用 AgentTrace 派生）。
    static func evalExport(path: String?) throws -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        let directory = path.flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
        do {
            let result = try EvalExporter.export(conversationStore: app.conversationStore,
                                                 price: app.aiPreference.usagePrice(for:),
                                                 to: directory)
            return ["ok": true, "path": result.url.path, "turns": result.count]
        } catch {
            return ["error": "export failed: \(error.localizedDescription)"]
        }
    }

    /// 已有评估集导出（新→旧）。
    static func evalExportsList() throws -> [String: Any] {
        let exports = EvalExporter.listExports().map { entry in
            ["name": entry.url.lastPathComponent,
             "path": entry.url.path,
             "size": entry.size,
             "modified": entry.modified.timeIntervalSince1970] as [String: Any]
        }
        return ["ok": true, "exports": exports]
    }

    static func evalExportDelete(path: String) throws -> [String: Any] {
        guard path.hasSuffix(".jsonl"),
              URL(fileURLWithPath: path).lastPathComponent.hasPrefix("eval-thumbsup-") else {
            return ["error": "仅允许删除 eval-thumbsup-*.jsonl"]
        }
        EvalExporter.delete(URL(fileURLWithPath: path))
        return ["ok": true]
    }

    /// 登记为 agent-eval fixtures（v0.7.27）：JSONL → 脱敏 JSON。
    static func evalFixtureRegister(path: String?) throws -> [String: Any] {
        guard let path, !path.isEmpty else { return ["error": "missing path"] }
        do {
            let result = try EvalExporter.registerAsFixture(from: URL(fileURLWithPath: path))
            return ["ok": true, "path": result.url.path, "count": result.count]
        } catch {
            return ["error": "register failed: \(error.localizedDescription)"]
        }
    }

    /// 已有 fixtures（新→旧）。
    static func evalFixturesList() throws -> [String: Any] {
        let fixtures = EvalExporter.listFixtures().map { entry in
            ["name": entry.url.lastPathComponent,
             "path": entry.url.path,
             "count": entry.count,
             "modified": entry.modified.timeIntervalSince1970] as [String: Any]
        }
        return ["ok": true, "fixtures": fixtures,
                "directory": EvalExporter.fixturesDirectory.path]
    }

    static func evalFixtureDelete(path: String) throws -> [String: Any] {
        let url = URL(fileURLWithPath: path)
        guard url.lastPathComponent.hasPrefix("fixtures-"), url.pathExtension == "json" else {
            return ["error": "仅允许删除 fixtures-*.json"]
        }
        EvalExporter.deleteFixture(url)
        return ["ok": true]
    }

    /// 统一备份（v0.7.28）：path 是文件（.json）或目录（自动取默认文件名）。
    static func backupExport(body: [String: Any]) throws -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["error": "missing path"]
        }
        let url = URL(fileURLWithPath: path)
        let passphrase = Self.string(body, "passphrase")
        do {
            let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            let result: (url: URL, counts: [String: Int])
            if isDirectory || !path.hasSuffix(".json") {
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                result = try BackupService.export(toDirectory: url, passphrase: passphrase)
            } else {
                result = try BackupService.export(to: url, passphrase: passphrase)
            }
            return ["ok": true, "path": result.url.path, "counts": result.counts]
        } catch {
            return ["error": "export failed: \(error.localizedDescription)"]
        }
    }

    static func backupImport(body: [String: Any]) throws -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["error": "missing path"]
        }
        let mode = BackupService.Mode(rawValue: Self.string(body, "mode") ?? "merge") ?? .merge
        let domains: Set<BackupArchive.Domain>? = (body["domains"] as? [String]).map { raw in
            Set(raw.compactMap(BackupArchive.Domain.init(rawValue:)))
        }
        do {
            let applied = try BackupService.importArchive(from: URL(fileURLWithPath: path),
                                                          mode: mode,
                                                          domains: domains,
                                                          passphrase: Self.string(body, "passphrase"))
            return ["ok": true, "mode": mode.rawValue, "applied": applied]
        } catch {
            return ["error": "import failed: \(error.localizedDescription)"]
        }
    }

    // MARK: - Workflow recorder/replay（v0.7.29）

    static func workflowStart() throws -> [String: Any] {
        guard let tm = try shared.tabManager, let tab = tm.selectedTab else {
            return ["error": "no active tab"]
        }
        let url = tab.browser.webView.url?.absoluteString ?? tab.urlString
        guard WorkflowLogic.host(of: url) != nil else {
            return ["error": "the active tab has no site"]
        }
        WorkflowStore.shared.startRecording(url: url)
        tab.browser.webView.evaluateJavaScript("window.__desireWorkflowRecording = true",
                                               completionHandler: nil)
        return ["ok": true, "host": WorkflowStore.shared.recordingHost ?? ""]
    }

    static func workflowStop(name: String) throws -> [String: Any] {
        guard let tm = try shared.tabManager, let tab = tm.selectedTab else {
            return ["error": "no active tab"]
        }
        tab.browser.webView.evaluateJavaScript("window.__desireWorkflowRecording = false",
                                               completionHandler: nil)
        guard let workflow = WorkflowStore.shared.stopRecording(name: name) else {
            return ["error": "nothing recorded"]
        }
        return workflowSummary(workflow)
    }

    static func workflowOffer(body: [String: Any]) throws -> [String: Any] {
        let workflows = WorkflowStore.shared.workflows
        var workflow: Workflow?
        if let raw = Self.string(body, "id"), let id = UUID(uuidString: raw) {
            workflow = workflows.first { $0.id == id }
        } else if let name = Self.string(body, "name"), !name.isEmpty {
            workflow = workflows.first { $0.name == name }
        }
        guard let workflow else { return ["error": "workflow not found"] }
        let offer = body["offer"] as? Bool ?? true
        WorkflowStore.shared.setOfferOnVisit(workflow.id, offer)
        return ["ok": true, "id": workflow.id.uuidString, "offer": offer]
    }

    static func resolveWorkflow(_ body: [String: Any]) -> Workflow? {
        let workflows = WorkflowStore.shared.workflows
        if let raw = Self.string(body, "id"), let id = UUID(uuidString: raw) {
            return workflows.first { $0.id == id }
        }
        if let name = Self.string(body, "name"), !name.isEmpty {
            return workflows.first { $0.name == name }
        }
        return nil
    }

    static func workflowSchedules() -> [String: Any] {
        let formatter = ISO8601DateFormatter()
        let rows: [[String: Any]] = AgentScheduler.shared.tasks.compactMap { task in
            guard let builtin = task.builtin,
                  let workflowID = AgentScheduler.workflowID(in: builtin) else { return nil }
            var row: [String: Any] = [
                "workflowID": workflowID.uuidString,
                "taskID": task.id.uuidString,
                "name": task.name,
                "recurrence": task.recurrenceText,
                "schedule": workflowScheduleSpecJSON(task.recurrence),
                "hasTrigger": task.trigger != nil,
                "enabled": task.isEnabled,
            ]
            if let last = task.lastFiredAt { row["lastFiredAt"] = formatter.string(from: last) }
            if let result = task.lastResult { row["lastResult"] = result }
            if let inputs = task.workflowInputs { row["inputs"] = inputs }
            if let workflow = WorkflowStore.shared.workflows.first(where: { $0.id == workflowID }) {
                let preflight = WorkflowScheduleInputCore.preflight(
                    workflow: workflow, savedSignature: task.workflowInputSignature,
                    savedInputs: task.workflowInputs)
                row["ready"] = preflight.ready
                if let failure = preflight.failure { row["reason"] = failure.code }
            } else {
                row["ready"] = false
                row["reason"] = "workflow-not-found"
            }
            return row
        }
        return ["schedules": rows]
    }

    static func workflowAddTemplate(body: [String: Any]) -> [String: Any] {
        guard let templateID = Self.string(body, "template"),
              let template = WorkflowTemplates.all.first(where: { $0.id == templateID }) else {
            return ["error": "unknown template (use \(WorkflowTemplates.all.map(\.id).joined(separator: "|")))"]
        }
        let url = Self.string(body, "url")
            ?? TabSessionCoordinator.shared.activeTabManager?.selectedTab?
                .browser.webView.url?.absoluteString
            ?? ""
        guard let workflow = WorkflowStore.shared.addTemplate(template, url: url) else {
            return ["error": "no page URL — pass url or open a page"]
        }
        return ["ok": true, "workflow": workflowSummary(workflow)]
    }

    static func workflowScheduleSpecJSON(_ recurrence: AgentScheduler.ScheduledTask.Recurrence) -> [String: Any] {
        switch recurrence {
        case .everyMinutes(let n):
            return ["kind": "everyMinutes", "everyMinutes": n]
        case .daily(let h, let m):
            return ["kind": "daily", "hour": h, "minute": m]
        case .weekly(let w, let h, let m):
            return ["kind": "weekly", "weekday": w, "hour": h, "minute": m]
        case .monthly(let d, let h, let m):
            return ["kind": "monthly", "day": d, "hour": h, "minute": m]
        case .once(let at):
            return ["kind": "once", "at": ISO8601DateFormatter().string(from: at)]
        }
    }

    static func workflowSchedule(body: [String: Any]) -> [String: Any] {
        guard let workflow = resolveWorkflow(body) else {
            return ["error": "workflow not found"]
        }
        guard !workflow.steps.contains(where: { $0.sensitive }) else {
            return ["error": "workflow has sensitive steps; scheduled runs can't fill values"]
        }
        if let inputError = WorkflowInputsCore.preflightFailure(inputs: workflow.inputs) {
            return ["error": inputError]
        }
        var scheduleInputs: [String: String]? = nil
        if let rawInputs = body["inputs"] as? [String: Any] {
            var parsed: [String: String] = [:]
            for (key, value) in rawInputs {
                if let text = value as? String { parsed[key] = text }
                else if let number = value as? NSNumber { parsed[key] = number.stringValue }
            }
            scheduleInputs = parsed
        }
        if let scheduleInputs {
            switch WorkflowScheduleInputCore.normalizedOverrides(workflow, overrides: scheduleInputs) {
            case .failure(let failure):
                return ["ok": false, "code": failure.code, "error": "Error: \(failure.message)"]
            case .success: break
            }
        }
        let recurrence: AgentScheduler.ScheduledTask.Recurrence
        if let spec = body["schedule"] as? [String: Any] {
            let kind = (spec["kind"] as? String) ?? ""
            switch kind {
            case "everyMinutes":
                let n = (spec["everyMinutes"] as? Int) ?? Int(Self.string(spec, "everyMinutes") ?? "") ?? -1
                recurrence = .everyMinutes(n)
            case "daily":
                recurrence = .daily(hour: (spec["hour"] as? Int) ?? -1,
                                    minute: (spec["minute"] as? Int) ?? -1)
            case "weekly":
                recurrence = .weekly(weekday: (spec["weekday"] as? Int) ?? -1,
                                     hour: (spec["hour"] as? Int) ?? -1,
                                     minute: (spec["minute"] as? Int) ?? -1)
            case "monthly":
                recurrence = .monthly(day: (spec["day"] as? Int) ?? -1,
                                      hour: (spec["hour"] as? Int) ?? -1,
                                      minute: (spec["minute"] as? Int) ?? -1)
            case "once":
                let rawAt = spec["at"] as? String ?? ""
                let fmt = ISO8601DateFormatter()
                guard let at = fmt.date(from: rawAt) else {
                    return ["ok": false, "code": "invalid-date", "error": "Error: invalid-date"]
                }
                recurrence = .once(at: at)
            default:
                return ["ok": false, "code": "invalid-schedule", "error": "Error: invalid-schedule"]
            }
        } else if let dailyAt = Self.string(body, "dailyAt") {
            let parts = dailyAt.split(separator: ":")
            guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
                  (0...23).contains(hour), (0...59).contains(minute) else {
                return ["error": "invalid dailyAt — expected HH:MM"]
            }
            recurrence = .daily(hour: hour, minute: minute)
        } else if let raw = Self.string(body, "everyMinutes"), let minutes = Int(raw) {
            recurrence = .everyMinutes(max(5, minutes))
        } else if let minutes = body["everyMinutes"] as? Int {
            recurrence = .everyMinutes(max(5, minutes))
        } else {
            return ["error": "provide everyMinutes (>= 5) or dailyAt (HH:MM)"]
        }
        let specForValidation: WorkflowScheduleRecurrenceCore.Spec
        switch recurrence {
        case .everyMinutes(let n): specForValidation = .everyMinutes(n)
        case .daily(let h, let m): specForValidation = .daily(hour: h, minute: m)
        case .weekly(let w, let h, let m): specForValidation = .weekly(weekday: w, hour: h, minute: m)
        case .monthly(let d, let h, let m): specForValidation = .monthly(day: d, hour: h, minute: m)
        case .once(let at): specForValidation = .once(at: at)
        }
        if let failure = WorkflowScheduleRecurrenceCore.validate(specForValidation) {
            return ["ok": false, "code": failure.code, "error": "Error: \(failure.code)",
                    "message": failure.message]
        }
        // 事件触发（v0.9.22 ③-2）：{kind: folder|deeplink|feed, value, debounceSeconds?, minIntervalSeconds?}
        var trigger: AgentScheduler.ScheduledTask.TaskTrigger? = nil
        if let row = body["trigger"] as? [String: Any],
           let kindRaw = row["kind"] as? String,
           let kind = AgentScheduler.ScheduledTask.TaskTrigger.Kind(rawValue: kindRaw) {
            let value = (row["value"] as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if kind == .webhook || !value.isEmpty {
                var step = AgentScheduler.ScheduledTask.TaskTrigger(
                    kind: kind, value: value,
                    debounceSeconds: row["debounceSeconds"] as? Int,
                    minIntervalSeconds: row["minIntervalSeconds"] as? Int)
                if kind == .webhook {
                    let supplied = (row["token"] as? String).flatMap {
                        WebhookTriggerCore.normalizedToken($0)
                    }
                    step.token = supplied ?? WebhookTriggerCore.newToken()
                }
                applyTaskConditionConfig(&step, from: row)
                trigger = step
            }
        }
        guard let task = AgentScheduler.shared.scheduleWorkflow(
            workflow, recurrence: recurrence, trigger: trigger, inputs: scheduleInputs) else {
            return ["error": "could not schedule workflow"]
        }
        var result: [String: Any] = ["ok": true, "workflowID": workflow.id.uuidString,
                                     "taskID": task.id.uuidString,
                                     "name": task.name, "recurrence": task.recurrenceText,
                                     "schedule": workflowScheduleSpecJSON(task.recurrence)]
        if let trigger { result["trigger"] = ["kind": trigger.kind.rawValue, "value": trigger.value] }
        return result
    }

    static func workflowUnschedule(body: [String: Any]) -> [String: Any] {
        guard let workflow = resolveWorkflow(body) else {
            return ["error": "workflow not found"]
        }
        AgentScheduler.shared.removeWorkflowSchedule(workflow.id)
        return ["ok": true, "workflowID": workflow.id.uuidString]
    }

    static func workflowRunOffscreen(body: [String: Any]) async -> [String: Any] {
        guard let workflow = resolveWorkflow(body) else {
            return ["error": "workflow not found"]
        }
        if body["inputs"] != nil {
            return ["error": "offscreen runs use default inputs — explicit inputs are not supported"]
        }
        let result = await WorkflowScheduledRunner.run(workflow, trigger: "offscreen")
        var payload: [String: Any] = [
            "ok": result.ok,
            "workflow": workflow.name,
            "steps": result.results.map { step -> [String: Any] in
                var row: [String: Any] = ["index": step.index, "kind": step.kind.rawValue,
                                          "ok": step.ok, "message": step.message]
                if let type = step.assertionType { row["assertionType"] = type }
                if step.attempts > 1 { row["attempts"] = step.attempts }
                if let failure = step.failure {
                    row["failureCode"] = failure.code.rawValue
                    row["pageActionAttempted"] = failure.pageActionAttempted
                    row["outcomeKnown"] = failure.outcomeKnown
                    row["retryable"] = failure.retryable
                }
                return row
            }]
        if let runID = result.runID { payload["runId"] = runID.uuidString }
        if let path = result.screenshotPath { payload["screenshotPath"] = path }
        return payload
    }

    static func workflowList() throws -> [String: Any] {
        ["ok": true, "workflows": WorkflowStore.shared.workflows.map(workflowSummary)]
    }

    /// 工作流 Webhook 状态/开关/URL 轮换/签名管理（v0.9.29 ③-1；v0.9.30 ④-1）。
    /// 不返回 token 或密钥明文；只给短指纹、宽限到期和最近一次本机认证失败原因。
    static func workflowWebhookStatus(_ workflow: Workflow) -> [String: Any] {
        let blocked = WorkflowWebhookCore.preflightFailure(for: workflow)
        let enabled = workflow.webhook?.enabled == true && blocked == nil
        var row: [String: Any] = [
            "ok": true,
            "id": workflow.id.uuidString,
            "enabled": enabled,
            "eligible": blocked == nil,
        ]
        if let blocked { row["reason"] = blocked }
        if enabled, let token = workflow.webhook?.token,
           let url = WebhookTriggerServer.shared.workflowURL(for: token) {
            row["url"] = url
        } else if enabled {
            row["preparing"] = true
        }
        if let error = WebhookTriggerServer.shared.error { row["listenerError"] = error }
        let snapshot = WorkflowWebhookSigningCore.status(
            for: workflow.webhook,
            keys: AppSecretsVault.shared.workflowWebhookKeysSnapshot(),
            now: Date())
        row["signingEnabled"] = snapshot.signingEnabled
        row["authMode"] = snapshot.authMode
        row["requireTimestamp"] = snapshot.requireTimestamp
        row["secretState"] = snapshot.secretState
        if let hint = snapshot.secretHint { row["secretHint"] = hint }
        if let previous = snapshot.previousSecretHint {
            row["previousSecretHint"] = previous
        }
        if let expires = snapshot.previousSecretExpiresAt {
            row["previousSecretExpiresAt"] = expires.timeIntervalSince1970
        }
        if let failure = WebhookTriggerServer.shared.lastWorkflowAuthFailure(for: workflow.id) {
            row["lastAuthFailure"] = [
                "reason": failure.reason,
                "at": failure.at.timeIntervalSince1970,
            ]
        }
        return row
    }

    /// 监听开关用 enabled:bool；URL 轮换用 rotate:true（兼容旧调用）；
    /// 签名管理用 action:enable|disable|rotate|retire|set（v0.9.30 ④-1）。
    /// 完整密钥只在首次 enable 生成新密钥或 rotate/set 成功后回显一次。
    static func workflowWebhook(body: [String: Any]) async -> [String: Any] {
        guard let workflow = resolveWorkflow(body) else {
            return ["ok": false, "error": "workflow not found"]
        }
        let store = WorkflowStore.shared
        if (body["rotate"] as? Bool) == true {
            _ = store.rotateWebhookToken(workflowID: workflow.id)
        }
        var actionOutcome: WorkflowWebhookSigningResult?
        if let action = Self.string(body, "action") {
            let grace = (body["graceHours"] as? Int)
                ?? (body["graceHours"] as? NSNumber)?.intValue
            let outcome = await store.webhookSigningAction(
                workflowID: workflow.id, action: action,
                secret: Self.string(body, "secret"),
                requireTimestamp: body["requireTimestamp"] as? Bool,
                graceHours: grace)
            guard outcome.ok else {
                return ["ok": false, "error": outcome.reason ?? "could not update signing"]
            }
            actionOutcome = outcome
        }
        if let enabled = body["enabled"] as? Bool {
            let outcome = store.setWebhook(workflowID: workflow.id, enabled: enabled)
            if !outcome.ok {
                return ["ok": false, "error": outcome.reason ?? "could not update webhook"]
            }
        }
        let updated = store.workflows.first(where: { $0.id == workflow.id }) ?? workflow
        var status = workflowWebhookStatus(updated)
        if let actionOutcome {
            if let secret = actionOutcome.revealSecret { status["secret"] = secret }
            if let grace = actionOutcome.graceHours { status["graceHours"] = grace }
            if actionOutcome.generatedSecret { status["generatedSecret"] = true }
            if actionOutcome.previousSecretCleared { status["previousSecretCleared"] = true }
        }
        return status
    }

    static func workflowSummary(_ workflow: Workflow) -> [String: Any] {
        var row: [String: Any] = ["id": workflow.id.uuidString,
         "name": workflow.name,
         "host": workflow.host,
         "startURL": workflow.startURL,
         "steps": workflow.steps.count,
         "sensitive": workflow.steps.filter(\.sensitive).count,
         "offerOnVisit": workflow.offerOnVisit ?? false,
         "updatedAt": workflow.updatedAt.timeIntervalSince1970,
         "stepDetails": workflow.steps.map { step -> [String: Any] in
             var row: [String: Any] = ["id": step.id.uuidString,
                                       "kind": step.kind.rawValue,
                                       "selectors": step.selectors,
                                       "sensitive": step.sensitive]
             if let value = step.value { row["value"] = value }
             if let url = step.url { row["url"] = url }
             if let note = step.note { row["note"] = note }
             if let repeatCount = step.repeatCount { row["repeatCount"] = repeatCount }
             if let variableName = step.variableName { row["variableName"] = variableName }
             if let extractMode = step.extractMode { row["extractMode"] = extractMode }
             if let extractAttribute = step.extractAttribute { row["extractAttribute"] = extractAttribute }
             if let retryCount = step.retryCount { row["retryCount"] = retryCount }
             if let timeoutSeconds = step.timeoutSeconds { row["timeoutSeconds"] = timeoutSeconds }
             if let assertion = step.assertion {
                 var a: [String: Any] = ["type": assertion.type.rawValue]
                 if let expected = assertion.expected { a["expected"] = expected }
                 if let cs = assertion.caseSensitive { a["caseSensitive"] = cs }
                 row["assertion"] = a
             }
             return row
         }]
        row["inputs"] = inputSummaryRows(workflow.inputs)
        if !(workflow.inputs ?? []).isEmpty {
            row["inputCount"] = workflow.inputs?.count ?? 0
        }
        let webhookBlocked = WorkflowWebhookCore.preflightFailure(for: workflow)
        row["webhookEnabled"] = workflow.webhook?.enabled == true && webhookBlocked == nil
        row["webhookEligible"] = webhookBlocked == nil
        row["webhookSigned"] = workflow.webhook?.signingEnabled == true
        if let webhookBlocked { row["webhookBlockedReason"] = webhookBlocked }
        row.merge(OffscreenProfileContext.payload(profileID: workflow.profileID,
                                                  containerID: workflow.containerID)) { _, new in new }
        return row
    }

    /// 输入声明静态摘要（v0.9.28 ③-1）：绝不包含运行时的输入值；敏感输入也没有默认值。
    static func inputSummaryRows(_ inputs: [Workflow.Input]?) -> [[String: Any]] {
        (inputs ?? []).map { input in
            var row: [String: Any] = ["name": input.name,
                                      "required": input.required,
                                      "sensitive": input.sensitive,
                                      "type": WorkflowInputsCore.effectiveType(of: input)]
            if let description = input.description, !description.isEmpty {
                row["description"] = description
            }
            if let choices = input.choices { row["choices"] = choices }
            if let minimum = input.minimum { row["minimum"] = minimum }
            if let maximum = input.maximum { row["maximum"] = maximum }
            if !input.sensitive, let defaultValue = input.defaultValue {
                row["defaultValue"] = defaultValue
            }
            return row
        }
    }

    static func parseWorkflowInputs(_ raw: Any?) -> (inputs: [Workflow.Input]?, error: String?) {
        guard let rows = raw as? [[String: Any]] else {
            return (nil, "inputs array required")
        }
        var out: [Workflow.Input] = []
        for row in rows {
            guard let name = Self.string(row, "name"), !name.isEmpty else {
                return (nil, "input name is required")
            }
            if row["required"] != nil, !(row["required"] is Bool) {
                return (nil, "input required must be a boolean")
            }
            if row["sensitive"] != nil, !(row["sensitive"] is Bool) {
                return (nil, "input sensitive must be a boolean")
            }
            var type: String? = nil
            if let rawType = row["type"], !(rawType is NSNull) {
                guard let text = rawType as? String else {
                    return (nil, "input type must be a string")
                }
                type = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            }
            var choices: [String]? = nil
            if let rawChoices = row["choices"], !(rawChoices is NSNull) {
                guard let list = rawChoices as? [String] else {
                    return (nil, "input choices must be an array of strings")
                }
                choices = list
            }
            func optionalNumber(_ key: String) -> (value: Double?, error: String?) {
                guard let raw = row[key], !(raw is NSNull) else { return (nil, nil) }
                if let number = raw as? NSNumber {
                    if CFGetTypeID(number) == CFBooleanGetTypeID() {
                        return (nil, "input \(key) must be a number")
                    }
                    let value = number.doubleValue
                    guard value.isFinite else { return (nil, "input \(key) must be finite") }
                    return (value, nil)
                }
                if let value = raw as? Double, value.isFinite { return (value, nil) }
                if let value = raw as? Int { return (Double(value), nil) }
                return (nil, "input \(key) must be a number")
            }
            let minParsed = optionalNumber("minimum")
            let maxParsed = optionalNumber("maximum")
            if let error = minParsed.error ?? maxParsed.error { return (nil, error) }
            out.append(Workflow.Input(
                name: name,
                description: Self.string(row, "description"),
                defaultValue: Self.string(row, "defaultValue"),
                required: row["required"] as? Bool ?? false,
                sensitive: row["sensitive"] as? Bool ?? false,
                type: type,
                choices: choices,
                minimum: minParsed.value,
                maximum: maxParsed.value))
        }
        return (out, nil)
    }

    static func parseOptionalStepTiming(
        from row: [String: Any]
    ) -> (retryCount: Int?, clearRetry: Bool, timeoutSeconds: Int?, clearTimeout: Bool,
          error: String?) {
        func parse(_ key: String) -> (present: Bool, value: Int?, clear: Bool, error: String?)? {
            guard row.keys.contains(key) else { return nil }
            let raw = row[key]
            if raw is NSNull { return (true, nil, true, nil) }
            if let number = raw as? NSNumber {
                if CFGetTypeID(number) == CFBooleanGetTypeID() {
                    return (true, nil, false, "\(key) must be an integer or null")
                }
                return (true, number.intValue, false, nil)
            }
            if let number = raw as? Int { return (true, number, false, nil) }
            return (true, nil, false, "\(key) must be an integer or null")
        }
        let retry = parse("retryCount")
        let timeout = parse("timeoutSeconds")
        if let error = retry?.error ?? timeout?.error { return (nil, false, nil, false, error) }
        return (retry?.value, retry?.clear ?? false,
                timeout?.value, timeout?.clear ?? false, nil)
    }

    static func workflowRun(body: [String: Any]) async throws -> [String: Any] {
        let workflows = WorkflowStore.shared.workflows
        var workflow: Workflow?
        if let rawID = Self.string(body, "id"), let id = UUID(uuidString: rawID) {
            workflow = workflows.first { $0.id == id }
        } else if let name = Self.string(body, "name"), !name.isEmpty {
            workflow = workflows.first { $0.name == name }
        }
        guard let workflow else { return ["error": "workflow not found"] }
        guard let tm = try shared.tabManager, let tab = tm.selectedTab else {
            return ["error": "no active tab"]
        }
        var values: [UUID: String] = [:]
        if let raw = body["values"] as? [String: Any] {
            for (key, value) in raw {
                if let id = UUID(uuidString: key), let text = value as? String {
                    values[id] = text
                }
            }
        }
        var inputs: [String: String] = [:]
        if let raw = body["inputs"] {
            guard let map = raw as? [String: Any] else {
                return ["error": "inputs must be an object of string values"]
            }
            for (key, value) in map {
                guard let text = value as? String else {
                    return ["error": "inputs values must be strings"]
                }
                inputs[key] = text
            }
        }
        switch WorkflowInputsCore.resolveInputs(inputs: workflow.inputs, provided: inputs) {
        case .failure(let failure):
            return ["error": failure.message, "errors": [failure.bridgeRow]]
        case .success:
            break
        }
        let missing = WorkflowLogic.missingSensitiveValues(workflow, values: values)
        guard missing.isEmpty else {
            return ["error": "missing sensitive values", "missing": missing.map(\.uuidString)]
        }
        let result = await WorkflowPlayer.run(
            workflow, values: values, inputs: inputs, in: tab.browser.webView,
            trigger: "manual", host: TabManagerWorkflowHost(manager: tm))
        var payload: [String: Any] = [
            "ok": result.ok,
            "results": result.results.map { step -> [String: Any] in
                var row: [String: Any] = ["index": step.index,
                                          "kind": step.kind.rawValue,
                                          "ok": step.ok,
                                          "message": step.message]
                if let type = step.assertionType { row["assertionType"] = type }
                if step.attempts > 1 { row["attempts"] = step.attempts }
                if let failure = step.failure {
                    row["failureCode"] = failure.code.rawValue
                    row["pageActionAttempted"] = failure.pageActionAttempted
                    row["outcomeKnown"] = failure.outcomeKnown
                    row["retryable"] = failure.retryable
                }
                return row
            }]
        if let runID = result.runID { payload["runId"] = runID.uuidString }
        if let path = result.screenshotPath { payload["screenshotPath"] = path }
        return payload
    }

    /// 步骤编辑（v0.9.21 ③-1）：四种操作都过 `WorkflowEditCore` 的校验；失败回原因、
    /// 不动文档（桥与编辑器界面同一套语义）。
    static func workflowEdit(body: [String: Any]) throws -> [String: Any] {
        guard let workflow = resolveWorkflow(body) else { return ["error": "workflow not found"] }
        let store = WorkflowStore.shared
        let op = Self.string(body, "op") ?? ""
        let stepID = Self.string(body, "step").flatMap { UUID(uuidString: $0) }
        var failure: WorkflowEditCore.Failure?
        switch op {
        case "update":
            guard let stepID else { return ["error": "step id required"] }
            let timing = Self.parseOptionalStepTiming(from: body)
            if let timingError = timing.error {
                return ["error": timingError]
            }
            failure = store.updateStep(
                workflow.id, stepID: stepID,
                selectors: body["selectors"] as? [String],
                value: Self.string(body, "value"),
                url: Self.string(body, "url"),
                note: Self.string(body, "note"),
                sensitive: body["sensitive"] as? Bool,
                assertion: Self.parseWorkflowAssertion(body["assertion"]),
                repeatCount: body["repeatCount"] as? Int,
                variableName: Self.string(body, "variableName"),
                extractMode: Self.string(body, "extractMode"),
                extractAttribute: Self.string(body, "extractAttribute"),
                retryCount: timing.retryCount,
                clearRetryCount: timing.clearRetry,
                timeoutSeconds: timing.timeoutSeconds,
                clearTimeoutSeconds: timing.clearTimeout)
        case "move":
            guard let from = body["from"] as? Int, let to = body["to"] as? Int else {
                return ["error": "from / to required"]
            }
            failure = store.moveStep(workflow.id, from: from, to: to)
        case "delete":
            if let stepID {
                failure = store.deleteStep(workflow.id, stepID: stepID)
            } else if let index = body["index"] as? Int, workflow.steps.indices.contains(index) {
                failure = store.deleteStep(workflow.id, stepID: workflow.steps[index].id)
            } else {
                return ["error": "step id or index required"]
            }
        case "replace":
            guard let rawSteps = body["steps"] as? [[String: Any]] else {
                return ["error": "steps array required"]
            }
            var parsed: [Workflow.Step] = []
            for row in rawSteps {
                guard let rawKind = Self.string(row, "kind"),
                      let kind = Workflow.Step.Kind(rawValue: rawKind) else {
                    return ["error": "invalid step kind"]
                }
                let id = Self.string(row, "id").flatMap { UUID(uuidString: $0) } ?? UUID()
                let timing = Self.parseOptionalStepTiming(from: row)
                if let timingError = timing.error { return ["error": timingError] }
                parsed.append(Workflow.Step(
                    id: id, kind: kind,
                    selectors: row["selectors"] as? [String] ?? [],
                    value: Self.string(row, "value"),
                    url: Self.string(row, "url"),
                    sensitive: row["sensitive"] as? Bool ?? false,
                    note: Self.string(row, "note"),
                    assertion: Self.parseWorkflowAssertion(row["assertion"]),
                    repeatCount: row["repeatCount"] as? Int,
                    variableName: Self.string(row, "variableName"),
                    extractMode: Self.string(row, "extractMode"),
                    extractAttribute: Self.string(row, "extractAttribute"),
                    retryCount: timing.retryCount,
                    timeoutSeconds: timing.timeoutSeconds))
            }
            failure = store.replaceSteps(workflow.id, steps: parsed)
        case "insert":
            guard let index = body["index"] as? Int else { return ["error": "index required"] }
            guard let rawKind = Self.string(body, "kind"),
                  let kind = Workflow.Step.Kind(rawValue: rawKind) else {
                return ["error": "kind required (navigate|waitFor|key|assert|if|else|endIf|repeat|endRepeat|openTab|switchTab|closeTab|extract)"]
            }
            let timing = Self.parseOptionalStepTiming(from: body)
            if let timingError = timing.error { return ["error": timingError] }
            let step = Workflow.Step(kind: kind,
                                     selectors: body["selectors"] as? [String] ?? [],
                                     value: Self.string(body, "value"),
                                     url: Self.string(body, "url"),
                                     note: Self.string(body, "note"),
                                     assertion: Self.parseWorkflowAssertion(body["assertion"]),
                                     repeatCount: body["repeatCount"] as? Int,
                                     variableName: Self.string(body, "variableName"),
                                     extractMode: Self.string(body, "extractMode"),
                                     extractAttribute: Self.string(body, "extractAttribute"),
                                     retryCount: timing.retryCount,
                                     timeoutSeconds: timing.timeoutSeconds)
            failure = store.insertStep(workflow.id, at: index, step: step)
        case "inputs":
            let parsed = Self.parseWorkflowInputs(body["inputs"])
            if let error = parsed.error { return ["error": error] }
            failure = store.replaceInputs(workflow.id, inputs: parsed.inputs ?? [])
        default:
            return ["error": "unknown op '\(op)' (update|move|delete|insert|replace|inputs)"]
        }
        if let failure { return ["error": failure.rawValue] }
        guard let updated = store.workflows.first(where: { $0.id == workflow.id }) else {
            return ["error": "workflow not found"]
        }
        return ["ok": true, "workflow": workflowSummary(updated)]
    }

    static func parseWorkflowAssertion(_ raw: Any?) -> Workflow.Assertion? {
        guard let row = raw as? [String: Any],
              let rawType = row["type"] as? String,
              let type = Workflow.Assertion.Kind(rawValue: rawType) else { return nil }
        return Workflow.Assertion(type: type,
                                  expected: row["expected"] as? String,
                                  caseSensitive: row["caseSensitive"] as? Bool)
    }

    static func workflowRuns(body: [String: Any]) -> [String: Any] {
        let store = WorkflowStore.shared
        var id: UUID?
        if let wf = resolveWorkflow(body) { id = wf.id }
        else if let raw = Self.string(body, "id") { id = UUID(uuidString: raw) }
        if Self.string(body, "id") != nil || Self.string(body, "name") != nil, id == nil {
            return ["error": "workflow not found"]
        }
        let queryLimit = (body["limit"] as? Int)
            ?? Int(Self.string(body, "limit") ?? "") ?? WorkflowAssertCore.historyCap
        let limit = min(max(queryLimit, 1), WorkflowAssertCore.historyCap)
        let formatter = ISO8601DateFormatter()
        let rows: [[String: Any]] = store.runs(for: id, limit: limit).map { run in
            var row: [String: Any] = [
                "id": run.id.uuidString,
                "workflowID": run.workflowID.uuidString,
                "workflowName": run.workflowName,
                "startedAt": formatter.string(from: run.startedAt),
                "durationMs": run.durationMs,
                "ok": run.ok,
                "trigger": run.trigger,
                "steps": run.results.map { step -> [String: Any] in
                    var s: [String: Any] = ["index": step.index, "kind": step.kind,
                                            "ok": step.ok, "message": step.message]
                    if let type = step.assertionType { s["assertionType"] = type }
                    if let attempts = step.attempts { s["attempts"] = attempts }
                    if let code = step.failureCode { s["failureCode"] = code }
                    if let acted = step.pageActionAttempted { s["pageActionAttempted"] = acted }
                    if let known = step.outcomeKnown { s["outcomeKnown"] = known }
                    if let retry = step.retryable { s["retryable"] = retry }
                    return s
                },
            ]
            if let path = run.screenshotPath { row["screenshotPath"] = path }
            if let traceID = run.traceID { row["traceID"] = traceID.uuidString }
            return row
        }
        return ["ok": true, "runs": rows]
    }

    static func workflowRunsClear(body: [String: Any]) -> [String: Any] {
        let hasTarget = Self.string(body, "id") != nil || Self.string(body, "name") != nil
        if hasTarget {
            guard let wf = resolveWorkflow(body) else { return ["error": "workflow not found"] }
            WorkflowStore.shared.clearRuns(for: wf.id)
            return ["ok": true, "workflowID": wf.id.uuidString]
        }
        WorkflowStore.shared.clearRuns()
        return ["ok": true]
    }

    static func workflowDelete(id: String) throws -> [String: Any] {
        guard let uuid = UUID(uuidString: id) else { return ["error": "invalid id"] }
        WorkflowStore.shared.delete(uuid)
        return ["ok": true]
    }

    /// 诊断包（v0.7.28）：MetricKit 报告 + 崩溃计数 + 最近 30 分钟 OSLog。
    static func diagExport() throws -> [String: Any] {
        guard let url = MetricsManager.shared.exportDiagnosticsArchive() else {
            return ["error": "diagnostics export failed"]
        }
        return ["ok": true, "path": url.path]
    }

    static func backupPreview(body: [String: Any]) throws -> [String: Any] {        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["error": "missing path"]
        }
        do {
            let preview = try BackupService.preview(from: URL(fileURLWithPath: path))
            return ["ok": true,
                    "version": preview.version,
                    "exportedAt": preview.exportedAt.timeIntervalSince1970,
                    "appVersion": preview.appVersion,
                    "counts": preview.counts,
                    "supported": preview.supported,
                    "encrypted": preview.encrypted]
        } catch {
            return ["error": "preview failed: \(error.localizedDescription)"]
        }
    }

    /// Tab Crew 运行观察（面板条子的桥等价；进度字段见 AgentCrewStore.noteProgress）。
    /// Crew 运行账本（v0.9.4 件 2-2）：最近 5 次的快照 + 续跑计划。
    static func crewHistory() -> [String: Any] {
        let store = AgentCrewStore.shared
        let runs: [[String: Any]] = store.history.map { snapshot in
            let plan = CrewLedgerCore.resumePlan(snapshot)
            var skipped: [String: String] = [:]
            for (index, reason) in plan.skipped { skipped[String(index)] = reason }
            return [
                "id": snapshot.id.uuidString,
                "objective": snapshot.objective,
                "mode": snapshot.mode.rawValue,
                "createdAt": ISO.string(from: snapshot.createdAt),
                "finishedAt": snapshot.finishedAt.map { ISO.string(from: $0) } ?? "",
                "interrupted": snapshot.wasInterrupted,
                "done": snapshot.doneCount,
                "failed": snapshot.failedCount,
                "total": snapshot.tasks.count,
                "runnable": plan.runnable,
                "skipped": skipped,
                "tasks": snapshot.tasks.map { task -> [String: Any] in
                    var row: [String: Any] = [
                        "index": task.index, "instruction": task.instruction,
                        "state": task.state, "promptTokens": task.promptTokens,
                        "completionTokens": task.completionTokens,
                    ]
                    if let dependency = task.dependsOn { row["dependsOn"] = dependency }
                    if let url = task.url { row["url"] = url }
                    if let result = task.resultSummary { row["result"] = result }
                    return row
                },
            ]
        }
        var out: [String: Any] = ["ok": true, "runs": runs]
        if let candidate = store.resumeCandidate {
            out["candidate"] = candidate.id.uuidString
        }
        return out
    }

    static func crewResume(_ body: [String: Any]) -> [String: Any] {
        guard let raw = Self.string(body, "id"), let id = UUID(uuidString: raw) else {
            return ["error": "missing or invalid id"]
        }
        guard let surface = AgentScheduler.shared.deliveryTarget?.toolSurface else {
            return ["error": "no live agent session"]
        }
        let message = AgentCrewStore.shared.resume(snapshotID: id, surface: surface)
        return ["ok": message.hasPrefix("Resumed"), "message": message, "crew": crewState()]
    }

    /// DEBUG：注入一条账本快照（模拟"跑到一半退出"的现场，E2E 用）。
    static func crewSeed(_ body: [String: Any]) -> [String: Any] {
        guard let objective = Self.string(body, "objective"), !objective.isEmpty else {
            return ["error": "missing objective"]
        }
        let rawTasks = body["tasks"] as? [[String: Any]] ?? []
        guard !rawTasks.isEmpty else { return ["error": "tasks required"] }
        let tasks: [CrewSnapshot.Task] = rawTasks.enumerated().map { index, row in
            CrewSnapshot.Task(
                index: index,
                instruction: Self.string(row, "instruction") ?? "task \(index)",
                url: Self.string(row, "url"),
                dependsOn: (row["dependsOn"] as? NSNumber)?.intValue,
                state: Self.string(row, "state") ?? "pending",
                resultSummary: Self.string(row, "result"),
                startedAt: nil, finishedAt: nil, model: nil,
                promptTokens: 0, completionTokens: 0)
        }
        let snapshot = CrewSnapshot(
            id: UUID(), objective: objective, mode: .tab, compare: false,
            createdAt: Date(), finishedAt: nil, tasks: tasks)
        AgentCrewStore.shared.importHistorySnapshot(snapshot)
        return ["ok": true, "id": snapshot.id.uuidString, "history": crewHistory()]
    }

    static func crewState() -> [String: Any] {
        let store = AgentCrewStore.shared
        guard let crew = store.crew else { return ["ok": true, "crew": false] }
        let workers: [[String: Any]] = crew.tasks.map { t in
            var row: [String: Any] = ["index": t.index, "state": t.state.rawValue,
                                      "instruction": t.instruction,
                                      "toolCalls": t.toolCallCount,
                                      "promptTokens": t.promptTokens,
                                      "completionTokens": t.completionTokens]
            if let step = t.currentStep { row["currentStep"] = step }
            if let model = t.model { row["model"] = model }
            if let started = t.startedAt { row["elapsedSec"] = Date().timeIntervalSince(started) }
            if let result = t.result { row["result"] = String(result.prefix(400)) }
            return row
        }
        return ["ok": true, "crew": true,
                "objective": crew.objective,
                "settled": crew.isSettled,
                "doneCount": crew.completedCount,
                "failedCount": crew.failedCount,
                "tokens": store.usage.promptTokens + store.usage.completionTokens,
                "workers": workers]
    }

    /// Crew 控制：clear（落定后清条子）/ cancel（运行中全取消）。
    static func crewAction(_ action: String) throws -> [String: Any] {
        let store = AgentCrewStore.shared
        switch action {
        case "clear":
            store.clear()
        case "cancel":
            store.cancelAll()
        default:
            return ["error": "action must be clear | cancel"]
        }
        return crewState()
    }

    /// 收件箱批处理（v0.7.22）：忽略（永久隐藏）/ 稍后（定时回列表）。
    static func inboxDismiss(body: [String: Any]) throws -> [String: Any] {
        let store = AgentInboxDismissalStore.shared
        let ids = ((body["ids"] as? [Any]) ?? []).compactMap { $0 as? String }
        guard !ids.isEmpty else { return ["error": "missing ids"] }
        switch Self.string(body, "action") ?? "ignore" {
        case "ignore":
            store.ignore(ids)
        case "snooze":
            let until: Date
            if let epoch = body["until"] as? Double {
                until = Date(timeIntervalSince1970: epoch)
            } else {
                let hours = max(1, (body["hours"] as? Double) ?? 1)
                until = Date().addingTimeInterval(hours * 3600)
            }
            store.snooze(ids, until: until)
        default:
            return ["error": "action must be ignore | snooze"]
        }
        return ["ok": true, "hiddenCount": store.hiddenCount]
    }

    /// 收件箱批量动作（v0.7.27）：retry = 重跑失败任务（并把旧失败条目稍后
    /// 一小时隐藏，避免重跑期间仍在列表里）；ignore / snooze 与 dismiss 同源。
    static func inboxBatch(body: [String: Any]) throws -> [String: Any] {
        let ids = ((body["ids"] as? [Any]) ?? []).compactMap { $0 as? String }
        guard !ids.isEmpty else { return ["error": "missing ids"] }
        switch Self.string(body, "action") ?? "retry" {
        case "ignore", "snooze":
            return try inboxDismiss(body: body)
        case "retry":
            var retried: [String] = []
            var skipped: [String] = []
            var retryIDs: [String] = []
            for id in ids {
                guard let name = AgentInbox.taskName(fromItemID: id),
                      AgentScheduler.shared.fireNow(named: name) else {
                    skipped.append(id)
                    continue
                }
                retried.append(name)
                retryIDs.append(id)
            }
            if !retryIDs.isEmpty {
                AgentInboxDismissalStore.shared.snooze(retryIDs,
                                                       until: Date().addingTimeInterval(3600))
            }
            return ["ok": true, "retried": retried, "skipped": skipped,
                    "hiddenCount": AgentInboxDismissalStore.shared.hiddenCount]
        default:
            return ["error": "action must be retry | ignore | snooze"]
        }
    }

    /// 恢复隐藏条目（ids 缺省/null = 全部）。
    static func inboxRestore(ids: [String]?) throws -> [String: Any] {
        let store = AgentInboxDismissalStore.shared
        let restored = store.restore(ids: ids)
        return ["ok": true, "restored": restored, "hiddenCount": store.hiddenCount]
    }

    /// 会话列表帧（含未读接力字段）——与发给手机的 sessions 帧同构（同一
    /// 构建函数），探针/E2E 断言用。
    static func remoteSessionsFrame() -> [String: Any] {
        guard let raw = AppState.live?.remoteControlStore.debugSessionsFrame(),
              let data = raw.data(using: .utf8),
              let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return ["error": "no sessions frame"]
        }
        return dict
    }

    /// 当前会话白板的**快照载荷**（v0.7.23 跨端可读化）：与 RemoteControlStore
    /// 发送的 board 帧同源同构建——探针/两端契约断言用。
    /// 归档历史检索（v0.7.25，桥 = SyncStore 同源）。
    static func historyArchiveSearch(query: String, limit: Int) async -> [String: Any] {
        guard let store = AppState.live?.syncStore else { return ["error": "app state not ready"] }
        do {
            let hits = try await store.searchArchivedHistory(query: query, limit: limit)
            return ["ok": true, "count": hits.count,
                    "hits": hits.map {
                        ["title": $0.title, "url": $0.url,
                         "timestamp": $0.timestamp.timeIntervalSince1970,
                         "visitCount": $0.visitCount] as [String: Any]
                    }]
        } catch {
            return ["error": error.localizedDescription]
        }
    }

    /// 每日简报（v0.7.25，桥 = 服务同源）。
    static func dailyBriefRun(toBoard: Bool?) -> [String: Any] {
        let text = DailyBriefService.runNow(toBoard: toBoard)
        return ["ok": true, "text": text, "chars": text.count]
    }

    /// 划词就地卡（v0.7.25，桥 = 服务同源；同一 stream 路径）。
    static func selectionAssist(text: String, mode: String) async -> [String: Any] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ["error": "Missing text"] }
        let requested: SelectionAssistMode?
        switch mode {
        case "auto": requested = nil
        case "explain": requested = .explain
        case "translate": requested = .translate
        case "dictionary": requested = .dictionary
        default: return ["error": "mode must be auto | explain | translate | dictionary"]
        }
        let effective = requested ?? SelectionAssistMode.detect(trimmed)
        do {
            let result = try await SelectionAssistService.stream(
                text: trimmed, mode: effective, onDelta: { _ in },
                onUsage: { prompt, completion, model in
                    // 旁路归账（与 UI 卡片同路径）：划词成本并入会话内最近助手消息。
                    AgentScheduler.shared.deliveryTarget?.attributeAssistantBypassUsage(
                        kind: "selectionAssist", prompt: prompt,
                        completion: completion, model: model)
                })
            return ["ok": true, "mode": effective.rawValue, "text": result, "chars": result.count]
        } catch {
            return ["error": error.localizedDescription]
        }
    }

    // MARK: - 就地改写（v0.9.4 件 3-1）

    static func selectionEditWebView(index: Int?) -> WKWebView? {
        guard let manager = TabSessionCoordinator.shared.activeTabManager else { return nil }
        if let index, manager.tabs.indices.contains(index) {
            return manager.tabs[index].browser.webView
        }
        return manager.selectedTab?.browser.webView
    }

    /// 页面侧脚本的返回值统一包成字典；异常文本走 WKJavaScriptExceptionMessage
    /// （与 executeJS 的教训一致，evaluateJavaScript 拿不到）。
    static func selectionEditEval(_ webView: WKWebView, _ body: String,
                                          arguments: [String: Any] = [:]) async -> [String: Any] {
        do {
            let value = try await webView.callAsyncJavaScript(
                body, arguments: arguments, in: nil, contentWorld: .page)
            // 统一包一层，避免"脚本返回对象"与"错误信封"两种形状混淆。
            return ["value": value ?? NSNull()]
        } catch {
            let message = (error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String
                ?? error.localizedDescription
            return ["error": message]
        }
    }

    static func selectionRewrite(_ body: [String: Any], index: Int?) async -> [String: Any] {
        guard let webView = selectionEditWebView(index: index) else {
            return ["ok": false, "status": "rejected", "reason": "no-tab",
                    "message": String(localized: "No browser tab is open.")]
        }
        var anchor: SelectionEditAnchor?
        if let raw = body["anchor"] as? [String: Any] {
            anchor = SelectionEditAnchor(dictionary: raw)
        } else {
            let current = await selectionEditEval(
                webView,
                "return window.__desireSelectionEditAnchor ? window.__desireSelectionEditAnchor() : null;")
            if let dict = current["value"] as? [String: Any] {
                anchor = SelectionEditAnchor(dictionary: dict)
            }
        }
        guard let anchor else {
            return ["ok": false, "status": "rejected", "reason": "not-editable",
                    "message": SelectionEditCore.rejectionMessage("not-editable")]
        }

        var replacement = (body["applyText"] as? String) ?? ""
        var usedModel = false
        if replacement.isEmpty {
            let instruction = (body["instruction"] as? String) ?? ""
            let preset = (body["preset"] as? String)
                .flatMap(SelectionRewritePreset.init(rawValue:)) ?? .polish
            let goal = instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? preset.instruction : instruction
            do {
                replacement = try await SelectionAssistService.stream(
                    text: anchor.selectedText,
                    systemPrompt: SelectionEditCore.systemPrompt(),
                    userPrompt: SelectionEditCore.userPrompt(text: anchor.selectedText,
                                                            instruction: goal),
                    onDelta: { _ in },
                    onUsage: { prompt, completion, model in
                        AgentScheduler.shared.deliveryTarget?.attributeAssistantBypassUsage(
                            kind: "selectionRewrite", prompt: prompt,
                            completion: completion, model: model)
                    })
                usedModel = true
            } catch {
                return ["ok": false, "status": "rejected", "reason": "model",
                        "error": error.localizedDescription]
            }
        }
        guard !replacement.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ["ok": false, "status": "rejected", "reason": "empty",
                    "message": SelectionEditCore.rejectionMessage("empty"),
                    "anchor": anchor.dictionary]
        }
        guard body["apply"] as? Bool == true else {
            return ["ok": true, "status": "preview", "preview": replacement,
                    "usedModel": usedModel, "anchor": anchor.dictionary,
                    "chars": replacement.count]
        }
        let applied = await selectionEditEval(webView, """
            return window.__desireEditApply({
                id: editID, kind: kind, nodeIndex: nodeIndex,
                start: start, end: end, text: expectedText,
                before: fpBefore, after: fpAfter, replacement: replacement
            });
            """, arguments: [
                "editID": anchor.elementID,
                "kind": anchor.kind.rawValue,
                "nodeIndex": anchor.nodeIndex ?? -1,
                "start": anchor.start,
                "end": anchor.end,
                "expectedText": anchor.selectedText,
                "fpBefore": anchor.fingerprintBefore,
                "fpAfter": anchor.fingerprintAfter,
                "replacement": replacement,
            ])
        if let error = applied["error"] as? String {
            return ["ok": false, "status": "rejected", "reason": "script", "error": error,
                    "anchor": anchor.dictionary]
        }
        let payload = applied["value"] as? [String: Any] ?? [:]
        let status = payload["status"] as? String ?? "rejected"
        var out: [String: Any] = [
            "ok": status == "applied", "status": status,
            "preview": replacement, "usedModel": usedModel,
            "anchor": anchor.dictionary,
        ]
        if let value = payload["value"] as? String { out["value"] = value }
        if let reason = payload["reason"] as? String {
            out["reason"] = reason
            out["message"] = SelectionEditCore.rejectionMessage(reason)
        }
        return out
    }

    static func selectionUndo(index: Int?) async -> [String: Any] {
        guard let webView = selectionEditWebView(index: index) else {
            return ["ok": false, "status": "rejected", "reason": "no-tab",
                    "message": String(localized: "No browser tab is open.")]
        }
        let undone = await selectionEditEval(webView, "return window.__desireEditUndo();")
        if let error = undone["error"] as? String {
            return ["ok": false, "status": "rejected", "reason": "script", "error": error]
        }
        let payload = undone["value"] as? [String: Any] ?? [:]
        let status = payload["status"] as? String ?? "rejected"
        var out: [String: Any] = ["ok": status == "undone", "status": status]
        if let value = payload["value"] as? String { out["value"] = value }
        if let reason = payload["reason"] as? String {
            out["reason"] = reason
            out["message"] = SelectionEditCore.rejectionMessage(reason)
        }
        return out
    }

    /// 社区模板列表/导入（v0.7.24，桥 = 服务同源；E2E 用 baseURL 指 fixture）。
    static func boardGalleryList(base: String?) async -> [String: Any] {
        do {
            let boards = try await BoardGalleryService.fetchIndex(base: base ?? BoardGallery.defaultBaseURL)
            return ["ok": true, "count": boards.count,
                    "boards": boards.map {
                        ["id": $0.id, "name": $0.name, "description": $0.description,
                         "file": $0.file, "blocks": $0.blocks ?? 0] as [String: Any]
                    }]
        } catch {
            return ["error": error.localizedDescription]
        }
    }

    static func boardGalleryImport(id: String, mode: String, base: String?,
                                           conversationId: String?) async -> [String: Any] {
        let baseURL = base ?? BoardGallery.defaultBaseURL
        do {
            let boards = try await BoardGalleryService.fetchIndex(base: baseURL)
            guard let board = boards.first(where: { $0.id == id }) else {
                return ["error": "no such template: \(id)"]
            }
            let spec = try await BoardGalleryService.fetchBoard(board, base: baseURL)
            let store = WhiteboardStore.shared
            let conversation = conversationId
                ?? AgentScheduler.shared.deliveryTarget?.conversationId?.uuidString
            let current = store.board(for: conversation)
            let effective = mode == "auto" ? (current.blocks.isEmpty ? "replace" : "append") : mode
            switch effective {
            case "replace":
                store.set(WhiteboardSpec(title: spec.title, blocks: spec.blocks), conversationID: conversation)
            case "append":
                store.append(spec.blocks, title: spec.title, conversationID: conversation)
            default:
                return ["error": "mode must be auto | append | replace"]
            }
            let after = store.board(for: conversation)
            return ["ok": true, "id": id, "title": spec.title,
                    "importedBlocks": spec.blocks.count, "boardBlocks": after.blocks.count,
                    "mode": effective]
        } catch {
            return ["error": error.localizedDescription]
        }
    }

    /// 网页分享卡（v0.7.24，桥 = 服务同源）。
    static func pageShareCard(index: Int?, summarize: Bool) async -> [String: Any] {
        do {
            let outcome = try await PageShareCardService.generate(index: index, summarize: summarize)
            return ["ok": true,
                    "path": outcome.url.path,
                    "title": outcome.title,
                    "domain": outcome.domain,
                    "summaryChars": outcome.summaryChars,
                    "width": outcome.width,
                    "height": outcome.height]
        } catch {
            return ["error": error.localizedDescription]
        }
    }

    static func remoteBoardPayload(conversationId: String?) -> [String: Any] {
        let id = conversationId
            ?? AgentScheduler.shared.deliveryTarget?.conversationId?.uuidString
        guard let payload = RemoteControlStore.boardPayload(id) else {
            return ["ok": true, "board": false]
        }
        let blocks: [[String: Any]] = payload.blocks.map { block in
            var row: [String: Any] = ["type": block.type,
                                      "preview": block.preview,
                                      "contentLength": block.contentLength]
            if let title = block.title { row["title"] = title }
            if let text = block.text { row["text"] = text }
            if let rows = block.rows { row["rows"] = rows }
            if let thumb = block.imageThumb { row["imageThumb"] = thumb }
            return row
        }
        var out: [String: Any] = ["ok": true, "board": true, "title": payload.title, "blocks": blocks,
                                  "payloadBytes": RemoteBoardContent.encodedSize(payload.blocks)]
        if let comments = payload.comments {
            out["comments"] = comments.map {
                ["text": $0.text, "author": $0.author, "target": $0.target,
                 "resolved": $0.resolved] as [String: Any]
            }
        }
        return out
    }

    /// 同步冲突明细（v0.7.23）：最近本机 LWW 输掉的条目（解密标签）。
    static func syncConflicts() -> [String: Any] {
        guard let store = AppState.live?.syncStore else { return ["error": "app state not ready"] }
        let notes = store.recentConflicts.map { note in
            ["id": note.id.uuidString, "domain": note.domain,
             "label": note.label, "at": note.at.timeIntervalSince1970,
             "canUseLocal": store.canResolveLocally(note),
             "hasLocal": note.local != nil] as [String: Any]
        }
        return ["ok": true, "count": notes.count, "conflicts": notes]
    }

    static func syncConflictAudit() -> [String: Any] {
        guard let store = AppState.live?.syncStore else { return ["error": "app state not ready"] }
        let rows = store.conflictAudit.map { entry in
            ["id": entry.id.uuidString, "at": entry.at.timeIntervalSince1970,
             "domain": entry.domain, "label": entry.label,
             "resolution": entry.resolution, "result": entry.result,
             "deviceName": entry.deviceName] as [String: Any]
        }
        return ["ok": true, "count": rows.count, "audit": rows]
    }

    /// 周报状态（面板设置行的桥等价）。
    static func weeklyDigestState() -> [String: Any] {
        let store = WeeklyDigestStore.shared
        return ["ok": true,
                "enabled": store.isEnabled,
                "weekday": store.weekday,
                "hour": store.hour,
                "due": store.isDue(),
                "lastDeliveredAt": store.lastDeliveredAt?.timeIntervalSince1970 ?? 0,
                "lastText": store.lastDigestText ?? ""]
    }

    /// 周报动作：run-now（立即生成并投递）/ enable / disable。
    static func weeklyDigestAction(action: String, writeToNotes: Bool = false,
                                           conversationId: String? = nil) async -> [String: Any] {
        let store = WeeklyDigestStore.shared
        switch action {
        case "run-now":
            let text = await store.runNow()
            var state = weeklyDigestState()
            state["text"] = text
            return state
        case "run-pipeline":
            // 报告流水线（v0.7.24）：汇总 → 上板（周报模板）→ 可选备忘录。
            // conversationId 显式指定时只碰那块板（探针用）。
            let outcome = await WeeklyReportPipeline.run(
                days: 7, writeToNotes: writeToNotes, conversationID: conversationId)
            return ["ok": true,
                    "digestChars": outcome.digestChars,
                    "boardBlocks": outcome.boardBlocks,
                    "seededBoard": outcome.seededBoard,
                    "notes": outcome.notes]
        case "enable":
            store.isEnabled = true
        case "disable":
            store.isEnabled = false
        default:
            return ["error": "action must be run-now | run-pipeline | enable | disable"]
        }
        return weeklyDigestState()
    }

    /// 轨迹复盘卡（v0.7.22）：回合的失败/慢模式 → 输出规则草稿（模板化派生，不经模型）。
    static func agentRuleDraft(conversation: String?, turn: Int?) throws -> [String: Any] {
        guard let store = AppState.live?.conversationStore else { return ["error": "app state not ready"] }
        let conv = conversation.flatMap { UUID(uuidString: $0) }
            .flatMap { store.conversation(for: $0) }
            ?? AgentScheduler.shared.deliveryTarget?.conversationId
                .flatMap { store.conversation(for: $0) }
        guard let conv else { return ["error": "no conversation"] }
        let price = AppState.live?.aiPreference.usagePrice(for:)
        let turns = AgentTrace.turns(of: conv, price: price)
        guard !turns.isEmpty else { return ["error": "no turns"] }
        let index = turn.map { min(max(0, $0), turns.count - 1) } ?? (turns.count - 1)
        let drafts = TurnReview.drafts(from: TurnReview.stepFacts(fromTurn: turns[index]))
        return ["ok": true, "turn": index,
                "drafts": drafts.map { draft in
                    ["kind": draft.kind.rawValue, "tool": draft.tool,
                     "avgMs": draft.avgMs ?? 0] as [String: Any]
                },
                "texts": drafts.map(TurnReview.ruleText(for:))]
    }

    /// 输出规则（<output_rules> 层）的增删查——轨迹复盘卡"一键写进"的桥等价。
    static func outputRulesList() throws -> [String: Any] {
        ["ok": true, "rules": AppState.live?.aiPreference.outputRules ?? []]
    }

    static func outputRulesAdd(text: String) throws -> [String: Any] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ["error": "missing text"] }
        guard let preference = AppState.live?.aiPreference else { return ["error": "app state not ready"] }
        if !preference.outputRules.contains(trimmed) {
            preference.outputRules.append(trimmed)
        }
        return ["ok": true, "rules": preference.outputRules]
    }

    static func outputRulesRemove(text: String) throws -> [String: Any] {
        guard let preference = AppState.live?.aiPreference else { return ["error": "app state not ready"] }
        preference.outputRules.removeAll { $0 == text }
        return ["ok": true, "rules": preference.outputRules]
    }

    /// 冲突复核队列（近似判定口径；面板横幅的桥等价）。
    static func memoryConflicts() throws -> [String: Any] {
        let store = AgentMemoryStore.shared
        store.prunePendingConflicts()
        let entries: [[String: Any]] = store.pendingConflicts.map { pending in
            let fact = store.factsSnapshot.first { $0.id == pending.factID }
            let related = pending.relatedIDs.compactMap { id in
                store.factsSnapshot.first { $0.id == id }.map {
                    ["id": $0.id.uuidString, "content": $0.content]
                }
            }
            return ["factID": pending.factID.uuidString,
                    "content": fact?.content ?? "",
                    "related": related]
        }
        return ["ok": true, "count": entries.count, "conflicts": entries]
    }

    /// 复核决议（面板向导的桥等价）：resolution = keepNew|keepOld|keepBoth|merge。
    /// `factID` 给复核态（已入库）；`newText` 给手动态（尚未入库）。
    static func resolveMemoryConflict(body: [String: Any]) throws -> [String: Any] {
        let store = AgentMemoryStore.shared
        guard let resolutionRaw = Self.string(body, "resolution"),
              let resolution = AgentMemoryStore.ConflictResolution(rawValue: resolutionRaw) else {
            return ["error": "resolution must be keepNew | keepOld | keepBoth | merge"]
        }
        // 逐元素容错：数组里混 null/非字符串时**不能整体退化**为空
        //（`as? [String]` 遇 NSNull 会整组 nil——静默吞参，2026-10-18 探针照出）。
        let relatedIDs = ((body["relatedIDs"] as? [Any]) ?? [])
            .compactMap { $0 as? String }
            .compactMap { UUID(uuidString: $0) }
        let mergedText = Self.string(body, "mergedText")
        if let factIDRaw = Self.string(body, "factID"), let factID = UUID(uuidString: factIDRaw) {
            store.resolveReview(factID: factID, relatedIDs: relatedIDs,
                                resolution: resolution, mergedText: mergedText)
            return ["ok": true, "mode": "review"]
        }
        if let newText = Self.string(body, "newText"), !newText.isEmpty {
            store.resolveConflict(newText: newText,
                                  category: Self.string(body, "category") ?? "fact",
                                  scope: Self.string(body, "scope") ?? "global",
                                  resolution: resolution, relatedIDs: relatedIDs,
                                  mergedText: mergedText)
            return ["ok": true, "mode": "manual"]
        }
        return ["error": "need factID (review) or newText (manual)"]
    }

    static func updateMemoryFact(id: String, content: String) throws -> [String: Any] {
        guard let uuid = UUID(uuidString: id), !content.isEmpty else { return ["error": "bad id or content"] }
        AgentMemoryStore.shared.updateFactContent(uuid, content: content)
        return ["ok": true]
    }

    static func deleteMemoryFact(id: String) throws -> [String: Any] {
        guard let uuid = UUID(uuidString: id) else { return ["error": "bad id"] }
        AgentMemoryStore.shared.removeFact(uuid)
        return ["ok": true]
    }

    /// 导出技能为 .skill 包（v0.8.6 分发）：与 UI 右键导出同一 store 路径。
    static func exportSkill(name: String, to: String) -> [String: Any] {
        guard !name.isEmpty, !to.isEmpty else { return ["error": "missing name/to"] }
        do {
            let dest = try SkillStore.shared.exportPackage(named: name, to: URL(fileURLWithPath: to))
            return ["ok": true, "path": dest.path]
        } catch {
            return ["error": error.localizedDescription]
        }
    }

    static func skillVersions(name: String) -> [String: Any] {
        guard !name.isEmpty else { return ["error": "name required"] }
        let store = SkillHistoryStore.shared
        var markedCurrent = false
        let rows: [[String: Any]] = store.versions(for: name).map { v in
            let isCurrent = !markedCurrent && store.isCurrent(v)
            if isCurrent { markedCurrent = true }
            return ["id": v.id, "name": name,
                    "savedAt": v.savedAt.timeIntervalSince1970,
                    "savedAtISO": ISO8601DateFormatter().string(from: v.savedAt),
                    "bytes": v.bytes, "sha256": v.sha256,
                    "kind": v.kind.rawValue, "fileCount": v.fileCount,
                    "current": isCurrent]
        }
        return ["ok": true, "name": name, "versions": rows]
    }

    static func skillVersionDiff(name: String, id: String) -> [String: Any] {
        guard !name.isEmpty, !id.isEmpty else { return ["error": "name and id required"] }
        guard let result = SkillHistoryStore.shared.diff(skillName: name, versionID: id) else {
            return ["error": "version not found"]
        }
        let lines: [[String: Any]] = result.diff.lines.map { line in
            var row: [String: Any] = ["kind": line.kind.rawValue, "text": line.text]
            if let old = line.oldLine { row["oldLine"] = old }
            if let new = line.newLine { row["newLine"] = new }
            return row
        }
        return ["ok": true, "name": name, "id": id,
                "kind": result.version.kind.rawValue,
                "fileCount": result.version.fileCount,
                "files": result.files.map(\.bridgeJSON),
                "added": result.diff.added, "removed": result.diff.removed,
                "truncated": result.diff.truncated, "diff": lines]
    }

    static func skillVersionRestore(name: String, id: String) -> [String: Any] {
        switch SkillHistoryStore.shared.restore(skillName: name, versionID: id) {
        case .success(let version):
            var payload: [String: Any] = ["ok": true, "name": name, "backedUp": true]
            if let version {
                payload["kind"] = version.kind.rawValue
                payload["version"] = [
                    "id": version.id, "savedAt": version.savedAt.timeIntervalSince1970,
                    "kind": version.kind.rawValue, "fileCount": version.fileCount,
                    "bytes": version.bytes, "sha256": version.sha256,
                ]
            } else {
                payload["version"] = [:]
            }
            return payload
        case .failure(let failure):
            return ["ok": false, "error": failure.rawValue]
        }
    }

    static func skillVersionSnapshot(name: String) -> [String: Any] {
        guard let version = SkillHistoryStore.shared.snapshotCurrent(skillName: name) else {
            return ["error": "snapshot failed"]
        }
        return ["ok": true, "name": name, "id": version.id,
                "kind": version.kind.rawValue, "fileCount": version.fileCount,
                "bytes": version.bytes, "sha256": version.sha256]
    }

    static func deleteSkillFile(path: String) -> [String: Any] {
        guard SkillSync.isSafeRelativePath(path) else { return ["ok": false] }
        // 删除前先保存当前树（若属于目录技能），删除并 reload 后再记删除后的树。
        _ = SkillHistoryStore.shared.snapshotAfterPathMutation(relativePath: path)
        let ok = SkillStore.removeSyncedFile(path)
        SkillStore.shared.reload()
        if ok {
            _ = SkillHistoryStore.shared.snapshotAfterPathMutation(relativePath: path)
        }
        return ["ok": ok]
    }

    static func listSkills() throws -> [String: Any] {
        let skills = SkillStore.shared.skills.map { s -> [String: Any] in
            var entry: [String: Any] = ["name": s.name, "description": s.description,
                                        "enabled": SkillStore.shared.isEnabled(s.name)]
            // 使用统计（v0.8.72 批 3）：成功率 = SkillHealth 同源语义（样本
            // <5 不给 rate，如实标 insufficient）。
            if let usage = SkillStore.shared.usage[s.name] {
                entry["usage"] = ["count": usage.count,
                                  "outcomes": usage.outcomes,
                                  "lastUsedAt": usage.lastUsedAt.map { ISO8601DateFormatter().string(from: $0) } ?? NSNull(),
                                  "health": healthName(SkillHealth.assess(count: usage.count, outcomes: usage.outcomes)),
                                  // 触发样本与工具历史的规模（v0.8.76）："使用记录跨启动还在"要能直接断言。
                                  "triggerSamples": usage.triggers?.count ?? 0,
                                  "maxTriggerCount": usage.triggers?.map(\.count).max() ?? 0,
                                  "toolNames": usage.toolNames ?? [:]]
            }
            return entry
        }
        return ["skills": skills,
                "disabledCount": SkillStore.shared.disabledNames.count]
    }

    /// 切换技能启用/停用（v0.9.52 A-23）。只改本地偏好，不删文件/不改同步载荷。
    static func setSkillEnabled(name: String, enabled: Bool) -> [String: Any] {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ["error": "missing name"] }
        guard SkillStore.shared.setEnabled(enabled, name: trimmed) else {
            return ["error": "no such skill"]
        }
        return ["ok": true, "name": trimmed, "enabled": enabled,
                "disabledCount": SkillStore.shared.disabledNames.count]
    }

    static func healthName(_ status: SkillHealth.Status) -> String {
        switch status {
        case .unused: return "unused"
        case .insufficientSamples: return "insufficient-samples"
        case .healthy(let rate): return "healthy\(Int((rate * 100).rounded()))"
        case .failingStreak(let streak): return "failing-streak-\(streak)"
        }
    }

    /// 技能候选收件箱（v0.8.72 批 2）：远程/自动化查看当前候选。补丁类
    /// （v0.8.76 批 4）带 kind=patch 与 find/replace——调用方据此渲染改前/改后。
    static func listSkillCandidates() throws -> [String: Any] {
        let candidates = SkillCandidateStore.shared.candidates.map { c -> [String: Any] in
            var item: [String: Any] = [
                "id": c.id.uuidString, "name": c.name, "description": c.description,
                "kind": c.patch == nil ? "draft" : "patch",
                "createdAt": ISO8601DateFormatter().string(from: c.createdAt),
                "conversationId": c.conversationId?.uuidString ?? "",
            ]
            if let patch = c.patch {
                item["find"] = patch.find
                item["replace"] = patch.replace
                item["reason"] = patch.reason
            }
            return item
        }
        return ["candidates": candidates]
    }

    /// 采纳 / 忽略候选——与技能页按钮走同一个 Store 方法（草稿写新技能；补丁
    /// 定点覆盖 + 旧版备份，返回备份路径）。
    static func adoptSkillCandidate(id: String) -> [String: Any] {
        guard let uuid = UUID(uuidString: id),
              let candidate = SkillCandidateStore.shared.candidates.first(where: { $0.id == uuid }) else {
            return ["error": "no such candidate"]
        }
        let outcome = SkillCandidateStore.shared.adoptDetailed(candidate)
        var payload: [String: Any] = ["ok": outcome.ok, "name": candidate.name]
        if let error = outcome.error { payload["error"] = error }
        if let backup = outcome.backupPath { payload["backup"] = backup }
        return payload
    }

    static func discardSkillCandidate(id: String) -> [String: Any] {
        guard let uuid = UUID(uuidString: id),
              let candidate = SkillCandidateStore.shared.candidates.first(where: { $0.id == uuid }) else {
            return ["error": "no such candidate"]
        }
        SkillCandidateStore.shared.discard(candidate)
        return ["ok": true]
    }

    /// 按任务精简工具定义（v0.8.76 批 5）：某个技能的工具集推断结果。评估与技能页用。
    static func scopedToolsForSkill(name: String) -> [String: Any] {
        guard let spec = SkillStore.shared.scopedToolSpec(for: name) else {
            return ["error": "no such skill"]
        }
        var available = Set((BrowserToolProvider.toolDefs + MCPStore.shared.toolDefs).map(\.function.name))
        available.insert("useTools")   // 与 beginToolScope 同口径（见那里的注释）
        let set = ToolScopeCore.toolSet(for: spec, knownTools: available)
        var payload: [String: Any] = [
            "skill": name,
            "declared": spec.declared ?? [],
            "mentioned": ToolScopeCore.bodyMentions(spec.body, knownTools: available).sorted(),
            "history": ToolScopeCore.topHistory(spec.history, knownTools: available).sorted(),
            "totalTools": available.count,
            "slimmed": set != nil,
        ]
        if let set { payload["set"] = set.sorted() }
        return payload
    }

    static func reloadSkills() throws -> [String: Any] {
        SkillStore.shared.reload()
        return ["ok": true, "count": SkillStore.shared.skills.count]
    }

    /// 技能目录下的全部文件（相对路径）：与技能同步的收集是同一份遍历。
    static func skillFilePaths() -> [String] {
        SkillStore.syncFileRecords().map(\.path)
    }

    /// 读技能目录下的一个文件（相对路径）：文本给原文，其余给 base64。
    static func readSkillFile(path: String) -> [String: Any] {
        guard SkillSync.isSafeRelativePath(path) else { return ["error": "unsafe or empty path"] }
        guard let data = try? Data(contentsOf: SkillStore.directory.appendingPathComponent(path)) else {
            return ["error": "no such file"]
        }
        if let text = String(data: data, encoding: .utf8) {
            return ["ok": true, "path": path, "content": text]
        }
        return ["ok": true, "path": path, "dataBase64": data.base64EncodedString()]
    }

    /// 往技能目录写一个文本文件（多文件技能写成 `<name>/SKILL.md`），写完 reload。
    /// 与设置页 / Agent 工具落盘是同一个目录，同步看到的就是它。
    static func writeSkillFile(path: String, content: String) -> [String: Any] {
        let payload = SkillFileSyncPayload(path: path, text: content, dataBase64: nil)
        guard SkillStore.writeSyncedFile(payload, modifiedAt: Date()) else {
            return ["error": "unsafe path or write failed"]
        }
        SkillStore.shared.reload()
        _ = SkillHistoryStore.shared.snapshotIfSkillFile(relativePath: path, content: content)
        return ["ok": true, "path": path]
    }

    /// 从会话提炼技能草稿（v0.7.22 旗舰的桥等价；与面板路径同一服务）。
    /// 默认只回草稿；save=true 时落盘（<name>.md、同名覆盖）并 reload。
    static func distillSkill(window: String?, save: Bool) async throws -> [String: Any] {
        guard let session = resolveSession(window) else { return ["error": "no live agent session"] }
        guard let preference = AppState.live?.aiPreference else { return ["error": "app state not ready"] }
        guard let draft = await SkillDistiller.draft(from: session.messages, preference: preference) else {
            return ["error": "distillation failed (conversation too short or model output unparsable)"]
        }
        var payload: [String: Any] = [
            "ok": true, "saved": false,
            "name": draft.name, "description": draft.description,
            "instructions": draft.instructions,
        ]
        if save {
            let url = SkillStore.directory
                .appendingPathComponent(FilePathing.sanitizeFileName(draft.name) + ".md")
            let markdown = SkillAuthoring.markdown(name: draft.name,
                                                   description: draft.description,
                                                   instructions: draft.instructions)
            do {
                try markdown.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                return ["error": "write failed: \(error.localizedDescription)"]
            }
            SkillStore.shared.reload()
            _ = SkillHistoryStore.shared.snapshot(skillName: draft.name, content: markdown)
            payload["saved"] = true
            payload["path"] = url.path
        }
        return payload
    }

    static func deleteSkill(name: String) throws -> [String: Any] {
        guard let skill = SkillStore.shared.skills.first(where: { $0.name == name }) else {
            return ["error": "no such skill"]
        }
        // 目录技能删整目录（只删 SKILL.md 会留 companion 文件残壳——
        // E2E 实测 notes.txt 残留、目录名占位挡住重导入同名）。
        if let dir = skill.directory {
            try? FileManager.default.removeItem(at: dir)
        } else {
            try? FileManager.default.removeItem(at: skill.url)
        }
        SkillStore.shared.reload()
        return ["ok": true]
    }

    /// Imports a skill from an HTTP(S) raw markdown URL. Blocks briefly
    /// (single fetch) so the caller can assert the result.
    static func importSkill(name: String, url: String) async throws -> [String: Any] {
        guard let url = URL(string: url), url.scheme == "http" || url.scheme == "https" else {
            return ["error": "missing or invalid url"]
        }
        let (data, response) = try await ProxyEnvironment.session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let text = String(data: data, encoding: .utf8), !text.isEmpty else {
            return ["error": "fetch failed"]
        }
        let parsed = SkillStore.parse(text, url: SkillStore.directory.appendingPathComponent("imported.md"))
        let finalName = name.isEmpty ? parsed.name : name
        let file = SkillStore.directory.appendingPathComponent("\(finalName).md")
        try text.write(to: file, atomically: true, encoding: .utf8)
        SkillStore.shared.reload()
        _ = SkillHistoryStore.shared.snapshot(skillName: finalName, content: text)
        return ["ok": true, "name": finalName]
    }

    static func setAgentTaskEnabled(name: String, enabled: Bool?) throws -> [String: Any] {
        guard let task = AgentScheduler.shared.tasks.first(where: { $0.name.lowercased() == name.lowercased() }) else {
            return ["error": "no such task"]
        }
        AgentScheduler.shared.setEnabled(enabled ?? !task.isEnabled, for: task.id)
        return ["ok": true, "name": name, "enabled": enabled ?? !task.isEnabled]
    }

    static func agentRuns(name: String?, count: Int) throws -> [String: Any] {
        var runs = AgentScheduler.shared.runs
        if let name, !name.isEmpty {
            runs = runs.filter { $0.taskName.lowercased() == name.lowercased() }
        }
        let rows = runs.prefix(count).map { r -> [String: Any] in
            [
                "id": r.id.uuidString,
                "task": r.taskName,
                "firedAt": ISO.string(from: r.firedAt),
                "finishedAt": r.finishedAt.map(ISO.string(from:)) ?? "",
                "status": r.status,
                "success": r.success ?? NSNull(),
                "error": r.error ?? "",
                "attempts": r.attempts,
            ]
        }
        return ["runs": Array(rows)]
    }

    static func approvalPolicies() throws -> [String: Any] {
        let rules = ApprovalPolicyStore.shared.rules
        return ["rules": rules.map { r -> [String: Any] in
            let mode = (r.host == nil)
                ? ToolGateCore.mode(of: r.toolName, rules: rules).rawValue
                : r.decision.rawValue
            return ["tool": r.toolName, "decision": r.decision.rawValue,
                    "mode": mode, "host": r.host ?? ""]
        }]
    }

    /// 三态权限（v0.9.22 ②-1）：全局 allow / ask / deny；站点级规则不动。
    static func setApprovalMode(toolName: String, mode: String) throws -> [String: Any] {
        guard let parsed = ToolGateCore.Mode(rawValue: mode) else {
            return ["error": "mode must be allow | ask | deny"]
        }
        guard !toolName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ["error": "missing tool"]
        }
        ApprovalPolicyStore.shared.setToolMode(toolName, parsed)
        return ["ok": true, "tool": toolName, "mode": parsed.rawValue]
    }

    /// 站点工具策略迁移（v0.9.30 ②-1）：export/preview/apply/restore。
    /// 只迁移 host 非空的 allow/deny；apply 不接受自由拼接的最终规则，按
    /// planID 从原内容重算，allow 条目必须显式出现在 selectedAllowEntryIDs。
    private static func approvalTransferPreviewPayload(
        _ preview: ApprovalPolicyTransferCore.Preview) -> [String: Any] {
        let formatter = ISO8601DateFormatter()
        return [
            "ok": true,
            "planID": preview.planID,
            "digest": preview.digest,
            "baseRevision": preview.baseRevision,
            "expiresAt": formatter.string(from: preview.expiresAt),
            "kind": preview.kind.rawValue,
            "new": preview.newCount,
            "conflict": preview.conflictCount,
            "unchanged": preview.unchangedCount,
            "unknownTool": preview.unknownToolCount,
            "invalidHost": preview.invalidHostCount,
            "invalidOther": preview.invalidOtherCount,
            "restore": preview.restoreCount,
            "restoreConflict": preview.restoreConflictCount,
            "selectable": preview.selectableCount,
            "defaultSelectedIDs": preview.defaultSelectedIDs,
            "entries": preview.entries.map { entry -> [String: Any] in
                var row: [String: Any] = [
                    "entryID": entry.entryID,
                    "index": entry.index,
                    "toolName": entry.toolName,
                    "host": entry.host,
                    "classification": entry.classification.rawValue,
                    "selectable": entry.selectable,
                    "defaultSelected": entry.defaultSelected,
                    "before": entry.currentDecision?.rawValue ?? "",
                    "after": entry.resultDecision?.rawValue ?? "",
                    "fileDecision": entry.incomingDecision?.rawValue ?? "",
                    "relaxesAllow": entry.relaxesAllow,
                ]
                if let code = entry.code { row["code"] = code }
                return row
            },
        ]
    }

    private static func policyTransferData(from body: [String: Any])
        -> (data: Data?, error: String?) {
        if let manifest = body["manifest"] {
            guard JSONSerialization.isValidJSONObject(manifest),
                  let data = try? JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys])
            else { return (nil, "manifest must be a JSON object") }
            return (data, nil)
        }
        if let content = body["content"] {
            if let dict = content as? [String: Any], JSONSerialization.isValidJSONObject(dict),
               let data = try? JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys]) {
                return (data, nil)
            }
            if let text = content as? String { return (Data(text.utf8), nil) }
            return (nil, "content must be an object or JSON string")
        }
        if let text = Self.string(body, "text") ?? Self.string(body, "json") {
            return (Data(text.utf8), nil)
        }
        if body["rules"] != nil {
            let version = body["schemaVersion"] ?? ApprovalPolicyTransferCore.schemaVersion
            let wrapped: [String: Any] = ["schemaVersion": version,
                                          "rules": body["rules"] ?? []]
            guard JSONSerialization.isValidJSONObject(wrapped),
                  let data = try? JSONSerialization.data(withJSONObject: wrapped, options: [.sortedKeys])
            else { return (nil, "rules must be an array") }
            return (data, nil)
        }
        if let path = Self.string(body, "path"), !path.isEmpty {
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
               let size = attrs[.size] as? NSNumber,
               size.intValue > ApprovalPolicyTransferCore.maxBytes {
                return (nil, ApprovalPolicyTransferCore.Failure.tooManyBytes.message)
            }
            guard let data = try? Data(contentsOf: url) else {
                return (nil, "could not read rules file")
            }
            return (data, nil)
        }
        return (nil, "provide manifest, content, text/json, rules or path")
    }

    static func approvalPolicyTransfer(body: [String: Any]) async -> [String: Any] {
        let store = ApprovalPolicyStore.shared
        let op = (Self.string(body, "op") ?? "").lowercased()
        switch op {
        case "export":
            let manifest = store.exportPolicyManifest()
            return ["ok": true,
                    "schemaVersion": manifest.schemaVersion,
                    "rules": manifest.rules.map { rule -> [String: Any] in
                        ["toolName": rule.toolName, "host": rule.host, "decision": rule.decision]
                    }]
        case "preview":
            let extracted = policyTransferData(from: body)
            if let error = extracted.error { return ["ok": false, "error": error] }
            guard let data = extracted.data else { return ["ok": false, "error": "rules file required"] }
            switch store.previewPolicyTransfer(data: data) {
            case .failure(let failure):
                return ["ok": false, "code": failure.code, "error": failure.message]
            case .success(let preview):
                return approvalTransferPreviewPayload(preview)
            }
        case "apply":
            guard let planID = Self.string(body, "planID"), !planID.isEmpty else {
                return ["ok": false, "code": "stale-plan", "error": "planID required"]
            }
            func stringList(_ raw: Any?) -> [String]? {
                if raw == nil { return [] }
                if let list = raw as? [String] { return list }
                if let list = raw as? [NSNumber] { return list.map { $0.stringValue } }
                return nil
            }
            guard let selected = stringList(body["selectedEntryIDs"]) else {
                return ["ok": false, "code": "invalid-selection",
                        "error": "selectedEntryIDs must be an array of strings"]
            }
            guard let selectedAllow = stringList(body["selectedAllowEntryIDs"]) else {
                return ["ok": false, "code": "invalid-selection",
                        "error": "selectedAllowEntryIDs must be an array of strings"]
            }
            let outcome = await store.applyPolicyTransfer(
                planID: planID, digest: Self.string(body, "digest"),
                selectedEntryIDs: selected, selectedAllowEntryIDs: selectedAllow)
            if !outcome.ok {
                return ["ok": false, "code": outcome.code ?? "apply-failed",
                        "error": outcome.error ?? "could not apply rules"]
            }
            return ["ok": true,
                    "applied": outcome.applied,
                    "changes": outcome.changes.map { change -> [String: Any] in
                        ["toolName": change.toolName, "host": change.host,
                         "decision": change.resultDecision?.rawValue ?? ""]
                    }]
        case "restore":
            switch store.previewPolicyRestore() {
            case .failure(let failure):
                return ["ok": false, "code": failure.code, "error": failure.message]
            case .success(let preview):
                return approvalTransferPreviewPayload(preview)
            }
        default:
            return ["ok": false, "error": "op must be export | preview | apply | restore"]
        }
    }

    /// 站点 × 工具三态（v0.9.29 ②-1）：ask = 删除 host 覆盖回落全局。
    static func setApprovalSiteMode(toolName: String, host: String,
                                    mode: String) throws -> [String: Any] {
        let name = toolName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return ["ok": false, "error": "missing tool"] }
        guard let parsed = ToolGateCore.Mode(rawValue: mode) else {
            return ["ok": false, "error": "mode must be allow | ask | deny"]
        }
        guard let site = ToolGateCore.normalizedSiteHost(host) else {
            return ["ok": false, "error": "invalid host"]
        }
        let changed = ApprovalPolicyStore.shared.setSiteMode(name, host: site, mode: parsed)
        return ["ok": true, "tool": name, "host": site, "mode": parsed.rawValue,
                "changed": changed]
    }

    static func addApprovalPolicy(toolName: String, decision: String,
                                          host: String? = nil) throws -> [String: Any] {
        guard let d = ApprovalPolicy.Decision(rawValue: decision) else {
            return ["error": "decision must be allow | deny"]
        }
        guard let rule = ApprovalPolicyStore.shared.addRule(
            toolName: toolName, decision: d, host: host) else {
            return ["error": "missing tool"]
        }
        return ["ok": true, "tool": rule.toolName, "decision": decision,
                "host": rule.host ?? ""]
    }

    static func removeApprovalPolicy(toolName: String,
                                             host: String? = nil) throws -> [String: Any] {
        guard ApprovalPolicyStore.shared.removeRules(toolName: toolName, host: host) else {
            return ["error": "no such rule"]
        }
        return ["ok": true, "tool": toolName,
                "host": ApprovalPolicy.normalizeHost(host) ?? ""]
    }

    static func approvalExplanationJSON(_ explanation: ApprovalDecisionCore.Explanation?) -> Any {
        guard let explanation else { return NSNull() }
        var row: [String: Any] = [
            "outcome": explanation.outcome.rawValue,
            "reasonCodes": explanation.reasonCodes.map(\.rawValue),
        ]
        if let value = explanation.effectiveMode { row["effectiveMode"] = value }
        if let value = explanation.policyScope { row["policyScope"] = value }
        if let value = explanation.policyDecision { row["policyDecision"] = value }
        return row
    }

    static func approvalHistory(count: Int) throws -> [String: Any] {
        let rows = ApprovalPolicyStore.shared.history.prefix(count).map { h -> [String: Any] in
            ["tool": h.toolName, "host": h.host ?? "",
             "decision": h.decision, "source": h.source,
             "at": ISO.string(from: h.createdAt),
             "explanation": Self.approvalExplanationJSON(h.explanation)]
        }
        return ["history": Array(rows)]
    }

    /// Arms a real pending approval on the live session (plumbing E2E
    /// without a model turn); resolve it via POST /approvals/resolve.
    static func simulateApproval(_ body: [String: Any]) throws -> [String: Any] {
        guard let session = AgentScheduler.shared.deliveryTarget else {
            return ["error": "no live agent session"]
        }
        let risk: ToolRisk
        switch (Self.string(body, "risk") ?? "dangerous").lowercased() {
        case "readonly": risk = .readonly
        case "sideeffect", "side_effect", "side-effect": risk = .sideEffect
        default: risk = .dangerous
        }
        session.simulateApprovalForTesting(
            tool: Self.string(body, "tool") ?? "readClipboard",
            arguments: Self.string(body, "arguments") ?? "{}",
            risk: risk,
            batchCandidates: body["batchCandidates"] as? Int ?? 0
        )
        return ["ok": true]
    }

    // MARK: - 划词动作（v0.9.23 ③-1）

    @MainActor
    static func selectionActionsPayload() -> [String: Any] {
        let rows: [[String: Any]] = SelectionActionStore.shared.actions.map { action in
            ["id": action.id, "title": action.title, "symbol": action.symbol,
             "prompt": action.prompt, "enabled": action.enabled, "order": action.order,
             "isBuiltin": action.isBuiltin]
        }
        return ["ok": true, "actions": rows, "max": SelectionActionCore.maxActions]
    }

    @MainActor
    static func selectionActionsWrite(_ body: [String: Any]) -> [String: Any] {
        let store = SelectionActionStore.shared
        let op = (Self.string(body, "action") ?? "").lowercased()
        let id = Self.string(body, "id") ?? ""
        var failure: String?
        switch op {
        case "setenabled", "enable", "disable":
            let enabled = (body["enabled"] as? Bool) ?? (op == "enable")
            failure = store.setEnabled(enabled, id: id)
        case "update", "edit":
            guard let current = store.action(id: id) else {
                return ["ok": false, "error": "no such action"]
            }
            var updated = current
            if let title = Self.string(body, "title") { updated.title = title }
            if let symbol = Self.string(body, "symbol") { updated.symbol = symbol }
            if let prompt = Self.string(body, "prompt") { updated.prompt = prompt }
            if let enabled = body["enabled"] as? Bool { updated.enabled = enabled }
            failure = store.update(updated)
        case "add", "addcustom":
            failure = store.addCustom(title: Self.string(body, "title") ?? "",
                                      symbol: Self.string(body, "symbol") ?? "",
                                      prompt: Self.string(body, "prompt") ?? "")
        case "remove", "delete":
            failure = store.remove(id: id)
        case "move":
            let index = (body["index"] as? Int) ?? (body["to"] as? Int) ?? -1
            guard index >= 0 else {
                return ["ok": false, "error": "move needs index (0-based)"]
            }
            failure = store.move(id: id, toIndex: index)
        case "reset":
            store.resetDefaults()
        default:
            return ["ok": false,
                    "error": "action must be setEnabled | update | add | remove | move | reset"]
        }
        if let failure { return ["ok": false, "error": failure] }
        return selectionActionsPayload()
    }
}
