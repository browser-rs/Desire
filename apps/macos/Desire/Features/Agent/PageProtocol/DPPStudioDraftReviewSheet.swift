import SwiftUI

/// DPP Studio 保存前差异/风险审查 Sheet（v0.9.45 F-16）。
///
/// 仅在覆盖已安装适配器且内容/风险有变化时由 Studio 打开；确认才继续既有
/// `adapters.saveDraft` 路径（历史快照与默认禁用语义保持不变），取消零写。
struct DPPStudioDraftReviewSheet: View {
    struct Context {
        var targetName: String
        var installedName: String?
        var baseChanged: Bool
        var newAdapter: Bool
        var report: DPPAdapterHistoryDiffCore.Report?
        var validation: DPPStudioValidationCore.Report?
        var riskFlags: [DPPAdapterHistoryDiffCore.RiskFlag]
        var enableAfterSave: Bool
    }

    let context: Context
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if context.baseChanged {
                baseChangedBanner
            }
            riskSection
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if let report = context.report {
                        metadataSection(report)
                        namedSection(String(localized: "Hosts"), report.hosts)
                        namedSection(String(localized: "Path Prefixes"), report.pathPrefixes)
                        protocolSection(report)
                        downloadSection(report)
                    } else {
                        newAdapterSection
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(2)
            }
            .accessibilityIdentifier("dppstudio.draftReview.content")
            Divider()
            footer
        }
        .padding(16)
        .frame(width: 720, height: 600)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("dppstudio.draftReview")
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "doc.on.doc")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(String(localized: "Review Replacement"))
                    .font(.headline)
                if let installed = context.installedName, !installed.isEmpty {
                    Text("\(installed) → \(context.targetName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text(context.targetName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            if context.report?.truncated == true {
                Text(String(localized: "truncated"))
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
    }

    private var baseChangedBanner: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(.orange)
            Text(String(localized: "Installed adapter changed since this draft was saved. Review the current installed adapter against this draft before saving."))
                .font(.system(size: 10.5))
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.orange.opacity(0.1)))
        .accessibilityIdentifier("dppstudio.draftReview.baseChanged")
    }

    private var riskSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            if context.riskFlags.isEmpty {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.green)
                    Text(String(localized: "No risk flags"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                    Text(String(localized: "Risk flags"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.orange)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(Array(context.riskFlags.enumerated()), id: \.offset) { _, flag in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(flag.code)
                                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                if !flag.detail.isEmpty {
                                    Text(flag.detail)
                                        .font(.system(size: 8.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 5)
                                .fill((flag.severity == "warning" ? Color.orange : Color.secondary)
                                    .opacity(0.12)))
                        }
                    }
                }
            }
        }
        .accessibilityIdentifier("dppstudio.draftReview.risks")
    }

    @ViewBuilder
    private var newAdapterSection: some View {
        Text(String(localized: "New adapter"))
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(.secondary)
        if let validation = context.validation {
            ForEach(Array(validation.diagnostics.enumerated()), id: \.offset) { _, diagnostic in
                HStack(alignment: .top, spacing: 5) {
                    Text(diagnostic.severity == .error ? "✕" : "!")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(diagnostic.severity == .error ? Color.red : Color.orange)
                    Text("\(diagnostic.code) · \(diagnostic.path): \(diagnostic.message)")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    @ViewBuilder
    private func metadataSection(_ report: DPPAdapterHistoryDiffCore.Report) -> some View {
        if !report.metadata.isEmpty || report.sourceURLChanged {
            sectionTitle(String(localized: "Metadata"))
            ForEach(Array(report.metadata.enumerated()), id: \.offset) { _, row in
                diffLine("~", "\(row.field): \(row.before) → \(row.after)", color: .secondary)
            }
            if report.sourceURLChanged {
                diffLine("~", String(localized: "sourceURL changed"), color: .secondary)
            }
        }
    }

    @ViewBuilder
    private func protocolSection(_ report: DPPAdapterHistoryDiffCore.Report) -> some View {
        let hasContent = !report.protocolScalars.isEmpty
            || [report.views, report.pages, report.sections, report.signals,
                report.events, report.auth, report.context, report.actions,
                report.ignore].contains { hasEntries($0) }
        if hasContent {
            sectionTitle(String(localized: "Protocol"))
            ForEach(Array(report.protocolScalars.enumerated()), id: \.offset) { _, row in
                diffLine("~", "\(row.field): \(row.before) → \(row.after)", color: .secondary)
            }
            namedSection(String(localized: "Views"), report.views)
            namedSection(String(localized: "Pages"), report.pages)
            namedSection(String(localized: "Sections"), report.sections)
            namedSection(String(localized: "Signals"), report.signals)
            namedSection(String(localized: "Events"), report.events)
            namedSection(String(localized: "Auth"), report.auth)
            namedSection(String(localized: "Context"), report.context)
            namedSection(String(localized: "Actions"), report.actions)
            namedSection(String(localized: "Ignore"), report.ignore)
        }
    }

    @ViewBuilder
    private func downloadSection(_ report: DPPAdapterHistoryDiffCore.Report) -> some View {
        if report.downloadChanged {
            sectionTitle(String(localized: "Download"))
            diffLine("~", String(localized: "Download rules changed"), color: .orange)
            ForEach(Array(report.downloadFields.enumerated()), id: \.offset) { _, row in
                diffLine("~", "\(row.field): \(row.before) → \(row.after)", color: .secondary)
            }
        }
    }

    private func hasEntries(_ diff: DPPAdapterHistoryDiffCore.NamedDiff) -> Bool {
        !diff.added.isEmpty || !diff.removed.isEmpty || !diff.changed.isEmpty
    }

    @ViewBuilder
    private func namedSection(_ title: String, _ diff: DPPAdapterHistoryDiffCore.NamedDiff) -> some View {
        if hasEntries(diff) {
            sectionTitle(title, truncated: diff.truncated)
            ForEach(Array(diff.added.enumerated()), id: \.offset) { _, item in
                diffLine("+", item, color: .green)
            }
            ForEach(Array(diff.removed.enumerated()), id: \.offset) { _, item in
                diffLine("−", item, color: .red)
            }
            ForEach(Array(diff.changed.enumerated()), id: \.offset) { _, item in
                diffLine("~", item, color: .orange)
            }
        }
    }

    private func sectionTitle(_ title: String, truncated: Bool = false) -> some View {
        HStack(spacing: 5) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
            if truncated {
                Text(String(localized: "truncated"))
                    .font(.system(size: 9))
                    .foregroundStyle(.orange)
            }
        }
        .padding(.top, 2)
    }

    private func diffLine(_ marker: String, _ text: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 5) {
            Text(marker)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
                .frame(width: 12, alignment: .center)
            Text(text)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(context.newAdapter || context.installedName == nil
                 ? String(localized: "Saving leaves the new adapter disabled until you enable it.")
                 : String(localized: "Saving snapshots the current installed adapter to history and leaves it disabled until you enable it."))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if context.enableAfterSave {
                Text(String(localized: "Enable immediately is on: the adapter will be enabled after saving."))
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button(String(localized: "Cancel")) { onCancel() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("dppstudio.draftReview.cancel")
                Button(context.enableAfterSave
                       ? String(localized: "Save and Enable Replacement")
                       : String(localized: "Save Disabled Replacement")) {
                    onConfirm()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .accessibilityIdentifier("dppstudio.draftReview.confirm")
            }
        }
    }
}
