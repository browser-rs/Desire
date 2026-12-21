import SwiftUI

/// 运营互动类型的本地化展示标签（回复台与模板管理共用）。
enum PromotionReplyTemplateLabels {
    static let kinds: [PromotionInteraction.Kind] = [.mention, .dm, .comment, .review]

    static func kind(_ kind: PromotionInteraction.Kind?) -> String {
        switch kind {
        case .none:
            return String(localized: "Any")
        case .some(.mention):
            return String(localized: "Mention")
        case .some(.dm):
            return String(localized: "DM")
        case .some(.comment):
            return String(localized: "Comments")
        case .some(.review):
            return String(localized: "Reviews")
        }
    }
}

/// 运营回复模板管理（v0.9.44 P-16）：自定义模板库、占位符预演与本地版本历史。
/// 模板只填入回复草稿；不发送、不改互动状态/审批/账号上下文。
struct PromotionReplyTemplateSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = PromotionReplyTemplateStore.shared

    @State private var selectedID: UUID?
    @State private var searchText = ""
    @State private var name = ""
    @State private var kind: PromotionInteraction.Kind?
    @State private var channel = ""
    @State private var templateBody = ""
    @State private var previewAuthor = ""
    @State private var previewTopic = ""
    @State private var previewPlatform = ""
    @State private var previewAccount = ""
    @State private var previewChannel = ""
    @State private var showHistory = false
    @State private var pendingDelete = false
    @State private var resultText: String?
    @State private var resultIsError = false

    init(initialTemplateID: UUID? = nil) {
        _selectedID = State(initialValue: initialTemplateID)
    }

    private var filteredTemplates: [PromotionReplyTemplateCore.Template] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return store.templates }
        return store.templates.filter { template in
            template.name.lowercased().contains(query)
                || (template.channel ?? "").lowercased().contains(query)
                || template.body.lowercased().contains(query)
                || PromotionReplyTemplateLabels.kind(template.kind).lowercased().contains(query)
        }
    }

    private var selectedTemplate: PromotionReplyTemplateCore.Template? {
        selectedID.flatMap { store.template(id: $0) }
    }

    private var previewContext: PromotionReplyTemplateCore.KnownContext {
        func trimmed(_ value: String) -> String? {
            let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }
        return PromotionReplyTemplateCore.KnownContext(
            author: trimmed(previewAuthor), topic: trimmed(previewTopic),
            platform: trimmed(previewPlatform), account: trimmed(previewAccount),
            channel: trimmed(previewChannel))
    }

    private var previewRender: PromotionReplyTemplateCore.RenderResult {
        store.render(body: templateBody, context: previewContext)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "text.bubble",
            title: String(localized: "Reply Templates"),
            subtitle: String(localized: "Templates only fill the reply draft; nothing is sent automatically."),
            width: 720,
            height: 560,
            scrollsContent: false,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("ops.replyTemplates.close")
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if store.loadWarning != nil {
                        Text(String(localized: "Some saved templates could not be read; starting with an empty library."))
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .accessibilityIdentifier("ops.replyTemplates.warning")
                    }
                    HStack(alignment: .top, spacing: 12) {
                        templateList
                        Divider()
                        editorPane
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            },
            footer: { footerContent }
        )
        .accessibilityIdentifier("ops.replyTemplates.sheet")
        .onAppear { loadInitialSelection() }
        .sheet(isPresented: $showHistory) {
            ReplyTemplateHistoryView(templateID: selectedID) { restored in
                loadTemplate(restored)
                resultText = String(localized: "Version restored.")
                resultIsError = false
            }
        }
        .confirmationDialog(
            String(localized: "Delete this template?"),
            isPresented: $pendingDelete
        ) {
            Button(String(localized: "Delete"), role: .destructive) { deleteSelected() }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "This removes the template and its local version history."))
        }
    }


    private var templateList: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(String(localized: "Templates"))
                    .font(.system(size: 11, weight: .semibold))
                Spacer()
                Text(verbatim: "\(store.templates.count)/\(PromotionReplyTemplateCore.maxTemplates)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            TextField(String(localized: "Search"), text: $searchText)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .accessibilityIdentifier("ops.replyTemplates.search")
            Button(String(localized: "New Template")) { startNewTemplate() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("ops.replyTemplates.new")
            if filteredTemplates.isEmpty {
                Text(String(localized: "No templates yet."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 6)
                    .accessibilityIdentifier("ops.replyTemplates.empty")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(filteredTemplates, id: \.id) { template in
                            templateRow(template)
                        }
                    }
                    .padding(2)
                }
                .accessibilityIdentifier("ops.replyTemplates.list")
            }
            Spacer(minLength: 0)
        }
        .frame(width: 196)
    }

    private func templateRow(_ template: PromotionReplyTemplateCore.Template) -> some View {
        let selected = selectedID == template.id
        return Button {
            loadTemplate(template)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(template.name)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(PromotionReplyTemplateLabels.kind(template.kind))
                        .font(.system(size: 9.5))
                    if let channel = template.channel, !channel.isEmpty {
                        Text(verbatim: "· \(channel)")
                            .font(.system(size: 9.5))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Text(verbatim: "\(store.versionCount(for: template.id))")
                        .font(.system(size: 9, design: .monospaced))
                }
                .foregroundStyle(.secondary)
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(selected ? Color.primary.opacity(0.10) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("ops.replyTemplates.row.\(template.id.uuidString)")
    }

    private var editorPane: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(selectedTemplate == nil
                 ? String(localized: "New Template")
                 : String(localized: "Template"))
                .font(.system(size: 12, weight: .semibold))
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Name"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField(String(localized: "Template name"), text: $name)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .accessibilityIdentifier("ops.replyTemplates.name")
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Kind"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Picker("", selection: $kind) {
                        Text(String(localized: "Any"))
                            .tag(Optional<PromotionInteraction.Kind>.none)
                        ForEach(PromotionReplyTemplateLabels.kinds, id: \.self) { option in
                            Text(PromotionReplyTemplateLabels.kind(option))
                                .tag(Optional(option))
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 116)
                    .accessibilityIdentifier("ops.replyTemplates.kind")
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Channel"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField(String(localized: "Channel (optional)"), text: $channel)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .accessibilityIdentifier("ops.replyTemplates.channel")
                }
            }
            HStack(spacing: 6) {
                Text(String(localized: "Reply body"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(verbatim: "\(templateBody.count)/\(PromotionReplyTemplateCore.maxBodyCharacters)")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(templateBody.count > PromotionReplyTemplateCore.maxBodyCharacters
                                     ? Color.red : Color.secondary)
            }
            TextEditor(text: $templateBody)
                .font(.system(size: 11.5))
                .frame(minHeight: 105)
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .stroke(Color(nsColor: .separatorColor).opacity(0.5), lineWidth: 0.5))
                .accessibilityIdentifier("ops.replyTemplates.body")
            HStack(spacing: 4) {
                Text(String(localized: "Placeholders"))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                ForEach(PromotionReplyTemplateCore.placeholderNames, id: \.self) { token in
                    Button(action: { insertPlaceholder(token) }) {
                        Text(verbatim: "{{\(token)}}")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .accessibilityIdentifier("ops.replyTemplates.chip.\(token)")
                }
                Spacer(minLength: 0)
            }
            previewPane
            Spacer(minLength: 0)
        }
    }

    private var previewPane: some View {
        let render = previewRender
        return VStack(alignment: .leading, spacing: 5) {
            Text(String(localized: "Preview"))
                .font(.system(size: 11, weight: .semibold))
            HStack(spacing: 6) {
                previewField(String(localized: "Author"), text: $previewAuthor, id: "author")
                previewField(String(localized: "Topic"), text: $previewTopic, id: "topic")
                previewField(String(localized: "Platform"), text: $previewPlatform, id: "platform")
                previewField(String(localized: "Account"), text: $previewAccount, id: "account")
                previewField(String(localized: "Channel"), text: $previewChannel, id: "channel")
            }
            ScrollView {
                Text(render.text.isEmpty ? "—" : render.text)
                    .font(.system(size: 11))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 66)
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
            .accessibilityIdentifier("ops.replyTemplates.preview")
            if !render.unknown.isEmpty {
                Text(String(format: String(localized: "Unknown placeholders: %@"),
                            render.unknown.joined(separator: ", ")))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("ops.replyTemplates.preview.unknown")
            }
            if !render.missing.isEmpty {
                Text(String(format: String(localized: "Missing values: %@"),
                            render.missing.joined(separator: ", ")))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("ops.replyTemplates.preview.missing")
            }
            if !render.truncated.isEmpty {
                Text(String(format: String(localized: "Truncated values: %@"),
                            render.truncated.joined(separator: ", ")))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("ops.replyTemplates.preview.truncated")
            }
        }
    }

    private func previewField(_ label: String, text: Binding<String>, id: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
            TextField("", text: text)
                .textFieldStyle(.roundedBorder)
                .controlSize(.mini)
                .accessibilityIdentifier("ops.replyTemplates.preview.\(id)")
        }
    }

    private var footerContent: some View {
        HStack(spacing: 8) {
            Button(String(localized: "Save")) { save() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .accessibilityIdentifier("ops.replyTemplates.save")
            Button(String(localized: "Delete")) { pendingDelete = true }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(selectedID == nil)
                .accessibilityIdentifier("ops.replyTemplates.delete")
            Button(String(localized: "History")) { showHistory = true }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(selectedID == nil)
                .accessibilityIdentifier("ops.replyTemplates.history")
            if let resultText {
                Text(resultText)
                    .font(.caption)
                    .foregroundStyle(resultIsError ? Color.red : Color.secondary)
                    .textSelection(.enabled)
                    .lineLimit(2)
                    .accessibilityIdentifier("ops.replyTemplates.result")
            }
            Spacer(minLength: 0)
        }
    }

    private func loadInitialSelection() {
        if let selectedID, let template = store.template(id: selectedID) {
            loadTemplate(template)
        } else if let first = store.templates.first {
            loadTemplate(first)
        } else {
            startNewTemplate()
        }
    }

    private func loadTemplate(_ template: PromotionReplyTemplateCore.Template) {
        selectedID = template.id
        name = template.name
        kind = template.kind
        channel = template.channel ?? ""
        templateBody = template.body
        resultText = nil
        resultIsError = false
    }

    private func startNewTemplate() {
        selectedID = nil
        name = ""
        kind = nil
        channel = ""
        templateBody = ""
        resultText = nil
        resultIsError = false
    }

    private func insertPlaceholder(_ token: String) {
        let snippet = "{{\(token)}}"
        if templateBody.isEmpty || templateBody.hasSuffix(" ") || templateBody.hasSuffix("\n") {
            templateBody += snippet
        } else {
            templateBody += " " + snippet
        }
    }

    private func save() {
        resultText = nil
        switch store.saveTemplate(id: selectedID, name: name, body: templateBody,
                                  kind: kind, channel: channel) {
        case .failure(let failure):
            resultText = String(localized: "Could not save template: \(failure.rawValue)")
            resultIsError = true
        case .success(let saved):
            loadTemplate(saved)
            resultText = String(localized: "Saved template “\(saved.name)”.")
            resultIsError = false
        }
    }

    private func deleteSelected() {
        guard let selectedID else { return }
        resultText = nil
        switch store.deleteTemplate(id: selectedID) {
        case .failure(let failure):
            resultText = String(localized: "Could not delete template: \(failure.rawValue)")
            resultIsError = true
        case .success:
            if let first = store.templates.first {
                loadTemplate(first)
            } else {
                startNewTemplate()
            }
            resultText = nil
            resultIsError = false
        }
    }
}

/// 模板本地版本历史子面板（v0.9.44 P-16）：时间/原因/diff/确认恢复/清历史。
private struct ReplyTemplateHistoryView: View {
    let templateID: UUID?
    var onRestored: (PromotionReplyTemplateCore.Template) -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = PromotionReplyTemplateStore.shared

    @State private var selectedVersionID: UUID?
    @State private var pendingRestoreID: UUID?
    @State private var pendingClear = false
    @State private var resultText: String?
    @State private var resultIsError = false

    private var current: PromotionReplyTemplateCore.Template? {
        templateID.flatMap { store.template(id: $0) }
    }

    private var entries: [PromotionReplyTemplateCore.Version] {
        guard let templateID else { return [] }
        return store.history(for: templateID)
    }

    private var selectedEntry: PromotionReplyTemplateCore.Version? {
        if let selectedVersionID,
           let found = entries.first(where: { $0.id == selectedVersionID }) {
            return found
        }
        return entries.first
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "clock.arrow.circlepath",
            title: String(localized: "Template history"),
            subtitle: current.map { String(localized: "Current: \($0.name)") },
            width: 560,
            height: 460,
            scrollsContent: false,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("ops.replyTemplates.history.close")
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if entries.isEmpty {
                        Text(String(localized: "No version history yet."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .accessibilityIdentifier("ops.replyTemplates.history.empty")
                    } else {
                        HStack(alignment: .top, spacing: 10) {
                            ScrollView {
                                LazyVStack(alignment: .leading, spacing: 4) {
                                    ForEach(entries, id: \.id) { entry in
                                        historyRow(entry)
                                    }
                                }
                                .padding(2)
                            }
                            .frame(width: 220)
                            .accessibilityIdentifier("ops.replyTemplates.history.list")
                            Divider()
                            historyDetail
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                    if let resultText {
                        Text(resultText)
                            .font(.caption)
                            .foregroundStyle(resultIsError ? Color.red : Color.secondary)
                            .accessibilityIdentifier("ops.replyTemplates.history.result")
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Button(String(localized: "Restore This Version…")) {
                        pendingRestoreID = selectedEntry?.id
                    }
                    .disabled(selectedEntry == nil || current == nil)
                    .accessibilityIdentifier("ops.replyTemplates.history.restore")
                    Button(String(localized: "Clear History…")) { pendingClear = true }
                        .disabled(entries.isEmpty)
                        .accessibilityIdentifier("ops.replyTemplates.history.clear")
                    Spacer()
                }
            }
        )
        .onAppear {
            if selectedVersionID == nil { selectedVersionID = entries.first?.id }
        }
        .confirmationDialog(
            String(localized: "Restore history version?"),
            isPresented: Binding(get: { pendingRestoreID != nil },
                                 set: { if !$0 { pendingRestoreID = nil } })
        ) {
            Button(String(localized: "Restore Version"), role: .destructive) {
                guard let versionID = pendingRestoreID else { return }
                restore(versionID)
            }
            .accessibilityIdentifier("ops.replyTemplates.history.confirmRestore")
            Button(String(localized: "Cancel"), role: .cancel) { pendingRestoreID = nil }
        } message: {
            Text(String(localized: "The current template is saved as before-restore first; the template id and creation time stay the same."))
        }
        .confirmationDialog(
            String(localized: "Clear template history?"),
            isPresented: $pendingClear
        ) {
            Button(String(localized: "Clear History"), role: .destructive) { clearHistory() }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "This only clears local version history for this template."))
        }
    }

    private func historyRow(_ entry: PromotionReplyTemplateCore.Version) -> some View {
        let selected = selectedEntry?.id == entry.id
        let isCurrent: Bool = {
            guard let current else { return false }
            let hash = PromotionReplyTemplateCore.contentHash(
                name: current.name, kind: current.kind,
                channel: current.channel, body: current.body)
            return entry.contentHash == hash
        }()
        return Button {
            selectedVersionID = entry.id
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.capturedAt.formatted(.dateTime.month().day().hour().minute()))
                    .font(.system(size: 11, weight: .medium))
                Text(entry.name.isEmpty ? "—" : entry.name)
                    .font(.system(size: 10.5))
                    .lineLimit(1)
                Text(String(format: String(localized: "%@ · %lld bytes"),
                            entry.reason.rawValue, Int64(entry.bodyBytes)))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                Text(String(entry.contentHash.prefix(12)))
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.tertiary)
                if isCurrent {
                    Text(String(localized: "Current version"))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tint)
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(selected ? Color.primary.opacity(0.10) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("ops.replyTemplates.history.row.\(entry.id.uuidString)")
    }

    @ViewBuilder
    private var historyDetail: some View {
        if let current, let entry = selectedEntry {
            let diff = PromotionReplyTemplateCore.diff(current: current, version: entry)
            VStack(alignment: .leading, spacing: 6) {
                Text(String(localized: "Selected version"))
                    .font(.system(size: 11, weight: .semibold))
                if diff.identical {
                    Text(String(localized: "No changes vs current."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(String(format: String(localized: "Changed: %@"),
                                diff.changedFields.joined(separator: ", ")))
                        .font(.system(size: 10.5, weight: .medium))
                }
                Text(String(format: String(localized: "Body change: %@ characters"),
                            diff.bodyCharDelta >= 0 ? "+\(diff.bodyCharDelta)" : "\(diff.bodyCharDelta)"))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                if !diff.placeholderAdded.isEmpty {
                    Text(String(format: String(localized: "Placeholders added: %@"),
                                diff.placeholderAdded.joined(separator: ", ")))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                if !diff.placeholderRemoved.isEmpty {
                    Text(String(format: String(localized: "Placeholders removed: %@"),
                                diff.placeholderRemoved.joined(separator: ", ")))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Text(String(localized: "Body preview"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ScrollView {
                    Text(diff.bodyPreview)
                        .font(.system(size: 10.5, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 120)
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
            .accessibilityIdentifier("ops.replyTemplates.history.detail")
        } else {
            Text(String(localized: "No version history yet."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("ops.replyTemplates.history.detail")
        }
    }

    private func restore(_ versionID: UUID) {
        pendingRestoreID = nil
        resultText = nil
        guard let templateID else { return }
        switch store.restoreVersion(templateID: templateID, versionID: versionID, confirm: true) {
        case .failure(let failure):
            resultText = String(localized: "Restore failed: \(failure.rawValue)")
            resultIsError = true
        case .success(let restored):
            onRestored(restored)
            resultText = String(localized: "Restored revision.")
            resultIsError = false
            selectedVersionID = nil
        }
    }

    private func clearHistory() {
        guard let templateID else { return }
        resultText = nil
        switch store.clearHistory(templateID: templateID, confirm: true) {
        case .failure(let failure):
            resultText = String(localized: "Could not clear history: \(failure.rawValue)")
            resultIsError = true
        case .success(let removed):
            resultText = String(localized: "Cleared \(removed) version(s).")
            resultIsError = false
            selectedVersionID = nil
        }
    }
}
