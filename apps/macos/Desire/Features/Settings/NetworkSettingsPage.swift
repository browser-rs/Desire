import SwiftUI

/// 网络设置页：用户代理 + 本地代理（开发用）。两张卡片共用一个滚动容器。
struct NetworkSettingsPage: View {
    var body: some View {
        SettingsContainer {
            ProxySettingsSection()
            LocalProxySettingsSection()
        }
    }
}
