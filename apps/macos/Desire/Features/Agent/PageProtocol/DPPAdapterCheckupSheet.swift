import AppKit
import SwiftUI

/// DPP 适配器健康回归对比与自包含审核包 Sheet（v0.9.42 F-13）。
struct DPPAdapterCheckupSheet: View {
    let adapterName: String
    @ObservedObject private var healthStore = DPPSelectorHealthStore.shared
    @ObservedObject private var adapterStore = DPPAdapterStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var baselineID: UUID?
    @State private var currentID: UUID?
    @State private var busy = false
    @State private var resultText: String?
    @State private var errorText: String?
    @State private var verifyResult: [String: Any]?
    @State private var verifyName = ""

    private var adapter: DPPAdapter? {
        adapterStore.adapters.first { $0.name == adapterName }
    }

    private var entries: [DPPSelectorHealthCore.Snapshot] {
        healthStore.entries(for: adapterName)
    }

    private var diffPayload: [String: Any]? {
        let out = DPPAdapterCheckupService.diffPayload(
            name: adapterName, baselineID: baselineID, currentID: currentID,
            store: healthStore, adapters: adapterStore)
        return (out["ok"] as? Bool) == true ? out : nil
    }

    private var diffError: String? {
        let out = DPPAdapterCheckupService.diffPayload(
            name: adapterName, baselineID: baselineID, currentID: currentID,
            store: healthStore, adapters: adapterStore)
        guard (out["ok"] as? Bool) != true else { return nil }
        return out["error"] as? String ?? "Error: no-baseline"
    }

    private var changes: [[String: Any]] {
        diffPayload?["changes"] as? [[String: Any]] ?? []
    }

    private var summary: [String: Any] {
        diffPayload?["summary"] as? [String: Any] ?? [:]
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "checklist.checked",
            title: String(localized: "Adapter Checkup"),
            subtitle: adapterName,
            width: 700,
            height: 620,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("dpp.checkup.close")
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if let adapter {
                        DesireSectionCard(padding: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(adapter.hosts.joined(separator: ", ")) · \(adapter.pathPrefixes.isEmpty ? String(localized: "all paths") : adapter.pathPrefixes.joined(separator: ", "))")
                                    .font(.system(size: 11, weight: .medium))
                                Text(String(format: String(localized: "%lld saved health snapshot(s) · read-only"), Int64(entries.count)))
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    DesireSectionCard(padding: 10) {
                        HStack(spacing: 8) {
                            Picker(String(localized: "Current"), selection: $currentID) {
                                Text(String(localized: "Latest")).tag(Optional<UUID>.none)
                                ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                                    Text(entry.capturedAt.formatted(.dateTime.hour().minute().second()))
                                        .tag(Optional(entry.id))
                                }
                            }
                            .controlSize(.small)
                            .accessibilityIdentifier("dpp.checkup.current")
                            Picker(String(localized: "Baseline"), selection: $baselineID) {
                                Text(String(localized: "Previous")).tag(Optional<UUID>.none)
                                ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                                    Text(entry.capturedAt.formatted(.dateTime.hour().minute().second()))
                                        .tag(Optional(entry.id))
                                }
                            }
                            .controlSize(.small)
                            .accessibilityIdentifier("dpp.checkup.baseline")
                            Spacer()
                        }
                    }
                    if diffPayload != nil {
                        DesireSectionCard(padding: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(String(format: String(localized: "Regressed %lld · improved %lld · appeared %lld · disappeared %lld"),
                                            Int64(summary["regressed"] as? Int ?? 0),
                                            Int64(summary["improved"] as? Int ?? 0),
                                            Int64(summary["appeared"] as? Int ?? 0),
                                            Int64(summary["disappeared"] as? Int ?? 0)))
                                    .font(.system(size: 11, weight: .semibold))
                                Text(String(format: String(localized: "New missing %lld · invalid %lld · ambiguous %lld · visible Δ %lld"),
                                            Int64(summary["newMissing"] as? Int ?? 0),
                                            Int64(summary["newInvalid"] as? Int ?? 0),
                                            Int64(summary["newAmbiguous"] as? Int ?? 0),
                                            Int64(summary["visibleDelta"] as? Int ?? 0)))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityIdentifier("dpp.checkup.summary")
                        if changes.isEmpty {
                            Text(String(localized: "No selector changes between these snapshots."))
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            VStack(alignment: .leading, spacing: 3) {
                                ForEach(Array(changes.prefix(60).enumerated()), id: \.offset) { _, change in
                                    changeRow(change)
                                }
                                if changes.count > 60 {
                                    Text(String(localized: "Change list truncated."))
                                        .font(.caption2).foregroundStyle(.tertiary)
                                }
                            }
                            .accessibilityIdentifier("dpp.checkup.changes")
                        }
                    } else {
                        DesireSheetNotice(
                            kind: .info,
                            message: diffError.map { String(format: String(localized: "No regression comparison: %@"), $0) }
                                ?? String(localized: "No comparable health snapshots yet."))
                            .accessibilityIdentifier("dpp.checkup.nodiff")
                    }
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("dpp.checkup.error")
                    }
                    if let resultText {
                        DesireSheetNotice(kind: .info, message: resultText)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("dpp.checkup.result")
                    }
                    if let verifyResult {
                        let ok = verifyResult["ok"] as? Bool ?? false
                        DesireSectionCard(padding: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Image(systemName: ok ? "checkmark.seal.fill" : "xmark.seal.fill")
                                        .foregroundStyle(ok ? Color.green : Color.red)
                                    Text(ok ? String(localized: "Checkup Pack Verified") : String(localized: "Checkup Pack Invalid"))
                                        .font(.system(size: 11.5, weight: .semibold))
                                    if !verifyName.isEmpty {
                                        Text(verifyName).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                let issues = verifyResult["issues"] as? [[String: Any]] ?? []
                                if issues.isEmpty {
                                    Text(String(localized: "No issues found.")).font(.caption).foregroundStyle(.secondary)
                                } else {
                                    VStack(alignment: .leading, spacing: 2) {
                                        ForEach(Array(issues.enumerated()), id: \.offset) { _, issue in
                                            Text("\((issue["severity"] as? String ?? "error").uppercased()) · \(issue["code"] as? String ?? "") · \(issue["path"] as? String ?? "") — \(issue["detail"] as? String ?? "")")
                                                .font(.system(size: 9.5, design: .monospaced))
                                                .foregroundStyle((issue["severity"] as? String) == "error" ? Color.red : Color.orange)
                                                .textSelection(.enabled)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                        .accessibilityIdentifier("dpp.checkup.issues")
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Button(String(localized: "Export Checkup Pack…")) { exportPack() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(busy || adapter == nil)
                        .accessibilityIdentifier("dpp.checkup.export")
                    Button(String(localized: "Verify Pack…")) { verifyPack() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(busy)
                        .accessibilityIdentifier("dpp.checkup.verify")
                    if busy { ProgressView().controlSize(.small) }
                    Spacer()
                }
            }
        )
        .accessibilityIdentifier("dpp.checkup.sheet")
    }

    @ViewBuilder
    private func changeRow(_ change: [String: Any]) -> some View {
        let severity = change["severity"] as? String ?? "info"
        let direction = change["direction"] as? String ?? "changed"
        let path = change["path"] as? String ?? ""
        let selector = change["selector"] as? String ?? ""
        let from = change["fromState"] as? String ?? "—"
        let to = change["toState"] as? String ?? "—"
        HStack(alignment: .top, spacing: 6) {
            Text(severity.uppercased())
                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(severity == "error" ? Color.red : (severity == "warning" ? Color.orange : Color.secondary))
                .frame(width: 48, alignment: .leading)
            Text("\(direction) · \(from) → \(to)")
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 154, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(path).font(.system(size: 10, design: .monospaced))
                Text(selector).font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.tertiary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 7).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45)))
    }

    private func exportPack() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Export Here")
        guard panel.runModal() == .OK, let directory = panel.url else { return }
        busy = true
        errorText = nil
        resultText = nil
        verifyResult = nil
        let name = adapterName
        let baseline = baselineID
        let current = currentID
        Task { @MainActor in
            defer { busy = false }
            switch DPPAdapterCheckupService.export(
                name: name, directory: directory.path,
                baselineID: baseline, currentID: current,
                store: healthStore, adapters: adapterStore) {
            case .failure(let error):
                errorText = "Error: \(error.rawValue)"
            case .success(let receipt):
                resultText = String(format: String(localized: "Exported %@ · %lld health snapshot(s) · %@"),
                                    receipt.adapterName, Int64(receipt.healthCount), receipt.folderPath)
            }
        }
    }

    private func verifyPack() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Verify")
        guard panel.runModal() == .OK, let directory = panel.url else { return }
        verifyName = directory.lastPathComponent
        verifyResult = DPPAdapterCheckupService.verifyPayload(path: directory.path)
    }
}

/// 离屏快照夹具（`dppadaptercheckup`）。
struct DPPAdapterCheckupFixtureView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "checklist.checked").foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Adapter Checkup")).font(.headline)
                    Text("demo-ops").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Close")) {}
                    .buttonStyle(.bordered).controlSize(.small)
            }
            Text("example.com · /compose · 2 saved health snapshot(s) · read-only")
                .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text(String(format: String(localized: "Regressed %lld · improved %lld · appeared %lld · disappeared %lld"),
                            Int64(1), Int64(1), Int64(0), Int64(0)))
                    .font(.system(size: 11, weight: .semibold))
                Text(String(format: String(localized: "New missing %lld · invalid %lld · ambiguous %lld · visible Δ %lld"),
                            Int64(1), Int64(0), Int64(0), Int64(-1)))
                    .font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
            VStack(alignment: .leading, spacing: 3) {
                Text("ERROR  regressed · visible → missing   views.list.details (.job-detail)")
                    .font(.system(size: 9.5, design: .monospaced)).foregroundStyle(.red)
                Text("INFO   improved · missing → visible   views.list.fields.dup (.duplicate)")
                    .font(.system(size: 9.5, design: .monospaced)).foregroundStyle(.secondary)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45)))
            HStack(spacing: 8) {
                Button(String(localized: "Export Checkup Pack…")) {}
                    .buttonStyle(.bordered).controlSize(.small)
                Button(String(localized: "Verify Pack…")) {}
                    .buttonStyle(.bordered).controlSize(.small)
                Spacer()
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                    Text(String(localized: "Checkup Pack Verified")).font(.system(size: 11.5, weight: .semibold))
                    Text("DPPAdapterCheckup-demo-ops-20261219-150000").font(.caption).foregroundStyle(.secondary)
                }
                Text(String(localized: "No issues found.")).font(.caption).foregroundStyle(.secondary)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(width: 680, height: 500)
        .accessibilityIdentifier("dpp.checkup.sheet")
    }
}
