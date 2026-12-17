//
//  LargeImageGuard.swift
//  Desire
//
//  大图护栏的 AppKit 侧（v0.8.91 件 14）：读文件头 → 按 LargeImagePolicy 判定 →
//  确认档/拒绝档先弹确认框 → 按用户的选择解码原图或缩小后的副本。打开、置入、
//  新建画布三条路都过这里。判定与算术在 LargeImagePolicy（纯逻辑、进 harness）。
//
//  确认框是附着在窗口上的 sheet（不是 runModal）：主线程不进模态循环，桥照常
//  可用——自动化经 `GET /image/large/pending` 看它在问什么、`POST /image/large/answer`
//  回答，不必去点按钮。
//

import AppKit
import ImageIO

@MainActor
enum LargeImageGuard {
    enum Choice: String { case openOriginal, downsample, cancel }

    enum Outcome {
        /// 解码结果（加载失败时位图为 nil）；`downsampledFrom` 是缩小前的"宽×高"。
        case image(CGImage?, downsampledFrom: String?)
        case cancelled
    }

    /// 正在等的那一问（桥读）。
    struct Prompt: Equatable {
        /// confirm / reject。
        var tier: String
        /// image / canvas。
        var context: String
        var megapixels: String
        var gigabytes: String
        var range: String = ""
        var assumptions: [String] = []
    }

    /// 确认框问的是哪条路——画布没有"打开缩小副本"这一说。
    private enum Context: Sendable { case image, canvas }

    // MARK: - 判定

    /// 读文件头拿像素尺寸（不解码位图）。读不到回 nil——调用方照常加载，由加载器报错。
    static func pixelSize(of url: URL) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0 else {
            return nil
        }
        return (width, height)
    }

    /// 读文件头（不解码像素）估算内存区间与假设；位深读不到按 8bit 低置信。
    static func headerBudget(for url: URL) -> ImageMemoryBudgetCore.Budget? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              width > 0, height > 0 else { return nil }
        let rawBits = (properties[kCGImagePropertyDepth] as? NSNumber)?.intValue
        let bits = rawBits.flatMap { $0 == 8 || $0 == 16 ? $0 : nil }
        return try? LargeImagePolicy.budget(
            width: width, height: height, layers: 1, bitsPerComponent: bits,
            masks: 0, hasSelection: false, historySteps: nil,
            exportBuffer: true).get()
    }

    /// 这个文件会不会先弹确认框（确认档或拒绝档）。
    static func needsPrompt(for url: URL) -> Bool {
        guard let size = pixelSize(of: url) else { return false }
        return LargeImagePolicy.decide(pixels: size.width * size.height) != .normal
    }

    /// 加载一张图：普通尺寸直接解码；确认档/拒绝档先问，再按选择解码。
    /// 缩小副本走 ImageIO 的缩略图路径——解码时就缩小，不先生成原尺寸位图。
    static func load(from url: URL) async -> Outcome {
        let size = pixelSize(of: url) ?? (0, 0)
        let decision = LargeImagePolicy.decide(pixels: size.width * size.height)
        if decision == .normal { return .image(ImageTransforms.load(from: url), downsampledFrom: nil) }
        let budget = headerBudget(for: url)
        switch await ask(decision, context: .image, size: size, budget: budget) {
        case .cancel:
            return .cancelled
        case .openOriginal:
            return .image(ImageTransforms.load(from: url), downsampledFrom: nil)
        case .downsample:
            let target = LargeImagePolicy.downsampledSize(width: size.width, height: size.height)
            return .image(ImageTransforms.loadDownsampled(from: url, width: target.width, height: target.height),
                          downsampledFrom: "\(size.width)×\(size.height)")
        }
    }

    /// 置入：与"打开"同一道关——大图先问，再按选择解码后交给文档。
    @discardableResult
    static func place(from url: URL, into document: ImageEditorDocument) async -> UUID? {
        switch await load(from: url) {
        case .cancelled: return nil
        case .image(let image, _):
            guard let image else { return nil }
            return document.placeImage(image, name: url.lastPathComponent)
        }
    }

    /// 新建这么大的画布行不行：普通尺寸直接放行，确认档等用户点头，拒绝档只给取消。
    static func allowsCanvas(pixels: Int) async -> Bool {
        let decision = LargeImagePolicy.decide(pixels: pixels)
        if decision == .normal { return true }
        return await ask(decision, context: .canvas, size: nil) != .cancel
    }

    // MARK: - 确认框

    private static var pending: CheckedContinuation<Choice, Never>?
    private static var alertWindow: NSWindow?
    private static var asking: (decision: LargeImagePolicy.Decision, context: Context)?
    /// 正在等的问；没在问时为 nil。
    private(set) static var prompt: Prompt?

    /// 桥：程序化回答正在等的那一问（确认框当场收起）。没在问回 false。
    static func answer(_ choice: Choice) -> Bool {
        guard let continuation = pending else { return false }
        pending = nil
        prompt = nil
        asking = nil
        let window = alertWindow
        alertWindow = nil
        continuation.resume(returning: choice)
        if let sheet = window, let host = sheet.sheetParent {
            host.endSheet(sheet, returnCode: .abort)
        } else {
            window?.orderOut(nil)
        }
        return true
    }

    private static func ask(_ decision: LargeImagePolicy.Decision, context: Context,
                            size: (width: Int, height: Int)?,
                            budget: ImageMemoryBudgetCore.Budget? = nil) async -> Choice {
        let estimate: LargeImagePolicy.Estimate
        switch decision {
        case .normal: return .openOriginal
        case .confirm(let value): estimate = value
        case .reject(let value): estimate = value
        }
        asking = (decision, context)
        prompt = Prompt(tier: isReject(decision) ? "reject" : "confirm",
                        context: context == .canvas ? "canvas" : "image",
                        megapixels: estimate.megapixelsText,
                        gigabytes: estimate.residentGigabytesText,
                        range: budget?.rangeText ?? estimate.residentGigabytesText,
                        assumptions: budget?.assumptions ?? [])
        let alert = makeAlert(decision, context: context, estimate: estimate,
                              budget: budget, size: size)
        alertWindow = alert.window
        return await withCheckedContinuation { continuation in
            pending = continuation
            let completion: @Sendable (NSApplication.ModalResponse) -> Void = { response in
                Task { @MainActor in finish(response) }
            }
            if let host = NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.windows.first(where: \.isVisible) {
                alert.beginSheetModal(for: host, completionHandler: completion)
            } else {
                // 没有可附着的窗口（极少数）：退化成应用模态，点完当场收尾。
                finish(alert.runModal())
            }
        }
    }

    /// 确认框自己收尾（用户点了按钮 / 桥回答后结束 sheet）。已被 `answer` 收过的不再恢复。
    private static func finish(_ response: NSApplication.ModalResponse) {
        guard let continuation = pending, let asking else { return }
        pending = nil
        prompt = nil
        self.asking = nil
        alertWindow = nil
        continuation.resume(returning: choice(for: response, decision: asking.decision, context: asking.context))
    }

    /// 按钮顺序即返回码：第一个是取消，第二个/第三个按上下文；异常结束一律按取消。
    private static func choice(for response: NSApplication.ModalResponse,
                               decision: LargeImagePolicy.Decision, context: Context) -> Choice {
        // NSAlert 的按钮返回码：1000 / 1001 / 1002 = 第一个（取消）/ 第二个 / 第三个。
        let code = response.rawValue
        if code == 1000 || code == NSApplication.ModalResponse.abort.rawValue { return .cancel }
        let second = code == 1001
        let third = code == 1002
        switch context {
        case .canvas: return .openOriginal
        case .image:
            if isReject(decision) { return second ? .downsample : .cancel }
            if second { return .openOriginal }
            if third { return .downsample }
            return .cancel
        }
    }

    private static func isReject(_ decision: LargeImagePolicy.Decision) -> Bool {
        if case .reject = decision { return true }
        return false
    }

    private static func makeAlert(_ decision: LargeImagePolicy.Decision, context: Context,
                                  estimate: LargeImagePolicy.Estimate,
                                  budget: ImageMemoryBudgetCore.Budget?,
                                  size: (width: Int, height: Int)?) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        let megapixels = estimate.megapixelsText
        let gigabytes = budget?.rangeText ?? estimate.residentGigabytesText
        addButton(String(localized: "Cancel"), to: alert)
        switch (context, decision) {
        case (_, .normal):
            break
        case (.canvas, .confirm):
            alert.messageText = String(localized: "This is a large canvas")
            alert.informativeText = String(format: String(localized: "%@ megapixels — about %@ GB of memory while editing. Create it anyway?"),
                                           megapixels, gigabytes)
            addButton(String(localized: "Create"), to: alert)
        case (.canvas, .reject):
            alert.messageText = String(localized: "This canvas is too large")
            alert.informativeText = String(format: String(localized: "%@ megapixels — about %@ GB of memory while editing. The limit is 250 megapixels."),
                                           megapixels, gigabytes)
        case (.image, .confirm):
            alert.messageText = String(localized: "This is a large image")
            alert.informativeText = String(format: String(localized: "%@ megapixels — about %@ GB of memory while editing. Open the original, or open a smaller copy?"),
                                           megapixels, gigabytes)
            addButton(String(localized: "Open Original"), to: alert)
            addButton(String(localized: "Open a Smaller Copy"), to: alert)
        case (.image, .reject):
            let target = LargeImagePolicy.downsampledSize(width: size?.width ?? 0, height: size?.height ?? 0)
            alert.messageText = String(localized: "This image is too large to edit at full size")
            alert.informativeText = String(format: String(localized: "%@ megapixels — about %@ GB of memory while editing, which can make the app unresponsive. Open a smaller copy (%ld × %ld) instead, or cancel and resize the image in another tool."),
                                           megapixels, gigabytes, target.width, target.height)
            addButton(String(localized: "Open a Smaller Copy"), to: alert)
        }
        // 取消排第一（Esc）；回车给最后一个加进来的动作——缩小副本 / 创建。
        alert.buttons[0].keyEquivalent = "\u{1b}"
        alert.buttons.last?.keyEquivalent = "\r"
        return alert
    }

    private static func addButton(_ title: String, to alert: NSAlert) {
        let button = alert.addButton(withTitle: title)
        button.keyEquivalent = ""
    }
}
