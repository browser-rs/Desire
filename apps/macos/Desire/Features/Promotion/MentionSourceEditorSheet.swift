import SwiftUI

/// 自定义提及雷达来源（v0.8.2）：搜索/社区入口 URL，用 `{query}` 占位。
struct MentionSourceEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = PromotionStore.shared

    @State private var name = ""
    @State private var platform = ""
    @State private var searchURL = ""

    var body: some View {
        DesireSheetScaffold(
            icon: "dot.radiowaves.left.and.right",
            title: String(localized: "Add Mention Source"),
            subtitle: String(localized: "Use {query} where the keyword goes. Without it, ?q= is appended."),
            width: 460,
            height: 340,
            actions: { EmptyView() },
            content: {
                DesireSectionCard(padding: 12) {
                    VStack(alignment: .leading, spacing: 9) {
                        LabeledContent(String(localized: "Name")) {
                            TextField(String(localized: "Name"), text: $name)
                                .textFieldStyle(.roundedBorder)
                        }
                        LabeledContent(String(localized: "Platform")) {
                            TextField(String(localized: "Platform"), text: $platform)
                                .textFieldStyle(.roundedBorder)
                        }
                        LabeledContent(String(localized: "Search URL")) {
                            TextField("https://example.com/search?q={query}", text: $searchURL)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                        }
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(String(localized: "Add")) {
                        if store.addMentionSource(name: name,
                                                  platform: platform,
                                                  searchURL: searchURL) != nil {
                            dismiss()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty
                              || searchURL.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        )
    }
}
