import SwiftUI

/// 模型服务档案导入预览 Sheet（v0.9.39 A-10）。
struct ModelProfileImportSheet: View {
    let fileName: String
    let preview: ModelProfilePortableCore.Preview
    let onImport: (ModelProfilePortableCore.ConflictPolicy) -> ModelProfilePortableService.ApplyOutcome
    @Environment(\.dismiss) private var dismiss

    @State private var policy: ModelProfilePortableCore.ConflictPolicy = .rename
    @State private var resultMessage: String?
    @State private var resultOK: Bool?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "square.and.arrow.down")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Import Model Profiles"))
                        .font(.headline)
                    Text(fileName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            Text(String(format: String(localized: "%lld profile(s) in pack · %lld sensitive header(s) will be stripped"),
                        preview.items.count, preview.strippedHeaderCount))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(preview.strippedHeaderCount > 0 ? .orange : .secondary)
            if preview.existingNameConflictCount > 0 || preview.endpointConflictCount > 0 {
                Text(String(format: String(localized: "%lld name conflict(s) · %lld endpoint overlap(s)"),
                            preview.existingNameConflictCount, preview.endpointConflictCount))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(preview.items.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: item.nameConflict ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(item.nameConflict ? Color.orange : Color.green)
                                .padding(.top, 1)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(item.name)
                                        .font(.system(size: 12, weight: .medium))
                                    if item.nameConflict {
                                        Text(String(localized: "Name already exists"))
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .foregroundStyle(.orange)
                                    }
                                    if item.endpointConflict {
                                        Text(String(localized: "Endpoint already exists"))
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(.secondary)
                                    }
                                    if item.strippedHeaders > 0 {
                                        Text(String(format: String(localized: "%lld sensitive header(s) stripped"), item.strippedHeaders))
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(.orange)
                                    }
                                }
                                Text("\(item.endpoint) · \(item.model.isEmpty ? String(localized: "no model") : item.model)")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 6)
                            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
                    }
                }
            }
            .accessibilityIdentifier("agent.profiles.import.list")
            if let resultMessage {
                Text(resultMessage)
                    .font(.caption)
                    .foregroundStyle(resultOK == true ? Color.green : Color.orange)
                    .accessibilityIdentifier("agent.profiles.import.result")
            } else {
                Picker(String(localized: "Duplicate names"), selection: $policy) {
                    Text(String(localized: "Rename duplicates")).tag(ModelProfilePortableCore.ConflictPolicy.rename)
                    Text(String(localized: "Skip duplicates")).tag(ModelProfilePortableCore.ConflictPolicy.skip)
                }
                .pickerStyle(.segmented)
                .frame(width: 320)
                .accessibilityIdentifier("agent.profiles.import.policy")
                Text(String(localized: "Imported profiles get new identities and never overwrite existing profiles or copy API keys."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                if resultMessage == nil {
                    Button(String(localized: "Cancel")) { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(String(localized: "Import Profiles")) {
                        busy = true
                        let outcome = onImport(policy)
                        busy = false
                        resultOK = outcome.ok
                        if outcome.ok {
                            resultMessage = String(format: String(localized: "Imported %lld profile(s), skipped %lld"),
                                                   outcome.imported.count, outcome.skippedCount)
                        } else {
                            resultMessage = outcome.code.map(ModelProfilePortableService.message)
                                ?? String(localized: "Profile import failed")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(busy)
                    .accessibilityIdentifier("agent.profiles.import.confirm")
                } else {
                    Button(String(localized: "Done")) { dismiss() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .accessibilityIdentifier("agent.profiles.import.done")
                }
            }
        }
        .padding(16)
        .frame(width: 660, height: 470)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("agent.profiles.import.sheet")
    }
}

/// 离屏快照夹具（`modelprofileimport`）：固定 2 项预览在 init 备好。
struct ModelProfileImportFixtureView: View {
    private let preview: ModelProfilePortableCore.Preview

    init() {
        preview = ModelProfilePortableCore.Preview(
            items: [
                .init(name: "My GW", endpoint: "https://gw.corp.local/v1/chat/completions",
                      model: "qwen3", nameConflict: true, endpointConflict: true, strippedHeaders: 1),
                .init(name: "Team API", endpoint: "https://api.example.com/v1/chat/completions",
                      model: "gpt-4o", nameConflict: false, endpointConflict: false, strippedHeaders: 0),
            ],
            existingNameConflictCount: 1, endpointConflictCount: 1, strippedHeaderCount: 1)
    }

    var body: some View {
        ModelProfileImportSheet(
            fileName: "model-profiles.json", preview: preview,
            onImport: { _ in
                ModelProfilePortableService.ApplyOutcome(
                    ok: false, code: "preview-only", imported: [], skippedCount: 0,
                    strippedHeaderCount: 0)
            })
    }
}
