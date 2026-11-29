#if DEBUG
import Foundation

/// **E2E 假翻译引擎**（DEBUG-only，v0.8.87）：系统语言包未安装时，用它验证
/// 块收集/回填、缓存、术语占位、回退与 Agent 流程。**不是产品翻译**——只有
/// bridge `POST /translate/mock {"enabled": true}` 打开时才生效，重启即关。
@MainActor
enum SystemTranslationMock {
    private(set) static var enabled = false

    static func setEnabled(_ on: Bool) { enabled = on }

    /// 返回带中文标记的"译文"；占位符原样保留，交给 restore 回填。
    static func translate(_ texts: [String]) async throws -> [String] {
        try? await Task.sleep(nanoseconds: 30_000_000)
        return texts.map { "【译】" + $0 }
    }
}
#endif
