//
//  BrowserToolProvider+CaptureTools.swift
//  Desire
//
//  截图族的 Agent 工具面（v0.8.91 件 9）：贴图 `pinImage` 与 GIF 录制 `recordGIF`。
//  实现都在 Feature 里（PinStore / GIFRecorder），这里只做参数解析、工作区闸门和
//  `Error:` 失败约定。定级：两个都走**默认 sideEffect**，有意不进只读集——贴图会在
//  用户屏幕上弹窗、GIF 读屏幕内容（与 startRecording 同族）；也都是窗口级动作，
//  子代理不可用（`AgentSessionStore.subagentDisabledTools`）。
//

import CoreGraphics
import Foundation

extension BrowserToolProvider {

    /// 贴图：pin（默认，path 或剪贴板）/ list / close / closeAll。
    static func pinImageTool(_ args: [String: Any]) -> String {
        let store = PinStore.shared
        let action = ((args["action"] as? String) ?? "pin")
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch action {
        case "closeall":
            store.closeAll()
            return "All pins closed."
        case "close":
            let raw = (args["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !raw.isEmpty else { return fail("Missing id of the pin to close") }
            guard let id = UUID(uuidString: raw), store.pins.contains(where: { $0.id == id }) else {
                return fail("No pin with id \(raw). Call pinImage {action:\"list\"} for the current pins.")
            }
            store.close(id)
            return "Pin closed: \(raw)"
        case "list":
            return pinListText()
        case "pin", "":
            return pinCreate(args)
        default:
            return fail("Unknown action \"\(action)\". Use pin, list, close or closeAll.")
        }
    }

    private static func pinCreate(_ args: [String: Any]) -> String {
        let store = PinStore.shared
        let raw = (args["path"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let id: UUID
        if raw.isEmpty {
            // 剪贴板图片不经工作区闸门：内容是用户刚复制的那一张。
            guard let pinned = store.pinClipboardImage() else {
                return fail("The clipboard has no image. Copy an image first, or pass path.")
            }
            id = pinned
        } else {
            // 与 lookImageFile 同一道工作区闸门；闸门文案本身不带前缀，这里按失败约定补上。
            let resolved: URL
            switch AgentWorkspace.shared.resolve(raw, write: false) {
            case .granted(let url): resolved = url
            case .denied(let reason): return fail(reason)
            }
            do {
                id = try store.pinFile(path: resolved.path)
            } catch {
                return fail(error.localizedDescription)
            }
        }
        if let scale = args["scale"] as? Double, abs(scale - 1) > 0.001 {
            store.setScale(CGFloat(scale), for: id, anchorScreenPoint: nil)
        }
        if let opacity = args["opacity"] as? Double, abs(opacity - PinGeometry.defaultOpacity) > 0.001 {
            store.setOpacity(opacity, for: id)
        }
        guard let info = store.pins.first(where: { $0.id == id }) else {
            return fail("Could not pin this image.")
        }
        let name = info.sourcePath.map { ($0 as NSString).lastPathComponent } ?? "clipboard image"
        return "Pinned \(name) (\(Int(info.pixelSize.width))×\(Int(info.pixelSize.height)) px) as pin \(id.uuidString)."
    }

    /// 当前贴图清单。成功但为空不是失败（No … 保持原样）。
    private static func pinListText() -> String {
        let pins = PinStore.shared.pins
        guard !pins.isEmpty else { return "No images are pinned." }
        let lines = pins.map { info -> String in
            let name = info.sourcePath.map { ($0 as NSString).lastPathComponent } ?? "clipboard image"
            let frame = info.frame
            var line = "- \(info.id.uuidString)  \(name)  \(Int(info.pixelSize.width))×\(Int(info.pixelSize.height)) px"
                + "  scale \(String(format: "%.2f", info.scale))  opacity \(String(format: "%.2f", info.opacity))"
            if info.collapsed { line += "  collapsed" }
            line += "  at (\(Int(frame.minX)), \(Int(frame.minY))) \(Int(frame.width))×\(Int(frame.height)) pt"
            return line
        }
        return "\(pins.count) pinned:\n" + lines.joined(separator: "\n")
    }

    /// GIF 录制：目标解析与定时录制收口在 GIFRecorder；这里只管参数与失败约定。
    /// 不在这里拉起系统授权窗——权限没给就回执怎么开，由用户在界面上点一次「录制 GIF」。
    static func recordGIFTool(_ args: [String: Any]) async -> String {
        guard WindowCapture.hasPermission else {
            return fail("Screen Recording permission is required (System Settings → Privacy & Security → Screen Recording).")
        }
        guard !GIFRecorder.shared.isRecording, !GIFRecordingSession.isActive else {
            return fail("A GIF recording is already in progress")
        }
        var region: CGRect?
        if args["region"] != nil {
            guard let rect = args["region"] as? [String: Any],
                  let x = rect["x"] as? Double, let y = rect["y"] as? Double,
                  let w = rect["w"] as? Double, let h = rect["h"] as? Double else {
                return fail("region must be {x, y, w, h} numbers (global screen points)")
            }
            region = CGRect(x: x, y: y, width: w, height: h)
        }
        var point: CGPoint?
        if let x = args["x"] as? Double, let y = args["y"] as? Double {
            point = CGPoint(x: x, y: y)
        }
        let title = (args["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let bundle = (args["bundle"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let target: GIFRecorder.Target
        do {
            target = try await GIFRecorder.resolveTarget(region: region, point: point,
                                                         title: title, bundle: bundle)
        } catch {
            return fail(error.localizedDescription)
        }
        let fps = GIFPolicy.normalizedFrameRate(Int((args["fps"] as? Double) ?? Double(GIFPolicy.defaultFrameRate)))
        let seconds = min(GIFPolicy.maxDuration, max(0.5, (args["seconds"] as? Double) ?? 3))
        let directory = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        do {
            let output = try await GIFRecorder.shared.record(target: target, fps: fps, seconds: seconds,
                                                             outputDirectory: directory)
            let attributes = try? FileManager.default.attributesOfItem(atPath: output.url.path)
            let bytes = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
            let size = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            return "GIF saved: \(output.url.path) (\(output.frames) frames, \(output.width)×\(output.height), \(size), \(fps) fps)."
        } catch {
            return fail(error.localizedDescription)
        }
    }
}
