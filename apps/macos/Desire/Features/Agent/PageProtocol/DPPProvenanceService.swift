import Foundation
import WebKit

/// DevTools / 桥共用的 DPP 来源报告构建（v0.9.47 F-17）。
@MainActor
enum DPPProvenanceService {
    static func report(for tab: Tab) -> DPPProvenanceCore.Report {
        let browser = tab.browser
        let pageURL = browser.webView.url ?? URL(string: tab.urlString)
        let store = DPPAdapterStore.shared
        let matching: [DPPAdapter]
        if let pageURL {
            matching = store.adapters.filter { $0.matches(url: pageURL) }
                .sorted { $0.name < $1.name }
        } else {
            matching = []
        }
        let current = pageURL.flatMap { store.adapter(for: $0) }
        let candidates = matching.map { adapter in
            DPPProvenanceCore.AdapterCandidate(
                name: adapter.name,
                enabled: store.isEnabled(adapter),
                autoDisabled: store.autoDisabled.contains(adapter.name),
                selected: adapter.name == current?.name,
                version: adapter.version)
        }
        let applied = browser.appliedAdapterSnapshot
        let frames = browser.frameProtocols.map { entry in
            DPPProvenanceCore.FrameInput(
                url: entry.url.absoluteString,
                layer: entry.layer,
                declaration: entry.declaration)
        }
        var pageMapProfile: String?
        if let path = pageURL?.path {
            pageMapProfile = browser.siteProtocol?.pageMapProfile(for: path)
        }
        return DPPProvenanceCore.report(
            pageNative: browser.pageNativeProtocol,
            pageLayer: browser.pageProtocolLayer,
            adapterName: applied?.name,
            adapterVersion: applied?.version,
            adapterProtocol: applied?.protocolBody,
            adapterCandidates: candidates,
            adapterCurrent: current?.name,
            frames: frames,
            siteProtocol: browser.siteProtocol,
            pageMapProfile: pageMapProfile,
            effective: browser.effectiveProtocol)
    }

    static func bridgeReport(for tab: Tab) -> [String: Any] {
        DPPProvenanceCore.bridgeJSON(report(for: tab))
    }
}
