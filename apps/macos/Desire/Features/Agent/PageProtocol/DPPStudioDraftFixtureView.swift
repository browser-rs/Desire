import SwiftUI

/// 离屏快照夹具（`dppstudiodraft`）：固定草稿列表 + 恢复 banner + 差异/风险
/// 审查行，全部由纯 Core 在 init 备好；不访问 Store/页面/网络（v0.9.45 F-16）。
struct DPPStudioDraftFixtureView: View {
    private let drafts: [DPPStudioDraftCore.Draft]
    private let candidate: DPPStudioDraftCore.Draft
    private let diff: DPPStudioDraftCore.DraftDiffResult
    private let summary: [String]

    init() {
        let installedJSON = """
        {"views":{"list":{"item":".card","fields":{"title":".title"}}},"signals":{"ready":".ready"},"actions":[{"name":"refresh","effects":"local","run":"[{\\"click\\":\\".refresh\\"}]"}]}
        """
        let draftJSON = """
        {"views":{"list":{"item":".card","fields":{"title":".headline"}}},"signals":{"ready":".ready"},"actions":[{"name":"refresh","effects":"local","run":"[{\\"click\\":\\".refresh\\"}]"},{"name":"opsCompose","effects":"local","run":"[{\\"click\\":\\".compose\\"}]"}]}
        """
        let draftDownload = """
        {"detail":"regex:\\\\.mp4","perPage":"one","engine":"auto"}
        """
        let installedProto = DPPStudioDraftCore.decodeProtocolText(installedJSON).proto ?? DesireProtocol()
        let installed = DPPAdapter(
            name: "demo-site", hosts: ["example.com"], pathPrefixes: ["/video/"],
            protocolBody: installedProto, notes: "Demo site adapter")
        let fingerprint = DPPStudioDraftCore.canonicalFingerprint(adapter: installed)
        let stamp = Date(timeIntervalSince1970: 1_795_000_000)
        let draft = DPPStudioDraftCore.make(
            baseName: "demo-site", initialHost: "example.com",
            baseFingerprint: fingerprint, name: "demo-site",
            hostsRaw: "example.com, www.example.com", pathPrefixesRaw: "/video/",
            notes: "Demo site adapter", protocolText: draftJSON,
            downloadEnabled: true, downloadText: draftDownload, now: stamp)
        let second = DPPStudioDraftCore.make(
            baseName: "", initialHost: "blog.example",
            baseFingerprint: nil, name: "blog-example",
            hostsRaw: "blog.example", pathPrefixesRaw: "",
            notes: "", protocolText: installedJSON,
            downloadEnabled: false, downloadText: "{}",
            now: stamp.addingTimeInterval(-3600))
        drafts = [draft, second]
        candidate = draft
        diff = DPPStudioDraftCore.diff(draft: draft, installed: installed)
        summary = diff.report.map { DPPStudioDraftCore.changeSummary($0) } ?? []
    }

    private var timeText: String {
        candidate.updatedAt.formatted(.dateTime.month().day().hour().minute())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            banner
            listSection
            if let report = diff.report {
                reviewSection(report)
            }
        }
        .padding(14)
        .frame(width: 720, height: 600)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("dppstudiodraft.fixture")
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "square.and.arrow.down.on.square")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(String(localized: "DPP Studio"))
                    .font(.headline)
                Text(String(localized: "Drafts"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(drafts.count)")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
        }
    }

    private var banner: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(.orange)
            Text(String(localized: "Unsaved draft from \(timeText)"))
                .font(.system(size: 11, weight: .medium))
            Spacer()
            Button(String(localized: "Resume")) {}
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .accessibilityIdentifier("dppstudiodraft.resume")
            Button(String(localized: "Discard")) {}
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("dppstudiodraft.discard")
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.orange.opacity(0.1)))
        .accessibilityIdentifier("dppstudiodraft.banner")
    }

    private var listSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(drafts.enumerated()), id: \.offset) { index, draft in
                HStack(spacing: 8) {
                    Image(systemName: index == 0 ? "doc.text.fill" : "doc.text")
                        .font(.system(size: 10))
                        .foregroundStyle(index == 0 ? Color.orange : Color.secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(draft.name.isEmpty ? String(localized: "Untitled Draft") : draft.name)
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .lineLimit(1)
                        Text("\(DPPStudioDraftCore.hostList(draft.hostsRaw).joined(separator: ", ")) · \(draft.baseName.isEmpty ? "new" : draft.baseName)")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(DPPStudioDraftCore.isoString(from: draft.updatedAt))
                        .font(.system(size: 8.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 5)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45)))
            }
            HStack(spacing: 6) {
                Text(String(localized: "Draft saved \(timeText)"))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                if !summary.isEmpty {
                    Text(summary.joined(separator: ", "))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            .accessibilityIdentifier("dppstudiodraft.status")
        }
    }

    private func reviewSection(_ report: DPPAdapterHistoryDiffCore.Report) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 10))
                    .foregroundStyle(.tint)
                Text(String(localized: "Review Replacement"))
                    .font(.system(size: 11, weight: .semibold))
                Spacer()
                Text("\(report.baseLabel) → \(report.targetLabel)")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            if !diff.riskFlags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(Array(diff.riskFlags.enumerated()), id: \.offset) { _, flag in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(flag.code)
                                    .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                Text(flag.detail)
                                    .font(.system(size: 8))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 4)
                                .fill(Color.orange.opacity(0.12)))
                        }
                    }
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    fixtureDiff("Hosts", report.hosts)
                    fixtureDiff("Path Prefixes", report.pathPrefixes)
                    fixtureDiff("Actions", report.actions)
                    if !report.metadata.isEmpty {
                        Text(String(localized: "Metadata"))
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        ForEach(Array(report.metadata.enumerated()), id: \.offset) { _, row in
                            Text("~ \(row.field): \(row.before) → \(row.after)")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 120)
            HStack {
                Text(String(localized: "Saving snapshots the current installed adapter to history and leaves it disabled until you enable it."))
                    .font(.system(size: 8.5))
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
                Spacer()
                Button(String(localized: "Cancel")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button(String(localized: "Save Disabled Replacement")) {}
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6)
            .stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 0.5))
        .accessibilityIdentifier("dppstudiodraft.review")
    }

    @ViewBuilder
    private func fixtureDiff(_ title: String, _ diff: DPPAdapterHistoryDiffCore.NamedDiff) -> some View {
        if !diff.added.isEmpty || !diff.removed.isEmpty || !diff.changed.isEmpty {
            Text(title)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.secondary)
            ForEach(Array(diff.added.enumerated()), id: \.offset) { _, item in
                Text("+ \(item)")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.green)
            }
            ForEach(Array(diff.removed.enumerated()), id: \.offset) { _, item in
                Text("− \(item)")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.red)
            }
            ForEach(Array(diff.changed.enumerated()), id: \.offset) { _, item in
                Text("~ \(item)")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.orange)
            }
        }
    }
}
