import Foundation
import WebKit

/// PageWatch 离屏观察窗的 DPP 事件收集器（v0.9.13 ③-1）。
///
/// 只收 `desireProtocolEvent` 消息；事件在观察窗结束后写入 journal，
/// 不在页面里执行任何动作。
@MainActor
final class PageWatchEventCollector: NSObject, WKScriptMessageHandler {
    struct Event {
        var host: String
        var name: String
        var detail: [String: String]
    }

    private(set) var events: [Event] = []
    private let cap = 50

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.name == "desireProtocolEvent",
              let body = message.body as? [String: Any],
              let name = body["eventName"] as? String, !name.isEmpty else {
            return
        }
        let host = body["host"] as? String ?? ""
        let detail = (body["detail"] as? [String: Any])?
            .compactMapValues { "\($0)" } ?? [:]
        events.append(Event(host: host, name: name, detail: detail))
        if events.count > cap { events.removeFirst(events.count - cap) }
    }
}
