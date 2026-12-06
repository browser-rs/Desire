import Foundation

/// `listDirectory` 的列目录核心：递归、glob、排序与上限。
///
/// 此前只列一层、不排序、超过 200 条时静默截断——模型找文件只能一层层问。
/// 纯逻辑，harness 可测。
nonisolated enum DirectoryListCore {
    static let defaultLimit = 200
    static let maxLimit = 2_000

    /// 递归时最多扫描的条目数：node_modules 一类不该把一个回合拖死。
    static let maxScanned = 30_000

    struct Entry: Equatable {
        let relativePath: String
        let isDirectory: Bool
        let size: Int

        var depth: Int { relativePath.filter { $0 == "/" }.count }
    }

    struct Listing: Equatable {
        let entries: [Entry]
        /// 匹配到的总数（可能多于 `entries`）。
        let total: Int
        /// 扫描因 `maxScanned` 提前停止——还有没看到的条目。
        let scanIncomplete: Bool
    }

    enum ListError: Error {
        case unreadable(String)
    }

    /// 列 `root`。隐藏项与包（.app / .bundle）的内部不列；`glob` 同时匹配文件名和相对路径。
    static func gather(root: URL, recursive: Bool, glob: String?, limit: Int) throws -> Listing {
        let fm = FileManager.default
        // 枚举器返回的是真实路径（/var → /private/var），而 URL.resolvingSymlinksInPath()
        // 又会把 /private 去掉——两头的写法对不上。用 realpath 取真实根，前缀才对得上。
        let rootPath = realPath(root.path)
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: rootPath, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw ListError.unreadable(root.path)
        }
        let canonicalRoot = URL(fileURLWithPath: rootPath)
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey]
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        var matched: [Entry] = []
        var scanIncomplete = false

        func note(_ url: URL) {
            guard url.path.hasPrefix(prefix) else { return }
            let relative = String(url.path.dropFirst(prefix.count))
            guard matches(glob, relativePath: relative) else { return }
            let values = try? url.resourceValues(forKeys: Set(keys))
            matched.append(Entry(relativePath: relative,
                                 isDirectory: values?.isDirectory ?? false,
                                 size: values?.fileSize ?? 0))
        }

        if recursive {
            guard let enumerator = fm.enumerator(
                at: canonicalRoot, includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]) else {
                throw ListError.unreadable(root.path)
            }
            var scanned = 0
            for case let url as URL in enumerator {
                scanned += 1
                if scanned > maxScanned {
                    scanIncomplete = true
                    break
                }
                note(url)
            }
        } else {
            for url in try fm.contentsOfDirectory(
                at: canonicalRoot, includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]) {
                note(url)
            }
        }

        // 浅的在前（广度优先的效果）、目录在文件前、按 UTF-8 字节序——与机器、区域设置无关。
        matched.sort { a, b in
            if a.depth != b.depth { return a.depth < b.depth }
            if a.isDirectory != b.isDirectory { return a.isDirectory }
            return a.relativePath.utf8.lexicographicallyPrecedes(b.relativePath.utf8)
        }
        return Listing(entries: Array(matched.prefix(limit)),
                       total: matched.count,
                       scanIncomplete: scanIncomplete)
    }

    static func matches(_ pattern: String?, relativePath: String) -> Bool {
        guard let pattern, !pattern.isEmpty else { return true }
        return globMatch(pattern, relativePath)
            || globMatch(pattern, String(relativePath.split(separator: "/").last ?? ""))
    }

    /// 只认 `*` 与 `?`；`*` 也跨 `/`（`*.swift` 能匹配 `src/a.swift`）。文件系统不分大小写，这里也不分。
    static func globMatch(_ pattern: String, _ text: String) -> Bool {
        let p = Array(pattern.lowercased())
        let t = Array(text.lowercased())
        var pi = 0, ti = 0, star = -1, mark = 0
        while ti < t.count {
            if pi < p.count && (p[pi] == "?" || p[pi] == t[ti]) {
                pi += 1
                ti += 1
            } else if pi < p.count && p[pi] == "*" {
                star = pi
                mark = ti
                pi += 1
            } else if star != -1 {
                pi = star + 1
                mark += 1
                ti = mark
            } else {
                return false
            }
        }
        while pi < p.count && p[pi] == "*" { pi += 1 }
        return pi == p.count
    }

    static func format(root: String, listing: Listing) -> String {
        var lines = [root]
        for entry in listing.entries {
            let kind = entry.isDirectory ? "dir " : "file"
            let sizeText = entry.isDirectory
                ? ""
                : "  \(ByteCountFormatter.string(fromByteCount: Int64(entry.size), countStyle: .file))"
            lines.append("- [\(kind)] \(entry.relativePath)\(sizeText)")
        }
        if listing.total > listing.entries.count {
            lines.append("…[\(listing.entries.count) of \(listing.total) entries shown — use glob or a narrower path]")
        } else if listing.scanIncomplete {
            lines.append("…[scan stopped after \(maxScanned) entries — use glob or a narrower path]")
        }
        return lines.joined(separator: "\n")
    }

    /// POSIX `realpath`：`/var` → `/private/var` 这类替换必须由内核来做，
    /// Foundation 的 `resolvingSymlinksInPath()` 反而会把 `/private` 去掉。
    private static func realPath(_ path: String) -> String {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard realpath(path, &buffer) != nil else { return path }
        return String(cString: buffer)
    }
}
