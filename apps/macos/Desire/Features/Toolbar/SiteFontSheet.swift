import SwiftUI

/// 站点字体设置弹层（工具栏「Page Font…」）：最小字号 + 纯文本缩放 + 字体族。
/// 每改一项**立即重注入**（onReapply 回调）——用户当场看到页面变化，
/// 不用刷新。"跟随默认"档 = 删除站点覆盖（nil），回全局设置值。
struct SiteFontSheet: View {
    let host: String
    @ObservedObject var store: SiteSettingsStore
    let onReapply: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent: Color

    var body: some View {
        DesireSheetScaffold(
            icon: "textformat.size",
            title: String(localized: "Site Font"),
            subtitle: host,
            accent: appAccent,
            width: 400,
            height: 360,
            actions: {},
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 10) {
                            pickerRow(String(localized: "Minimum Font Size")) {
                                Picker("Minimum Font Size", selection: minSelection) {
                                    Text(followDefaultLabel).tag(Optional<Int>.none)
                                    ForEach(SiteFont.sizeChoices, id: \.self) { size in
                                        Text(size == 0 ? String(localized: "Off") : "\(size) px")
                                            .tag(Optional(size))
                                    }
                                }
                                .labelsHidden()
                                .frame(maxWidth: 200)
                            }
                            Divider().opacity(0.5)
                            pickerRow(String(localized: "Text Scale")) {
                                Picker("Text Scale", selection: scaleSelection) {
                                    Text(followScaleLabel).tag(Optional<Int>.none)
                                    ForEach(SiteFont.textScaleChoices, id: \.self) { scale in
                                        Text("\(scale)%")
                                            .tag(Optional(scale))
                                    }
                                }
                                .labelsHidden()
                                .frame(maxWidth: 200)
                                .accessibilityIdentifier("sitefont.scale")
                            }
                            Divider().opacity(0.5)
                            pickerRow(String(localized: "Font Family")) {
                                Picker("Font Family", selection: familySelection) {
                                    Text(String(localized: "Follow Default")).tag(Optional<String>.none)
                                    ForEach(SiteFont.familyChoices, id: \.self) { family in
                                        Text(family.isEmpty ? String(localized: "Off") : family)
                                            .tag(Optional(family))
                                    }
                                }
                                .labelsHidden()
                                .frame(maxWidth: 200)
                            }
                        }
                    }
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .padding(.top, 1)
                        Text(String(localized: "Minimum size raises text smaller than the limit. Text scale changes text size only and leaves images and layout widths unchanged. Font family only affects pages that do not set their own fonts."))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 2)
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Button(String(localized: "Done")) { dismiss() }
                        .buttonStyle(.borderedProminent)
                        .tint(appAccent)
                        .keyboardShortcut(.defaultAction)
                }
            })
        .accessibilityIdentifier("sitefont.sheet")
    }

    private func pickerRow<Content: View>(_ title: String,
                                          @ViewBuilder control: () -> Content) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
            Spacer(minLength: 8)
            control()
        }
    }

    /// "跟随默认"标签带上生效值（开着默认时用户能看到它会回到哪一档）。
    private var followDefaultLabel: String {
        let base = String(localized: "Follow Default")
        let global = store.defaultFont.minFontSize
        return global > 0 ? "\(base) · \(global) px" : base
    }

    /// "跟随默认"标签带上生效值（当前全局缩放百分比）。
    private var followScaleLabel: String {
        let base = String(localized: "Follow Default")
        let global = store.defaultFont.textScale
        return "\(base) · \(global)%"
    }

    private var scaleSelection: Binding<Int?> {
        Binding(
            get: { store.fontOverride(for: host).scale },
            set: { value in
                store.setTextScale(value, for: host)
                onReapply()
            }
        )
    }

    private var minSelection: Binding<Int?> {
        Binding(
            get: { store.fontOverride(for: host).min },
            set: { value in
                store.setMinFontSize(value, for: host)
                onReapply()
            }
        )
    }

    private var familySelection: Binding<String?> {
        Binding(
            get: { store.fontOverride(for: host).family },
            set: { value in
                store.setFontFamily(value, for: host)
                onReapply()
            }
        )
    }
}
