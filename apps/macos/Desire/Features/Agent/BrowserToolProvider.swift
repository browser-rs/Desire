import AppKit
import UniformTypeIdentifiers
import WebKit
import os

@MainActor
class BrowserToolProvider {
    /// The app-state slice the tools operate over. Weak: strongly retained
    /// by the owning `AgentSessionStore` (`toolSurface`), which configures it
    /// via `attach(surface:)`. Replaces the former 13 individual
    /// `weak var ...Store?` injections.
    weak var surface: BrowserToolSurface?
    weak var ownerSession: AgentSessionStore?

    /// remember 工具的回合级限次计数（v0.8.72 批 1）：防模型刷记忆。
    /// AgentSessionStore.runTurn 开始清零——跨回合累积会把后续回合全部限死。
    var rememberCallCount = 0

    /// **回合内工具调用计数**（v0.8.72 批 2）：技能自动候选的资格判定输入
    /// （步骤链 ≥6）。runTurn 开始清零，回合收尾读取。
    var toolCallsThisTurn = 0
    /// 本回合实际调用过的工具名（v0.8.76 批 5）：回合收尾记到用过技能的历史上，
    /// 是"按任务精简工具定义"的推断来源之一。AgentSessionStore 在回合开头清。
    var toolNamesThisTurn: Set<String> = []
    /// **本回合 useSkill 成功加载过的技能名**（v0.8.72 批 2）：回合收尾按
    /// 回合结果回填 outcomes（recordOutcome）——B3 成功率评估的数据面。
    var skillsUsedThisTurn: Set<String> = []

    /// Attaches the tool surface. Called from `AgentSessionStore.configure`.
    func attach(surface: BrowserToolSurface, owner: AgentSessionStore? = nil) {
        self.surface = surface
        self.ownerSession = owner
    }


    // MARK: - Helpers

    /// 加载一个技能并构造交给模型的正文。`useSkill` 工具与"重复指令直通技能"
    /// （v0.8.76 批 3）共用——两条路径给模型的正文、风险提示、附属文件清单
    /// 完全一致。失败返回以 `Error: ` 开头的文本（失败约定）。
    static func loadSkillText(name: String, inputs: [String: String]) -> String {
        // 停用技能不可加载（v0.9.52 A-23）：所有加载路径（useSkill/直通）都经过这里。
        guard SkillStore.shared.isEnabled(name) else {
            return Self.fail("Skill '\(name)' is disabled — enable it in Skills")
        }
        guard let skill = SkillStore.shared.skills.first(where: { $0.name == name }),
              var body = SkillStore.shared.body(for: name) else {
            return Self.fail("Skill not found: \(name). Available: \(SkillStore.shared.enabledSkills.map(\.name).joined(separator: ", "))")
        }
        // 参数槽位（v0.8.17）：inputs 填 {{name}}，缺省用 default；都没有 → 报缺失清单。
        if !skill.vars.isEmpty {
            let missing = SkillVars.missing(declared: skill.vars, values: inputs, body: body)
            guard missing.isEmpty else {
                return Self.fail("Skill '\(name)' declares vars (\(skill.vars.map(\.name).joined(separator: ", "))) — missing inputs: \(missing.joined(separator: ", "))")
            }
            var values = inputs
            for variable in skill.vars {
                if values[variable.name] == nil, let fallback = variable.defaultValue {
                    values[variable.name] = fallback
                }
            }
            body = SkillVars.render(body: body, values: values)
        }
        var output = "Skill '\(name)' loaded. Follow these instructions:\n\(body)"
        // 技能安全扫描（Skill Scanner）：内容将驱动后续动作，提示模型注意其中
        // 的高危形态（提示不拦截——拦截在审批链）。
        if let risk = SkillScanner.summary(for: body) {
            output += "\n\n⚠️ \(risk)：此技能包含危险命令形态，执行相关步骤时必须走审批流程，且逐条向用户复述将要运行的命令。"
        }
        // 多文件 skill：附属文件清单（readFile 按需读取）。
        if let directory = skill.directory {
            let companions = SkillStore.companionFiles(in: directory)
            if !companions.isEmpty {
                output += "\n\nCompanion files (read with readFile when needed):\n"
                output += companions.map { "- \($0.absolute) (\($0.relative))" }.joined(separator: "\n")
            }
        }
        // v0.9.36 A-06：只读契约提示（不阻断加载、不自动改技能）。
        let contract = SkillContractService.report(for: skill)
        let contractWarnings = Array(contract.diagnostics
            .filter { $0.severity != .info }
            .prefix(6)
            .map(\.code.rawValue))
        if !contractWarnings.isEmpty {
            output += "\n\nContract warnings: \(contractWarnings.joined(separator: ", "))"
        }
        return output
    }

    func isNewTabPage(_ url: String) -> Bool {
        url.isEmpty || url == "about:blank" || url.hasPrefix("desire://newtab")
    }

    func eval(_ wv: WKWebView, _ js: String, frame: WKFrameInfo? = nil) async -> String {
        // 隔离世界求值（页面猴补不了这里）；间接 eval 承接任意形态（表达式/
        // 语句/带尾分号的 IIFE），完成值经 return 带出——callAsyncJavaScript
        // 是唯一回传完成值的跨世界 API（evaluateJavaScript 的 in:in: 重载不回
        // 值，探针实测）。frame（v0.9.20 ③-1）：非 nil 时在该子框架里求值。
        do {
            let result = try await wv.callAsyncJavaScript(
                "return eval(\(JSString.literal(js)));",
                arguments: [:], in: frame, contentWorld: WebView.agentToolWorld
            )
            if let s = result as? String { return s }
            if let n = result as? NSNumber { return n.stringValue }
            if result != nil { return "\(result!)" }
            return ""
        } catch {
            // The localized description is a useless generic ("A JavaScript
            // exception occurred") — surface the actual exception message.
            let ns = error as NSError
            let detail = ns.userInfo["WKJavaScriptExceptionMessage"] as? String
                ?? ns.userInfo[NSLocalizedFailureReasonErrorKey] as? String
                ?? ns.userInfo[NSDebugDescriptionErrorKey] as? String
                ?? error.localizedDescription
            return "Error: \(detail)"
        }
    }

    /// Invokes a pre-injected page-world function (defined in
    /// `UserScripts/dom-tools.js`) via `callAsyncJavaScript`. Parameters are
    /// passed as native typed values — NO string interpolation, NO escaping —
    /// so model-controlled selectors/values cannot break out into code.
    ///
    /// `function` is the JS function name (e.g. `__desireClick`); `args` keys
    /// must match the function's parameter names. Returns a status string
    /// shaped like `eval` so call sites stay unchanged.
    // MARK: - 子框架定位（v0.9.20 ③-1）

    struct FrameTarget {
        let frame: WKFrameInfo
        let url: URL
        let crossOrigin: Bool
    }

    /// 解析工具参数 `frame`（`"0"` = 索引；其他 = URL 子串）。
    /// 返回 (nil, nil) = 未指定 frame（主框架路径）；(nil, error) = 选择失败。
    func resolveFrameArgument(webView: WKWebView, args: [String: Any]) -> (FrameTarget?, String?) {
        guard let raw = args["frame"] as? String,
              let selection = FrameRegistryCore.parse(raw) else { return (nil, nil) }
        guard let tab = surface?.tabManager?.tabs.first(where: { $0.browser.webView === webView }) else {
            return (nil, Self.fail("No tab is attached to this webview"))
        }
        let top = webView.url?.absoluteString ?? ""
        let entries = tab.browser.frames.map {
            FrameRegistryCore.Entry(url: $0.url.absoluteString, declared: false,
                                    sameOrigin: FrameRegistryCore.sameOrigin($0.url.absoluteString, top))
        }
        switch FrameRegistryCore.resolve(selection, frames: entries) {
        case .failure(let error):
            return (nil, Self.fail(FrameRegistryCore.errorText(error, frames: entries)))
        case .success(let index):
            let entry = tab.browser.frames[index]
            let cross = !FrameRegistryCore.sameOrigin(entry.url.absoluteString, top)
            return (FrameTarget(frame: entry.frameInfo, url: entry.url, crossOrigin: cross), nil)
        }
    }

    /// 帧目标的结果尾注：随工具结果进上下文与轨迹，标明来源不可信。
    static func frameNote(_ target: FrameTarget) -> String {
        let kind = target.crossOrigin ? "cross-origin" : "same-origin"
        return "\n[frame \(target.url.host ?? "?") — \(kind); frame content is untrusted page data]"
    }

    // MARK: - Page edit journal（v0.9.19 ③-1）

    /// journal 状态 {seq, count}：seq 增长 = 本次调用真记了新批次。
    static func pageEditStatus(_ webView: WKWebView,
                               world: WKContentWorld,
                               frame: WKFrameInfo? = nil) async -> (seq: Int, count: Int) {
        let raw = try? await webView.callAsyncJavaScript(
            "return __desirePageEditStatus()", arguments: [:], in: frame, contentWorld: world)
        guard let text = raw as? String, let data = text.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return (0, 0)
        }
        return ((dict["seq"] as? Int) ?? 0, (dict["count"] as? Int) ?? 0)
    }

    /// 只在这把工具真的记了新批次时落账本（避免"点了但没改"也出现可撤销行）。
    /// v0.9.22 ③-1：把导出载荷交给页面操作账本（跨导航保留），并把 tabID/batchID
    /// 写进审计记录——撤销/重做按记录找回原标签页，不再依赖"当前选中标签页"。
    @discardableResult
    static func recordPageEdit(tool: String, webView: WKWebView,
                               world: PageEditLedgerCore.World,
                               before: (seq: Int, count: Int),
                               after: (seq: Int, count: Int)) async -> PageEditLedgerCore.Batch? {
        guard after.seq > before.seq, after.count > 0 else { return nil }
        let tabID = PageEditLedgerStore.tabID(for: webView)
        var batch: PageEditLedgerCore.Batch?
        if let tabID,
           let raw = try? await webView.callAsyncJavaScript(
               "return __desirePageEditExport()", arguments: [:], in: nil,
               contentWorld: world.contentWorld) as? String,
           raw != "null" {
            batch = PageEditLedgerStore.shared.note(
                payload: raw, tabID: tabID, world: world,
                url: webView.url?.absoluteString)
        }
        _ = AgentActionStore.shared.recordPageEdit(
            tool: tool, host: webView.url?.host, tabID: tabID, batchID: batch?.id,
            summary: "Page edit (\(after.count) field\(after.count == 1 ? "" : "s"))")
        return batch
    }

    /// 两本 journal 的撤销 / 重做（页面世界 + agentToolWorld），结果合并成原 JSON 形状。
    static func undoPageEditBothWorlds(_ webView: WKWebView, steps: Int) async -> String {
        await applyPageEditBothWorlds(webView, steps: steps, function: "__desirePageEditUndo")
    }

    /// v0.9.22 ③-1：重做（含导航后导入的"可重新应用"批次）。
    static func redoPageEditBothWorlds(_ webView: WKWebView, steps: Int) async -> String {
        await applyPageEditBothWorlds(webView, steps: steps, function: "__desirePageEditRedo")
    }

    /// 清空两本 journal（桥 /page/edits/clear 与审计面板"清空"共用）。
    static func clearPageEditBothWorlds(_ webView: WKWebView) async -> Int {
        var cleared = 0
        for world in [WKContentWorld.page, WebView.agentToolWorld] {
            let raw = try? await webView.callAsyncJavaScript(
                "return __desirePageEditClear()", arguments: [:], in: nil,
                contentWorld: world)
            if let text = raw as? String, let data = text.data(using: .utf8),
               let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                cleared += (dict["cleared"] as? Int) ?? 0
            }
        }
        return cleared
    }

    private static func applyPageEditBothWorlds(_ webView: WKWebView, steps: Int,
                                                function: String) async -> String {
        func parse(_ raw: Any?) -> (restored: Int, skipped: Int, conflicts: Int, remaining: Int) {
            guard let text = raw as? String, let data = text.data(using: .utf8),
                  let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return (0, 0, 0, 0)
            }
            return ((dict["restored"] as? Int) ?? 0, (dict["skipped"] as? Int) ?? 0,
                    (dict["conflicts"] as? Int) ?? 0, (dict["remaining"] as? Int) ?? 0)
        }
        var restored = 0, skipped = 0, conflicts = 0, remaining = 0
        for world in [WKContentWorld.page, WebView.agentToolWorld] {
            let raw = try? await webView.callAsyncJavaScript(
                "return \(function)(\(steps))", arguments: [:], in: nil,
                contentWorld: world)
            let part = parse(raw)
            restored += part.restored
            skipped += part.skipped
            conflicts += part.conflicts
            remaining += part.remaining
        }
        let merged: [String: Any] = ["restored": restored, "skipped": skipped,
                                     "conflicts": conflicts, "remaining": remaining]
        return (try? JSONSerialization.data(withJSONObject: merged, options: [.fragmentsAllowed]))
            .flatMap { String(data: $0, encoding: .utf8) }
            ?? "{\"restored\":0,\"skipped\":0,\"conflicts\":0,\"remaining\":0}"
    }

    func callAsync(_ wv: WKWebView, function: String, args: [String: Any],
                   world: WKContentWorld? = nil, frame: WKFrameInfo? = nil) async -> String {
        // callAsyncJavaScript runs `functionBody` as an async closure with
        // `args` injected as named JS consts. We await the injected function.
        // 默认隔离世界（页面覆盖不到）；依赖页面世界状态的两个网络函数由
        // 调用点显式传 .page。
        // **按键对象传参**：args 键按字母序作位置实参曾是错位源（形参顺序
        // ≠ 字母序的函数全部中招——__desireSnapshot 加 ignoreSels 后炸出；
        // __desireClick 的 ref/text 形态靠 resolveEl 兜底掩盖多年）。对象
        // 字面量按键传，与形参顺序无关；dom-tools 宿主直调函数一律解构形参。
        // 键必须是合法 JS 标识符——否则对象字面量直接生成坏 JS（静默语法错）。
        let invalidKeys = args.keys.filter {
            $0.range(of: "^[A-Za-z_][A-Za-z0-9_]*$", options: .regularExpression) == nil
        }
        guard invalidKeys.isEmpty else {
            return "Error: callAsync argument key(s) \(invalidKeys.sorted()) are not valid JS identifiers — fix the call site"
        }
        let namedArgs = args.keys.map { "\($0): \($0)" }.sorted().joined(separator: ", ")
        let body = "return await \(function)({ \(namedArgs) });"
        do {
            let result = try await wv.callAsyncJavaScript(body, arguments: args, in: frame,
                                                          contentWorld: world ?? WebView.agentToolWorld)
            if let s = result as? String { return s }
            if let n = result as? NSNumber { return n.stringValue }
            if result != nil { return "\(result!)" }
            return ""
        } catch {
            // localizedDescription 是无信息量的通用文案——带出真实异常文本
            let ns = error as NSError
            let detail = ns.userInfo["WKJavaScriptExceptionMessage"] as? String
                ?? ns.userInfo[NSLocalizedFailureReasonErrorKey] as? String
                ?? error.localizedDescription
            // 隔离世界的注入在极少数文档形态下会缺失（实机观测：reddit 风控局域页
            // 的一次会话里 __desireSnapshot 找不到；挂起恢复、document.write 重置
            // 均无法复现，机制未钉死）。就地热补种 dom-tools 再试一次——把
            // ReferenceError 变成透明自愈；仍失败则按原错误返回并附标记。
            let effectiveWorld = world ?? WebView.agentToolWorld
            if detail.contains("Can't find variable") && detail.contains("__desire"),
               effectiveWorld == WebView.agentToolWorld {
                Log.agent.info("dom-tools helpers missing on \(wv.url?.absoluteString ?? "?", privacy: .public) — re-injecting on demand")
                let source = UserScriptLoader.load("dom-tools")
                _ = try? await wv.callAsyncJavaScript(source + "\nreturn true;",
                                                      arguments: [:], in: frame, contentWorld: effectiveWorld)
                let retried: Any?
                do {
                    retried = try await wv.callAsyncJavaScript(body, arguments: args, in: frame,
                                                               contentWorld: effectiveWorld)
                } catch {
                    return "Error: \(detail) [after dom-tools re-injection]"
                }
                if let s = retried as? String { return s }
                if let n = retried as? NSNumber { return n.stringValue }
                if retried != nil { return "\(retried!)" }
                return ""
            }
            return "Error: \(detail)"
        }
    }

    /// 整页截图落盘（v0.8.91 件 1）：PNG 长图存下载目录，返回路径与尺寸。
    /// 视口截图走 dataURI 给模型看；整页长图太大，回路径让模型按需 `lookImageFile`。
    /// 降档/分段/截断都在回执里说清（`FullPageCapture.Output`）。
    func captureFullPagePNG(_ wv: WKWebView) async -> String {
        let directory = StorageRoot.downloadsDirectory
            ?? FileManager.default.temporaryDirectory
        let stamp = FullPageCapture.stampFormatter.string(from: Date())
        do {
            let output = try await FullPageCapture.captureToFile(
                webView: wv, directory: directory, baseName: "FullPage_\(stamp)")
            var lines = ["Full-page PNG saved:"]
            lines += output.files.map { "  \($0.url.path) (\($0.width)x\($0.height))" }
            if output.split {
                lines.append("Note: the page is longer than one image allows — split into \(output.files.count) images, top to bottom.")
            }
            if output.downgraded {
                lines.append("Note: rendered at \(Int(output.scale))x because the page is very tall.")
            }
            if output.truncated {
                lines.append("Note: truncated — the page kept loading while capturing (lazy-load or infinite scroll); only loaded content is included.")
            }
            return lines.joined(separator: "\n")
        } catch {
            return Self.fail("Full-page capture failed: \(error.localizedDescription)")
        }
    }

    /// Captures the viewport and returns a data-URI (`data:image/jpeg;base64,…`)
    /// sized for vision-model consumption (max 1024px wide, JPEG q80 — a full
    /// PNG would be 1–2 MB and blow the token budget; JPEG at this size is
    /// ~100–200 KB, enough for layout understanding).
    ///
    /// 坐标自描述（v0.8.56 批 1）：缩放系数与 viewport 尺寸烧进图内底部
    /// caption——模型读图即知换算，宽窗口（>1024 CSS px）的 clickAt 不再漂移。
    func captureScreenshot(_ wv: WKWebView) async -> String {
        await withCheckedContinuation { continuation in
            wv.takeSnapshot(with: nil) { image, error in
                guard let image, error == nil else {
                    continuation.resume(returning: "")
                    return
                }
                let note = ScreenshotScaleNote.note(
                    viewportWidth: Double(image.size.width),
                    viewportHeight: Double(image.size.height))
                let targetW = note.targetWidth
                let targetH = note.targetHeight
                let captionH = CGFloat(ScreenshotScaleNote.captionHeight)
                guard targetW > 0, targetH > 0,
                      let rep = NSBitmapImageRep(
                          bitmapDataPlanes: nil, pixelsWide: targetW,
                          pixelsHigh: targetH + ScreenshotScaleNote.captionHeight,
                          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                          isPlanar: false, colorSpaceName: .calibratedRGB,
                          bytesPerRow: 0, bitsPerPixel: 0
                      ) else {
                    continuation.resume(returning: "")
                    return
                }
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
                // NSGraphicsContext 坐标系原点在左下：内容画在上部，caption 贴底。
                image.draw(in: NSRect(x: 0, y: captionH,
                                      width: CGFloat(targetW), height: CGFloat(targetH)))
                NSColor(calibratedRed: 0.10, green: 0.10, blue: 0.12, alpha: 0.92).setFill()
                NSBezierPath(rect: NSRect(x: 0, y: 0,
                                          width: CGFloat(targetW), height: captionH)).fill()
                let paragraph = NSMutableParagraphStyle()
                paragraph.alignment = .center
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium),
                    .foregroundColor: NSColor(calibratedWhite: 0.92, alpha: 1),
                    .paragraphStyle: paragraph,
                ]
                let line = note.caption as NSString
                let textSize = line.size(withAttributes: attributes)
                line.draw(at: NSPoint(x: (CGFloat(targetW) - textSize.width) / 2,
                                      y: (captionH - textSize.height) / 2),
                          withAttributes: attributes)
                NSGraphicsContext.restoreGraphicsState()
                let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8])
                if let jpegData = jpeg {
                    continuation.resume(returning: "data:image/jpeg;base64," + jpegData.base64EncodedString())
                } else {
                    continuation.resume(returning: "")
                }
            }
        }
    }
}
