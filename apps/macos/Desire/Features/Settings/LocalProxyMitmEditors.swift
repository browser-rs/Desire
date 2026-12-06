import SwiftUI

/// HTTPS 检查的响应 mock 编辑器（URL 包含即命中，不碰源站）。
struct MockRulesEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var rules: [LocalProxySettings.MockRule]
    let onSave: ([LocalProxySettings.MockRule]) -> Void

    init(rules: [LocalProxySettings.MockRule],
         onSave: @escaping ([LocalProxySettings.MockRule]) -> Void) {
        _rules = State(initialValue: rules)
        self.onSave = onSave
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Response Mocks")
                    .font(.headline)
                Spacer()
                Button("Add Rule") { rules.append(LocalProxySettings.MockRule()) }
            }
            .padding(16)

            Divider()

            ScrollView {
                VStack(spacing: 12) {
                    ForEach($rules) { $rule in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                TextField("URL contains", text: $rule.urlContains)
                                    .textFieldStyle(.roundedBorder)
                                TextField("200", value: $rule.status, format: .number)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 64)
                                Button {
                                    rules.removeAll { $0.id == rule.id }
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.red)
                                .accessibilityLabel(Text("Delete"))
                            }
                            TextField("Content-Type", text: $rule.contentType)
                                .textFieldStyle(.roundedBorder)
                            TextEditor(text: $rule.body)
                                .font(.system(size: 11, design: .monospaced))
                                .frame(height: 64)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(Color.secondary.opacity(0.25), lineWidth: 0.5)
                                )
                        }
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(Color.secondary.opacity(0.05))
                        )
                    }
                }
                .padding(16)
            }

            Divider()

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    onSave(rules.filter { !$0.urlContains.isEmpty })
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 560, height: 480)
    }
}

/// HTTPS 检查的请求头覆盖编辑器（同名覆盖，不存在则追加）。
struct HeaderRulesEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var rules: [LocalProxySettings.HeaderRule]
    let onSave: ([LocalProxySettings.HeaderRule]) -> Void

    init(rules: [LocalProxySettings.HeaderRule],
         onSave: @escaping ([LocalProxySettings.HeaderRule]) -> Void) {
        _rules = State(initialValue: rules)
        self.onSave = onSave
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Request Header Overrides")
                    .font(.headline)
                Spacer()
                Button("Add Rule") { rules.append(LocalProxySettings.HeaderRule()) }
            }
            .padding(16)

            Divider()

            ScrollView {
                VStack(spacing: 8) {
                    ForEach($rules) { $rule in
                        HStack(spacing: 8) {
                            TextField("Header name", text: $rule.name)
                                .textFieldStyle(.roundedBorder)
                            TextField("Header value", text: $rule.value)
                                .textFieldStyle(.roundedBorder)
                            Button {
                                rules.removeAll { $0.id == rule.id }
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.red)
                            .accessibilityLabel(Text("Delete"))
                        }
                    }
                }
                .padding(16)
            }

            Divider()

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    onSave(rules.filter { !$0.name.isEmpty })
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 480, height: 360)
    }
}
