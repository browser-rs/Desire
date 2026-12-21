import AppKit
import os
import SwiftUI
import UniformTypeIdentifiers

struct GeneralSettingsSection: View {
    /// 自动备份调度（v0.8.19 替人干活 18）。
    @AppStorage("backup.schedule", store: AppPrefs.defaults) private var backupSchedule = "off"
    @AppStorage("backup.keep", store: AppPrefs.defaults) private var backupKeep = 5
    @AppStorage("backup.scheduleHour", store: AppPrefs.defaults) private var backupHour = 9
    /// 归档规则编辑（v0.8.18 替人干活 14）。
    @State private var showArchiveRules = false
    @ObservedObject var settings: Settings
    @ObservedObject var downloadStore: DownloadStore
    /// 视频站广告拦截（YouTube / 哔哩哔哩等的播放器广告与列表页广告卡片）。
    @ObservedObject var videoAdBlocker: VideoAdBlocker
    /// 广告规则的热插拔层（本地覆盖 / 远程包 / 内置的解析状态）。
    @ObservedObject var videoAdRules = VideoAdRulesStore.shared
    /// 主动通知分级（免打扰时段 / 每日例行预算）。
    @ObservedObject var notifications = ProactiveNotificationStore.shared
    @State private var showNotificationHistory = false
    @State private var showNotificationActions = false
    /// 站点通知总开关（v0.9.8 件 ①-1）：关闭 = 所有站点一律 denied。
    @AppStorage("webNotificationsEnabled", store: AppPrefs.defaults)
    private var webNotificationsEnabled = true

    /// AppleLanguages 覆盖（"system" = 不覆盖，跟随系统语言）。写入
    /// app 域 defaults，下次启动生效——菜单与界面语言在进程启动时
    /// 由系统决定，无法热切换。初值钳制到合法选项：残留的非法值会
    /// 让 Picker 无法匹配任何 tag（下拉无勾选、按钮无回显）。
    @State private var appLanguage: String = {
        let raw = AppPrefs.defaults
            .stringArray(forKey: "AppleLanguages")?.first ?? "system"
        return ["system", "zh-Hans", "zh-Hant", "en"].contains(raw) ? raw : "system"
    }()

    /// 菜单栏快速入口显隐（NSStatusItem 宿主的开关，见该类型头注释）。
    @ObservedObject private var menuBarQuickEntry = MenuBarQuickEntryController.shared
    /// 常驻模式（v0.9.8 件 ④-1）。
    @ObservedObject private var resident = ResidentModeStore.shared
    @ObservedObject private var wake = ScheduledWakeController.shared
    /// 鼠标手势/超级拖拽开关（v0.7.20 补设置入口——此前两项功能默认关
    /// 且无 UI，等于不可达）。v0.9.24 ①-1：映射编辑见 GestureMappingEditor。
    @ObservedObject private var gestureStore = MouseGestureStore.shared

    var body: some View {
        SettingsContainer {
            // MARK: - Language(置顶分区:进设置第一眼可见)

            SettingsSection(
                title: "Language",
                subtitle: "Changes apply the next time you open Desire.",
                icon: "globe"
            ) {
                SettingsPickerRow(
                    "Language",
                    selection: $appLanguage,
                    options: ["system", "zh-Hans", "zh-Hant", "en"],
                    label: { appLanguageLabel($0) }
                )
            }

            // MARK: - Appearance

            SettingsSection(
                title: "Appearance",
                subtitle: "Theme and accent color used across the entire app.",
                icon: "paintpalette"
            ) {
                VStack(spacing: 0) {
                    SettingsPickerRow(
                        "Theme",
                        subtitle: "Match the system, or pin to light or dark.",
                        systemImage: "circle.lefthalf.filled",
                        selection: $settings.appearanceTheme,
                        options: AppearanceTheme.allCases,
                        label: appearanceLabel
                    )
                    SettingsRowDivider()
                    AccentColorRow(settings: settings)
                    SettingsRowDivider()
                    SettingsToggleRow(
                        "Show Bookmarks Bar",
                        subtitle: "The always-visible bar under the toolbar. Also in the View menu (⇧⌘B).",
                        systemImage: "list.star",
                        isOn: $settings.showBookmarksBar
                    )
                    SettingsRowDivider()
                    SettingsToggleRow(
                        "Show Link Preview",
                        subtitle: "Display the target URL at the window bottom when hovering a link.",
                        systemImage: "link",
                        isOn: $settings.showLinkPreview
                    )
                    SettingsRowDivider()
                    SettingsPickerRow(
                        "Page Zoom",
                        subtitle: "Default zoom for newly opened tabs.",
                        systemImage: "plus.magnifyingglass",
                        selection: $settings.defaultPageZoom,
                        options: [0.5, 0.75, 0.9, 1.0, 1.1, 1.25, 1.5, 2.0],
                        label: { zoomLabel($0) }
                    )
                    SettingsRowDivider()
                    SettingsPickerRow(
                        "Minimum Font Size",
                        subtitle: "Raise text smaller than this (per site: the more menu ▸ Page Font…).",
                        systemImage: "textformat.size.smaller",
                        selection: $settings.defaultMinFontSize,
                        options: SiteFont.sizeChoices,
                        label: { $0 == 0 ? "Off" : "\($0) px" }
                    )
                    SettingsRowDivider()
                    SettingsPickerRow(
                        "Text Scale",
                        subtitle: "Scale text only without resizing images or layout widths (per site: the more menu ▸ Page Font…).",
                        systemImage: "textformat.size",
                        selection: $settings.defaultTextScale,
                        options: SiteFont.textScaleChoices,
                        label: { "\($0)%" }
                    )
                    SettingsRowDivider()
                    SettingsPickerRow(
                        "Default Font Family",
                        subtitle: "Used when a page doesn't set its own fonts (per site: the more menu ▸ Page Font…).",
                        systemImage: "textformat",
                        selection: $settings.defaultFontFamily,
                        options: SiteFont.familyChoices,
                        label: { $0.isEmpty ? "Off" : $0 }
                    )
                }
            }

            // MARK: - Menu Bar（v19 快速入口）

            SettingsSection(
                title: "Menu Bar",
                subtitle: "Quick Agent entry without opening a browser window.",
                icon: "menubar.rectangle"
            ) {
                VStack(spacing: 0) {
                    SettingsToggleRow(
                        "Show Menu Bar Icon",
                        subtitle: "Ask the Agent from any app: click the ✦ icon, type, press Return. The answer lands in the current conversation — open the window to read it.",
                        systemImage: "sparkles",
                        isOn: Binding(
                            get: { menuBarQuickEntry.isVisible },
                            set: { menuBarQuickEntry.setVisible($0) }
                        )
                    )
                }
            }

            // MARK: - Startup

            SettingsSection(
                title: "Startup",
                subtitle: "What Desire does when you launch it.",
                icon: "power"
            ) {
                VStack(spacing: 0) {
                    SettingsPickerRow(
                        "On Launch",
                        subtitle: "Restore the last session or start fresh on the new tab page.",
                        systemImage: "arrow.up.forward.app",
                        selection: $settings.startupBehavior,
                        options: StartupBehavior.allCases,
                        label: startupLabel
                    )
                    if settings.startupBehavior == .restoreSession {
                        SettingsRowDivider()
                        SettingsPickerRow(
                            "Windows",
                            subtitle: "Restore every window with its tabs and position, only the last active window, or none.",
                            systemImage: "macwindow.on.rectangle",
                            selection: $settings.windowRestoreMode,
                            options: WindowRestoreMode.allCases,
                            label: windowRestoreLabel
                        )
                    }
                    if settings.startupBehavior == .pageSet {
                        SettingsRowDivider()
                        SettingsRow(
                            "Startup pages",
                            subtitle: "URLs separated by spaces or new lines (up to 10).",
                            systemImage: "list.bullet.rectangle"
                        ) {
                            SettingsTextField(
                                placeholder: "https://a.example https://b.example",
                                text: $settings.startupPageSet,
                                width: 280
                            )
                        }
                    }
                    SettingsRowDivider()
                    SettingsRow(
                        "Homepage",
                        subtitle: "Used by the Home button and the New Tab page header.",
                        systemImage: "house"
                    ) {
                        SettingsTextField(
                            placeholder: "https://example.com",
                            text: $settings.homePage,
                            width: 280
                        )
                    }
                }
            }

            // MARK: - Background (v0.9.8 ④-1)

            SettingsSection(
                title: "Background",
                subtitle: "Desire must be running to run scheduled tasks, page watches and long jobs. Closing the window keeps it running; quitting or sleeping pauses web work, and missed tasks run at the next launch.",
                icon: "moon.zzz"
            ) {
                VStack(spacing: 0) {
                    SettingsToggleRow(
                        "Open at Login",
                        subtitle: resident.canUseLoginItem
                            ? "Start Desire when you log in. macOS may ask you to approve it in Login Items."
                            : String(localized: "Available in the /Applications build only."),
                        systemImage: "power.circle",
                        isOn: Binding(
                            get: { resident.openAtLogin },
                            set: { resident.setOpenAtLogin($0) }
                        )
                    )
                    .disabled(!resident.canUseLoginItem)
                    SettingsRowDivider()
                    SettingsToggleRow(
                        "Start in Menu Bar",
                        subtitle: "Launch without showing the main window; use the menu bar ✦ icon to open a window or the agent.",
                        systemImage: "menubar.rectangle",
                        isOn: Binding(
                            get: { resident.startInMenuBar },
                            set: { resident.update(startInMenuBar: $0) }
                        )
                    )
                    SettingsRowDivider()
                    SettingsToggleRow(
                        "Notify about Missed Runs",
                        subtitle: "After launch, one summary of scheduled task runs that were missed while Desire was closed.",
                        systemImage: "bell.badge",
                        isOn: Binding(
                            get: { resident.notifyMissedRuns },
                            set: { resident.update(notifyMissedRuns: $0) }
                        )
                    )
                    SettingsRowDivider()
                    SettingsRow(
                        String(localized: "Background Jobs at Once"),
                        subtitle: String(localized: "Resident and scheduled jobs that run while you are away. Extra jobs wait in a persisted queue and resume after a restart."),
                        systemImage: "rectangle.stack"
                    ) {
                        Picker("", selection: Binding(
                            get: { BackgroundAgentRunner.shared.maxConcurrent },
                            set: { value in
                                AppPrefs.defaults.set(
                                    ResidentQueueCore.clampConcurrency(value),
                                    forKey: "agent.background.maxConcurrent")
                            })) {
                            Text("1").tag(1)
                            Text("2").tag(2)
                            Text("3").tag(3)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 110)
                        .accessibilityLabel(Text("Background jobs at once"))
                    }
                    SettingsRowDivider()
                    BackgroundLimitsEditor()
                    SettingsRowDivider()
                    SettingsToggleRow(
                        "Wake for Scheduled Tasks",
                        subtitle: wake.eligible
                            ? "At the next due task/page watch, macOS starts Desire hidden to run it. Sleeping or powered-off Macs are not guaranteed; this is not a separate background process."
                            : String(localized: "Available in the /Applications build only."),
                        systemImage: "alarm",
                        isOn: Binding(
                            get: { wake.enabled },
                            set: { wake.setEnabled($0) }
                        )
                    )
                    .disabled(!wake.eligible)
                    if wake.enabled, let next = wake.nextFire {
                        SettingsRowDivider()
                        SettingsRow(
                            "Next Wake",
                            subtitle: "The launch agent will start Desire hidden at this time.",
                            systemImage: "clock"
                        ) {
                            Text(next.formatted(date: .abbreviated, time: .shortened))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let error = wake.lastError, !error.isEmpty {
                        SettingsRowDivider()
                        SettingsRow("Wake Schedule", subtitle: error, systemImage: "exclamationmark.triangle") {
                            EmptyView()
                        }
                    }
                    if resident.loginItemStatus == "requiresApproval" {
                        SettingsRowDivider()
                        SettingsRow(
                            "Login Item Approval",
                            subtitle: "macOS needs your approval in System Settings ▸ General ▸ Login Items.",
                            systemImage: "exclamationmark.triangle"
                        ) {
                            Button(String(localized: "Open Login Items")) {
                                resident.openLoginItemsSettings()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                        }
                    }
                    if let error = resident.lastError, !error.isEmpty {
                        SettingsRowDivider()
                        Text(error)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }

            // MARK: - Mouse Gestures

            SettingsSection(
                title: "Gestures",
                subtitle: "Right-button drag gestures and drag-to-open for links. Both are off by default.",
                icon: "computermouse"
            ) {
                VStack(spacing: 0) {
                    SettingsToggleRow(
                        "Mouse Gestures",
                        subtitle: "Hold the RIGHT mouse button and drag: ← back, → forward, ←→ reload, ↓ new tab, ↑ close tab. A plain right-click still opens the context menu.",
                        systemImage: "hand.draw",
                        isOn: Binding(
                            get: { gestureStore.gestureEnabled },
                            set: { gestureStore.gestureEnabled = $0 }
                        )
                    )
                    SettingsRowDivider()
                    SettingsToggleRow(
                        "Super Drag",
                        subtitle: "Drag a link and release it on empty space to open it in a background tab.",
                        systemImage: "cursorarrow.motionlines",
                        isOn: Binding(
                            get: { gestureStore.superDragEnabled },
                            set: { gestureStore.superDragEnabled = $0 }
                        )
                    )
                    SettingsRowDivider()
                    GestureMappingEditor(store: gestureStore)
                }
            }

            // MARK: - Scrolling

            SettingsSection(
                title: "Scrolling",
                subtitle: "Optional smooth mouse-wheel scrolling. Off by default; trackpads stay native.",
                icon: "scroll"
            ) {
                SmoothScrollSettingsEditor()
            }

            // MARK: - Keyboard

            SettingsSection(
                title: "Keyboard",
                subtitle: "Vim-style page navigation (experimental).",
                icon: "keyboard"
            ) {
                VStack(spacing: 0) {
                    SettingsToggleRow(
                        "Vim Mode",
                        subtitle: "j/k scroll, gg/G top/bottom, x close tab, t new tab, / find. Only when the page (not a text field) has focus. Applied to new page loads.",
                        systemImage: "command.square.arrow.left",
                        isOn: Binding(
                            get: { VimMode.isEnabled },
                            set: { VimMode.setEnabled($0) }
                        )
                    )
                }
            }

            // MARK: - Notifications

            SettingsSection(
                title: "Notifications",
                subtitle: "How proactive notifications (page watch, downloads, scheduled tasks) are delivered.",
                icon: "bell"
            ) {
                VStack(spacing: 0) {
                    SettingsToggleRow(
                        "Website Notifications",
                        subtitle: String(localized: "Let pages show notifications while Desire is running. Off = every site is denied; background push is not supported."),
                        systemImage: "bell.badge",
                        isOn: $webNotificationsEnabled
                    )
                    SettingsRowDivider()
                    SettingsToggleRow(
                        "Quiet Hours",
                        subtitle: String(localized: "During quiet hours, routine notifications (page watch, completion summaries) are held and delivered as one digest when quiet hours end. Urgent failures always come through."),
                        systemImage: "bell.slash",
                        isOn: Binding(
                            get: { notifications.policy.quietHoursEnabled },
                            set: { notifications.policy.quietHoursEnabled = $0 }
                        )
                    )
                    if notifications.policy.quietHoursEnabled {
                        SettingsRowDivider()
                        SettingsPickerRow(
                            "Quiet From",
                            systemImage: "moonrise",
                            selection: quietHourBinding(\.quietStartMinute),
                            options: Array(0...23),
                            label: { NotificationPolicy.hhmm(fromMinutes: $0 * 60) }
                        )
                        SettingsRowDivider()
                        SettingsPickerRow(
                            "Quiet To",
                            systemImage: "moonset.fill",
                            selection: quietHourBinding(\.quietEndMinute),
                            options: Array(0...23),
                            label: { NotificationPolicy.hhmm(fromMinutes: $0 * 60) }
                        )
                    }
                    SettingsRowDivider()
                    SettingsPickerRow(
                        "Routine Limit",
                        subtitle: String(localized: "Daily cap on routine notifications; anything over it is held for the digest. Urgent failures don't count."),
                        systemImage: "gauge.with.needle",
                        selection: Binding(
                            get: { notifications.policy.dailyRoutineLimit },
                            set: { notifications.policy.dailyRoutineLimit = $0 }
                        ),
                        options: [0, 6, 12, 24],
                        label: { $0 == 0 ? String(localized: "Unlimited") : String(localized: "\($0) per day") }
                    )
                    SettingsRowDivider()
                    Button {
                        showNotificationHistory = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .frame(width: 22)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(String(localized: "Notification History…"))
                                    .font(.system(size: 12.5))
                                Text(String(localized: "Review delivered, held and digest notifications."))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .accessibilityIdentifier("settings.notificationHistory")
                    SettingsRowDivider()
                    Button {
                        showNotificationActions = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "hand.tap")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .frame(width: 22)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(String(localized: "Action Buttons…"))
                                    .font(.system(size: 12.5))
                                Text(String(localized: "Choose which shortcut buttons appear on each notification."))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .accessibilityIdentifier("settings.notificationActions")
                }
            }

            // MARK: - Tabs

            SettingsSection(
                title: "Tabs",
                subtitle: "How new tabs open and how background tabs are handled.",
                icon: "rectangle.stack"
            ) {
                VStack(spacing: 0) {
                    SettingsPickerRow(
                        "New Tabs Open",
                        subtitle: "Position relative to the current tab.",
                        systemImage: "rectangle.stack.badge.plus",
                        selection: $settings.newTabPosition,
                        options: NewTabPosition.allCases,
                        label: newTabPositionLabel
                    )
                    SettingsRowDivider()
                    SettingsToggleRow(
                        "Open Links in Background",
                        subtitle: "⌘-click and middle-click open the link in a new tab without switching to it.",
                        systemImage: "macwindow.on.rectangle",
                        isOn: $settings.openLinksInBackground
                    )
                    SettingsRowDivider()
                    SettingsToggleRow(
                        "Vertical Tab Bar",
                        subtitle: "Side-rail tab list instead of the top strip. Drag the divider to resize.",
                        systemImage: "rectangle.split.2x1",
                        isOn: $settings.verticalTabBar
                    )
                    SettingsRowDivider()
                    SettingsToggleRow(
                        "Large Page Guard",
                        subtitle: "Auto-suspend background tabs over 25,000 DOM nodes (proxy for memory; selected, pinned, audio and agent-busy tabs are exempt).",
                        systemImage: "scale.3d",
                        isOn: $settings.largePageGuard
                    )
                    SettingsRowDivider()
                    SettingsPickerRow(
                        "Suspend Background Tabs After",
                        subtitle: "Free memory by suspending tabs you've switched away from.",
                        systemImage: "moon.zzz",
                        selection: $settings.suspendAfterMinutes,
                        options: [-1.0, 5.0, 10.0, 30.0, 60.0, 120.0],
                        label: suspendLabel
                    )
                    SettingsRowDivider()
                    SettingsToggleRow(
                        "Confirm Before Closing Multiple Tabs",
                        subtitle: "Show a prompt when ⌘W would close more than one tab.",
                        systemImage: "exclamationmark.bubble",
                        isOn: $settings.confirmCloseMultipleTabs
                    )
                }
            }

            // MARK: - Tab Containers

            ContainerSection()

            // MARK: - Media

            SettingsSection(
                title: "Media",
                subtitle: "Auto-play policy for video and audio on web pages.",
                icon: "play.rectangle"
            ) {
                SettingsPickerRow(
                    "Auto-play",
                    subtitle: "Whether media starts playing automatically without your input.",
                    systemImage: "speaker.wave.2",
                    selection: $settings.autoPlayPolicy,
                    options: AutoPlayPolicy.allCases,
                    label: autoPlayLabel
                )
                SettingsRowDivider()
                SettingsToggleRow(
                    "Block Video Ads",
                    subtitle: "Hide player and in-feed ad slots on YouTube, Bilibili, Tencent Video, iQIYI, Youku, Mango TV and more — plus generic player-ad CSS, anti-adblock counters, and first-click hijack protection. Applies to the next page load.",
                    systemImage: "rectangle.slash",
                    isOn: Binding(
                        get: { videoAdBlocker.isEnabled },
                        set: { videoAdBlocker.setEnabled($0) }
                    )
                )
                SettingsRowDivider()
                // 规则热插拔：本地覆盖文件 > 远程规则包 > 内置。改选择器不用
                // 重新构建——存盘 + 这里点“重新加载” + 刷新页面即可。
                SettingsActionRow(
                    "Ad Blocking Rules",
                    subtitle: videoAdRules.statusLine(),
                    systemImage: "arrow.triangle.2.circlepath",
                    buttonTitle: "Reload",
                    isDisabled: videoAdRules.isRefreshing
                ) {
                    Task { await videoAdRules.reloadAll() }
                }
                SettingsRowDivider()
                SettingsActionRow(
                    "Rule Files",
                    subtitle: "Drop <site>.css / <site>.js here to override the built-in rules, or remote/source.txt to point at a remote bundle (no rebuild needed).",
                    systemImage: "folder",
                    buttonTitle: "Open Folder"
                ) {
                    videoAdRules.revealRulesDirectory()
                }
                SettingsRowDivider()
                SettingsToggleRow(
                    "Trust Remote Rule Scripts",
                    subtitle: "Set the bundle URL in Rule Files ▸ remote/source.txt (one line). Its CSS always applies; its JavaScript runs in page context, so it stays off until you trust the source.",
                    systemImage: "lock.open",
                    isOn: Binding(
                        get: { videoAdRules.remoteScriptsTrusted },
                        set: { videoAdRules.setRemoteScriptsTrusted($0) }
                    )
                )
                SettingsRowDivider()
                SettingsToggleRow(
                    "Skip YouTube Sponsor Segments",
                    subtitle: "Auto-skip in-video sponsor/promo segments on YouTube (SponsorBlock community data). Applies to the next page load.",
                    systemImage: "forward.endpoints",
                    isOn: $settings.sponsorBlockSkip
                )
                SettingsRowDivider()
                SettingsToggleRow(
                    "Sponsors & Self-promos",
                    subtitle: "Paid promotions and creator self-promotion readouts.",
                    systemImage: "dollarsign.circle",
                    isOn: $settings.sponsorSkipMain
                )
                SettingsRowDivider()
                SettingsToggleRow(
                    "Intros, Outros & Previews",
                    subtitle: "Skippable opening/ending cards and recap previews.",
                    systemImage: "forward.frame",
                    isOn: $settings.sponsorSkipChapters
                )
                SettingsRowDivider()
                SettingsToggleRow(
                    "Filler Tangents",
                    subtitle: "Off-topic filler content that adds nothing.",
                    systemImage: "water.waves",
                    isOn: $settings.sponsorSkipFiller
                )
            }

            // MARK: - Search

            SettingsSection(
                title: "Search",
                subtitle: "Default search engine for the address bar.",
                icon: "magnifyingglass"
            ) {
                VStack(spacing: 0) {
                    SettingsPickerRow(
                        "Default Search Engine",
                        subtitle: "Used when you type a query in the address bar.",
                        systemImage: "globe",
                        selection: $settings.searchEngine,
                        options: SearchEngine.allCases,
                        label: { $0.rawValue }
                    )
                    CustomEngineSection(settings: settings)
                }
            }

            // MARK: - Downloads

            SettingsSection(
                title: "Scheduled Tasks",
                subtitle: "How failed agent tasks are retried automatically.",
                icon: "clock.arrow.circlepath"
            ) {
                VStack(spacing: 0) {
                    SettingsPickerRow(
                        "Automatic Retries",
                        subtitle: "Failed turns retry with exponential backoff (30s, 60s, 120s). Exhausted retries raise a failure notification.",
                        systemImage: "arrow.clockwise",
                        selection: $settings.scheduledTaskRetries,
                        options: [1, 2, 3],
                        label: { $0 == 1 ? String(localized: "1 retry") : String(localized: "\($0) retries") }
                    )
                }
            }
            SettingsSection(
                title: "Scheduled Backup",
                subtitle: "Automatic full backups to the backup folder, with rotation.",
                icon: "externaldrive.badge.timemachine"
            ) {
                VStack(spacing: 0) {
                    SettingsPickerRow(
                        "Schedule",
                        subtitle: "Runs at the scheduled hour (catch-up after restart). Keeps the newest copies and removes older ones.",
                        systemImage: "clock.arrow.circlepath",
                        selection: $backupSchedule,
                        options: ["off", "daily", "weekly"],
                        label: { value in
                            switch value {
                            case "daily": String(localized: "Daily (Mon–Sun)")
                            case "weekly": String(localized: "Weekly (Monday)")
                            default: String(localized: "Off")
                            }
                        }
                    )
                    SettingsRowDivider()
                    SettingsPickerRow(
                        "Run At",
                        subtitle: "Hour of day when the scheduled backup runs (catch-up after the hour if the app was asleep).",
                        systemImage: "clock",
                        selection: $backupHour,
                        options: Array(0...23),
                        label: { String(format: "%02d:00", $0) }
                    )
                    SettingsRowDivider()
                    SettingsPickerRow(
                        "Keep Copies",
                        subtitle: "Older desire-backup-*.json files beyond this count are removed after each run.",
                        systemImage: "tray.full",
                        selection: $backupKeep,
                        options: [3, 5, 10],
                        label: { String(localized: "\($0) copies") }
                    )
                    SettingsRowDivider()
                    HStack(spacing: 10) {
                        Image(systemName: "clock.badge.checkmark")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(width: 22)
                        Text(String(localized: "Last scheduled run"))
                            .font(.system(size: 12.5))
                        Spacer()
                        Text(AppPrefs.defaults.string(forKey: "backup.lastRun") ?? "—")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
            }

            SettingsSection(
                title: "Downloads",
                subtitle: "Where files and screenshots are saved by default.",
                icon: "arrow.down.circle"
            ) {
                VStack(spacing: 0) {
                    FolderPathRow(
                        title: "Download Location",
                        subtitle: "Where downloaded files end up.",
                        systemImage: "tray.and.arrow.down",
                        path: downloadStore.downloadFolder.path,
                        buttonTitle: "Change…",
                        action: { downloadStore.chooseDownloadFolder() }
                    )
                    SettingsRowDivider()
                    SettingsToggleRow(
                        "Summarize Finished Documents",
                        subtitle: "When a document (PDF/Word/RTF…) finishes downloading, generate a one-line summary in a notification. Uses your configured model; off by default.",
                        systemImage: "doc.text.magnifyingglass",
                        isOn: $settings.downloadAutoSummarize
                    )
                    SettingsRowDivider()
                    Button {
                        showArchiveRules = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "folder.badge.gearshape")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .frame(width: 22)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(String(localized: "Auto-Archive Rules…"))
                                    .font(.system(size: 12.5))
                                Text(String(localized: "Move finished downloads into subfolders by extension or source site."))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            let count = DownloadStore.loadArchiveRules().count
                            if count > 0 {
                                Text("\(count)")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .sheet(isPresented: $showArchiveRules) {
                        ArchiveRulesEditorSheet()
                    }
                    SettingsRowDivider()
                    MutedDownloadHostsRow()
                    SettingsRowDivider()
                    SettingsPickerRow(
                        "Duplicate Files",
                        subtitle: "What to do when a download has the same name as an existing file.",
                        systemImage: "doc.on.doc",
                        selection: $downloadStore.conflictPolicyRaw,
                        options: DownloadStore.ConflictPolicy.allCases.map(\.rawValue),
                        label: { policy in
                            switch DownloadStore.ConflictPolicy(rawValue: policy) {
                            case .rename: String(localized: "Rename automatically")
                            case .replace: String(localized: "Replace existing file")
                            case .ask: String(localized: "Ask every time")
                            case nil: policy
                            }
                        }
                    )
                    SettingsRowDivider()
                    SettingsPickerRow(
                        "Simultaneous Downloads",
                        subtitle: "Limit how many files download at once — extra downloads wait in the list (per window). WebKit has no per-download throttle API, so this is the available real control.",
                        systemImage: "arrow.down.circle.dotted",
                        selection: maxConcurrentDownloadsBinding,
                        options: [0, 1, 2, 3, 4, 6],
                        label: { value in value == 0 ? String(localized: "Unlimited") : "\(value)" }
                    )
                    SettingsRowDivider()
                    DownloadWindowRow()
                    SettingsRowDivider()
                    FolderPathRow(
                        title: "Screenshot Save Location",
                        subtitle: "Where captured screenshots are written.",
                        systemImage: "camera.viewfinder",
                        path: settings.screenshotFolder.path,
                        buttonTitle: "Change…",
                        action: { settings.chooseScreenshotFolder() },
                        secondaryButtonTitle: "Reset",
                        secondaryAction: { settings.resetScreenshotFolder() }
                    )
                    SettingsRowDivider()
                    SettingsToggleRow(
                        "Download Complete Notifications",
                        subtitle: "One aggregated system notification for batch completions.",
                        systemImage: "bell.badge",
                        isOn: $settings.downloadNotifications
                    )
                    SettingsRowDivider()
                    SettingsToggleRow(
                        "Dock Badge",
                        subtitle: "Show the number of active downloads on the Dock icon.",
                        systemImage: "app.badge",
                        isOn: $settings.downloadDockBadge
                    )
                    SettingsRowDivider()
                    SettingsToggleRow(
                        "Ask Where to Save Each File",
                        subtitle: "Show a save panel when a download finishes. Off = save straight to the download folder.",
                        systemImage: "questionmark.folder",
                        isOn: $settings.askWhereToSaveDownloads
                    )
                    SettingsRowDivider()
                    SettingsToggleRow(
                        "Open When Done",
                        subtitle: "Open each finished download with its default app.",
                        systemImage: "arrow.up.forward.app",
                        isOn: $settings.openDownloadsWhenDone
                    )
                    SettingsRowDivider()
                    SettingsToggleRow(
                        "Reveal in Finder When Done",
                        subtitle: "Show each finished download in Finder (ignored while Open When Done is on).",
                        systemImage: "folder",
                        isOn: $settings.revealDownloadsWhenDone
                    )
                    SettingsRowDivider()
                    SettingsToggleRow(
                        "Warn Before Downloading Harmful Files",
                        subtitle: "Confirm installers, disk images, and script files (.dmg/.pkg/.sh…) before they download.",
                        systemImage: "exclamationmark.shield",
                        isOn: $settings.warnDangerousDownloads
                    )
                }
            }

            // MARK: - Command Line (v0.9.47 B-21)

            CLIControlSettingsSection()

            // MARK: - Profiles

            ProfilesSection()

            // MARK: - System

            SystemSection(settings: settings)
        }
        .sheet(isPresented: $showNotificationHistory) {
            NotificationHistorySheet()
        }
        .sheet(isPresented: $showNotificationActions) {
            NotificationActionSettingsSheet()
        }
        .onChange(of: appLanguage) { _, code in
            if code == "system" {
                AppPrefs.defaults.removeObject(forKey: "AppleLanguages")
            } else {
                AppPrefs.defaults.set([code], forKey: "AppleLanguages")
            }
        }
    }

    // MARK: - Labels

    /// 免打扰起止的小时选择：策略里存"当日分钟数"，UI 只给整点档。
    private func quietHourBinding(_ keyPath: WritableKeyPath<NotificationPolicy, Int>) -> Binding<Int> {
        Binding(
            get: { notifications.policy[keyPath: keyPath] / 60 },
            set: { notifications.policy[keyPath: keyPath] = $0 * 60 }
        )
    }

    private func appLanguageLabel(_ code: String) -> String {
        switch code {
        case "zh-Hans": "简体中文"
        case "zh-Hant": "繁體中文"
        case "en": "English"
        default: "System"
        }
    }

    private func appearanceLabel(_ theme: AppearanceTheme) -> String {
        switch theme {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// 并发下载上限（0 = 不限；UserDefaults 直写——DownloadStore 现读现用，
    /// 无需发布链）。
    private var maxConcurrentDownloadsBinding: Binding<Int> {
        Binding(
            get: { AppPrefs.defaults.object(forKey: "maxConcurrentDownloads") as? Int ?? 0 },
            set: { AppPrefs.defaults.set($0, forKey: "maxConcurrentDownloads") }
        )
    }

    private func startupLabel(_ behavior: StartupBehavior) -> String {
        switch behavior {
        case .restoreSession: "Restore previous session"
        case .newTabPage: "Open new tab page"
        case .homePage: "Open homepage"
        case .pageSet: "Open a set of pages"
        }
    }

    private func windowRestoreLabel(_ mode: WindowRestoreMode) -> String {
        switch mode {
        case .all: "All windows"
        case .activeOnly: "Last active window only"
        case .off: "Do not restore windows"
        }
    }

    private func newTabPositionLabel(_ position: NewTabPosition) -> String {
        switch position {
        case .end: "At the end"
        case .afterCurrent: "After current tab"
        }
    }

    private func memoryBudgetLabel(_ value: Int) -> String {
        value == 0 ? String(localized: "Off") : String(localized: "%lld nodes")
    }

    private func suspendLabel(_ minutes: Double) -> String {
        switch minutes {
        case 5: "5 minutes"
        case 10: "10 minutes"
        case 30: "30 minutes"
        case 60: "1 hour"
        case 120: "2 hours"
        case -1: "Never"
        default: "\(Int(minutes)) min"
        }
    }

    private func autoPlayLabel(_ policy: AutoPlayPolicy) -> String {
        switch policy {
        case .allowAll: "Allow all"
        case .requireUserAction: "Require user action"
        case .never: "Never auto-play"
        }
    }

    private func zoomLabel(_ zoom: Double) -> String {
        zoom == 1.0 ? "100% (Default)" : "\(Int(zoom * 100))%"
    }
}

// MARK: - Accent Color Row

private struct AccentColorRow: View {
    @ObservedObject var settings: Settings

    var body: some View {
        SettingsRow(
            "Accent Color",
            subtitle: "Used for highlights, focus rings, and primary buttons.",
            systemImage: "paintbrush"
        ) {
            HStack(spacing: 6) {
                ForEach(AccentColor.allCases, id: \.self) { color in
                    AccentSwatch(
                        color: color,
                        isSelected: settings.accentColor == color
                    ) {
                        settings.accentColor = color
                    }
                }
            }
        }
    }
}

private struct AccentSwatch: View {
    let color: AccentColor
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(color.color)
                    .frame(width: 18, height: 18)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 26, height: 26)
            .background(
                Circle()
                    .fill(isSelected
                          ? AnyShapeStyle(.tint.opacity(0.18))
                          : AnyShapeStyle(Color.secondary.opacity(isHovering ? 0.12 : 0.06)))
            )
            .overlay(
                Circle()
                    .stroke(
                        isSelected
                            ? AnyShapeStyle(.tint.opacity(0.6))
                            : AnyShapeStyle(Color.secondary.opacity(0.0)),
                        lineWidth: 1.0
                    )
            )
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(color.rawValue.capitalized)
        .onHover { isHovering = $0 }
        .animation(.smooth(duration: 0.15), value: isHovering)
        .animation(.smooth(duration: 0.15), value: isSelected)
    }
}

// MARK: - Tab Containers

private struct ContainerSection: View {
    @ObservedObject var store = ContainerStore.shared
    @State private var newName = ""
    @State private var wipingContainer: TabContainer?

    var body: some View {
        SettingsSection(
            title: "Tab Containers",
            subtitle: "Each container isolates cookies and sessions — useful for separate accounts on the same site. Open new container tabs from the + button's right-click menu.",
            icon: "square.stack.3d.up"
        ) {
            VStack(spacing: 0) {
                if store.containers.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "tray")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Text("No containers yet. Add one below to start isolating sessions.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                } else {
                    ForEach(Array(store.containers.enumerated()), id: \.element.id) { index, container in
                        containerRow(container)
                        if index < store.containers.count - 1 {
                            SettingsRowDivider()
                        }
                    }
                }
                SettingsRowDivider()
                HStack(spacing: 8) {
                    SettingsTextField(
                        placeholder: "New container name",
                        text: $newName
                    )
                    .frame(maxWidth: .infinity)
                    Button {
                        addContainer()
                    } label: {
                        Text("Add")
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(
                                Capsule().fill(.tint.opacity(0.18))
                            )
                            .foregroundStyle(.tint)
                    }
                    .buttonStyle(.plain)
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
        .alert(
            "Wipe container data?",
            isPresented: Binding(
                get: { wipingContainer != nil },
                set: { if !$0 { wipingContainer = nil } }
            )
        ) {
            Button("Cancel", role: .cancel) {}
            Button("Wipe Data", role: .destructive) {
                if let container = wipingContainer {
                    Task { await store.purgeData(for: container.id) }
                }
            }
        } message: {
            Text("This removes all cookies and site data of the container. Websites will log you out.")
        }
    }

    private func containerRow(_ container: TabContainer) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(swiftUIColor(for: container.colorName))
                .frame(width: 12, height: 12)
            Text(container.name)
                .font(.system(size: 12, weight: .medium))
            Spacer()
            Button {
                wipingContainer = container
            } label: {
                Image(systemName: "eraser")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Wipe data")
            Button {
                store.removeContainer(container.id)
            } label: {
                Image(systemName: "minus.circle")
                    .font(.system(size: 13))
                    .foregroundStyle(.red)
            }
            .buttonStyle(.plain)
            .help("Delete container")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 44)
    }

    private func addContainer() {
        let trimmed = newName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        store.addContainer(name: trimmed)
        newName = ""
    }
}

// MARK: - Profiles (0.2.9/0.2.10)

/// 管理 Profile（人物级隔离）。切换是窗口级操作（窗口标题栏/桥），这里
/// 只做名录管理：增删。
private struct ProfilesSection: View {
    @ObservedObject var store = ProfileStore.shared
    @State private var newName = ""

    var body: some View {
        SettingsSection(
            title: "Profiles",
            subtitle: "Each profile owns an isolated cookie/session store (work vs personal). Switch a window's profile from its toolbar; new tabs in that window use the profile's data.",
            icon: "person.2.crop.square.stack"
        ) {
            VStack(spacing: 0) {
                if store.profiles.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "tray")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Text("No profiles yet. Add one to get an isolated cookie/session store.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                } else {
                    ForEach(Array(store.profiles.enumerated()), id: \.element.id) { index, profile in
                        profileRow(profile)
                        if index < store.profiles.count - 1 {
                            SettingsRowDivider()
                        }
                    }
                }
                SettingsRowDivider()
                HStack(spacing: 8) {
                    SettingsTextField(
                        placeholder: "New profile name",
                        text: $newName
                    )
                    .frame(maxWidth: .infinity)
                    Button {
                        addProfile()
                    } label: {
                        Text("Add")
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(
                                Capsule().fill(.tint.opacity(0.18))
                            )
                            .foregroundStyle(.tint)
                    }
                    .buttonStyle(.plain)
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
    }

    private func profileRow(_ profile: DesireProfile) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(swiftUIColor(for: profile.colorName))
                .frame(width: 12, height: 12)
            Text(profile.name)
                .font(.system(size: 12, weight: .medium))
            if store.activeProfileID == profile.id {
                StatusPill(text: "Active in a window", kind: .info)
            }
            Spacer()
            Button {
                confirmDeleteProfile(profile)
            } label: {
                Image(systemName: "minus.circle")
                    .font(.system(size: 13))
                    .foregroundStyle(.red)
            }
            .buttonStyle(.plain)
            .help("Delete profile")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 44)
    }

    private func addProfile() {
        let trimmed = newName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        store.addProfile(name: trimmed)
        newName = ""
    }

    /// 删除档案（v0.9.0 件 2）：本地删除 + 可选**远端清理**。远端清理走墓碑
    /// 路径（同步协议没有服务端清域接口），先干跑报条数再确认；只动该档案的
    /// `@<profileID>` 后缀域（书签/历史/快拨），其它档案与全局域不受影响。
    private func confirmDeleteProfile(_ profile: DesireProfile) {
        let alert = NSAlert()
        alert.messageText = "Delete “\(profile.name)”?"
        alert.informativeText = "Local data (cookies, bookmarks, history, quick dials) is removed with this profile. Synced copies of this profile's bookmarks, history and quick dials stay on the sync server unless you also clean them."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Delete Locally")
        alert.addButton(withTitle: "Delete and Clean Remote…")
        alert.addButton(withTitle: "Cancel")
        let handle: (NSApplication.ModalResponse) -> Void = { response in
            switch response {
            case .alertFirstButtonReturn:
                store.removeProfile(id: profile.id)
            case .alertSecondButtonReturn:
                Task { @MainActor in
                    guard let sync = AppState.live?.syncStore else {
                        store.removeProfile(id: profile.id)
                        return
                    }
                    guard case .signedIn = sync.authState else {
                        let unavailable = NSAlert()
                        unavailable.messageText = "Remote cleanup needs sync"
                        unavailable.informativeText = "Sign in to sync to clean this profile's remote data. The profile will be deleted locally only."
                        unavailable.runModal()
                        store.removeProfile(id: profile.id)
                        return
                    }
                    let preview = try? await sync.purgeRemoteProfileData(
                        profileID: profile.id, dryRun: true)
                    let confirm = NSAlert()
                    confirm.messageText = "Clean remote data for “\(profile.name)”?"
                    confirm.informativeText = "\(preview?.total ?? 0) synced item(s) will be marked deleted on the server. This cannot be undone; other profiles are not affected."
                    confirm.alertStyle = .warning
                    confirm.addButton(withTitle: "Clean Up and Delete")
                    confirm.addButton(withTitle: "Cancel")
                    guard confirm.runModal() == .alertFirstButtonReturn else { return }
                    do {
                        _ = try await sync.purgeRemoteProfileData(
                            profileID: profile.id, dryRun: false)
                        store.removeProfile(id: profile.id)
                    } catch {
                        let failed = NSAlert()
                        failed.messageText = "Couldn't clean the remote data"
                        failed.informativeText = error.localizedDescription
                        failed.runModal()
                    }
                }
            default:
                break
            }
        }
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            alert.beginSheetModal(for: window, completionHandler: handle)
        } else {
            handle(alert.runModal())
        }
    }
}

// MARK: - Developer (automation bridge / MCP)

/// AI 原生浏览器的开发者信息区：自动化桥与 MCP server 的启动状态。
/// 只读——两者都由启动参数控制（--automation / --mcp-server）。
private struct DeveloperSection: View {
    private let launchedWithAutomation = ProcessInfo.processInfo.arguments.contains("--automation")
    private let launchedWithMCP = ProcessInfo.processInfo.arguments.contains("--mcp-server")

    var body: some View {
        SettingsSection(
            title: "Developer",
            subtitle: "Desire is an AI-native browser: agents drive it through a localhost automation bridge and an MCP server.",
            icon: "chevron.left.forwardslash.chevron.right"
        ) {
            VStack(spacing: 0) {
                bridgeRow(
                    title: "Automation Bridge",
                    detail: launchedWithAutomation
                        ? "Running on \(AutomationServer.hostPort) (launch with --automation)."
                        : "Inactive. Relaunch with --automation to enable.",
                    active: launchedWithAutomation
                )
                SettingsRowDivider()
                // Web Inspector（v0.8.94 件 6）：Release 默认关，这里可手动打开；
                // 新标签 / 下次启动生效（已开标签由"检查元素"即时打开）。
                Toggle(isOn: Binding(
                    get: { AppPrefs.defaults.bool(forKey: InspectorAccess.prefKey) },
                    set: { AppPrefs.defaults.set($0, forKey: InspectorAccess.prefKey) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Enable Web Inspector")
                            .font(.system(size: 12, weight: .medium))
                        Text(InspectorAccess.isDebugBuild
                             ? "On by default in development builds. Safari's Develop menu lists inspectable pages."
                             : "Off by default. Lets Safari's Develop menu inspect pages in Desire (new tabs or next launch).")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                SettingsRowDivider()
                bridgeRow(
                    title: "MCP Server",
                    detail: launchedWithMCP
                        ? "Running on 127.0.0.1:8798 (launch with --mcp-server)."
                        : "Inactive. Relaunch with --mcp-server to enable.",
                    active: launchedWithMCP
                )
                SettingsRowDivider()
                HStack {
                    Spacer()
                    Button {
                        NSWorkspace.shared.open(URL(string: "https://github.com/browser-rs/Desire/blob/main/docs/BRIDGE.md")!)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "book")
                                .font(.system(size: 10, weight: .medium))
                            Text("Bridge Docs")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.secondary.opacity(0.12)))
                        .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
    }

    private func bridgeRow(title: String, detail: String, active: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: active ? "dot.radiowaves.left.and.right" : "minus.circle")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(active ? .green : .secondary)
                .frame(width: 22, height: 22)
                .background(
                    Circle().fill((active ? Color.green : .secondary).opacity(0.10))
                )
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            StatusPill(text: active ? "Running" : "Off", kind: active ? .success : .info)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 44)
    }
}

// MARK: - Folder Path Row

private struct FolderPathRow: View {
    let title: String
    let subtitle: String?
    let systemImage: String
    let path: String
    let buttonTitle: String
    let action: () -> Void
    var secondaryButtonTitle: String? = nil
    var secondaryAction: (() -> Void)? = nil

    var body: some View {
        // 复用 `SettingsRow` 的骨架（图标圆片 / 标题 / 副标题 / 尾部），并让
        // 标题与按钮走 `localizedSettingText`——此前这里是 `Text(变量)`，那是
        // **verbatim** 渲染、不查字符串目录，中文界面下这几行一直是英文。
        SettingsRow(title, subtitle: subtitle, systemImage: systemImage) {
            HStack(spacing: 6) {
                Text(path)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 220, alignment: .trailing)

                if let secondaryButtonTitle, let secondaryAction {
                    SettingsCapsuleButton(secondaryButtonTitle, style: .secondary, action: secondaryAction)
                }
                SettingsCapsuleButton(buttonTitle, action: action)
            }
        }
    }
}

// MARK: - System (default browser)

/// 系统卡片：默认浏览器 / 检查更新 / 诊断。
///
/// 这三行原来是手搓的 HStack + 自绘胶囊按钮，和设置里其它地方（`SettingsRow` +
/// `SettingsCapsuleButton` + `SettingsRowDivider`）不是一套语言：图标圆片底色不同、
/// 行间没有分隔线、按钮底色有四五种近似值。现在统一走共用组件。
private struct SystemSection: View {
    @ObservedObject var settings: Settings
    @State private var isDefault = false

    var body: some View {
        SettingsSection(
            title: "System",
            subtitle: "Whether Desire is the default handler for http(s) links.",
            icon: "gear.badge"
        ) {
            SettingsRow(
                "Default Browser",
                subtitle: isDefault
                    ? "Desire is your default browser."
                    : "Set Desire as your default browser to open http and https links.",
                systemImage: "globe"
            ) {
                if isDefault {
                    StatusPill(text: "Default", kind: .success)
                } else {
                    SettingsCapsuleButton("Set as Default…") { setAsDefaultBrowser() }
                }
            }
            SettingsRowDivider()
            CheckUpdatesRow(checker: UpdateChecker.shared)
            SettingsRowDivider()
            UpdateChannelRow(checker: UpdateChecker.shared)
            RestorePreviousVersionRow(checker: UpdateChecker.shared)
            SettingsRowDivider()
            DiagnosticsRow()
            SettingsRowDivider()
            BackupRow()
            SettingsRowDivider()
            BrowserImportRow(settings: settings)
            SettingsRowDivider()
            HistoryContentIndexRow()
            SettingsRowDivider()
            DownloadPolicyRow()
        }
        .onAppear(perform: checkDefaultBrowser)
    }

    private func setAsDefaultBrowser() {
        let appURL = Bundle.main.bundleURL
        // 串行设置两个 scheme：https 成功才设 http；http 失败（罕见但发生）
        // 不再静默吞掉——重查一次实际状态而不是直接打勾。
        NSWorkspace.shared.setDefaultApplication(at: appURL, toOpenURLsWithScheme: "https") { error in
            guard error == nil else {
                Log.app.error("set default (https) failed: \(error!.localizedDescription, privacy: .public)")
                return
            }
            NSWorkspace.shared.setDefaultApplication(at: appURL, toOpenURLsWithScheme: "http") { httpError in
                if let httpError {
                    Log.app.error("set default (http) failed: \(httpError.localizedDescription, privacy: .public)")
                }
                // 以系统实际状态为准，不假设成功
                self.checkDefaultBrowser()
            }
        }
    }

    private func checkDefaultBrowser() {
        // http 与 https 都归 Desire 才算默认（外开网址走 http 的场景此前漏检）
        let httpsURL = URL(string: "https://")!
        let httpURL = URL(string: "http://")!
        let isSelf = { (url: URL) in url == Bundle.main.bundleURL }
        if let https = NSWorkspace.shared.urlForApplication(toOpen: httpsURL),
           let http = NSWorkspace.shared.urlForApplication(toOpen: httpURL) {
            isDefault = isSelf(https) && isSelf(http)
        }
    }
}

/// 诊断行：显示 MetricKit 收集到的报告。**没有报告时不给 Export 按钮**（只留
/// "在访达中显示"）——此前 Export 在没有报告时会静默变成"打开文件夹"，用户以为导出了。
private struct DiagnosticsRow: View {
    @State private var reportCount = 0
    @State private var emailMessage: String?
    @State private var showUpload = false
    /// 内容进程崩溃计数（v0.7.28）：此前只在日志里，用户/我们都没法看到。
    @ObservedObject private var browserDiagnostics = BrowserDiagnostics.shared

    private var hasReports: Bool { reportCount > 0 }

    private var lastCrashHelp: String {
        guard let last = browserDiagnostics.recentCrashes.first else { return "" }
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return "Last content-process crash: \(formatter.string(from: last.at)) — \(last.url)"
    }

    var body: some View {
        SettingsRow(
            "Diagnostics",
            subtitle: "Crash and performance reports collected via MetricKit.",
            systemImage: "stethoscope"
        ) {
            // 尾部只留紧凑图标按钮（v0.9.2 件 14）：状态胶囊移到标题下方，
            // 否则窄窗口会把"导出…/内存快照"压成竖排单字（用户截图实测）。
            HStack(spacing: 2) {
                CapsuleButton(
                    systemName: "folder",
                    action: { MetricsManager.shared.revealDiagnosticsFolder() },
                    help: String(localized: "Show in Finder"))
                    .accessibilityLabel(Text("Show in Finder"))
                if hasReports {
                    CapsuleButton(
                        systemName: "square.and.arrow.up",
                        action: exportArchive,
                        help: String(localized: "Export…"))
                        .accessibilityLabel(Text("Export…"))
                    CapsuleButton(
                        systemName: "envelope",
                        action: emailDiagnostics,
                        help: String(localized: "Email Diagnostics…"))
                        .accessibilityLabel(Text("Email Diagnostics…"))
                }
                CapsuleButton(
                    systemName: "memorychip",
                    action: { Self.logMemorySnapshot() },
                    help: String(localized: "Memory Snapshot"))
                    .accessibilityLabel(Text("Memory Snapshot"))
            }
            .fixedSize()
        } footer: {
            statusChips
                .padding(.top, 4)
        }
        .onAppear { reportCount = MetricsManager.shared.reportCount }
        .sheet(isPresented: $showUpload) {
            DiagnosticsUploadSheet()
        }
        .alert(String(localized: "Diagnostics Email"),
               isPresented: Binding(
                    get: { emailMessage != nil },
                    set: { if !$0 { emailMessage = nil } })) {
            Button(String(localized: "OK"), role: .cancel) { emailMessage = nil }
        } message: {
            Text(emailMessage ?? "")
        }
    }

    /// 状态胶囊：启动耗时 / 内容进程崩溃 / 主线程停滞 / 协作池水位 / 报告数。
    /// 放在标题下方（footer）而不是尾部，`FlowRow` 负责换行——胶囊文字
    /// 永远是横排（v0.9.2 件 14）。
    private var statusChips: some View {
        FlowRow(spacing: 6) {
            // 启动性能（v0.8.56 批 3）：首窗可交互 ms vs 700ms 预算——
            // "这版启动慢"从此可自查（分段明细走 /diag/startup 或统一日志
            // "launch audit" 行）。
            if let ms = StartupMetric.firstWindowMs {
                let over = Double(ms) > LaunchAudit.budgetMs
                StatusPill(text: String(localized: "Launch \(ms) ms"),
                           kind: over ? .warning : .neutral)
                    .help(String(localized: "First-window interactive time; budget \(Int(LaunchAudit.budgetMs)) ms. Per-phase breakdown: unified log 'launch audit' or GET /diag/startup."))
            }
            if browserDiagnostics.totalCrashes > 0 {
                StatusPill(text: "\(browserDiagnostics.totalCrashes) content crash(es)",
                           kind: .warning)
                    .help(lastCrashHelp)
            }
            // 运行健康（v0.8.61）：主线程 stall 历史 + 协作池水位。
            // 0 停滞/无积压时不显示（确定性文案走 GET /diag/health）。
            if let stall = RuntimeHealthMonitor.lastStall() {
                StatusPill(text: String(format: String(localized: "Stall %.1fs"), stall.record.seconds),
                           kind: .warning)
                    .help(String(localized: "Last detected main-thread stall (see health/last-stall.json; samples may exist)"))
            }
            let pool = CooperativePool.stats()
            if let p95 = pool.p95, pool.sampleCount >= 4 {
                let ms = Int(p95 * 1000)
                StatusPill(text: String(localized: "Pool p95 \(ms) ms"),
                           kind: ms > 2000 ? .warning : .neutral)
                    .help(String(localized: "Cooperative-pool scheduling latency (12-min window) — high values mean background tasks are starving"))
            }
            if hasReports {
                StatusPill(text: "\(reportCount)", kind: .neutral)
            }
            Button(String(localized: "Upload Diagnostics…")) { showUpload = true }
                .buttonStyle(.link)
                .font(.system(size: 10.5))
                .accessibilityLabel(Text("Upload Diagnostics…"))
        }
    }

    private func exportArchive() {
        if let archive = MetricsManager.shared.exportDiagnosticsArchive() {
            NSWorkspace.shared.activateFileViewerSelecting([archive])
        }
    }

    /// 诊断一键邮件（v0.9.8 R2）：生成/复制诊断包，打开草稿（收件人留空）。
    /// 与 composeEmail 同一条路径——**永不自动发送**。
    private func emailDiagnostics() {
        Task { @MainActor in
            switch DiagnosticsMailer.prepare() {
            case .success(let prepared):
                let result = await ComposeEmailComposer.open(prepared.plan, dryRun: false)
                if !result.composerOpened {
                    emailMessage = result.note
                }
            case .failure(let error):
                emailMessage = error.localizedDescription
            }
        }
    }

    /// 内存快照（v0.8.6 可靠性）：本进程 phys_footprint/resident + 各窗口
    /// 标签数与 webview 计数，一次性打进日志。手动触发、不做 UI 展示——
    /// 用于版本间回归对比。
    private static func logMemorySnapshot() {
        var taskEventInfo = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        var footprint: Int64 = 0
        var resident: Int64 = 0
        let kr = withUnsafeMutablePointer(to: &taskEventInfo) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        if kr == KERN_SUCCESS {
            footprint = Int64(taskEventInfo.phys_footprint)
            resident = Int64(taskEventInfo.resident_size)
        }
        func mb(_ bytes: Int64) -> String { String(format: "%.1f MB", Double(bytes) / 1_048_576) }
        var lines = [
            "memory snapshot: phys_footprint \(mb(footprint)), resident \(mb(resident))",
        ]
        var webviewCount = 0
        var tabLines: [String] = []
        for (i, manager) in TabSessionCoordinator.shared.liveManagers().enumerated() {
            let tabs = manager.tabs.count
            webviewCount += tabs
            tabLines.append("window\(i + 1): \(tabs) tabs")
        }
        lines.append("tabs (webviews): \(webviewCount) — \(tabLines.joined(separator: ", "))")
        let text = lines.joined(separator: " | ")
        Log.app.info("\(text, privacy: .public)")
    }
}

/// 统一备份与恢复（v0.7.28）：一个版本化 JSON，覆盖设置/书签/历史/阅读列表/
/// 快拨/Agent 记忆；**不含 Keychain、API Key 与对话正文**。
private struct BackupRow: View {
    @State private var note: String?
    @State private var pendingImport: PendingImport?

    private struct PendingImport: Identifiable {
        let id = UUID()
        let url: URL
        let preview: BackupService.Preview
    }

    var body: some View {
        SettingsRow(
            "Backup & Restore",
            subtitle: "Settings, bookmarks, history, reading list, quick dials, Agent memory, whiteboards, scheduled tasks, skills, RSS subscriptions, form profiles, site settings, permissions and tab groups. Keys and conversations are never included.",
            systemImage: "externaldrive"
        ) {
            HStack(spacing: 6) {
                SettingsCapsuleButton("Export…") { exportBackup() }
                SettingsCapsuleButton("Import…") { importBackup() }
            }
        }
        .alert("Backup",
               isPresented: Binding(get: { note != nil },
                                    set: { if !$0 { note = nil } })) {
            Button("OK", role: .cancel) { note = nil }
        } message: {
            Text(note ?? "")
        }
        .sheet(item: $pendingImport) { pending in
            BackupImportSheet(url: pending.url, preview: pending.preview) { message in
                note = message
            }
        }
    }

    private func exportBackup() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = BackupService.suggestedFileName()
        panel.canCreateDirectories = true
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let alert = NSAlert()
        alert.messageText = String(localized: "Protect this backup?")
        alert.informativeText = String(localized: "Encrypt with a passphrase (PBKDF2 + AES-GCM) or save plain JSON.")
        alert.addButton(withTitle: String(localized: "Encrypt"))
        alert.addButton(withTitle: String(localized: "Plain JSON"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = String(localized: "Passphrase")
        alert.accessoryView = field
        let response = alert.runModal()
        if response == .alertThirdButtonReturn { return }
        let passphrase: String? = response == .alertFirstButtonReturn ? field.stringValue : nil
        if response == .alertFirstButtonReturn, field.stringValue.isEmpty {
            note = String(localized: "Enter a passphrase first.")
            return
        }
        do {
            let result = try BackupService.export(to: url, passphrase: passphrase)
            let total = result.counts.values.reduce(0, +)
            note = String(format: String(localized: "Backup written: %lld item(s)"), total)
            NSWorkspace.shared.activateFileViewerSelecting([result.url])
        } catch {
            note = error.localizedDescription
        }
    }

    private func importBackup() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let preview = try BackupService.preview(from: url)
            pendingImport = PendingImport(url: url, preview: preview)
        } catch {
            note = error.localizedDescription
        }
    }
}


// MARK: - Custom Search Engines

private struct CustomEngineSection: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject var settings: Settings
    @State private var showAdd = false
    @State private var newName = ""
    @State private var newURL = ""
    @State private var newSuggestionURL = ""
    @State private var newKeyword = ""

    var body: some View {
        VStack(spacing: 0) {
            SettingsRowDivider()
            // 内置短关键字（v0.8.87）：与自定义引擎 keyword 共用"首词 + 查询"语法。
            HStack(spacing: 8) {
                Image(systemName: "bolt")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Text(String(localized: "Built-in shortcuts: type a keyword and a query in the address bar — gh (GitHub), ddg (DuckDuckGo), bd (Baidu), g (Google), yt (YouTube), wiki, npm, so. Custom engines use their keyword the same way."))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            SettingsRowDivider()
            if settings.customEngines.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "plus.magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Text("No custom search engines. Add one to use a private engine.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            } else {
                ForEach(Array(settings.customEngines.enumerated()), id: \.element.id) { index, engine in
                    engineRow(engine)
                    if index < settings.customEngines.count - 1 {
                        SettingsRowDivider()
                    }
                }
                SettingsRowDivider()
            }
            HStack {
                Spacer()
                Button {
                    showAdd = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .bold))
                        Text("Add Search Engine")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(.tint.opacity(0.18)))
                    .foregroundStyle(.tint)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .sheet(isPresented: $showAdd) {
            AddCustomEngineSheet(
                name: $newName,
                searchURL: $newURL,
                suggestionURL: $newSuggestionURL,
                keyword: $newKeyword,
                onCancel: { showAdd = false },
                onAdd: {
                    settings.addCustomEngine(
                        name: newName,
                        searchURL: newURL,
                        suggestionURL: newSuggestionURL,
                        keyword: newKeyword.isEmpty ? nil : newKeyword
                    )
                    newName = ""; newURL = ""; newSuggestionURL = ""; newKeyword = ""
                    showAdd = false
                }
            )
        }
    }

    private func engineRow(_ engine: CustomSearchEngine) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass.circle")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.tint)
                .frame(width: 22, height: 22)
                .background(Circle().fill(appAccent.opacity(0.12)))

            VStack(alignment: .leading, spacing: 1) {
                Text(engine.name)
                    .font(.system(size: 12, weight: .medium))
                if let host = URL(string: engine.searchURL)?.host {
                    Text(host)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button {
                settings.removeCustomEngine(engine.id)
            } label: {
                Image(systemName: "minus.circle")
                    .font(.system(size: 13))
                    .foregroundStyle(.red)
            }
            .buttonStyle(.plain)
            .help("Delete")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 44)
    }
}

// MARK: - Add Custom Engine Sheet

private struct AddCustomEngineSheet: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    @Binding var name: String
    @Binding var searchURL: String
    @Binding var suggestionURL: String
    @Binding var keyword: String
    let onCancel: () -> Void
    let onAdd: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "plus.magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.tint)
                Text("Add Search Engine")
                    .font(.system(size: 14, weight: .semibold))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Name")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                SettingsTextField(placeholder: "Wikipedia", text: $name)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Search URL")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                SettingsTextField(
                    placeholder: "https://en.wikipedia.org/wiki/Special:Search?search=",
                    text: $searchURL
                )
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Suggestion URL (optional)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                SettingsTextField(placeholder: "https://…/suggest?q=", text: $suggestionURL)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Address bar keyword (optional)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                SettingsTextField(placeholder: "wiki", text: $keyword)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Address bar keyword (optional)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                SettingsTextField(placeholder: "wiki", text: $keyword)
            }

            HStack {
                Button("Cancel", action: onCancel)
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.secondary.opacity(0.10)))
                    .foregroundStyle(.primary)

                Spacer()

                Button("Add", action: onAdd)
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(
                        Capsule().fill(
                            appAccent.opacity(canAdd ? 0.22 : 0.08)
                        )
                    )
                    .foregroundStyle(canAdd ? appAccent : .secondary)
                    .disabled(!canAdd)
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    private var canAdd: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
        && !searchURL.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

// MARK: - AccentColor → SwiftUI Color bridge

extension AccentColor {
    var color: Color {
        switch self {
        case .blue:   .blue
        case .purple: .purple
        case .pink:   .pink
        case .red:    .red
        case .orange: .orange
        case .yellow: .yellow
        case .green:  .green
        case .teal:   .teal
        }
    }
}

// MARK: - TabContainer color name → SwiftUI Color

private func swiftUIColor(for name: String) -> Color {
    switch name {
    case "orange": .orange
    case "blue":   .blue
    case "green":  .green
    case "purple": .purple
    case "pink":   .pink
    case "red":    .red
    case "teal":   .teal
    case "indigo": .indigo
    default:       .gray
    }
}

/// 浏览器数据导入入口（v0.8.0）：书签/历史/主页启动页；密码走 CSV。
private struct BrowserImportRow: View {
    @ObservedObject var settings: Settings
    @State private var showsSheet = false

    var body: some View {
        SettingsRow(
            "Import Browser Data",
            subtitle: "Bring over bookmarks, history and home/startup pages from Chrome, Edge, Brave, Arc or Safari. Passwords stay CSV-only."
        ) {
            SettingsCapsuleButton("Import…", style: .secondary) {
                showsSheet = true
            }
        }
        .sheet(isPresented: $showsSheet) {
            BrowserImportSheet(settings: settings)
        }
    }
}

/// 下载策略（v0.8.0）：低电量暂停 + 完成文件按类型归档。
private struct DownloadPolicyRow: View {
    @AppStorage("downloads.pauseOnLowPower", store: AppPrefs.defaults) private var pauseOnLowPower = true
    @AppStorage("downloads.organizeByType", store: AppPrefs.defaults) private var organizeByType = false

    var body: some View {
        SettingsRow(
            "Downloads",
            subtitle: "Low Power pauses active transfers. Completed files can be organized into type folders."
        ) {
            VStack(alignment: .trailing, spacing: 4) {
                Toggle("Pause on Low Power", isOn: $pauseOnLowPower)
                    .font(.system(size: 10.5))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                Toggle("Organize by type", isOn: $organizeByType)
                    .font(.system(size: 10.5))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }
        }
    }
}

/// 历史正文检索（v0.8.0）：默认关闭；开启后只在本机索引正文片段。
private struct HistoryContentIndexRow: View {
    @ObservedObject private var index = HistoryContentStore.shared

    var body: some View {
        SettingsRow(
            "Search Page Text",
            subtitle: index.isEnabled
                ? "\(index.count) page(s) indexed. Text stays on this Mac and is never synced."
                : "Also search the text of pages you've visited. Off by default; text stays on this Mac."
        ) {
            HStack(spacing: 10) {
                if index.isEnabled && index.count > 0 {
                    SettingsCapsuleButton("Clear", style: .secondary) {
                        index.clear()
                    }
                }
                Toggle("", isOn: Binding(
                    get: { index.isEnabled },
                    set: { index.setEnabled($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
            }
        }
    }
}


// MARK: - 下载建议静音站点（v0.8.6）

/// Agent 输入框"检测到媒体链接"提示的按站点关闭清单——这里统一解除。
/// UserDefaults `downloadSuggest.disabledHosts`（与 AgentInputBar 同键）。
private struct MutedDownloadHostsRow: View {
    @State private var hosts: [String] = []

    private func reload() {
        hosts = (AppPrefs.defaults.stringArray(forKey: "downloadSuggest.disabledHosts") ?? []).sorted()
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "bell.slash")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text("Muted Download Suggestions")
                    .font(.system(size: 12, weight: .medium))
                Text(hosts.isEmpty
                     ? String(localized: "No muted sites")
                     : hosts.joined(separator: ", "))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if !hosts.isEmpty {
                SettingsCapsuleButton("Unmute All") {
                    AppPrefs.defaults.removeObject(forKey: "downloadSuggest.disabledHosts")
                    reload()
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 44)
        .onAppear(perform: reload)
    }
}

/// 普通下载时段窗口（v0.8.81 批 5）：与批量下载同一套 `BatchDownloadWindow`
/// 判定；关掉 = 清空键（不限时段）。下载每 60s 检查一次，窗口一开就放行排队项。
private struct DownloadWindowRow: View {
    @AppStorage("downloadWindowStart", store: AppPrefs.defaults) private var start = ""
    @AppStorage("downloadWindowEnd", store: AppPrefs.defaults) private var end = ""
    @AppStorage("downloadWindowMaxMinutes", store: AppPrefs.defaults) private var maxMinutes = 0

    private var enabled: Binding<Bool> {
        Binding(
            get: { !start.isEmpty && !end.isEmpty },
            set: { on in
                if on {
                    if start.isEmpty { start = "22:00" }
                    if end.isEmpty { end = "06:00" }
                } else {
                    start = ""
                    end = ""
                    maxMinutes = 0
                }
            }
        )
    }

    var body: some View {
        SettingsRow(
            String(localized: "Download window"),
            subtitle: String(localized: "Only transfer downloads inside this local-time window. Queued rows say why they are waiting; a cross-midnight window is fine."),
            systemImage: "clock.badge.checkmark"
        ) {
            Toggle("", isOn: enabled)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        if !start.isEmpty, !end.isEmpty {
            SettingsRow(
                String(localized: "Window"),
                subtitle: String(localized: "HH:mm–HH:mm"),
                systemImage: "clock"
            ) {
                HStack(spacing: 6) {
                    TextField("22:00", text: $start)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 54)
                        .font(.system(size: 11, design: .monospaced))
                    Text("–").foregroundStyle(.secondary)
                    TextField("06:00", text: $end)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 54)
                        .font(.system(size: 11, design: .monospaced))
                }
            }
        }
    }
}
