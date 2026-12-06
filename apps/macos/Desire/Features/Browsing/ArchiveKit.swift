import Foundation

/// 压缩包探查/解压（v0.8.12 旗舰 C，7+8）：系统 `/usr/bin/ditto`、`/usr/bin/unzip` 与
/// `/usr/bin/tar`（bsdtar / libarchive），零第三方依赖。纯逻辑部分（条目行解析）进 harness。
///
/// 2026-12-06：除 zip 外接入系统 tar——实测 bsdtar 3.5 / libarchive 3.7 能列能解
/// 7z（含 lzma2）、tar、tar.gz/.tgz、tar.xz、tar.zst、tar.bz2、xar。rar 没有样本、不宣称支持。
nonisolated enum ArchiveKit {

    struct Entry: Equatable {
        /// 压缩包内相对路径（含目录前缀）。
        let path: String
        let sizeBytes: Int64
        let isDirectory: Bool
        /// 符号链接 / 硬链接条目（解压后可能指向目标目录之外，预检与回执用）。
        var isLink: Bool = false
    }

    enum Format: Equatable {
        case zip
        /// 7z / tar / tar.gz / tgz / tar.xz / tar.zst / tar.bz2 / xar：交给系统 tar。
        case tarFamily
        case unknown
    }

    /// 支持的扩展名（只看最后一段）。
    static func format(_ url: URL) -> Format {
        switch url.pathExtension.lowercased() {
        case "zip": return .zip
        case "7z", "tar", "tgz", "txz", "tbz", "tbz2", "tzst", "xar", "gz", "xz", "bz2", "zst":
            return .tarFamily
        default: return .unknown
        }
    }

    /// 解压默认子目录名：去掉已知后缀（`foo.tar.gz` → `foo`）。
    static func stem(_ url: URL) -> String {
        let name = url.lastPathComponent
        for suffix in [".tar.gz", ".tar.xz", ".tar.bz2", ".tar.zst",
                       ".tgz", ".txz", ".tbz2", ".tbz", ".tzst",
                       ".tar", ".zip", ".7z", ".xar"] where name.lowercased().hasSuffix(suffix) {
            let stem = String(name.dropLast(suffix.count))
            return stem.isEmpty ? "extracted" : stem
        }
        return name.isEmpty ? "extracted" : name
    }

    // MARK: - 列表

    /// 条目清单（按格式分流；读不出来返回 nil）。
    static func list(archiveURL: URL) -> [Entry]? {
        switch format(archiveURL) {
        case .zip: return listZip(archiveURL: archiveURL)
        case .tarFamily: return listTar(archiveURL: archiveURL)
        case .unknown: return nil
        }
    }

    /// 条目清单（unzip -l 解析；非 zip 或工具缺失返回 nil）。
    static func listZip(archiveURL: URL) -> [Entry]? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-l", archiveURL.path]
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = Pipe()
        do {
            try process.run()
        } catch {
            return nil
        }
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        return parseListing(text)
    }

    /// tar 族清单：`tar -tvf`（bsdtar 自动识别压缩）。
    ///
    /// **必须固定 UTF-8 locale**：GUI 进程的环境里没有 LANG，bsdtar 在 C locale 下把
    /// 非 ASCII 文件名转义成 `\344\270\255` 这种八进制串（2026-12-06 实测）。
    static func listTar(archiveURL: URL) -> [Entry]? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        process.arguments = ["-tvf", archiveURL.path]
        process.environment = ["PATH": "/usr/bin:/bin", "LC_ALL": "en_US.UTF-8"]
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = Pipe()
        do {
            try process.run()
        } catch {
            return nil
        }
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        return parseTarListing(text)
    }

    /// 解析 `unzip -l` 输出：每行 "  length  date  time  name"。
    static func parseListing(_ text: String) -> [Entry] {
        var entries: [Entry] = []
        for line in text.split(separator: "\n") {
            // 数据行形如： "     1234  2026-01-02 03:04   path/to/file"
            let trimmed = line.drop(while: { $0 == " " })
            guard let sizeEnd = trimmed.firstIndex(of: " ") else { continue }
            guard let size = Int64(trimmed[..<sizeEnd]) else { continue }
            let rest = trimmed[sizeEnd...].drop(while: { $0 == " " })
            // 时间段后两个空格分隔，找名字：跳过 "date time " 前缀（两次空格切分）。
            // unzip -l 数据行：size date time name——三个空格字段之后是名字。
            var nameStart = rest.startIndex
            var spacesSeen = 0
            while nameStart < rest.endIndex, spacesSeen < 3 {
                if rest[nameStart] == " " { spacesSeen += 1 }
                nameStart = rest.index(after: nameStart)
            }
            guard spacesSeen >= 3 else { continue }
            let path = String(rest[nameStart...]).trimmingCharacters(in: .whitespaces)
            guard !path.isEmpty, path != "Name", !path.hasPrefix("----") else { continue }
            entries.append(Entry(path: path, sizeBytes: size, isDirectory: path.hasSuffix("/")))
        }
        return entries
    }

    /// 解析 `tar -tv` 输出（bsdtar）：
    /// `-rw-r--r--  0 mankong wheel  4 Dec  6 09:49 src/b.bin`
    /// `lrwxr-xr-x  0 mankong wheel  0 Dec  6 09:49 soft.txt -> real.txt`
    /// 字段 = mode nlink user group size Mon DD HH:MM|YYYY name（名字里可以有空格）。
    static func parseTarListing(_ text: String) -> [Entry] {
        let months: Set<String> = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
                                   "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        var entries: [Entry] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let parts = line.split(separator: " ", maxSplits: 8, omittingEmptySubsequences: true)
            guard parts.count == 9, let size = Int64(parts[4]), months.contains(String(parts[5])) else {
                continue
            }
            let mode = parts[0]
            var path = String(parts[8])
            var isLink = false
            if mode.hasPrefix("l"), let range = path.range(of: " -> ") {
                isLink = true
                path = String(path[..<range.lowerBound])
            } else if mode.hasPrefix("h"), let range = path.range(of: " link to ") {
                isLink = true
                path = String(path[..<range.lowerBound])
            }
            guard !path.isEmpty else { continue }
            entries.append(Entry(path: path, sizeBytes: size,
                                 isDirectory: mode.hasPrefix("d"), isLink: isLink))
        }
        return entries
    }

    // MARK: - 解压

    /// 解压到目标目录（按格式分流）。目标目录不存在会创建；返回 (文件数, 总字节)。
    static func extract(archiveURL: URL, to destination: URL) throws -> (files: Int, bytes: Int64) {
        switch format(archiveURL) {
        case .zip: return try extractZip(archiveURL: archiveURL, to: destination)
        case .tarFamily: return try extractTar(archiveURL: archiveURL, to: destination)
        case .unknown:
            throw NSError(domain: "ArchiveKit", code: 3, userInfo: [NSLocalizedDescriptionKey:
                "Unsupported archive type. Supported: .zip, .7z, .tar, .tar.gz/.tgz, .tar.xz, .tar.zst, .tar.bz2 (rar is not supported)"])
        }
    }

    /// 解压到目标目录（ditto -x -k；中文文件名/嵌套由 ditto 处理）。
    static func extractZip(archiveURL: URL, to destination: URL) throws -> (files: Int, bytes: Int64) {
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", archiveURL.path, destination.path]
        let stderr = Pipe()
        process.standardError = stderr
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let message = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw NSError(domain: "ArchiveKit", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: String(message.suffix(300))])
        }
        return countFiles(in: destination)
    }

    /// 解压 tar 族：先预检（绝对路径 / `..` 成员一律整包拒绝，不留半解压现场），
    /// 再交给 bsdtar（它自己也拒绝 `..`、剥掉前导 `/`、不穿过符号链接写文件），
    /// 最后删掉解析后落在目标目录之外的符号链接。
    static func extractTar(archiveURL: URL, to destination: URL) throws -> (files: Int, bytes: Int64) {
        guard let entries = listTar(archiveURL: archiveURL), !entries.isEmpty else {
            throw NSError(domain: "ArchiveKit", code: 4, userInfo: [NSLocalizedDescriptionKey:
                "Not a readable archive (corrupt, or an unsupported compression)"])
        }
        for entry in entries {
            if let reason = unsafeMemberPath(entry.path) {
                throw NSError(domain: "ArchiveKit", code: 5, userInfo: [NSLocalizedDescriptionKey:
                    "Refusing to extract: \(reason) — \(entry.path)"])
            }
        }
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        process.arguments = ["-xf", archiveURL.path, "-C", destination.path]
        process.environment = ["PATH": "/usr/bin:/bin", "LC_ALL": "en_US.UTF-8"]
        let stderr = Pipe()
        process.standardError = stderr
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let message = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw NSError(domain: "ArchiveKit", code: 6,
                          userInfo: [NSLocalizedDescriptionKey: String(message.suffix(300))])
        }
        _ = removeEscapingLinks(in: destination)
        return countFiles(in: destination)
    }

    /// 只解压指定条目（v0.8.26 办公增强：查看器"解压所选"）。
    static func extract(archiveURL: URL, to destination: URL,
                        entries: [String]) throws -> (files: Int, bytes: Int64) {
        guard !entries.isEmpty else { return (0, 0) }
        for path in entries {
            if let reason = unsafeMemberPath(path) {
                throw NSError(domain: "ArchiveKit", code: 5, userInfo: [NSLocalizedDescriptionKey:
                    "Refusing to extract: \(reason) — \(path)"])
            }
        }
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let process = Process()
        switch format(archiveURL) {
        case .tarFamily:
            process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
            process.arguments = ["-xf", archiveURL.path, "-C", destination.path, "--"] + entries
            process.environment = ["PATH": "/usr/bin:/bin", "LC_ALL": "en_US.UTF-8"]
        default:
            // unzip -o -q（ditto 没有按条目选择的形态）；目录条目会连同内容一起解出。
            process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            process.arguments = ["-o", "-q", archiveURL.path, "-d", destination.path] + entries
        }
        let stderr = Pipe()
        process.standardError = stderr
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let message = String(data: stderr.fileHandleForReading.readDataToEndOfFile(),
                                 encoding: .utf8) ?? ""
            throw NSError(domain: "ArchiveKit", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: String(message.suffix(300))])
        }
        if format(archiveURL) == .tarFamily {
            _ = removeEscapingLinks(in: destination)
        }
        let listed = list(archiveURL: archiveURL) ?? []
        let wanted = Set(entries)
        let bytes = listed
            .filter { wanted.contains($0.path) && !$0.isDirectory }
            .reduce(Int64(0)) { $0 + max(0, $1.sizeBytes) }
        let files = entries.filter { !$0.hasSuffix("/") }.count
        return (files, bytes)
    }

    /// 读单个条目内容（查看器预览）：unzip -p / tar -xO。
    static func read(archiveURL: URL, entryPath: String) -> Data? {
        guard unsafeMemberPath(entryPath) == nil else { return nil }
        let process = Process()
        switch format(archiveURL) {
        case .tarFamily:
            process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
            process.arguments = ["-xOf", archiveURL.path, "--", entryPath]
            process.environment = ["PATH": "/usr/bin:/bin", "LC_ALL": "en_US.UTF-8"]
        default:
            process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            process.arguments = ["-p", archiveURL.path, entryPath]
        }
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = Pipe()
        do {
            try process.run()
        } catch {
            return nil
        }
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0, !data.isEmpty else { return nil }
        return data
    }

    // MARK: - 安全

    /// 绝对路径或含 `..` 成分的成员一律拒绝（bsdtar 自己也会拒绝/去前缀，但那样只解出一半）。
    static func unsafeMemberPath(_ path: String) -> String? {
        if path.hasPrefix("/") { return "member path is absolute" }
        if path.split(separator: "/").contains("..") { return "member path contains '..'" }
        return nil
    }

    /// 删除解析后落在 `directory` 之外的符号链接，返回删除数。
    static func removeEscapingLinks(in directory: URL) -> Int {
        let fm = FileManager.default
        let rootPath = normalizePath(realPath(directory.path))
        guard let enumerator = fm.enumerator(
            at: URL(fileURLWithPath: rootPath),
            includingPropertiesForKeys: [.isSymbolicLinkKey]) else { return 0 }
        var links: [URL] = []
        for case let url as URL in enumerator
        where (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true {
            links.append(url)
        }
        var removed = 0
        for link in links {
            guard let target = try? fm.destinationOfSymbolicLink(atPath: link.path) else { continue }
            // 不要用 standardizedFileURL：它会把 /private/var 折回 /var，和枚举器的路径对不上。
            // 绝对目标不接在链接目录后面（否则 /etc/hosts 会被当成目录内的相对路径）。
            let resolved = target.hasPrefix("/")
                ? normalizePath(target)
                : normalizePath(normalizePath(link.deletingLastPathComponent().path) + "/" + target)
            if resolved != rootPath && !resolved.hasPrefix(rootPath + "/") {
                try? fm.removeItem(at: link)
                removed += 1
            }
        }
        return removed
    }

    /// 词法规范化：处理 `.` / `..` / 重复斜杠；不解析符号链接、不改写 `/private`。
    static func normalizePath(_ path: String) -> String {
        var parts: [Substring] = []
        for part in path.split(separator: "/", omittingEmptySubsequences: true) {
            if part == "." { continue }
            if part == ".." {
                if !parts.isEmpty { parts.removeLast() }
                continue
            }
            parts.append(part)
        }
        return "/" + parts.joined(separator: "/")
    }

    /// POSIX `realpath`：`/var` → `/private/var` 必须由内核替换（Foundation 的
    /// `resolvingSymlinksInPath()` 反而会把 `/private` 去掉）。
    private static func realPath(_ path: String) -> String {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard realpath(path, &buffer) != nil else { return path }
        return String(cString: buffer)
    }

    /// 统计目录里的普通文件数与总字节。
    private static func countFiles(in directory: URL) -> (files: Int, bytes: Int64) {
        var files = 0
        var bytes: Int64 = 0
        if let enumerator = FileManager.default.enumerator(
            at: directory, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) {
            for case let url as URL in enumerator {
                let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                if values?.isRegularFile == true {
                    files += 1
                    bytes += Int64(values?.fileSize ?? 0)
                }
            }
        }
        return (files, bytes)
    }

    /// 大小格式化（B/KB/MB）。
    static func sizeText(_ bytes: Int64) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1_048_576 { return String(format: "%.1f KB", Double(bytes) / 1024) }
        return String(format: "%.1f MB", Double(bytes) / 1_048_576)
    }
}
