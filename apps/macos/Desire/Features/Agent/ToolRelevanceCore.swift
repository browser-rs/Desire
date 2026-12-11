import Foundation

/// 回合语义工具相关性（v0.9.17 ②-1，Foundation-only）。
///
/// 只做“把明显相关的工具排到前面”：中英关键词组 → 工具名候选；页面类型/最近使用/
/// 最近失败加分。没有任何命中时返回空，调用方回退 v0.9.15 的静态披露。
nonisolated enum ToolRelevanceCore {
    struct Group: Sendable {
        var keywords: [String]
        var tools: [String]
    }

    static let groups: [Group] = [
        .init(keywords: ["表格", "试算表", "excel", "xlsx", "csv", "spreadsheet", "sheet"],
              tools: ["readSpreadsheet", "tableExport", "convertDocument", "editSpreadsheet"]),
        .init(keywords: ["pdf", "扫描件", "ocr", "可搜索"],
              tools: ["readPdf", "searchPdf", "pdfPageScreenshot", "saveAsPDF",
                      "exportPageAsPDF", "mergePDFs", "splitPDF", "batchProcessPDFs",
                      "ocrImage"]),
        .init(keywords: ["视频", "video", "剪辑", "字幕", "转写", "下载视频"],
              tools: ["downloadMedia", "downloadAllPageVideos", "downloadVideoList",
                      "listPageVideos", "listDetectedMedia", "editVideoPro",
                      "transcribeVideo", "transcribeVideoStatus", "analyzeMedia"]),
        .init(keywords: ["图片", "照片", "image", "photo", "抠图", "修图"],
              tools: ["editImage", "cropImage", "resizeImage", "autoEnhanceImage",
                      "lookImageFile", "imageInfo", "mergeImages", "downloadImages",
                      "ocrImage", "removeBackground"]),
        .init(keywords: ["表单", "form", "填写", "登录", "login", "注册"],
              tools: ["getFormFields", "fillForm", "previewFormFill", "fillLogin"]),
        .init(keywords: ["下载", "download", "保存到本地"],
              tools: ["downloadFile", "downloadPageLinks", "manageDownloads",
                      "listDownloads", "probeDownload", "waitForDownload",
                      "listBatchDownloads", "retryBatchDownloads"]),
        .init(keywords: ["截图", "截屏", "screenshot"],
              tools: ["screenshot", "screenshotElement", "screenshotFullPage"]),
        .init(keywords: ["记忆", "记住", "偏好", "memory", "remember"],
              tools: ["remember", "recallMemory", "forgetMemory", "searchMemory"]),
        .init(keywords: ["定时", "日程", "schedule", "提醒", "每天", "每周"],
              tools: ["scheduleTask", "listScheduledTasks", "cancelScheduledTask",
                      "scheduleJobTemplate", "scheduleWorkflow"]),
        .init(keywords: ["邮件", "email", "发信", "收件箱"],
              tools: ["composeEmail", "sendEmail", "outboundHistory"]),
        .init(keywords: ["书签", "bookmark"],
              tools: ["addBookmark", "listBookmarks", "removeBookmark",
                      "checkBookmarkLinks"]),
        .init(keywords: ["标签页", "tab", "标签"],
              tools: ["listTabs", "closeTab", "duplicateTab", "moveTab", "groupTabs",
                      "listTabGroups", "askTabs"]),
    ]

    static func normalize(_ text: String) -> String {
        text.lowercased()
            .replacingOccurrences(of: "\u{00a0}", with: " ")
    }

    /// 命中的工具（去重、按输入顺序）；空 = 本回合没有明显语义命中。
    static func select(turnText: String, pageTools: Set<String> = [],
                       recentTools: Set<String> = [],
                       recentErrors: Set<String> = []) -> [String] {
        let text = normalize(turnText)
        guard !text.isEmpty else { return [] }
        var matched = Set<String>()
        for group in groups {
            guard group.keywords.contains(where: { text.contains(normalize($0)) }) else {
                continue
            }
            matched.formUnion(group.tools)
        }
        matched.formUnion(pageTools)
        matched.formUnion(recentErrors)
        guard !matched.isEmpty else { return [] }
        // 最近用过的排前面（同组内），便于“继续/刚才那个”延续。
        let ordered = matched.sorted { lhs, rhs in
            let l = recentTools.contains(lhs) ? 0 : 1
            let r = recentTools.contains(rhs) ? 0 : 1
            if l != r { return l < r }
            return lhs < rhs
        }
        return ordered
    }
}
