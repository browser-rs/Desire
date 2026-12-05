import SwiftUI

/// 应用内代理（v0.8.95 件 9）：网页与模型请求共用一份设置。
struct ProxySettingsSection: View {
    @State private var settings = ProxyEnvironment.current
    @State private var testing = false
    @State private var testResult: String?

    var body: some View {
        SettingsContainer {
            SettingsSection(
                title: "Proxy",
                subtitle: "Route web traffic and model requests through a proxy. LAN remote control and media exports stay direct.",
                icon: "network"
            ) {
                SettingsToggleRow(
                    "Use a Proxy",
                    subtitle: "Pages, downloads, model requests and sync. New page loads pick it up; open pages may need a reload.",
                    systemImage: "arrow.triangle.branch",
                    isOn: Binding(get: { settings.enabled },
                                  set: { settings.enabled = $0; persist() })
                )
                SettingsRowDivider()
                SettingsRow("Type", subtitle: "HTTP CONNECT works with most local proxies (Clash, Surge…).") {
                    Picker("", selection: Binding(get: { settings.kind },
                                                  set: { settings.kind = $0; persist() })) {
                        Text("HTTP CONNECT").tag(ProxySettings.Kind.http)
                        Text("SOCKS5").tag(ProxySettings.Kind.socks5)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 220)
                }
                SettingsRowDivider()
                SettingsRow("Host", subtitle: "e.g. 127.0.0.1") {
                    TextField("127.0.0.1", text: Binding(get: { settings.host },
                                                         set: { settings.host = $0; persist() }))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 220)
                }
                SettingsRowDivider()
                SettingsRow("Port", subtitle: "e.g. 10809") {
                    TextField("10809", value: Binding(get: { settings.port },
                                                      set: { settings.port = $0; persist() }),
                              format: .number)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 120)
                }
                SettingsRowDivider()
                SettingsRow("Test", subtitle: testResult ?? "Sends one request through the proxy.") {
                    SettingsCapsuleButton("Test Connection", style: .secondary,
                                          isDisabled: testing || !settings.isValid) {
                        testConnection()
                    }
                }
                SettingsRowDivider()
                Text("No proxy authentication (Network.framework has no credential API). Remote control and media exports stay direct.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func persist() {
        ProxyEnvironment.save(settings)
    }

    private func testConnection() {
        testing = true
        testResult = nil
        var request = URLRequest(url: URL(string: "https://api.github.com/zen")!)
        request.timeoutInterval = 10
        Task {
            do {
                let (_, response) = try await ProxyEnvironment.session.data(for: request)
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                testResult = code == 200 ? "Proxy works (HTTP \(code))." : "Proxy answered HTTP \(code)."
            } catch {
                testResult = "Failed: \(error.localizedDescription)"
            }
            testing = false
        }
    }
}
