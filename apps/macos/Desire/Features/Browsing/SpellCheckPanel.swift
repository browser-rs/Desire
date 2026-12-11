import Foundation
import SwiftUI

extension Notification.Name {
    static let desireCheckSpelling = Notification.Name("desire.checkSpelling")
}

/// 手动拼写检查结果（v0.9.15 ①-2）：只检查当前输入框文本，不做实时下划线。
struct SpellCheckRequest: Identifiable {
    let id = UUID()
    let text: String
    /// 页面里 input/textarea 的索引；nil = 不支持回写（只展示）。
    let fieldIndex: Int?
    /// 应用替换：range 相对 text。
    let apply: (NSRange, String) -> Void
}

struct SpellCheckPanel: View {
    let request: SpellCheckRequest
    @Environment(\.dismiss) private var dismiss
    @State private var findings: [SpellCheckCore.Misspelling] = []
    @State private var checked = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(String(localized: "Check Spelling"))
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
                Button(String(localized: "Close")) { dismiss() }
                    .controlSize(.small)
            }
            if !checked {
                ProgressView().controlSize(.small)
            } else if findings.isEmpty {
                Text(String(localized: "No misspellings found."))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(findings, id: \.range.location) { finding in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(finding.word)
                                        .font(.system(size: 12, weight: .medium))
                                    if finding.occurrences > 1 {
                                        Text("×\(finding.occurrences)")
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                if finding.suggestions.isEmpty {
                                    Text(String(localized: "No suggestions"))
                                        .font(.system(size: 10))
                                        .foregroundStyle(.tertiary)
                                } else {
                                    HStack(spacing: 6) {
                                        ForEach(finding.suggestions, id: \.self) { suggestion in
                                            Button(suggestion) {
                                                guard request.fieldIndex != nil else { return }
                                                request.apply(finding.range, suggestion)
                                                findings.removeAll {
                                                    $0.range.location == finding.range.location
                                                }
                                            }
                                            .controlSize(.small)
                                            .buttonStyle(.bordered)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            if request.fieldIndex == nil {
                Text(String(localized: "Focus an input field or text area, then run Check Spelling again."))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(width: 520, height: 420)
        .task {
            findings = await MainActor.run {
                SpellCheckService.check(request.text)
            }
            checked = true
        }
    }
}
