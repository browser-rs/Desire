import AppKit
import SwiftUI

/// 研究简报页（v0.8.50 批 4）：`desire://research`。
/// 左列 = 新建 + 历史列表；右列 = 选中简报的正文/来源/操作。
struct ResearchBriefsPage: View {
    @ObservedObject private var store = ResearchBriefStore.shared
    @State private var selectedID: UUID?
    @State private var topic = ""
    @State private var template: ResearchBriefTemplate = .summary
    @State private var depth = 6

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 300)
            Divider()
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            if selectedID == nil { selectedID = store.briefs.first?.id }
        }
    }

    // MARK: 左列

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(String(localized: "Research briefs"))
                .font(.system(size: 13, weight: .semibold))
                .padding(.top, 12)

            VStack(alignment: .leading, spacing: 6) {
                TextField(String(localized: "Topic"), text: $topic)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))
                    .onSubmit(start)
                HStack(spacing: 8) {
                    Picker("", selection: $template) {
                        Text(String(localized: "Summary")).tag(ResearchBriefTemplate.summary)
                        Text(String(localized: "Comparison")).tag(ResearchBriefTemplate.compare)
                        Text(String(localized: "Timeline")).tag(ResearchBriefTemplate.timeline)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 110)
                    Stepper(value: $depth, in: 3...12) {
                        Text("\(depth)")
                            .font(.system(size: 10, design: .monospaced))
                    }
                    .frame(width: 80)
                }
                Button(String(localized: "Start research")) { start() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(topic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary))

            ScrollView {
                VStack(spacing: 2) {
                    ForEach(store.briefs) { document in
                        Button {
                            selectedID = document.id
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(document.topic)
                                    .font(.system(size: 11))
                                    .lineLimit(1)
                                HStack(spacing: 6) {
                                    Text(document.state.rawValue)
                                        .font(.system(size: 9, design: .monospaced))
                                        .foregroundStyle(document.state == .failed ? .red : .secondary)
                                    Text("\(document.sources.count)")
                                        .font(.system(size: 9))
                                        .foregroundStyle(.secondary)
                                    Text(document.createdAt, style: .date)
                                        .font(.system(size: 9))
                                        .foregroundStyle(.tertiary)
                                    Spacer(minLength: 0)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 5)
                                .fill(selectedID == document.id ? AnyShapeStyle(.tint.opacity(0.14))
                                                                : AnyShapeStyle(Color.clear)))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
    }

    // MARK: 右列

    @ViewBuilder
    private var detail: some View {
        // 未显式选中时展示最新一份（新建完成后自动可见）。
        let document = (selectedID.flatMap { store.document(id: $0) } ?? store.briefs.first)
        if let document {
            briefDetail(document)
        } else {
            VStack(spacing: 8) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 30))
                    .foregroundStyle(.tertiary)
                Text(String(localized: "Select a brief or create one."))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func briefDetail(_ document: ResearchBriefDocument) -> some View {
        let evidence = ResearchEvidenceCore.report(for: document)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(document.topic)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(2)
                Spacer()
                if ResearchBriefService.shared.isRunning(document.id) {
                    ProgressView().controlSize(.small)
                    Button(String(localized: "Cancel run")) {
                        ResearchBriefService.shared.cancel(id: document.id)
                    }
                    .controlSize(.small)
                } else {
                    Button(String(localized: "Export to Downloads")) {
                        _ = ResearchBriefStore.shared.exportToDownloads(document)
                    }
                    .controlSize(.small)
                    Button(String(localized: "Reveal in Finder")) {
                        NSWorkspace.shared.activateFileViewerSelecting(
                            [ResearchBriefStore.shared.markdownURL(id: document.id)])
                    }
                    .controlSize(.small)
                    Button(String(localized: "Delete brief"), role: .destructive) {
                        ResearchBriefStore.shared.delete(id: document.id)
                        selectedID = store.briefs.first?.id
                    }
                    .controlSize(.small)
                }
            }
            HStack(spacing: 12) {
                Text("\(document.sources.count) \(String(localized: "sources"))")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                if document.unverifiedQuotes > 0 {
                    Text("⚠️ \(document.unverifiedQuotes)")
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                }
                if let error = document.error {
                    Text(error)
                        .font(.system(size: 10))
                        .foregroundStyle(.red)
                        .lineLimit(1)
                }
                Spacer()
            }
            let c = evidence.coverage
            Text("\(String(localized: "Sources")) \(c.total) · " + String(localized: "readable \(c.readable)") + " · " + String(localized: "failed \(c.failed)") + " · " + String(localized: "gated \(c.gated)") + " · " + String(localized: "uncited claims \(c.uncitedClaims)") + " · " + String(localized: "unverified quotes \(c.unverifiedQuotes)") + (c.skippedCandidates > 0 ? " · " + String(localized: "skipped candidates \(c.skippedCandidates)") : ""))
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("research.evidence.summary")
            if let readback = document.readback, !readback.ok {
                Label(String(localized: "Read-back verification failed: \(readback.issues.joined(separator: ", "))"),
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.red)
            } else if document.readback == nil, document.state == .done {
                Text(String(localized: "No read-back record (legacy brief)."))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(document.sections.enumerated()), id: \.offset) { _, section in
                        VStack(alignment: .leading, spacing: 4) {
                            if !section.heading.isEmpty {
                                Text(section.heading)
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            Text(section.markdown)
                                .font(.system(size: 12))
                                .textSelection(.enabled)
                        }
                    }
                    evidenceBlock(document, evidence: evidence)
                    if !document.sources.isEmpty {
                        Divider()
                        Text(String(localized: "Sources"))
                            .font(.system(size: 13, weight: .semibold))
                        ForEach(document.sources) { source in
                            HStack(alignment: .top, spacing: 6) {
                                Text("\(source.id).")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 1) {
                                    Button {
                                        if let url = URL(string: source.url) {
                                            NSWorkspace.shared.open(url)
                                        }
                                    } label: {
                                        Text(source.title.isEmpty ? source.url : source.title)
                                            .font(.system(size: 11))
                                            .lineLimit(1)
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(.tint)
                                    HStack(spacing: 6) {
                                        Text(source.domain)
                                        if let kind = ResearchEvidenceCore.sourceFailureKind(source) {
                                            Text(ResearchEvidenceCore.failureKindLabel(kind) ?? kind)
                                                .foregroundStyle(.orange)
                                        }
                                        if let pub = source.publishedAt, !pub.isEmpty {
                                            Text(String(localized: "Published: \(pub)"))
                                        }
                                        if let upd = source.updatedAtRaw, !upd.isEmpty {
                                            Text(String(localized: "Updated: \(upd)"))
                                        }
                                        Text((source.fetchedAtIsActual == true
                                              ? String(localized: "Fetched: ") : String(localized: "Recorded: "))
                                             + source.fetchedAt.formatted(date: .abbreviated, time: .shortened))
                                    }
                                    .font(.system(size: 9))
                                    .foregroundStyle(.tertiary)
                                    if let requested = source.requestedURL, !requested.isEmpty {
                                        Text(String(localized: "Requested: \(requested) → \(source.url)"))
                                            .font(.system(size: 9))
                                            .foregroundStyle(.tertiary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                        }
                    }
                }
                .padding(.trailing, 12)
            }
        }
        .padding(14)
    }

    @ViewBuilder
    private func evidenceBlock(_ document: ResearchBriefDocument,
                               evidence: ResearchEvidenceCore.EvidenceReport) -> some View {
        let flagged = evidence.claims.filter {
            $0.status == .uncited || $0.status == .invalidRef
                || $0.status == .partialInvalidRef
                || $0.status == .citedUnavailableSource
        }
        if !flagged.isEmpty || !evidence.quoteFindings.isEmpty {
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                Text(String(localized: "Evidence"))
                    .font(.system(size: 13, weight: .semibold))
                Text(String(localized: "Mechanical checks only: citation numbers, source readability and verbatim quotes. No semantic entailment judgment."))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                ForEach(Array(flagged.prefix(20).enumerated()), id: \.offset) { index, claim in
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 9))
                            .foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(claimLabel(claim))
                                .font(.system(size: 10))
                                .foregroundStyle(.orange)
                            Text(claim.text)
                                .font(.system(size: 10.5))
                                .lineLimit(2)
                        }
                    }
                    .accessibilityIdentifier("research.evidence.claim.\(index)")
                }
                ForEach(Array(evidence.quoteFindings.enumerated()), id: \.offset) { index, finding in
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "quote.bubble")
                            .font(.system(size: 9))
                            .foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(String(localized: "Unverified quote · source \(finding.sourceID): \(finding.sourceTitle)"))
                                .font(.system(size: 10))
                                .foregroundStyle(.orange)
                            Text(finding.point + " — “" + finding.quote + "”")
                                .font(.system(size: 10.5))
                                .lineLimit(2)
                        }
                    }
                    .accessibilityIdentifier("research.evidence.quote.\(index)")
                }
            }
        }
    }

    private func claimLabel(_ claim: ResearchEvidenceCore.Claim) -> String {
        switch claim.status {
        case .uncited: String(localized: "Uncited claim")
        case .invalidRef: String(localized: "Invalid citation reference")
        case .partialInvalidRef: String(localized: "Partially invalid citations")
        case .citedUnavailableSource:
            String(localized: "Cites unavailable source \(claim.unavailableSourceIDs.map(String.init).joined(separator: ","))")
        case .citedReadable: String(localized: "Cited readable source")
        }
    }

    private func start() {
        let trimmed = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let document = ResearchBriefService.shared.start(
            topic: trimmed, depth: depth,
            language: Self.isEnglishUI() ? "en" : "zh-Hans",
            template: template, conversationID: nil)
        selectedID = document.id
    }

    private static func isEnglishUI() -> Bool {
        (Locale.preferredLanguages.first ?? "").lowercased().hasPrefix("en")
    }
}
