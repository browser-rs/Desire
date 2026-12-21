import SwiftUI

struct DPPAdapterUpdatePreviewRequest: Identifiable {
    let id = UUID()
    let plan: DPPAdapterUpdatePreviewService.Plan
}

/// DPP 适配器更新预检 Sheet（v0.9.48 F-19）：安装前看差异/风险/签名，确认后同 payload 安装。
struct DPPAdapterUpdatePreviewSheet: View {
    let plan: DPPAdapterUpdatePreviewService.Plan
    let onInstalled: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var confirmRisk = false
    @State private var busy = false
    @State private var errorText: String?

    private var report: DPPAdapterHistoryDiffCore.Report { plan.report }
    private var hasRisk: Bool { !report.riskFlags.isEmpty }

    var body: some View {
        DesireSheetScaffold(
            icon: "arrow.triangle.2.circlepath",
            title: String(localized: "Review Adapter Update"),
            subtitle: "\(plan.name) · \(plan.sourceURL)",
            width: 680,
            height: 620,
            actions: {
                if busy { ProgressView().controlSize(.small) }
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(String(format: String(localized: "Signature: %@ · Pin: %@"), plan.signatureState, plan.pinState))
                                .font(.system(size: 10.5, design: .monospaced))
                            if let fp = plan.signerFingerprint {
                                Text(fp).font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            }
                        }
                    }
                    if !report.riskFlags.isEmpty {
                        DesireSheetNotice(kind: .warning, message: report.riskFlags.map(\.code).joined(separator: " · "))
                    }
                    diffSection(String(localized: "Hosts"), report.hosts)
                    diffSection(String(localized: "Path Prefixes"), report.pathPrefixes)
                    diffSection(String(localized: "Actions"), report.actions)
                    if report.downloadChanged {
                        DesireSheetNotice(kind: .warning, message: String(localized: "Download rules changed"))
                    }
                    if report.metadata.isEmpty && report.hosts.added.isEmpty && report.hosts.removed.isEmpty
                        && report.actions.added.isEmpty && report.actions.removed.isEmpty
                        && report.actions.changed.isEmpty && !report.downloadChanged {
                        Text(String(localized: "No manifest differences."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if hasRisk {
                        Toggle(String(localized: "I reviewed the risks above"), isOn: $confirmRisk)
                            .toggleStyle(.checkbox)
                    }
                    if let errorText { DesireSheetNotice(kind: .error, message: errorText) }
                }
            },
            footer: {
                HStack {
                    Button(String(localized: "Cancel")) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Spacer()
                    Button(String(localized: "Install Update…")) { install() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(busy || (hasRisk && !confirmRisk))
                        .accessibilityIdentifier("dpp.adapterUpdate.install")
                }
            }
        )
    }

    @ViewBuilder
    private func diffSection(_ title: String, _ diff: DPPAdapterHistoryDiffCore.NamedDiff) -> some View {
        if !diff.added.isEmpty || !diff.removed.isEmpty || !diff.changed.isEmpty {
            DesireSectionCard {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 11, weight: .semibold))
                    ForEach(diff.added.prefix(10), id: \.self) { Text("+ \($0)").foregroundStyle(.green) }
                    ForEach(diff.removed.prefix(10), id: \.self) { Text("− \($0)").foregroundStyle(.red) }
                    ForEach(diff.changed.prefix(10), id: \.self) { Text("~ \($0)").foregroundStyle(.orange) }
                }
                .font(.system(size: 10, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func install() {
        guard !busy else { return }
        busy = true
        errorText = nil
        do {
            let updated = try DPPAdapterUpdatePreviewService.apply(
                planID: plan.planID, confirm: true, expectedSHA256: plan.rawSHA256)
            busy = false
            onInstalled(updated.name)
            dismiss()
        } catch let failure as DPPAdapterUpdatePreviewCore.Failure {
            busy = false
            errorText = failure.code
        } catch let failure as DPPAdapterStore.ImportError {
            busy = false
            errorText = failure.localizedDescription
        } catch {
            busy = false
            errorText = error.localizedDescription
        }
    }
}
