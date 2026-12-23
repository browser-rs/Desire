import AppKit
import UniformTypeIdentifiers
import WebKit

/// 页面媒体候选（嗅探 + DOM 扫描合并后的一条）。
/// `fromSniffer` 决定 listPageVideos 的输出形态（嗅探带 mime/size 元信息，
/// 扫描带来源），批量工具只消费 url/kind/isBlob。
struct PageMediaCandidate {
    let url: String
    let kind: String
    let mime: String
    let source: String
    let isBlob: Bool
    let displaySize: String?
    let fromSniffer: Bool
}

/// Tool dispatcher: resolves a single tool call against the `surface`.
/// Split out of `BrowserToolProvider` so the Store class holds only state
/// + small helpers. The `surface` is guarded at the top of `execute`.
extension BrowserToolProvider {
    /// 把任意 JS 结果**转成可返回给模型的字符串**：DOM 节点给 outerHTML、类数组给
    /// 长度 + 前几项预览、对象走 JSON（失败退 String）。`executeJS` 遇到"返回结果的
    /// 类型不受支持"时用它重跑——那正是把模型逼去 runCommand（再超时 120s）的源头。
    /// - Parameter expressionForm: true = 代码按**表达式**包裹 `(code)`（裸表达式
    ///   如 `document.title` 能直接取值）；false = 按**语句块**包裹 `{ code }`
    ///   （`return x` / `var x=1` 等语句走这里，return 值照常拿到）。
    static func jsStringifyScript(_ code: String, expressionForm: Bool = false) -> String {
        let wrapped = expressionForm ? "( " + code + " )" : "{ " + code + " }"
        return """
        function __desirePreview(value) {
            if (value === undefined) return 'undefined';
            if (value === null) return 'null';
            const type = typeof value;
            if (type === 'string') return value;
            if (type === 'number' || type === 'boolean') return String(value);
            if (value.nodeType === 1) return String(value.outerHTML || value).slice(0, 4000);
            if (value.nodeType === 3) return String(value.nodeValue || '');
            if (typeof value.length === 'number' && typeof value !== 'function') {
                const parts = [];
                for (let i = 0; i < Math.min(value.length, 20); i++) {
                    const item = value[i];
                    if (item && item.nodeType === 1) parts.push('<' + item.tagName.toLowerCase() + '>');
                    else if (typeof item === 'string') parts.push(JSON.stringify(item.slice(0, 40)));
                    else parts.push(String(item).slice(0, 40));
                }
                return '[' + value.length + ' items] ' + parts.join(', ');
            }
            try { const s = JSON.stringify(value); if (s !== undefined && s !== null) return s.slice(0, 4000); } catch (e) {}
            try { return String(value).slice(0, 4000); } catch (e) { return '[unserializable]'; }
        }
        let __desireValue;
        try {
            __desireValue = await (async () => __DESIRE_CODE__)();
        } catch (e) {
            return 'Error: ' + (e && e.message ? e.message : String(e));
        }
        return __desirePreview(__desireValue);
        """
        .replacingOccurrences(of: "__DESIRE_CODE__", with: wrapped)
    }

    /// executeJS 的单次执行结果。parseFailed 只在**表达式形态解析失败**
    /// （整个 body 未执行）时出现——调用方据此回退语句形态。
    enum JSRunOutcome {
        case value(String)
        case parseFailed(String)
    }

    /// 多窗口 Agent：按 `window` 参数（会话短 id / 全 id）解析目标窗口的
    /// TabManager。返回 nil = 参数缺失或找不到（调用方决定回落自己窗口或报错）。
    func resolveWindowTarget(_ raw: String?) -> TabManager? {
        guard let raw, !raw.isEmpty else { return nil }
        // v0.8.52：window 参数现在同时接受窗口 session id（8 位前缀）与
        // 既有 agent 会话短 id——统一收口在 TabWindowMove.resolve。
        return TabWindowMove.resolve(raw)
    }

    /// `executeJS` 的单次执行：callAsyncJavaScript 跑包装器（预览转换 +
    /// 异常带 message），解析失败区分为 parseFailed，运行时失败按失败约定返回。
    func runJSOnce(_ webView: WKWebView, code: String, expressionForm: Bool) async -> JSRunOutcome {
        do {
            let out = try await webView.callAsyncJavaScript(
                Self.jsStringifyScript(code, expressionForm: expressionForm),
                arguments: [:], in: nil, contentWorld: .page
            ) as? String
            return .value(out?.isEmpty == false ? out! : "Executed (no return value)")
        } catch {
            let ns = error as NSError
            let detail = ns.userInfo["WKJavaScriptExceptionMessage"] as? String
                ?? ns.userInfo[NSLocalizedFailureReasonErrorKey] as? String
                ?? error.localizedDescription
            if expressionForm, detail.contains("SyntaxError") {
                return .parseFailed(detail)
            }
            return .value(Self.fail("JS exception — \(detail)"))
        }
    }

    /// 工具失败的**统一约定**：失败一律返回 `Error: ` 前缀的文本。
    ///
    /// 谁在消费它：① `runMechanicalVerification` 的"本轮所有工具都失败"硬判据；
    /// ② 轨迹里每步的 `threwError` 标记；③ 模型自己（`Error:` 是它识别失败、换路
    /// 重试的信号）。**口径**：动作没能执行（参数缺失/非法、目标不存在、前置不满足、
    /// 操作出错）才算失败；**查询成功但结果为空**（"No bookmarks"、"No history
    /// entries"…）不是失败 —— 那是工具给出的正常答案。
    static func fail(_ message: String) -> String { "Error: " + message }

    /// 合并"网络嗅探 + DOM/meta 扫描"的页面媒体候选。listPageVideos 与
    /// downloadAllPageVideos 共用同一份采集（顺序：嗅探在前，扫描去重追加）。
    func pageMediaCandidates(_ webView: WKWebView) async -> [PageMediaCandidate] {
        let sniffed = surface?.tabManager?.tabs
            .first(where: { $0.browser.webView === webView })?
            .browser.detectedMedia ?? []
        let scan = await callAsync(webView, function: "__desireScanMedia", args: [:])
        var scanned: [(url: String, kind: String, mime: String, source: String, isBlob: Bool)] = []
        if let data = scan.data(using: .utf8),
           let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let items = obj["items"] as? [[String: Any]] {
            for item in items {
                guard let url = item["url"] as? String else { continue }
                scanned.append((
                    url,
                    item["kind"] as? String ?? "video",
                    item["mime"] as? String ?? "",
                    item["source"] as? String ?? "dom",
                    item["isBlob"] as? Bool ?? false
                ))
            }
        }

        var candidates: [PageMediaCandidate] = []
        var seen = Set<String>()
        for entry in sniffed where !seen.contains(entry.url) {
            seen.insert(entry.url)
            candidates.append(PageMediaCandidate(
                url: entry.url, kind: entry.kind.rawValue, mime: entry.mime,
                source: entry.source, isBlob: false,
                displaySize: entry.displaySize, fromSniffer: true
            ))
        }
        for entry in scanned where !seen.contains(entry.url) {
            seen.insert(entry.url)
            candidates.append(PageMediaCandidate(
                url: entry.url, kind: entry.kind, mime: entry.mime,
                source: entry.source, isBlob: entry.isBlob,
                displaySize: nil, fromSniffer: false
            ))
        }
        return candidates
    }

    /// 视觉兜底工具族（坐标类，canvas/自绘 UI 点击/拖拽/滚轮）——这些动作
    /// 改的是画布内部像素，DOM 指纹看不见，后验走像素对比兜底。
    static let pixelVerifyTools: Set<String> = ["clickAt", "drag", "scrollAt"]

    /// 视口灰度缩略图（clickAt 像素后验用）：160px 宽、逐字节灰阶。
    /// 快照失败 = nil（调用方退回纯 DOM 指纹判定）。
    static func grayThumbnail(in webView: WKWebView) async -> [UInt8]? {
        guard let image = try? await webView.takeSnapshot(configuration: nil),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        return PixelDiff.grayscale(cg)
    }

    /// 页面指纹（核验用）：URL/标题/正文长度/节点数。取不到 = nil（unknown）。
    private static func fingerprint(in webView: WKWebView) async -> PostActionVerifier.Fingerprint? {
        let js = "(function(){var b=document.body;return JSON.stringify({u:location.href,t:document.title||'',n:b?b.innerText.length:0,c:document.getElementsByTagName('*').length});})()"
        guard let raw = try? await webView.evaluateJavaScript(js) as? String,
              let data = raw.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        return PostActionVerifier.Fingerprint(
            url: object["u"] as? String ?? "",
            title: object["t"] as? String ?? "",
            textLength: object["n"] as? Int ?? 0,
            nodeCount: object["c"] as? Int ?? 0)
    }

    func execute(_ call: AgentToolCall, in webView: WKWebView) async -> String {
        if Task.isCancelled { return Self.fail("cancelled by user") }
        // 计划模式硬闸（v0.9.20 ②-1）：未批准计划前，只读工具与 proposePlan 之外
        // 一律不执行——不依赖模型自觉。
        if let session = ownerSession, session.planBlockedNow,
           PlanModeCore.isBlocked(call.function.name) {
            return Self.fail("plan mode — call proposePlan and wait for the user's approval before using \(call.function.name)")
        }
        toolCallsThisTurn += 1
        toolNamesThisTurn.insert(call.function.name)
        let leasedTabID = ownerSession?.boundTabManager?.selectedTab?.id
        if let leasedTabID { AgentScheduler.shared.acquireTabLease(leasedTabID) }
        defer {
            if let leasedTabID { AgentScheduler.shared.releaseTabLease(leasedTabID) }
        }
        // 动作后核验（v0.8.25）：副作用动作执行前取一次页面指纹，执行后
        // 等到变化或稳定（≤1s），给模型一个 [verify] 结论。
        let needsVerify = PostActionVerifier.tools.contains(call.function.name)
        let pre = needsVerify ? await Self.fingerprint(in: webView) : nil
        // clickAt 像素后验预取（v0.8.56）：canvas/自绘 UI 点击后 DOM 指纹
        // 纹丝不动，指纹判"未变化"会误导模型弃用刚生效的操作——落点前后
        // 各抓一张灰度缩略图做像素对比兜底。坐标 scroll/drag 同理（地图
        // 平移/画布拖拽也不动 DOM）。
        let usesPixelVerify = Self.pixelVerifyTools.contains(call.function.name)
        let visualPre = usesPixelVerify ? await Self.grayThumbnail(in: webView) : nil
        // F-21 任务页账本：执行前记录标签集合/目标页，执行成功后按新增/关闭/导航记账。
        let ledgerManager = surface?.tabManager
        let preTabIDs = Set((ledgerManager?.tabs ?? []).map(\.id))
        let ledgerTargetTabID = ledgerManager?.tabs.first(where: { $0.browser.webView === webView })?.id
            ?? ledgerManager?.selectedTab?.id
        // 超时分级 + 结果预算（v0.8.51 批 3）：默认 120s 兜底，长任务工具不套；
        // 超限结果显式截断（见 BrowserToolProvider+ResultPolicy）。
        var result = await Self.withToolTimeout(call.function.name) { [self] in
            await self.executeBody(call, in: webView)
        }
        if !result.hasPrefix("Error:") {
            TaskPageLedgerService.shared.recordToolOutcome(
                session: ownerSession, manager: ledgerManager, toolName: call.function.name,
                preTabIDs: preTabIDs, targetTabID: ledgerTargetTabID, result: result)
        }
        // 观测缓存（v0.8.25）：副作用动作可能重排 DOM，缓存整体作废。
        if needsVerify { PageObservationCache.shared.invalidate(webView: webView) }
        if needsVerify, !result.hasPrefix("Error:") {
            var after = await Self.fingerprint(in: webView)
            var tries = 0
            var pixelsChanged = false
            while tries < 4,
                  PostActionVerifier.verdict(before: pre, after: after) == .unchanged {
                // 像素对比兜底（clickAt）：像素先变就提前收口，不再等 DOM。
                if usesPixelVerify, let visualPre,
                   let visualPost = await Self.grayThumbnail(in: webView),
                   PixelDiff.changedRatio(visualPre, visualPost) > PixelDiff.changedThreshold {
                    pixelsChanged = true
                    break
                }
                try? await Task.sleep(nanoseconds: 250_000_000)
                after = await Self.fingerprint(in: webView)
                tries += 1
            }
            var verdict = PostActionVerifier.verdict(before: pre, after: after)
            if pixelsChanged { verdict = .changed }
            result += PostActionVerifier.annotation(verdict)
            // 登录态引导（v0.8.25）：落到登录页时给出两条可行路径。
            let hasPasswordField = (try? await webView.evaluateJavaScript(
                "(function(){return !!document.querySelector('input[type=password]');})()") as? Bool) ?? false
            result += PostActionVerifier.loginHint(hasPasswordField: hasPasswordField)
        }
        // 结果收口（2026-11-15）：超预算**转存全文**而非硬截断——上下文只留
        // "头 4000 + 尾 1000 + 文件路径标记"，检索走 getToolResult（query/
        // offset/length，转存结果自动回退读文件）或 readFile。此前 24k/48k
        // 一刀切丢尾巴，小说级长文本直接被砍（用户定案：大文件转存 + 按需
        // 检索）。图片结果不走文本预算。
        if ToolResultDispatch.isImage(result) || MCPContentCore.isEnvelope(result) { return result }
        let budget = ToolResultBudget.budget(for: call.function.name)
        if result.count > budget {
            return ToolResultSpill.spill(
                result, tool: call.function.name, callID: call.id,
                directory: AgentWorkspace.shared.directory
                    .appendingPathComponent("tool-results", isDirectory: true))
        }
        return result
    }

    private func executeBody(_ call: AgentToolCall, in webView: WKWebView) async -> String {
        let args = (try? JSONSerialization.jsonObject(with: call.function.arguments.data(using: .utf8) ?? Data()) as? [String: Any]) ?? [:]
        // Tools resolve their store targets through the surface. If it isn't
        // attached yet, only the pure-webview tools (which don't touch a
        // store) would work — fail fast for the rest with a clear message.
        guard let surface else {
            return Self.fail("Tool surface not configured")
        }
        // 接管锁（v0.8.23）：用户在手动操作这个浏览面时，Agent 工具让路，
        // 明确报错而不是静默失败或和用户抢。
        if let lockedManager = surface.tabManager {
            if let lockReason = SurfaceLock.shared.reason(for: lockedManager) {
                return Self.fail("surface is being used by the user (peek: \(lockReason)); retry after they finish")
            }
            // 标签级锁（v0.8.25）：工具目标页被用户接管时只挡这一页，其他标签照常。
            let targetIndex = args["index"] as? Int
            let targetTab = targetIndex.flatMap {
                lockedManager.tabs.indices.contains($0) ? lockedManager.tabs[$0] : nil
            } ?? lockedManager.selectedTab
            if let targetTab, let reason = SurfaceLock.shared.reason(for: targetTab) {
                if reason == "user takeover" {
                    return Self.fail("page-taken-over — this page is being used by the user; ask them to hand it back or use another tab")
                }
                return Self.fail("this page is being used by the user (peek: \(reason)); try another tab or wait")
            }
        }
        // F-21：账本里的显式接管（非 Peek 的 user takeover）同样让 Agent 让路。
        if let ledgerError = TaskPageLedgerService.shared.blockedToolError(
            session: ownerSession, manager: surface.tabManager, args: args,
            toolName: call.function.name) {
            return ledgerError
        }
        // ARCH-2：按域拆分——先「页面/数据」域，再「DOM/系统」域，最后本文件
        // 的 Utilities 尾段（wait/waitForElement/executeJS/fillLogin 等）。
        // 域返回 nil = 不认识该工具，继续往下问。
        if let handled = await executeTranslationTools(call, args: args, surface: surface, in: webView) { return handled }
        if let handled = await executePageTools(call, args: args, surface: surface, in: webView) { return handled }
        if let handled = await executeDOMAndSystemTools(call, args: args, surface: surface, in: webView) { return handled }
        switch call.function.name {
        // --- Utilities ---
        case "purchaseHistory":
            return purchaseHistoryTool(args)

        case "outboundHistory":
            return outboundHistoryTool(args)

        case "sendEmail":
            return await sendEmailTool(args: args)

        case "listWindows":
            return listBrowserWindows()

        case "focusWindow":
            return focusWindowTool(args)

        case "moveTabToWindow":
            return moveTabToWindowTool(args)

        case "organizeWindows":
            return await organizeWindowsTool(args)

        case "wait":
            // Capped so a misbehaving plan can't stall the loop for minutes.
            let ms = min(args["ms"] as? Int ?? 1000, 60_000)
            try? await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000)
            if Task.isCancelled { return "[Cancelled]" }
            return "Waited \(ms)ms"

        case "waitForElement":
            let sel = args["selector"] as? String ?? ""
            let timeout = min(args["timeout"] as? Int ?? 5000, 60_000)
            return await callAsync(webView, function: "__desireWaitForElement", args: ["selector": sel, "timeout": timeout])

        // 0.3.7 批注：当前页高亮（页面实时收集，含未持久化的）。
        case "getPageHighlights":
            let raw = await callAsync(webView, function: "__desireCollectHighlights", args: [:])
            guard let data = raw.data(using: .utf8),
                  let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                  !list.isEmpty else {
                return "No highlights on this page"
            }
            let colors = ["yellow", "green", "blue", "pink"]
            return list.enumerated().map { i, h -> String in
                let text = h["text"] as? String ?? ""
                let ci = (h["colorIndex"] as? Int ?? 0)
                return "[\(i + 1)] (\(colors[min(ci, colors.count - 1)])) \(text)"
            }.joined(separator: "\n")

        // 网页高亮（v0.9.19 ③-2）：按 quote + 上下文标一条并入库。
        case "annotatePage":
            let quote = (args["quote"] as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !quote.isEmpty else { return "Error: quote required" }
            guard let url = webView.url?.absoluteString,
                  url.hasPrefix("http") || url.hasPrefix("file") else {
                return "No page loaded"
            }
            let colors = AnnotationStore.palette
            let colorName = (args["color"] as? String)?.lowercased() ?? "yellow"
            let colorIndex = colors.firstIndex(of: colorName) ?? 0
            let note = (args["note"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let highlight = AnnotationStore.shared.add(
                url: url, text: quote, colorIndex: colorIndex,
                note: (note?.isEmpty ?? true) ? nil : note,
                title: webView.title ?? "")
            var payload: [String: Any] = [
                "id": highlight.id.uuidString, "quote": quote,
                "colorIndex": colorIndex,
            ]
            if let note, !note.isEmpty { payload["note"] = note }
            let result = await callAsync(webView, function: "__desireAddHighlightFromQuote",
                                         args: payload)
            if result == "ok" {
                let suffix = (note?.isEmpty ?? true) ? "" : " — note saved"
                return "Highlighted (\(colors[colorIndex])): \(quote.prefix(80))\(suffix)"
            }
            return "Stored the highlight, but the quote could not be located uniquely on the page (ambiguous or changed)."

        // 0.3.6 智能登录：填存档凭据（dangerous 级——gate 已在上游拦截）。
        case "fillLogin":
            guard let host = webView.url?.host, !host.isEmpty else {
                return "No page loaded"
            }
            let entries = surface.passwordStore.find(domain: host)
            guard let cred = entries.first else {
                return "No stored credential for \(host)"
            }
            let submit = args["submit"] as? Bool ?? false
            let result = await callAsync(webView, function: "__desireFillLogin",
                                         args: ["user": cred.username, "pass": cred.password,
                                                "submit": submit])
            return result + (submit ? " (submitted)" : "")

        // 0.3.2 页面感知：统一等待原语——替代盲 sleep。
        case "waitFor":
            let timeout = min(args["timeout"] as? Int ?? 8000, 60_000)
            if let text = args["text"] as? String, !text.isEmpty {
                return await callAsync(webView, function: "__desireWaitForText",
                                       args: ["text": text, "timeout": timeout])
            }
            if let sel = args["selector"] as? String, !sel.isEmpty {
                return await callAsync(webView, function: "__desireWaitForElement",
                                       args: ["selector": sel, "timeout": timeout])
            }
            let quiet = min(args["quietMs"] as? Int ?? 500, 5000)
            // 依赖页面世界的 XHR/fetch 猴补（隔离世界补丁拦不到页面请求）
            return await callAsync(webView, function: "__desireWaitForNetworkIdle",
                                   args: ["timeout": timeout, "quietMs": quiet],
                                   world: WKContentWorld.page)

        case "executeJS":
            // 失败约定：这里曾是裸 "Missing code"，机械核验按 `Error: ` 前缀
            // 统计认不出它（BUG-4）。
            guard let code = args["code"] as? String else { return Self.fail("Missing code") }
            // 按站点禁用 JavaScript（v0.8.95 件 6）：宿主侧 evaluateJavaScript
            // 仍然能跑，但页面自己不会执行——直接给模型一个明确结论，别让它
            // 反复重试或改用 runCommand。
            if let host = webView.url?.host?.lowercased(),
               let site = AppState.live?.siteSettingsStore.javaScript(for: host),
               !SiteJavaScriptPolicy.allows(
                   site: site, global: AppState.live?.settings.isJavaScriptEnabled ?? true) {
                return Self.fail("JavaScript is disabled for this site")
            }
            // **单次执行**：工具代码可能带副作用（点击/提交/改 DOM）——旧实现
            // 在失败回退时把同一份代码再跑 1-2 次（包装器重跑拿可序列化值 +
            // 裸跑拿异常信息），副作用翻倍。现在只跑一次：
            //  · 表达式形态优先（裸表达式 `document.title` 直接取值；DOM 节点等
            //    不可序列化结果由包装器转字符串——曾把模型逼去 runCommand 超时）；
            //  · 表达式形态报 **SyntaxError** = 解析期失败、**尚未执行任何代码**，
            //    回退语句形态安全（`return x` 等语句代码走这里）；
            //  · 运行时错误绝不重跑——异常信息经包装器 catch 直接带出
            //    （WKJavaScriptExceptionMessage 的拿法保留在这一条路径里）。
            switch await runJSOnce(webView, code: code, expressionForm: true) {
            case .value(let text):
                return text
            case .parseFailed:
                // 表达式形态解析失败（尚未执行任何代码）→ 语句形态。
                switch await runJSOnce(webView, code: code, expressionForm: false) {
                case .value(let text):
                    return text
                case .parseFailed(let message):
                    return Self.fail("JS exception — \(message)")
                }
            }
        case "transcribeVideo":
            guard let path = args["path"] as? String, !path.isEmpty else {
                return Self.fail("Missing path")
            }
            guard let id = VideoTranscribeJobs.shared.start(
                path: path, language: args["language"] as? String) else {
                return Self.fail("No such file: \(path)")
            }
            return "Started transcription job \(id.uuidString) for \(path). The SRT is written next to the video; poll transcribeVideoStatus with this id."
        case "transcribeVideoStatus":
            guard let raw = args["id"] as? String, let id = UUID(uuidString: raw) else {
                return Self.fail("Missing id")
            }
            guard let job = VideoTranscribeJobs.shared.status(id: id) else {
                return Self.fail("No such job: \(raw)")
            }
            var line = "Transcription \(job.state) — \(job.path)"
            if job.state == "done" { line += " (\(job.cueCount) cues, SRT: \(job.srtPath ?? "?"))" }
            if let error = job.error { line += " — \(error)" }
            return line
        case "translateSubtitles":
            guard let store = VideoEditorStore.active else {
                return Self.fail("No open video editor")
            }
            let trackID: UUID? = (args["track"] as? String).flatMap { raw -> UUID? in
                if let id = UUID(uuidString: raw) { return id }
                return store.textTracks.first { $0.name == raw }?.id
            }
            guard let id = SubtitleTranslationJobs.shared.start(
                store: store, trackID: trackID, target: args["target"] as? String) else {
                return Self.fail("No subtitle cues to translate")
            }
            return "Started subtitle translation job \(id.uuidString). Poll translateSubtitlesStatus with this id."
        case "translateSubtitlesStatus":
            guard let raw = args["id"] as? String, let id = UUID(uuidString: raw) else {
                return Self.fail("Missing id")
            }
            guard let job = SubtitleTranslationJobs.shared.status(id: id) else {
                return Self.fail("No such job: \(raw)")
            }
            var line = "Subtitle translation \(job.state) — \(job.done)/\(job.total) → \(job.target)"
            if let track = job.trackID { line += " (new track: \(track.uuidString))" }
            if let error = job.error { line += " — \(error)" }
            return line
        case "editVideoPro":
            guard let action = args["action"] as? String, !action.isEmpty else {
                return Self.fail("Missing action")
            }
            var command: [String: Any] = ["action": action]
            if let raw = args["params"] as? String, !raw.isEmpty {
                guard let data = raw.data(using: .utf8),
                      let object = (try? JSONSerialization.jsonObject(with: data))
                        as? [String: Any] else {
                    return Self.fail("params must be a JSON object")
                }
                command.merge(object) { _, new in new }
            } else if let object = args["params"] as? [String: Any] {
                command.merge(object) { _, new in new }
            }
            guard VideoEditorStore.active != nil else {
                return Self.fail("No video editor is open. Ask the user to open VideoPro (desire://videopro) first, or use editTimeline for offline rendering.")
            }
            let result = await VideoProCommands.apply(command)
            if let error = result["error"] as? String { return Self.fail(error) }
            let data = (try? JSONSerialization.data(withJSONObject: result,
                                                    options: [.sortedKeys])) ?? Data()
            return String(data: data, encoding: .utf8) ?? "{\"ok\":true}"
        case "editImage":
            guard let action = args["action"] as? String, !action.isEmpty else {
                return Self.fail("Missing action")
            }
            var command: [String: Any] = ["action": action]
            if let raw = args["params"] as? String, !raw.isEmpty {
                guard let data = raw.data(using: .utf8),
                      let object = (try? JSONSerialization.jsonObject(with: data))
                        as? [String: Any] else {
                    return Self.fail("params must be a JSON object")
                }
                command.merge(object) { _, new in new }
            } else if let object = args["params"] as? [String: Any] {
                command.merge(object) { _, new in new }
            }
            guard let target = ImageEditorSession.resolve(command) else {
                return Self.fail("No matching image editor. Ask the user to open an image first, " +
                                 "or target an open editor with file/session (see action state → sessions).")
            }
            let result = await ImageEditorCommands.apply(command, session: target)
            if let error = result["error"] as? String { return Self.fail(error) }
            // lookImage：图片结果必须**裸返** dataURI——vision 通道按结果
            // 前缀识别（ToolResultDispatch.isImage），包进 JSON 模型就看不到图。
            if let uri = result["visionImage"] as? String, uri.hasPrefix("data:image/") {
                return uri
            }
            let data = (try? JSONSerialization.data(withJSONObject: result,
                                                    options: [.sortedKeys])) ?? Data()
            return String(data: data, encoding: .utf8) ?? "{\"ok\":true}"
        case "runToolboxTool":
            guard let tool = args["tool"] as? String, !tool.isEmpty else {
                return Self.fail("Missing tool")
            }
            var strings: [String: String] = [:]
            if let raw = args["arguments"] as? String, !raw.isEmpty {
                guard let data = raw.data(using: .utf8),
                      let object = (try? JSONSerialization.jsonObject(with: data))
                        as? [String: Any] else {
                    return Self.fail("arguments must be a JSON object")
                }
                for (key, value) in object {
                    strings[key] = value as? String ?? "\(value)"
                }
            } else if let object = args["arguments"] as? [String: Any] {
                for (key, value) in object {
                    strings[key] = value as? String ?? "\(value)"
                }
            }
            return ToolboxRuntimeCore.run(tool: tool, args: strings).text
        case "runBatchTool":
            return runBatchTool(args)
        case "listBooks":
            return EbookAgentTools.listBooks()
        case "readBook":
            return await EbookAgentTools.readBook(
                book: args["book"] as? String,
                chapters: args["chapters"] as? String,
                maxChars: (args["maxChars"] as? Int) ?? 12_000)
        case "searchBook":
            guard let query = args["query"] as? String else {
                return Self.fail("Missing query")
            }
            return await EbookAgentTools.searchBook(
                book: args["book"] as? String,
                query: query,
                limit: (args["limit"] as? Int) ?? 20)
        case "searchLibrary":
            guard let query = args["query"] as? String else {
                return Self.fail("Missing query")
            }
            return await EbookAgentTools.searchLibrary(
                query: query, limit: (args["limit"] as? Int) ?? 20)
        case "syncNow":
            return await EbookAgentTools.syncNow()
        case "syncStatus":
            return EbookAgentTools.syncStatus()
        case "readingDigest":
            return EbookAgentTools.readingDigest(days: (args["days"] as? Int) ?? 7)
        case "getBookOutline":
            return await EbookAgentTools.outline(book: args["book"] as? String)
        case "openBook":
            return EbookAgentTools.openBook(
                book: args["book"] as? String,
                chapter: args["chapter"] as? Int)
        case "listBookHighlights":
            return EbookAgentTools.listBookHighlights(
                book: args["book"] as? String,
                limit: (args["limit"] as? Int) ?? 50)
        case "saveWebPageToLibrary":
            return await EbookAgentTools.saveWebPageToLibrary()
        case "addBookNote":
            guard let content = args["content"] as? String else {
                return Self.fail("Missing content")
            }
            return EbookAgentTools.addBookNote(
                book: args["book"] as? String,
                chapter: args["chapter"] as? Int,
                content: content)
        default:
            // MCP-bridged tools ride the same dispatch path with the same
            // approval gating as built-ins.
            if call.function.name.hasPrefix("mcp_") {
                return await MCPStore.shared.callTool(defName: call.function.name,
                                                      argumentsJSON: call.function.arguments)
            }
            return Self.fail("Unknown tool: \(call.function.name)")
        }
    }

    /// Resolves the target (selector / snapshot ref / visible text — the
    /// same resolution the JS fallback uses) to its center point in
    /// window-base coordinates (what `NSEvent.mouseEvent(location:)`
    /// expects) after scrolling the element into view. Returns nil when the
    /// webview has no window, the element is missing, or it has no
    /// on-screen geometry — callers then fall back to the in-page JS path.
    func clickablePoint(selector: String?, ref: String?, text: String?, in webView: WKWebView) async -> CGPoint? {
        guard webView.window != nil else { return nil }
        let raw = await callAsync(webView, function: "__desireElementRect",
                                  args: ["selector": selector ?? "", "ref": ref ?? "", "text": text ?? ""])
        guard let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Double],
              let x = obj["x"], let y = obj["y"],
              let w = obj["w"], let h = obj["h"], w > 0, h > 0 else { return nil }

        // The JS rect is CSS px, top-left origin; the NSView pipeline wants
        // view/base-window px, bottom-left origin. pageZoom scales CSS px
        // into view px; `isFlipped` covers whichever orientation WKWebView
        // reports.
        return windowPoint(fromViewportX: x + w / 2, y: y + h / 2, in: webView)
    }

    /// Converts a viewport CSS-pixel point (the coordinate space of
    /// `getBoundingClientRect` and screenshots) into window-base coordinates
    /// for synthetic event dispatch. Accounts for page zoom and view flip.
    func windowPoint(fromViewportX x: Double, y: Double, in webView: WKWebView) -> CGPoint {
        let zoom = CGFloat(webView.pageZoom)
        let viewPoint = CGPoint(x: CGFloat(x) * zoom, y: CGFloat(y) * zoom)
        let cocoaPoint = webView.isFlipped
            ? viewPoint
            : CGPoint(x: viewPoint.x, y: webView.bounds.height - viewPoint.y)
        return webView.convert(cocoaPoint, to: nil)
    }
}

// MARK: - 批量任务 id 解析

extension BrowserToolProvider {
// MARK: - 批量任务 id 解析

/// 批次/条目 id 解析：完整 UUID 或大小写不敏感**前缀**。启动摘要与
/// listBatchDownloads 只展示 8 位短 id——模型能拿到的就是它；此前严格
/// UUID 解析让 manageBatchDownloads 永远失败（用户实测"批量任务根本
/// 无法管理，一直报错"）。
static func resolveBatch(
    _ rawID: String, in batches: [BatchMediaBatch]
) -> (batch: BatchMediaBatch?, error: String?) {
    if let uuid = UUID(uuidString: rawID), let b = batches.first(where: { $0.id == uuid }) {
        return (b, nil)
    }
    let lowered = rawID.lowercased()
    guard lowered.count >= 4 else {
        return (nil, "batchId too short — call listBatchDownloads and copy the [#xxxxxxxx] id")
    }
    let hits = batches.filter { $0.id.uuidString.lowercased().hasPrefix(lowered) }
    switch hits.count {
    case 1: return (hits[0], nil)
    case 0: return (nil, "No batch matches '\(rawID)' — call listBatchDownloads and copy the [#xxxxxxxx] id")
    default: return (nil, "'\(rawID)' matches \(hits.count) batches — use a longer prefix")
    }
}

static func resolveItem(
    _ rawID: String, in batch: BatchMediaBatch
) -> (item: BatchMediaItem?, error: String?) {
    if let uuid = UUID(uuidString: rawID), let it = batch.items.first(where: { $0.id == uuid }) {
        return (it, nil)
    }
    let lowered = rawID.lowercased()
    let hits = batch.items.filter { $0.id.uuidString.lowercased().hasPrefix(lowered) }
    switch hits.count {
    case 1: return (hits[0], nil)
    case 0: return (nil, "No item matches '\(rawID)' — call listBatchDownloads and copy the item's [#xxxxxxxx] id")
    default: return (nil, "'\(rawID)' matches \(hits.count) items — use a longer prefix")
    }
}
}
