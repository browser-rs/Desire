import AppKit
import SwiftUI

/// 密码生成器面板：实时预览 + 长度滑块 + 符号开关 + 复制。
struct PasswordGeneratorSheet: View {
    @Binding var generatedPassword: String
    @Binding var generatorLength: Int
    @Binding var generatorSymbols: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent: Color

    var body: some View {
        DesireSheetScaffold(
            icon: "wand.and.stars",
            title: String(localized: "Password Generator"),
            accent: appAccent,
            width: 440,
            height: 356,
            actions: {},
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    previewCard
                    controlsCard
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Button(String(localized: "Copy")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(generatedPassword, forType: .string)
                    }
                    .buttonStyle(.bordered)
                    Button(String(localized: "Regenerate")) { regenerate() }
                        .buttonStyle(.bordered)
                    Spacer(minLength: 8)
                    Button(String(localized: "Done")) { dismiss() }
                        .buttonStyle(.borderedProminent)
                        .tint(appAccent)
                        .keyboardShortcut(.defaultAction)
                }
            })
        .accessibilityIdentifier("password.generator.sheet")
    }

    private var previewCard: some View {
        DesireSectionCard {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "key.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(appAccent)
                    Text(String(localized: "Password"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: "lock.shield")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
                Text(generatedPassword)
                    .font(.system(size: 16, weight: .medium, design: .monospaced))
                    .textSelection(.enabled)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
            }
        }
    }

    private var controlsCard: some View {
        DesireSectionCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Text("Length: \(generatorLength)")
                        .font(.system(size: 11.5, weight: .medium))
                        .frame(width: 92, alignment: .leading)
                    Slider(value: Binding(
                        get: { Double(generatorLength) },
                        set: { newValue in
                            generatorLength = Int(newValue)
                            regenerate()
                        }
                    ), in: 8...64)
                    Text("\(generatorLength)")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(appAccent)
                        .frame(width: 28, alignment: .trailing)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(appAccent.opacity(0.1)))
                }
                Divider().opacity(0.5)
                Toggle(String(localized: "Include symbols"), isOn: Binding(
                    get: { generatorSymbols },
                    set: { newValue in
                        generatorSymbols = newValue
                        regenerate()
                    }
                ))
                .font(.system(size: 12))
            }
        }
    }

    private func regenerate() {
        generatedPassword = PasswordStore.generatePassword(
            length: generatorLength, includeSymbols: generatorSymbols)
    }
}
