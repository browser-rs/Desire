import SwiftUI

/// PDF 打开前只读兼容预检 Sheet（v0.9.37 O-10）：不提供修复/写盘按钮。
struct PDFPreflightSheet: View {
    let path: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent
    @State private var report: [String: Any]?
    @State private var message: String?
    @State private var loading = true

    var body: some View {
        DesireSheetScaffold(
            icon: "checkmark.shield",
            title: String(localized: "PDF Compatibility"),
            subtitle: (path as NSString).lastPathComponent,
            width: 660,
            height: 560,
            showsFooter: false,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if loading {
                        ProgressView()
                            .frame(maxWidth: .infinity, minHeight: 220)
                    } else if let message {
                        DesireSheetNotice(kind: .warning, message: message)
                            .accessibilityIdentifier("pdf.preflight.error")
                    } else if let report {
                        let features = (report["features"] as? [[String: Any]]) ?? []
                        let diagnostics = (report["diagnostics"] as? [[String: Any]]) ?? []
                        let risks = (report["actionRisks"] as? [[String: Any]]) ?? []
                        DesireSectionCard {
                            HStack(spacing: 8) {
                                Text((report["summary"] as? String) ?? "")
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                Spacer()
                                if report["scanLimited"] as? Bool == true {
                                    Text(String(localized: "scan limited"))
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(.orange)
                                }
                            }
                        }
                        if !features.isEmpty {
                            DesireSectionCard(padding: 10) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(String(localized: "Features"))
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    ForEach(Array(features.enumerated()), id: \.offset) { _, feature in
                                        featureRow(feature)
                                    }
                                }
                            }
                        }
                        if !diagnostics.isEmpty {
                            DesireSectionCard(padding: 10) {
                                VStack(alignment: .leading, spacing: 7) {
                                    Text(String(localized: "Diagnostics"))
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    ForEach(Array(diagnostics.enumerated()), id: \.offset) { _, diag in
                                        HStack(alignment: .top, spacing: 6) {
                                            Text((diag["severity"] as? String) ?? "")
                                                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                                .foregroundStyle((diag["severity"] as? String) == "warning" ? Color.orange : Color.secondary)
                                                .frame(width: 48, alignment: .leading)
                                            Text("\((diag["code"] as? String) ?? "") · \((diag["message"] as? String) ?? "")")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                        if !risks.isEmpty {
                            DesireSectionCard(padding: 10) {
                                VStack(alignment: .leading, spacing: 7) {
                                    Text(String(localized: "Actions"))
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    ForEach(Array(risks.enumerated()), id: \.offset) { _, risk in
                                        let allowed = (risk["allowed"] as? Bool) ?? false
                                        HStack(alignment: .top, spacing: 6) {
                                            Image(systemName: allowed ? "checkmark.circle" : "xmark.octagon")
                                                .font(.system(size: 10))
                                                .foregroundStyle(allowed ? Color.secondary : Color.orange)
                                            Text((risk["action"] as? String) ?? "")
                                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                                .frame(width: 110, alignment: .leading)
                                            Text(((risk["code"] as? String).map { "\($0) · " } ?? "") + ((risk["message"] as? String) ?? ""))
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        .accessibilityIdentifier("pdf.preflight.action.\(risk["action"] as? String ?? "")")
                                    }
                                }
                            }
                        }
                        Text(String(localized: "Preflight is read-only and only reports detected features and action limits; it does not modify the PDF."))
                            .font(.system(size: 9.5))
                            .foregroundStyle(.tertiary)
                    }
                }
            },
            footer: { EmptyView() }
        )
        .accessibilityIdentifier("pdf.preflight.sheet")
        .task { await run() }
    }

    @ViewBuilder
    private func featureRow(_ feature: [String: Any]) -> some View {
        let status = (feature["status"] as? String) ?? ""
        HStack(alignment: .top, spacing: 8) {
            Text(status)
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundStyle(status == "read-only" || status == "limited" ? Color.orange : Color.secondary)
                .frame(width: 86, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text((feature["title"] as? String) ?? "")
                    .font(.system(size: 10.5, weight: .medium))
                Text((feature["detail"] as? String) ?? "")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .accessibilityIdentifier("pdf.preflight.feature.\(feature["code"] as? String ?? "")")
    }

    private func run() async {
        loading = true
        let result = await PDFPreflightService.inspect(path: path)
        loading = false
        if result["ok"] as? Bool == false, let code = result["code"] as? String {
            message = (result["message"] as? String) ?? code
        } else {
            report = result
            message = nil
        }
    }
}

/// 离屏快照夹具（`pdfpreflight`）：固定四组 PDF 特征，不读用户文件。
struct PDFPreflightFixtureView: View {
    let reports: [(label: String, report: PDFPreflightCore.Report)]

    init() {
        let normal = PDFPreflightCore.assess(.init(
            pageCount: 12, scannedPages: 12, textPages: 12,
            annotationCounts: ["Highlight": 3], fieldCounts: ["text": 2],
            attachmentCount: 0, hasOutline: true))
        let secured = PDFPreflightCore.assess(.init(
            encrypted: true, locked: true, pageCount: 4, scannedPages: 4, textPages: 2,
            annotationCounts: [:], fieldCounts: [:], hasSignatureFields: false,
            attachmentCount: 1))
        let signed = PDFPreflightCore.assess(.init(
            pageCount: 8, scannedPages: 8, textPages: 8,
            annotationCounts: ["Square": 2], fieldCounts: ["text": 1, "signature": 1],
            hasSignatureFields: true, attachmentCount: 0))
        let scanned = PDFPreflightCore.assess(.init(
            pageCount: 5, scannedPages: 5, textPages: 0,
            annotationCounts: [:], fieldCounts: [:], hasSignatureFields: false,
            attachmentCount: nil))
        reports = [("Normal · forms + annotations", normal),
                   ("Encrypted / locked", secured),
                   ("Signed · blocks form/flatten/OCR", signed),
                   ("No text layer · OCR needed", scanned)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.shield")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "PDF Compatibility"))
                        .font(.headline)
                    Text("document.pdf")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(Array(reports.enumerated()), id: \.offset) { _, item in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(item.label)
                                    .font(.system(size: 10.5, weight: .semibold))
                                Spacer()
                                Text(item.report.editLevel)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(item.report.editLevel == "full-editor" ? Color.secondary : Color.orange)
                            }
                            Text(item.report.features.map { "\($0.code):\($0.status.rawValue)" }.joined(separator: " · "))
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                            let blocked = item.report.actionRisks.filter { !$0.allowed }.map(\.action)
                            Text(blocked.isEmpty ? String(localized: "Actions: all allowed") : "Blocked: \(blocked.joined(separator: ", "))")
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(blocked.isEmpty ? Color.secondary : Color.orange)
                        }
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 6)
                            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.5)))
                    }
                }
            }
            Text(String(localized: "Preflight is read-only and only reports detected features and action limits; it does not modify the PDF."))
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("pdf.preflight.fixture")
    }
}
