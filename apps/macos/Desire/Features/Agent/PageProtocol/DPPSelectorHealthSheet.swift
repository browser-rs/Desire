import SwiftUI

/// DPP 选择器健康证据 Sheet（v0.9.41 F-12）：只读历史 + 清空（confirm）。
struct DPPSelectorHealthSheet: View {
    let adapterName: String
    @ObservedObject private var store = DPPSelectorHealthStore.shared
    @ObservedObject private var adapters = DPPAdapterStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingClear = false
    @State private var showCheckup = false

    private var entries: [DPPSelectorHealthCore.Snapshot] {
        store.entries(for: adapterName)
    }

    private var freshFingerprint: String? {
        guard let adapter = adapters.adapters.first(where: { $0.name == adapterName }) else {
            return nil
        }
        return DPPSelectorHealthCore.canonicalFingerprint(
            protocol: adapter.protocolBody, name: adapter.name,
            hosts: adapter.hosts, pathPrefixes: adapter.pathPrefixes)
    }

    private var staleCount: Int {
        guard let freshFingerprint else { return entries.count }
        return entries.filter { $0.fingerprint != freshFingerprint }.count
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "stethoscope",
            title: String(localized: "Selector Health"),
            subtitle: adapterName,
            width: 700,
            height: 580,
            closeTitle: String(localized: "Close"),
            scrollsContent: false,
            actions: {
                Text(String(format: String(localized: "%lld snapshot(s) · %lld stale"),
                            Int64(entries.count), Int64(staleCount)))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    Text(String(localized: "Read-only selector health evidence from explicit previews. Never stores page text, form values, URLs or rects."))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let warning = store.loadWarning {
                        Text(warning).font(.caption).foregroundStyle(.orange)
                            .accessibilityIdentifier("dpp.selectorHealth.warning")
                    }
                    if entries.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "cross.case").font(.system(size: 20)).foregroundStyle(.secondary)
                            Text(String(localized: "No selector health evidence yet.")).font(.system(size: 12, weight: .medium))
                            Text(String(localized: "Preview the installed adapter in Studio to save a sanitized selector snapshot."))
                                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 8) {
                                ForEach(entries) { entry in
                                    DPPSelectorHealthEntryCard(
                                        entry: entry,
                                        fresh: freshFingerprint == entry.fingerprint)
                                }
                            }.padding(2)
                        }
                        .accessibilityIdentifier("dpp.selectorHealth.list")
                    }
                }
            },
            footer: {
                HStack {
                    Text(String(localized: "History is local metadata only and never authorizes actions."))
                        .font(.caption2).foregroundStyle(.tertiary)
                    Spacer()
                    Button(String(localized: "Adapter Checkup")) {
                        showCheckup = true
                    }
                    .buttonStyle(.bordered).controlSize(.small)
                    .disabled(adapters.adapters.first(where: { $0.name == adapterName }) == nil)
                    .accessibilityIdentifier("dpp.selectorHealth.checkup")
                    Button(String(localized: "Clear Evidence…"), role: .destructive) {
                        confirmingClear = true
                    }
                    .buttonStyle(.bordered).controlSize(.small)
                    .disabled(entries.isEmpty)
                    .accessibilityIdentifier("dpp.selectorHealth.clear")
                }
            }
        )
        .accessibilityIdentifier("dpp.selectorHealth.sheet")
        .sheet(isPresented: $showCheckup) {
            DPPAdapterCheckupSheet(adapterName: adapterName)
        }
        .confirmationDialog(String(localized: "Clear selector health evidence?"),
                            isPresented: $confirmingClear) {
            Button(String(localized: "Clear Evidence"), role: .destructive) {
                _ = store.clear(adapterName: adapterName)
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "This removes saved selector health snapshots for this adapter only. The adapter and its history are untouched."))
        }
    }

}

struct DPPSelectorHealthEntryCard: View {
    let entry: DPPSelectorHealthCore.Snapshot
    let fresh: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(entry.capturedAt, format: .dateTime.month().day().hour().minute().second())
                    .font(.system(size: 10.5, design: .monospaced))
                Text(fresh ? String(localized: "Fresh") : String(localized: "Stale"))
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(fresh ? Color.green : Color.orange)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Capsule().fill((fresh ? Color.green : Color.orange).opacity(0.12)))
                if !entry.pageHost.isEmpty {
                    Text(entry.pageHost).font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary).lineLimit(1)
                }
                Text(entry.pageState).font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                if entry.truncated {
                    Text(String(localized: "truncated"))
                        .font(.caption2).foregroundStyle(.orange)
                }
                Text(countsText)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(entry.targets.enumerated()), id: \.offset) { index, target in
                targetRow(index: index, target: target)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
        .accessibilityIdentifier("dpp.selectorHealth.entry.\(entry.id.uuidString)")
    }

    private var countsText: String {
        String(format: String(localized: "v%lld · h%lld · a%lld · m%lld · i%lld"),
               Int64(entry.counts.visible), Int64(entry.counts.hidden),
               Int64(entry.counts.ambiguous), Int64(entry.counts.missing),
               Int64(entry.counts.invalid))
    }

    private func stateSymbol(_ state: String) -> String {
        switch state {
        case "visible": return "checkmark.circle.fill"
        case "hidden": return "eye.slash"
        case "ambiguous": return "exclamationmark.triangle.fill"
        case "missing": return "questionmark.circle"
        default: return "xmark.octagon.fill"
        }
    }

    private func stateColor(_ state: String) -> Color {
        switch state {
        case "visible": return .green
        case "hidden": return .secondary
        case "ambiguous": return .orange
        case "missing": return .orange
        default: return .red
        }
    }

    private func targetRow(index: Int, target: DPPSelectorHealthCore.TargetEvidence) -> some View {
        HStack(spacing: 6) {
            Image(systemName: stateSymbol(target.state))
                .font(.system(size: 10))
                .foregroundStyle(stateColor(target.state))
                .frame(width: 14)
            Text(target.role).font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.secondary).frame(width: 74, alignment: .leading)
            Text(target.selector)
                .font(.system(size: 10, design: .monospaced))
                .lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            Text("\(target.count)/\(target.visibleCount)")
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.secondary)
            if let code = target.errorCode {
                Text(code).font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.red)
            }
        }
        .accessibilityIdentifier("dpp.selectorHealth.target.\(index)")
    }
}

/// 离屏快照夹具（`dppselectorhealth`）：固定 2 条（1 fresh / 1 stale），数据 init 备好。
struct DPPSelectorHealthFixtureView: View {
    private let entries: [DPPSelectorHealthCore.Snapshot]
    private let freshFingerprint: String

    init() {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let fp = "demo-fingerprint-v3"
        let oldFP = "demo-fingerprint-v2"
        func target(_ path: String, _ role: String, _ selector: String,
                    _ state: String, _ count: Int, _ visible: Int,
                    _ error: String? = nil) -> DPPSelectorHealthCore.TargetEvidence {
            .init(path: path, role: role, selector: selector, state: state,
                  count: count, visibleCount: visible, errorCode: error)
        }
        let freshTargets = [
            target("views.list.item", "view-item", ".card", "visible", 8, 8),
            target("views.compose.title", "field", "#title", "ambiguous", 2, 2),
            target("views.compose.body", "field", ".editor", "missing", 0, 0),
            target("views.compose.hint", "field", ".hint", "hidden", 1, 0),
            target("views.compose.bad", "field", "##bad", "invalid", 0, 0, "invalid-selector"),
        ]
        let staleTargets = [
            target("views.list.item", "view-item", ".old-card", "visible", 3, 3),
            target("views.compose.body", "field", ".old-editor", "missing", 0, 0),
        ]
        entries = [
            DPPSelectorHealthCore.Snapshot(
                id: UUID(uuidString: "AAAAAAAA-1111-4111-8111-111111111111")!,
                adapterName: "demo", fingerprint: fp, capturedAt: base,
                pageHost: "example.com", pageState: "ready",
                hostMatched: true, pathMatched: true, protocolValid: true,
                targets: freshTargets,
                counts: DPPSelectorHealthCore.counts(freshTargets),
                truncated: false),
            DPPSelectorHealthCore.Snapshot(
                id: UUID(uuidString: "BBBBBBBB-2222-4222-8222-222222222222")!,
                adapterName: "demo", fingerprint: oldFP,
                capturedAt: base.addingTimeInterval(-3600),
                pageHost: "example.com", pageState: "ready",
                hostMatched: true, pathMatched: true, protocolValid: true,
                targets: staleTargets,
                counts: DPPSelectorHealthCore.counts(staleTargets),
                truncated: false),
        ]
        freshFingerprint = fp
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "stethoscope").foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Selector Health")).font(.headline)
                    Text("demo").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(String(format: String(localized: "%lld snapshot(s) · %lld stale"),
                            Int64(entries.count), Int64(entries.count - 1)))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Text(String(localized: "Read-only selector health evidence from explicit previews. Never stores page text, form values, URLs or rects."))
                .font(.caption).foregroundStyle(.secondary)
            ForEach(entries) { entry in
                DPPSelectorHealthEntryCard(entry: entry,
                                           fresh: entry.fingerprint == freshFingerprint)
            }
            Text(String(localized: "History is local metadata only and never authorizes actions."))
                .font(.caption2).foregroundStyle(.tertiary)
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(width: 700, height: 580)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("dpp.selectorHealth.sheet")
    }
}
