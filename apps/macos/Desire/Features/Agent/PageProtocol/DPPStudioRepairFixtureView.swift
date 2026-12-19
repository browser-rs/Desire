import SwiftUI

/// 离屏快照夹具（`dppstudiorepair`）：固定诊断 + 修复建议（autoFix / manual）在 init 备好，
/// 不访问页面/Store/网络（v0.9.43 F-14）。
struct DPPStudioRepairFixtureView: View {
    private let diagnostics: [DPPStudioValidationCore.Diagnostic]
    private let suggestions: [DPPStudioRepairCore.Suggestion]

    init() {
        let diagnostics: [DPPStudioValidationCore.Diagnostic] = [
            .init(severity: .error, code: "path-prefix-invalid",
                  path: "adapter.pathPrefixes[0]",
                  message: "Path prefix must start with /: compose"),
            .init(severity: .error, code: "field-selector-empty",
                  path: "views.list.fields.title", message: "Field selector is empty."),
        ]
        self.diagnostics = diagnostics
        let draft = DPPStudioRepairCore.DraftInput(
            name: " demo ", hosts: ["example.com"], pathPrefixes: ["compose"])
        suggestions = DPPStudioRepairCore.suggestions(
            report: DPPStudioValidationCore.Report(diagnostics: diagnostics, actionPlans: []),
            draft: draft)
    }

    var body: some View {
        SettingsContainer {
            VStack(alignment: .leading, spacing: 12) {
                DPPStudioDiagnosticsView(
                    diagnostics: diagnostics, actionPlans: [], suggestions: suggestions)
            }
            .padding(14)
        }
        .frame(width: 660, height: 480)
    }
}
