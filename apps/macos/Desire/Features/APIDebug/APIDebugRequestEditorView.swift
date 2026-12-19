import SwiftUI

/// Request builder: protocol/method/URL + Headers / Body / Auth tabs.
struct APIDebugRequestEditorView: View {
    @ObservedObject var store: APIDebugStore
    @Environment(\.appAccent) private var appAccent: Color
    @State private var tab: EditorTab = .headers

    private enum EditorTab: String, CaseIterable, Identifiable {
        case headers, body, auth
        var id: String { rawValue }
        var title: String {
            switch self {
            case .headers: return String(localized: "Headers")
            case .body: return String(localized: "Body")
            case .auth: return String(localized: "Auth")
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            requestLine
            Divider()
            tabBar
            Divider()
            ScrollView {
                tabContent
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityIdentifier("apiDebug.requestEditor")
    }

    private var requestLine: some View {
        HStack(spacing: 8) {
            Picker("", selection: $store.request.protocolKind) {
                ForEach(APIDebugProtocol.allCases) { protocolKind in
                    Text(verbatim: protocolKind.title).tag(protocolKind)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .frame(width: 112)
            .accessibilityIdentifier("apiDebug.protocol")

            Picker("", selection: $store.request.method) {
                ForEach(APIDebugMethod.allCases) { method in
                    Text(verbatim: method.title).tag(method)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .frame(width: 86)
            .disabled(store.request.protocolKind == .websocket)
            .accessibilityIdentifier("apiDebug.method")

            TextField(String(localized: "Enter request URL"), text: $store.request.url)
                .textFieldStyle(.plain)
                .font(.system(size: 12, design: .monospaced))
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 7)
                    .fill(Color(nsColor: .textBackgroundColor).opacity(0.8)))
                .overlay(RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 0.5))
                .onSubmit { store.performPrimaryAction() }
                .accessibilityIdentifier("apiDebug.url")

            Button {
                if store.request.protocolKind == .http, store.isSending {
                    store.cancelHTTP()
                } else if store.request.protocolKind != .http, store.isStreaming {
                    store.stopStream()
                } else {
                    store.performPrimaryAction()
                }
            } label: {
                HStack(spacing: 5) {
                    if store.isSending || (store.request.protocolKind != .http && store.isStreaming) {
                        ProgressView().controlSize(.mini)
                    }
                    Text(primaryTitle)
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
            }
            .buttonStyle(.borderedProminent)
            .tint(primaryTint)
            .accessibilityIdentifier("apiDebug.send")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var primaryTitle: String {
        switch store.request.protocolKind {
        case .http:
            return store.isSending ? String(localized: "Cancel") : String(localized: "Send")
        case .sse:
            return store.isStreaming ? String(localized: "Stop") : String(localized: "Connect")
        case .websocket:
            return store.isStreaming ? String(localized: "Disconnect") : String(localized: "Connect")
        }
    }

    private var primaryTint: Color {
        if store.request.protocolKind == .http, store.isSending { return .red }
        if store.request.protocolKind != .http, store.isStreaming { return .red }
        return appAccent
    }

    private var tabBar: some View {
        HStack(spacing: 10) {
            Picker("", selection: $tab) {
                ForEach(EditorTab.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 270)
            .accessibilityIdentifier("apiDebug.requestTab")
            Spacer(minLength: 8)
            Text(String(localized: "Timeout"))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            TextField("", value: $store.request.timeoutSeconds, format: .number.precision(.fractionLength(0...1)))
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .font(.system(size: 10.5).monospacedDigit())
                .frame(width: 48)
                .accessibilityIdentifier("apiDebug.timeout")
            Text(verbatim: "s")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    @ViewBuilder
    private var tabContent: some View {
        switch tab {
        case .headers: headersTab
        case .body: bodyTab
        case .auth: authTab
        }
    }

    // MARK: - Headers

    private var headersTab: some View {
        VStack(alignment: .leading, spacing: 7) {
            if store.request.headers.isEmpty {
                hint(String(localized: "No headers yet. Add one for content type, auth, or custom fields."))
            }
            ForEach(store.request.headers) { header in
                keyValueRow(header,
                            namePlaceholder: String(localized: "Header name"),
                            valuePlaceholder: String(localized: "Header value"),
                            nameBinding: Binding(
                                get: { lookupHeader(header.id)?.name ?? "" },
                                set: { store.setHeader(id: header.id, name: $0) }),
                            valueBinding: Binding(
                                get: { lookupHeader(header.id)?.value ?? "" },
                                set: { store.setHeader(id: header.id, value: $0) }),
                            enabledBinding: Binding(
                                get: { lookupHeader(header.id)?.enabled ?? true },
                                set: { store.setHeader(id: header.id, enabled: $0) }),
                            onRemove: { store.removeHeader(header.id) })
            }
            Button {
                store.addHeader()
            } label: {
                Label(String(localized: "Add Header"), systemImage: "plus")
                    .font(.system(size: 10.5, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(appAccent)
            .accessibilityIdentifier("apiDebug.header.add")
        }
    }

    private func lookupHeader(_ id: UUID) -> APIDebugKeyValue? {
        store.request.headers.first { $0.id == id }
    }

    @ViewBuilder
    private func keyValueRow(_ item: APIDebugKeyValue,
                             namePlaceholder: String,
                             valuePlaceholder: String,
                             nameBinding: Binding<String>,
                             valueBinding: Binding<String>,
                             enabledBinding: Binding<Bool>,
                             onRemove: @escaping () -> Void) -> some View {
        HStack(spacing: 6) {
            Toggle("", isOn: enabledBinding)
                .toggleStyle(.checkbox)
                .labelsHidden()
            TextField(namePlaceholder, text: nameBinding)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11, design: .monospaced))
                .frame(width: 190)
            TextField(valuePlaceholder, text: valueBinding)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11, design: .monospaced))
            Button(action: onRemove) {
                Image(systemName: "minus.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .help(String(localized: "Remove"))
        }
        .accessibilityIdentifier("apiDebug.kvRow.\(item.id.uuidString)")
    }

    // MARK: - Body

    private var bodyTab: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Picker("", selection: $store.request.bodyMode) {
                    Text(String(localized: "None")).tag(APIDebugBodyMode.none)
                    Text(verbatim: "JSON").tag(APIDebugBodyMode.json)
                    Text(String(localized: "Text")).tag(APIDebugBodyMode.text)
                    Text(String(localized: "Form URL Encoded")).tag(APIDebugBodyMode.form)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 320)
                .disabled(store.request.protocolKind == .websocket)
                Spacer()
                if store.request.bodyMode == .json {
                    Button {
                        store.formatJSONBody()
                    } label: {
                        Text(String(localized: "Format JSON"))
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(appAccent)
                    .accessibilityIdentifier("apiDebug.body.formatJSON")
                }
            }
            switch store.request.bodyMode {
            case .none:
                hint(String(localized: "No request body. Choose JSON, Text, or Form URL Encoded."))
            case .json, .text:
                TextEditor(text: $store.request.bodyText)
                    .font(.system(size: 11.5, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(minHeight: 124, maxHeight: 170)
                    .background(RoundedRectangle(cornerRadius: 7)
                        .fill(Color(nsColor: .textBackgroundColor).opacity(0.8)))
                    .overlay(RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(Color(nsColor: .separatorColor).opacity(0.4), lineWidth: 0.5))
                    .accessibilityIdentifier("apiDebug.body.text")
            case .form:
                if store.request.formFields.isEmpty {
                    hint(String(localized: "No form fields yet. Add key/value pairs to encode the body."))
                }
                ForEach(store.request.formFields) { field in
                    keyValueRow(field,
                                namePlaceholder: String(localized: "Field name"),
                                valuePlaceholder: String(localized: "Field value"),
                                nameBinding: Binding(
                                    get: { lookupFormField(field.id)?.name ?? "" },
                                    set: { store.setFormField(id: field.id, name: $0) }),
                                valueBinding: Binding(
                                    get: { lookupFormField(field.id)?.value ?? "" },
                                    set: { store.setFormField(id: field.id, value: $0) }),
                                enabledBinding: Binding(
                                    get: { lookupFormField(field.id)?.enabled ?? true },
                                    set: { store.setFormField(id: field.id, enabled: $0) }),
                                onRemove: { store.removeFormField(field.id) })
                }
                Button {
                    store.addFormField()
                } label: {
                    Label(String(localized: "Add Field"), systemImage: "plus")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(appAccent)
                .accessibilityIdentifier("apiDebug.form.add")
            }
        }
    }

    private func lookupFormField(_ id: UUID) -> APIDebugKeyValue? {
        store.request.formFields.first { $0.id == id }
    }

    // MARK: - Auth

    private var authTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("", selection: $store.request.authType) {
                Text(String(localized: "No Auth")).tag(APIDebugAuthType.none)
                Text(String(localized: "Bearer Token")).tag(APIDebugAuthType.bearer)
                Text(String(localized: "Basic Auth")).tag(APIDebugAuthType.basic)
                Text(String(localized: "API Key")).tag(APIDebugAuthType.apiKey)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 420)
            .accessibilityIdentifier("apiDebug.authType")

            switch store.request.authType {
            case .none:
                hint(String(localized: "This request does not use authorization."))
            case .bearer:
                labeledField(String(localized: "Token"), placeholder: String(localized: "Bearer Token"),
                             text: $store.request.authToken)
            case .basic:
                labeledField(String(localized: "Username"), placeholder: String(localized: "Username"),
                             text: $store.request.authUsername)
                labeledField(String(localized: "Password"), placeholder: String(localized: "Password"),
                             text: $store.request.authPassword)
            case .apiKey:
                labeledField(String(localized: "Key"), placeholder: String(localized: "Key name"),
                             text: $store.request.apiKeyName)
                labeledField(String(localized: "Value"), placeholder: String(localized: "Key value"),
                             text: $store.request.apiKeyValue)
                HStack(spacing: 8) {
                    Text(String(localized: "Add to"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .frame(width: 90, alignment: .trailing)
                    Picker("", selection: $store.request.apiKeyLocation) {
                        Text(String(localized: "Header")).tag(APIDebugAPIKeyLocation.header)
                        Text(String(localized: "Query")).tag(APIDebugAPIKeyLocation.query)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 180)
                }
            }
        }
    }

    private func labeledField(_ label: String, placeholder: String, text: Binding<String>) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 90, alignment: .trailing)
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11.5, design: .monospaced))
                .frame(maxWidth: 420)
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.tertiary)
            .padding(.vertical, 6)
    }
}
