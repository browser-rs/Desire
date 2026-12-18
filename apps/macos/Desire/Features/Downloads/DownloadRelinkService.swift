import Foundation

/// 下载文件重新定位服务（v0.9.39 B-10）。
///
/// 只读目标文件并校验基线；成功才更新下载历史的 fileURL/filename 并持久化，
/// 失败零修改；绝不改写目标文件，不自动下载。
@MainActor
enum DownloadRelinkService {
    struct Outcome: Equatable, Sendable {
        var ok: Bool
        var code: String?
        var path: String?
        var filename: String?
        var state: DownloadVerificationCore.State?
        var bytes: Int64?
        var sha256: String?

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = ["ok": ok]
            if let code {
                out["code"] = code
                out["error"] = "Error: \(code)"
                out["message"] = Self.message(code)
            }
            if let path { out["path"] = path }
            if let filename { out["filename"] = filename }
            if let state { out["state"] = state.rawValue }
            if let bytes { out["bytes"] = bytes }
            if let sha256 { out["sha256"] = sha256 }
            return out
        }

        static func failure(_ code: String) -> Outcome {
            Outcome(ok: false, code: code, path: nil, filename: nil,
                    state: nil, bytes: nil, sha256: nil)
        }

        static func message(_ code: String) -> String {
            switch code {
            case "invalid-input": return String(localized: "The file path is invalid.")
            case "download-not-found": return String(localized: "This download record no longer exists.")
            case "not-completed": return String(localized: "Only completed downloads can be relinked.")
            case "file-still-present": return String(localized: "The original file still exists. Move or delete it first.")
            case "path-in-use": return String(localized: "Another download record already points to this file.")
            case "target-missing": return String(localized: "The selected file does not exist.")
            case "not-regular-file": return String(localized: "Choose a regular file, not a folder or link.")
            case "unreadable": return String(localized: "The selected file could not be read.")
            case "size-mismatch": return String(localized: "The selected file size does not match the download baseline.")
            case "digest-mismatch": return String(localized: "The selected file SHA-256 does not match the recorded baseline.")
            case "write-failed": return String(localized: "Could not update the download history.")
            default: return code
            }
        }
    }

    private static func targetInfo(path: String) -> DownloadRelinkCore.Target {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        let exists = fm.fileExists(atPath: path, isDirectory: &isDir)
        guard exists else { return .init() }
        let attrs = try? fm.attributesOfItem(atPath: path)
        let type = attrs?[.type] as? FileAttributeType
        let symlink = type == .typeSymbolicLink
        let regular = type == .typeRegular || (type == nil && !isDir.boolValue)
        let readable = !isDir.boolValue && !symlink && regular
            && (try? FileHandle(forReadingFrom: URL(fileURLWithPath: path))) != nil
        return .init(exists: true, isDirectory: isDir.boolValue,
                     isSymlink: symlink, isReadable: readable)
    }

    static func relink(id: UUID, path raw: String, replace: Bool = false,
                       store: DownloadStore) async -> Outcome {
        guard let normalized = DownloadRelinkCore.normalizePath(raw) else {
            return .failure("invalid-input")
        }
        guard let index = store.downloads.firstIndex(where: { $0.id == id }) else {
            return .failure("download-not-found")
        }
        let item = store.downloads[index]
        guard item.state == .completed else { return .failure("not-completed") }
        let fm = FileManager.default
        let oldPath = item.fileURL?.standardizedFileURL.path
        let oldExists: Bool = {
            guard let oldPath else { return false }
            var isDir: ObjCBool = false
            return fm.fileExists(atPath: oldPath, isDirectory: &isDir) && !isDir.boolValue
        }()
        if oldPath == normalized && oldExists && !replace {
            return .failure("file-still-present")
        }
        let pathInUse = store.downloads.contains { other in
            guard other.id != id, other.state == .completed, !other.isPrivate,
                  let url = other.fileURL else { return false }
            return url.standardizedFileURL.path == normalized
        }
        let target = targetInfo(path: normalized)
        let baseline = DownloadRelinkCore.baseline(
            downloadedBytes: item.downloadedBytes, totalBytes: item.totalBytes,
            sha256: item.sha256)
        let hasDigest = DownloadVerificationCore.normalizedDigest(item.sha256) != nil
        var observation: DownloadRelinkCore.Observation?
        var actualSHA: String?
        if target.exists, !target.isDirectory, !target.isSymlink, target.isReadable {
            if hasDigest {
                switch await DownloadVerificationService.probe(path: normalized) {
                case .missing:
                    observation = nil
                case .unreadable:
                    observation = .unreadable
                case .present(let bytes, let sha256):
                    observation = .present(bytes: bytes, sha256: sha256)
                    actualSHA = sha256
                }
            } else if let attrs = try? fm.attributesOfItem(atPath: normalized),
                      let size = attrs[.size] as? NSNumber {
                observation = .present(bytes: size.int64Value, sha256: nil)
            }
        }
        switch DownloadRelinkCore.plan(path: normalized, baseline: baseline,
                                       observation: observation, oldFilePresent: oldExists,
                                       replace: replace, pathInUse: pathInUse, target: target) {
        case .failure(let error):
            return .failure(error.rawValue)
        case .success(let plan):
            let newURL = URL(fileURLWithPath: plan.normalizedPath)
            guard store.applyRelink(id: id, newURL: newURL) else {
                return .failure("write-failed")
            }
            let actualBytes: Int64? = {
                if case .present(let bytes, _)? = observation { return bytes }
                return nil
            }()
            return Outcome(ok: true, code: nil, path: plan.normalizedPath,
                           filename: plan.filename, state: plan.state,
                           bytes: actualBytes, sha256: actualSHA)
        }
    }
}
