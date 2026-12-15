import AppKit
import SwiftUI

/// MCP 提示与资源工作台（v0.9.28 ②-1 升级）：直接调用已有 getPrompt / readResource，
/// 参数表单按 prompt 声明的 arguments 生成（required 本地拦截）、渲染/读取预览
/// 带 20,000 / 60,000 字符截断标记；不自动发送（仅复制、插入 Agent 草稿、保存文件）。
struct MCPCatalogSheet: View {
    let serverName: String
    private let initialCatalog: MCPCatalogCore.Catalog?
    @ObservedObject private var store = MCPStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var catalog = MCPCatalogCore.Catalog()
    @State private var isLoading = false
    @State private var errorMessage: String?

    @State private var expandedPromptName: String?
    @State private var promptArguments: [String: String] = [:]
    @State private var promptPreview: MCPCatalogCore.PromptPreview?
    @State private var isRenderingPrompt = false

    @State private var expandedResourceURI: String?
    @State private var resourcePreview: MCPCatalogCore.ResourcePreview?
    @State private var isLoadingResource = false
    @State private var resourceError: String?

    init(serverName: String, initialCatalog: MCPCatalogCore.Catalog? = nil) {
        self.serverName = serverName
        self.initialCatalog = initialCatalog
        _catalog = State(initialValue: initialCatalog ?? MCPCatalogCore.Catalog())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Prompts & Resources")
                        .font(.system(size: 14, weight: .semibold))
                    Text(serverName)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isLoading { ProgressView().controlSize(.small) }
                Button(String(localized: "Refresh")) {
                    Task { await refreshCatalog() }
                }
                .disabled(isLoading)
                .accessibilityIdentifier("mcp.catalog.refresh")
            }
            .padding(14)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let errorMessage, !errorMessage.isEmpty {
                        Text(errorMessage)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.red)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if catalog.isEmpty && !isLoading && (errorMessage ?? "").isEmpty {
                        Text("No prompts or resources.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    if !catalog.prompts.isEmpty {
                        Text("Prompts")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        ForEach(catalog.prompts, id: \.name) { prompt in
                            promptCard(prompt)
                        }
                    }
                    if !catalog.resources.isEmpty {
                        Text("Resources")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        ForEach(catalog.resources, id: \.uri) { resource in
                            resourceCard(resource)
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
        .frame(width: 620, height: 540)
        .task {
            guard initialCatalog == nil else { return }
            catalog = store.catalog(serverName: serverName) ?? MCPCatalogCore.Catalog()
        }
    }

    // MARK: - Prompts

    private func promptCard(_ prompt: MCPCatalogCore.Prompt) -> some View {
        let expanded = expandedPromptName == prompt.name
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(prompt.name)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    if !prompt.description.isEmpty {
                        Text(prompt.description)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer()
                Button(String(localized: "Copy Name")) { copyToPasteboard(prompt.name) }
                Button(expanded ? String(localized: "Close") : String(localized: "Open")) {
                    togglePrompt(prompt)
                }
                .accessibilityIdentifier("mcp.prompt.open")
            }
            if expanded {
                promptDetail(prompt)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.05)))
    }

    private func promptDetail(_ prompt: MCPCatalogCore.Prompt) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if prompt.arguments.isEmpty {
                Text("No arguments required.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(prompt.arguments, id: \.name) { argument in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(argument.name)
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            if argument.required {
                                Text("Required")
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundStyle(.orange)
                            }
                        }
                        if !argument.description.isEmpty {
                            Text(argument.description)
                                .font(.system(size: 9.5))
                                .foregroundStyle(.secondary)
                        }
                        TextField(String(localized: "Value"), text: Binding(
                            get: { promptArguments[argument.name] ?? "" },
                            set: { promptArguments[argument.name] = $0 }
                        ))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11))
                        .accessibilityIdentifier("mcp.prompt.arg.\(argument.name)")
                    }
                }
            }
            HStack {
                Button(isRenderingPrompt ? String(localized: "Rendering…") : String(localized: "Render")) {
                    Task { await renderPrompt(prompt) }
                }
                .disabled(isRenderingPrompt)
                .accessibilityIdentifier("mcp.prompt.render")
                Spacer()
            }
            if let preview = promptPreview {
                VStack(alignment: .leading, spacing: 5) {
                    if preview.truncated {
                        Text("Preview truncated to 20,000 characters.")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.orange)
                    }
                    ScrollView {
                        Text(preview.text)
                            .font(.system(size: 10.5, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 140)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: .textBackgroundColor)))
                    .accessibilityIdentifier("mcp.prompt.preview")
                    HStack {
                        Button(String(localized: "Copy Text")) { copyToPasteboard(preview.text) }
                        Button(String(localized: "Insert into Agent Draft")) {
                            SendTo.agentDraft(preview.text)
                        }
                        .accessibilityIdentifier("mcp.prompt.insertDraft")
                        Spacer()
                    }
                }
            }
        }
        .padding(.top, 2)
    }

    // MARK: - Resources

    private func resourceCard(_ resource: MCPCatalogCore.Resource) -> some View {
        let expanded = expandedResourceURI == resource.uri
        let title = (resource.name?.isEmpty == false) ? (resource.name ?? resource.uri) : resource.uri
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 11.5, weight: .medium))
                    Text(resource.uri)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let description = resource.description, !description.isEmpty {
                        Text(description)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    if let mime = resource.mimeType, !mime.isEmpty {
                        Text(mime)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                }
                Spacer()
                Button(String(localized: "Copy URI")) { copyToPasteboard(resource.uri) }
                Button(String(localized: "Read")) {
                    Task { await readResource(resource) }
                }
                .disabled(isLoadingResource && expanded)
                .accessibilityIdentifier("mcp.resource.read")
            }
            if expanded {
                resourceDetail(resource)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.05)))
    }

    private func resourceDetail(_ resource: MCPCatalogCore.Resource) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if isLoadingResource {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Loading…")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            } else if let resourceError, !resourceError.isEmpty {
                Text(resourceError)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let preview = resourcePreview {
                if preview.truncated {
                    Text("Preview truncated to 60,000 characters.")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.orange)
                }
                ScrollView {
                    Text(preview.text)
                        .font(.system(size: 10.5, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 160)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .textBackgroundColor)))
                .accessibilityIdentifier("mcp.resource.preview")
                HStack {
                    Button(String(localized: "Copy Text")) { copyToPasteboard(preview.text) }
                    Button(String(localized: "Save to File…")) {
                        saveResource(preview.text, resource: resource)
                    }
                    Spacer()
                }
            }
        }
        .padding(.top, 2)
    }

    // MARK: - Actions

    private func togglePrompt(_ prompt: MCPCatalogCore.Prompt) {
        errorMessage = nil
        if expandedPromptName == prompt.name {
            expandedPromptName = nil
            promptArguments = [:]
            promptPreview = nil
            return
        }
        expandedPromptName = prompt.name
        promptArguments = [:]
        promptPreview = nil
        expandedResourceURI = nil
        resourcePreview = nil
        resourceError = nil
    }

    @MainActor
    private func renderPrompt(_ prompt: MCPCatalogCore.Prompt) async {
        isRenderingPrompt = true
        errorMessage = nil
        let arguments = promptArguments
        let result = await store.renderPrompt(server: serverName, name: prompt.name,
                                              arguments: arguments)
        isRenderingPrompt = false
        guard expandedPromptName == prompt.name else { return }
        switch result {
        case .success(let preview):
            promptPreview = preview
        case .failure(let failure):
            promptPreview = nil
            errorMessage = failure.message
        }
    }

    @MainActor
    private func readResource(_ resource: MCPCatalogCore.Resource) async {
        expandedResourceURI = resource.uri
        resourcePreview = nil
        resourceError = nil
        isLoadingResource = true
        errorMessage = nil
        let result = await store.readResourcePreview(server: serverName, uri: resource.uri)
        isLoadingResource = false
        guard expandedResourceURI == resource.uri else { return }
        switch result {
        case .success(let preview):
            resourcePreview = preview
        case .failure(let failure):
            resourceError = failure.message
        }
    }

    @MainActor
    private func refreshCatalog() async {
        isLoading = true
        errorMessage = nil
        let result = await store.refreshCatalog(serverName: serverName)
        isLoading = false
        switch result {
        case .success(let updated):
            catalog = updated
            if let expandedPromptName,
               !updated.prompts.contains(where: { $0.name == expandedPromptName }) {
                self.expandedPromptName = nil
                promptArguments = [:]
                promptPreview = nil
            }
            if let expandedResourceURI,
               !updated.resources.contains(where: { $0.uri == expandedResourceURI }) {
                self.expandedResourceURI = nil
                resourcePreview = nil
                resourceError = nil
            }
        case .failure(let failure):
            errorMessage = failure.message
        }
    }

    private func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func saveResource(_ text: String, resource: MCPCatalogCore.Resource) {
        let panel = NSSavePanel()
        panel.directoryURL = StorageRoot.requiredDownloadsDirectory
        panel.nameFieldStringValue = MCPCatalogCore.suggestedFileName(
            name: resource.name, uri: resource.uri)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
