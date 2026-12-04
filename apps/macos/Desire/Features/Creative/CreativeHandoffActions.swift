//
//  CreativeHandoffActions.swift
//  Desire
//
//  素材互通的动作（v0.8.91 件 10）：把 CreativeHandoff 去向表里的每一项真正做掉。
//  各挂载点（截图工具条 / 白板面板 / 贴图右键 / 图片右键 / ImagePro 导出菜单）与桥
//  `/creative/handoff` 共用这一份——菜单点了什么，桥就测什么。
//

import AppKit
import UniformTypeIdentifiers

@MainActor
enum CreativeHandoffActions {

    /// 一次去向动作要用的素材：内存里的图、磁盘上的文件，至少给一个。
    struct Asset {
        var title: String
        var fileURL: URL?
        var image: NSImage?
        /// http(s) 地址（网图）——只有它能"发到手机"。
        var remoteURL: String?

        init(title: String, fileURL: URL? = nil, image: NSImage? = nil, remoteURL: String? = nil) {
            self.title = title
            self.fileURL = fileURL
            self.image = image
            self.remoteURL = remoteURL
        }

        /// 落成图片文件：已有文件原样用；内存里的图编码成 PNG 进临时目录。
        func file() throws -> URL {
            if let fileURL, FileManager.default.fileExists(atPath: fileURL.path) { return fileURL }
            guard let image else { throw Failure.noImage }
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("desire-handoff-\(UUID().uuidString).png")
            try CreativeHandoffActions.encode(image).write(to: url, options: .atomic)
            return url
        }

        /// 进白板用的 data URI。白板块内容有 1100 万字符上限（base64 后约 8MB）：
        /// 超了就把长边缩到 1600 再编码。
        func dataURI() throws -> String {
            if let fileURL, ["png", "jpg", "jpeg"].contains(fileURL.pathExtension.lowercased()),
               let raw = try? Data(contentsOf: fileURL), raw.count <= 8_000_000 {
                let mime = fileURL.pathExtension.lowercased() == "png" ? "image/png" : "image/jpeg"
                return "data:\(mime);base64,\(raw.base64EncodedString())"
            }
            guard let image else { throw Failure.noImage }
            var data = try CreativeHandoffActions.encode(image)
            if data.count > 8_000_000 {
                data = try CreativeHandoffActions.encode(CreativeHandoffActions.scaled(image, maxSide: 1_600))
            }
            return "data:image/png;base64,\(data.base64EncodedString())"
        }
    }

    enum Failure: Error, LocalizedError {
        case noImage, noRemoteURL, phoneOffline, noVideoEditor, noImageEditor, addRejected, emptyBoard
        /// 大图确认框被取消——不是错误，不提示。
        case cancelled

        /// 桥回执用的稳定英文错误码（不随系统语言变——`errorDescription` 是给 toast 的
        /// 本地化文案，自动化按它匹配会在中文系统上失效）。
        var code: String {
            switch self {
            case .noImage: "no image"
            case .noRemoteURL: "no web address"
            case .phoneOffline: "Remote app is not connected"
            case .noVideoEditor: "Could not open VideoPro"
            case .noImageEditor: "Could not open the image editor"
            case .addRejected: "Could not add to VideoPro"
            case .emptyBoard: "The whiteboard is empty"
            case .cancelled: "cancelled"
            }
        }

        var errorDescription: String? {
            switch self {
            case .noImage: String(localized: "This image could not be prepared")
            case .noRemoteURL: String(localized: "This image has no web address")
            case .phoneOffline: String(localized: "Remote app is not connected")
            case .noVideoEditor: String(localized: "Could not open VideoPro")
            case .noImageEditor: String(localized: "Could not open the image editor")
            case .addRejected: String(localized: "Could not add to VideoPro")
            case .emptyBoard: String(localized: "The whiteboard is empty")
            case .cancelled: ""
            }
        }
    }

    /// 做成了什么（菜单 → toast；桥 → JSON）。
    struct Receipt: Equatable {
        var message: String
        var imageSessionID: String?
        var videoSessionID: String?
        var clipIDs: [String] = []
        var files: [String] = []
        var pinID: String?
        var blocksAdded: Int = 0
    }

    /// 菜单入口：做成/做不成都提示一句（悬浮球 toast）。
    static func perform(_ destination: CreativeHandoff.Destination, asset: Asset) async {
        do {
            let message = try await send(destination, asset: asset).message
            if !message.isEmpty { AgentBallPanel.shared.flashToast(message) }
        } catch Failure.cancelled {
            // 用户在大图确认框里点了取消（v0.8.91 件 14）：什么都不做，也不提示。
        } catch {
            AgentBallPanel.shared.flashToast(error.localizedDescription)
        }
    }

    // MARK: - 单个素材

    @discardableResult
    static func send(_ destination: CreativeHandoff.Destination, asset: Asset) async throws -> Receipt {
        switch destination {
        case .imagePro:
            let session = try await openInImagePro(asset)
            return Receipt(message: String(localized: "Opened in the image editor"), imageSessionID: session)
        case .whiteboard:
            try addToWhiteboard(asset)
            return Receipt(message: String(localized: "Added to Whiteboard"), blocksAdded: 1)
        case .videoPro:
            let (store, clips, files) = try await addToVideoPro([asset])
            await applySlideshow(store: store, clips: clips)
            return Receipt(message: String(localized: "Added to VideoPro"),
                           videoSessionID: store.sessionID.uuidString,
                           clipIDs: clips.map(\.uuidString), files: files.map(\.path))
        case .pin:
            guard let id = pin(asset) else { throw Failure.noImage }
            return Receipt(message: String(localized: "Pinned to screen"), pinID: id.uuidString)
        case .phone:
            guard let url = asset.remoteURL else { throw Failure.noRemoteURL }
            guard AppState.live?.remoteControlStore.sendToPhone(
                title: asset.title, url: url, text: nil, kind: "image") == true else { throw Failure.phoneOffline }
            return Receipt(message: String(localized: "Sent to Phone"))
        case .saveAs:
            // 另存是交互式的（存储面板）——只给菜单，桥不提供。
            _ = try saveAs(asset)
            return Receipt(message: "")
        }
    }

    /// 在新标签的图片编辑器里打开（编辑器只认文件）。返回会话 id。
    @discardableResult
    static func openInImagePro(_ asset: Asset) async throws -> String {
        let file = try asset.file()
        guard let manager = TabSessionCoordinator.shared.activeTabManager else { throw Failure.noImageEditor }
        // 大图先弹确认框（v0.8.91 件 14）：开好标签、等用户选完再建会话；取消 = 什么都不做。
        if LargeImageGuard.needsPrompt(for: file) {
            let existing = Set(manager.tabs.map(\.id))
            manager.addTab(makeActive: true)
            guard let tab = manager.tabs.first(where: { !existing.contains($0.id) }) else {
                throw Failure.noImageEditor
            }
            BrowsingActions.clearViewers(for: tab)
            guard let session = await tab.browser.openImageEditorAwaiting(
                url: file, fileName: file.lastPathComponent) else { throw Failure.cancelled }
            RecentLocalFiles.record(url: file)
            return session.id.uuidString
        }
        let existing = Set(manager.tabs.map(\.id))
        manager.addTab(makeActive: true)
        guard let tab = manager.tabs.first(where: { !existing.contains($0.id) }),
              BrowsingActions.routeLocalFile(file, to: tab),
              let session = tab.browser.imageEditorSession else { throw Failure.noImageEditor }
        RecentLocalFiles.record(url: file)
        return session.id.uuidString
    }

    /// 作为 image 块追加到**活跃会话**的白板（无板则建），并把白板面板亮出来。
    /// 目标与其余"发送到白板"入口同一条规则（投递目标会话）；传 nil 会落到兜底的
    /// `__default` 板——有活跃会话时白板面板显示的是会话板，追加的图就看不见了
    /// （E70 全量跑时暴露：评估集前面的用例留下了活跃会话）。
    static func addToWhiteboard(_ asset: Asset) throws {
        let block = WhiteboardBlock(type: WhiteboardBlock.Kind.image, title: asset.title,
                                    content: try asset.dataURI())
        WhiteboardStore.shared.append([block], title: nil,
                                      conversationID: AgentScheduler.shared.deliveryTarget?.conversationId?.uuidString)
        WhiteboardPanel.shared.show()
    }

    @discardableResult
    static func pin(_ asset: Asset) -> UUID? {
        if let image = asset.image {
            return PinStore.shared.pin(image: image, sourcePath: asset.fileURL?.path)
        }
        guard let fileURL = asset.fileURL else { return nil }
        return try? PinStore.shared.pinFile(path: fileURL.path)
    }

    /// 贴图作为素材：内存里的图 + 来源文件（有文件优先用文件——编辑器与 VideoPro
    /// 都只认路径，转存会多出一份副本）。
    static func pinAsset(_ id: UUID) -> Asset? {
        let store = PinStore.shared
        guard let image = store.image(for: id) else { return nil }
        let source = store.pins.first { $0.id == id }?.sourcePath
        let fileURL = source.flatMap {
            FileManager.default.fileExists(atPath: $0) ? URL(fileURLWithPath: $0) : nil
        }
        return Asset(title: fileURL?.lastPathComponent ?? String(localized: "Pinned Image"),
                     fileURL: fileURL, image: image)
    }

    /// 存储面板（内存里的图存 PNG；文件原样拷贝）。返回 nil = 用户取消。
    @discardableResult
    static func saveAs(_ asset: Asset) throws -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = FilePathing.sanitizeFileName(asset.title) + ".png"
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let target = panel.url else { return nil }
        try? FileManager.default.removeItem(at: target)
        if let image = asset.image {
            try ScreenshotCapture.writePNG(image, to: target)
        } else {
            try FileManager.default.copyItem(at: asset.file(), to: target)
        }
        AgentBallPanel.shared.flashToast(String(format: String(localized: "Saved to %@"), target.lastPathComponent))
        return target
    }

    /// 图片加进 VideoPro（没有编辑器会话就在新标签开一个）。返回 (会话, 片段 id, 文件)。
    /// 新工程的画布底色与讲解视频一致（深灰）：图片片段补边不刺眼。
    @discardableResult
    static func addToVideoPro(_ assets: [Asset]) async throws -> (VideoEditorStore, [UUID], [URL]) {
        guard !assets.isEmpty else { throw Failure.noImage }
        let files = try assets.map { try $0.file() }
        guard let store = await VideoProCommands.openEditorIfNeeded() else { throw Failure.noVideoEditor }
        let wasEmpty = store.project.tracks.allSatisfy { $0.clips.isEmpty }
        // 空工程 = 这一次就是幻灯片：画布先钉成 1920×1080 + #141418 底（与讲解视频同
        // 口径），图片按"放进画布"补边。不钉的话画布跟着首个图片片段的像素尺寸走
        //（1280 宽的块会得出竖长画布），导出尺寸随块的高度变。
        if wasEmpty {
            store.setCanvasPreset(.hd1080)
            store.setCanvasBackground("#141418")
        }
        var clips: [UUID] = []
        for file in files {
            let result = await VideoProCommands.apply(["action": "addimage", "path": file.path], store: store)
            guard let id = (result["id"] as? String).flatMap(UUID.init(uuidString:)) else {
                throw Failure.addRejected
            }
            clips.append(id)
        }
        return (store, clips, files)
    }

    /// 幻灯片排法：每段一个运动镜头，相邻两段一个转场（CreativeHandoff.slideshowPlan）。
    /// 先打关键帧再拉转场——转场会把后一段左移，而关键帧存的是片段内偏移，不受影响。
    static func applySlideshow(store: VideoEditorStore, clips: [UUID], motion: Bool = true) async {
        let plan = CreativeHandoff.slideshowPlan(count: clips.count, motion: motion)
        let panOffset = CreativeHandoff.panOffset(canvasWidth: Double(store.effectiveCanvas.width))
        for (clipID, item) in zip(clips, plan) {
            guard let (_, clip) = TimelineCore.clip(store.project, withID: clipID) else { continue }
            for key in CreativeHandoff.keyframes(for: item.motion, duration: clip.duration, panOffset: panOffset) {
                guard let property = TimelineCore.Keyframe.Property(rawValue: key.property) else { continue }
                store.setKeyframe(on: clipID, property: property, value: key.value, at: clip.start + key.time)
            }
        }
        for index in plan.indices where index > 0 {
            guard let type = plan[index].transitionIn else { continue }
            _ = await VideoProCommands.apply(
                ["action": "transition", "left": clips[index - 1].uuidString,
                 "right": clips[index].uuidString, "overlap": CreativeHandoff.slideshowOverlap,
                 "type": type],
                store: store)
        }
    }

    // MARK: - 白板

    /// 白板 → PNG 文件。逐块：每块单独渲染（不带标题头）；整板：带标题头的分享卡。
    /// 落在 `<directory>/白板-<标题>-<时间>/`（缺省下载目录），逐块时文件名 `NN-<块标题>`。
    /// VideoPro 工程引用这些路径，所以不放临时目录。
    static func exportBoardPNGs(board: WhiteboardSpec, width: CGFloat = 1280, perBlock: Bool,
                                directory: URL? = nil) async throws -> [URL] {
        guard !board.blocks.isEmpty else { throw Failure.emptyBoard }
        let parent = directory ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let boardName = FilePathing.sanitizeFileName(board.title)
        let folder = parent.appendingPathComponent(
            "白板-\(boardName.isEmpty ? "未命名" : boardName)-\(formatter.string(from: Date()))", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var files: [URL] = []
        if perBlock {
            for (index, block) in board.blocks.enumerated() {
                let result = try await BoardRenderService.shared.render(
                    WhiteboardSpec(title: "", blocks: [block]), width: width)
                let blockName = (block.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let file = String(format: "%02d", index + 1) + "-"
                    + FilePathing.sanitizeFileName(blockName.isEmpty ? block.type : blockName) + ".png"
                let url = FilePathing.uniqueURL(in: folder, for: file)
                try ScreenshotCapture.writePNG(result.image, to: url)
                files.append(url)
            }
        } else {
            let image = try await BoardRenderService.shareCardImage(board: board, width: width)
            let url = FilePathing.uniqueURL(in: folder, for: (boardName.isEmpty ? "白板" : boardName) + ".png")
            try ScreenshotCapture.writePNG(image, to: url)
            files.append(url)
        }
        return files
    }

    /// 整块白板送出去（白板面板的"去向"菜单与桥共用）。VideoPro 的 `perBlock` 是
    /// 逐块一张排成幻灯片；其余去向都是整板一张。
    @discardableResult
    static func sendBoard(_ destination: CreativeHandoff.Destination, board: WhiteboardSpec,
                          mode: CreativeHandoff.BoardMode = .whole, motion: Bool = true,
                          directory: URL? = nil) async throws -> Receipt {
        let perBlock = destination == .videoPro && mode == .perBlock
        let files = try await exportBoardPNGs(board: board, perBlock: perBlock, directory: directory)
        func title(at index: Int) -> String {
            guard perBlock, board.blocks.indices.contains(index) else { return board.title }
            return board.blocks[index].title ?? board.blocks[index].type
        }
        let assets = files.enumerated().map { Asset(title: title(at: $0.offset), fileURL: $0.element) }
        switch destination {
        case .videoPro:
            let (store, clips, _) = try await addToVideoPro(assets)
            await applySlideshow(store: store, clips: clips, motion: motion)
            return Receipt(message: String(localized: "Added to VideoPro"),
                           videoSessionID: store.sessionID.uuidString,
                           clipIDs: clips.map(\.uuidString), files: files.map(\.path))
        case .imagePro:
            let session = try await openInImagePro(assets[0])
            return Receipt(message: String(localized: "Opened in the image editor"),
                           imageSessionID: session, files: files.map(\.path))
        case .pin:
            guard let id = pin(assets[0]) else { throw Failure.noImage }
            return Receipt(message: String(localized: "Pinned to screen"), files: files.map(\.path),
                           pinID: id.uuidString)
        case .saveAs:
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.png]
            panel.nameFieldStringValue = files[0].lastPathComponent
            panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
            NSApp.activate(ignoringOtherApps: true)
            guard panel.runModal() == .OK, let target = panel.url else { return Receipt(message: "", files: files.map(\.path)) }
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.copyItem(at: files[0], to: target)
            AgentBallPanel.shared.flashToast(String(format: String(localized: "Saved to %@"), target.lastPathComponent))
            return Receipt(message: "", files: files.map(\.path))
        case .whiteboard:
            // 人就在白板里——去向表不给这一项，走到这里只能是桥传错。
            throw Failure.addRejected
        case .phone:
            throw Failure.noRemoteURL
        }
    }

    // MARK: - 编码

    private static func encode(_ image: NSImage) throws -> Data {
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { throw Failure.noImage }
        return png
    }

    /// 等比缩到长边不超过 `maxSide`（位图重绘）。
    private static func scaled(_ image: NSImage, maxSide: CGFloat) -> NSImage {
        let largest = max(image.size.width, image.size.height)
        guard largest > maxSide, largest > 0 else { return image }
        let ratio = maxSide / largest
        let size = NSSize(width: (image.size.width * ratio).rounded(), height: (image.size.height * ratio).rounded())
        let out = NSImage(size: size)
        out.lockFocus()
        image.draw(in: NSRect(origin: .zero, size: size), from: .zero, operation: .copy, fraction: 1)
        out.unlockFocus()
        return out
    }
}
