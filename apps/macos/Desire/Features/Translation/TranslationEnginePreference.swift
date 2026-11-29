import Foundation

/// 翻译默认引擎偏好（v0.8.87 批 1）：`system` = Apple 端上翻译（零 token/
/// 离线，默认）；`ai` = 自研双语管线（高质量，走模型）。
/// 读 `AppPrefs.defaults`（隔离实例下自动落到独立偏好域）。
nonisolated enum TranslationEnginePreference {
    static let key = "translation.defaultEngine"
    static let system = "system"
    static let ai = "ai"

    static var current: String {
        let raw = AppPrefs.defaults.string(forKey: key)?.lowercased()
        return raw == ai ? ai : system
    }

    static func set(_ value: String) {
        AppPrefs.defaults.set(value == ai ? ai : system, forKey: key)
    }
}
