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
        DesireSheetScaffold(
            icon: "shield.lefthalf.filled",
            title: String(localized: "Argument Guards — \(serverName)"),
            subtitle: String(localized: "JSON array. Each rule: {tool, argument, mode, value}. Modes: prefix, suffix, contains, notContains, regex. All matching rules must pass before the tool runs."),
            width: 560,
            height: 440,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 8) {
                    TextEditor(text: $text)
                        .font(.system(size: 11, design: .monospaced))
                        .frame(minHeight: 220)
                        .padding(5)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color(nsColor: .textBackgroundColor).opacity(0.85)))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 0.5))
                    if let error {
                        DesireSheetNotice(kind: .error, message: error)
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(String(localized: "Save")) { save() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .keyboardShortcut(.defaultAction)
                }
            }
        )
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
