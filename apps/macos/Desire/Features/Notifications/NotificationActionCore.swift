import Foundation

/// 通知动作自定义（v0.9.29 ④-1）的纯逻辑：固定 4 个类别 × 8 个动作槽位，
/// 配置只记录被隐藏的动作。持久化/动态重建系统类别在 `NotificationActionStore` /
/// `ProactiveNotificationStore`；路由（`NotificationRouter`）不感知隐藏。
/// 进 tests/run.sh 回归。
nonisolated enum NotificationActionCore {

    enum Category: String, CaseIterable, Codable, Hashable, Sendable {
        case downloadComplete = "DOWNLOAD_COMPLETE"
        case jobComplete = "JOB_COMPLETE"
        case taskFailed = "SCHEDULED_TASK_FAILED"
        case explainerBatchComplete = "EXPLAINER_BATCH_COMPLETE"
    }

    /// 动作标识词表（SHOW_IN_FINDER 跨 DOWNLOAD / EXPLAINER 两类复用，按字符串处理）。
    enum Action: String, CaseIterable, Codable, Hashable, Sendable {
        case openDownload = "OPEN_DOWNLOAD"
        case showInFinder = "SHOW_IN_FINDER"
        case openJobResult = "OPEN_JOB_RESULT"
        case showJobs = "SHOW_JOBS"
        case retryTask = "RETRY_TASK"
        case ignoreTask = "IGNORE_TASK"
        case openFolder = "OPEN_FOLDER"
    }

    struct ActionDescriptor: Equatable, Sendable {
        let id: String
        let titleKey: String
        let foreground: Bool
    }

    struct ActionState: Codable, Equatable, Sendable {
        let id: String
        let enabled: Bool
    }

    struct CategoryState: Codable, Equatable, Sendable {
        let category: String
        let actions: [ActionState]
    }

    /// 固定顺序与前台/后台 options（沿用既有通知行为）。
    static func actions(for category: Category) -> [ActionDescriptor] {
        switch category {
        case .downloadComplete:
            return [
                ActionDescriptor(id: Action.openDownload.rawValue, titleKey: "Open",
                                 foreground: true),
                ActionDescriptor(id: Action.showInFinder.rawValue, titleKey: "Show in Finder",
                                 foreground: false),
            ]
        case .jobComplete:
            return [
                ActionDescriptor(id: Action.openJobResult.rawValue, titleKey: "Open Result",
                                 foreground: true),
                ActionDescriptor(id: Action.showJobs.rawValue, titleKey: "Show Jobs",
                                 foreground: true),
            ]
        case .taskFailed:
            return [
                ActionDescriptor(id: Action.retryTask.rawValue, titleKey: "Retry",
                                 foreground: true),
                ActionDescriptor(id: Action.ignoreTask.rawValue, titleKey: "Ignore",
                                 foreground: false),
            ]
        case .explainerBatchComplete:
            return [
                ActionDescriptor(id: Action.openFolder.rawValue, titleKey: "Open Folder",
                                 foreground: true),
                ActionDescriptor(id: Action.showInFinder.rawValue, titleKey: "Show in Finder",
                                 foreground: false),
            ]
        }
    }

    /// 持久化形态：hidden[category] = 隐藏的 action id 列表。Optional + decodeIfPresent
    /// 保证旧配置/损坏配置都安全回落为全开。
    struct Config: Codable, Equatable, Sendable {
        var hidden: [String: [String]]? = nil

        init(hidden: [String: [String]]? = nil) {
            self.hidden = hidden
        }

        private enum CodingKeys: String, CodingKey {
            case hidden
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            hidden = try container.decodeIfPresent([String: [String]].self, forKey: .hidden)
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encodeIfPresent(hidden, forKey: .hidden)
        }

        /// 只保留合法 category/action，去重排序；空类别丢弃、全空回到 nil。
        func normalized() -> Config {
            var cleaned: [String: [String]] = [:]
            for category in Category.allCases {
                let valid = Set(actions(for: category).map(\.id))
                let hiddenIDs = Set((hidden?[category.rawValue] ?? []).filter { valid.contains($0) })
                if !hiddenIDs.isEmpty {
                    cleaned[category.rawValue] = hiddenIDs.sorted()
                }
            }
            return Config(hidden: cleaned.isEmpty ? nil : cleaned)
        }
    }

    static func reset() -> Config {
        Config()
    }

    static func isEnabled(category: Category, action: Action, config: Config) -> Bool {
        guard actions(for: category).contains(where: { $0.id == action.rawValue }) else {
            return false
        }
        let hidden = config.normalized().hidden?[category.rawValue] ?? []
        return !hidden.contains(action.rawValue)
    }

    static func enabledActions(category: Category, config: Config) -> [ActionDescriptor] {
        let hidden = Set(config.normalized().hidden?[category.rawValue] ?? [])
        return actions(for: category).filter { !hidden.contains($0.id) }
    }

    static func enabledActionIDs(category: Category, config: Config) -> [String] {
        enabledActions(category: category, config: config).map(\.id)
    }

    /// 非法 category/action（包括动作不属于该类别）返回 nil，不改配置。
    static func setting(config: Config, category: Category,
                        action: Action, enabled: Bool) -> Config? {
        guard actions(for: category).contains(where: { $0.id == action.rawValue }) else {
            return nil
        }
        let normalized = config.normalized()
        var hidden = normalized.hidden ?? [:]
        var hiddenIDs = Set(hidden[category.rawValue] ?? [])
        if enabled {
            hiddenIDs.remove(action.rawValue)
        } else {
            hiddenIDs.insert(action.rawValue)
        }
        if hiddenIDs.isEmpty {
            hidden.removeValue(forKey: category.rawValue)
        } else {
            hidden[category.rawValue] = hiddenIDs.sorted()
        }
        return Config(hidden: hidden.isEmpty ? nil : hidden)
    }

    /// bridge/UI 展示：固定类别顺序，每类固定动作顺序，带 enabled 状态。
    static func describe(config: Config) -> [CategoryState] {
        let normalized = config.normalized()
        return Category.allCases.map { category in
            let hidden = Set(normalized.hidden?[category.rawValue] ?? [])
            return CategoryState(
                category: category.rawValue,
                actions: actions(for: category).map {
                    ActionState(id: $0.id, enabled: !hidden.contains($0.id))
                })
        }
    }

    static func decode(_ data: Data?) -> Config {
        guard let data, !data.isEmpty,
              let decoded = try? JSONDecoder().decode(Config.self, from: data) else {
            return Config()
        }
        return decoded.normalized()
    }

    static func encode(_ config: Config) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(config.normalized())) ?? Data("{}".utf8)
    }
}
