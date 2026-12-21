import AppKit
import Foundation

/// 月度用量/成本报告服务（v0.9.47 A-17）：UI 与桥共用同一份 Core 派生/导出/核验。
@MainActor
enum MonthlyUsageReportService {
    static func defaultMonth(now: Date = Date()) -> String {
        MonthlyUsageReportCore.monthKey(now)
    }

    static func build(month: String?, now: Date = Date())
        -> Result<MonthlyUsageReportCore.Built, MonthlyUsageReportCore.Failure> {
        guard let app = AppState.live else { return .failure(.invalidInput) }
        let preference = app.aiPreference
        let conversations = app.conversationStore.conversations
        let monthly = AppPrefs.defaults.double(forKey: "costBudget.monthly")
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return MonthlyUsageReportCore.build(
            conversations: conversations,
            price: { preference.usagePrice(for: $0) },
            month: month,
            now: now,
            monthlyLimit: monthly > 0 ? monthly : nil,
            appVersion: version)
    }

    static func reportDictionary(_ report: MonthlyUsageReportCore.Report) -> [String: Any] {
        guard let data = MonthlyUsageReportCore.encodeReport(report),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        return object
    }

    static func bridgeReport(month rawMonth: String?) -> [String: Any] {
        switch build(month: rawMonth) {
        case .success(let built):
            return ["ok": true, "report": reportDictionary(built.report)]
        case .failure(let failure):
            return failurePayload(failure)
        }
    }

    static func bridgeExport(month rawMonth: String?, directory rawDirectory: String?) -> [String: Any] {
        guard let rawDirectory, !rawDirectory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return failurePayload(.invalidInput)
        }
        switch build(month: rawMonth) {
        case .failure(let failure):
            return failurePayload(failure)
        case .success(let built):
            let parent = URL(fileURLWithPath: (rawDirectory as NSString).expandingTildeInPath,
                             isDirectory: true)
            switch MonthlyUsageReportCore.writePack(report: built.report, csvRows: built.csvRows,
                                                    parentDirectory: parent) {
            case .failure(let failure):
                return failurePayload(failure)
            case .success(let url):
                let manifestURL = url.appendingPathComponent(MonthlyUsageReportCore.manifestFileName)
                let manifestData = try? Data(contentsOf: manifestURL)
                let files = try? FileManager.default.contentsOfDirectory(atPath: url.path).sorted()
                return [
                    "ok": true,
                    "path": url.path,
                    "month": built.report.month,
                    "files": files ?? [],
                    "manifestSha256": manifestData.map(MonthlyUsageReportCore.sha256Hex) ?? "",
                ]
            }
        }
    }

    static func bridgeVerify(path rawPath: String?) -> [String: Any] {
        guard let rawPath, !rawPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return failurePayload(.invalidInput)
        }
        let url = URL(fileURLWithPath: (rawPath as NSString).expandingTildeInPath, isDirectory: true)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
            return failurePayload(.invalidInput)
        }
        let result = MonthlyUsageReportCore.verifyPack(at: url)
        var payload: [String: Any] = [
            "ok": true,
            "valid": result.valid,
            "errors": result.errors,
        ]
        if let month = result.month { payload["month"] = month }
        if let hash = result.manifestSHA256 { payload["manifestSha256"] = hash }
        return payload
    }

    static func failurePayload(_ failure: MonthlyUsageReportCore.Failure) -> [String: Any] {
        let code = failure.rawValue
        return ["ok": false, "code": code, "error": "Error: \(code)"]
    }
}
