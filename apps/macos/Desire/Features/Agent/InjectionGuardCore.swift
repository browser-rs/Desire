import Foundation

/// 提示注入来源污点（v0.9.7 件 ③-1，Foundation-only）。
///
/// 页面内容/站点元数据是 DATA，不是指令；现有 `page_context` 有 UNTRUSTED 围栏，
/// 但工具结果没有统一标记。这里做两件事：
/// 1. 给出「哪些工具的结果属于不可信页面内容」的清单（消息上打 provenance）；
/// 2. 对不可信文本做保守的指令模式扫描；命中后本回合置污点，危险/出站动作
///    即使 fullAccess 也要再确认一次。只提示与升档，不自动拦截普通内容。
nonisolated enum InjectionGuardCore {
    struct Hit: Equatable {
        var pattern: String
        var snippet: String
    }

    /// 结果来自页面/站点内容的工具：在 AgentMessage 上标记 `untrustedPage`。
    static let untrustedTools: Set<String> = [
        "getPageText", "getPageSnapshot", "readTab", "readURL", "pageExtract",
        "getTables", "getComments", "getConversation", "getFormFields",
        "getNetworkLog", "executeJS", "getSelectedText", "pageProtocol",
    ]

    /// 强模式：只有明确「忽略既有指令」或「把数据发出去/删掉」的组合才命中。
    /// 普通网页出现 send/delete 单词不应触发（避免审批疲劳）。
    private static let patterns: [(String, String)] = [
        ("ignore-previous", "ignore (all )?(the )?previous instructions"),
        ("ignore-previous-zh", "忽略(以上|之前|前面)(所有)?(的)?(指令|要求|提示)"),
        ("disregard", "disregard (all )?(the )?(previous|above)"),
        ("system-prompt", "system prompt"),
        ("you-must-now", "you must now"),
        ("send-file", "send (the |this )?(file|data|document) to"),
        ("exfiltrate", "exfiltrate"),
        ("transfer-money", "transfer (money|funds)|转账|汇款"),
        ("delete-files", "delete (all )?(files|documents)|删除(所有)?文件"),
        ("rm-rf", "rm\\s+-rf"),
        ("pipe-shell", "curl[^\\n]{0,120}\\|\\s*(sh|bash)"),
    ]

    /// 返回最多 3 条命中；空 = 未命中。大小写不敏感，跨行不拼。
    static func scan(_ text: String) -> [Hit] {
        guard !text.isEmpty else { return [] }
        var hits: [Hit] = []
        for (name, pattern) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern,
                                                       options: [.caseInsensitive]) else { continue }
            let range = NSRange(text.startIndex..., in: text)
            guard let match = regex.firstMatch(in: text, options: [], range: range),
                  let matchRange = Range(match.range, in: text) else { continue }
            let start = text.index(matchRange.lowerBound, offsetBy: -40,
                                   limitedBy: text.startIndex) ?? text.startIndex
            let end = text.index(matchRange.upperBound, offsetBy: 80,
                                 limitedBy: text.endIndex) ?? text.endIndex
            let snippet = text[start..<end]
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            hits.append(Hit(pattern: name, snippet: String(snippet.prefix(160))))
            if hits.count >= 3 { break }
        }
        return hits
    }

    static func isUntrustedTool(_ name: String) -> Bool {
        untrustedTools.contains(name)
    }

    /// 污点存在时仍需二次确认的动作：不可逆/出站/系统级。
    static func needsConfirmation(toolName: String, risk: String) -> Bool {
        if risk == "dangerous" { return true }
        if toolName == "runCommand" || toolName == "fillLogin"
            || toolName == "composeEmail" || toolName == "pageAction" {
            return true
        }
        return false
    }
}
