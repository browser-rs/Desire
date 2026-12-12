import Combine
import WebKit
import os

@MainActor
class ContentBlockerStore: ObservableObject {
    static weak var live: ContentBlockerStore?

    @Published var isBlockingEnabled = false {
        didSet {
            guard oldValue != isBlockingEnabled else { return }
            AppPrefs.defaults.set(isBlockingEnabled, forKey: "contentBlockerEnabled")
            if isBlockingEnabled {
                ensureCompiled(kind: .ads)
            }
            reapplyAll()
        }
    }

    @Published var isTrackingEnabled = false {
        didSet {
            guard oldValue != isTrackingEnabled else { return }
            AppPrefs.defaults.set(isTrackingEnabled, forKey: "trackingProtectionEnabled")
            if isTrackingEnabled {
                ensureCompiled(kind: .tracking)
            }
            reapplyAll()
        }
    }

    private enum Kind { case ads, tracking }

    private var adRuleList: WKContentRuleList?
    private var trackingRuleList: WKContentRuleList?
    private var videoAdRulesEnabled = false
    private var compiling: Set<Kind> = []
    private var registered: [WeakBox] = []
    /// 豁免应用记录（v0.9.19 ①-3，诊断/桥用）：host → 最近一次应用结果。
    private(set) var exemptApplications: [String: (exempt: Bool, at: Date)] = [:]

    init() {
        Self.live = self
        isBlockingEnabled = AppPrefs.defaults.bool(forKey: "contentBlockerEnabled")
        // v0.9.7 件 ①-1：追踪保护新装默认开；显式关过的用户保持关。
        isTrackingEnabled = CookiePolicyCore.trackingProtectionDefault(
            stored: AppPrefs.defaults.object(forKey: "trackingProtectionEnabled"))
        videoAdRulesEnabled = VideoAdBlocker.resolvedEnabled
        if isBlockingEnabled || videoAdRulesEnabled { ensureCompiled(kind: .ads) }
        if isTrackingEnabled { ensureCompiled(kind: .tracking) }
    }

    /// Video-ad blocking owns the video rule list independently from the
    /// general web ad-blocking preference. This keeps the media toggle useful
    /// without silently enabling every generic ad filter on the web.
    func setVideoAdRulesEnabled(_ enabled: Bool) {
        guard videoAdRulesEnabled != enabled else { return }
        videoAdRulesEnabled = enabled
        if enabled { ensureCompiled(kind: .ads) }
        reapplyAll()
    }

    func register(_ controller: WKUserContentController) {
        registered.removeAll { $0.controller == nil }
        if !registered.contains(where: { $0.controller === controller }) {
            registered.append(WeakBox(controller: controller))
        }
        apply(to: controller)
    }

    func apply(to config: WKWebViewConfiguration) {
        register(config.userContentController)
    }

    /// 站点豁免（v0.9.19 ①-3）：从该 webview 的 controller 上摘掉/加回
    /// 广告与追踪规则表。导航提交时由 WebView 按站点设置调用。
    func setExempt(_ exempt: Bool, for controller: WKUserContentController,
                   host: String) {
        registered.removeAll { $0.controller == nil }
        if !registered.contains(where: { $0.controller === controller }) {
            registered.append(WeakBox(controller: controller))
        }
        guard let box = registered.first(where: { $0.controller === controller }) else {
            return
        }
        box.exempt = exempt
        if exempt {
            if let ad = adRuleList { controller.remove(ad) }
            if let tr = trackingRuleList { controller.remove(tr) }
        } else {
            apply(to: controller)
        }
        exemptApplications[host.lowercased()] = (exempt, Date())
        if exemptApplications.count > 50 {
            exemptApplications = Dictionary(uniqueKeysWithValues:
                exemptApplications.sorted { $0.value.at > $1.value.at }.prefix(50)
                    .map { ($0.key, $0.value) })
        }
    }

    func exemptionApplication(for host: String) -> (exempt: Bool, at: Date)? {
        exemptApplications[host.lowercased()]
    }

    private func ensureCompiled(kind: Kind) {
        switch kind {
        case .ads where adRuleList != nil: return
        case .tracking where trackingRuleList != nil: return
        default: break
        }
        guard !compiling.contains(kind) else { return }
        compiling.insert(kind)

        let identifier = kind == .ads ? "desire-blocker" : "desire-tracking"
        let json = kind == .ads ? adsRulesJSON : trackingRulesJSON

        // The rule-list store caches compiled lists by identifier and may
        // hand back the STALE list when we ship changed rules under the same
        // id — remove the cached entry before compiling so rule edits
        // actually take effect on the next launch.
        WKContentRuleListStore.default().removeContentRuleList(forIdentifier: identifier) { [weak self] _ in
            WKContentRuleListStore.default().compileContentRuleList(
                forIdentifier: identifier,
                encodedContentRuleList: json
            ) { [weak self] ruleList, error in
                Task { @MainActor in
                    guard let self else { return }
                    self.compiling.remove(kind)
                    guard let ruleList else {
                        Log.contentBlocking.error("rule list \(kind == .ads ? "ads" : "tracking", privacy: .public) failed to compile: \(error?.localizedDescription ?? "unknown")")
                        return
                    }
                    switch kind {
                    case .ads: self.adRuleList = ruleList
                    case .tracking: self.trackingRuleList = ruleList
                    }
                    self.reapplyAll()
                }
            }
        }
    }

    private func apply(to controller: WKUserContentController) {
        if registered.first(where: { $0.controller === controller })?.exempt == true {
            return
        }
        if (isBlockingEnabled || videoAdRulesEnabled), let ad = adRuleList { controller.add(ad) }
        if isTrackingEnabled, let tr = trackingRuleList { controller.add(tr) }
    }

    private func reapplyAll() {
        for box in registered {
            guard let c = box.controller else { continue }
            // R2-16（正确性）：`removeAllContentRuleLists()` 是 controller 级
            // 全清——会把 **FilterListStore 挂在同一个 controller 上的
            // EasyList 等社区规则一并抹掉且不补回**（每次本 store 刷新规则
            // = 社区过滤列表静默失效）。只移除自己加的两条（按标识符）。
            if let ad = adRuleList { c.remove(ad) }
            if let tr = trackingRuleList { c.remove(tr) }
            if !box.exempt { apply(to: c) }
        }
    }
}

private final class WeakBox {
    weak var controller: WKUserContentController?
    var exempt = false
    init(controller: WKUserContentController) { self.controller = controller }
}

private extension ContentBlockerStore {
    var adsRulesJSON: String { Self.rulesJSON(resource: "ContentBlockerAds") }

    var trackingRulesJSON: String { Self.rulesJSON(resource: "ContentBlockerTracking") }

    /// Rules live in bundled JSON resources (`ContentBlockerAds.json` /
    /// `ContentBlockerTracking.json`, auto-included by the file-synced
    /// group) so the filter lists can be edited without touching Swift.
    /// A missing resource is a packaging bug — degrade to an empty list and
    /// log loudly rather than crash.
    static func rulesJSON(resource: String) -> String {
        guard let url = Bundle.main.url(forResource: resource, withExtension: "json") else {
            Log.contentBlocking.error("resource not found: \(resource, privacy: .public).json")
            return "[]"
        }
        do {
            // Validate before handing to WKContentRuleList's compiler so a
            // malformed file fails with a precise message.
            let data = try Data(contentsOf: url)
            guard (try? JSONSerialization.jsonObject(with: data)) != nil,
                  let string = String(data: data, encoding: .utf8) else {
                Log.contentBlocking.error("invalid JSON in \(resource, privacy: .public).json")
                return "[]"
            }
            return string
        } catch {
            Log.contentBlocking.error("failed to read \(resource, privacy: .public).json: \(error.localizedDescription)")
            return "[]"
        }
    }
}
