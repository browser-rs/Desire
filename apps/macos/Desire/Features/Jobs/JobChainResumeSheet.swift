import SwiftUI

/// 续跑确认（v0.9.21 ④-1）：显示要继续的那一步的参数、可以改；写明"这一步可能已经
/// 写了一部分结果；已成功的步骤不会重跑"。确认后把这一步改后的全部参数交回
/// （取消 = nil）——怎么续、改了哪些键由面板与 `JobChainRunner` 决定。
struct JobChainResumeSheet: View {
    let chain: JobChainRunner.Snapshot
    let onDone: ([String: String]?) -> Void

    @State private var drafts: [String: String]

    init(chain: JobChainRunner.Snapshot, onDone: @escaping ([String: String]?) -> Void) {
        self.chain = chain
        self.onDone = onDone
        // 续跑点那一步的参数。取不到（不该发生）就空表——面板那边会照实拒绝。
        let index = (chain.resumeFrom ?? 1) - 1
        _drafts = State(initialValue: chain.run.steps.indices.contains(index)
            ? chain.run.steps[index].params : [:])
    }

    private var stepNumber: Int { chain.resumeFrom ?? 1 }

    /// 参数行区的高度：一行一参，最多摆六行再滚——sheet 贴着内容，不留一大块空白。
    private var rowsHeight: CGFloat { min(CGFloat(drafts.count), 6) * 30 + 4 }

    var body: some View {
        DesireSheetScaffold(
            icon: "arrow.clockwise.circle",
            title: String(localized: "Continue “\(chain.run.name)” · step \(stepNumber)"),
            titleIdentifier: "jobs.chain.sheet.title",
            width: 500,
            height: 380,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if let reason = chain.run.stopReason {
                        Text(reason)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(String(localized: "This step may have left partial results behind. Finished steps are not re-run."))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    DesireSectionCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(drafts.keys.sorted(), id: \.self) { key in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(key)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 120, alignment: .leading)
                                    TextField(String(localized: "Value"), text: binding(for: key))
                                        .textFieldStyle(.roundedBorder)
                                        .controlSize(.small)
                                        .font(.system(size: 11))
                                        .accessibilityLabel(key)
                                        .accessibilityIdentifier("jobs.chain.sheet.param.\(key)")
                                }
                            }
                        }
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) {
                        onDone(nil)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("jobs.chain.sheet.cancel")
                    Button(String(localized: "Continue")) {
                        onDone(drafts)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("jobs.chain.sheet.continue")
                }
            }
        )
    }

    private func binding(for key: String) -> Binding<String> {
        Binding(get: { drafts[key] ?? "" }, set: { drafts[key] = $0 })
    }
}
