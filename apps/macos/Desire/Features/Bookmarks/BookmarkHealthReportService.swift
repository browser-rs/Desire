import CryptoKit
import Foundation

/// 书签健康报告导出/校验服务（v0.9.49 B-22）：只写用户选择的新文件（覆盖需
/// overwrite+confirm），临时写 + 回读校验 + `.bak`；不改书签、不联网。
@MainActor
enum BookmarkHealthReportService {
    struct Receipt: Equatable {
        var path: String
        var sha256: String
        var bytes: Int
        var checked: Int
        var dead: Int
        var redirected: Int
        var limit: Int
        var generatedAt: Date
    }

    struct Failure: LocalizedError {
        var code: String
        var message: String
        var errorDescription: String? { message }
        init(_ code: String, _ message: String) {
            self.code = code
            self.message = message
        }
    }

    static func currentReport(now: Date = Date()) -> Result<BookmarkHealthReportCore.Report, Failure> {
        let checker = BookmarkLinkChecker.shared
        if checker.isRunning {
            return .failure(Failure("report-running", String(localized: "Wait for the bookmark check to finish before exporting.")))
        }
        guard checker.lastReportAt != nil else {
            return .failure(Failure("no-report", String(localized: "Run a bookmark check first.")))
        }
        let dead = checker.dead.map { (bookmarkID: $0.bookmarkID, title: $0.title, url: $0.url, reason: $0.reason) }
        let redirected = checker.redirected.map { (bookmarkID: $0.bookmarkID, title: $0.title, url: $0.url, destination: $0.destination) }
        guard let report = BookmarkHealthReportCore.make(
            checked: checker.checked, dead: dead, redirected: redirected,
            limit: max(checker.total, checker.checked), generatedAt: now) else {
            return .failure(Failure("invalid-report", String(localized: "Could not build the bookmark health report.")))
        }
        return .success(report)
    }

    static func export(to rawPath: String, overwrite: Bool = false, confirm: Bool = false,
                       now: Date = Date()) -> Result<Receipt, Failure> {
        let path = (rawPath as NSString).expandingTildeInPath
        guard !path.isEmpty, path.hasPrefix("/") else {
            return .failure(Failure("invalid-path", String(localized: "Choose a valid report file path.")))
        }
        let url = URL(fileURLWithPath: path)
        let fm = FileManager.default
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: url.path, isDirectory: &isDir) {
            if isDir.boolValue {
                return .failure(Failure("invalid-path", String(localized: "The report path is a folder.")))
            }
            if let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey]), values.isSymbolicLink == true {
                return .failure(Failure("invalid-path", String(localized: "The report path cannot be a symbolic link.")))
            }
        }
        let report: BookmarkHealthReportCore.Report
        switch currentReport(now: now) {
        case .success(let value): report = value
        case .failure(let failure): return .failure(failure)
        }
        guard let data = BookmarkHealthReportCore.encode(report) else {
            return .failure(Failure("verify-failed", String(localized: "Could not encode the report.")))
        }
        let existed = fm.fileExists(atPath: url.path)
        if existed && !overwrite {
            return .failure(Failure("output-exists", String(localized: "The output file already exists.")))
        }
        if existed && overwrite && !confirm {
            return .failure(Failure("confirm-required", String(localized: "Confirm replacing the existing report.")))
        }
        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        } catch {
            return .failure(Failure("write-failed", String(localized: "Could not create the report folder.")))
        }
        let temp = url.deletingLastPathComponent()
            .appendingPathComponent(".\(url.lastPathComponent).tmp-\(UUID().uuidString)")
        do {
            try data.write(to: temp, options: .atomic)
            let readBack = try Data(contentsOf: temp)
            guard readBack == data else {
                try? fm.removeItem(at: temp)
                return .failure(Failure("verify-failed", String(localized: "The report failed verification.")))
            }
            switch BookmarkHealthReportCore.decode(readBack) {
            case .failure:
                try? fm.removeItem(at: temp)
                return .failure(Failure("verify-failed", String(localized: "The report failed verification.")))
            case .success(let verified):
                guard verified.contentHash == report.contentHash else {
                    try? fm.removeItem(at: temp)
                    return .failure(Failure("verify-failed", String(localized: "The report failed verification.")))
                }
            }
            if existed {
                let backup = URL(fileURLWithPath: url.path + ".bak")
                let old = try Data(contentsOf: url)
                try old.write(to: backup, options: .atomic)
                _ = try fm.replaceItemAt(url, withItemAt: temp)
            } else {
                try fm.moveItem(at: temp, to: url)
            }
            let sha = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            return .success(Receipt(path: url.path, sha256: sha, bytes: data.count,
                                    checked: report.checked, dead: report.deadCount,
                                    redirected: report.redirectedCount, limit: report.limit,
                                    generatedAt: report.generatedAt))
        } catch {
            try? fm.removeItem(at: temp)
            return .failure(Failure("write-failed", String(localized: "Could not write the report file.")))
        }
    }
}
