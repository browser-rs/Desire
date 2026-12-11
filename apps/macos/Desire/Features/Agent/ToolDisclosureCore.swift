import Foundation

/// 一般回合的渐进工具披露（v0.9.15 ②-1，Foundation-only）。
///
/// 只推导“首请求要发完整定义的工具集”；不删除工具能力——`useTools` 永远在列，
/// 模型调用未披露工具时由 `ToolScopeCore.Scope.noteUnloadedCall` 回退全量。
nonisolated enum ToolDisclosureCore {
    enum PageKind: String, Equatable, Sendable {
        case web
        case pdf
        case form
        case media
        case document
    }

    struct Input: Equatable, Sendable {
        var knownTools: Set<String>
        var recentTools: [String]
        var declaredTools: [String]
        var pageKind: PageKind
        /// v0.9.17 ②-1：本回合用户文本（语义相关性；空 = 只走静态披露）。
        var turnText: String
        /// 最近失败过的工具（下一回合优先补回）。
        var recentErrors: [String]

        init(knownTools: Set<String>, recentTools: [String] = [],
             declaredTools: [String] = [], pageKind: PageKind = .web,
             turnText: String = "", recentErrors: [String] = []) {
            self.knownTools = knownTools
            self.recentTools = recentTools
            self.declaredTools = declaredTools
            self.pageKind = pageKind
            self.turnText = turnText
            self.recentErrors = recentErrors
        }
    }

    struct Plan: Equatable, Sendable {
        var initial: Set<String>?
        var reason: String
        var savings: Double

        var isSlimmed: Bool { initial != nil }
    }

    static let maxTools = 64
    static let maxRecentTools = 16

    static let pdfTools: Set<String> = [
        "readPdf", "searchPdf", "pdfPageScreenshot", "mergePDFs", "splitPDF",
        "exportPageAsPDF", "saveAsPDF", "batchProcessPDFs",
    ]
    static let formTools: Set<String> = [
        "getFormFields", "fillForm", "previewFormFill", "fill", "fillLogin",
    ]
    static let mediaTools: Set<String> = [
        "downloadMedia", "downloadAllPageVideos", "downloadVideoList",
        "listDetectedMedia", "probeDownload", "getImages", "downloadImages",
    ]
    static let documentTools: Set<String> = [
        "readDocument", "editDocument", "readSpreadsheet", "readPresentation",
        "exportDocument", "exportPresentation", "convertDocument",
    ]

    static func plan(_ input: Input) -> Plan {
        guard !input.knownTools.isEmpty else {
            return Plan(initial: nil, reason: "no tools", savings: 0)
        }
        var required = ToolScopeCore.residentTools.union(ToolScopeCore.browserBasics)
        required.insert("useTools")
        required.formIntersection(input.knownTools)
        guard !required.isEmpty else {
            return Plan(initial: nil, reason: "no resident tools", savings: 0)
        }
        let declared = input.declaredTools.filter { input.knownTools.contains($0) }
        let page = pageTools(input.pageKind)
        let relevant = ToolRelevanceCore.select(
            turnText: input.turnText,
            pageTools: Set(page),
            recentTools: Set(input.recentTools),
            recentErrors: Set(input.recentErrors))
        var optional: [String] = []
        var seen = required
        for name in relevant + declared + input.recentTools + page
        where input.knownTools.contains(name) && seen.insert(name).inserted {
            optional.append(name)
        }
        let room = max(0, maxTools - required.count)
        let selected = required.union(optional.prefix(room))
        guard selected.count < input.knownTools.count else {
            return Plan(initial: nil, reason: "nothing to trim", savings: 0)
        }
        guard selected.count >= min(8, input.knownTools.count) else {
            return Plan(initial: nil, reason: "too few tools", savings: 0)
        }
        let savings = 1 - Double(selected.count) / Double(input.knownTools.count)
        return Plan(initial: selected, reason: "general disclosure", savings: savings)
    }

    static func pageTools(_ kind: PageKind) -> [String] {
        switch kind {
        case .web: return []
        case .pdf: return pdfTools.sorted()
        case .form: return formTools.sorted()
        case .media: return mediaTools.sorted()
        case .document: return documentTools.sorted()
        }
    }
}
