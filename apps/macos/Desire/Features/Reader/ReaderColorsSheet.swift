import AppKit
import SwiftUI

/// 阅读器自定义配色面板（v0.9.27 ①-1）：背景/正文/强调色三色选择 + HEX 输入、
/// 对比度警告、预览色块、恢复默认、应用即保存。
struct ReaderColorsSheet: View {
    @Binding var settings: ReaderSettings
    @Environment(\.dismiss) private var dismiss

    @State private var backgroundHex: String
    @State private var textHex: String
    @State private var accentHex: String
    @State private var errorText: String?

    init(settings: Binding<ReaderSettings>) {
        _settings = settings
        let palette = settings.wrappedValue.customPalette
        _backgroundHex = State(initialValue: palette.background)
        _textHex = State(initialValue: palette.text)
        _accentHex = State(initialValue: palette.accent)
    }

    private var parsedPalette: ReaderThemeCore.Palette? {
        guard let background = ReaderThemeCore.normalizeHex(backgroundHex),
              let text = ReaderThemeCore.normalizeHex(textHex),
              let accent = ReaderThemeCore.normalizeHex(accentHex) else { return nil }
        return ReaderThemeCore.Palette(background: background, text: text, accent: accent)
    }

    private var previewPalette: ReaderThemeCore.Palette {
        ReaderThemeCore.sanitized(ReaderThemeCore.Palette(
            background: backgroundHex, text: textHex, accent: accentHex))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "paintpalette")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(String(localized: "Custom reader colors"))
                    .font(.headline)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("reader.colors.close")
            }
            .padding(14)
            Divider()

            VStack(alignment: .leading, spacing: 12) {
                colorRow(String(localized: "Background"), hex: $backgroundHex,
                         id: "background", fallback: ReaderThemeCore.defaultPalette.background)
                colorRow(String(localized: "Text"), hex: $textHex,
                         id: "text", fallback: ReaderThemeCore.defaultPalette.text)
                colorRow(String(localized: "Accent"), hex: $accentHex,
                         id: "accent", fallback: ReaderThemeCore.defaultPalette.accent)

                if let warning = ReaderThemeCore.warning(palette: previewPalette) {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.orange)
                        Text(warning)
                            .font(.caption)
                            .foregroundStyle(.orange)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.orange.opacity(0.10)))
                    .accessibilityIdentifier("reader.colors.contrastWarning")
                }
                if let errorText {
                    Text(errorText)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("reader.colors.error")
                }

                preview
            }
            .padding(14)

            Divider()
            HStack(spacing: 8) {
                Button(String(localized: "Reset to defaults")) {
                    let defaults = ReaderThemeCore.defaultPalette
                    backgroundHex = defaults.background
                    textHex = defaults.text
                    accentHex = defaults.accent
                    errorText = nil
                }
                .accessibilityIdentifier("reader.colors.reset")
                Spacer(minLength: 0)
                Button(String(localized: "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(String(localized: "Apply")) { apply() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("reader.colors.apply")
            }
            .padding(12)
        }
        .frame(minWidth: 420, minHeight: 360)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("reader.colors.sheet")
    }

    private func colorRow(_ label: String, hex: Binding<String>, id: String,
                          fallback: String) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 72, alignment: .leading)
            ColorPicker(label, selection: colorBinding(hex, fallback: fallback),
                         supportsOpacity: false)
                .labelsHidden()
                .accessibilityIdentifier("reader.colors.\(id)Picker")
            TextField("#RRGGBB", text: hex)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
                .frame(width: 110)
                .accessibilityIdentifier("reader.colors.\(id)")
                .onChange(of: hex.wrappedValue) { _, _ in
                    errorText = nil
                }
            if let normalized = ReaderThemeCore.normalizeHex(hex.wrappedValue) {
                Text(normalized)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
        }
    }

    private var preview: some View {
        let palette = previewPalette
        let css = ReaderThemeCore.css(theme: "custom", palette: palette)
        let codeBackground = ReaderThemeCore.mix(palette.background, palette.text, ratio: 0.08)
        let quoteColor = ReaderThemeCore.mix(palette.background, palette.text, ratio: 0.65)
        return VStack(alignment: .leading, spacing: 6) {
            Text(String(localized: "Preview"))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 5) {
                Text(String(localized: "Sample text in the reader"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(hexColor(palette.text))
                Text(String(localized: "Body copy shows how text and background pair on long reads."))
                    .font(.system(size: 11))
                    .foregroundStyle(hexColor(palette.text))
                Text(String(localized: "Sample link"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(hexColor(palette.accent))
                Text("code sample")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(hexColor(palette.text))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 3).fill(hexColor(codeBackground)))
                Text(String(localized: "Quoted passage"))
                    .font(.system(size: 11))
                    .foregroundStyle(hexColor(quoteColor))
                    .padding(.leading, 8)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(hexColor(palette.accent)).frame(width: 3)
                    }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(hexColor(palette.background)))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.12), lineWidth: 0.5))
            .help(Text(verbatim: css))
        }
    }

    private func colorBinding(_ hex: Binding<String>, fallback: String) -> Binding<Color> {
        Binding(
            get: { hexColor(ReaderThemeCore.normalizeHex(hex.wrappedValue) ?? fallback) },
            set: { newColor in
                if let converted = Self.hexString(from: newColor) {
                    hex.wrappedValue = converted
                    errorText = nil
                }
            })
    }

    private func hexColor(_ hex: String) -> Color {
        guard let normalized = ReaderThemeCore.normalizeHex(hex) else {
            return Color(nsColor: .textColor)
        }
        let digits = Array(normalized.dropFirst())
        func byte(_ index: Int) -> Double {
            (Double(Int(String(digits[index...index + 1]), radix: 16) ?? 0)) / 255.0
        }
        return Color(.sRGB, red: byte(0), green: byte(2), blue: byte(4), opacity: 1)
    }

    private static func hexString(from color: Color) -> String? {
        guard let converted = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        let r = Int((converted.redComponent * 255).rounded())
        let g = Int((converted.greenComponent * 255).rounded())
        let b = Int((converted.blueComponent * 255).rounded())
        return String(format: "#%02X%02X%02X",
                      min(255, max(0, r)), min(255, max(0, g)), min(255, max(0, b)))
    }

    private func apply() {
        guard let palette = parsedPalette else {
            errorText = String(localized: "Invalid color value (use #RGB or #RRGGBB)")
            return
        }
        settings.customBackground = palette.background
        settings.customText = palette.text
        settings.customAccent = palette.accent
        settings.theme = .custom
        settings.save()
        errorText = nil
        dismiss()
    }
}
