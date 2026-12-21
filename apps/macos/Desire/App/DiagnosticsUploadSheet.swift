import SwiftUI

/// 诊断上传设置/确认（v0.9.11 ⑧-2）：用户自建 HTTPS 端点 + 可选 Bearer。
/// 不内置厂商后端；每次上传都要在确认框里点一次。
struct DiagnosticsUploadSheet: View {
    @ObservedObject var store = DiagnosticsUploadStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var confirmUpload = false
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        DesireSheetScaffold(
            icon: "arrow.up.doc",
            title: String(localized: "Upload Diagnostics"),
            width: 460,
            height: 540,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    Text(String(localized: "Desire never uploads diagnostics automatically. Configure an HTTPS collector you trust; the archive contains MetricKit reports, a 30-minute app-log excerpt, launch/health summaries and crash counters. Page contents, passwords and API keys are not intentionally included, but logs may contain URLs — review the archive before uploading."))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    DesireSectionCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 10) {
                            Toggle(String(localized: "Enable diagnostics upload"), isOn: $store.enabled)
                                .toggleStyle(.switch)
                            SettingsTextField(placeholder: "https://collector.example/diagnostics",
                                              text: $store.endpoint, width: 360)
                                .accessibilityLabel(Text("Diagnostics endpoint"))
                            HStack(spacing: 8) {
                                SecureField(String(localized: "Bearer token (optional)"), text: $store.tokenDraft)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11))
                                    .frame(width: 260)
                                Button(String(localized: "Save Token")) { store.saveToken() }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                if store.hasToken {
                                    Text(String(localized: "configured"))
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    if let last = store.lastUploadAt {
                        Text(String(localized: "Last upload: \(last.formatted(date: .abbreviated, time: .shortened))"))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    if !store.lastStatus.isEmpty {
                        Text(store.lastStatus)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    if let message {
                        DesireSheetNotice(kind: .error, message: message)
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(String(localized: "Upload Diagnostics…")) {
                        confirmUpload = true
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(!store.enabled || store.validatedEndpoint() == nil || busy)
                }
            }
        )
        .confirmationDialog(String(localized: "Upload this diagnostics archive?"),
                            isPresented: $confirmUpload) {
            Button(String(localized: "Upload"), role: .destructive) { upload() }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text("The archive will be sent once to \(store.endpoint). Nothing is uploaded in the background.")
        }
    }

    private func upload() {
        guard !busy else { return }
        busy = true
        message = nil
        store.saveToken()
        Task { @MainActor in
            defer { busy = false }
            do {
                _ = try await store.upload()
            } catch {
                message = error.localizedDescription
            }
        }
    }
}
