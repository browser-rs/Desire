import SwiftUI

/// 离屏快照夹具（`dppselectorcandidates`）：固定 fake descriptors/候选与失败目标，
/// 数据在 init 备好，不访问页面/Store/网络（v0.9.44 F-15）。
struct DPPSelectorCandidateFixtureView: View {
    private let result: DPPStudioPreviewService.PreviewResult
    private let candidateStates: [String: DPPStudioPreviewSection.CandidateState]

    init() {
        let descriptors: [DPPSelectorCandidateCore.ElementDescriptor] = [
            .init(tag: "textarea",
                  attrs: ["data-testid": "reply-editor", "id": "reply-input",
                          "name": "comment", "aria-label": "Reply text"],
                  visible: true, valueEmpty: true, tagOrder: 0),
            .init(tag: "input",
                  attrs: ["role": "searchbox", "type": "search"],
                  visible: true, valueEmpty: true, tagOrder: 1),
            .init(tag: "button", attrs: ["type": "submit"],
                  visible: true, valueEmpty: true, tagOrder: 2),
        ]
        let suggestions = DPPSelectorCandidateCore.generate(descriptors: descriptors)
        let refs: [(String, DPPStudioValidationCore.TargetRole, String,
                    Int, Int, DPPStudioValidationCore.Rect?, String?)] = [
            ("views.reply.fields.editor", .field, ".reply-box", 0, 0, nil, nil),
            ("views.list.item", .viewItem, ".card", 3, 3,
             .init(x: 12, y: 40, width: 300, height: 120), nil),
            ("signals.bad", .signal, "[[bad", 0, 0, nil, "invalid-selector"),
            ("signals.ready", .signal, ".ready", 1, 0, nil, nil),
        ]
        var targets: [DPPStudioValidationCore.TargetResult] = []
        for item in refs {
            let ref = DPPStudioValidationCore.SelectorRef(
                path: item.0, role: item.1, selector: item.2)
            targets.append(DPPStudioValidationCore.targetResult(
                ref: ref, count: item.3, visibleCount: item.4,
                rect: item.5, error: item.6))
        }
        result = DPPStudioPreviewService.PreviewResult(
            urlHost: "compose.example", hostMatched: true, pathMatched: true,
            pageState: "ready", protocolValid: false, targets: targets, truncated: false)
        candidateStates = [
            "views.reply.fields.editor": DPPStudioPreviewSection.CandidateState(
                suggestions: suggestions, reason: nil, message: nil,
                busy: false, loaded: true),
            "views.list.item": DPPStudioPreviewSection.CandidateState(
                suggestions: [], reason: "no-stable-candidates", message: nil,
                busy: false, loaded: true),
        ]
    }

    var body: some View {
        SettingsContainer {
            VStack(alignment: .leading, spacing: 12) {
                DPPStudioDiagnosticsView(
                    diagnostics: [
                        .init(severity: .error, code: "field-selector-empty",
                              path: "views.reply.fields.editor",
                              message: "Field selector is empty."),
                    ],
                    actionPlans: [])
                DPPStudioPreviewSection(
                    result: result, busy: false, message: nil, pickedSelector: nil,
                    candidateStates: candidateStates, actions: .init())
            }
            .padding(14)
        }
        .frame(width: 720, height: 520)
        .accessibilityIdentifier("dppselectorcandidates.fixture")
    }
}
