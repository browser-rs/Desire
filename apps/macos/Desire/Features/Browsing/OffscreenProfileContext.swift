import Foundation
import WebKit

/// 离屏页面工作的档案上下文（v0.9.3 件 3-1）。
///
/// 定时工作流、页面监视、数据集采集在后台跑，此前一律用
/// `WKWebsiteDataStore.default()`——用户切到 Work 档案后，这些任务仍在默认
/// 档案里跑（抓不到登录页，甚至用错账号）。现在创建时从当前窗口**捕获**
/// 档案/容器，运行时按捕获值构造 webview。
///
/// nil = 维持 Default（旧持久化文件没有这两个字段，行为与今天一致）。
@MainActor
enum OffscreenProfileContext {
    struct Captured: Equatable {
        var profileID: UUID?
        var containerID: UUID?
        static let none = Captured(profileID: nil, containerID: nil)
    }

    /// 当前活跃窗口的档案与选中标签的容器（新建任务时调用）。
    static func current() -> Captured {
        guard let manager = TabSessionCoordinator.shared.activeTabManager else { return .none }
        return Captured(profileID: manager.profileID,
                        containerID: manager.selectedTab?.containerID)
    }

    /// 运行用的数据存储。优先级与标签页一致：有效档案 > 容器 > Default。
    /// 档案已被删除 → 回落 Default（不静默：调用方用 `profileName` 提示）。
    static func dataStore(profileID: UUID?, containerID: UUID?) -> WKWebsiteDataStore {
        if let profileID, ProfileStore.shared.profiles.contains(where: { $0.id == profileID }) {
            return ProfileStore.shared.dataStore(for: profileID)
        }
        if let containerID, let store = ContainerStore.shared.dataStore(for: containerID) {
            return store
        }
        return .default()
    }

    /// 档案显示名；nil = 未指定或档案已删（调用方据此区分两种情况）。
    static func profileName(_ id: UUID?) -> String? {
        guard let id else { return nil }
        return ProfileStore.shared.profiles.first(where: { $0.id == id })?.name
    }

    /// 桥/面板展示用：档案名 + 是否已失效（失效时运行会回落 Default）。
    static func payload(profileID: UUID?, containerID: UUID?) -> [String: Any] {
        let name = profileName(profileID)
        return [
            "profileID": profileID?.uuidString ?? "",
            "profileName": name ?? "",
            "profileMissing": profileID != nil && name == nil,
            "containerID": containerID?.uuidString ?? "",
        ]
    }
}
