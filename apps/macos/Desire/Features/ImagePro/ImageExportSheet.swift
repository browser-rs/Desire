import AppKit
import CoreGraphics
import SwiftUI
import UniformTypeIdentifiers

/// 单图导出 Sheet（v0.9.47 I-18 / U-01）：左侧导出设置 + 右侧水印与预览。
struct ImageExportSheet: View {
    @ObservedObject private var presetStore = ImageExportPresetStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var showSavePreset = false
    @State private var presetName = ""

    @Binding var format: String
    @Binding var quality: Double
    @Binding var scale: Double
    @Binding var profile: String
    @Binding var depth: Int
    @Binding var dpi: Double
    @Binding var sharpen: Double
    @Binding var watermarkEnabled: Bool
    @Binding var watermark: ImageWatermarkParams
    let previewSource: CGImage?
    let onExport: (String) -> Void

    private var isWatermarkUnsupported: Bool {
        let lower = format.lowercased()
        return lower == "psd" || lower == "ora"
    }

    private var watermarkIssue: String? {
        guard watermarkEnabled else { return nil }
        if isWatermarkUnsupported {
            return String(localized: "Watermark is not available for PSD/OpenRaster exports.")
        }
        return ImageWatermarkValidation.error(watermark)
    }

    private var exportBlocked: Bool { watermarkIssue != nil }

    private var previewImage: NSImage? {
        guard let previewSource else { return nil }
        let rendered = watermarkEnabled
            ? (ImageWatermarkRenderer.render(previewSource, params: watermark) ?? previewSource)
            : previewSource
        return NSImage(cgImage: rendered,
                       size: NSSize(width: rendered.width, height: rendered.height))
    }

    private var watermarkColor: Binding<Color> {
        Binding(get: { Color(hex: watermark.colorHex) }, set: { newColor in
            let converted = (NSColor(newColor).usingColorSpace(.sRGB)) ?? .white
            watermark.colorHex = String(
                format: "#%02X%02X%02X",
                Int(round(converted.redComponent * 255)),
                Int(round(converted.greenComponent * 255)),
                Int(round(converted.blueComponent * 255)))
        })
    }

    private func chooseWatermarkImage() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.png, .jpeg, .tiff]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        watermark.imagePath = url.path
    }

    private func apply(_ preset: ImageExportPreset) {
        format = preset.format
        quality = preset.quality
        scale = preset.scale
        profile = preset.profile
        depth = preset.bitDepth
        dpi = preset.dpi
        sharpen = preset.outputSharpen
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "square.and.arrow.up",
            title: String(localized: "Export Image"),
            subtitle: format.uppercased(),
            width: 760,
            height: 580,
            actions: {},
            content: {
                HStack(alignment: .top, spacing: 14) {
                    exportSettingsCard
                        .frame(width: 332, alignment: .topLeading)
                    watermarkCard
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button(String(localized: "Export…")) {
                        dismiss()
                        onExport(format)
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(exportBlocked)
                    .accessibilityIdentifier("image.export.submit")
                }
            })
        .accessibilityIdentifier("image.export.sheet")
        .sheet(isPresented: $showSavePreset) {
            VStack(spacing: 10) {
                Text(String(localized: "Save Preset"))
                    .font(.system(size: 12, weight: .semibold))
                TextField(String(localized: "Preset name"), text: $presetName)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
                HStack {
                    Button(String(localized: "Cancel")) { showSavePreset = false }
                    Button(String(localized: "Save")) {
                        _ = presetStore.save(ImageExportPreset(
                            name: presetName, format: format, quality: quality,
                            scale: scale, profile: profile, bitDepth: depth,
                            dpi: dpi, outputSharpen: sharpen))
                        showSavePreset = false
                    }
                    .disabled(presetName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding(16)
        }
    }

    private var exportSettingsCard: some View {
        DesireSectionCard {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    Text(String(localized: "Export Settings"))
                        .font(.system(size: 11.5, weight: .semibold))
                    Spacer()
                    Menu {
                        ForEach(presetStore.presets) { preset in
                            Button(preset.name) { apply(preset) }
                        }
                        Divider()
                        Button(String(localized: "Save Current as Preset…")) {
                            presetName = ""
                            showSavePreset = true
                        }
                    } label: {
                        Label(String(localized: "Presets"), systemImage: "slider.horizontal.3")
                            .font(.system(size: 10.5))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .accessibilityIdentifier("image.export.presets")
                }
                Picker("", selection: $format) {
                    Text("PNG").tag("png")
                    Text("JPEG").tag("jpg")
                    Text("WebP").tag("webp")
                    Text("HEIF").tag("heic")
                    Text("TIFF").tag("tiff")
                    Text("PSD").tag("psd")
                    Text("ORA").tag("ora")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityIdentifier("image.export.format")
                if format == "psd" {
                    Text(String(localized: "PSD: 8-bit RGB, layer groups/masks, names/visibility/opacity preserved; text and shapes are rasterized; adjustment layers are skipped."))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if format == "ora" {
                    Text(String(localized: "OpenRaster: layered PNG stack (stack.xml); adjustment layers are skipped and unsupported blend modes fall back to normal."))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if format == "jpg" || format == "webp" || format == "heic" {
                    HStack {
                        Text(String(localized: "Quality"))
                            .font(.system(size: 10.5)).foregroundStyle(.secondary)
                        Slider(value: $quality, in: 0.3...1)
                        Text(verbatim: "\(Int(quality * 100))%")
                            .font(.system(size: 9.5, design: .monospaced))
                            .frame(width: 34, alignment: .trailing)
                    }
                }
                HStack {
                    Text(String(localized: "Scale"))
                        .font(.system(size: 10.5)).foregroundStyle(.secondary)
                    Slider(value: $scale, in: 0.1...3)
                    Text(verbatim: String(format: "%.0f%%", scale * 100))
                        .font(.system(size: 9.5, design: .monospaced))
                        .frame(width: 44, alignment: .trailing)
                }
                HStack {
                    Text(String(localized: "Output Sharpen"))
                        .font(.system(size: 10.5)).foregroundStyle(.secondary)
                    Slider(value: $sharpen, in: 0...1)
                    Text(verbatim: String(format: "%.0f%%", sharpen * 100))
                        .font(.system(size: 9.5, design: .monospaced))
                        .frame(width: 34, alignment: .trailing)
                }
                HStack(spacing: 6) {
                    Text(String(localized: "Color Profile"))
                        .font(.system(size: 10.5)).foregroundStyle(.secondary)
                    Spacer()
                    Picker("", selection: $profile) {
                        Text(String(localized: "Preserve")).tag("preserve")
                        Text(verbatim: "sRGB").tag("srgb")
                        Text(verbatim: "Display P3").tag("p3")
                        Text(verbatim: "Adobe RGB").tag("adobe")
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 140)
                }
                HStack(spacing: 6) {
                    Text(String(localized: "Bit Depth"))
                        .font(.system(size: 10.5)).foregroundStyle(.secondary)
                    Spacer()
                    Picker("", selection: $depth) {
                        Text(String(localized: "Auto")).tag(0)
                        Text(verbatim: "8-bit").tag(8)
                        Text(verbatim: "16-bit").tag(16)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 140)
                    .disabled(!ImageSaveOptions.supportsDeepColor(format))
                }
                HStack(spacing: 6) {
                    Text(verbatim: "DPI")
                        .font(.system(size: 10.5)).foregroundStyle(.secondary)
                    TextField("", value: $dpi, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 70)
                    if dpi <= 0 {
                        Text(String(localized: "Auto"))
                            .font(.system(size: 9.5)).foregroundStyle(.tertiary)
                    }
                    Spacer()
                }
                Text(String(localized: "Watermark settings are not saved in export presets."))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var watermarkCard: some View {
        DesireSectionCard {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text(String(localized: "Preview & Watermark"))
                        .font(.system(size: 11.5, weight: .semibold))
                    Spacer()
                    Toggle(String(localized: "Watermark"), isOn: $watermarkEnabled)
                        .font(.system(size: 11, weight: .medium))
                        .accessibilityIdentifier("image.watermark.enabled")
                }
                if let previewImage {
                    Image(nsImage: previewImage)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 166)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color(nsColor: .controlBackgroundColor)))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .accessibilityIdentifier("image.watermark.preview")
                } else {
                    DesireSheetEmptyState(
                        symbol: "photo",
                        title: String(localized: "No preview"),
                        message: String(localized: "Open an image to preview the export."))
                }
                if watermarkEnabled {
                    Picker("", selection: $watermark.kind) {
                        Text(String(localized: "Text")).tag(ImageWatermarkParams.Kind.text)
                        Text(String(localized: "Image")).tag(ImageWatermarkParams.Kind.image)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    if watermark.kind == .text {
                        TextField("", text: $watermark.text,
                                  prompt: Text(String(localized: "Watermark text")))
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5))
                            .accessibilityIdentifier("image.watermark.text")
                    } else {
                        HStack(spacing: 6) {
                            TextField("", text: $watermark.imagePath,
                                      prompt: Text(String(localized: "Image path")))
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 10.5))
                            Button(String(localized: "Choose…")) { chooseWatermarkImage() }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                    }
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(String(localized: "Position"))
                                .font(.system(size: 10.5)).foregroundStyle(.secondary)
                            LazyVGrid(columns: Array(repeating: GridItem(.fixed(22), spacing: 3), count: 3),
                                      spacing: 3) {
                                ForEach(Array(0..<9), id: \.self) { position in
                                    Button {
                                        watermark.position = position
                                    } label: {
                                        Image(systemName: watermark.position == position
                                              ? "largecircle.fill.circle" : "circle")
                                            .font(.system(size: 11))
                                    }
                                    .buttonStyle(.plain)
                                    .help(Text(verbatim: "\(position)"))
                                    .accessibilityIdentifier("image.watermark.position.\(position)")
                                }
                            }
                        }
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 5) {
                                Text(String(localized: "Opacity"))
                                    .font(.system(size: 10.5)).foregroundStyle(.secondary)
                                Slider(value: $watermark.opacity, in: 0.05...1)
                                Text(verbatim: "\(Int(watermark.opacity * 100))%")
                                    .font(.system(size: 9.5, design: .monospaced)).frame(width: 32)
                            }
                            HStack(spacing: 5) {
                                Text(String(localized: "Scale"))
                                    .font(.system(size: 10.5)).foregroundStyle(.secondary)
                                Slider(value: $watermark.scale, in: 0.02...0.15)
                            }
                            HStack(spacing: 5) {
                                Text(String(localized: "Rotation"))
                                    .font(.system(size: 10.5)).foregroundStyle(.secondary)
                                Slider(value: $watermark.rotation, in: -180...180)
                                Text(verbatim: "\(Int(watermark.rotation))°")
                                    .font(.system(size: 9.5, design: .monospaced)).frame(width: 36)
                            }
                        }
                    }
                    HStack(spacing: 8) {
                        Toggle(String(localized: "Tile"), isOn: $watermark.tile)
                            .font(.system(size: 10.5))
                            .toggleStyle(.checkbox)
                        if watermark.tile {
                            Text(String(localized: "Spacing"))
                                .font(.system(size: 10.5)).foregroundStyle(.secondary)
                            Slider(value: $watermark.tileSpacing, in: 0.1...0.5)
                        }
                        Spacer()
                        ColorPicker(String(localized: "Color"), selection: watermarkColor)
                            .labelsHidden()
                            .accessibilityIdentifier("image.watermark.color")
                    }
                }
                if let watermarkIssue {
                    DesireSheetNotice(kind: .warning, message: watermarkIssue)
                        .accessibilityIdentifier("image.watermark.issue")
                }
            }
        }
    }
}
