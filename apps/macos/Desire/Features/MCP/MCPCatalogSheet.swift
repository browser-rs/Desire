import AppKit
import SwiftUI

/// MCP prompts / resources 浏览（v0.8.99）：设置页服务器行打开。
///
/// 只读已拉取的数据（握手时 `prompts/list` / `resources/list`），不新增网络调用。
struct MCPCatalogSheet: View {
    let serverName: String
    @ObservedObject private var store = MCPStore.shared
    @Environment(\.dismiss) private var dismiss

    private var prompts: [[String: Any]] {
        store.allPrompts().filter { ($0["server"] as? String) == serverName }
    }

    private var resources: [[String: Any]] {
        store.allResources().filter { ($0["server"] as? String) == serverName }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Prompts & Resources")
                        .font(.system(size: 14, weight: .semibold))
                    Text(serverName)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(14)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if prompts.isEmpty && resources.isEmpty {
                        Text("No prompts or resources.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    if !prompts.isEmpty {
                        Text("Prompts")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        ForEach(Array(prompts.enumerated()), id: \.offset) { _, prompt in
                            promptRow(prompt)
                        }
                    }
                    if !resources.isEmpty {
                        Text("Resources")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        ForEach(Array(resources.enumerated()), id: \.offset) { _, resource in
                            resourceRow(resource)
                        }
                    }
                }
                .padding(14)
            }

            Divider()

            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 560, height: 420)
    }

    private func promptRow(_ prompt: [String: Any]) -> some View {
        let name = prompt["name"] as? String ?? ""
        let description = prompt["description"] as? String ?? ""
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                if !description.isEmpty {
                    Text(description)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer()
            Button("Insert into Agent") {
                SendTo.agentDraft(
                    "Use mcpGetPrompt with server \"\(serverName)\" and name \"\(name)\" to render the prompt, then follow it.")
            }
            Button("Copy Name") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(name, forType: .string)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.05)))
    }

    private func resourceRow(_ resource: [String: Any]) -> some View {
        let uri = resource["uri"] as? String ?? ""
        let name = resource["name"] as? String ?? ""
        let description = resource["description"] as? String ?? ""
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name.isEmpty ? uri : name)
                    .font(.system(size: 11.5, weight: .medium))
                if !uri.isEmpty {
                    Text(uri)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if !description.isEmpty {
                    Text(description)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer()
            Button("Copy URI") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(uri, forType: .string)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.05)))
    }
}
