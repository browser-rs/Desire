import Foundation

/// 页面操作账本（v0.9.22 ③-1 旗舰）的纯逻辑：批次上限、URL 同页判定、摘要打码、
/// JS 载荷校验与导入拼装。
///
/// 账本本身只保留**同标签页内存**（跨导航、不落盘、关标签即清）：页面里可能有
/// 个人信息，落盘要单独的隐私设计。批次由页面世界 journal 导出（原样 JSON），
/// 宿主只解析摘要，值永不进 UI/桥。
/// 进 tests/run.sh。
nonisolated enum PageEditLedgerCore {
    /// 同标签页最多保留的批次数（与 journal 的 10 批上限一致）。
    static let maxBatches = 10
    /// 单批解析摘要时最多看的字段数（防御异常载荷）。
    static let maxEntriesPerBatch = 50

    /// 账本挂在哪个内容世界：页面世界（fillForm/DPP）或 agentToolWorld（fill/select/…）。
    enum World: String, Codable, CaseIterable, Equatable {
        case page
        case agentTool

        var label: String {
            switch self {
            case .page: "page"
            case .agentTool: "agent"
            }
        }
    }

    struct FieldSummary: Equatable {
        var selector: String
        var kind: String
        var label: String?
    }

    struct Batch: Identifiable, Equatable {
        var id: String
        var world: World
        var url: String
        var createdAt: Date
        /// 页面世界导出的原始 JSON（{id,url,createdAt,entries}），导入时逐字回灌。
        var payload: String
        var fields: [FieldSummary]

        var count: Int { fields.count }
    }

    // MARK: - URL

    /// 归一化：scheme://host[:port]/path（去 query/fragment、去尾斜杠、host 小写）。
    /// 非 http(s) 返回 nil（about:blank / desire:// 不进账本）。
    static func normalizedURL(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var comps = URLComponents(string: trimmed),
              let scheme = comps.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = comps.host?.lowercased(), !host.isEmpty else { return nil }
        var path = comps.path
        if path.isEmpty { path = "/" }
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        var port = ""
        if let value = comps.port, !(scheme == "http" && value == 80),
           !(scheme == "https" && value == 443) {
            port = ":\(value)"
        }
        comps.query = nil
        comps.fragment = nil
        return "\(scheme)://\(host)\(port)\(path)"
    }

    /// 同页：归一化后相等；任一侧不是 http(s) 一律不等。
    static func samePage(_ a: String, _ b: String) -> Bool {
        guard let left = normalizedURL(a), let right = normalizedURL(b) else { return false }
        return left == right
    }

    // MARK: - 载荷

    /// 解析 JS `__desirePageEditExport()` 的载荷；entries 为空 / 结构不对 → nil。
    static func batch(fromPayload payload: String, world: World,
                      fallbackURL: String? = nil,
                      now: Date = Date()) -> Batch? {
        guard let data = payload.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = object["entries"] as? [[String: Any]], !entries.isEmpty else {
            return nil
        }
        let rawURL = (object["url"] as? String) ?? ""
        let url = rawURL.isEmpty ? (fallbackURL ?? "") : rawURL
        let id = (object["id"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? UUID().uuidString
        let createdAt: Date = {
            // JS 用毫秒时间戳；容忍秒级与缺失。
            guard let ms = object["createdAt"] as? Double, ms > 0 else { return now }
            return Date(timeIntervalSince1970: ms > 10_000_000_000 ? ms / 1000 : ms)
        }()
        var fields: [FieldSummary] = []
        for entry in entries.prefix(maxEntriesPerBatch) {
            guard let selector = entry["selector"] as? String, !selector.isEmpty else { continue }
            fields.append(FieldSummary(selector: selector,
                                       kind: (entry["kind"] as? String) ?? "text",
                                       label: entry["label"] as? String))
        }
        guard !fields.isEmpty else { return nil }
        return Batch(id: id, world: world, url: url, createdAt: createdAt,
                     payload: payload, fields: fields)
    }

    /// 追加一批并裁到上限（去重同 id，丢最旧）。
    static func appended(_ batches: [Batch], _ batch: Batch) -> [Batch] {
        var next = batches.filter { $0.id != batch.id }
        next.append(batch)
        if next.count > maxBatches { next.removeFirst(next.count - maxBatches) }
        return next
    }

    /// 给 UI/桥的摘要：字段选择器 + 类型；**值永不出现**（before/after 不解析）。
    static func summary(_ batch: Batch) -> String {
        let head = batch.fields.prefix(3).map { field -> String in
            let name = field.label?.isEmpty == false ? field.label! : field.selector
            return "\(name) [\(field.kind)]"
        }
        let more = batch.count > head.count ? " +\(batch.count - head.count)" : ""
        return head.joined(separator: ", ") + more
    }

    /// 导入载荷：同一 world 的批次按时间顺序拼成 JS 数组 JSON。
    /// payload 逐字保留，保证页面世界拿到的 before/after 不被重新编码。
    static func importJSON(_ batches: [Batch]) -> String? {
        guard !batches.isEmpty else { return nil }
        let ordered = batches.sorted { $0.createdAt < $1.createdAt }
        return "[" + ordered.map(\.payload).joined(separator: ",") + "]"
    }

    /// UI 用：按 tab 过滤某个 world 的批次（保序）。
    static func inWorld(_ batches: [Batch], _ world: World) -> [Batch] {
        batches.filter { $0.world == world }
    }
}
