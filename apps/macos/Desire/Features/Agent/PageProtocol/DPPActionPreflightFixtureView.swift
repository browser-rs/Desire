import SwiftUI

/// v0.9.46 F-18 离屏夹具：固定 action 参数契约 + 审批前预检结果（valid / 缺参 /
/// 类型错 / 未知动作），数据在 init 用 DPPActionArgumentCore 预先算出。
struct DPPActionPreflightFixtureView: View {
    private struct Row: Identifiable {
        let id = UUID()
        let title: String
        let detail: String
        let valid: Bool
        let code: String
    }

    private let actionName: String
    private let paramLine: String
    private let rows: [Row]

    init() {
        let json = """
        {"actions":[{"name":"opsCompose","params":{"topic":{"type":"string","required":true},"count":{"type":"number","required":true},"confirm":{"type":"boolean"}},"run":"[{\\"click\\":\\"button\\"}]"}]}
        """
        let protocolObject = (try? JSONDecoder().decode(DesireProtocol.self, from: Data(json.utf8)))
        let action = protocolObject?.actions.first(where: { $0.name == "opsCompose" })
        actionName = "opsCompose"
        paramLine = DPPActionArgumentCore.describeParams(action?.params).map { row in
            let name = row["name"] as? String ?? ""
            let type = row["type"] as? String ?? "any"
            let required = (row["required"] as? Bool) == true
            return "\(name):\(type)\(required ? "*" : "")"
        }.joined(separator: "   ")

        let samples: [(String, [String: Any])] = [
            ("topic=launch · count=3 · confirm=true", ["topic": "launch", "count": 3, "confirm": true]),
            ("topic=launch · confirm=true", ["topic": "launch", "confirm": true]),
            ("topic=launch · count=three", ["topic": "launch", "count": "three"]),
            ("topic=launch · count=3 · confirm=maybe", ["topic": "launch", "count": 3, "confirm": "maybe"]),
        ]
        var computed: [Row] = []
        for (title, args) in samples {
            let result = DPPActionArgumentCore.validate(
                action: action, actionName: "opsCompose", args: args,
                availableActions: protocolObject?.actions.map(\.name) ?? [])
            switch result {
            case .success:
                computed.append(Row(title: title, detail: "valid", valid: true, code: "ok"))
            case .failure(let issue):
                computed.append(Row(title: title, detail: issue.message, valid: false,
                                    code: issue.code.rawValue))
            }
        }
        let unknown = DPPActionArgumentCore.validate(
            action: nil, actionName: "missingAction", args: [:],
            availableActions: protocolObject?.actions.map(\.name) ?? [])
        if case .failure(let issue) = unknown {
            computed.append(Row(title: "action=missingAction", detail: issue.message,
                                valid: false, code: issue.code.rawValue))
        }
        rows = computed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "checklist.checked")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tint)
                Text(String(localized: "Action Contract"))
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(String(localized: "Checked before approval"))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(String(format: String(localized: "Action: %@"), actionName))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                Text(paramLine)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
            VStack(alignment: .leading, spacing: 6) {
                ForEach(rows) { row in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: row.valid ? "checkmark.circle.fill" : "xmark.octagon.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(row.valid ? Color.green : Color.red)
                            .frame(width: 14)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: row.title)
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                            Text(verbatim: "\(row.code) · \(row.detail)")
                                .font(.system(size: 10))
                                .foregroundStyle(row.valid ? Color.secondary : Color.red)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 5)
                        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.4)))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
