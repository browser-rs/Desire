import Combine
import Foundation

/// 更新后 What's New（v0.8.0）：按构建号只自动弹一次。
///
/// 自动化启动（`--automation`）不自动弹，避免遮住桥/套件的 UI 操作；
/// 桥可显式 `POST /whatsnew/show`。Help 菜单也可随时打开。
@MainActor
final class WhatsNewStore: ObservableObject {
    static let shared = WhatsNewStore()

    @Published var isPresented = false

    private let lastSeenKey = "whatsNew.lastSeen"
    private var claimed = false

    var currentKey: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        return "\(short)(\(build))"
    }

    var versionName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    var hasUnseen: Bool {
        AppPrefs.defaults.string(forKey: lastSeenKey) != currentKey
    }

    /// 上次看过时记录的短版本号（"0.8.96(636)" → "0.8.96"）。
    var lastSeenVersion: String? {
        guard let raw = AppPrefs.defaults.string(forKey: lastSeenKey), !raw.isEmpty else {
            return nil
        }
        return raw.split(separator: "(").first.map(String.init)
    }

    /// 要展示的版本记录：升级时列出"自上次以来"的所有版本（跳过版本也不漏），
    /// 首次安装/已看过时只给当前版本（手动打开时也有内容）。
    var releasesToShow: [WhatsNewCatalog.Release] {
        let catalog = WhatsNewCatalog.releases
        guard let current = catalog.first(where: { $0.version == versionName })
            ?? catalog.first else {
            return []
        }
        guard let last = lastSeenVersion else { return [current] }
        let newer = catalog.filter { WhatsNewCatalog.isVersion($0.version, newerThan: last) }
        return newer.isEmpty ? [current] : newer
    }

    func presentIfNeeded() {
        guard !claimed, hasUnseen else { return }
        // 自动化/CI：别让 sheet 抢焦点（桥与套件照常跑）。
        guard !ProcessInfo.processInfo.arguments.contains("--automation") else { return }
        claimed = true
        isPresented = true
    }

    func show() {
        claimed = true
        isPresented = true
    }

    /// 用户关掉/点 Done：记为已读。Esc/点外部关闭也走这里（onDisappear）。
    func dismiss() {
        isPresented = false
        markSeen()
    }

    func markSeen() {
        AppPrefs.defaults.set(currentKey, forKey: lastSeenKey)
        claimed = true
    }

    /// 测试/重新展示：清掉已读标记。
    func resetForTesting() {
        AppPrefs.defaults.removeObject(forKey: lastSeenKey)
        claimed = false
        isPresented = false
    }
}
