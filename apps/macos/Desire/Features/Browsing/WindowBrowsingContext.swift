import Combine
import Foundation
import WebKit
import os

/// Window-owned browsing identity. The context is the migration seam between
/// the process-wide AppState and genuinely window-scoped browser state.
@MainActor
final class WindowBrowsingContext: ObservableObject {
    let windowID: UUID
    /// 访客窗口（v0.9.9 ①-2）：不继承档案，所有标签共享临时 store。
    let isGuest: Bool
    /// manager 唯一实例（init 建一次，不替换）——观察经下面的转发上达。
    let tabManager: TabManager
    private var managerObservation: AnyCancellable?

    @Published private(set) var profileID: UUID?
    var sessionKey: String? {
        get { tabManager.sessionKey }
        set { tabManager.sessionKey = newValue }
    }

    var profileDataStore: WKWebsiteDataStore {
        ProfileStore.shared.dataStore(for: profileID)
    }

    init(windowID: UUID? = nil, profileID: UUID? = nil) {
        let resolvedWindowID = windowID ?? UUID()
        self.windowID = resolvedWindowID
        self.isGuest = WindowRoleRegistry.shared.consumeGuestWindow(resolvedWindowID)
        let pendingProfile = isGuest ? nil : WindowRoleRegistry.shared.consumePendingProfile()
        let pendingProfileID: UUID?
        switch pendingProfile {
        case .profile(let id): pendingProfileID = id
        case .defaultProfile: pendingProfileID = nil
        case nil: pendingProfileID = profileID ?? ProfileStore.shared.activeProfileID
        }
        let resolvedProfileID = isGuest ? nil : pendingProfileID
        self.profileID = resolvedProfileID
        let manager = TabManager()
        manager.profileID = resolvedProfileID
        if isGuest {
            let store = WKWebsiteDataStore.nonPersistent()
            ProxyWebStores.register(store)
            manager.isGuest = true
            manager.guestDataStore = store
            manager.profileDataStore = store
        } else {
            manager.profileDataStore = ProfileStore.shared.dataStore(for: resolvedProfileID)
        }
        self.tabManager = manager
        managerObservation = manager.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
    }

    func setProfile(_ id: UUID?) {
        guard !isGuest else { return }
        profileID = id
        tabManager.profileID = id
        tabManager.profileDataStore = profileDataStore
    }

    /// 关窗/结束访客会话：清空共享临时 store 并忘掉内存标记；失败只记日志。
    func endGuestSession() {
        guard isGuest else { return }
        let store = tabManager.guestDataStore ?? .nonPersistent()
        store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                         modifiedSince: .distantPast) { }
        WindowRoleRegistry.shared.forgetGuestSession(tabManager.sessionKey)
        tabManager.guestDataStore = nil
    }
    
    /// 仅供观察链：manager 的变化经本 context 转发给 @ObservedObject windowContext。
    var objectWillChangeProxy: ObservableObjectPublisher { objectWillChange }
}
