import AppKit
import SwiftUI

/// 画布菜单（v0.8.90）：分辨率预设 / 帧率 / 背景色 / 回到自动（按首段素材）。
/// Composite：只经 store 方法写数据。画布为自动时帧率/背景色以"当前生效值"
/// 为底再钉住（见 `VideoEditorStore.effectiveCanvas`）。
struct CanvasMenu: View {
    @ObservedObject var store: VideoEditorStore

    var body: some View {
        Menu {
            Section(String(localized: "Frame Size")) {
                preset(String(localized: "1080p"), .hd1080)
                preset(String(localized: "4K"), .uhd4K)
                preset(String(localized: "Vertical 9:16"), .vertical)
                preset(String(localized: "Square 1:1"), .square)
            }
            Section(String(localized: "Frame rate")) {
                ForEach(TimelineCore.Canvas.frameRates, id: \.self) { rate in
                    Button {
                        store.setFrameRate(rate)
                    } label: {
                        if effective.frameRate == rate {
                            Label("\(rate) fps", systemImage: "checkmark")
                        } else {
                            Text("\(rate) fps")
                        }
                    }
                }
            }
            Section {
                ColorPicker(
                    String(localized: "Background"),
                    selection: Binding(
                        get: {
                            Color(nsColor: TitleRenderer.color(
                                effective.backgroundIsTransparent ? "#000000"
                                    : (effective.background ?? "#000000")))
                        },
                        set: { store.setCanvasBackground(TitleRenderer.hex(NSColor($0))) }),
                    supportsOpacity: false)
                Button {
                    store.setCanvasBackground("transparent")
                } label: {
                    if effective.backgroundIsTransparent {
                        Label(String(localized: "Transparent"), systemImage: "checkmark")
                    } else {
                        Text(String(localized: "Transparent"))
                    }
                }
                .accessibilityIdentifier("canvas.transparent")
                Button(String(localized: "Automatic (from first clip)")) {
                    store.setCanvas(nil)
                }
                .disabled(store.project.canvas == nil)
            }
        } label: {
            Label(summary, systemImage: "rectangle.dashed")
        }
        .menuStyle(.borderedButton)
        .controlSize(.small)
        .fixedSize()
        .help(String(localized: "Project frame: render size, frame rate and letterbox color. Clips fit inside it."))
    }

    private var effective: TimelineCore.Canvas { store.effectiveCanvas }

    private var summary: String {
        let canvas = effective
        let size = "\(canvas.width)×\(canvas.height) · \(canvas.frameRate) fps"
        return store.project.canvas == nil
            ? String(localized: "Canvas") + " · " + String(localized: "Automatic") + " · " + size
            : size
    }

    private func preset(_ title: String, _ canvas: TimelineCore.Canvas) -> some View {
        Button {
            store.setCanvasPreset(canvas)
        } label: {
            if effective.width == canvas.width && effective.height == canvas.height {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }
}

#Preview {
    CanvasMenu(store: VideoEditorStore())
}
