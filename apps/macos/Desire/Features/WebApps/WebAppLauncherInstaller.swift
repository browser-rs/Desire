import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers
import os

/// 启动器文件生成（v0.8.95 件 2）：把 `WebAppLauncher` 的纯逻辑落成一个可双击的
/// `.app`（脚本 + Info.plist + `.icns`）。失败返回 nil——装不上启动器不影响网页应用
/// 本身，调用方只记日志。
@MainActor
enum WebAppLauncherInstaller {

    /// `replacing`：刷新时传旧启动器路径——先把它从"已占用名字"里排除，避免
    /// 自己和自己重名变成 `Name 2`。
    static func install(app: WebApp, name: String, root: URL, icon: NSImage?,
                        replacing oldBundle: URL? = nil) -> URL? {
        let fm = FileManager.default
        let oldName = oldBundle?.deletingPathExtension().lastPathComponent
        var existing = Set(((try? fm.contentsOfDirectory(atPath: root.path)) ?? [])
            .filter { $0.hasSuffix(".app") }
            .map { String($0.dropLast(4)) })
        if let oldName { existing.remove(oldName) }
        let base = WebAppLauncher.sanitizedName(name, fallback: app.host)
        let unique = WebAppLauncher.uniqueName(base, existing: existing)
        let bundle = root.appendingPathComponent(unique + ".app", isDirectory: true)
        let contents = bundle.appendingPathComponent("Contents", isDirectory: true)
        let macos = contents.appendingPathComponent("MacOS", isDirectory: true)
        let resources = contents.appendingPathComponent("Resources", isDirectory: true)
        do {
            if fm.fileExists(atPath: bundle.path) { try fm.removeItem(at: bundle) }
            try fm.createDirectory(at: macos, withIntermediateDirectories: true)
            try fm.createDirectory(at: resources, withIntermediateDirectories: true)
            let bundleID = WebAppLauncher.bundleIdentifier(for: app.id)
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
            let plist = WebAppLauncher.infoPlist(name: unique, bundleIdentifier: bundleID,
                                                 version: version)
            let data = try PropertyListSerialization.data(fromPropertyList: plist,
                                                          format: .xml, options: 0)
            try data.write(to: contents.appendingPathComponent("Info.plist"))
            let script = WebAppLauncher.script(
                appPath: Bundle.main.bundlePath,
                bundleIdentifier: Bundle.main.bundleIdentifier ?? "me.siwi.Desire",
                webAppID: app.id)
            let executable = macos.appendingPathComponent(WebAppLauncher.executableName)
            try script.write(to: executable, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
            writeIcon(icon ?? fallbackIcon(name: name, host: app.host),
                      to: resources.appendingPathComponent("AppIcon.icns"))
            return bundle
        } catch {
            Log.app.error("web app launcher install failed: \(error.localizedDescription, privacy: .public)")
            try? fm.removeItem(at: bundle)
            return nil
        }
    }

    static func remove(at url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    /// 无站点图标时按应用名/host 生成确定性的圆角渐变字母图标，避免所有启动器
    /// 都显示同一张 Desire 浏览器图标而无法辨认。
    static func fallbackIcon(name: String, host: String) -> NSImage {
        let monogram = WebAppLauncher.fallbackMonogram(name: name, host: host)
        let hue = WebAppLauncher.fallbackHue(name: name, host: host)
        let side = 512
        let imageSize = NSSize(width: side, height: side)
        let top = NSColor(calibratedHue: CGFloat(hue), saturation: 0.68, brightness: 0.88, alpha: 1)
        let bottomHue = CGFloat((hue + 0.06).truncatingRemainder(dividingBy: 1))
        let bottom = NSColor(calibratedHue: bottomHue, saturation: 0.78, brightness: 0.58, alpha: 1)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
            return NSImage(size: imageSize)
        }
        rep.size = imageSize
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        let rect = NSRect(x: 0, y: 0, width: side, height: side)
        let box = rect.insetBy(dx: 28, dy: 28)
        let shape = NSBezierPath(roundedRect: box, xRadius: 112, yRadius: 112)
        NSGradient(starting: top, ending: bottom)?.draw(in: shape, angle: -90)
        let fontSize: CGFloat = monogram.count > 1 ? 190 : 240
        let font = NSFont.systemFont(ofSize: fontSize, weight: .bold)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white.withAlphaComponent(0.97),
            .paragraphStyle: paragraph,
            .kern: monogram.count > 1 ? -4 : 0,
        ]
        let text = NSAttributedString(string: monogram, attributes: attributes)
        let textSize = text.size()
        let textRect = NSRect(x: box.midX - textSize.width / 2,
                              y: box.midY - textSize.height / 2 + 6,
                              width: textSize.width, height: textSize.height)
        text.draw(in: textRect)
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: imageSize)
        image.addRepresentation(rep)
        return image
    }

    private static func writeIcon(_ image: NSImage?, to url: URL) {
        guard let image,
              let destination = CGImageDestinationCreateWithURL(
                url as CFURL, UTType.icns.identifier as CFString, 0, nil) else { return }
        for size in [16, 32, 64, 128, 256, 512] {
            guard let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { continue }
            rep.size = NSSize(width: size, height: size)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSGraphicsContext.current?.imageInterpolation = .high
            image.draw(in: NSRect(x: 0, y: 0, width: size, height: size),
                       from: .zero, operation: .copy, fraction: 1)
            NSGraphicsContext.restoreGraphicsState()
            if let cg = rep.cgImage { CGImageDestinationAddImage(destination, cg, nil) }
        }
        if !CGImageDestinationFinalize(destination) {
            Log.app.error("web app launcher icon write failed: \(url.lastPathComponent, privacy: .public)")
        }
    }
}
