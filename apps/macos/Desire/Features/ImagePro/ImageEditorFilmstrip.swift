import AppKit
import CoreGraphics
import ImageIO
import SwiftUI

/// 胶片条（v0.8.87 件 11 余）：同文件夹图片缩略图，点选在**同一会话**内换图。
/// 换图（含草稿落盘、撤销/动作流清空）归 `ImageEditorSession.loadFile`——这里
/// 只做导航与缩略图，零业务逻辑。
struct ImageEditorFilmstrip: View {
    @ObservedObject var session: ImageEditorSession
    @State private var files: [URL]

    init(session: ImageEditorSession) {
        self.session = session
        // 预取一次：`.task` 挂在空 Group 上不会执行（空视图没有宿主），
        // 首帧永远是空列表 → 胶片条永远不出现（2026-11-29 实测）。
        _files = State(initialValue: Self.files(in: session.fileURL))
    }

    /// 与编辑器可打开的类型保持一致（含 PSD 合成图，v0.8.87 spike）。
    private static let extensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "tiff", "tif", "webp", "gif", "psd",
    ]

    private var currentURL: URL? { session.fileURL?.standardizedFileURL }

    private var index: Int? {
        guard let currentURL else { return nil }
        return files.firstIndex { $0.standardizedFileURL == currentURL }
    }

    var body: some View {
        Group {
            if files.count > 1 {
                VStack(spacing: 0) {
                    HStack(spacing: 6) {
                        Button { step(-1) } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .buttonStyle(.plain)
                        .disabled(index == nil || index == 0)
                        .accessibilityLabel(String(localized: "Previous Image"))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(files, id: \.self) { url in
                                    FilmstripThumbnail(
                                        url: url,
                                        isCurrent: url.standardizedFileURL == currentURL
                                    ) {
                                        session.loadFile(url)
                                    }
                                }
                            }
                            .padding(.horizontal, 2)
                        }
                        // 横向 ScrollView 在 VStack 里会纵向贪高（把状态栏挤出
                        // 窗口）——必须显式定高。
                        .frame(height: 44)
                        Button { step(1) } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .buttonStyle(.plain)
                        .disabled(index == nil || index == files.count - 1)
                        .accessibilityLabel(String(localized: "Next Image"))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color(nsColor: .controlBackgroundColor).opacity(0.35))
                    Divider()
                }
            }
        }
        .onChange(of: session.fileURL?.path) { _, _ in
            files = Self.files(in: session.fileURL)
        }
    }

    private func step(_ delta: Int) {
        guard let index else { return }
        let target = index + delta
        guard files.indices.contains(target) else { return }
        session.loadFile(files[target])
    }

    private static func files(in url: URL?) -> [URL] {
        guard let url else { return [] }
        let directory = url.deletingLastPathComponent()
        let items = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.isRegularFileKey])) ?? []
        return items
            .filter { extensions.contains($0.pathExtension.lowercased()) }
            .sorted {
                $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent)
                    == .orderedAscending
            }
    }
}

/// 单张缩略（ImageIO 直接出小图，不整幅解码；后台生成，主线程只挂图）。
private struct FilmstripThumbnail: View {
    let url: URL
    let isCurrent: Bool
    let action: () -> Void
    @State private var image: NSImage?

    var body: some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color(nsColor: .controlBackgroundColor))
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .padding(2)
                }
            }
            .frame(width: 54, height: 44)
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(isCurrent ? AnyShapeStyle(.tint)
                                      : AnyShapeStyle(Color.secondary.opacity(0.25)),
                            lineWidth: isCurrent ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
        .help(url.lastPathComponent)
        .accessibilityLabel(url.lastPathComponent)
        .task(id: url) {
            let target = url
            let loaded = await Task.detached(priority: .utility) {
                ThumbnailBox(image: Self.thumbnail(target))
            }.value
            if let cgImage = loaded.image {
                image = NSImage(cgImage: cgImage, size: .zero)
            }
        }
    }

    /// 跨并发域只需传一个不可变 CGImage。
    private struct ThumbnailBox: @unchecked Sendable {
        let image: CGImage?
    }

    private nonisolated static func thumbnail(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 96,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
