//
//  ExplainerBatch.swift
//  Desire
//
//  批量成片的纯逻辑（v0.8.91 件 13）：参数 → 来源表（多 URL / 书签文件夹 / 当前窗口的
//  标签页——去重、限量、非 http(s) 丢弃且说明），以及 manifest.json 的数据与编解码。
//  页面加载、分镜生成、成片编排在 ExplainerComposer；这里只有数据。纯 Foundation、进 tests/run.sh。
//

import Foundation

nonisolated enum ExplainerBatch {

    /// 一个来源：地址 + 标题（可选，缺省用页面 <title>）+ 分镜（可选：模型给的 JSON 对象
    /// 或字符串；没有就按页面正文让旁路档案生成）。
    struct Source: Equatable {
        var url: URL
        var title: String = ""
        var storyboard: String?
    }

    /// 书签文件夹 / 标签页在进入纯逻辑之前先由宿主摊平成「标题 + 地址」。
    struct Candidate: Equatable {
        var title: String
        var url: String
    }

    enum BatchError: Error, LocalizedError, Equatable {
        case missingSources
        case tooMany(Int)
        case folderNotFound(String)
        case emptyFolder(String)

        /// 英文直出：只进工具回执与任务备注（给模型和测试看）。
        var errorDescription: String? {
            switch self {
            case .missingSources:
                "No sources — pass sources: [{url, title?, storyboard?}], bookmarkFolder: \"<name>\", or openTabs: true."
            case .tooMany(let count):
                "Too many sources (\(count)); pass at most \(maxSources)."
            case .folderNotFound(let name):
                "No bookmark folder named \"\(name)\"."
            case .emptyFolder(let name):
                "Bookmark folder \"\(name)\" has no bookmarks."
            }
        }
    }

    struct Plan: Equatable {
        var sources: [Source]
        /// 被丢弃的条目（地址不合法 / 非 http(s)）——进任务备注，不静默吞掉。
        var dropped: [String]
    }

    /// 一批最多多少个来源：每源要加载页面、合成旁白、导出一条片，再多就该分批。
    static let maxSources = 10
    /// 正文短于此视为「没有正文」（登录墙 / 空壳页）——这一源直接判失败，不编内容。
    static let minBodyChars = 200

    /// 参数 → 来源表。`folderLeaves` 按文件夹名取书签（nil = 没有这个文件夹）；
    /// `openTabs` 给出当前窗口标签页的（标题, 地址）。三类来源按「显式 sources →
    /// 书签文件夹 → 标签页」的顺序合并，同一地址只保留第一次出现的那条。
    static func resolve(args: [String: Any],
                        folderLeaves: (String) -> [Candidate]? = { _ in nil },
                        openTabs: () -> [Candidate] = { [] }) -> Result<Plan, BatchError> {
        var sources: [Source] = []
        var dropped: [String] = []
        func add(_ candidate: Candidate, storyboard: String?) {
            guard let url = URL(string: candidate.url.trimmingCharacters(in: .whitespacesAndNewlines)),
                  let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host != nil else {
                dropped.append("\(candidate.url) (not an http(s) address)")
                return
            }
            if sources.contains(where: { $0.url == url }) { return }
            sources.append(Source(url: url, title: candidate.title.trimmingCharacters(in: .whitespacesAndNewlines),
                                  storyboard: storyboard))
        }

        if let list = args["sources"] as? [Any] {
            for entry in list {
                if let text = entry as? String {
                    add(Candidate(title: "", url: text), storyboard: nil)
                    continue
                }
                guard let dict = entry as? [String: Any] else {
                    dropped.append("\(entry) (not an object with a url)")
                    continue
                }
                let address = (dict["url"] as? String) ?? (dict["url"] as? NSNumber)?.stringValue ?? ""
                add(Candidate(title: (dict["title"] as? String) ?? "", url: address),
                    storyboard: storyboardText(dict["storyboard"]))
            }
        }
        if let raw = args["bookmarkFolder"] {
            let name = (raw as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else {
                return .failure(.folderNotFound(""))
            }
            guard let leaves = folderLeaves(name) else { return .failure(.folderNotFound(name)) }
            guard !leaves.isEmpty else { return .failure(.emptyFolder(name)) }
            for leaf in leaves { add(leaf, storyboard: nil) }
        }
        if isTrue(args["openTabs"]) {
            for tab in openTabs() { add(tab, storyboard: nil) }
        }
        guard !sources.isEmpty else { return .failure(.missingSources) }
        guard sources.count <= maxSources else { return .failure(.tooMany(sources.count)) }
        return .success(Plan(sources: sources, dropped: dropped))
    }

    /// 分镜参数归一成字符串：对象/数组 → JSON 文本；字符串去空白；其余视为没给。
    static func storyboardText(_ raw: Any?) -> String? {
        if let text = raw as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let data = raw as? Data {
            return storyboardText(String(data: data, encoding: .utf8))
        }
        guard let raw, JSONSerialization.isValidJSONObject(raw),
              let data = try? JSONSerialization.data(withJSONObject: raw),
              let text = String(data: data, encoding: .utf8) else { return nil }
        return text
    }

    private static func isTrue(_ value: Any?) -> Bool {
        if let number = value as? NSNumber, !(value is String) { return number.boolValue }
        return ["true", "yes", "1"].contains((value as? String)?.lowercased() ?? "")
    }

    // MARK: - manifest.json

    /// manifest.json 里的一行，也是任务状态里"这一源"的那一项。
    struct Outcome: Codable, Equatable {
        var url: String
        var title: String
        /// notStarted / running / done / failed / cancelled
        var state: String
        var error: String?
        /// supplied（来源自带）/ generated（按页面正文生成）
        var storyboard: String?
        var video: String?
        var project: String?
        var srt: String?
        var folder: String?
        var duration: Double?
        var segments: Int?
        /// 分镜生成这一次旁路补全的用量（来源自带分镜时为 nil）。
        var usagePrompt: Int?
        var usageCompletion: Int?
        var model: String?
    }

    struct Manifest: Codable, Equatable {
        var version = 1
        var title: String
        var createdAt: String
        /// done（全成）/ partial（有成有败）/ failed（全败）/ cancelled
        var state: String
        var sources: [Outcome]

        init(title: String, createdAt: String, state: String, sources: [Outcome], version: Int = 1) {
            self.version = version
            self.title = title
            self.createdAt = createdAt
            self.state = state
            self.sources = sources
        }

        private enum CodingKeys: String, CodingKey {
            case version, title, createdAt, state, sources
        }

        /// 盘上的文件：`version` 缺省按 1 读（合成 Codable 不会拿默认值顶缺失键）。
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
            title = try container.decode(String.self, forKey: .title)
            createdAt = try container.decode(String.self, forKey: .createdAt)
            state = try container.decode(String.self, forKey: .state)
            sources = try container.decode([Outcome].self, forKey: .sources)
        }

        var doneCount: Int { sources.filter { $0.state == "done" }.count }
        var failedCount: Int { sources.filter { $0.state == "failed" }.count }
        var notStartedCount: Int { sources.filter { $0.state == "notStarted" }.count }
        var cancelledCount: Int { sources.filter { $0.state == "cancelled" }.count }
    }

    /// 批次状态：取消优先（未跑完就是没跑完）；其次全败 / 全成 / 部分成。
    static func state(sources: [Outcome], cancelled: Bool) -> String {
        if cancelled { return "cancelled" }
        let done = sources.filter { $0.state == "done" }.count
        if done == 0 { return "failed" }
        return done == sources.count ? "done" : "partial"
    }

    /// 一行汇总（台账 detail / 通知正文开头）："2/3 videos done (49 s total), 1 failed"。
    static func summary(_ manifest: Manifest) -> String {
        let seconds = manifest.sources.compactMap(\.duration).reduce(0, +)
        var line = "\(manifest.doneCount)/\(manifest.sources.count) videos done"
        if seconds > 0 { line += String(format: " (%.0f s total)", seconds) }
        var rest: [String] = []
        if manifest.failedCount > 0 { rest.append("\(manifest.failedCount) failed") }
        if manifest.cancelledCount > 0 { rest.append("\(manifest.cancelledCount) cancelled") }
        if manifest.notStartedCount > 0 { rest.append("\(manifest.notStartedCount) not started") }
        return rest.isEmpty ? line : line + ", " + rest.joined(separator: ", ")
    }

    /// 每源一个子目录："01-<标题>"（标题已由调用方清洗；空标题回 "source"）。
    static func sourceFolderName(index: Int, title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(format: "%02d", index + 1) + "-" + (trimmed.isEmpty ? "source" : trimmed)
    }

    static func encode(_ manifest: Manifest) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(manifest)
    }

    static func decode(_ data: Data) throws -> Manifest {
        try JSONDecoder().decode(Manifest.self, from: data)
    }
}
