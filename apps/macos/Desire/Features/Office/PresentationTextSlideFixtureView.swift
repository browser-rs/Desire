import SwiftUI

/// 离屏快照夹具（`pptxtextslide`）：插入纯文字页表单（O-20）。
struct PresentationTextSlideFixtureView: View {
    var body: some View {
        DesireSheetScaffold(
            icon: "text.badge.plus",
            title: String(localized: "Insert Text Slide"),
            subtitle: "roadmap.pptx",
            width: 540,
            height: 520,
            actions: {},
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(String(localized: "Title"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            TextField("", text: .constant("Q4 Roadmap"))
                                .textFieldStyle(.roundedBorder)
                            Divider().opacity(0.5)
                            Text(String(localized: "Body (one bullet per line)"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            Text(verbatim: "Ship automation packs\nVerify export packs\nPolish Slide UI")
                                .font(.system(size: 12))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                                .background(RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.5)))
                        }
                    }
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 7) {
                            Text(String(localized: "Position"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            Picker("", selection: .constant(0)) {
                                Text(String(localized: "At end of deck")).tag(0)
                                Text(String(localized: "After slide")).tag(1)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }
                    }
                    DesireSheetNotice(kind: .info,
                                      message: String(localized: "Creates a new .pptx copy; the source deck is never modified."))
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) {}
                        .keyboardShortcut(.cancelAction)
                    Button(String(localized: "Save As…")) {}
                        .buttonStyle(.borderedProminent)
                }
            })
        .accessibilityIdentifier("pptxtextslide.fixture")
    }
}
