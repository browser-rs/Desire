import Combine
import Foundation

/// 站点设置总览的 Store 适配（v0.9.25 ①-1）：把四个现有 Store 转成纯逻辑输入，
/// 清理时分别调用各自既有 API；不持有备份/同步数据。
@MainActor
final class SiteSettingsOverviewModel: ObservableObject {
    private let siteSettings: SiteSettingsStore
    private let permissions: PermissionStore
    private let agentPrefs = SiteAgentPreferenceStore.shared
    private let memory = AgentMemoryStore.shared

    init(siteSettings: SiteSettingsStore, permissions: PermissionStore) {
        self.siteSettings = siteSettings
        self.permissions = permissions
    }

    func rows(query: String = "") -> [SiteSettingsOverviewCore.Row] {
        let siteInputs = siteSettings.allSettings.map { host, s in
            SiteSettingsOverviewCore.SiteInput(
                host: host, zoom: s.zoom, darkMode: s.darkMode,
                blockedSelectorCount: s.blockedSelectors.count,
                autoPlay: s.autoPlay?.rawValue, autoBilingual: s.autoBilingual,
                muted: s.muted, minFontSize: s.minFontSize, fontFamily: s.fontFamily,
                javaScript: s.javaScript, adBlockExempt: s.adBlockExempt,
                textScale: s.textScale)
        }
        let prefs = agentPrefs.preferences.map {
            SiteSettingsOverviewCore.AgentPrefInput(
                host: $0.host, autoOperate: $0.autoOperate,
                requireConfirmation: $0.requireConfirmation, alwaysIsolate: $0.alwaysIsolate)
        }
        let rules = permissions.allRules.map {
            SiteSettingsOverviewCore.PermissionInput(
                host: $0.host, type: $0.type.rawValue, decision: $0.decision.rawValue)
        }
        return SiteSettingsOverviewCore.rows(
            siteSettings: siteInputs, agentPreferences: prefs, permissions: rules,
            memoryDisabled: memory.disabledSites, query: query)
    }

    /// 清除某站全部覆盖（浏览/权限/Agent 偏好/站点记忆禁用）；不动书签/历史/Cookie。
    func clear(host raw: String) {
        guard let host = SiteSettingsOverviewCore.normalizedForClear(raw) else { return }
        siteSettings.setZoom(1.0, for: host)
        siteSettings.clearOverrides(for: host)
        // 缩放已在 setZoom(1.0) 里处理；clearOverrides 会清理剩余字段（不碰拦截规则，
        // 但 removeAllOverrides 需把 blockedSelectors 也清掉——这里逐项删）。
        for selector in siteSettings.blockedSelectors(for: host) {
            siteSettings.removeBlockedSelector(selector, for: host)
        }
        siteSettings.setMuted(false, for: host)
        siteSettings.setAutoBilingual(false, for: host)
        siteSettings.setAdBlockExempt(false, for: host)
        permissions.remove(host: host)
        agentPrefs.remove(host: host)
        memory.setSiteMemoryDisabled(false, host: host)
    }

    func clearAll() {
        let hosts = Set(rows().map(\.host))
        for host in hosts { clear(host: host) }
        siteSettings.resetAll()
        permissions.removeAll()
        for pref in agentPrefs.preferences { agentPrefs.remove(host: pref.host) }
        for host in memory.disabledSites { memory.setSiteMemoryDisabled(false, host: host) }
    }
}
