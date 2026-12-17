import SwiftUI

/// 研究简报证据区离屏快照夹具（v0.9.34 W-05）：固定数据与 `/diag/research-brief` 同构，
/// 供 `/panel/snapshot?name=researchbriefevidence` 在无网络、无模型时留视觉证据。
struct ResearchBriefEvidenceFixtureView: View {
    let document: ResearchBriefDocument

    init() {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        var doc = ResearchBriefDocument(topic: "Evidence fixture", language: "en")
        doc.state = .done
        doc.skippedCandidates = 4
        doc.searchFailureCount = 2
        doc.droppedRefs = 1
        doc.unverifiedQuotes = 1
        doc.sources = [
            ResearchBriefSource(
                id: 1, title: "Readable", url: "https://a.test/post",
                domain: "a.test", publishedAt: "2025-03-02",
                fetchedAt: now, excerpt: "The sky is blue and water is wet.",
                gated: false, note: nil, failureKind: nil,
                requestedURL: nil, updatedAtRaw: "2025-03-03 12:30 +0800",
                fetchedAtIsActual: true),
            ResearchBriefSource(
                id: 2, title: "Members", url: "https://b.test/login",
                domain: "b.test", publishedAt: nil, fetchedAt: now,
                excerpt: "", gated: true, note: "login",
                failureKind: "fetch-login",
                requestedURL: "https://b.test/members", updatedAtRaw: nil,
                fetchedAtIsActual: true),
            ResearchBriefSource(
                id: 3, title: "Timeout", url: "https://c.test/x",
                domain: "c.test", publishedAt: nil, fetchedAt: now,
                excerpt: "", gated: false, note: "timeout",
                failureKind: "fetch-timeout", requestedURL: nil,
                updatedAtRaw: nil, fetchedAtIsActual: true),
        ]
        doc.sections = [
            .init(heading: "S1", markdown: "Readable claim [1].\nGated claim [2].\nUncited paragraph.\nInvalid ref [9]."),
            .init(heading: "S2", markdown: "- Timeout claim [3]"),
        ]
        doc.points = [
            .init(sourceID: 1, point: "p1", quote: "The sky is blue", verified: true),
            .init(sourceID: 1, point: "p2", quote: "made up quote", verified: false),
        ]
        doc.readback = ResearchReadback(at: now, ok: true, issues: [], documentVersion: 1)
        document = doc
    }

    var body: some View {
        ResearchBriefDetailView(
            document: document,
            isRunning: false,
            actions: .init(onCancel: {}, onExport: {}, onReveal: {}, onDelete: {}))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(nsColor: .windowBackgroundColor))
    }
}
