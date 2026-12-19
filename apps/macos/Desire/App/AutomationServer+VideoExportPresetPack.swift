import AppKit
import Foundation
import SwiftUI

/// VideoPro 导出预设包迁移桥（v0.9.44 V-16）。
///
/// 端点：
///   POST /video/export-presets/pack/export   {directory} -> 新 `VideoPresetPack-<UTC>/`
///   POST /video/export-presets/pack/preview  {path, policy?:rename|skip|replace}
///   POST /video/export-presets/pack/apply    {path, policy?, confirmReplace?, expectedPackHash?}
///   POST /video/export-presets/pack/verify   {path}
///
/// 统一错误形状：`{ok:false, code, error:"Error: <code>"}`；预览/校验只读；
/// 导出只新建不覆盖；应用原子替换 Store（`.bak` + 回读，失败保留旧库）。
/// 旧 raw `/video/edit exportpreset import|export` 保持兼容。
///
/// 集成到 shared `AutomationServer.swift`（本项不直接改动共享文件）：
///   case ("POST", "/video/export-presets/pack/export"):
///       return try Self.json(Self.videoExportPresetPackExport(body))
///   case ("POST", "/video/export-presets/pack/preview"):
///       return try Self.json(Self.videoExportPresetPackPreview(body))
///   case ("POST", "/video/export-presets/pack/apply"):
///       return try Self.json(Self.videoExportPresetPackApply(body))
///   case ("POST", "/video/export-presets/pack/verify"):
///       return try Self.json(Self.videoExportPresetPackVerify(body))
/// `panelSnapshot` 开头：`if let snap = await Self.videoExportPresetPackSnapshot(name: name, width: width, height: height) { return snap }`
/// 离屏快照：`videoexportpresetpack`。
extension AutomationServer {
    private static func videoExportPresetPackFailure(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)"]
    }

    private static func videoExportPresetPackPolicy(
        _ body: [String: Any]) -> VideoExportPresetPackageCore.ConflictPolicy? {
        let raw = (body["policy"] as? String) ?? (body["conflictPolicy"] as? String)
        guard let raw else { return .rename }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return .rename }
        return VideoExportPresetPackageCore.ConflictPolicy(rawValue: trimmed)
    }

    /// POST /video/export-presets/pack/export {directory}
    static func videoExportPresetPackExport(_ body: [String: Any]) -> [String: Any] {
        guard let directory = Self.string(body, "directory"), !directory.isEmpty else {
            return videoExportPresetPackFailure("invalid-input")
        }
        switch VideoExportPresetPackageService.export(directory: directory) {
        case .failure(let failure):
            return VideoExportPresetPackageService.failurePayload(failure)
        case .success(let receipt):
            return receipt.bridgeJSON
        }
    }

    /// POST /video/export-presets/pack/preview {path, policy?}
    static func videoExportPresetPackPreview(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return videoExportPresetPackFailure("invalid-input")
        }
        guard let policy = videoExportPresetPackPolicy(body) else {
            return videoExportPresetPackFailure("invalid-input")
        }
        switch VideoExportPresetPackageService.preview(path: path, policy: policy) {
        case .failure(let failure):
            return VideoExportPresetPackageService.failurePayload(failure)
        case .success(let outcome):
            return outcome.bridgeJSON
        }
    }

    /// POST /video/export-presets/pack/apply {path, policy?, confirmReplace?, expectedPackHash?}
    static func videoExportPresetPackApply(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return videoExportPresetPackFailure("invalid-input")
        }
        guard let policy = videoExportPresetPackPolicy(body) else {
            return videoExportPresetPackFailure("invalid-input")
        }
        let confirmReplace = (body["confirmReplace"] as? Bool) ?? false
        let expected = Self.string(body, "expectedPackHash")
        switch VideoExportPresetPackageService.apply(
            path: path, policy: policy, confirmReplace: confirmReplace,
            expectedPackHash: expected) {
        case .failure(let failure):
            return VideoExportPresetPackageService.failurePayload(failure)
        case .success(let receipt):
            return receipt.bridgeJSON
        }
    }

    /// POST /video/export-presets/pack/verify {path}
    static func videoExportPresetPackVerify(_ body: [String: Any]) -> [String: Any] {
        let raw = Self.string(body, "path") ?? Self.string(body, "directory")
        guard let path = raw, !path.isEmpty else {
            return videoExportPresetPackFailure("invalid-input")
        }
        return VideoExportPresetPackageService.verify(path: path)
    }

    /// 固定离屏夹具渲染（`videoexportpresetpack`），由 `panelSnapshot` 按名称调用。
    static func videoExportPresetPackSnapshot(name: String, width: CGFloat?,
                                              height: CGFloat?) async -> [String: Any]? {
        guard name == "videoexportpresetpack" else { return nil }
        let defaultSize = NSSize(width: 720, height: 620)
        let size = NSSize(width: max(360, width ?? defaultSize.width),
                          height: max(320, height ?? defaultSize.height))
        let host = NSHostingView(
            rootView: AnyView(VideoExportPresetPackFixtureView()
                .appAccent(AppAccent.current)
                .frame(width: size.width, height: size.height)))
        host.frame = NSRect(origin: .zero, size: size)
        host.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
            ?? NSApp.effectiveAppearance
        host.layoutSubtreeIfNeeded()
        for _ in 0..<6 {
            try? await Task.sleep(for: .milliseconds(70))
            host.needsLayout = true
            host.layoutSubtreeIfNeeded()
        }
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            return ["error": "bitmap alloc failed"]
        }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            return ["error": "encode failed"]
        }
        let path = AutomationOutput.path("desire_videoexportpresetpack_panel.png")
        do {
            try png.write(to: URL(fileURLWithPath: path))
        } catch {
            return ["error": "write failed"]
        }
        return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh]
    }
}
