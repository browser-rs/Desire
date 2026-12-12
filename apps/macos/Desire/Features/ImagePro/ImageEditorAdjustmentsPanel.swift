import SwiftUI

/// 调整面板（v0.8.46 重写）：调节参数 + 滤镜预设，作用于**当前图层**，
/// 有选区时只作用选区（羽化/反选生效）。
struct ImageEditorAdjustmentsPanel: View {
    @ObservedObject private var session: ImageEditorSession
    @ObservedObject private var document: ImageEditorDocument

    @State private var params = ImageAdjustParams()
    @State private var filter: ImageFilterPreset = .none
    /// 渐变映射（v0.8.54 批 6）：暗部/亮部颜色（两个 stop）。
    @State private var gmShadow: Color = Color(red: 0.12, green: 0.07, blue: 0.25)
    @State private var gmHighlight: Color = Color(red: 1.0, green: 0.92, blue: 0.75)
    @State private var gmEnabled = false
    /// 曲线编辑器的直方图背景（onAppear 从活动图层位图计算）。
    @State private var histogram: (r: [Int], g: [Int], b: [Int])?
    /// HSL 分色当前编辑的色域（v0.8.85 批 1 件 2）。
    @State private var selectedBand: ImageColorGrading.BandRange = .red

    init(session: ImageEditorSession) {
        _session = ObservedObject(wrappedValue: session)
        _document = ObservedObject(wrappedValue: session.document)
    }

    @ObservedObject private var presetStore = ImageAdjustPresetStore.shared
    @State private var showSavePreset = false
    @State private var presetName = ""

    var body: some View {
        VStack(spacing: 0) {
            presetBar
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    header(String(localized: "Lighting"))
                    slider(String(localized: "Brightness"), \.brightness, -0.3...0.3, format: "%.2f")
                    slider(String(localized: "Contrast"), \.contrast, 0.5...1.8, format: "%.2f")
                    slider(String(localized: "Exposure"), \.exposure, -2...2, format: "%.1f")
                    slider(String(localized: "Temperature"), \.temperature, -100...100, format: "%.0f")
                    slider(String(localized: "Tint"), \.tint, -100...100, format: "%.0f")

                    Divider().padding(.vertical, 2)
                    header(String(localized: "Color"))
                    slider(String(localized: "Saturation"), \.saturation, 0...2, format: "%.2f")
                    slider(String(localized: "Vibrance"), \.vibrance, -1...1, format: "%.2f")
                    slider(String(localized: "Highlights"), \.highlights, -1...1, format: "%.2f")
                    slider(String(localized: "Shadows"), \.shadows, -1...1, format: "%.2f")

                    Divider().padding(.vertical, 2)
                    header(String(localized: "Color Balance"))
                    slider(String(localized: "Red Balance"), \.redBalance, -0.3...0.3, format: "%.2f")
                    slider(String(localized: "Green Balance"), \.greenBalance, -0.3...0.3, format: "%.2f")
                    slider(String(localized: "Blue Balance"), \.blueBalance, -0.3...0.3, format: "%.2f")

                    Divider().padding(.vertical, 2)
                    header(String(localized: "Detail"))
                    slider(String(localized: "Sharpen"), \.sharpen, 0...2, format: "%.2f")
                    slider(String(localized: "Clarity"), \.clarity, 0...1, format: "%.2f")
                    slider(String(localized: "Vignette"), \.vignette, 0...1, format: "%.2f")

                    Divider().padding(.vertical, 2)
                    header(String(localized: "Curves"))
                    ImageEditorCurvesView(params: $params, histogram: histogram)
                        .padding(.horizontal, 2)

                    Divider().padding(.vertical, 2)
                    header(String(localized: "Levels"))
                    slider(String(localized: "Black Point"), \.blackPoint, 0...0.4, format: "%.2f")
                    slider(String(localized: "Gamma"), \.gamma, 0.2...5, format: "%.2f")
                    slider(String(localized: "White Point"), \.whitePoint, 0.6...1, format: "%.2f")

                    slider(String(localized: "Out Black"), \.levelsOutBlack, 0...0.5, format: "%.2f")
                    slider(String(localized: "Out White"), \.levelsOutWhite, 0.5...1, format: "%.2f")

                    Divider().padding(.vertical, 2)
                    header(String(localized: "HSL"))
                    Picker("", selection: $selectedBand) {
                        ForEach(ImageColorGrading.BandRange.allCases, id: \.rawValue) { band in
                            Text(band.displayName).tag(band)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    bandSlider(String(localized: "Hue"), \.hue, -180...180, format: "%.0f")
                    bandSlider(String(localized: "Saturation"), \.saturation, -100...100, format: "%.0f")
                    bandSlider(String(localized: "Luminance"), \.luminance, -100...100, format: "%.0f")

                    Divider().padding(.vertical, 2)
                    header(String(localized: "Split Toning"))
                    valueSlider(String(localized: "Shadow Hue"), $params.splitShadowHue,
                                0...360, format: "%.0f")
                    valueSlider(String(localized: "Shadow Saturation"), $params.splitShadowAmount,
                                0...100, format: "%.0f")
                    valueSlider(String(localized: "Highlight Hue"), $params.splitHighlightHue,
                                0...360, format: "%.0f")
                    valueSlider(String(localized: "Highlight Saturation"), $params.splitHighlightAmount,
                                0...100, format: "%.0f")
                    valueSlider(String(localized: "Balance"), $params.splitBalance,
                                -100...100, format: "%.0f")

                    Divider().padding(.vertical, 2)
                    header(String(localized: "Gradient Map"))
                    Toggle(isOn: $gmEnabled) {
                        Text(String(localized: "Enable Gradient Map"))
                            .font(.system(size: 10.5))
                    }
                    .toggleStyle(.checkbox)
                    HStack(spacing: 12) {
                        ColorPicker(String(localized: "Shadows"), selection: $gmShadow,
                                    supportsOpacity: false)
                            .font(.system(size: 10.5))
                        ColorPicker(String(localized: "Highlights"), selection: $gmHighlight,
                                    supportsOpacity: false)
                            .font(.system(size: 10.5))
                    }
                    HStack(spacing: 6) {
                        duotoneButton(shadow: Color(red: 0.17, green: 0.06, blue: 0.33),
                                      highlight: Color(red: 1.0, green: 0.62, blue: 0.37),
                                      name: "Sunset")
                        duotoneButton(shadow: Color(red: 0.06, green: 0.13, blue: 0.15),
                                      highlight: Color(red: 0.17, green: 0.33, blue: 0.39),
                                      name: "Deep Sea")
                        duotoneButton(shadow: Color(red: 0.25, green: 0.16, blue: 0.35),
                                      highlight: Color(red: 0.18, green: 0.5, blue: 0.93),
                                      name: "Violet")
                        duotoneButton(shadow: Color(red: 0.23, green: 0.11, blue: 0.44),
                                      highlight: Color(red: 0.84, green: 0.43, blue: 0.47),
                                      name: "Retro")
                        Spacer(minLength: 2)
                    }
                    .onChange(of: gmEnabled) { _, on in
                        syncGradientMap(enabled: on)
                    }
                    .onChange(of: gmShadow) { _, _ in
                        if gmEnabled { syncGradientMap(enabled: true) }
                    }
                    .onChange(of: gmHighlight) { _, _ in
                        if gmEnabled { syncGradientMap(enabled: true) }
                    }

                    Divider().padding(.vertical, 2)
                    header(String(localized: "Pro Filters"))
                    let stack = proFilters
                    if stack.isEmpty {
                        Text(String(localized: "No filters. Add one below; they apply top to bottom."))
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        ForEach(Array(stack.enumerated()), id: \.offset) { index, item in
                            HStack(spacing: 5) {
                                Button {
                                    toggleProFilter(index)
                                } label: {
                                    Image(systemName: item.enabled ? "eye" : "eye.slash")
                                        .font(.system(size: 10))
                                        .foregroundStyle(item.enabled
                                                         ? AnyShapeStyle(.tint)
                                                         : AnyShapeStyle(.secondary))
                                }
                                .buttonStyle(.borderless)
                                .help(String(localized: "Toggle Filter"))
                                Text("\(index + 1). \(item.kind.localizedTitle)")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(item.enabled ? .primary : .secondary)
                                    .lineLimit(1)
                                Spacer(minLength: 2)
                                Text(verbatim: String(format: "%.0f", item.radius))
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                                Button { moveProFilter(index, by: -1) } label: {
                                    Image(systemName: "chevron.up")
                                }
                                .buttonStyle(.borderless)
                                .disabled(index == 0)
                                .help(String(localized: "Move Up"))
                                Button { moveProFilter(index, by: 1) } label: {
                                    Image(systemName: "chevron.down")
                                }
                                .buttonStyle(.borderless)
                                .disabled(index == stack.count - 1)
                                .help(String(localized: "Move Down"))
                                Button { removeProFilter(index) } label: {
                                    Image(systemName: "xmark.circle")
                                }
                                .buttonStyle(.borderless)
                                .help(String(localized: "Remove"))
                            }
                            .controlSize(.mini)
                        }
                    }
                    Menu {
                        ForEach(ImageProFilter.Kind.allCases, id: \.rawValue) { kind in
                            Button(kind.localizedTitle) { addProFilter(kind) }
                        }
                    } label: {
                        Label(String(localized: "Add Filter"), systemImage: "plus.circle")
                            .font(.system(size: 10.5))
                    }
                    .menuStyle(.button)
                    .buttonStyle(.borderless)
                    .fixedSize()
                    .disabled(stack.count >= FilterStackCore.maxDepth)
                    Divider().padding(.vertical, 2)
                    header(String(localized: "Filter Effect"))
                    Picker("", selection: $filter) {
                        ForEach(ImageFilterPreset.allCases) { preset in
                            Text(preset.localizedTitle).tag(preset)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                }
                .padding(10)
            }
            Divider()
            VStack(spacing: 6) {
                Button {
                    document.clearPreview()
                    if !params.isNeutral { document.applyAdjust(params) }
                    if filter != .none { document.applyFilter(filter) }
                    session.flash(String(localized: "Adjustment applied"))
                } label: {
                    Label(String(localized: "Apply to Layer"), systemImage: "checkmark.circle")
                        .font(.system(size: 11))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(params.isNeutral && filter == .none)
                HStack(spacing: 8) {
                    Button(String(localized: "Cancel")) {
                        params = ImageAdjustParams()
                        filter = .none
                        document.clearPreview()
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    Button(String(localized: "Reset")) {
                        params = ImageAdjustParams()
                        filter = .none
                        document.clearPreview()
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                }
                Text(String(localized: "Live preview · active layer · selection respected"))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
            }
            .padding(10)
        }
        .onAppear {
            // 载入活动层已落的非破坏参数（面板打开即可微调）
            if let layer = document.activeLayer {
                params = layer.adjust ?? ImageAdjustParams()
                filter = layer.filter ?? .none
            }
        }
        .onChange(of: params) { _, newValue in
            document.setPreview(adjust: newValue, filter: filter)
        }
        .onChange(of: filter) { _, newValue in
            document.setPreview(adjust: params, filter: newValue)
        }
        .onChange(of: document.activeLayerID) { _, _ in
            computeHistogram()
        }
        .onAppear { computeHistogram() }
        .onDisappear {
            document.clearPreview()
        }
    }

    /// 曲线编辑器的直方图背景（活动图层位图 → RGB 计数）。
    private func computeHistogram() {
        if let image = document.bitmap(for: document.activeLayerID) {
            histogram = ImageEditorRaster.histogram(image)
        }
    }

    /// HSL 色域滑杆：绑定到 selectedBand 在 params.hslBands 里的条目。
    private func bandSlider(_ title: String,
                            _ keyPath: WritableKeyPath<ImageColorGrading.HSLBand, Double>,
                            _ range: ClosedRange<Double>, format: String) -> some View {
        let binding = Binding<Double>(
            get: {
                params.hslBands.first(where: { $0.range == selectedBand })?[keyPath: keyPath] ?? 0
            },
            set: { newValue in
                if let index = params.hslBands.firstIndex(where: { $0.range == selectedBand }) {
                    params.hslBands[index][keyPath: keyPath] = newValue
                } else {
                    var band = ImageColorGrading.HSLBand(range: selectedBand)
                    band[keyPath: keyPath] = newValue
                    params.hslBands.append(band)
                }
            })
        return valueSlider(title, binding, range, format: format)
    }

    private func valueSlider(_ title: String, _ binding: Binding<Double>,
                             _ range: ClosedRange<Double>, format: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .frame(width: 78, alignment: .leading)
            Slider(value: binding, in: range)
                .controlSize(.mini)
            Text(verbatim: String(format: format, binding.wrappedValue))
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.tertiary)
                .frame(width: 32, alignment: .trailing)
        }
    }

    private func duotoneButton(shadow: Color, highlight: Color, name: String) -> some View {
        Button {
            gmShadow = shadow
            gmHighlight = highlight
            gmEnabled = true
            syncGradientMap(enabled: true)
        } label: {
            RoundedRectangle(cornerRadius: 4)
                .fill(LinearGradient(colors: [shadow, highlight],
                                     startPoint: .bottom, endPoint: .top))
                .frame(width: 34, height: 18)
                .overlay(RoundedRectangle(cornerRadius: 4)
                    .stroke(.white.opacity(0.2), lineWidth: 0.5))
                .help(name)
        }
        .buttonStyle(.plain)
    }

    private func hexString(_ color: Color) -> String {
        let ns = NSColor(color).usingColorSpace(.sRGB)
        let r = Int(round((ns?.redComponent ?? 0) * 255))
        let g = Int(round((ns?.greenComponent ?? 0) * 255))
        let b = Int(round((ns?.blueComponent ?? 0) * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    private func syncGradientMap(enabled: Bool) {
        params.gradientMapStops = enabled
            ? [ImageAdjustParams.GradientMapStop.shadow(hexString(gmShadow)),
               ImageAdjustParams.GradientMapStop.highlight(hexString(gmHighlight))]
            : []
    }

    /// 活动图层当前的专业滤镜栈。
    private var proFilters: [ImageProFilter] {
        document.activeLayer?.proFilters ?? []
    }

    private func commitProFilters(_ next: [ImageProFilter]?) {
        document.setLayerProFilters(id: document.activeLayerID, filters: next)
    }

    private func addProFilter(_ kind: ImageProFilter.Kind) {
        guard let next = FilterStackCore.add(ImageProFilter(kind: kind),
                                             to: proFilters) else { return }
        commitProFilters(next)
    }

    private func toggleProFilter(_ index: Int) {
        guard let next = FilterStackCore.toggle(at: index, in: proFilters) else { return }
        commitProFilters(next)
    }

    private func moveProFilter(_ index: Int, by delta: Int) {
        guard let next = FilterStackCore.move(from: index, to: index + delta,
                                              in: proFilters) else { return }
        commitProFilters(next)
    }

    private func removeProFilter(_ index: Int) {
        guard let next = FilterStackCore.remove(at: index, from: proFilters) else { return }
        commitProFilters(next.isEmpty ? nil : next)
    }

    private var presetBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(String(localized: "Presets"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Menu {
                    ForEach(presetStore.presets) { preset in
                        Button(preset.name) {
                            _ = document.addAdjustmentLayer(
                                adjust: preset.params,
                                filter: preset.filterRaw.flatMap { ImageFilterPreset(rawValue: $0) },
                                mask: nil, name: preset.name)
                        }
                    }
                    Divider()
                    Button(String(localized: "Save Current as Preset…")) {
                        presetName = ""
                        showSavePreset = true
                    }
                    .disabled(params.isNeutral)
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 10.5))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            Divider()
        }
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
                        _ = presetStore.save(name: presetName, params: params,
                                             filter: filter)
                        showSavePreset = false
                    }
                    .disabled(presetName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding(16)
        }
    }

    private func header(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
    }

    private func slider(_ label: String,
                        _ keyPath: WritableKeyPath<ImageAdjustParams, Double>,
                        _ range: ClosedRange<Double>,
                        format: String) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .frame(width: 78, alignment: .leading)
            Slider(value: Binding(
                get: { params[keyPath: keyPath] },
                set: { params[keyPath: keyPath] = $0 }
            ), in: range)
            .controlSize(.mini)
            Text(verbatim: String(format: format, params[keyPath: keyPath]))
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.tertiary)
                .frame(width: 38, alignment: .trailing)
        }
    }
}
