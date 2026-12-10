import SwiftUI

/// 本地代理 + HTTPS 检查（开发用）。放在设置 › 网络，紧挨用户代理。
///
/// 本地代理本身由响应式栏的“网络条件”菜单快捷开关；这里补上规则、HTTPS 检查
/// 与本地 CA 的管理。信任安装会弹系统授权窗，只在用户点按时发生。
struct LocalProxySettingsSection: View {
    @State private var settings = LocalProxyStore.load()
    @State private var caPresent = false
    @State private var caTrusted = false
    @State private var busy = false
    @State private var message: String?
    @State private var throttleText = ""
    @State private var blockText = ""
    @State private var allowText = ""
    @State private var hostsText = ""
    @State private var excludeText = ""
    @State private var showMocks = false
    @State private var showInspector = false
    @State private var showHeaders = false
    @State private var breakpointText = ""

    var body: some View {
        SettingsSection(
            title: "Local Proxy",
            subtitle: "Throttle page loads, block hosts and record traffic. Runs a local proxy in front of WebKit; the responsive design bar has quick presets.",
            icon: "speedometer"
        ) {
            SettingsToggleRow(
                "Enable Local Proxy",
                subtitle: "New page loads use it; reload open pages.",
                systemImage: "point.3.connected.trianglepath.dotted",
                isOn: Binding(get: { settings.enabled },
                              set: { settings.enabled = $0; persist() })
            )
            SettingsRowDivider()
            SettingsRow("Network Preset", subtitle: "Bandwidth and latency applied to proxied traffic.") {
                Picker("", selection: Binding(get: { settings.preset },
                                              set: { settings.preset = $0; persist() })) {
                    Text("Off").tag(LocalProxySettings.Preset.off)
                    Text("Slow 3G").tag(LocalProxySettings.Preset.slow3G)
                    Text("Fast 3G").tag(LocalProxySettings.Preset.fast3G)
                    Text("Wi-Fi").tag(LocalProxySettings.Preset.wifi)
                    Text("Custom").tag(LocalProxySettings.Preset.custom)
                }
                .labelsHidden()
                .frame(width: 150)
            }
            SettingsRowDivider()
            SettingsRow(
                "Secure DNS",
                subtitle: "DoH via this local proxy. Only proxied traffic is covered; loopback/private hosts bypass the proxy and direct pages still use system DNS."
            ) {
                Picker("", selection: Binding(
                    get: { settings.secureDNS },
                    set: { settings.secureDNS = $0; persist() })) {
                    ForEach(LocalProxySettings.SecureDNS.allCases, id: \.rawValue) { dns in
                        Text(dns.title).tag(dns)
                    }
                }
                .labelsHidden()
                .frame(width: 150)
                .help(String(localized: "Choose the DNS resolver used for proxied traffic"))
            }
            if settings.secureDNS == .custom {
                SettingsRowDivider()
                SettingsRow("DoH URL", subtitle: "Must be an https:// DoH endpoint; the host is resolved once at startup.") {
                    TextField("https://dns.example/dns-query", text: Binding(
                        get: { settings.customDoHURL },
                        set: { settings.customDoHURL = $0 }))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 260)
                        .onSubmit { persist() }
                }
            }
            SettingsRowDivider()
            SettingsRow("Traffic Inspector", subtitle: "Requests, hosts, blocks and mocks.") {
                SettingsCapsuleButton("Open…", style: .secondary) { showInspector = true }
            }
            SettingsRowDivider()
            SettingsRow("Breakpoint Rules", subtitle: "Pause HTTPS requests whose URL contains the text; decide in the inspector or with the agent.") {
                HStack(spacing: 6) {
                    TextField("/api/", text: $breakpointText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 200)
                        .onSubmit { addBreakpoint() }
                    Button("Add") { addBreakpoint() }
                }
            }
            if !settings.breakpoints.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(settings.breakpoints) { rule in
                        HStack(spacing: 8) {
                            Text(rule.pattern)
                                .font(.system(size: 11, design: .monospaced))
                            if !rule.methods.isEmpty {
                                Text(rule.methods.joined(separator: ","))
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button {
                                settings.breakpoints.removeAll { $0.id == rule.id }
                                persist()
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(.red)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.leading, 12)
                .padding(.bottom, 4)
            }
            SettingsRowDivider()
            SettingsRow("Throttle Hosts", subtitle: "Comma-separated; empty applies to every host.") {
                TextField("example.com", text: $throttleText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 240)
                    .onSubmit { commitHosts() }
            }
            SettingsRowDivider()
            SettingsRow("Blocked Hosts", subtitle: "Comma-separated; subdomains match too.") {
                TextField("ads.example.com", text: $blockText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 240)
                    .onSubmit { commitHosts() }
            }
            SettingsRowDivider()
            SettingsRow("Allowed Hosts", subtitle: "When set, only these hosts pass.") {
                TextField("example.com", text: $allowText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 240)
                    .onSubmit { commitHosts() }
            }
        }

        SettingsSection(
            title: "HTTPS Inspection",
            subtitle: "Terminate TLS with a local CA to mock responses, override request headers and log URLs. Only use it on devices you control.",
            icon: "lock.trianglebadge.exclamationmark"
        ) {
            SettingsToggleRow(
                "Inspect HTTPS",
                subtitle: "Apps that pin certificates will fail while this is on.",
                systemImage: "exclamationmark.shield",
                isOn: Binding(get: { settings.httpsInspection }, set: setInspection)
            )
            SettingsRowDivider()
            SettingsRow("Local CA", subtitle: caSubtitle) {
                HStack(spacing: 8) {
                    if !caPresent {
                        SettingsCapsuleButton("Create CA", style: .secondary, isDisabled: busy) {
                            createCA()
                        }
                    } else if !caTrusted {
                        SettingsCapsuleButton("Trust…", style: .prominent, isDisabled: busy) {
                            installTrust()
                        }
                    } else {
                        SettingsCapsuleButton("Remove Trust", style: .secondary, isDisabled: busy) {
                            removeTrust()
                        }
                    }
                    if caPresent {
                        SettingsCapsuleButton("Delete", style: .destructive, isDisabled: busy) {
                            deleteCA()
                        }
                    }
                }
            }
            SettingsRowDivider()
            SettingsRow("Inspect Hosts", subtitle: "Comma-separated; empty inspects every host.") {
                TextField("example.com, api.example.com", text: $hostsText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 240)
                    .onSubmit { commitHosts() }
            }
            SettingsRowDivider()
            SettingsRow("Excluded Hosts", subtitle: "Comma-separated; these hosts are tunneled without inspection.") {
                TextField("bank.example", text: $excludeText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 240)
                    .onSubmit { commitHosts() }
            }
            SettingsRowDivider()
            SettingsRow("Response Mocks", subtitle: mockSummary) {
                SettingsCapsuleButton("Edit…", style: .secondary) { showMocks = true }
            }
            SettingsRowDivider()
            SettingsRow("Request Headers", subtitle: headerSummary) {
                SettingsCapsuleButton("Edit…", style: .secondary) { showHeaders = true }
            }
            if let message {
                SettingsRowDivider()
                Text(message)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            SettingsRowDivider()
            Text("The private key stays in the Keychain. Remove trust when you are done inspecting.")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
        }
        .onAppear {
            throttleText = settings.throttleHosts.joined(separator: ", ")
            blockText = settings.blockHosts.joined(separator: ", ")
            allowText = settings.allowHosts.joined(separator: ", ")
            hostsText = settings.mitmHosts.joined(separator: ", ")
            excludeText = settings.mitmExcludeHosts.joined(separator: ", ")
            refreshCA()
        }
        .sheet(isPresented: $showMocks) {
            MockRulesEditor(rules: settings.mocks) { rules in
                settings.mocks = rules
                persist()
            }
        }
        .sheet(isPresented: $showHeaders) {
            HeaderRulesEditor(rules: settings.requestHeaders) { rules in
                settings.requestHeaders = rules
                persist()
            }
        }
        .sheet(isPresented: $showInspector) {
            NetworkInspectorView()
        }
    }

    private var caSubtitle: String {
        if busy { return "Working…" }
        if !caPresent { return "Not created. Create one, then trust it in the system." }
        return caTrusted ? "Trusted for this user." : "Created, but not trusted yet."
    }

    private var mockSummary: String {
        "Match requests by URL and answer without hitting the origin."
    }

    private var headerSummary: String {
        "Override request headers before they reach the origin."
    }

    private func addBreakpoint() {
        let pattern = breakpointText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pattern.isEmpty else { return }
        settings.breakpoints.append(LocalProxySettings.BreakpointRule(pattern: pattern))
        breakpointText = ""
        persist()
    }

    private func persist() {
        LocalProxyStore.save(settings)
        Task { await LocalProxy.shared.update(settings) }
    }

    private func commitHosts() {
        settings.throttleHosts = split(throttleText)
        settings.blockHosts = split(blockText)
        settings.allowHosts = split(allowText)
        settings.mitmHosts = split(hostsText)
        settings.mitmExcludeHosts = split(excludeText)
        persist()
    }

    private func split(_ text: String) -> [String] {
        text.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private func setInspection(_ value: Bool) {
        guard value else {
            settings.httpsInspection = false
            persist()
            return
        }
        guard caPresent, caTrusted else {
            message = "Create and trust the local CA first."
            return
        }
        settings.httpsInspection = true
        persist()
    }

    private func refreshCA() {
        caPresent = MitmCAStore.load() != nil
        guard caPresent else {
            caTrusted = false
            return
        }
        Task {
            caTrusted = await Task.detached { MitmCAStore.isTrusted() }.value
        }
    }

    private func createCA() {
        busy = true
        message = nil
        Task {
            do {
                _ = try await MitmCAStore.generate()
                message = "Local CA created. Trust it to start inspecting."
            } catch {
                message = "\(error)"
            }
            busy = false
            refreshCA()
        }
    }

    private func installTrust() {
        busy = true
        message = nil
        Task {
            let error = await Task.detached { MitmCAStore.installTrust() }.value
            busy = false
            message = error ?? "Local CA trusted."
            refreshCA()
        }
    }

    private func removeTrust() {
        busy = true
        message = nil
        Task {
            let error = await Task.detached { MitmCAStore.removeTrust() }.value
            busy = false
            message = error ?? "Trust removed."
            refreshCA()
        }
    }

    private func deleteCA() {
        busy = true
        message = nil
        Task {
            _ = await Task.detached { MitmCAStore.removeTrust() }.value
            MitmCAStore.delete()
            settings.httpsInspection = false
            busy = false
            message = "Local CA deleted."
            persist()
            refreshCA()
        }
    }
}
