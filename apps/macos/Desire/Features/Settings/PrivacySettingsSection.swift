import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers
import WebKit

struct PrivacySettingsStoreSection: View {
    @ObservedObject var settings: Settings
    @ObservedObject var contentBlocker: ContentBlockerStore
    @ObservedObject var permissionStore: PermissionStore
    @ObservedObject var historyStore: HistoryStore
    @ObservedObject var privacyModeStore: PrivacyModeStore
    @ObservedObject var videoAdBlocker: VideoAdBlocker
    @ObservedObject private var clearOnQuit = ClearOnQuitStore.shared

    /// 历史自动保留天数（v0.8.81 批 2；0 = 永久）。
    @AppStorage("historyRetentionDays", store: AppPrefs.defaults) private var historyRetentionDays = 0
    /// 首次进入隐私分区的一句引导（v0.8.83）。
    @AppStorage("hint.privacy.seen", store: AppPrefs.defaults) private var privacyHintSeen = false
    @State private var showPrivacyScope = false

    var body: some View {
        SettingsContainer {
            if !privacyHintSeen {
                SettingsHintBanner(
                    icon: "hand.raised",
                    text: "Permissions are per-site. Open a site's lock menu to review camera, microphone, location and notifications; changes apply immediately.",
                    onDismiss: { privacyHintSeen = true })
            }
            SettingsSection(
                title: String(localized: "Where These Settings Apply"),
                subtitle: String(localized: "See which WebView types use each privacy control and when changes take effect."),
                icon: "square.grid.3x3"
            ) {
                HStack {
                    Spacer()
                    Button(String(localized: "Open Privacy Scope…")) { showPrivacyScope = true }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("privacy.scope.open")
                    Spacer()
                }
                .padding(.vertical, 6)
            }

            // MARK: - History retention（v0.8.81 批 2）

            SettingsSection(
                title: String(localized: "History Retention"),
                subtitle: String(localized: "Automatically delete browsing history older than this period. 0 keeps everything."),
                icon: "clock.arrow.circlepath"
            ) {
                SettingsRow(
                    String(localized: "Keep history"),
                    subtitle: historyRetentionDays == 0
                        ? String(localized: "Forever")
                        : String(format: String(localized: "%lld days"), historyRetentionDays),
                    systemImage: "calendar"
                ) {
                    HStack(spacing: 8) {
                        Stepper(value: $historyRetentionDays, in: 0...3650, step: 30) {
                            EmptyView()
                        }
                        .labelsHidden()
                        if historyRetentionDays > 0 {
                            Button(String(localized: "Apply now")) {
                                historyStore.removeAll(before: Date().addingTimeInterval(
                                    -Double(historyRetentionDays) * 86_400))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
            }

            // MARK: - Web Content

            FilterListsSection()

            SafeBrowsingSettingsSection()

            SettingsSection(
                title: "Web Content",
                subtitle: "Control how scripts, ads, and tracking behave on every site.",
                icon: "globe"
            ) {
                VStack(spacing: 0) {
                    SettingsToggleRow(
                        "Enable JavaScript",
                        subtitle: "Required for most modern sites to work.",
                        systemImage: "curlybraces",
                        isOn: $settings.isJavaScriptEnabled
                    )
                    SettingsRowDivider()

                    SettingsToggleRow(
                        "Block Ads",
                        subtitle: "Block intrusive ad requests using the content blocker.",
                        systemImage: "rectangle.slash",
                        isOn: $contentBlocker.isBlockingEnabled
                    )
                    SettingsRowDivider()

                    SettingsToggleRow(
                        "Block Pop-ups",
                        subtitle: "Block windows a page opens without a click, like Safari. A site that opens its sign-in window only after its server answers may be blocked — allow it from the site panel. Applies to open tabs right away.",
                        systemImage: "arrow.up.forward.square",
                        isOn: $settings.blockGesturelessPopups
                    )
                    SettingsRowDivider()
                    SettingsToggleRow(
                        "Tracking Protection",
                        subtitle: "Block known trackers and analytics.",
                        systemImage: "eye.slash",
                        isOn: $contentBlocker.isTrackingEnabled
                    )
                    SettingsRowDivider()
                    SettingsToggleRow(
                        "Global Privacy Control",
                        subtitle: "Tell sites not to sell or share your data (navigator.globalPrivacyControl). On macOS 27+ the Sec-GPC: 1 request header is sent too. Applies to new tabs.",
                        systemImage: "hand.raised.slash",
                        isOn: $settings.sendGlobalPrivacyControl
                    )
                    SettingsRowDivider()
                    SettingsToggleRow(
                        "Disable WebRTC",
                        subtitle: "Remove RTCPeerConnection and block camera, microphone and screen capture in the main page and iframes. May break web calls; applies to new tabs. This is a JavaScript-level block, not a network kill switch.",
                        systemImage: "video.slash",
                        isOn: Binding(
                            get: { privacyModeStore.state.disableWebRTC },
                            set: { privacyModeStore.state.disableWebRTC = $0 })
                    )
                    SettingsRowDivider()

                    // Cookie 弹窗自动处理（0.6.5）：分段三档，默认关。
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.seal")
                                .foregroundStyle(.secondary)
                            Text("Cookie Banner Auto-Handling")
                            Spacer()
                            Picker("", selection: $settings.cookieBannerPolicy) {
                                Text("Off").tag("off")
                                Text("Reject All").tag("reject")
                                Text("Accept All").tag("accept")
                            }
                            .labelsHidden()
                            .frame(width: 130)
                        }
                        Text("Auto-click the reject/accept button on known consent banners (OneTrust, CookieBot and common banner patterns). Applied to new page loads.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                    SettingsRowDivider()

                    SettingsToggleRow(
                        "HTTPS Upgrade",
                        subtitle: "Try to upgrade HTTP requests to HTTPS automatically.",
                        systemImage: "lock.shield",
                        isOn: $settings.httpsUpgradeEnabled
                    )
                    SettingsRowDivider()

                    // 严格 HTTPS-only（v0.8.80）：升级失败不再自动回退 HTTP。
                    SettingsToggleRow(
                        "HTTPS-Only Mode",
                        subtitle: "Never fall back to HTTP when the secure connection fails. The error page offers an explicit continue button.",
                        systemImage: "lock.trianglebadge.exclamationmark",
                        isOn: $settings.httpsOnlyMode
                    )
                    SettingsRowDivider()

                    // 站点通知权限的边界如实说明（v0.9.8 件 ①-1：运行期通知桥）。
                    SettingsRow(
                        "Website Notifications",
                        subtitle: "Pages can ask per site from the lock menu. Notifications are delivered only while Desire is running; background push is not supported.",
                        systemImage: "bell"
                    ) { EmptyView() }
                }
            }

            // MARK: - Cookies

            SettingsSection(
                title: "Cookies",
                subtitle: "Decide which cookies Desire accepts and view individual ones.",
                icon: "tray.full"
            ) {
                VStack(spacing: 0) {
                    SettingsPickerRow(
                        "Cookie Policy",
                        subtitle: "WebKit blocks third-party cookies by default; these options control first-party/all cookies. Tracking Protection adds known-tracker rules.",
                        systemImage: "tray.full",
                        selection: $privacyModeStore.cookieAcceptPolicy,
                        options: CookieAcceptPolicy.allCases,
                        label: { $0.displayName }
                    )
                    SettingsRowDivider()

                    SettingsRow(
                        "Manage Cookies",
                        subtitle: "View and delete individual cookies stored on this Mac.",
                        systemImage: "list.bullet.rectangle.portrait"
                    ) {
                        CookieManageButton()
                    }
                }
            }

            // MARK: - Suggestions

            SettingsSection(
                title: "Suggestions",
                subtitle: "What Desire sends to the search engine as you type.",
                icon: "text.magnifyingglass"
            ) {
                VStack(spacing: 0) {
                    SettingsToggleRow(
                        "Show Search Suggestions",
                        subtitle: "Input is sent to the search engine for live suggestions.",
                        systemImage: "text.magnifyingglass",
                        isOn: $settings.showSearchSuggestions
                    )
                    SettingsRowDivider()

                    SettingsToggleRow(
                        "Link Preview",
                        subtitle: "Show the target URL at the bottom when hovering over a link.",
                        systemImage: "link",
                        isOn: $settings.showLinkPreview
                    )
                }
            }

            // MARK: - Website Data

            SiteDataSection()

            // MARK: - Permissions

            PrivacyDashboardSection(
                permissionStore: permissionStore,
                contentBlocker: contentBlocker,
                videoAdBlocker: videoAdBlocker
            )

            // MARK: - Clear Data

            ClearBrowsingDataSection(historyStore: historyStore)

            // 退出时自动清除（v0.9.22 ①-2）：退出前执行；被强杀/超时则下次启动补清。
            SettingsSection(
                title: "Clear When Quitting",
                subtitle: "Removes the selected data when Desire quits. If quitting is interrupted, the next launch finishes the job.",
                icon: "power"
            ) {
                VStack(spacing: 0) {
                    ForEach(Array(ClearOnQuitCore.Scope.allCases.enumerated()),
                            id: \.offset) { index, scope in
                        if index > 0 { SettingsRowDivider() }
                        SettingsToggleRow(
                            scope.title,
                            subtitle: Self.clearOnQuitSubtitle(scope),
                            systemImage: Self.clearOnQuitIcon(scope),
                            isOn: Binding(
                                get: { clearOnQuit.scopes.contains(scope) },
                                set: { clearOnQuit.set(scope, enabled: $0) }))
                    }
                }
            }
        }
        .sheet(isPresented: $showPrivacyScope) {
            PrivacyScopeSheet()
        }
    }

    private static func clearOnQuitIcon(_ scope: ClearOnQuitCore.Scope) -> String {
        switch scope {
        case .cookies: "tray.full"
        case .cache: "internaldrive"
        case .localStorage: "externaldrive"
        case .indexedDB: "cylinder.split.1x2"
        case .sessionStorage: "rectangle.stack"
        }
    }

    private static func clearOnQuitSubtitle(_ scope: ClearOnQuitCore.Scope) -> String {
        switch scope {
        case .cookies: String(localized: "Sign-out state for every site.")
        case .cache: String(localized: "Cached files.")
        case .localStorage: String(localized: "Site preferences kept on this Mac.")
        case .indexedDB: String(localized: "Site databases.")
        case .sessionStorage: String(localized: "Per-tab storage.")
        }
    }

}

// MARK: - Clear Browsing Data (v0.9.45 B-16)

private extension Notification.Name {
    static let browsingDataCleared = Notification.Name("desire.browsingDataCleared")
}

/// Settings → Privacy → Clear Browsing Data：按目标作用域（Default / Profile /
/// Container / Web App）解析 WebKit store，历史只跟随 Default/Profile 清除；
/// 容器/WebApp 明确跳过，共享会话与超时均如实提示，不静默回落 Default。
private struct ClearBrowsingDataSection: View {
    @ObservedObject var historyStore: HistoryStore
    @ObservedObject private var profileStore = ProfileStore.shared
    @ObservedObject private var containerStore = ContainerStore.shared
    @ObservedObject private var webAppStore = WebAppStore.shared
    @ObservedObject private var service = BrowsingDataClearService.shared

    @State private var clearScope: BrowsingDataClearCore.Scope
    @State private var clearCookies = true
    @State private var clearCache = true
    @State private var clearStorage = true
    @State private var clearHistory = true
    @State private var clearRange: BrowsingDataClearCore.Range = .allTime
    @State private var showClearConfirm = false
    @State private var resultMessage: String?
    @State private var resultIsWarning = false

    init(historyStore: HistoryStore) {
        self.historyStore = historyStore
        let active = ProfileStore.shared.activeProfileID
        if let active, ProfileStore.shared.profile(for: active) != nil {
            _clearScope = State(initialValue: .profile(active))
        } else {
            _clearScope = State(initialValue: .defaultStore)
        }
    }

    private var availableScopes: [BrowsingDataClearCore.Scope] {
        var scopes: [BrowsingDataClearCore.Scope] = [.defaultStore]
        scopes += profileStore.profiles.map { .profile($0.id) }
        scopes += containerStore.containers.map { .container($0.id) }
        scopes += webAppStore.apps.map { .webApp($0.id) }
        return scopes
    }

    private var scopeTitle: String {
        BrowsingDataClearService.scopeTitle(for: clearScope)
    }

    private var scopeIsAvailable: Bool {
        availableScopes.contains(clearScope)
    }

    private var isHistoryCapable: Bool {
        clearScope.isHistoryCapable
    }

    private var sharesSession: Bool {
        guard case .webApp(let id) = clearScope else { return false }
        return webAppStore.app(id: id)?.shareSession == true
    }

    private var hasSelection: Bool {
        clearCookies || clearCache || clearStorage || (clearHistory && isHistoryCapable)
    }

    private var canClear: Bool {
        scopeIsAvailable && hasSelection && !service.isClearing
    }

    private var confirmationTitle: String {
        String(format: String(localized: "Clear %@"), scopeTitle)
    }

    private var selectedTypeLabels: [String] {
        var labels: [String] = []
        if clearCookies { labels.append(String(localized: "Cookies")) }
        if clearCache { labels.append(String(localized: "Cache")) }
        if clearStorage { labels.append(String(localized: "Local Storage")) }
        if clearHistory && isHistoryCapable {
            labels.append(String(localized: "Browsing History"))
        }
        return labels
    }

    private var confirmationMessage: String {
        var lines: [String] = [
            String(localized: "Selected browsing data will be cleared. This action cannot be undone."),
        ]
        let labels = selectedTypeLabels
        if !labels.isEmpty {
            lines.append(String(format: String(localized: "Will clear: %@"),
                                labels.joined(separator: " · ")))
        }
        if !isHistoryCapable {
            lines.append(String(localized: "History is not kept separately for this scope."))
        } else if !clearHistory {
            lines.append(String(localized: "Browsing history will not be cleared."))
        }
        if sharesSession {
            lines.append(String(localized: "This Web App shares the Default session; clearing it also removes Default session data."))
        }
        return lines.joined(separator: "\n")
    }

    var body: some View {
        SettingsSection(
            title: "Clear Browsing Data",
            subtitle: "Pick what to remove. This action cannot be undone.",
            icon: "trash"
        ) {
            VStack(spacing: 0) {
                SettingsRow(
                    String(localized: "Scope"),
                    subtitle: String(localized: "Which browser store to inspect and clear"),
                    systemImage: "square.stack.3d.up"
                ) {
                    Picker("", selection: $clearScope) {
                        ForEach(availableScopes, id: \.self) { item in
                            Text(BrowsingDataClearService.scopeTitle(for: item)).tag(item)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .frame(maxWidth: 240)
                    .accessibilityIdentifier("privacy.clear.scope")
                    .accessibilityLabel(Text(String(localized: "Scope")))
                }
                SettingsRowDivider()

                if !scopeIsAvailable {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(String(localized: "Scope is no longer available."))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    SettingsRowDivider()
                }

                SettingsRow(
                    String(localized: "Time Range"),
                    systemImage: "clock"
                ) {
                    Picker("", selection: $clearRange) {
                        Text(String(localized: "Past Hour")).tag(BrowsingDataClearCore.Range.lastHour)
                        Text(String(localized: "Today")).tag(BrowsingDataClearCore.Range.today)
                        Text(String(localized: "Past 7 Days")).tag(BrowsingDataClearCore.Range.lastWeek)
                        Text(String(localized: "All Time")).tag(BrowsingDataClearCore.Range.allTime)
                    }
                    .labelsHidden()
                    .frame(width: 150)
                }
                SettingsRowDivider()

                SettingsToggleRow(
                    String(localized: "Cookies"),
                    subtitle: String(localized: "Sign-out state for every site."),
                    systemImage: "tray.full",
                    isOn: $clearCookies
                )
                SettingsRowDivider()

                SettingsToggleRow(
                    String(localized: "Cache"),
                    subtitle: String(localized: "Speed up repeat visits."),
                    systemImage: "bolt.slash",
                    isOn: $clearCache
                )
                SettingsRowDivider()

                SettingsToggleRow(
                    String(localized: "Local Storage"),
                    subtitle: String(localized: "LocalStorage, SessionStorage, IndexedDB, WebSQL."),
                    systemImage: "internaldrive",
                    isOn: $clearStorage
                )
                SettingsRowDivider()

                SettingsRow(
                    String(localized: "Browsing History"),
                    subtitle: String(localized: "All entries in the history list."),
                    systemImage: "clock.arrow.circlepath"
                ) {
                    Toggle("", isOn: Binding(
                        get: { clearHistory && isHistoryCapable },
                        set: { newValue in
                            guard isHistoryCapable else { return }
                            clearHistory = newValue
                        }))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .disabled(!isHistoryCapable)
                        .accessibilityLabel(Text(String(localized: "Browsing History")))
                        .accessibilityIdentifier("privacy.clear.history")
                        .help(isHistoryCapable
                            ? ""
                            : String(localized: "History is not kept separately for this scope."))
                } footer: {
                    if !isHistoryCapable {
                        Text(String(localized: "History is not kept separately for this scope."))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("privacy.clear.history.help")
                    }
                }
                SettingsRowDivider()

                if sharesSession {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(String(localized: "This Web App shares the Default session; clearing it also removes Default session data."))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .accessibilityIdentifier("privacy.clear.sharedSessionWarning")
                    SettingsRowDivider()
                }

                if let resultMessage {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: resultIsWarning
                            ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(resultIsWarning ? .orange : Color.green)
                        Text(resultMessage)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .accessibilityIdentifier("privacy.clear.result")
                    SettingsRowDivider()
                }

                HStack(spacing: 10) {
                    Spacer()
                    Button {
                        resultMessage = nil
                        showClearConfirm = true
                    } label: {
                        HStack(spacing: 6) {
                            if service.isClearing {
                                ProgressView().controlSize(.small)
                            }
                            Text(service.isClearing
                                ? String(localized: "Clearing…")
                                : String(localized: "Clear Now"))
                                .font(.system(size: 12, weight: .medium))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(
                            Capsule().fill(Color.red.opacity(0.14))
                        )
                        .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canClear)
                    .accessibilityIdentifier("privacy.clear.confirm")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
        .alert(confirmationTitle, isPresented: $showClearConfirm) {
            Button(String(localized: "Cancel"), role: .cancel) {}
            Button(confirmationTitle, role: .destructive) {
                Task { await performClear() }
            }
            .accessibilityIdentifier("privacy.clear.alert.confirm")
        } message: {
            Text(confirmationMessage)
        }
    }

    private func performClear() async {
        let request = BrowsingDataClearCore.Request(
            scope: clearScope,
            cookies: clearCookies,
            cache: clearCache,
            storage: clearStorage,
            history: clearHistory && isHistoryCapable,
            range: clearRange)
        let outcome = await service.clear(
            request, activeProfileID: ProfileStore.shared.activeProfileID)
        switch outcome {
        case .failure(let error):
            resultIsWarning = true
            switch error {
            case .scopeUnavailable:
                resultMessage = String(localized: "Scope is no longer available.")
            case .nothingSelected:
                resultMessage = String(localized: "Select at least one item to clear.")
            case .clearBusy:
                resultMessage = String(localized: "A clear operation is already in progress.")
            case .invalidScope:
                resultMessage = String(localized: "Scope is no longer available.")
            }
        case .success(let receipt):
            if !receipt.webDataCompleted {
                resultIsWarning = true
                resultMessage = String(localized: "Web data clear timed out; some data may still be removing")
            } else {
                resultIsWarning = false
                resultMessage = String(localized: "Clear complete")
            }
            NotificationCenter.default.post(name: .browsingDataCleared, object: nil)
        }
    }
}

// MARK: - Cookie manage button

/// Wraps the sheet-presenting button so it can live inside a `SettingsRow`.
private struct CookieManageButton: View {
    @State private var showPanel = false

    var body: some View {
        Button {
            showPanel = true
        } label: {
            HStack(spacing: 4) {
                Text("Manage")
                    .font(.system(size: 12, weight: .medium))
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .semibold))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(
                Capsule().fill(.tint.opacity(0.14))
            )
            .foregroundStyle(.tint)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showPanel) {
            CookiePanel()
        }
    }
}

// MARK: - Site Data

private struct SiteDataSection: View {
    @State private var records: [WKWebsiteDataRecord] = []
    @State private var isLoading = true
    /// 存储作用域（v0.9.4 件 1-1）：默认 / 档案 / 容器 / 网页应用。
    @State private var scope: SiteDataScope = .defaultStore

    var body: some View {
        SettingsSection(
            title: "Website Data",
            subtitle: "Local storage and databases stored by the sites you visit.",
            icon: "externaldrive"
        ) {
            VStack(spacing: 0) {
                SettingsRow(
                    String(localized: "Scope"),
                    subtitle: String(localized: "Which browser store to inspect and clear")
                ) {
                    Picker("", selection: $scope) {
                        ForEach(SiteDataScope.allScopes(), id: \.self) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 220)
                }
                SettingsRowDivider()
                if isLoading {
                    HStack(spacing: 8) {
                        ProgressView().scaleEffect(0.5)
                        Text("Loading…")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                } else if records.isEmpty {
                    Text("No stored website data")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                } else {
                    ForEach(Array(records.enumerated()), id: \.element.displayName) { index, record in
                        siteRow(record)
                        if index < records.count - 1 {
                            SettingsRowDivider()
                        }
                    }
                }
            }
        }
        .onAppear(perform: loadRecords)
        .onChange(of: scope) { _, _ in loadRecords() }
        .onReceive(NotificationCenter.default.publisher(for: .browsingDataCleared)) { _ in
            loadRecords()
        }
    }

    private func siteRow(_ record: WKWebsiteDataRecord) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "globe")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.secondary.opacity(0.08)))

            VStack(alignment: .leading, spacing: 2) {
                Text(record.displayName)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                Text(record.dataTypes.map { label(for: $0) }.joined(separator: " · "))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            // 按类型清除（v0.8.25）：只清 cookies 保留本地存储，或反之。
            Menu {
                Button(String(localized: "Delete All Data")) {
                    delete(record, types: nil)
                }
                Divider()
                ForEach(Array(record.dataTypes).sorted(), id: \.self) { type in
                    Button(String(localized: "Delete ") + label(for: type)) {
                        delete(record, types: [type])
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(String(localized: "Choose what to delete"))
            Button {
                delete(record, types: nil)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .frame(width: 24, height: 24)
                    .background(
                        Circle().fill(Color.red.opacity(0.10))
                    )
            }
            .buttonStyle(.plain)
            .help("Delete")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 44)
    }

    /// 按类型删除（nil = 全部），走 SiteDataManager 的统一口径。
    private func delete(_ record: WKWebsiteDataRecord, types: [String]?) {
        Task {
            _ = await SiteDataManager.remove(
                record.displayName,
                types: types?.map { SiteDataManager.shortName($0) },
                in: scope.dataStore)
            loadRecords()
        }
    }

    private func loadRecords() {
        isLoading = true
        let types: Set = [WKWebsiteDataTypeCookies, WKWebsiteDataTypeLocalStorage, WKWebsiteDataTypeSessionStorage,
                          WKWebsiteDataTypeIndexedDBDatabases, WKWebsiteDataTypeWebSQLDatabases]
        scope.dataStore.fetchDataRecords(ofTypes: types) { records in
            self.records = records.sorted { $0.displayName < $1.displayName }
            self.isLoading = false
        }
    }

    private func label(for type: String) -> String {
        switch type {
        case WKWebsiteDataTypeCookies: return "Cookie"
        case WKWebsiteDataTypeLocalStorage: return String(localized: "Local Storage")
        case WKWebsiteDataTypeSessionStorage: return String(localized: "Session Storage")
        case WKWebsiteDataTypeIndexedDBDatabases: return "IndexedDB"
        case WKWebsiteDataTypeWebSQLDatabases: return "WebSQL"
        default: return type
        }
    }
}

// MARK: - Privacy Dashboard entry

/// 设置页里的入口行：一行摘要 + 打开隐私与安全面板（矩阵/统计都在面板里）。
/// 此前的平铺权限列表按 host 去重展示有缺陷（多类型规则只显示一条），
/// v0.8.6 起由面板矩阵取代。
private struct PrivacyDashboardSection: View {
    @ObservedObject var permissionStore: PermissionStore
    @ObservedObject var contentBlocker: ContentBlockerStore
    @ObservedObject var videoAdBlocker: VideoAdBlocker
    @State private var showDashboard = false

    private var summary: String {
        let hosts = Set(permissionStore.rules.map(\.host)).count
        if hosts == 0 { return String(localized: "No saved permission settings") }
        if hosts == 1 { return String(localized: "1 site with saved permissions") }
        return String(format: String(localized: "%lld sites with saved permissions"), hosts)
    }

    var body: some View {
        SettingsSection(
            title: "Website Permissions",
            subtitle: "Camera, microphone, location decisions per site.",
            icon: "checkmark.shield"
        ) {
            HStack(spacing: 12) {
                Image(systemName: "hand.raised")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.tint)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(.tint.opacity(0.10)))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Privacy Dashboard")
                        .font(.system(size: 12, weight: .medium))
                    Text(summary)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    showDashboard = true
                } label: {
                    HStack(spacing: 4) {
                        Text("Open")
                            .font(.system(size: 12, weight: .medium))
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(.tint.opacity(0.14)))
                    .foregroundStyle(.tint)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
        }
        .sheet(isPresented: $showDashboard) {
            PrivacyDashboardView(
                permissions: permissionStore,
                contentBlocker: contentBlocker,
                videoAdBlocker: videoAdBlocker
            )
        }
    }
}

// MARK: - Filter Lists

/// Community ad filter lists (EasyList China / EasyList) + user-defined URL /
/// local ABP lists, backed by `FilterListStore`.
struct FilterListsSection: View {
    private enum ManifestSheet: Identifiable {
        case export(entries: [FilterListManifestCore.Entry], omittedLocalCount: Int)
        case importPreview(FilterListManifestCore.ManifestPreview)

        var id: String {
            switch self {
            case .export: return "export"
            case .importPreview(let preview): return preview.planID
            }
        }
    }

    @ObservedObject var store: FilterListStore
    var previewLists: [FilterListStore.ListState]?
    @State private var showAddURL = false
    @State private var alertText: String?
    @State private var pendingRemove: FilterListStore.ListState?
    @State private var manifestSheet: ManifestSheet?
    @State private var historyList: FilterListStore.ListState?
    @State private var cleanupList: FilterListStore.ListState?

    init(store: FilterListStore,
         previewLists: [FilterListStore.ListState]? = nil) {
        self.store = store
        self.previewLists = previewLists
    }

    init(previewLists: [FilterListStore.ListState]? = nil) {
        self.store = .shared
        self.previewLists = previewLists
    }

    private var displayLists: [FilterListStore.ListState] {
        previewLists ?? store.lists
    }

    var body: some View {
        SettingsSection(
            title: "Filter Lists",
            subtitle: "Community-maintained ad filter lists with weekly auto-updates.",
            icon: "shield.lefthalf.filled"
        ) {
            VStack(spacing: 0) {
                if previewLists == nil {
                    SettingsRow(
                        String(localized: "Add Filter List"),
                        subtitle: String(localized: "Subscribe to a URL or import a local .txt / .abp file."),
                        systemImage: "plus.circle"
                    ) {
                        Menu {
                            Button(String(localized: "From URL…")) { showAddURL = true }
                            Button(String(localized: "Import File…")) { importLocalFile() }
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 12, weight: .semibold))
                                .frame(width: 26, height: 24)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .help(String(localized: "Add a custom filter list"))
                        .accessibilityIdentifier("filters.add")
                    }
                    SettingsRowDivider()
                    SettingsRow(
                        String(localized: "Subscription Manifest"),
                        subtitle: String(localized: "Move URL subscriptions and switches between devices. Local rule files must be imported separately."),
                        systemImage: "arrow.up.arrow.down.circle"
                    ) {
                        HStack(spacing: 6) {
                            Button(String(localized: "Export…")) {
                                let exported = store.manifestExportEntries()
                                manifestSheet = .export(entries: exported.entries,
                                                        omittedLocalCount: exported.omittedLocalCount)
                            }
                            .controlSize(.small)
                            .accessibilityIdentifier("filters.manifest.export")
                            Button(String(localized: "Import…")) { chooseManifestFile() }
                                .controlSize(.small)
                                .accessibilityIdentifier("filters.manifest.import")
                        }
                    }
                    SettingsRowDivider()
                }

                ForEach(displayLists) { list in
                    if list.isCustom {
                        SettingsRow(
                            list.name,
                            subtitle: statusLine(for: list),
                            systemImage: "shield.lefthalf.filled"
                        ) {
                            HStack(spacing: 8) {
                                Toggle("", isOn: Binding(
                                    get: { list.isEnabled },
                                    set: { store.setEnabled($0, for: list.id) }
                                ))
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .accessibilityLabel(Text(list.name))
                                if previewLists == nil {
                                    historyButton(list)
                                    cleanupButton(list)
                                }
                                Button {
                                    pendingRemove = list
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.red)
                                        .frame(width: 24, height: 24)
                                }
                                .buttonStyle(.plain)
                                .help(String(localized: "Remove filter list"))
                                .accessibilityIdentifier("filters.custom.delete.\(list.id)")
                            }
                        }
                    } else {
                        SettingsRow(
                            list.name,
                            subtitle: statusLine(for: list),
                            systemImage: "list.bullet.rectangle"
                        ) {
                            HStack(spacing: 8) {
                                if previewLists == nil {
                                    historyButton(list)
                                    cleanupButton(list)
                                }
                                Toggle("", isOn: Binding(
                                    get: { list.isEnabled },
                                    set: { store.setEnabled($0, for: list.id) }
                                ))
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .accessibilityLabel(Text(list.name))
                            }
                        }
                    }
                    SettingsRowDivider()
                }

                HStack {
                    Button("立即更新全部") {
                        for list in displayLists where list.isEnabled {
                            store.refresh(id: list.id, force: true)
                        }
                    }
                    .disabled(!displayLists.contains(where: { $0.isEnabled && !$0.isUpdating }))
                    if displayLists.contains(where: { $0.isUpdating }) {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Spacer()
                    Text("列表由 EasyList 社区维护，每 7 天自动更新")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 8)
            }
        }
        .sheet(isPresented: $showAddURL) {
            AddCustomFilterURLSheet()
        }
        .sheet(item: $historyList) { list in
            FilterListHistorySheet(listID: list.id, listName: list.name)
        }
        .sheet(item: $cleanupList) { list in
            FilterListCleanupSheet(source: .list(id: list.id))
        }
        .sheet(item: $manifestSheet) { sheet in
            switch sheet {
            case .export(let entries, let omitted):
                FilterManifestExportSheet(entries: entries, omittedLocalCount: omitted) { selected in
                    store.manifestExportData(selectedIndices: selected)
                }
            case .importPreview(let preview):
                FilterManifestImportSheet(preview: preview) { ids, enable in
                    await store.applyManifest(planID: preview.planID, digest: preview.digest,
                                              selectedEntryIDs: Array(ids).sorted(),
                                              enableImported: enable)
                }
            }
        }
        .alert(String(localized: "Could not add filter list"), isPresented: Binding(
            get: { alertText != nil },
            set: { if !$0 { alertText = nil } })) {
            Button(String(localized: "OK"), role: .cancel) { alertText = nil }
        } message: {
            Text(alertText ?? "")
        }
        .confirmationDialog(
            String(localized: "Remove custom filter list?"),
            isPresented: Binding(get: { pendingRemove != nil },
                                 set: { if !$0 { pendingRemove = nil } }),
            titleVisibility: .visible
        ) {
            if let list = pendingRemove {
                Button(String(localized: "Remove"), role: .destructive) {
                    let id = list.id
                    pendingRemove = nil
                    Task { @MainActor in
                        if await store.removeCustomList(id: id) {
                            alertText = nil
                        } else {
                            alertText = String(localized: "Could not remove filter list")
                        }
                    }
                }
            }
            Button(String(localized: "Cancel"), role: .cancel) { pendingRemove = nil }
        } message: {
            Text(String(localized: "This removes the list and its compiled rules."))
        }
    }

    @ViewBuilder
    private func historyButton(_ list: FilterListStore.ListState) -> some View {
        Button {
            historyList = list
        } label: {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)
        }
        .buttonStyle(.plain)
        .help(String(localized: "Filter List History"))
        .accessibilityIdentifier("filters.history.\(list.id)")
    }

    @ViewBuilder
    private func cleanupButton(_ list: FilterListStore.ListState) -> some View {
        Button {
            cleanupList = list
        } label: {
            Image(systemName: "wand.and.stars")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)
        }
        .buttonStyle(.plain)
        .help(String(localized: "Clean Up Rules"))
        .accessibilityLabel(Text(String(localized: "Clean Up Rules")))
        .accessibilityIdentifier("filters.cleanup.\(list.id)")
    }

    private func importLocalFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.plainText, UTType(filenameExtension: "abp") ?? .plainText]
        guard panel.runModal() == .OK else { return }
        let urls = panel.urls
        Task { @MainActor in
            var errors: [String] = []
            for url in urls {
                guard let data = try? Data(contentsOf: url) else {
                    errors.append("\(url.lastPathComponent): could not read file")
                    continue
                }
                let result = await store.importCustomList(
                    name: nil, text: data, fileName: url.lastPathComponent)
                if !result.created, let error = result.error {
                    errors.append("\(url.lastPathComponent): \(error)")
                }
            }
            if !errors.isEmpty { alertText = errors.joined(separator: "\n") }
        }
    }

    private func chooseManifestFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.json, .plainText]
        guard panel.runModal() == .OK, let url = panel.urls.first else { return }
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attrs[.size] as? NSNumber,
           size.intValue > FilterListManifestCore.maxBytes {
            alertText = "\(url.lastPathComponent): " + FilterListManifestCore.Failure.tooManyBytes.message
            return
        }
        guard let data = try? Data(contentsOf: url) else {
            alertText = "\(url.lastPathComponent): " + String(localized: "Could not read manifest file.")
            return
        }
        switch store.previewManifest(data: data) {
        case .success(let preview):
            manifestSheet = .importPreview(preview)
        case .failure(let failure):
            alertText = "\(url.lastPathComponent): " + failure.message
        }
    }

    private func statusLine(for list: FilterListStore.ListState) -> String {
        if list.isUpdating { return "正在更新…" }
        if let error = list.errorText { return "更新失败：\(error)" }
        guard let last = list.lastUpdated else { return list.subtitle + " · 尚未下载" }
        let days = Int(Date().timeIntervalSince(last) / 86400)
        let updated = days == 0 ? "今天" : "\(days) 天前"
        let count = list.ruleCount.map { "· \($0) 条规则" } ?? ""
        return "\(list.subtitle) · 上次更新：\(updated) \(count)"
    }
}
