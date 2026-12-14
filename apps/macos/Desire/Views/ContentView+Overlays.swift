import AppKit
import SwiftUI
import WebKit

/// Overlay contents for `ContentView.body`. Each builder renders the INNER
/// content of one `.overlay(alignment:)` call site — the bodies moved here
/// verbatim from `body` (roadmap L1-1), no logic changed. The visibility
/// conditionals stay INSIDE each builder so an inactive overlay renders
/// nothing at all (an always-present empty bar would still paint its
/// background).
extension ContentView {
    /// Hidden buttons that own the app-wide keyboard shortcuts (⌘L focus+
    /// select-all, ⌘[ / ⌘] navigation, ⌘G find-next, Esc, ⌘' AI panel).
    /// Every binding reads the shared `KeyboardShortcutStore`, so re-recording
    /// one in Settings re-binds it here too. Esc handlers stay hardcoded
    /// (dismissal is contextual, not a customizable command).
    @ViewBuilder
    var shortcutOverlayButtons: some View {
        // ⌘L / ⌘[ / ⌘] / ⌘G / ⇧⌘G / ⌘K / ⌘' 已全部收编进菜单
        // （File ▸ Open Location、History ▸ Back/Forward、Edit ▸ Find、
        // Agent 菜单）——隐藏按钮只保留没有菜单项的 Escape 语义。
        Button("") { hideFindBar() }
            .keyboardShortcut(.escape, modifiers: [])
            .hidden()
        if let tab = tabManager.selectedTab {
            Button("") {
                tab.browser.isPickingElement = false
                tab.browser.webView.evaluateJavaScript(WebView.exitPickerJS, completionHandler: nil)
            }
            .keyboardShortcut(.escape, modifiers: [])
            .hidden()
        }
    }

    /// "Element blocked" toast with an undo button (element blocker).
    var undoToastOverlay: some View {
        Group {
            if showUndoToast {
                HStack(spacing: 8) {
                    Text("Element blocked").font(.caption)
                    Button("Undo") {
                        if let id = lastBlockedRuleId {
                            elementBlockStore.remove(id: id)
                            tabManager.selectedTab?.browser.webView.evaluateJavaScript(
                                WebView.undoBlockJS(ruleId: id, selector: lastBlockedSelector),
                                completionHandler: nil
                            )
                        }
                        showUndoToast = false
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(appAccent)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.bar)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .padding(.bottom, 12)
                .overlayBottomTransition(visible: showUndoToast)
            }
        }
    }

    /// Brief action confirmation ("Bookmark Added", "Page Saved", …).
    /// Auto-dismisses after ~1.8 s; re-triggering replaces the payload and
    /// restarts the timer.
    var actionToastOverlay: some View {
        Group {
            if let toast = actionToast {
                HStack(spacing: 6) {
                    Image(systemName: toast.icon)
                        .font(.caption)
                        .foregroundStyle(appAccent)
                    Text(toast.text).font(.caption)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.bar)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .padding(.bottom, 12)
                .overlayBottomTransition(visible: actionToast != nil)
                .task(id: toast) {
                    try? await Task.sleep(for: .milliseconds(1800))
                    guard !Task.isCancelled else { return }
                    withAnimation(.overlaySpring) {
                        if actionToast == toast { actionToast = nil }
                    }
                }
            }
        }
    }

    /// 崩溃恢复提示（v0.9.22 ①-1）：上次异常退出且恢复了标签时出现在顶部；
    /// 「从新开始」丢掉恢复的标签、开一个新标签页；「不再提示」写偏好。
    var crashRecoveryBanner: some View {
        Group {
            if crashRecovery.visible {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.arrow.circlepath")
                        .font(.system(size: 13))
                        .foregroundStyle(.orange)
                    Text(String(format: String(localized: "Desire didn't quit normally — %lld tab(s) restored"),
                                crashRecovery.tabCount))
                        .font(.system(size: 12))
                    Spacer(minLength: 12)
                    Button(String(localized: "Start Fresh")) { crashRecovery.freshStart() }
                        .controlSize(.small)
                    Button(String(localized: "OK")) { crashRecovery.dismiss() }
                        .controlSize(.small)
                    Button(String(localized: "Don't Ask Again")) { crashRecovery.disable() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
                .frame(maxWidth: 760)
                .padding(.top, 8)
                .accessibilityIdentifier("crash.recovery.banner")
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.overlaySpring, value: crashRecovery.visible)
    }

    /// 常驻书签栏（可隐藏）。数据与书签面板/星标同源。
    @ViewBuilder
    func bookmarksBarSection(for tab: Tab) -> some View {
        Group {
            if settings.showBookmarksBar {
                BookmarksBarView(store: bookmarkStore) { url in
                    b.navigateToURL(url, for: tab)
                } onNavigateBackground: { url in
                    // 中键 / 打开全部：后台标签打开（v0.8.53 书签 2.0）。
                    tabManager.addTab(url: url,
                                      javaScriptEnabled: settings.isJavaScriptEnabled,
                                      contentBlocker: contentBlocker,
                                      videoAdBlocker: videoAdBlocker,
                                      autoPlayPolicy: settings.autoPlayPolicy,
                                      newTabPosition: settings.newTabPosition,
                                      makeActive: false)
                } onToggleVisibility: {
                    withAnimation(.layoutSpring) { settings.showBookmarksBar = false }
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.layoutSpring, value: settings.showBookmarksBar)
    }

    /// Non-blocking notice bars stacked under the toolbar: password save
    /// prompt and beforeunload leave-confirmation (same component family —
    /// replacing these sheets was 0.1.2: sheets steal focus mid-Agent-task).
    @ViewBuilder
    func noticeBars(for tab: Tab) -> some View {
        let host = tab.browser.webView.url?.host
        let canFill = passwordStore.fillSuggestion.map { suggestion in
            guard let host else { return false }
            return host == suggestion.domain
                || host.hasSuffix("." + suggestion.domain)
                || suggestion.domain.hasSuffix("." + host)
        } ?? false
        let hasNotice = passwordStore.pendingSave != nil
            || canFill
            || tab.browser.pendingWorkflowSuggestion != nil
            || tab.browser.pendingBeforeUnload != nil
            || tab.browser.pendingAuth != nil
            || tab.browser.pendingDangerousDownload != nil
            || tab.browser.pendingOTPHint != nil
        VStack(spacing: 0) {
            PasswordFillBar(store: passwordStore, canFill: canFill) { username, password in
                let js = """
                (function() {
                    var p = document.querySelector('input[type=password]');
                    if (!p) return;
                    var f = p.closest('form') || document;
                    // 与检测端同源（v0.8.56 批 4）：优先调 password-detect.js
                    // 暴露的打分选字段（autocomplete/aria/label 全认）；脚本未
                    // 注入的旧兜底 = 原固定 selector。
                    var u = null;
                    if (typeof window.__desirePickUsername === 'function') {
                        u = window.__desirePickUsername(f, p);
                    }
                    if (!u) {
                        u = f.querySelector('input[type=email], input[type=text], input[name*="user" i], input[id*="user" i], input[name*="login" i], input[id*="login" i]');
                    }
                    if (u) {
                        u.value = \(JSString.literal(username));
                        u.dispatchEvent(new Event('input', { bubbles: true }));
                    }
                    p.value = \(JSString.literal(password));
                    p.dispatchEvent(new Event('input', { bubbles: true }));
                    p.dispatchEvent(new Event('change', { bubbles: true }));
                })();
                """
                tab.browser.webView.evaluateJavaScript(js, completionHandler: nil)
            }
            PasswordSaveBar(store: passwordStore)
            WorkflowSuggestionBar(browser: tab.browser)
            BeforeUnloadBar(browser: tab.browser)
            AuthRequestBar(browser: tab.browser)
            DangerousDownloadBar(browser: tab.browser)
            OTPHintBar(browser: tab.browser)
        }
        .animation(.overlaySpring, value: hasNotice)
    }

    /// Screenshot completion toast (message published by `BrowsingActions`).
    var screenshotToastOverlay: some View {
        Group {
            if let message = b.screenshotToast {
                HStack(spacing: 8) {
                    Text(message).font(.caption)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.bar)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .padding(.bottom, 12)
                .overlayBottomTransition(visible: b.screenshotToast != nil)
            }
        }
    }

    /// Video-ad-blocker toast ("已拦截 N 个 … 广告").
    var videoAdBlockerToastOverlay: some View {
        Group {
            if let message = videoAdBlockerToast {
                HStack(spacing: 8) {
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.caption)
                        .foregroundStyle(appAccent)
                    Text(message)
                        .font(.caption.weight(.medium))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.bar)
                .clipShape(Capsule())
                .padding(.top, 8)
                .overlayTopTransition(visible: videoAdBlockerToast != nil)
            }
        }
    }

    /// DPP 事件被默认档拦下的引导条：站点支持 DPP → 一键开启本站草稿档
    /// （点完立刻生效，事件下一次触发即唤醒智能体），或去设置/徽标细配。
    var dppEventToastOverlay: some View {
        Group {
            if let toast = dppEventToast {
                HStack(spacing: 8) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.caption)
                        .foregroundStyle(.purple)
                    Text(String(localized: "页面事件 \(toast.event)（\(toast.host)）想要唤起智能体——当前已关闭"))
                        .font(.caption.weight(.medium))
                    Button {
                        PageEventHub.shared.setMode(PageEventPolicy.modeDraft, for: toast.host)
                        dppEventToast = nil
                    } label: {
                        Text(String(localized: "开启本站体验"))
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.purple.opacity(0.16)))
                    }
                    .buttonStyle(.plain)
                    Button {
                        dppEventToast = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.bar)
                .clipShape(Capsule())
                .padding(.top, 40)
                .overlayTopTransition(visible: dppEventToast != nil)
            }
        }
    }

    var autoAdCleanToastOverlay: some View {
        Group {
            if let message = autoAdCleanToast {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles.rectangle.stack")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Text(message)
                        .font(.caption.weight(.medium))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.bar)
                .clipShape(Capsule())
                .padding(.top, 8)
                .overlayTopTransition(visible: autoAdCleanToast != nil)
            }
        }
    }

    /// Translation bar (toggle from the toolbar).
    var translateBarOverlay: some View {
        Group {
            if showTranslateBar, let tab = tabManager.selectedTab {
                TranslateBar(
                    service: translationService,
                    webView: tab.browser.webView,
                    tabID: tab.id,
                    onDismiss: { showTranslateBar = false }
                )
                .overlayBottomTransition(visible: showTranslateBar)
            }
        }
    }
}


// MARK: - Notice bars

/// OTP 提示条（0.3.6）：页面出现验证码输入框时提醒（从密码管理器/
/// 短信取码），点击即消失。
private struct OTPHintBar: View {
    @ObservedObject var browser: BrowserState

    var body: some View {
        if browser.pendingOTPHint != nil {
            NoticeBar(
                icon: "clock.badge.checkmark",
                tint: .blue,
                title: String(localized: "Verification Code Field Detected"),
                subtitle: String(localized: "Grab the code from your password manager or messages, then paste it here."),
                primaryTitle: String(localized: "Got It"),
                onPrimary: { browser.pendingOTPHint = nil }
            )
        }
    }
}

/// 高危下载确认条（0.2.15 加固）：下载被决策点取消后在此放行/放弃。
private struct DangerousDownloadBar: View {
    @ObservedObject var browser: BrowserState

    var body: some View {
        if let pending = browser.pendingDangerousDownload {
            NoticeBar(
                icon: "exclamationmark.shield.fill",
                tint: .orange,
                title: String(localized: "Download Blocked: \"\(pending.filename)\""),
                subtitle: String(localized: "This file type can install software or run scripts. Download it anyway?"),
                primaryTitle: String(localized: "Download Anyway"),
                secondaryTitle: String(localized: "Dismiss"),
                onPrimary: { pending.respond(true) },
                onSecondary: { pending.respond(false) }
            )
        }
    }
}

/// 站点触发的工作流提示（v0.8.0）：点 Run 才回放，Not Now 关闭。
private struct WorkflowSuggestionBar: View {
    @Environment(\.appAccent) private var appAccent
    @ObservedObject var browser: BrowserState

    var body: some View {
        if let suggestion = browser.pendingWorkflowSuggestion {
            NoticeBar(
                icon: "wand.and.stars",
                tint: appAccent,
                title: String(localized: "Run workflow \"\(suggestion.name)\" for this site?"),
                subtitle: suggestion.host,
                primaryTitle: String(localized: "Run"),
                secondaryTitle: String(localized: "Not Now"),
                onPrimary: { run(suggestion) },
                onSecondary: { browser.pendingWorkflowSuggestion = nil }
            )
        }
    }

    private func run(_ suggestion: WorkflowSuggestion) {
        browser.pendingWorkflowSuggestion = nil
        guard let workflow = WorkflowStore.shared.workflows.first(where: {
            $0.id == suggestion.workflowID
        }) else { return }
        Task { @MainActor in
            _ = await WorkflowPlayer.run(workflow, values: [:], in: browser.webView)
        }
    }
}

private struct PasswordFillBar: View {
    @Environment(\.appAccent) private var appAccent
    @ObservedObject var store: PasswordStore
    let canFill: Bool
    let onFill: (String, String) -> Void

    var body: some View {
        if canFill, let suggestion = store.fillSuggestion {
            VStack(spacing: 4) {
                NoticeBar(
                    icon: "key.fill",
                    tint: appAccent,
                    title: String(localized: "Fill Saved Password for \(suggestion.domain)?"),
                    subtitle: String(localized: "Username: \(suggestion.username)"),
                    primaryTitle: String(localized: "Fill"),
                    secondaryTitle: String(localized: "Not Now"),
                    onPrimary: {
                        if let credentials = store.resolveFillSuggestion(true) {
                            onFill(credentials.username, credentials.password)
                        }
                    },
                    onSecondary: { store.dismissFillSuggestion() }
                )
                // 多账号（v0.8.8）：同域多条凭据 → 账号选择行。
                if store.fillCandidates.count > 1 {
                    HStack(spacing: 6) {
                        ForEach(store.fillCandidates) { candidate in
                            Button {
                                store.selectFillCandidate(candidate)
                            } label: {
                                Text(candidate.username)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .lineLimit(1)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 3)
                                    .background(
                                        Capsule().fill(candidate.entryID == suggestion.entryID
                                                       ? appAccent.opacity(0.2) : Color.secondary.opacity(0.1))
                                    )
                                    .foregroundStyle(candidate.entryID == suggestion.entryID ? appAccent : Color.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                }
            }
        }
    }
}

private struct PasswordSaveBar: View {
    @Environment(\.appAccent) private var appAccent
    @ObservedObject var store: PasswordStore

    var body: some View {
        if let pending = store.pendingSave {
            NoticeBar(
                icon: pending.isUpdate ? "key.fill" : "key.horizontal.fill",
                tint: appAccent,
                title: pending.isUpdate
                    ? String(localized: "Update Password for \(pending.domain)?")
                    : String(localized: "Save Password for \(pending.domain)?"),
                subtitle: String(localized: "Username: \(pending.username)"),
                primaryTitle: pending.isUpdate
                    ? String(localized: "Update")
                    : String(localized: "Save"),
                secondaryTitle: String(localized: "Not Now"),
                tertiaryTitle: pending.isUpdate ? nil : String(localized: "Never for This Site"),
                onPrimary: { store.resolvePendingSave(true) },
                onSecondary: { store.resolvePendingSave(false) },
                onTertiary: pending.isUpdate ? nil : {
                    store.suppress(domain: pending.domain)
                    store.resolvePendingSave(false)
                }
            )
        }
    }
}

/// HTTP Basic/Digest 的账号密码栏（v0.9.19 ①-2）。
private struct AuthRequestBar: View {
    @ObservedObject var browser: BrowserState
    @State private var username = ""
    @State private var password = ""

    var body: some View {
        if let pending = browser.pendingAuth {
            HStack(spacing: 10) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Authentication Required"))
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                    Text(pending.realm.isEmpty
                         ? pending.host
                         : "\(pending.host) · \(pending.realm)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 12)
                TextField(String(localized: "Username"), text: $username)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .frame(width: 140)
                SecureField(String(localized: "Password"), text: $password)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .frame(width: 140)
                    .onSubmit(signIn)
                Button(String(localized: "Sign In"), action: signIn)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                Button(String(localized: "Cancel")) {
                    username = ""
                    password = ""
                    browser.cancelAuth()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor))
            .overlay(alignment: .bottom) { Divider() }
        }
    }

    private func signIn() {
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !user.isEmpty else { return }
        let secret = password
        username = ""
        password = ""
        browser.resolveAuth(user: user, password: secret)
    }
}

private struct BeforeUnloadBar: View {
    @ObservedObject var browser: BrowserState

    var body: some View {
        if let pending = browser.pendingBeforeUnload {
            NoticeBar(
                icon: "exclamationmark.triangle.fill",
                tint: .orange,
                title: String(localized: "Leave This Page?"),
                subtitle: pending.message.isEmpty
                    ? String(localized: "Changes you made may not be saved.")
                    : pending.message,
                primaryTitle: String(localized: "Leave"),
                secondaryTitle: String(localized: "Stay"),
                onPrimary: { pending.respond(leave: true) },
                onSecondary: { pending.respond(leave: false) }
            )
        }
    }
}

/// Shared full-width notice bar under the toolbar: icon + title + subtitle
/// on the left, up to three actions on the right.
private struct NoticeBar: View {
    let icon: String
    let tint: Color
    let title: String
    let subtitle: String
    let primaryTitle: String
    var secondaryTitle: String? = nil
    var tertiaryTitle: String? = nil
    let onPrimary: () -> Void
    var onSecondary: (() -> Void)? = nil
    var onTertiary: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 12)
            HStack(spacing: 12) {
                Button(primaryTitle, action: onPrimary)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                if let secondaryTitle, let onSecondary {
                    Button(secondaryTitle, action: onSecondary)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                if let tertiaryTitle, let onTertiary {
                    Button(tertiaryTitle, action: onTertiary)
                        .buttonStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(alignment: .bottom) { Divider() }
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}
