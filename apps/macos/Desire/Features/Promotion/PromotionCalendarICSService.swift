import CryptoKit
import Foundation

/// 运营日历 `.ics` 导出服务（v0.9.48 P-20）：只读 PromotionStore，纯本地，无网络。
@MainActor
enum PromotionCalendarICSService {
    struct Receipt: Equatable {
        var path: String
        var bytes: Int
        var events: Int
        var truncated: Bool
        var sha256: String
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

    static func entries() -> [PromotionCalendar.Entry] {
        PromotionCalendar.entries(posts: PromotionStore.shared.posts,
                                  campaigns: PromotionStore.shared.campaigns,
                                  now: Date())
    }

    static func preview(options: PromotionCalendarICSCore.Options) -> PromotionCalendarICSCore.Preview {
        PromotionCalendarICSCore.preview(entries(), options: options)
    }

    static func build(options: PromotionCalendarICSCore.Options) -> Result<String, PromotionCalendarICSCore.Failure> {
        PromotionCalendarICSCore.build(entries(), options: options)
    }

    static func export(path rawPath: String, options: PromotionCalendarICSCore.Options,
                       overwrite: Bool = false) -> Result<Receipt, Failure> {
        let path = (rawPath as NSString).expandingTildeInPath
        guard !path.isEmpty, URL(fileURLWithPath: path).pathExtension.lowercased() == "ics" else {
            return .failure(Failure("invalid-path", String(localized: "Choose a .ics file path.")))
        }
        let text: String
        switch build(options: options) {
        case .failure(let failure):
            let message: String
            switch failure {
            case .emptySelection: message = String(localized: "Select at least one calendar item to export.")
            case .tooManyEvents: message = String(localized: "Too many calendar events to export (max 5000).")
            case .tooLarge: message = String(localized: "The calendar export is too large.")
            }
            return .failure(Failure(failure.code, message))
        case .success(let value): text = value
        }
        let fm = FileManager.default
        let url = URL(fileURLWithPath: path)
        let exists = fm.fileExists(atPath: path)
        if exists && !overwrite {
            return .failure(Failure("output-exists", String(localized: "The output file already exists.")))
        }
        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        } catch {
            return .failure(Failure("write-failed", String(localized: "Could not create the output folder.")))
        }
        if exists {
            do {
                let old = try Data(contentsOf: url)
                try old.write(to: URL(fileURLWithPath: path + ".bak"), options: .atomic)
            } catch {
                return .failure(Failure("backup-failed", String(localized: "Could not back up the existing .ics file.")))
            }
        }
        let temp = url.deletingLastPathComponent()
            .appendingPathComponent(".\(url.lastPathComponent).tmp-\(UUID().uuidString)")
        do {
            let data = Data(text.utf8)
            try data.write(to: temp, options: .atomic)
            let readBack = try Data(contentsOf: temp)
            guard readBack == data, String(data: readBack, encoding: .utf8) == text,
                  text.hasPrefix("BEGIN:VCALENDAR"), text.hasSuffix("END:VCALENDAR\r\n") else {
                try? fm.removeItem(at: temp)
                return .failure(Failure("verify-failed", String(localized: "Could not verify the calendar export.")))
            }
            if exists { _ = try fm.replaceItemAt(url, withItemAt: temp) }
            else { try fm.moveItem(at: temp, to: url) }
            let events = text.components(separatedBy: "BEGIN:VEVENT").count - 1
            let sha = SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
            return .success(Receipt(path: path, bytes: data.count, events: events,
                                    truncated: false, sha256: sha))
        } catch {
            try? fm.removeItem(at: temp)
            return .failure(Failure("write-failed", String(localized: "Could not write the .ics file.")))
        }
    }
}
