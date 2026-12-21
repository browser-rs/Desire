import SwiftUI

/// 密码条目的新增 / 编辑表单（v0.8.80）。手动录入此前完全缺失——只能在登录页
/// 保存，改站点/账号也只能删了重来。
struct PasswordEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject var store: PasswordStore
    /// nil = 新增。
    let entry: PasswordEntry?

    @State private var domain: String
    @State private var username: String
    @State private var password: String
    @State private var showPassword = false
    @State private var errorText: String?

    init(store: PasswordStore, entry: PasswordEntry? = nil) {
        self.store = store
        self.entry = entry
        _domain = State(initialValue: entry?.domain ?? "")
        _username = State(initialValue: entry?.username ?? "")
        _password = State(initialValue: entry?.password ?? "")
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "key.fill",
            title: entry == nil ? String(localized: "Add Password") : String(localized: "Edit Password"),
            subtitle: domain.isEmpty ? nil : domain,
            accent: appAccent,
            width: 480,
            height: 388,
            actions: {},
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    fieldsCard
                    if let errorText {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.red)
                                .padding(.top, 1)
                            Text(errorText)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.red)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.red.opacity(0.08)))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.red.opacity(0.18), lineWidth: 0.5))
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Button(String(localized: "Cancel")) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button(entry == nil ? String(localized: "Add") : String(localized: "Save")) { save() }
                        .buttonStyle(.borderedProminent)
                        .tint(appAccent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(domain.trimmingCharacters(in: .whitespaces).isEmpty
                                  || password.isEmpty)
                }
            })
        .accessibilityIdentifier("password.editor.sheet")
    }

    private var fieldsCard: some View {
        DesireSectionCard {
            VStack(alignment: .leading, spacing: 10) {
                field(String(localized: "Website"), text: $domain,
                      prompt: String(localized: "example.com"))
                Divider().opacity(0.5)
                field(String(localized: "Username"), text: $username,
                      prompt: "you@example.com")
                Divider().opacity(0.5)
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(localized: "Password"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        Group {
                            if showPassword {
                                TextField("", text: $password)
                            } else {
                                SecureField("", text: $password)
                            }
                        }
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        Button {
                            showPassword.toggle()
                        } label: {
                            Image(systemName: showPassword ? "eye.slash" : "eye")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(width: 28, height: 26)
                                .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.primary.opacity(0.055)))
                        }
                        .buttonStyle(.plain)
                        .help(showPassword ? String(localized: "Hide") : String(localized: "Show"))
                        .accessibilityLabel(Text(showPassword
                                                 ? String(localized: "Hide")
                                                 : String(localized: "Show")))
                        Button(String(localized: "Generate")) {
                            password = PasswordStore.generatePassword()
                            showPassword = true
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    private func field(_ title: String, text: Binding<String>, prompt: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("", text: text, prompt: Text(prompt))
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12.5))
        }
    }

    private func save() {
        let host = PasswordBreach.normalizedDomain(domain)
        guard !host.isEmpty else {
            errorText = String(localized: "Enter a website")
            return
        }
        guard !password.isEmpty else {
            errorText = String(localized: "Enter a password")
            return
        }
        let account = username.trimmingCharacters(in: .whitespacesAndNewlines)
        if let entry {
            store.update(entry, domain: host, username: account, password: password)
        } else {
            store.save(domain: host, username: account, password: password)
        }
        dismiss()
    }
}
