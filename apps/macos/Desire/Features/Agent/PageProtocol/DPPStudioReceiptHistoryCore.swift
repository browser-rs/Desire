import Foundation

/// Studio 本地执行回执历史核心（v0.9.37 F-08，Foundation-only 进 harness）。
///
/// 只记录已持有票据的本地执行尝试；永不保存 fill/select 值；URL 去除
/// userinfo/query/fragment；上限 50 条，最新在前。历史仅供复核/清理，不重放。
nonisolated enum DPPStudioReceiptHistoryCore {
    static let maxEntries = 50
    static let maxSelectorChars = 200
    static let maxActionChars = 120
    static let maxCodeChars = 80
    static let maxPathChars = 200

    struct StoredStep: Codable, Equatable, Sendable {
        var index: Int
        var op: String
        var selector: String
        var status: String
        var code: String?

        init(index: Int, op: String, selector: String, status: String, code: String?) {
            self.index = index
            self.op = op
            self.selector = String(selector.prefix(maxSelectorChars))
            self.status = status
            self.code = code.map { String($0.prefix(maxCodeChars)) }
        }

        private enum CodingKeys: String, CodingKey { case index, op, selector, status, code }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            index = (try? c.decodeIfPresent(Int.self, forKey: .index)) ?? nil ?? 0
            op = (try? c.decodeIfPresent(String.self, forKey: .op)) ?? nil ?? ""
            selector = String(((try? c.decodeIfPresent(String.self, forKey: .selector)) ?? nil)?.prefix(maxSelectorChars) ?? "")
            status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? nil ?? ""
            code = (try? c.decodeIfPresent(String.self, forKey: .code)) ?? nil
        }

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = ["index": index, "op": op, "selector": selector,
                                      "status": status]
            if let code { out["code"] = code }
            return out
        }
    }

    struct StoredReceipt: Codable, Equatable, Identifiable, Sendable {
        var id: UUID
        var actionName: String
        var host: String
        var pagePath: String
        var planHash: String
        var ticketID: UUID?
        var startedAt: Date
        var finishedAt: Date
        var ok: Bool
        var code: String?
        var postcondition: String
        var steps: [StoredStep]
        var stepCount: Int
        var okSteps: Int
        var failedSteps: Int

        private enum CodingKeys: String, CodingKey {
            case id, actionName, host, pagePath, planHash, ticketID, startedAt,
                 finishedAt, ok, code, postcondition, steps, stepCount,
                 okSteps, failedSteps
        }

        init(id: UUID = UUID(), actionName: String, host: String, pagePath: String,
             planHash: String, ticketID: UUID?, startedAt: Date, finishedAt: Date,
             ok: Bool, code: String?, postcondition: String, steps: [StoredStep],
             stepCount: Int, okSteps: Int, failedSteps: Int) {
            self.id = id
            self.actionName = String(actionName.prefix(maxActionChars))
            self.host = host
            self.pagePath = String(pagePath.prefix(maxPathChars))
            self.planHash = planHash
            self.ticketID = ticketID
            self.startedAt = startedAt
            self.finishedAt = finishedAt
            self.ok = ok
            self.code = code.map { String($0.prefix(maxCodeChars)) }
            self.postcondition = postcondition
            self.steps = steps
            self.stepCount = stepCount
            self.okSteps = okSteps
            self.failedSteps = failedSteps
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? nil ?? UUID()
            actionName = String(((try? c.decodeIfPresent(String.self, forKey: .actionName)) ?? nil)?.prefix(maxActionChars) ?? "")
            host = (try? c.decodeIfPresent(String.self, forKey: .host)) ?? nil ?? ""
            pagePath = String(((try? c.decodeIfPresent(String.self, forKey: .pagePath)) ?? nil)?.prefix(maxPathChars) ?? "")
            planHash = (try? c.decodeIfPresent(String.self, forKey: .planHash)) ?? nil ?? ""
            ticketID = (try? c.decodeIfPresent(UUID.self, forKey: .ticketID)) ?? nil
            startedAt = (try? c.decodeIfPresent(Date.self, forKey: .startedAt)) ?? nil ?? Date()
            finishedAt = (try? c.decodeIfPresent(Date.self, forKey: .finishedAt)) ?? nil ?? Date()
            ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? nil ?? false
            code = (try? c.decodeIfPresent(String.self, forKey: .code)) ?? nil
            postcondition = (try? c.decodeIfPresent(String.self, forKey: .postcondition)) ?? nil ?? "not-configured"
            steps = (try? c.decodeIfPresent([StoredStep].self, forKey: .steps)) ?? nil ?? []
            stepCount = (try? c.decodeIfPresent(Int.self, forKey: .stepCount)) ?? nil ?? steps.count
            okSteps = (try? c.decodeIfPresent(Int.self, forKey: .okSteps)) ?? nil
                ?? steps.filter { $0.status == "ok" }.count
            failedSteps = (try? c.decodeIfPresent(Int.self, forKey: .failedSteps)) ?? nil
                ?? steps.filter { $0.status == "failed" }.count
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(actionName, forKey: .actionName)
            try c.encode(host, forKey: .host)
            try c.encode(pagePath, forKey: .pagePath)
            try c.encode(planHash, forKey: .planHash)
            try c.encodeIfPresent(ticketID, forKey: .ticketID)
            try c.encode(startedAt, forKey: .startedAt)
            try c.encode(finishedAt, forKey: .finishedAt)
            try c.encode(ok, forKey: .ok)
            try c.encodeIfPresent(code, forKey: .code)
            try c.encode(postcondition, forKey: .postcondition)
            try c.encode(steps, forKey: .steps)
            try c.encode(stepCount, forKey: .stepCount)
            try c.encode(okSteps, forKey: .okSteps)
            try c.encode(failedSteps, forKey: .failedSteps)
        }

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "id": id.uuidString,
                "actionName": actionName,
                "host": host,
                "pagePath": pagePath,
                "planHash": planHash,
                "startedAt": DPPStudioReceiptHistoryCore.isoString(startedAt),
                "finishedAt": DPPStudioReceiptHistoryCore.isoString(finishedAt),
                "ok": ok,
                "postcondition": postcondition,
                "steps": steps.map(\.bridgeJSON),
                "stepCount": stepCount,
                "okSteps": okSteps,
                "failedSteps": failedSteps,
                "platformVerified": false,
            ]
            if let ticketID { out["ticketID"] = ticketID.uuidString }
            if let code { out["code"] = code }
            return out
        }
    }

    static func isoString(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    /// 仅保留 scheme://host[:port]/path，去除 userinfo/query/fragment；不合法输入回退剥离文本。
    static func sanitizedURL(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if var components = URLComponents(string: trimmed), let host = components.host, !host.isEmpty {
            components.user = nil
            components.password = nil
            components.query = nil
            components.fragment = nil
            let scheme = components.scheme ?? "https"
            let port = components.port.map { ":\($0)" } ?? ""
            let path = components.percentEncodedPath.isEmpty ? "/" : components.percentEncodedPath
            return String("\(scheme)://\(host)\(port)\(path)".prefix(maxPathChars))
        }
        var cut = trimmed
        if let hash = cut.firstIndex(of: "#") { cut = String(cut[..<hash]) }
        if let query = cut.firstIndex(of: "?") { cut = String(cut[..<query]) }
        return String(cut.prefix(maxPathChars))
    }

    static func stored(from receipt: DPPStudioExecutionCore.Receipt) -> StoredReceipt {
        let steps = receipt.steps.map {
            StoredStep(index: $0.index, op: $0.op, selector: $0.selector,
                       status: $0.status, code: $0.code)
        }
        return StoredReceipt(
            actionName: receipt.actionName, host: receipt.host,
            pagePath: sanitizedURL(receipt.pageURL), planHash: receipt.planHash,
            ticketID: receipt.ticketID, startedAt: receipt.startedAt,
            finishedAt: receipt.finishedAt, ok: receipt.ok, code: receipt.code,
            postcondition: receipt.postcondition, steps: steps,
            stepCount: steps.count,
            okSteps: steps.filter { $0.status == "ok" }.count,
            failedSteps: steps.filter { $0.status == "failed" }.count)
    }

    static func append(_ item: StoredReceipt, to list: [StoredReceipt]) -> [StoredReceipt] {
        var out = list.filter { $0.id != item.id }
        out.insert(item, at: 0)
        if out.count > maxEntries {
            out.removeLast(out.count - maxEntries)
        }
        return out
    }

    static func encode(_ items: [StoredReceipt]) -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try? encoder.encode(items)
    }

    static func decode(_ data: Data) -> [StoredReceipt]? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode([StoredReceipt].self, from: data)
    }
}
