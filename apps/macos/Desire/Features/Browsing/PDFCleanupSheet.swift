import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// PDF 清理副本 Sheet（v0.9.43 O-16）：查看只读预览计数/警告，勾选清理项，
/// 选输出路径生成新 `.pdf`；源文件绝不修改。不展示任何元数据值、正文、
/// 附件名或批注内容。
struct PDFCleanupSheet: View {
    let path: String
    var onDone: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var preview: [String: Any]?
    @State private var loadError: String?
    @State private var removeMetadata = true
    @State private var removeAnnotations = true
    @State private var removeFormFields = false
    @State private var removeAttachments = true
    @State private var removeOutline = false
    @State private var busy = false
    @State private var error: String?
    @State private var result: [String: Any]?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "doc.on.doc")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Clean Copy"))
                        .font(.headline)
                    Text(URL(fileURLWithPath: path).lastPathComponent)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                    .disabled(busy)
                    .accessibilityIdentifier("pdf.cleanup.close")
            }
            Text(String(localized: "Create a new PDF copy with selected metadata, annotations, attachments or outline removed. The source PDF is never modified."))
                .font(.caption)
                .foregroundStyle(.secondary)
            previewBlock
                .accessibilityIdentifier("pdf.cleanup.preview")
            optionsBlock
                .accessibilityIdentifier("pdf.cleanup.options")
            if let error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("pdf.cleanup.error")
            }
            if let result {
                resultBlock(result)
                    .accessibilityIdentifier("pdf.cleanup.result")
            }
            Spacer(minLength: 0)
            HStack {
                Text(String(localized: "Output will be a new file. Source is never modified."))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                Button(String(localized: "Choose Output…")) { chooseOutput() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(busy || preview == nil)
                    .accessibilityIdentifier("pdf.cleanup.export")
            }
        }
        .padding(16)
        .frame(width: 620, height: 560)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("pdf.cleanup.sheet")
        .task(id: path) { await inspect() }
    }

    // MARK: - 预览 / 选项 / 结果

    @ViewBuilder
    private var previewBlock: some View {
        if let preview {
            let warnings = displayedWarningRows(preview)
            VStack(alignment: .leading, spacing: 6) {
                Text(String(localized: "Preview"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                HStack(alignment: .top, spacing: 18) {
                    metric(String(localized: "Pages"), "\(intValue(preview["pageCount"]))")
                    metric(String(localized: "Annotations"), "\(annotationTotal(preview))")
                    metric(String(localized: "Form fields"), "\(intValue(preview["widgetCount"]))")
                    metric(String(localized: "Metadata fields"), "\(intValue(preview["metadataKeyCount"]))")
                    metric(String(localized: "Attachments"), attachmentText(preview))
                    metric(String(localized: "Outline"), boolText(preview["hasOutline"]))
                    metric(String(localized: "Signature fields"), boolText(preview["hasSignatureFields"]))
                }
                if !warnings.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(warnings.enumerated()), id: \.offset) { _, warning in
                            Text("⚠ " + warning)
                                .font(.caption)
                                .foregroundStyle(.orange)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityIdentifier("pdf.cleanup.warnings")
                }
            }
        } else if let loadError {
            Text(loadError)
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("pdf.cleanup.error")
        } else {
            Text(String(localized: "No document cleanup preview loaded."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
        }
    }

    private var optionsBlock: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(String(localized: "Options"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Toggle(String(localized: "Remove metadata fields (\(intValue(preview?["metadataKeyCount"])))"),
                   isOn: $removeMetadata)
                .toggleStyle(.checkbox)
                .font(.caption)
                .disabled(busy)
                .accessibilityIdentifier("pdf.cleanup.removeMetadata")
            Toggle(String(localized: "Remove annotations & links (\(annotationTotal(preview)))"),
                   isOn: $removeAnnotations)
                .toggleStyle(.checkbox)
                .font(.caption)
                .disabled(busy)
                .accessibilityIdentifier("pdf.cleanup.removeAnnotations")
            Toggle(String(localized: "Remove form fields / widgets (\(intValue(preview?["widgetCount"])))"),
                   isOn: $removeFormFields)
                .toggleStyle(.checkbox)
                .font(.caption)
                .disabled(busy)
                .accessibilityIdentifier("pdf.cleanup.removeFormFields")
            Toggle(String(localized: "Remove embedded attachments (\(attachmentTotal(preview)))"),
                   isOn: $removeAttachments)
                .toggleStyle(.checkbox)
                .font(.caption)
                .disabled(busy)
                .accessibilityIdentifier("pdf.cleanup.removeAttachments")
            Toggle(String(localized: "Remove outline / bookmarks"),
                   isOn: $removeOutline)
                .toggleStyle(.checkbox)
                .font(.caption)
                .disabled(busy)
                .accessibilityIdentifier("pdf.cleanup.removeOutline")
            Text(String(localized: "Form widgets are preserved unless form fields are removed."))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
    }

    private func resultBlock(_ result: [String: Any]) -> some View {
        let removed = (result["removed"] as? [String: Any]) ?? [:]
        let verification = (result["verification"] as? [String: Any]) ?? [:]
        let verified = (verification["ok"] as? Bool) == true
        let warnings = (verification["warnings"] as? [String]) ?? []
        let issues = (verification["issues"] as? [[String: Any]]) ?? []
        let outputPath = (result["path"] as? String) ?? ""
        return VStack(alignment: .leading, spacing: 3) {
            Text(String(localized: "Result"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(String(localized: "Clean copy saved: \(outputPath)"))
                .font(.caption)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Text(String(localized: "Removed: \(intValue(removed["metadataKeys"])) metadata · \(intValue(removed["annotations"])) annotations · \(intValue(removed["widgets"])) widgets · \(intValue(removed["attachments"])) attachments · outline \(intValue(removed["outline"]))"))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(verified
                 ? String(localized: "Verified")
                 : String(localized: "Cleaned copy verification failed."))
                .font(.caption)
                .foregroundStyle(verified ? Color.secondary : Color.red)
            if !warnings.isEmpty {
                ForEach(Array(warnings.map { Self.warningText($0) }.enumerated()), id: \.offset) { _, warning in
                    Text("⚠ " + warning)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !issues.isEmpty {
                Text(String(localized: "Verification issues: \(issues.count)"))
                    .font(.caption2)
                    .foregroundStyle(.red)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45)))
    }

    // MARK: - 值解析

    private func intValue(_ raw: Any?) -> Int {
        if let number = raw as? NSNumber { return number.intValue }
        if let value = raw as? Int { return value }
        return 0
    }

    private func annotationTotal(_ preview: [String: Any]?) -> Int {
        guard let preview else { return 0 }
        let counts = (preview["annotationCounts"] as? [String: Any]) ?? [:]
        return counts.values.reduce(0) { $0 + intValue($1) }
    }

    private func attachmentTotal(_ preview: [String: Any]?) -> Int {
        guard let preview, let number = preview["attachmentCount"] as? NSNumber else { return 0 }
        return number.intValue
    }

    private func attachmentText(_ preview: [String: Any]) -> String {
        guard let number = preview["attachmentCount"] as? NSNumber else { return "—" }
        return "\(number.intValue)"
    }

    private func boolText(_ raw: Any?) -> String {
        guard let number = raw as? NSNumber else { return "—" }
        return number.boolValue ? String(localized: "Yes") : String(localized: "No")
    }

    private func displayedWarningRows(_ preview: [String: Any]) -> [String] {
        var codes: [String] = []
        if (preview["hasSignatureFields"] as? Bool) == true {
            codes.append("signature-invalidated")
        }
        if removeFormFields && intValue(preview["widgetCount"]) > 0 {
            codes.append("form-fields-will-be-removed")
        }
        if removeOutline && (preview["hasOutline"] as? Bool) == true {
            codes.append("outline-will-be-removed")
        }
        if removeMetadata && intValue(preview["metadataKeyCount"]) > 0 {
            codes.append("remove-metadata")
        }
        if preview["attachmentCount"] is NSNull {
            codes.append("attachment-status-unknown")
        }
        if (preview["scanLimited"] as? Bool) == true {
            codes.append("scan-limited")
        }
        return codes.map { Self.warningText($0) }
    }

    static func warningText(_ code: String) -> String {
        switch code {
        case "signature-invalidated":
            return String(localized: "The document contains a digital signature. Cleaning creates a new file and may invalidate the signature.")
        case "form-fields-will-be-removed":
            return String(localized: "Form fields and widgets will be removed; the output form cannot be filled.")
        case "outline-will-be-removed":
            return String(localized: "The outline and bookmarks will be removed.")
        case "remove-metadata":
            return String(localized: "Document metadata fields will be removed.")
        case "scan-limited":
            return String(localized: "The PDF exceeds the cleanup scan limit; cleaning will be refused.")
        case "attachment-status-unknown":
            return String(localized: "Embedded attachment status could not be determined.")
        default:
            return code
        }
    }

    // MARK: - 动作

    private func inspect() async {
        busy = true
        error = nil
        result = nil
        loadError = nil
        let outcome = await PDFCleanupService.preview(path: path)
        busy = false
        if outcome["ok"] as? Bool == true {
            preview = outcome
        } else {
            preview = nil
            loadError = (outcome["message"] as? String)
                ?? (outcome["code"] as? String)
                ?? String(localized: "No document cleanup preview loaded.")
        }
    }

    private func chooseOutput() {
        guard !busy, preview != nil else { return }
        let sourceURL = URL(fileURLWithPath: path)
        let panel = NSSavePanel()
        panel.title = String(localized: "Save Clean Copy")
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = sourceURL.deletingPathExtension().lastPathComponent + "-clean.pdf"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        performApply(output: url, overwrite: false)
    }

    private func performApply(output: URL, overwrite: Bool) {
        guard !busy else { return }
        busy = true
        error = nil
        result = nil
        let options = PDFCleanupCore.Options(
            removeMetadata: removeMetadata,
            removeAnnotations: removeAnnotations,
            removeFormFields: removeFormFields,
            removeAttachments: removeAttachments,
            removeOutline: removeOutline)
        Task { @MainActor in
            let outcome = await PDFCleanupService.apply(
                path: path, output: output.path, options: options, overwrite: overwrite)
            busy = false
            if outcome["ok"] as? Bool == true {
                result = outcome
                onDone?()
            } else if (outcome["code"] as? String) == PDFCleanupCore.Failure.outputExists.rawValue,
                      !overwrite {
                let alert = NSAlert()
                alert.messageText = String(localized: "Replace existing file?")
                alert.informativeText = String(localized: "The output file already exists. Replace it with the cleaned copy?")
                alert.addButton(withTitle: String(localized: "Replace"))
                alert.addButton(withTitle: String(localized: "Cancel"))
                if alert.runModal() == .alertFirstButtonReturn {
                    performApply(output: output, overwrite: true)
                    return
                }
            } else {
                error = (outcome["message"] as? String)
                    ?? (outcome["code"] as? String)
                    ?? String(localized: "Cleaned copy verification failed.")
            }
        }
    }
}
