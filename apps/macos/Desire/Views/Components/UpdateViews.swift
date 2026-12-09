import SwiftUI

/// In-app update banner (toolbar area): shows when a newer release exists
/// and the user hasn't dismissed it for this tag.
struct UpdateBannerView: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject var checker: UpdateChecker

    private var installButtonTitle: String {
        switch checker.installState {
        case .downloading: String(localized: "Downloading…")
        case .installing: String(localized: "Installing…")
        case .readyToRelaunch: String(localized: "Relaunching…")
        default: String(localized: "Update & Relaunch")
        }
    }

    /// 点"安装"之前就能看到要下多少（v0.8.94：检查时就解析了资产大小）；下载中
    /// 换成百分比。
    private var subtitle: String {
        switch checker.installState {
        case .downloading:
            if checker.downloadProgress > 0.01 {
                return String(localized: "Downloading…") + " \(Int(checker.downloadProgress * 100))%"
            }
            return String(localized: "Downloading…")
        case .installing:
            return String(localized: "Installing…")
        default:
            if let bytes = checker.estimatedBytes, bytes > 0 {
                let size = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
                return size + " · " + String(localized: "Click to view release notes")
            }
            return String(localized: "Click to view release notes")
        }
    }

    var body: some View {
        if checker.hasUpdate, let tag = checker.latestTag, checker.dismissedTag != tag {
            HStack(spacing: 10) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(appAccent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "\(tag) is available"))
                        .font(.system(size: 12, weight: .medium))
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                // 自更新（0.3.8）：装在 /Applications 时可一键下载校验
                // 并重启安装。
                if checker.canSelfUpdate {
                    Button {
                        checker.installNow()
                    } label: {
                        HStack(spacing: 4) {
                            if checker.installState == .downloading || checker.installState == .installing {
                                ProgressView().controlSize(.mini)
                            }
                            Text(installButtonTitle)
                                .font(.system(size: 11, weight: .medium))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(appAccent.opacity(0.2)))
                        .foregroundStyle(appAccent)
                    }
                    .buttonStyle(.plain)
                    .disabled(checker.installState == .downloading || checker.installState == .installing)
                    if case .failed(let reason) = checker.installState {
                        Text(reason)
                            .font(.system(size: 9))
                            .foregroundStyle(.red)
                            .help(reason)
                    }
                }
                Button {
                    checker.dismissBanner()
                    if let url = checker.releasePageURL {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Text("View Release")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.secondary.opacity(0.15)))
                        .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)
                Button {
                    checker.dismissBanner()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(String(localized: "Dismiss"))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(appAccent.opacity(0.06))
            .overlay(alignment: .bottom) { Divider() }
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

/// Settings ▸ System ▸ "Check for Updates" 行。
///
/// 用统一的 `SettingsRow` + `SettingsCapsuleButton`（此前自己搓了一套 HStack +
/// 胶囊按钮，和同一卡片里其它行不一致）。三个行为上的改动：
/// - 有新版时**给出可点的动作**：装在 /Applications 就能一键更新，否则给"查看发布页"
///   ——此前只报"有新版本"，用户在这儿无事可做；
/// - 状态行带上当前版本号；
/// - 检查中不再把按钮换成固定 60pt 的转圈（宽度会跳），阶段改由状态文字表达，
///   按钮保持原宽禁用。
struct CheckUpdatesRow: View {
    @ObservedObject var checker: UpdateChecker

    private var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }

    private var hasUpdate: Bool {
        if case .available = checker.lastCheckResult { return true }
        return false
    }

    private var busy: Bool {
        checker.isChecking || checker.installState == .downloading || checker.installState == .installing
    }

    var body: some View {
        SettingsRow("Check for Updates", subtitle: statusText, systemImage: "arrow.triangle.2.circlepath") {
            HStack(spacing: 8) {
                if hasUpdate {
                    if checker.canSelfUpdate {
                        SettingsCapsuleButton(installButtonTitle, isDisabled: busy) {
                            checker.installNow()
                        }
                    }
                    SettingsCapsuleButton("View Release") {
                        NSWorkspace.shared.open(checker.releasePageURL ?? UpdateChecker.releasesURL)
                    }
                }
                // 版本号用胶囊展示（不翻译）
                StatusPill(text: "v\(currentVersion)", kind: .neutral)
                SettingsCapsuleButton("Check Now", style: .secondary, isDisabled: busy) {
                    checker.startCheck()
                }
            }
        }
    }

    private var installButtonTitle: String {
        checker.installState == .readyToRelaunch
            ? String(localized: "Restart to Update")
            : String(localized: "Install Update")
    }

    private var statusText: String {
        if checker.isChecking { return String(localized: "Checking…") }
        if case .failed(let message) = checker.installState { return message }
        switch checker.lastCheckResult {
        case .available(let tag):
            return String(localized: "\(tag) is available")
        case .upToDate:
            return String(localized: "You're up to date.")
        case .failed(let error):
            return error
        case nil:
            return String(localized: "Check GitHub Releases for the latest build.")
        }
    }
}

/// Settings ▸ System ▸「更新渠道」（v0.9.9 件 R1）：stable 默认，beta 显式选择。
struct UpdateChannelRow: View {
    @ObservedObject var checker: UpdateChecker

    var body: some View {
        SettingsRow("Update Channel", subtitle: subtitle,
                    systemImage: "arrow.triangle.branch") {
            Picker("", selection: Binding(
                get: { checker.channel },
                set: { checker.setChannel($0) })) {
                Text("Stable").tag(UpdateChannel.stable)
                Text("Beta").tag(UpdateChannel.beta)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 150)
            .help(String(localized: "Stable releases only; Beta includes prerelease builds."))
            .accessibilityLabel(Text(String(localized: "Update Channel")))
        }
    }

    private var subtitle: String {
        checker.channel == .beta
            ? String(localized: "Beta includes prerelease builds before they are promoted to stable.")
            : String(localized: "Stable releases only.")
    }
}

/// Settings ▸ System ▸「恢复上一版本」（v0.9.7 件 R2）。只在有备份时出现；
/// 恢复前弹确认，恢复=替换当前 bundle 并重启（不自动回滚）。
struct RestorePreviousVersionRow: View {
    @ObservedObject var checker: UpdateChecker
    @ObservedObject private var launchHealth = LaunchHealthStore.shared
    @State private var confirming = false

    private var busy: Bool {
        checker.installState == .downloading || checker.installState == .installing
    }

    private var subtitle: String {
        guard let previous = checker.previousVersion else { return "" }
        if launchHealth.offerRestore {
            return String(format: String(localized: "Desire did not exit cleanly %lld times in a row. v%@ (build %@) is available as a verified backup."),
                          Int64(launchHealth.consecutiveUnclean), previous.version, previous.build)
        }
        return "v\(previous.version) (build \(previous.build)) — \(String(localized: "kept from before the last update"))"
    }

    var body: some View {
        if let previous = checker.previousVersion {
            SettingsRowDivider()
            SettingsRow("Restore Previous Version",
                        subtitle: subtitle,
                        systemImage: launchHealth.offerRestore
                            ? "exclamationmark.arrow.circlepath"
                            : "arrow.uturn.backward.circle") {
                SettingsCapsuleButton("Restore", style: .secondary, isDisabled: busy) {
                    confirming = true
                }
            } footer: {
                if launchHealth.offerRestore {
                    StatusPill(text: String(localized: "Unstable startup"),
                               kind: .warning)
                        .help(String(localized: "Desire was closed unexpectedly several times. Restoring is manual — nothing changes until you confirm."))
                }
            }
            .alert("Restore Previous Build?", isPresented: $confirming) {
                Button("Cancel", role: .cancel) {}
                Button("Restore and Relaunch") {
                    Task { _ = await checker.restorePreviousVersion() }
                }
            } message: {
                Text("Desire will replace the current build with v\(previous.version) and relaunch. You can update again later.")
            }
        }
    }
}
