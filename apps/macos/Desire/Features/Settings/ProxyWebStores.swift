import Foundation
import Network
import WebKit

/// 把代理设置套到所有 `WKWebsiteDataStore`（v0.8.95 件 9）。
///
/// 网页侧只有这一个公开入口：`proxyConfigurations` 作用于该 store 上的所有
/// WKWebView。SDK 明确写了**改它会中断该 store 上正在进行的网络操作**，所以
/// 设置变化对已开的页面是"下一次加载生效"（文案里写清楚）。
@MainActor
enum ProxyWebStores {
    private final class WeakStore {
        weak var value: WKWebsiteDataStore?
        init(_ value: WKWebsiteDataStore) { self.value = value }
    }

    private static var stores: [WeakStore] = []

    /// 每个新建的 store 都登记（默认、无痕、网页应用、多档案）。
    static func register(_ store: WKWebsiteDataStore) {
        if !stores.contains(where: { $0.value === store }) {
            stores.append(WeakStore(store))
        }
        apply(to: store)
    }

    /// 诊断（桥 /settings/proxy 用）：登记了几个 store、其中几个带着代理配置。
    static var debugSummary: [String: Any] {
        stores.removeAll { $0.value == nil }
        let configured = stores.filter { ($0.value?.proxyConfigurations.count ?? 0) > 0 }.count
        return ["stores": stores.count, "configured": configured]
    }

    static func applyAll() {
        stores.removeAll { $0.value == nil }
        for entry in stores {
            if let store = entry.value { apply(to: store) }
        }
    }

    private static func apply(to store: WKWebsiteDataStore) {
        // 本地代理（批 3a）优先：它自己再串联用户代理。
        if LocalProxy.shared.isRunning, let port = LocalProxy.shared.port,
           let endpointPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) {
            let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host("127.0.0.1"), port: endpointPort)
            store.proxyConfigurations = [ProxyConfiguration(httpCONNECTProxy: endpoint)]
            return
        }
        let settings = ProxyEnvironment.current
        guard settings.isValid else {
            store.proxyConfigurations = []
            return
        }
        guard let port = NWEndpoint.Port(rawValue: UInt16(settings.port)) else { return }
        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(settings.trimmedHost), port: port)
        switch settings.kind {
        case .http:
            store.proxyConfigurations = [ProxyConfiguration(httpCONNECTProxy: endpoint)]
        case .socks5:
            store.proxyConfigurations = [ProxyConfiguration(socksv5Proxy: endpoint)]
        }
    }
}
