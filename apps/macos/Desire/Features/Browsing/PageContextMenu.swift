import AppKit
import Foundation
import UniformTypeIdentifiers
import WebKit

/// 右键增强宿主菜单（v0.8.31 批次一；v0.8.91 件 5 补全）：注入脚本拦下图片/链接/
/// 选区/页面空白处的原生菜单并上报目标，这里按 `PageContextMenuModel.entries(for:)`
/// 组 NSMenu 在鼠标处弹出并执行动作。
/// - 图片：用 Desire 编辑 / Agent 修图 / 反向搜索 / 新标签 / 复制地址 / 复制图片 /
///   存储为… / 共享… / 加入 VideoPro / 发到手机
/// - 链接：复制为 Markdown / 新标签 / 新窗口 / 复制地址 / 共享… / 发到手机
/// - 选区：复制为 Markdown / 用默认引擎搜索 / 翻译 / 共享… / 发到手机 / 工具箱
/// - 页面空白处：返回 / 前进 / 重新加载 / 共享… / 整页截图 / 整页 PDF / 打印 / 检查元素
/// 条目表与文案在 `PageContextMenuModel`（纯逻辑，进 harness）；这里只有"弹出 + 执行"。
@MainActor
enum PageContextMenu {

    struct Info {
        var imageUrl: String
        var linkUrl: String
        var linkText: String
        var selection: String
        var screenX: Double
        var screenY: Double
        var pageUrl: String
        /// 可用运营战役（动态「Add to Campaign…」子菜单）；默认空隐藏。
        var campaigns: [PageContextMenuModel.CampaignChoice] = []
        /// 真用户的事件（isTrusted）。脚本合成的事件只进干跑记录、不弹菜单——
        /// 菜单是模态跟踪，Agent 的 executeJS / 页面脚本合成的 contextmenu 把它
        /// 弹出来，主队列就停摆。
        var trusted: Bool = true

        var hasImage: Bool { !imageUrl.isEmpty }
        var hasLink: Bool { !linkUrl.isEmpty }
        var hasSelection: Bool { !selection.isEmpty }
    }

    // MARK: - 弹出

    /// 自动化干跑（仅桥 `POST /contextmenu/dryrun` 置位）：菜单是模态跟踪，无人值守
    /// 下弹出就会挂住主线程——干跑时只把上报的目标记进 `recorded`，不弹菜单。
    /// 页面自己处理过的右键到不了这里（注入脚本在派发末尾才上报）。
    static var dryRun = false
    static private(set) var recorded: [Info] = []

    static func clearRecorded() {
        recorded = []
    }

    static func show(_ info: Info) {
        guard !dryRun else {
            recorded.append(info)
            if recorded.count > 32 { recorded.removeFirst() }
            return
        }
        guard info.trusted else { return }
        var shownInfo = info
        shownInfo.campaigns = PromotionStore.shared.campaigns.map {
            PageContextMenuModel.CampaignChoice(id: $0.id.uuidString, title: $0.title)
        }
        let model = PageContextMenuModel.Info(imageUrl: shownInfo.imageUrl, linkUrl: shownInfo.linkUrl,
                                              linkText: shownInfo.linkText, selection: shownInfo.selection,
                                              pageUrl: shownInfo.pageUrl, campaigns: shownInfo.campaigns)
        let menu = NSMenu()
        menu.autoenablesItems = false
        for entry in PageContextMenuModel.entries(for: model) {
            menu.addItem(menuItem(for: entry, info: shownInfo))
        }
        menu.popUp(positioning: nil, at: NSPoint(x: info.screenX, y: info.screenY), in: nil)
    }

    private static func menuItem(for entry: PageContextMenuModel.Entry, info: Info) -> NSMenuItem {
        switch entry {
        case .separator:
            return NSMenuItem.separator()
        case .item(let id, let submenu):
            // 局部变量别叫 menuItem——会遮住本函数自己的名字（递归建子菜单时就调不到了）。
            if id.hasPrefix("image.addToCampaign.") {
                let campaignID = String(id.dropFirst("image.addToCampaign.".count))
                let title = info.campaigns.first { $0.id == campaignID }?.title
                    ?? PageContextMenuModel.title(for: id)
                let entryItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                entryItem.target = MenuTarget.shared
                entryItem.action = #selector(MenuTarget.run(_:))
                entryItem.representedObject = { perform(id: id, info: info) }
                entryItem.isEnabled = true
                return entryItem
            }
            let entryItem = NSMenuItem(title: PageContextMenuModel.title(for: id), action: nil, keyEquivalent: "")
            if let submenu, !submenu.isEmpty {
                let child = NSMenu(title: entryItem.title)
                child.autoenablesItems = false
                for sub in submenu {
                    child.addItem(menuItem(for: sub, info: info))
                }
                entryItem.submenu = child
                return entryItem
            }
            if id == "selection.toolbox" {
                // 工具箱条目是动态的（ToolboxLauncher.textTools），模型里只占位。
                let toolbox = NSMenu(title: entryItem.title)
                for tool in ToolboxLauncher.textTools {
                    toolbox.addItem(item(tool.title) {
                        ToolboxLauncher.open(tool, text: info.selection)
                    })
                }
                entryItem.submenu = toolbox
                return entryItem
            }
            entryItem.target = MenuTarget.shared
            entryItem.action = #selector(MenuTarget.run(_:))
            entryItem.representedObject = { perform(id: id, info: info) }
            entryItem.isEnabled = true
            return entryItem
        }
    }

    // MARK: - 动作（id → 既有函数；不另起实现）

    private static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private static func perform(id: String, info: Info) {
        if id.hasPrefix("image.addToCampaign.") {
            addImageToCampaign(id: id, info: info)
            return
        }
        switch id {
        case "image.edit":
            editImage(urlString: info.imageUrl, pageURLString: info.pageUrl)
        case "image.agentFix":
            askAgentFixImage(urlString: info.imageUrl, pageURLString: info.pageUrl)
        case "image.openNewTab":
            openInNewTab(info.imageUrl)
        case "image.copyAddress":
            copy(info.imageUrl)
        case "image.copy":
            downloadForEdit(urlString: info.imageUrl, pageURLString: info.pageUrl) { destination, _ in
                guard let image = NSImage(contentsOf: destination) else {
                    toast(String(localized: "Could not read this image"))
                    return
                }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects([image])
            }
        case "image.saveAs":
            downloadForEdit(urlString: info.imageUrl, pageURLString: info.pageUrl) { destination, displayName in
                let panel = NSSavePanel()
                panel.allowedContentTypes = [UTType(filenameExtension: destination.pathExtension) ?? .image]
                panel.nameFieldStringValue = displayName
                panel.directoryURL = StorageRoot.requiredDownloadsDirectory
                guard panel.runModal() == .OK, let target = panel.url else { return }
                try? FileManager.default.removeItem(at: target)
                do {
                    try FileManager.default.copyItem(at: destination, to: target)
                } catch {
                    toast(error.localizedDescription)
                }
            }
        case "image.share":
            downloadForEdit(urlString: info.imageUrl, pageURLString: info.pageUrl) { destination, _ in
                showSharePicker(items: [destination])
            }
        case "image.addToVideoPro":
            downloadForEdit(urlString: info.imageUrl, pageURLString: info.pageUrl) { destination, _ in
                addToVideoPro(destination)
            }
        case "image.addToWhiteboard":
            // 素材互通（v0.8.91 件 10）：与贴图右键、截图工具条同一条路。
            handOffImage(.whiteboard, info: info)
        case "image.addToCampaign":
            break
        case "image.pin":
            handOffImage(.pin, info: info)
        case "image.sendToPhone":
            sendToPhone(title: info.pageUrl, url: info.imageUrl, text: nil, kind: "image")

        case "link.copyMarkdown":
            let text = info.linkText.isEmpty ? (URL(string: info.linkUrl)?.host ?? info.linkUrl) : info.linkText
            copy("[\(text)](\(info.linkUrl))")
        case "link.openNewTab":
            openInNewTab(info.linkUrl)
        case "link.openNewWindow":
            openInNewWindow(info.linkUrl)
        case "link.copyAddress":
            copy(info.linkUrl)
        case "link.share":
            guard let url = URL(string: info.linkUrl) else { return }
            showSharePicker(items: [url])
        case "link.sendToPhone":
            sendToPhone(title: info.linkText.isEmpty ? info.linkUrl : info.linkText,
                        url: info.linkUrl, text: nil, kind: "link")

        case "selection.copyMarkdown":
            copy("[\(info.selection)](\(info.pageUrl))")
        case "selection.search":
            search(info.selection)
        case "selection.translate":
            translate(info.selection)
        case "selection.share":
            showSharePicker(items: [info.selection])
        case "selection.sendToPhone":
            sendToPhone(title: info.pageUrl, url: info.pageUrl, text: info.selection, kind: "selection")

        case "page.back":
            CommandBus.shared.send(.goBack)
        case "page.forward":
            CommandBus.shared.send(.goForward)
        case "page.reload":
            CommandBus.shared.send(.reload)
        case "page.share":
            guard let url = URL(string: info.pageUrl) else { return }
            showSharePicker(items: [url])
        case "page.fullPagePNG":
            CommandBus.shared.send(.fullPageScreenshotPNG)
        case "page.fullPagePDF":
            CommandBus.shared.send(.fullPageScreenshot)
        case "page.makeExplainer":
            // 交给 Agent：它读完页面后调一次 makeExplainer（后台任务，完成有备注与通知）。
            ExplainerComposer.shared.handOffToAgent()
        case "page.print":
            CommandBus.shared.send(.printPage)
        case "page.inspect":
            CommandBus.shared.send(.inspectElement)

        default:
            // 反向搜索的四个引擎：id 形如 image.reverse.<engine>。
            let engine = PageContextMenuModel.reverseEngines.first { id == "image.reverse.\($0.id)" }
            guard let engine else { return }
            let encoded = URL(string: info.imageUrl)?.absoluteString
                .addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            openInNewTab(engine.template.replacingOccurrences(of: "%@", with: encoded))
        }
    }

    /// 系统分享面板（与工具栏分享按钮同款），锚在当前网页视图中部。
    private static func showSharePicker(items: [Any]) {
        guard let view = TabSessionCoordinator.shared.activeTabManager?.selectedTab?.browser.webView else { return }
        let picker = NSSharingServicePicker(items: items)
        let rect = NSRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        picker.show(relativeTo: rect, of: view, preferredEdge: .minY)
    }

    /// 用默认搜索引擎搜选区（地址栏同一套解析与模板）。
    private static func search(_ text: String) {
        guard let settings = AppState.live?.settings,
              let url = URLResolution.searchURL(query: text, target: URLResolution.defaultTarget(settings)) else { return }
        openInNewTab(url.absoluteString)
    }

    /// 翻译选区：走划词卡的同一旁路管道（旁路档案优先），译文复制到剪贴板并提示。
    private static func translate(_ text: String) {
        Task { @MainActor in
            do {
                let result = try await SelectionAssistService.stream(
                    text: text, mode: .translate, onDelta: { _ in },
                    onUsage: { prompt, completion, model in
                        AgentSessionStore.recordBypassUsage(kind: "selectionAssist", prompt: prompt,
                                                            completion: completion, model: model)
                    })
                copy(result)
                toast(String(format: String(localized: "Translation copied: %@"), String(result.prefix(120))))
            } catch {
                toast(error.localizedDescription)
            }
        }
    }

    /// 新窗口打开链接：先开窗，新窗的首标签要到下一拍才登记——晚一帧再导航
    /// （导航失败只是留在新标签页，不丢数据）。
    private static func openInNewWindow(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        CommandBus.shared.send(.newWindow)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            TabSessionCoordinator.shared.activeTabManager?.selectedTab?.browser.webView
                .load(URLRequest(url: url))
        }
    }

    /// 把图片加入运营战役素材库（v0.9.35 B-07）：先经既有 downloadForEdit 取图到临时文件，
    /// 再交给 CampaignAssetService 复制/生成变体/写 manifest；不弹保存面板、不访问外网。
    private static func addImageToCampaign(id: String, info: Info) {
        let raw = String(id.dropFirst("image.addToCampaign.".count))
        guard let campaignID = UUID(uuidString: raw) else {
            toast(String(localized: "Campaign not found."))
            return
        }
        downloadForEdit(urlString: info.imageUrl, pageURLString: info.pageUrl) { destination, _ in
            Task { @MainActor in
                defer { try? FileManager.default.removeItem(at: destination) }
                let pageTitle = TabSessionCoordinator.shared.activeTabManager?.selectedTab?.browser.pageTitle
                let result = CampaignAssetService.addFromFile(
                    campaignID: campaignID, sourcePath: destination.path,
                    sourceKind: .contextMenu, sourceURL: info.imageUrl,
                    pageURL: info.pageUrl, pageTitle: pageTitle,
                    channelSlugs: [])
                switch result {
                case .success(let outcome):
                    toast(outcome.added
                        ? String(localized: "Added to campaign assets.")
                        : String(localized: "This image is already in campaign assets."))
                case .failure(let error):
                    toast(error.message)
                }
            }
        }
    }

    /// 网图的去向（白板 / 贴屏）：先下载到临时目录，再交给素材互通。
    private static func handOffImage(_ handoff: CreativeHandoff.Destination, info: Info) {
        downloadForEdit(urlString: info.imageUrl, pageURLString: info.pageUrl) { file, displayName in
            let title = (displayName as NSString).deletingPathExtension
            Task { @MainActor in
                await CreativeHandoffActions.perform(handoff, asset: .init(title: title, fileURL: file))
            }
        }
    }

    /// 加入 VideoPro（图片片段，默认 3 秒）：编辑器已开就直接加；没开就在新标签
    /// 打开 VideoPro，等会话登记后再加（`openEditorIfNeeded`）。
    private static func addToVideoPro(_ file: URL) {
        Task { @MainActor in
            guard let store = await VideoProCommands.openEditorIfNeeded() else {
                toast(String(localized: "Could not open VideoPro"))
                return
            }
            let result = await VideoProCommands.apply(["action": "addimage", "path": file.path], store: store)
            if let error = result["error"] as? String { toast(error) }
        }
    }

    private static func item(_ title: String, action: @escaping () -> Void) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: #selector(MenuTarget.run(_:)), keyEquivalent: "")
        menuItem.target = MenuTarget.shared
        menuItem.representedObject = action
        menuItem.isEnabled = true
        return menuItem
    }

    /// NSMenuItem action 蹩脚桥：representedObject 挂闭包，单 target 统一执行。
    final class MenuTarget: NSObject {
        static let shared = MenuTarget()
        @objc func run(_ sender: NSMenuItem) {
            (sender.representedObject as? (() -> Void))?()
        }
    }

    // MARK: - 动作

    private static func sendToPhone(title: String, url: String?, text: String?, kind: String) {
        let sent = AppState.live?.remoteControlStore.sendToPhone(
            title: title, url: url, text: text, kind: kind) ?? false
        if !sent {
            toast(String(localized: "Remote app is not connected"))
        }
    }

    private static func openInNewTab(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        TabSessionCoordinator.shared.activeTabManager?.addTab(url: url.absoluteString)
    }

    /// 图片下载进图片编辑器：带页面 referer（防盗链站点），落临时目录。
    private static func editImage(urlString: String, pageURLString: String) {
        downloadForEdit(urlString: urlString, pageURLString: pageURLString) { destination, displayName in
            guard let manager = TabSessionCoordinator.shared.activeTabManager,
                  let tab = manager.selectedTab else { return }
            tab.browser.openImageEditor(url: destination, fileName: displayName)
            RecentLocalFiles.record(url: destination)
        }
    }

    /// 让 Agent 修图（v0.8.55 批 2）：下载 → 编辑器打开 → 把修图任务投递给
    /// Agent 会话（与菜单栏入口/定时任务同一投递口径）→ 亮出面板。
    /// 提示词走"看 → 修 → compare 自检"闭环（与 editImage 工具描述同一句式）。
    private static func askAgentFixImage(urlString: String, pageURLString: String) {
        downloadForEdit(urlString: urlString, pageURLString: pageURLString) { destination, displayName in
            guard let manager = TabSessionCoordinator.shared.activeTabManager,
                  let tab = manager.selectedTab else { return }
            tab.browser.openImageEditor(url: destination, fileName: displayName)
            RecentLocalFiles.record(url: destination)
            // 投递口径与菜单栏快速入口一致：deliveryTarget（最新注册的会话）。
            guard let session = AgentScheduler.shared.deliveryTarget else {
                toast(String(localized: "Open the Agent panel once to start a session first"))
                return
            }
            let path = destination.path
            session.sendMessage("""
                这张图片已在图片编辑器中打开（文件：\(path)）。请先用 lookImage 看图再动手：\
                修正曝光与色彩、突出主体、清理明显瑕疵（水印、杂物），必要时裁剪构图；\
                改完用 lookImage compare 自检，通过后保存并简述你做了什么。
                """)
            NotificationCenter.default.post(name: .desireShowAgentPanel, object: nil)
        }
    }

    /// 共用下载（编辑器/Agent 修图两条入口）：带页面 referer（防盗链站点），
    /// 落临时目录；成功回调在主线程。
    private static func downloadForEdit(urlString: String, pageURLString: String,
                                        completion: @escaping (URL, String) -> Void) {
        guard let url = URL(string: urlString) else { return }
        var request = URLRequest(url: url)
        if let page = URL(string: pageURLString) {
            request.setValue(page.absoluteString, forHTTPHeaderField: "Referer")
            request.setValue(page.host ?? "", forHTTPHeaderField: "Origin")
        }
        ProxyEnvironment.session.dataTask(with: request) { data, response, _ in
            guard let data, let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode), !data.isEmpty else {
                DispatchQueue.main.async { toast(String(localized: "Could not download this image")) }
                return
            }
            let ext = inferExtension(data: data, response: response)
            let destination = FileManager.default.temporaryDirectory
                .appendingPathComponent("desire-edit-\(UUID().uuidString).\(ext)")
            do {
                try data.write(to: destination, options: .atomic)
            } catch {
                DispatchQueue.main.async { toast(error.localizedDescription) }
                return
            }
            let displayName = url.lastPathComponent.isEmpty
                ? destination.lastPathComponent : url.lastPathComponent
            DispatchQueue.main.async { completion(destination, displayName) }
        }.resume()
    }

    private nonisolated static func inferExtension(data: Data, response: URLResponse?) -> String {
        if let mime = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") {
            if mime.contains("png") { return "png" }
            if mime.contains("webp") { return "webp" }
            if mime.contains("gif") { return "gif" }
        }
        if data.starts(with: Data([0x89, 0x50, 0x4E, 0x47])) { return "png" }
        if data.starts(with: Data([0xFF, 0xD8])) { return "jpg" }
        if data.starts(with: Data([0x47, 0x49, 0x46])) { return "gif" }
        if data.count > 12, data[8] == 0x57, data[9] == 0x45, data[10] == 0x42, data[11] == 0x50 { return "webp" }
        return "png"
    }

    /// 失败提示：悬浮球 toast 是既有的全局瞬态通道（AgentBallPanel.actionToast）。
    private static func toast(_ message: String) {
        Task { @MainActor in
            AgentBallPanel.shared.flashToast(message)
        }
    }
}
