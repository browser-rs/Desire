import AppKit
import SwiftUI

/// Request composer: method/protocol/URL line, resolved environment preview,
/// and Params / Headers / Body / Auth / Tests sections for the active tab.
struct APIDebugRequestEditorView: View {
    @ObservedObject var store: APIDebugStore
    @Environment(\.appAccent) private var appAccent: Color

    private var tab: APIDebugWorkspaceTab { store.activeTab }
    private var request: APIDebugRequest { store.activeTab.request }

    private var effectiveSection: APIDebugRequestSection {
        let section = tab.requestSection
        if section == .body, request.protocolKind != .http {
            return .headers
        }
        return section
    }

    var body: some View {
        VStack(spacing: 0) {
            requestHeader
            Divider().opacity(0.55)
            sectionTabBar
            Divider().opacity(0.55)
            sectionContent
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(APIDebugDesign.panelBackground)
        .accessibilityIdentifier("apiDebug.requestEditor")
    }

    // MARK: - Request line

    private var requestHeader: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                methodMenu
                protocolMenu
                urlField
                sendButton
            }
            resolvedLine
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private var methodMenu: some View {
        Menu {
            ForEach(APIDebugMethod.allCases) { method in
                Button {
                    store.mutateActiveRequest { $0.method = method }
                } label: {
                    if method == request.method {
                        Label(method.title, systemImage: "checkmark")
                    } else {
                        Text(verbatim: method.title)
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(verbatim: request.protocolKind == .websocket ? "WS" : request.method.title)
                    .font(.system(size: 11, weight: .heavy, design: .monospaced))
                    .foregroundStyle(APIDebugDesign.methodColor(request.method,
                                                                protocolKind: request.protocolKind,
                                                                accent: appAccent))
                    .lineLimit(1)
                Spacer(minLength: 2)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 9)
            .frame(width: 88, height: 34, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(APIDebugDesign.fieldBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(APIDebugDesign.border, lineWidth: 0.5)
            )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(request.protocolKind == .websocket)
        .accessibilityIdentifier("apiDebug.method")
    }

    private var protocolMenu: some View {
        Menu {
            ForEach(APIDebugProtocol.allCases) { protocolKind in
                Button {
                    store.mutateActiveRequest { $0.protocolKind = protocolKind }
                } label: {
                    if protocolKind == request.protocolKind {
                        Label(protocolKind.title, systemImage: "checkmark")
                    } else {
                        Text(verbatim: protocolKind.title)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(verbatim: protocolChipLabel)
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                Image(systemName: "chevron.down")
                    .font(.system(size: 7.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .frame(height: 34)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(APIDebugDesign.surfaceBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(APIDebugDesign.border, lineWidth: 0.5)
            )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(String(localized: "Protocol"))
        .accessibilityIdentifier("apiDebug.protocol")
    }

    private var protocolChipLabel: String {
        switch request.protocolKind {
        case .http: return "HTTP"
        case .sse: return "SSE"
        case .websocket: return "WS"
        }
    }

    private var urlField: some View {
        TextField(String(localized: "Enter request URL"), text: requestBinding(\.url))
            .textFieldStyle(.plain)
            .font(.system(size: 12, design: .monospaced))
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(APIDebugDesign.fieldBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(APIDebugDesign.border, lineWidth: 0.5)
            )
            .onSubmit { performPrimaryAction() }
            .accessibilityIdentifier("apiDebug.url")
    }

    private var sendButton: some View {
        Button {
            performPrimaryAction()
        } label: {
            HStack(spacing: 5) {
                if tab.isSending || (request.protocolKind != .http && tab.isStreaming) {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.7)
                } else {
                    Image(systemName: primaryIcon)
                        .font(.system(size: 10.5, weight: .semibold))
                }
                Text(verbatim: primaryTitle)
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(primaryForeground)
            .padding(.horizontal, 13)
            .frame(height: 34)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(primaryBackground)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("apiDebug.send")
    }

    private var primaryTitle: String {
        switch request.protocolKind {
        case .http:
            return tab.isSending ? String(localized: "Cancel") : String(localized: "Send")
        case .sse:
            return tab.isStreaming ? String(localized: "Stop") : String(localized: "Connect")
        case .websocket:
            return tab.isStreaming ? String(localized: "Disconnect") : String(localized: "Connect")
        }
    }

    private var primaryIcon: String {
        if (request.protocolKind == .http && tab.isSending)
            || (request.protocolKind != .http && tab.isStreaming) {
            return "stop.fill"
        }
        return request.protocolKind == .http ? "paperplane.fill" : "bolt.fill"
    }

    private var primaryForeground: Color {
        if (request.protocolKind == .http && tab.isSending)
            || (request.protocolKind != .http && tab.isStreaming) {
            return .red
        }
        return .white
    }

    private var primaryBackground: Color {
        if (request.protocolKind == .http && tab.isSending)
            || (request.protocolKind != .http && tab.isStreaming) {
            return Color.red.opacity(0.15)
        }
        return appAccent
    }

    private var resolvedLine: some View {
        let resolved = APIDebugDesign.resolvedSummary(request, environment: store.activeEnvironment)
        let envName = store.activeEnvironment?.name
        return HStack(spacing: 6) {
            Circle()
                .fill(envName == nil ? Color.secondary.opacity(0.5) : Color.green)
                .frame(width: 6, height: 6)
            if let envName {
                Text(String(localized: "Resolved via"))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Text(verbatim: envName)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            } else {
                Text(String(localized: "No Environment"))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Text(verbatim: resolved.isEmpty ? "—" : resolved)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            Label(String(localized: "Local direct"), systemImage: "lock")
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
            HStack(spacing: 4) {
                Text(String(localized: "Timeout"))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
                TextField("", value: requestBinding(\.timeoutSeconds),
                          format: .number.precision(.fractionLength(0...1)))
                    .textFieldStyle(.plain)
                    .font(.system(size: 10, design: .monospaced))
                    .multilineTextAlignment(.trailing)
                    .frame(width: 38, height: 21)
                    .padding(.horizontal, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(APIDebugDesign.fieldBackground)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(APIDebugDesign.border, lineWidth: 0.5)
                    )
                    .accessibilityIdentifier("apiDebug.timeout")
                Text(verbatim: "s")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    // MARK: - Section tabs

    private var sectionTabBar: some View {
        HStack(spacing: 2) {
            ForEach(visibleSections) { section in
                sectionTab(section)
            }
            Spacer(minLength: 6)
            Button {
                copyURL()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 9.5))
                    Text(String(localized: "Copy URL"))
                        .font(.system(size: 10, weight: .medium))
                }
                .foregroundStyle(appAccent)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
            .buttonStyle(.plain)
            .help(String(localized: "Copy URL"))
            .accessibilityIdentifier("apiDebug.copyURL")
        }
        .padding(.horizontal, 12)
        .frame(height: 35)
        .background(APIDebugDesign.surfaceBackground)
    }

    private var visibleSections: [APIDebugRequestSection] {
        var sections: [APIDebugRequestSection] = [.params, .headers]
        if request.protocolKind == .http {
            sections.append(.body)
        }
        sections.append(contentsOf: [.auth, .tests])
        return sections
    }

    private func sectionTab(_ section: APIDebugRequestSection) -> some View {
        let active = effectiveSection == section
        return Button {
            store.setRequestSection(section)
        } label: {
            HStack(spacing: 5) {
                Text(verbatim: sectionTitle(section))
                    .font(.system(size: 11, weight: active ? .semibold : .medium))
                if let count = sectionCount(section) {
                    Text(verbatim: "\(count)")
                        .font(.system(size: 9, weight: .semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(
                            Capsule().fill(active ? appAccent.opacity(0.18) : APIDebugDesign.subtleFill)
                        )
                        .foregroundStyle(active ? AnyShapeStyle(appAccent) : AnyShapeStyle(.tertiary))
                } else if section == .body, request.bodyMode != .none {
                    Circle()
                        .fill(Color.orange)
                        .frame(width: 5, height: 5)
                }
            }
            .foregroundStyle(active ? AnyShapeStyle(appAccent) : AnyShapeStyle(.secondary))
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(active ? appAccent.opacity(0.13) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("apiDebug.requestTab.\(section.rawValue)")
    }

    private func sectionTitle(_ section: APIDebugRequestSection) -> String {
        switch section {
        case .params: return String(localized: "Params")
        case .headers: return String(localized: "Headers")
        case .body: return String(localized: "Body")
        case .auth: return String(localized: "Auth")
        case .tests: return String(localized: "Tests")
        }
    }

    private func sectionCount(_ section: APIDebugRequestSection) -> Int? {
        switch section {
        case .params: return APIDebugInspectCore.queryPairs(from: request.url).count
        case .headers: return request.headers.count
        case .body: return nil
        case .auth: return nil
        case .tests: return request.assertions.count
        }
    }

    // MARK: - Section content

    @ViewBuilder
    private var sectionContent: some View {
        if effectiveSection == .body,
           request.bodyMode == .json || request.bodyMode == .text {
            bodySection
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .accessibilityIdentifier("apiDebug.requestContent")
        } else {
            ScrollView {
                Group {
                    switch effectiveSection {
                    case .params: paramsSection
                    case .headers: headersSection
                    case .body: bodySection
                    case .auth: authSection
                    case .tests: testsSection
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("apiDebug.requestContent")
        }
    }

    private var paramsSection: some View {
        let pairs = APIDebugInspectCore.queryPairs(from: request.url)
        return VStack(alignment: .leading, spacing: 7) {
            if pairs.isEmpty {
                Text(String(localized: "No query parameters. Add one or type directly in the URL."))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            } else {
                HStack(spacing: 6) {
                    Spacer().frame(width: 22)
                    Text(String(localized: "Name"))
                        .frame(width: 190, alignment: .leading)
                    Text(String(localized: "Value"))
                    Spacer().frame(width: 22)
                }
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 4)
                ForEach(Array(pairs.enumerated()), id: \.offset) { index, pair in
                    HStack(spacing: 6) {
                        Image(systemName: "link")
                            .font(.system(size: 9))
                            .foregroundStyle(.quaternary)
                            .frame(width: 16)
                        styledField(String(localized: "Parameter name"), text: Binding(
                            get: {
                                let list = APIDebugInspectCore.queryPairs(from: store.activeTab.request.url)
                                return list.indices.contains(index) ? list[index].name : ""
                            },
                            set: { newValue in
                                store.mutateActiveRequest {
                                    $0.url = APIDebugInspectCore.updatingQuery(in: $0.url, index: index,
                                                                                name: newValue)
                                }
                            }))
                        .frame(width: 190)
                        styledField(String(localized: "Value"), text: Binding(
                            get: {
                                let list = APIDebugInspectCore.queryPairs(from: store.activeTab.request.url)
                                return list.indices.contains(index) ? list[index].value : ""
                            },
                            set: { newValue in
                                store.mutateActiveRequest {
                                    $0.url = APIDebugInspectCore.updatingQuery(in: $0.url, index: index,
                                                                                value: newValue)
                                }
                            }))
                        Button {
                            store.mutateActiveRequest {
                                $0.url = APIDebugInspectCore.removingQuery(in: $0.url, index: index)
                            }
                        } label: {
                            Image(systemName: "xmark.circle")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                                .frame(width: 22, height: 22)
                        }
                        .buttonStyle(.plain)
                        .help(String(localized: "Remove"))
                    }
                }
            }
            HStack(spacing: 8) {
                smallAddButton(String(localized: "Add Parameter")) {
                    store.mutateActiveRequest { req in
                        var list = APIDebugInspectCore.queryPairs(from: req.url)
                        list.append(APIDebugQueryPair(name: "param", value: ""))
                        req.url = APIDebugInspectCore.setQueryPairs(in: req.url, pairs: list)
                    }
                }
                .accessibilityIdentifier("apiDebug.param.add")
                Text(String(localized: "Query parameters stay in sync with the URL."))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var headersSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            if request.headers.isEmpty {
                Text(String(localized: "No headers yet. Add one for content type, auth, or custom fields."))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            } else {
                ForEach(request.headers) { header in
                    headerRow(header)
                }
            }
            HStack(spacing: 8) {
                smallAddButton(String(localized: "Add Header")) {
                    store.addHeader()
                }
                .accessibilityIdentifier("apiDebug.header.add")
                Text(String(localized: "Authorization and cookie headers are masked in history and AI context."))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
    }

    private func headerRow(_ header: APIDebugKeyValue) -> some View {
        let current = request.headers.first(where: { $0.id == header.id }) ?? header
        return HStack(spacing: 6) {
            Toggle("", isOn: Binding(
                get: { store.activeTab.request.headers.first(where: { $0.id == header.id })?.enabled ?? true },
                set: { store.setHeader(id: header.id, enabled: $0) }))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .controlSize(.small)
            styledField(String(localized: "Header name"), text: Binding(
                get: { store.activeTab.request.headers.first(where: { $0.id == header.id })?.name ?? "" },
                set: { store.setHeader(id: header.id, name: $0) }))
                .frame(width: 190)
            styledField(String(localized: "Header value"), text: Binding(
                get: { store.activeTab.request.headers.first(where: { $0.id == header.id })?.value ?? "" },
                set: { store.setHeader(id: header.id, value: $0) }))
            Button {
                store.removeHeader(header.id)
            } label: {
                Image(systemName: "xmark.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help(String(localized: "Remove"))
            .accessibilityIdentifier("apiDebug.header.remove.\(current.id.uuidString)")
        }
        .opacity(current.enabled ? 1 : 0.58)
        .accessibilityIdentifier("apiDebug.kvRow.\(current.id.uuidString)")
    }

    private var bodySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Picker("", selection: requestBinding(\.bodyMode)) {
                    Text(String(localized: "None")).tag(APIDebugBodyMode.none)
                    Text(verbatim: "JSON").tag(APIDebugBodyMode.json)
                    Text(String(localized: "Text")).tag(APIDebugBodyMode.text)
                    Text(String(localized: "Form URL Encoded")).tag(APIDebugBodyMode.form)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 320)
                .accessibilityIdentifier("apiDebug.bodyMode")
                if request.bodyMode == .json {
                    Button {
                        store.formatJSONBody()
                    } label: {
                        Label(String(localized: "Format JSON"), systemImage: "sparkles")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(appAccent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("apiDebug.body.formatJSON")
                }
                Spacer(minLength: 4)
                if request.bodyMode == .json || request.bodyMode == .text {
                    Text(verbatim: "\(request.bodyText.utf8.count) B")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
            }
            switch request.bodyMode {
            case .none:
                VStack(spacing: 6) {
                    Image(systemName: "doc")
                        .font(.system(size: 18, weight: .light))
                        .foregroundStyle(.quaternary)
                    Text(String(localized: "No request body. Choose JSON, Text, or Form URL Encoded."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(APIDebugDesign.border, style: StrokeStyle(lineWidth: 0.7, dash: [4, 3]))
                )
            case .json, .text:
                ZStack(alignment: .topLeading) {
                    if request.bodyText.isEmpty {
                        Text(request.bodyMode == .json
                             ? String(localized: "Enter JSON body")
                             : String(localized: "Enter request body"))
                            .font(APIDebugDesign.codeFont)
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: requestBinding(\.bodyText))
                        .font(APIDebugDesign.codeFont)
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .accessibilityIdentifier("apiDebug.body.text")
                }
                .frame(minHeight: 120, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(APIDebugDesign.codeBackground)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(APIDebugDesign.border, lineWidth: 0.5)
                )
            case .form:
                VStack(alignment: .leading, spacing: 7) {
                    if request.formFields.isEmpty {
                        Text(String(localized: "No form fields yet. Add key/value pairs to encode the body."))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                    } else {
                        ForEach(request.formFields) { field in
                            formFieldRow(field)
                        }
                    }
                    smallAddButton(String(localized: "Add Field")) {
                        store.addFormField()
                    }
                    .accessibilityIdentifier("apiDebug.form.add")
                }
            }
        }
    }

    private func formFieldRow(_ field: APIDebugKeyValue) -> some View {
        let current = request.formFields.first(where: { $0.id == field.id }) ?? field
        return HStack(spacing: 6) {
            Toggle("", isOn: Binding(
                get: { store.activeTab.request.formFields.first(where: { $0.id == field.id })?.enabled ?? true },
                set: { store.setFormField(id: field.id, enabled: $0) }))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .controlSize(.small)
            styledField(String(localized: "Field name"), text: Binding(
                get: { store.activeTab.request.formFields.first(where: { $0.id == field.id })?.name ?? "" },
                set: { store.setFormField(id: field.id, name: $0) }))
                .frame(width: 190)
            styledField(String(localized: "Field value"), text: Binding(
                get: { store.activeTab.request.formFields.first(where: { $0.id == field.id })?.value ?? "" },
                set: { store.setFormField(id: field.id, value: $0) }))
            Button {
                store.removeFormField(field.id)
            } label: {
                Image(systemName: "xmark.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help(String(localized: "Remove"))
        }
        .opacity(current.enabled ? 1 : 0.58)
    }

    private var authSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("", selection: requestBinding(\.authType)) {
                Text(String(localized: "No Auth")).tag(APIDebugAuthType.none)
                Text(String(localized: "Bearer Token")).tag(APIDebugAuthType.bearer)
                Text(String(localized: "Basic Auth")).tag(APIDebugAuthType.basic)
                Text(String(localized: "API Key")).tag(APIDebugAuthType.apiKey)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 380)
            .accessibilityIdentifier("apiDebug.authType")

            switch request.authType {
            case .none:
                Text(String(localized: "This request does not use authorization."))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            case .bearer:
                authRow(label: String(localized: "Token")) {
                    styledField(String(localized: "Bearer Token"), text: requestBinding(\.authToken))
                        .accessibilityIdentifier("apiDebug.authToken")
                }
            case .basic:
                authRow(label: String(localized: "Username")) {
                    styledField(String(localized: "Username"), text: requestBinding(\.authUsername))
                }
                authRow(label: String(localized: "Password")) {
                    styledField(String(localized: "Password"), text: requestBinding(\.authPassword))
                }
            case .apiKey:
                authRow(label: String(localized: "Key")) {
                    styledField(String(localized: "Key name"), text: requestBinding(\.apiKeyName))
                }
                authRow(label: String(localized: "Value")) {
                    styledField(String(localized: "Key value"), text: requestBinding(\.apiKeyValue))
                }
                authRow(label: String(localized: "Add to")) {
                    Picker("", selection: requestBinding(\.apiKeyLocation)) {
                        Text(String(localized: "Header")).tag(APIDebugAPIKeyLocation.header)
                        Text(String(localized: "Query")).tag(APIDebugAPIKeyLocation.query)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 180)
                }
            }
            HStack(alignment: .top, spacing: 5) {
                Image(systemName: "lock")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 1)
                Text(String(localized: "Use {{name}} in the URL, headers, body, or auth fields."))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(APIDebugDesign.surfaceBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(APIDebugDesign.border, lineWidth: 0.5)
        )
    }

    private func authRow<Content: View>(label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: label)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .frame(width: 82, alignment: .trailing)
            content()
                .frame(maxWidth: 420, alignment: .leading)
            Spacer(minLength: 0)
        }
    }

    private var testsSection: some View {
        let assertions = request.assertions
        return VStack(alignment: .leading, spacing: 7) {
            if assertions.isEmpty {
                Text(String(localized: "No assertions yet. Add expectations to verify each response."))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .padding(.vertical, 6)
            } else {
                ForEach(assertions) { assertion in
                    assertionRow(assertion)
                }
            }
            HStack(spacing: 8) {
                smallAddButton(String(localized: "Add Assertion")) {
                    store.addAssertion()
                }
                .accessibilityIdentifier("apiDebug.assertion.add")
                Text(String(localized: "Assertions run automatically after each response."))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
    }

    private func assertionRow(_ assertion: APIDebugAssertion) -> some View {
        let current = request.assertions.first(where: { $0.id == assertion.id }) ?? assertion
        return HStack(spacing: 6) {
            Toggle("", isOn: Binding(
                get: { store.activeTab.request.assertions.first(where: { $0.id == assertion.id })?.enabled ?? true },
                set: { newValue in
                    store.updateAssertion(assertion.id) { $0.enabled = newValue }
                }))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .controlSize(.small)
            Picker("", selection: Binding(
                get: { store.activeTab.request.assertions.first(where: { $0.id == assertion.id })?.target ?? .statusCode },
                set: { newValue in
                    store.updateAssertion(assertion.id) { item in
                        item.target = newValue
                        if newValue != .statusCode && newValue != .durationMs,
                           item.comparison == .lessThan || item.comparison == .greaterThan {
                            item.comparison = .equals
                        }
                    }
                })) {
                ForEach(APIDebugAssertionTarget.allCases) { target in
                    Text(verbatim: assertionTargetTitle(target)).tag(target)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: 120)

            if current.target == .header || current.target == .jsonPath {
                styledField(current.target == .header
                            ? String(localized: "Header name")
                            : String(localized: "JSON path"), text: Binding(
                    get: { store.activeTab.request.assertions.first(where: { $0.id == assertion.id })?.name ?? "" },
                    set: { newValue in
                        store.updateAssertion(assertion.id) { $0.name = newValue }
                    }))
                    .frame(width: 136)
            }
            Picker("", selection: Binding(
                get: { store.activeTab.request.assertions.first(where: { $0.id == assertion.id })?.comparison ?? .equals },
                set: { newValue in
                    store.updateAssertion(assertion.id) { $0.comparison = newValue }
                })) {
                ForEach(APIDebugAssertionOperator.allCases) { op in
                    Text(verbatim: assertionOperatorTitle(op)).tag(op)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: 106)

            if current.comparison != .exists {
                styledField(String(localized: "Expected value"), text: Binding(
                    get: { store.activeTab.request.assertions.first(where: { $0.id == assertion.id })?.expected ?? "" },
                    set: { newValue in
                        store.updateAssertion(assertion.id) { $0.expected = newValue }
                    }))
            } else {
                Spacer(minLength: 0)
            }
            Button {
                store.removeAssertion(assertion.id)
            } label: {
                Image(systemName: "xmark.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help(String(localized: "Remove"))
        }
        .opacity(current.enabled ? 1 : 0.58)
        .padding(.horizontal, 7)
        .frame(minHeight: 34)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(APIDebugDesign.surfaceBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(APIDebugDesign.border, lineWidth: 0.5)
        )
    }

    private func assertionTargetTitle(_ target: APIDebugAssertionTarget) -> String {
        switch target {
        case .statusCode: return String(localized: "Status Code")
        case .durationMs: return String(localized: "Response Time")
        case .header: return String(localized: "Header")
        case .jsonPath: return String(localized: "JSON Path")
        case .bodyContains: return String(localized: "Body")
        }
    }

    private func assertionOperatorTitle(_ op: APIDebugAssertionOperator) -> String {
        switch op {
        case .equals: return String(localized: "Equals")
        case .notEquals: return String(localized: "Not Equals")
        case .contains: return String(localized: "Contains")
        case .exists: return String(localized: "Exists")
        case .lessThan: return String(localized: "Less Than")
        case .greaterThan: return String(localized: "Greater Than")
        }
    }

    // MARK: - Shared controls & bindings

    private func requestBinding<T>(_ keyPath: WritableKeyPath<APIDebugRequest, T>) -> Binding<T> {
        Binding(
            get: { store.activeTab.request[keyPath: keyPath] },
            set: { newValue in
                store.mutateActiveRequest { $0[keyPath: keyPath] = newValue }
            })
    }

    private func styledField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(APIDebugDesign.smallCodeFont)
            .padding(.horizontal, 7)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(APIDebugDesign.fieldBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(APIDebugDesign.border, lineWidth: 0.5)
            )
    }

    private func smallAddButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "plus")
                    .font(.system(size: 9.5, weight: .semibold))
                Text(verbatim: title)
                    .font(.system(size: 10.5, weight: .medium))
            }
            .foregroundStyle(appAccent)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(appAccent.opacity(0.10))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func performPrimaryAction() {
        switch request.protocolKind {
        case .http:
            if store.isSending {
                store.cancelHTTP()
            } else {
                store.sendHTTP()
            }
        case .sse:
            if store.isStreaming {
                store.stopStream()
            } else {
                store.startSSE()
            }
        case .websocket:
            if store.isStreaming {
                store.stopStream()
            } else {
                store.connectWebSocket()
            }
        }
    }

    private func copyURL() {
        let resolved = APIDebugDesign.resolvedSummary(request, environment: store.activeEnvironment)
        let value = resolved.isEmpty ? request.url : resolved
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }
}
