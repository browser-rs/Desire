import SwiftUI

/// MCP 工具参数守卫编辑器（v0.8.100）：JSON 数组，保存时校验正则与字段。
struct MCPGuardsSheet: View {
    let serverName: String
    let serverID: UUID
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = MCPStore.shared
    @State private var text: String
    @State private var error: String?

    init(serverName: String, serverID: UUID) {
        self.serverName = serverName
        self.serverID = serverID
        let guards = MCPStore.shared.servers.first(where: { $0.id == serverID })?
            .argumentGuards ?? []
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        _text = State(initialValue: (try? encoder.encode(guards))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "[]")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Argument Guards — \(serverName)")
                .font(.system(size: 14, weight: .semibold))
            Text("JSON array. Each rule: {tool, argument, mode, value}. Modes: prefix, suffix, contains, notContains, regex. All matching rules must pass before the tool runs.")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            TextEditor(text: $text)
                .font(.system(size: 11, design: .monospaced))
                .frame(minHeight: 220)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
            if let error {
                Text(error)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") { save() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 560, height: 420)
    }

    private func save() {
        guard let data = text.data(using: .utf8) else { return }
        do {
            let guards = try JSONDecoder().decode([MCPArgumentGuard].self, from: data)
            if let bad = guards.first(where: { !MCPArgumentGuardCore.isValid($0) }) {
                error = "Invalid regex in rule for \(bad.argument)"
                return
            }
            if let empty = guards.first(where: {
                $0.tool.isEmpty || $0.argument.isEmpty
            }) {
                error = "Rule for \(empty.tool.isEmpty ? "(tool)" : empty.tool) needs tool and argument"
                return
            }
            store.setArgumentGuards(guards, for: serverID)
            dismiss()
        } catch {
            self.error = "JSON error: \(error.localizedDescription)"
        }
    }
}
