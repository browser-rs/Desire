import SwiftUI

/// 构图检查器（v0.8.90）：适配模式（留边/铺满/拉伸）、水平/垂直镜像、四边裁切。
/// 只经 store 方法写数据；拖动裁切滑块每 tick 落一次（裁切不重建素材，只重建合成）。
struct FramingInspector: View {
    @ObservedObject var store: VideoEditorStore
    let clip: TimelineCore.Clip

    private var fit: TimelineCore.FitMode { clip.fit ?? .fit }
    private var crop: TimelineCore.CropEdges { clip.crop ?? .init() }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "rectangle.inset.filled")
                    .font(.system(size: 8))
                    .foregroundStyle(.secondary)
                Text(String(localized: "Framing"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Picker(String(localized: "Framing"), selection: Binding(
                    get: { fit },
                    set: { store.setFit(of: clip.id, fit: $0) })) {
                    Text(String(localized: "Fit")).tag(TimelineCore.FitMode.fit)
                    Text(String(localized: "Fill")).tag(TimelineCore.FitMode.fill)
                    Text(String(localized: "Stretch")).tag(TimelineCore.FitMode.stretch)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 190)
                .disabled(clip.text != nil)
                flipButton("arrow.left.arrow.right", active: clip.isFlippedH,
                           help: String(localized: "Flip Horizontal")) {
                    store.setFlip(of: clip.id, horizontal: !clip.isFlippedH, vertical: nil)
                }
                flipButton("arrow.up.arrow.down", active: clip.isFlippedV,
                           help: String(localized: "Flip Vertical")) {
                    store.setFlip(of: clip.id, horizontal: nil, vertical: !clip.isFlippedV)
                }
            }
            // 混合模式（v0.8.90）：叠在下方内容/画布底色上的方式
            HStack(spacing: 8) {
                Image(systemName: "square.2.layers.3d")
                    .font(.system(size: 8))
                    .foregroundStyle(.secondary)
                Text(String(localized: "Blend"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Picker(String(localized: "Blend"), selection: Binding(
                    get: { clip.blend ?? .normal },
                    set: { store.setBlend(of: clip.id, blend: $0) })) {
                    ForEach(TimelineCore.BlendMode.allCases, id: \.rawValue) { mode in
                        Text(Self.title(mode)).tag(mode)
                    }
                }
                .labelsHidden()
                .frame(width: 150)
            }
            if clip.crop != nil {
                HStack(spacing: 6) {
                    cropSlider("L", value: crop.left) { store.setCrop(of: clip.id, crop: replacing(left: $0)) }
                    cropSlider("T", value: crop.top) { store.setCrop(of: clip.id, crop: replacing(top: $0)) }
                    cropSlider("R", value: crop.right) { store.setCrop(of: clip.id, crop: replacing(right: $0)) }
                    cropSlider("B", value: crop.bottom) { store.setCrop(of: clip.id, crop: replacing(bottom: $0)) }
                }
                .disabled(clip.text != nil)
            }
            HStack(spacing: 6) {
                Button {
                    if clip.crop == nil {
                        // 开始裁切：四边各 10%，滑块从可见的值起步。
                        store.setCrop(of: clip.id, crop: TimelineCore.CropEdges(left: 0.1, top: 0.1,
                                                                                 right: 0.1, bottom: 0.1))
                    } else {
                        store.setCrop(of: clip.id, crop: nil)
                    }
                } label: {
                    Label(clip.crop == nil ? String(localized: "Crop") : String(localized: "Clear Crop"),
                          systemImage: "crop")
                }
                .buttonStyle(.borderless)
                .disabled(clip.text != nil)
                Spacer()
            }
        }
    }

    private static func title(_ mode: TimelineCore.BlendMode) -> String {
        switch mode {
        case .normal: return String(localized: "Normal")
        case .multiply: return String(localized: "Multiply")
        case .screen: return String(localized: "Screen")
        case .overlay: return String(localized: "Overlay")
        case .darken: return String(localized: "Darken")
        case .lighten: return String(localized: "Lighten")
        case .add: return String(localized: "Add")
        case .softLight: return String(localized: "Soft Light")
        case .hardLight: return String(localized: "Hard Light")
        }
    }

    private func replacing(left: Double? = nil, top: Double? = nil,
                           right: Double? = nil, bottom: Double? = nil) -> TimelineCore.CropEdges {
        var edges = crop
        if let left { edges.left = min(0.45, left) }
        if let top { edges.top = min(0.45, top) }
        if let right { edges.right = min(0.45, right) }
        if let bottom { edges.bottom = min(0.45, bottom) }
        return edges
    }

    private func cropSlider(_ label: String, value: Double,
                            set: @escaping (Double) -> Void) -> some View {
        HStack(spacing: 2) {
            Text(verbatim: label).font(.caption2).foregroundStyle(.secondary).frame(width: 10)
            Slider(value: Binding(get: { value }, set: set), in: 0...0.45)
                .controlSize(.mini)
        }
    }

    private func flipButton(_ symbol: String, active: Bool, help: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        }
        .buttonStyle(.borderless)
        .help(help)
    }
}

#Preview {
    FramingInspector(store: VideoEditorStore(),
                     clip: TimelineCore.Clip(start: 0, duration: 3,
                                             sourceURL: URL(fileURLWithPath: "/tmp/a.mp4")))
}
