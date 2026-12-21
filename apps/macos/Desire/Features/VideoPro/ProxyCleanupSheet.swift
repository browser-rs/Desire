import AppKit
import Foundation
import SwiftUI

private func proxyCleanupByteText(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

/// VideoPro 代理缓存清理策略与安全清理计划 Sheet（v0.9.43 V-15）。
@MainActor
struct ProxyCleanupSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var policy = ProxyCacheCleanupCore.CleanupPolicy()
    @State private var plan: ProxyCacheCleanupCore.Plan?
    @State private var busy = false
    @State private var errorMessage: String?
    @State private var resultMessage: String?
    @State private var showConfirm = false
    @State private var didLoad = false

    var body: some View {
        ProxyCleanupContent(
            policy: $policy,
            plan: plan,
            busy: busy,
            errorMessage: errorMessage,
            resultMessage: resultMessage,
            onRescan: { Task { await rescan() } },
            onApply: { showConfirm = true },
            onClose: { dismiss() })
        .frame(width: 760, height: 600)
        .task { await loadAndRescan() }
        .onChange(of: policy) { _, newValue in
            _ = ProxyCacheCleanupService.savePolicy(newValue)
        }
        .alert(String(localized: "Clean up proxy cache?"), isPresented: $showConfirm) {
            Button(String(localized: "Clean Up"), role: .destructive) {
                Task { await performCleanup() }
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "Only proxy cache files are deleted. Source media, projects and exports are never touched. Proxies in use or generating are protected. Failed items are listed after cleanup."))
        }
    }

    private func loadAndRescan() async {
        guard !didLoad else { return }
        didLoad = true
        policy = ProxyCacheCleanupService.loadPolicy()
        await rescan()
    }

    private func rescan() async {
        guard !busy else { return }
        busy = true
        errorMessage = nil
        let outcome = await ProxyCacheCleanupService.previewPlan(
            policyOverride: policy, now: Date())
        switch outcome {
        case .failure(let failure):
            plan = nil
            errorMessage = ProxyCacheCleanupService.message(for: failure.rawValue)
        case .success(let fresh):
            plan = fresh
        }
        busy = false
    }

    private func performCleanup() async {
        guard !busy else { return }
        busy = true
        errorMessage = nil
        resultMessage = nil
        _ = ProxyCacheCleanupService.savePolicy(policy)
        let outcome = await ProxyCacheCleanupService.apply(
            policyOverride: policy, confirm: true, now: Date())
        if (outcome["ok"] as? Bool) == true {
            resultMessage = applySummary(outcome)
            let refreshed = await ProxyCacheCleanupService.previewPlan(
                policyOverride: policy, now: Date())
            switch refreshed {
            case .success(let fresh):
                plan = fresh
            case .failure(let failure):
                errorMessage = ProxyCacheCleanupService.message(for: failure.rawValue)
            }
        } else {
            let code = (outcome["code"] as? String) ?? "unknown"
            resultMessage = ProxyCacheCleanupService.message(for: code)
        }
        busy = false
    }

    private func applySummary(_ outcome: [String: Any]) -> String {
        let deleted = (outcome["deletedCount"] as? Int) ?? 0
        let reclaimed = (outcome["reclaimedBytes"] as? Int64)
            ?? (outcome["reclaimedBytes"] as? NSNumber)?.int64Value ?? 0
        let projected = (outcome["projectedBytes"] as? Int64)
            ?? (outcome["projectedBytes"] as? NSNumber)?.int64Value ?? 0
        var lines = [
            String(format: String(localized: "Deleted %lld proxy file(s), reclaimed %@. Projected remaining: %@."),
                   Int64(deleted), proxyCleanupByteText(reclaimed), proxyCleanupByteText(projected)),
        ]
        let failed = (outcome["failed"] as? [[String: Any]]) ?? []
        if !failed.isEmpty {
            lines.append(String(format: String(localized: "%lld item(s) could not be deleted:"),
                                Int64(failed.count)))
            for row in failed {
                let path = (row["path"] as? String) ?? ""
                let code = (row["code"] as? String) ?? ""
                let name = URL(fileURLWithPath: path).lastPathComponent
                lines.append("- \(name) — \(ProxyCacheCleanupService.message(for: code))")
            }
        }
        return lines.joined(separator: "\n")
    }
}

/// 清理 Sheet 内容（Sheet 与离屏快照夹具共用；AX ID 稳定）。
@MainActor
struct ProxyCleanupContent: View {
    @Binding var policy: ProxyCacheCleanupCore.CleanupPolicy
    let plan: ProxyCacheCleanupCore.Plan?
    let busy: Bool
    let errorMessage: String?
    let resultMessage: String?
    let onRescan: () -> Void
    let onApply: () -> Void
    let onClose: () -> Void

    private static let presetBudgets: [Int64] = [
        64 * 1024 * 1024,
        128 * 1024 * 1024,
        256 * 1024 * 1024,
        512 * 1024 * 1024,
        1024 * 1024 * 1024,
        2 * 1024 * 1024 * 1024,
        4 * 1024 * 1024 * 1024,
        8 * 1024 * 1024 * 1024,
        16 * 1024 * 1024 * 1024,
        32 * 1024 * 1024 * 1024,
        64 * 1024 * 1024 * 1024,
    ]

    private var budgetChoices: [Int64] {
        var choices = Self.presetBudgets
        if policy.maxBytes >= ProxyCacheCleanupCore.minMaxBytes,
           policy.maxBytes <= ProxyCacheCleanupCore.maxMaxBytes,
           !choices.contains(policy.maxBytes) {
            choices.append(policy.maxBytes)
        }
        return choices.sorted()
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "internaldrive",
            title: String(localized: "Proxy Storage"),
            subtitle: String(localized: "Review cached proxy files under VideoProProxies. Source media, projects and exports are never touched."),
            width: 760,
            height: 600,
            scrollsContent: false,
            actions: {
                if busy { ProgressView().controlSize(.small) }
                Button(String(localized: "Close"), action: onClose)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("video.proxy.cleanup.close")
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    policyControls
                    Divider().opacity(0.5)
                    statsAndItems
                    if let message = errorMessage ?? resultMessage {
                        if errorMessage != nil {
                            DesireSheetNotice(kind: .error, message: message)
                                .textSelection(.enabled)
                                .accessibilityIdentifier("video.proxy.cleanup.result")
                        } else {
                            Text(verbatim: message)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                                .accessibilityIdentifier("video.proxy.cleanup.result")
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            },
            footer: { footer }
        )
        .accessibilityIdentifier("video.proxy.cleanup.sheet")
    }

    private var policyControls: some View {
        DesireSectionCard(padding: 10) {
            VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(String(localized: "Disk budget"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker(String(localized: "Disk budget"), selection: $policy.maxBytes) {
                    ForEach(budgetChoices, id: \.self) { bytes in
                        Text(proxyCleanupByteText(bytes)).tag(bytes)
                    }
                }
                .labelsHidden()
                .frame(width: 120)
                .disabled(busy)
                .accessibilityIdentifier("video.proxy.cleanup.policy.maxBytes")
                Spacer(minLength: 8)
                Stepper(value: $policy.maxAgeDays, in: 0...365, step: 1) {
                    Text(String(format: String(localized: "Keep at most %lld days (0 = off)"),
                                Int64(policy.maxAgeDays)))
                        .font(.caption)
                        .monospacedDigit()
                }
                .disabled(busy)
                .accessibilityIdentifier("video.proxy.cleanup.policy.maxAgeDays")
            }
            HStack(spacing: 16) {
                Toggle(String(localized: "Remove stale proxies (source changed/missing)"),
                       isOn: $policy.removeStale)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                    .disabled(busy)
                    .accessibilityIdentifier("video.proxy.cleanup.policy.stale")
                Toggle(String(localized: "Remove orphan proxy files"),
                       isOn: $policy.removeOrphans)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                    .disabled(busy)
                    .accessibilityIdentifier("video.proxy.cleanup.policy.orphans")
            }
        }
        }
    }

    @ViewBuilder
    private var statsAndItems: some View {
        if let plan {
            VStack(alignment: .leading, spacing: 4) {
                Text(String(format: String(localized: "Scanned %@ · Reclaim %@ · After %@ · Protected %lld · Symlinks %lld"),
                            proxyCleanupByteText(plan.scannedBytes),
                            proxyCleanupByteText(plan.reclaimBytes),
                            proxyCleanupByteText(plan.projectedBytes),
                            Int64(plan.protectedPaths.count),
                            Int64(plan.skippedSymlinks.count)))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .accessibilityIdentifier("video.proxy.cleanup.stats")
                if plan.truncated {
                    Text(String(format: String(localized: "Result truncated (showing first %lld items)."),
                                Int64(plan.items.count)))
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }
            if plan.items.isEmpty {
                Text(String(localized: "No proxy files match the current cleanup policy."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("video.proxy.cleanup.items")
            } else {
                ScrollView {
                    VStack(spacing: 5) {
                        ForEach(Array(plan.items.enumerated()), id: \.offset) { _, item in
                            itemRow(item)
                        }
                    }
                    .padding(2)
                }
                .frame(maxHeight: .infinity)
                .accessibilityIdentifier("video.proxy.cleanup.items")
            }
        } else if busy {
            VStack(alignment: .leading, spacing: 6) {
                Text(String(localized: "Scanning proxy storage…"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        } else {
            Text(String(localized: "No proxy files cached yet."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("video.proxy.cleanup.items")
        }
    }

    private func itemRow(_ item: ProxyCacheCleanupCore.PlanItem) -> some View {
        let proxyName = (item.proxyPath as NSString).lastPathComponent
        let sourceName = item.sourcePath.map { ($0 as NSString).lastPathComponent }
            ?? String(localized: "No source entry")
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: proxyName)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(verbatim: sourceName)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Text(reasonTitle(item.reason))
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(reasonColor(item.reason))
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Capsule().fill(reasonColor(item.reason).opacity(0.12)))
            Text(verbatim: proxyCleanupByteText(item.bytes))
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 74, alignment: .trailing)
            Text(item.lastModifiedAt.formatted(date: .abbreviated, time: .shortened))
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.tertiary)
                .frame(width: 122, alignment: .trailing)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
    }

    private func reasonTitle(_ reason: ProxyCacheCleanupCore.Reason) -> String {
        switch reason {
        case .stale: return String(localized: "stale")
        case .orphan: return String(localized: "Orphan")
        case .overAge: return String(localized: "Over age")
        case .overBudget: return String(localized: "Over budget")
        }
    }

    private func reasonColor(_ reason: ProxyCacheCleanupCore.Reason) -> Color {
        switch reason {
        case .stale: return .orange
        case .orphan: return .purple
        case .overAge: return .red
        case .overBudget: return .blue
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text(String(localized: "Clean only proxy cache files; source media, projects and exports are never touched. In-use / generating proxies are protected."))
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            Button(String(localized: "Rescan"), action: onRescan)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(busy)
                .accessibilityIdentifier("video.proxy.cleanup.preview")
            Button(String(localized: "Clean Up…"), action: onApply)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(busy || (plan?.items.isEmpty ?? true))
                .accessibilityIdentifier("video.proxy.cleanup.apply")
        }
    }
}
