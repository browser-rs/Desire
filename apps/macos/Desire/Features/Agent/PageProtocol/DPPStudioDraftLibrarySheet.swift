import AppKit
import SwiftUI

/// DPP Studio 本地草稿库（v0.9.52 F-23）：列出全部本地草稿（只元数据）、
/// Open 装填到 Studio、草稿↔草稿或草稿↔已装适配器只读对比、确认删除、
/// 清理损坏文件。全程不安装/不启用/不改已装适配器。
struct DPPStudioDraftLibrarySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent: Color
    let currentKey: String?
    let onOpen: (String) -> Void
    let onDeleted: (String) -> Void

    @State private var metas: [DPPStudioDraftCore.DraftMeta] = []
    @State private var skipped = 0
    @State private var loadWarning: String?
    @State private var errorText: String?
    @State private var messageText: String?
    @State private var pendingDelete: DPPStudioDraftCore.DraftMeta?
    @State private var compareSource: DPPStudioDraftCore.DraftMeta?
    @State private var comparePayload: [String: Any]?
    @State private var showCompare = false
    @State private var showCleanupConfirm = false

    init(currentKey: String?, onOpen: @escaping (String) -> Void,
         onDeleted: @escaping (String) -> Void) {
        self.currentKey = currentKey
        self.onOpen = onOpen
        self.onDeleted = onDeleted
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "tray.full",
            title: String(localized: "DPP Studio Drafts"),
            subtitle: String(localized: "Local drafts only — opening, comparing or deleting never installs or enables adapters."),
            width: 720,
            height: 600,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text(String(format: String(localized: "%lld drafts"), Int64(metas.count)))
                            .font(.system(size: 12, weight: .semibold))
                        if skipped > 0 {
                            Text(String(format: String(localized: "%lld corrupt file(s) skipped"), Int64(skipped)))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.orange)
                        }
                        Spacer()
                        if skipped > 0 || loadWarning != nil {
                            Button(String(localized: "Clean Up Corrupt…")) { showCleanupConfirm = true }
                                .controlSize(.small)
                                .accessibilityIdentifier("dppstudio.draftLibrary.cleanup")
                        }
                        Button(String(localized: "Refresh")) { reload() }
                            .controlSize(.small)
                    }
                    if let messageText {
                        DesireSheetNotice(kind: .success, message: messageText)
                    }
                    if let errorText {
                        DesireSheetNotice(kind: .warning, message: errorText)
                    }
                    if metas.isEmpty {
                        DesireSheetEmptyState(
                            symbol: "tray",
                            title: String(localized: "No saved drafts"),
                            message: String(localized: "Studio saves drafts automatically while you edit."))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(metas, id: \.key) { meta in
                                    draftRow(meta)
                                }
                            }
                        }
                        .frame(maxHeight: .infinity)
                        .accessibilityIdentifier("dppstudio.draftLibrary.list")
                    }
                }
                .padding(.horizontal, 4)
            },
            footer: { EmptyView() }
        )
        .accessibilityIdentifier("dppstudio.draftLibrary")
        .onAppear { reload() }
        .sheet(isPresented: $showCompare) {
            if let compareSource, let comparePayload {
                DPPStudioDraftDiffSheet(a: compareSource, payload: comparePayload)
            }
        }
        .alert(String(localized: "Delete this draft?"), isPresented: Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } })) {
            Button(String(localized: "Delete"), role: .destructive) { confirmDelete() }
                .accessibilityIdentifier("dppstudio.draftLibrary.deleteConfirm")
            Button(String(localized: "Cancel"), role: .cancel) { pendingDelete = nil }
        } message: {
            Text(pendingDelete.map {
                String(format: String(localized: "“%@” will be removed from local drafts. Installed adapters are not affected."),
                       $0.name.isEmpty ? $0.baseName : $0.name)
            } ?? "")
        }
        .alert(String(localized: "Remove corrupt draft files?"), isPresented: $showCleanupConfirm) {
            Button(String(localized: "Remove"), role: .destructive) { cleanupCorrupt() }
                .accessibilityIdentifier("dppstudio.draftLibrary.cleanupConfirm")
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "Only unreadable or invalid draft files are removed. Valid drafts and installed adapters are untouched."))
        }
    }

    private func draftRow(_ meta: DPPStudioDraftCore.DraftMeta) -> some View {
        let installed = DPPStudioDraftService.resolveInstalled(name: meta.baseName)
        let baseChanged = DPPStudioDraftCore.baseChanged(baseFingerprint: meta.baseFingerprint,
                                                          installed: installed)
        let isCurrent = currentKey == meta.key
        let displayName = meta.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? String(localized: "Untitled") : meta.name
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: isCurrent ? "pencil.circle.fill" : "doc.text")
                .font(.system(size: 12))
                .foregroundStyle(isCurrent ? appAccent : Color.secondary)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(displayName)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    if isCurrent {
                        Text(String(localized: "Current"))
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.secondary.opacity(0.14)))
                    }
                    if baseChanged {
                        Text(String(localized: "base changed"))
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.orange.opacity(0.12)))
                    }
                    if installed != nil {
                        Text(String(localized: "installed"))
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.secondary.opacity(0.10)))
                    }
                }
                Text(rowSubtitle(meta))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            HStack(spacing: 6) {
                Button(String(localized: "Open")) {
                    dismiss()
                    onOpen(meta.key)
                }
                .controlSize(.small)
                .accessibilityIdentifier("dppstudio.draftLibrary.open.\(meta.key.prefix(8))")
                Menu {
                    if installed != nil {
                        Button(String(localized: "Compare with Installed Adapter")) {
                            startCompare(source: meta, target: "installed")
                        }
                    }
                    ForEach(metas.filter { $0.key != meta.key }, id: \.key) { other in
                        Button(String(format: String(localized: "Compare with “%@”"),
                                      other.name.isEmpty ? other.baseName : other.name)) {
                            startCompare(source: meta, target: other.key)
                        }
                    }
                } label: {
                    Text(String(localized: "Compare…"))
                        .font(.system(size: 11))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(metas.count < 2 && installed == nil)
                .accessibilityIdentifier("dppstudio.draftLibrary.compare.\(meta.key.prefix(8))")
                Button(String(localized: "Delete…")) {
                    pendingDelete = meta
                }
                .controlSize(.small)
                .accessibilityIdentifier("dppstudio.draftLibrary.delete.\(meta.key.prefix(8))")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
        .accessibilityIdentifier("dppstudio.draftLibrary.row.\(meta.key.prefix(8))")
    }

    private func rowSubtitle(_ meta: DPPStudioDraftCore.DraftMeta) -> String {
        var parts: [String] = []
        if !meta.baseName.isEmpty { parts.append(meta.baseName) }
        if !meta.initialHost.isEmpty { parts.append(meta.initialHost) }
        if !meta.hosts.isEmpty { parts.append(meta.hosts.joined(separator: ", ")) }
        parts.append(meta.updatedAt.formatted(.dateTime.month().day().hour().minute()))
        parts.append(ByteCountFormatter.string(fromByteCount: Int64(meta.bytes), countStyle: .file))
        return parts.joined(separator: " · ")
    }

    private func reload() {
        errorText = nil
        let listed = DPPStudioDraftStore.list()
        metas = listed.metas
        skipped = listed.skipped
        loadWarning = listed.warning
    }

    private func confirmDelete() {
        guard let meta = pendingDelete else { return }
        pendingDelete = nil
        do {
            try DPPStudioDraftService.discard(key: meta.key)
            onDeleted(meta.key)
            messageText = String(localized: "Draft deleted.")
            reload()
        } catch let error as DPPStudioDraftService.ServiceError {
            errorText = error.code
            reload()
        } catch {
            errorText = "store-failed"
        }
    }

    private func cleanupCorrupt() {
        switch DPPStudioDraftService.cleanupCorrupt() {
        case .success(let removed):
            messageText = String(format: String(localized: "Removed %lld corrupt file(s)."), Int64(removed))
            reload()
        case .failure(let error):
            errorText = error.code
        }
    }

    private func startCompare(source: DPPStudioDraftCore.DraftMeta, target: String) {
        errorText = nil
        if target == "installed" {
            // 草稿 vs 已装适配器：复用已有 bridgeDiff 路径的只读结果。
            let payload = DPPStudioDraftService.bridgeDiff(["key": source.key, "installedName": source.baseName])
            if payload["ok"] as? Bool == true {
                compareSource = source
                comparePayload = payload
                showCompare = true
            } else {
                errorText = (payload["code"] as? String) ?? "compare-failed"
            }
            return
        }
        switch DPPStudioDraftService.compare(aKey: source.key, bKey: target) {
        case .success(let payload):
            compareSource = source
            comparePayload = payload
            showCompare = true
        case .failure(let error):
            errorText = error.code
        }
    }
}

/// 草稿↔草稿（或↔已装适配器）只读差异/风险对比 Sheet（v0.9.52 F-23）。
struct DPPStudioDraftDiffSheet: View {
    @Environment(\.dismiss) private var dismiss
    let a: DPPStudioDraftCore.DraftMeta
    let payload: [String: Any]

    var body: some View {
        DesireSheetScaffold(
            icon: "doc.on.doc",
            title: String(localized: "Draft Comparison"),
            subtitle: subtitleText,
            width: 720,
            height: 600,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            },
            content: {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if (payload["protocolUnreadable"] as? Bool) == true {
                            DesireSheetNotice(kind: .warning, message: String(localized: "One or both drafts have unreadable protocol JSON."))
                            ForEach(Array((payload["issues"] as? [String] ?? []).enumerated()), id: \.offset) { _, issue in
                                Text("• \(issue)")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        let summary = payload["summary"] as? [String] ?? []
                        if !summary.isEmpty {
                            Text(String(localized: "Summary"))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Text(summary.joined(separator: " · "))
                                .font(.system(size: 11, design: .monospaced))
                                .textSelection(.enabled)
                                .accessibilityIdentifier("dppstudio.draftDiff.summary")
                        }
                        let risks = payload["riskFlags"] as? [[String: Any]] ?? []
                        if !risks.isEmpty {
                            Text(String(localized: "Risks"))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            ForEach(Array(risks.enumerated()), id: \.offset) { _, risk in
                                Text("• [\(risk["severity"] as? String ?? "info")] \(risk["code"] as? String ?? "") — \(risk["detail"] as? String ?? "")")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle((risk["severity"] as? String) == "warning" ? .orange : .secondary)
                            }
                        }
                        sectionRows(String(localized: "Hosts"), payload["hosts"] as? [String: Any])
                        sectionRows(String(localized: "Path Prefixes"), payload["pathPrefixes"] as? [String: Any])
                        if !summary.isEmpty || !risks.isEmpty || payload["hosts"] != nil {
                            Text(String(localized: "Only structural differences are shown; protocol bodies are not displayed."))
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(2)
                }
            },
            footer: { EmptyView() })
        .accessibilityIdentifier("dppstudio.draftDiff.sheet")
    }

    private var subtitleText: String {
        let aName = payload["aName"] as? String ?? a.name
        let bName = payload["bName"] as? String ?? (payload["installedName"] as? String ?? "Installed")
        return "\(aName) ↔ \(bName)"
    }

    @ViewBuilder
    private func sectionRows(_ title: String, _ diff: [String: Any]?) -> some View {
        if let diff {
            let added = diff["added"] as? [String] ?? []
            let removed = diff["removed"] as? [String] ?? []
            let changed = diff["changed"] as? [String] ?? []
            if !added.isEmpty || !removed.isEmpty || !changed.isEmpty {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                ForEach(added, id: \.self) { value in
                    Text("+ \(value)").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.green)
                }
                ForEach(removed, id: \.self) { value in
                    Text("− \(value)").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.red)
                }
                ForEach(changed, id: \.self) { value in
                    Text("~ \(value)").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.orange)
                }
            }
        }
    }
}
