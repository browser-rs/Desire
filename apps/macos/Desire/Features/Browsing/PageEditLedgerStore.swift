import Combine
import Foundation
import WebKit

/// 页面操作账本的宿主 Store（v0.9.22 ③-1）：按标签页保留 journal 批次（内存、
/// 跨导航），在 `didCommit` 把同 URL 的批次灌回页面世界，供撤销/重做与界面展示。
///
/// 生命周期：标签页关闭即清；不落盘、不跨重启（隐私边界见规划稿 ③-1）。
@MainActor
final class PageEditLedgerStore: ObservableObject {
    static let shared = PageEditLedgerStore()

    /// tabID → 批次（按时间顺序，上限 10）。
    @Published private(set) var ledgers: [UUID: [PageEditLedgerCore.Batch]] = [:]

    private init() {}

    func batches(for tabID: UUID) -> [PageEditLedgerCore.Batch] {
        ledgers[tabID] ?? []
    }

    /// 记录一批（工具调用结束时从页面世界导出）。返回落账的批次（供审计记录引用）。
    @discardableResult
    func note(payload: String, tabID: UUID, world: PageEditLedgerCore.World,
              url: String?) -> PageEditLedgerCore.Batch? {
        guard let batch = PageEditLedgerCore.batch(fromPayload: payload, world: world,
                                                   fallbackURL: url) else { return nil }
        ledgers[tabID] = PageEditLedgerCore.appended(ledgers[tabID] ?? [], batch)
        return batch
    }

    func drop(tabID: UUID) {
        ledgers.removeValue(forKey: tabID)
    }

    func clear(tabID: UUID) {
        ledgers.removeValue(forKey: tabID)
    }

    /// 新文档提交后，把同 URL 的批次灌回对应世界（幂等：JS 用导入结果替换
    /// 当前文档的批次表，重复提交不会叠加）。批次以"可重新应用"的形态进入
    /// 页面：当前值等于 before 时重做才执行，否则如实拒绝。
    func restore(tabID: UUID, url: String?, webView: WKWebView) async {
        guard let url, let all = ledgers[tabID], !all.isEmpty else { return }
        for world in PageEditLedgerCore.World.allCases {
            let matching = all.filter { $0.world == world && PageEditLedgerCore.samePage($0.url, url) }
            guard !matching.isEmpty, let json = PageEditLedgerCore.importJSON(matching) else { continue }
            _ = try? await webView.callAsyncJavaScript(
                "return __desirePageEditImport(payload)",
                arguments: ["payload": json], in: nil, contentWorld: world.contentWorld)
        }
    }

    /// 当前文档的撤销/重做栈深度（两本合并）。
    func stack(for tabID: UUID, webView: WKWebView) async -> (undo: Int, redo: Int) {
        var undo = 0
        var redo = 0
        for world in PageEditLedgerCore.World.allCases {
            let raw = try? await webView.callAsyncJavaScript(
                "return __desirePageEditStack()", arguments: [:], in: nil,
                contentWorld: world.contentWorld)
            guard let text = raw as? String, let data = text.data(using: .utf8),
                  let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            undo += (dict["undo"] as? Int) ?? 0
            redo += (dict["redo"] as? Int) ?? 0
        }
        return (undo, redo)
    }

    /// 本 webview 所属标签页 id（多窗口/后台标签都找得到）。
    static func tabID(for webView: WKWebView) -> UUID? {
        for manager in TabSessionCoordinator.shared.liveManagers() {
            if let tab = manager.tabs.first(where: { $0.browser.webView === webView }) {
                return tab.id
            }
        }
        return nil
    }

    /// 页面世界 / agentToolWorld 的内容世界映射。
    static func contentWorld(for world: PageEditLedgerCore.World) -> WKContentWorld {
        world == .page ? .page : WebView.agentToolWorld
    }
}

extension PageEditLedgerCore.World {
    var contentWorld: WKContentWorld {
        PageEditLedgerStore.contentWorld(for: self)
    }
}
