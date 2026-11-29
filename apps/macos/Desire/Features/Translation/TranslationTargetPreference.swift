import Foundation

/// 翻译目标语言偏好（v0.8.87）：默认跟随系统；也可固定为常用语言。
/// 网页 / 划词 / Agent 文本翻译共用；Reader/电子书有各自的按书目标选择。
nonisolated enum TranslationTargetPreference {
    static let key = "translation.targetLanguage"
    static let system = "system"
    static let options = ["system", "zh-Hans", "zh-Hant", "en", "ja"]

    static var current: String {
        let raw = AppPrefs.defaults.string(forKey: key) ?? system
        return options.contains(raw) ? raw : system
    }

    /// nil = 跟随系统语言。
    static var fixedIdentifier: String? {
        current == system ? nil : current
    }

    static func set(_ value: String) {
        AppPrefs.defaults.set(options.contains(value) ? value : system, forKey: key)
    }
}
