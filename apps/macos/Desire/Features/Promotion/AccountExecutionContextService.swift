import Combine
import Foundation
import WebKit

/// 运营账号执行上下文服务（v0.9.35 A-07）：解析账号绑定、打开显式容器标签、
/// 校验当前页上下文与创建 ephemeral 公共扫描 WebView。所有后台只读检查应经
/// 这里，不允许直接使用活动标签或 `WKWebsiteDataStore.default()` 做账号动作。
@MainActor
enum AccountExecutionContextService {
    struct ScopedTab {
        let tab: Tab
        let context: AccountExecutionContextCore.Context
        let ownsTab: Bool
        let manager: TabManager

        /// 只关闭本服务打开的临时标签（不碰用户已有标签页）。
        func close() {
            guard ownsTab, let index = manager.tabs.firstIndex(where: { $0.id == tab.id }) else { return }
            manager.closeTab(at: index)
        }
    }

    static func resolve(accountID: UUID, targetURL: String,
                        now: Date = Date()) -> Result<(AccountExecutionContextCore.Context, WKWebsiteDataStore), AccountExecutionContextCore.Failure> {
        let account = PromotionStore.shared.accounts.first(where: { $0.id == accountID })
        let session = PromotionAccountSessionStore.shared.session(for: accountID)
        let manager = TabSessionCoordinator.shared.activeTabManager
        guard let session, let store = ContainerStore.shared.dataStore(for: session.containerID) else {
            // 区分未绑定与容器不可用：先让核心按账号/绑定规则给出码。
            let failure: AccountExecutionContextCore.Failure
            switch AccountExecutionContextCore.resolve(account: account, session: session,
                        containerAvailable: false, targetURL: targetURL,
                        guestWindow: manager?.isGuest == true, now: now) {
            case .failure(let f): failure = f
            case .success: failure = .accountContainerUnavailable
            }
            return .failure(failure)
        }
        switch AccountExecutionContextCore.resolve(account: account, session: session,
                    containerAvailable: true, targetURL: targetURL,
                    guestWindow: manager?.isGuest == true, now: now) {
        case .failure(let failure): return .failure(failure)
        case .success(let context): return .success((context, store))
        }
    }

    /// 打开账号专用容器标签页（后台、不选中、不切窗口）。调用方负责 close()。
    static func openScopedTab(accountID: UUID, url: String? = nil,
                              reason: String = "background-check",
                              makeActive: Bool = false,
                              now: Date = Date()) -> Result<ScopedTab, AccountExecutionContextCore.Failure> {
        _ = reason
        let session = PromotionAccountSessionStore.shared.session(for: accountID)
        let target = url ?? session?.composerURL ?? ""
        switch resolve(accountID: accountID, targetURL: target, now: now) {
        case .failure(let failure): return .failure(failure)
        case .success(let pair):
            guard let manager = TabSessionCoordinator.shared.activeTabManager else {
                return .failure(.accountContainerUnavailable)
            }
            let before = Set(manager.tabs.map(\.id))
            manager.addTab(url: target, javaScriptEnabled: true,
                           contentBlocker: AppState.live?.contentBlocker,
                           containerID: session?.containerID,
                           profileDataStore: pair.1, makeActive: false)
            guard let created = manager.tabs.first(where: { !before.contains($0.id) }) else {
                return .failure(.accountContainerUnavailable)
            }
            // addTab 后重新解析一次，确保绑定/账号未在创建标签时变化。
            if let failure = validateTab(pair.0, tab: created) {
                if let index = manager.tabs.firstIndex(where: { $0.id == created.id }) {
                    manager.closeTab(at: index)
                }
                return .failure(failure)
            }
            if makeActive, let index = manager.tabs.firstIndex(where: { $0.id == created.id }) {
                manager.selectTab(at: index)
            }
            return .success(ScopedTab(tab: created, context: pair.0, ownsTab: true, manager: manager))
        }
    }

    static func validate(_ context: AccountExecutionContextCore.Context) -> AccountExecutionContextCore.Failure? {
        guard context.mode == .account else { return nil }
        guard let accountID = context.accountID else { return .accountContextRequired }
        let account = PromotionStore.shared.accounts.first(where: { $0.id == accountID })
        let session = PromotionAccountSessionStore.shared.session(for: accountID)
        let manager = TabSessionCoordinator.shared.activeTabManager
        let containerAvailable = session.flatMap { ContainerStore.shared.dataStore(for: $0.containerID) } != nil
        return AccountExecutionContextCore.validate(context, account: account, session: session,
                    containerAvailable: containerAvailable, currentURL: session?.composerURL,
                    guestWindow: manager?.isGuest == true)
    }

    /// 打开后 waitReady 再校验当前标签页 URL 仍属绑定 origin。
    static func validateTab(_ context: AccountExecutionContextCore.Context,
                            tab: Tab) -> AccountExecutionContextCore.Failure? {
        guard context.mode == .account else { return nil }
        guard let accountID = context.accountID else { return .accountContextRequired }
        let account = PromotionStore.shared.accounts.first(where: { $0.id == accountID })
        let session = PromotionAccountSessionStore.shared.session(for: accountID)
        let manager = TabSessionCoordinator.shared.activeTabManager
        let containerAvailable = session.flatMap { ContainerStore.shared.dataStore(for: $0.containerID) } != nil
        let current = tab.browser.webView.url?.absoluteString ?? tab.urlString
        return AccountExecutionContextCore.validate(context, account: account, session: session,
                    containerAvailable: containerAvailable, currentURL: current,
                    guestWindow: manager?.isGuest == true)
    }

    static func ephemeralContext(now: Date = Date()) -> AccountExecutionContextCore.Context {
        AccountExecutionContextCore.ephemeral(now: now)
    }

    /// 公共只读扫描用非持久 WebView；不读写用户默认 Cookie/存储。
    static func ephemeralWebView(userAgent: String? = nil) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: config)
        if let userAgent, !userAgent.isEmpty { webView.customUserAgent = userAgent }
        return webView
    }
}


@MainActor
extension AccountExecutionContextService {
    /// 只读上下文摘要：不含 Cookie、密码或容器 UUID 原件。
    static func receiptJSON(for context: AccountExecutionContextCore.Context) -> [String: Any] {
        context.bridgeJSON
    }

    /// 按当前绑定解析上下文收据（无绑定/未激活时返回 nil，不回落 default）。
    static func currentReceipt(accountID: UUID, url: String? = nil) -> [String: Any]? {
        let session = PromotionAccountSessionStore.shared.session(for: accountID)
        let target = url ?? session?.composerURL ?? ""
        guard case .success(let pair) = resolve(accountID: accountID, targetURL: target) else { return nil }
        return receiptJSON(for: pair.0)
    }
}
