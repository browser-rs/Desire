import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 办公文档属性预览与脱敏副本 Sheet（v0.9.41 O-14）。
struct OfficeMetadataSheet: View {
    let path: String
    var onDone: (() -> Void)? = nil
    @State private var inspection: OfficeMetadataService.Inspection?
    @State private var keepTitle = true
    @State private var keepSubject = true
    @State private var busy = false
    @State private var error: String?
    @State private var message: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        OfficeMetadataContent(
            fileName: URL(fileURLWithPath: path).lastPathComponent,
            inspection: inspection,
            keepTitle: keepTitle,
            keepSubject: keepSubject,
            busy: busy,
            error: error,
            message: message,
            onKeepTitle: { keepTitle = $0 },
            onKeepSubject: { keepSubject = $0 },
            onSave: saveCopy,
            onClose: { dismiss() })
        .onAppear(perform: inspect)
    }

    private func inspect() {
        error = nil
        switch OfficeMetadataService.inspectSnapshot(path: path) {
        case .success(let info):
            inspection = info
        case .failure(let failure):
            inspection = nil
            error = OfficeMetadataService.message(for: failure)
        }
    }

    private func saveCopy() {
        guard !busy else { return }
        let sourceURL = URL(fileURLWithPath: path)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(sourceURL.deletingPathExtension().lastPathComponent)-sanitized.\(sourceURL.pathExtension)"
        if let type = UTType(filenameExtension: sourceURL.pathExtension) {
            panel.allowedContentTypes = [type]
        }
        guard panel.runModal() == .OK, let output = panel.url else { return }
        performSanitize(output: output, overwrite: false)
    }

    private func performSanitize(output: URL, overwrite: Bool) {
        busy = true
        error = nil
        message = nil
        let options = OfficeMetadataCore.SanitizeOptions(keepTitle: keepTitle,
                                                        keepSubject: keepSubject)
        let result = OfficeMetadataService.sanitizePayload(
            path: path, output: output.path, overwrite: overwrite, options: options)
        if result["ok"] as? Bool == true {
            let removedFields = (result["removedFields"] as? [String])?.count ?? 0
            let removedCustom = result["removedCustomCount"] as? Int ?? 0
            message = String(format: String(localized: "Saved sanitized copy · %lld fields removed · %lld custom properties removed"),
                             Int64(removedFields), Int64(removedCustom))
            if let out = result["output"] as? String, !out.isEmpty {
                message = (message ?? "") + "\n" + out
            }
            onDone?()
        } else if result["code"] as? String == "output-exists", !overwrite {
            let alert = NSAlert()
            alert.messageText = String(localized: "Replace existing file?")
            alert.informativeText = String(localized: "The output file already exists. Replace it with the sanitized copy?")
            alert.addButton(withTitle: String(localized: "Replace"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            if alert.runModal() == .alertFirstButtonReturn {
                performSanitize(output: output, overwrite: true)
                return
            }
        } else {
            error = (result["message"] as? String) ?? (result["code"] as? String)
                ?? String(localized: "Could not sanitize the document.")
        }
        busy = false
    }
}

private struct OfficeMetadataContent: View {
    let fileName: String
    let inspection: OfficeMetadataService.Inspection?
    let keepTitle: Bool
    let keepSubject: Bool
    let busy: Bool
    let error: String?
    let message: String?
    let onKeepTitle: (Bool) -> Void
    let onKeepSubject: (Bool) -> Void
    let onSave: () -> Void
    let onClose: () -> Void

    var body: some View {
        DesireSheetScaffold(
            icon: "text.badge.checkmark",
            title: String(localized: "Document Properties"),
            subtitle: fileName,
            width: 680,
            height: 540,
            actions: {
                if busy { ProgressView().controlSize(.small) }
                Button(String(localized: "Close"), action: onClose)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    Text(String(localized: "Document metadata only — body, comments, revisions and macros are untouched."))
                        .font(.caption).foregroundStyle(.secondary)
                    if let inspection {
                        let snapshot = inspection.snapshot
                        DesireSectionCard {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(snapshot.hasPersonalMetadata
                                     ? String(localized: "Personal metadata found")
                                     : String(localized: "No personal metadata found"))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(snapshot.hasPersonalMetadata ? Color.orange : Color.green)
                                    .accessibilityIdentifier("office.metadata.summary")
                                VStack(alignment: .leading, spacing: 4) {
                                    ForEach(snapshot.fields.filter(\.present), id: \.id) { field in
                                        fieldRow(field)
                                    }
                                }
                            }
                        }
                        if !snapshot.customProperties.isEmpty {
                            DesireSectionCard(padding: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(String(format: String(localized: "Custom properties (%lld) — values hidden"),
                                                Int64(snapshot.customProperties.count)))
                                        .font(.system(size: 10.5, weight: .semibold))
                                    Text(snapshot.customProperties.map(\.name).joined(separator: ", "))
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        if !snapshot.warnings.isEmpty {
                            DesireSectionCard(padding: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    ForEach(Array(snapshot.warnings.enumerated()), id: \.offset) { _, warning in
                                        Text("• " + warningText(warning))
                                            .font(.caption).foregroundStyle(.orange)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                        }
                    } else if error == nil {
                        if busy { ProgressView().controlSize(.small) } else {
                            Text(String(localized: "No document metadata loaded."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    DesireSectionCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 6) {
                            Toggle(String(localized: "Keep title"), isOn: Binding(get: { keepTitle }, set: onKeepTitle))
                                .font(.caption)
                                .accessibilityIdentifier("office.metadata.keepTitle")
                            Toggle(String(localized: "Keep subject"), isOn: Binding(get: { keepSubject }, set: onKeepSubject))
                                .font(.caption)
                                .accessibilityIdentifier("office.metadata.keepSubject")
                        }
                    }
                    if let error {
                        DesireSheetNotice(kind: .error, message: error)
                            .accessibilityIdentifier("office.metadata.error")
                    } else if let message {
                        Text(message).font(.caption).foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("office.metadata.result")
                    }
                }
            },
            footer: {
                HStack {
                    Text(String(localized: "The source file is never modified. Digital signatures will not verify after sanitizing."))
                        .font(.caption2).foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(String(localized: "Save Sanitized Copy…"), action: onSave)
                        .buttonStyle(.borderedProminent).controlSize(.small)
                        .disabled(busy || inspection == nil)
                        .accessibilityIdentifier("office.metadata.save")
                }
            }
        )
        .accessibilityIdentifier("office.metadata.sheet")
    }

    private func fieldRow(_ field: OfficeMetadataCore.Field) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 10)).foregroundStyle(.orange).padding(.top, 1)
            Text(field.key)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .frame(width: 145, alignment: .leading)
            Text(field.valuePreview.isEmpty ? "—" : field.valuePreview)
                .font(.system(size: 10.5))
                .foregroundStyle(field.valuePreview.isEmpty ? .secondary : .primary)
                .lineLimit(2).truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(Color.primary.opacity(0.035)))
        .accessibilityIdentifier("office.metadata.field.\(field.key)")
    }

    private func warningText(_ code: String) -> String {
        switch code {
        case "custom-xml-present": return String(localized: "Custom document properties detected (values hidden).")
        case "malformed-core", "malformed-app", "malformed-custom":
            return String(localized: "A metadata part is malformed and cannot be sanitized safely.")
        case "macros-preserved": return String(localized: "Macros are preserved (never executed).")
        case "signature-invalidated": return String(localized: "Digital signatures will not verify after sanitizing.")
        case "custom-truncated": return String(localized: "More than 64 custom properties; extra names truncated.")
        default: return code
        }
    }
}

/// 离屏快照夹具（`officemetadata`）：固定属性/自定义名称/宏警告，数据 init 备好。
struct OfficeMetadataFixtureView: View {
    private let inspection: OfficeMetadataService.Inspection

    init() {
        func field(_ key: String, _ value: String, present: Bool = true) -> OfficeMetadataCore.Field {
            .init(key: key, label: key, valuePreview: value, present: present)
        }
        let snapshot = OfficeMetadataCore.Snapshot(
            kind: "docx",
            fields: [
                field("creator", "Alice Author"),
                field("lastModifiedBy", "Bob Editor"),
                field("created", "2026-12-18T10:00:00Z"),
                field("modified", "2026-12-19T02:10:00Z"),
                field("company", "Internal Co"),
                field("manager", "Carol Manager"),
                field("title", "Quarterly Report"),
                field("revision", "12"),
            ],
            customProperties: [
                .init(name: "project", valueLength: 24),
                .init(name: "customerCode", valueLength: 12),
            ],
            hasPersonalMetadata: true,
            warnings: ["custom-xml-present", "macros-preserved", "signature-invalidated"])
        inspection = OfficeMetadataService.Inspection(
            path: "/tmp/report.docx", kind: "docx", snapshot: snapshot,
            sizeBytes: 48_000, entryCount: 12)
    }

    var body: some View {
        OfficeMetadataContent(
            fileName: "report.docx", inspection: inspection,
            keepTitle: true, keepSubject: true, busy: false, error: nil,
            message: String(localized: "Saved sanitized copy · 6 fields removed · 2 custom properties removed"),
            onKeepTitle: { _ in }, onKeepSubject: { _ in }, onSave: {}, onClose: {})
        .accessibilityIdentifier("office.metadata.fixture")
    }
}
