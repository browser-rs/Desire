import Foundation

/// 运营日历 ICS 导入服务（v0.9.51 P-23）：预览对照零写；可选写入独立只读外部层；
/// 清除外部层；不触碰本地草稿/已发帖/战役/Runbook 数据。
@MainActor
enum PromotionCalendarICSImportService {
    struct LayerReceipt {
        var imported: Int
        var layer: PromotionCalendarICSImportCore.ExternalLayer
    }

    static var externalDirectory: URL {
        StorageRoot.directory.appendingPathComponent("Promotion", isDirectory: true)
    }

    static var externalLayerURL: URL {
        externalDirectory.appendingPathComponent("calendar-external.json")
    }

    static var externalLayerBackupURL: URL {
        externalDirectory.appendingPathComponent("calendar-external.json.bak")
    }

    private static func isSymlink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) ?? false
    }

    private static func validatedICSData(path raw: String) -> Result<(url: URL, data: Data), PromotionCalendarICSImportCore.Failure> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.pathInvalid) }
        let url = URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath).standardizedFileURL
        guard url.pathExtension.lowercased() == "ics", !isSymlink(url) else {
            return .failure(.pathInvalid)
        }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir),
              !isDir.boolValue else { return .failure(.pathInvalid) }
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
              (values.fileSize ?? 0) <= PromotionCalendarICSImportCore.maxBytes else {
            return .failure(.icsTooLarge)
        }
        guard let data = try? Data(contentsOf: url) else { return .failure(.readFailed) }
        guard data.count <= PromotionCalendarICSImportCore.maxBytes else { return .failure(.icsTooLarge) }
        return .success((url, data))
    }

    static func preview(path: String, now: Date = Date())
        -> Result<PromotionCalendarICSImportCore.Report, PromotionCalendarICSImportCore.Failure> {
        let loaded: (url: URL, data: Data)
        switch validatedICSData(path: path) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): loaded = value
        }
        let parsed: PromotionCalendarICSImportCore.ParseResult
        switch PromotionCalendarICSImportCore.parse(data: loaded.data) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): parsed = value
        }
        let local = PromotionCalendarICSService.entries()
        let report = PromotionCalendarICSImportCore.report(parse: parsed,
                                                           sourceName: loaded.url.lastPathComponent,
                                                           localEntries: local, now: now)
        return .success(report)
    }

    static func applyExternalLayer(path: String, confirm: Bool, now: Date = Date())
        -> Result<LayerReceipt, PromotionCalendarICSImportCore.Failure> {
        guard confirm else { return .failure(.confirmRequired) }
        let loaded: (url: URL, data: Data)
        switch validatedICSData(path: path) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): loaded = value
        }
        let parsed: PromotionCalendarICSImportCore.ParseResult
        switch PromotionCalendarICSImportCore.parse(data: loaded.data) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): parsed = value
        }
        guard let layer = PromotionCalendarICSImportCore.makeLayer(parse: parsed,
                                                                   sourceName: loaded.url.lastPathComponent,
                                                                   now: now),
              let data = PromotionCalendarICSImportCore.encodeLayer(layer) else {
            return .failure(.noEvents)
        }
        let fm = FileManager.default
        let fileURL = externalLayerURL
        let backupURL = externalLayerBackupURL
        do {
            try fm.createDirectory(at: externalDirectory, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            let temp = externalDirectory.appendingPathComponent(".calendar-external-\(UUID().uuidString).tmp")
            try data.write(to: temp, options: .atomic)
            guard let back = try? Data(contentsOf: temp),
                  PromotionCalendarICSImportCore.decodeLayer(back) != nil else {
                try? fm.removeItem(at: temp)
                return .failure(.writeFailed)
            }
            if fm.fileExists(atPath: fileURL.path) {
                if fm.fileExists(atPath: backupURL.path) { try? fm.removeItem(at: backupURL) }
                try? fm.copyItem(at: fileURL, to: backupURL)
                _ = try fm.replaceItemAt(fileURL, withItemAt: temp)
            } else {
                try fm.moveItem(at: temp, to: fileURL)
            }
            return .success(LayerReceipt(imported: layer.events.count, layer: layer))
        } catch {
            return .failure(.writeFailed)
        }
    }

    static func externalLayer() -> PromotionCalendarICSImportCore.ExternalLayer? {
        let fm = FileManager.default
        let fileURL = externalLayerURL
        guard fm.fileExists(atPath: fileURL.path) else { return nil }
        if let data = try? Data(contentsOf: fileURL),
           let layer = PromotionCalendarICSImportCore.decodeLayer(data) {
            return layer
        }
        if let backup = try? Data(contentsOf: externalLayerBackupURL),
           let layer = PromotionCalendarICSImportCore.decodeLayer(backup) {
            return layer
        }
        if !isSymlink(fileURL) {
            let stamp = Int(Date().timeIntervalSince1970)
            let corrupt = externalDirectory.appendingPathComponent("calendar-external.json.corrupt-\(stamp)")
            try? fm.moveItem(at: fileURL, to: corrupt)
        }
        return nil
    }

    static func clearExternalLayer(confirm: Bool) -> Result<Int, PromotionCalendarICSImportCore.Failure> {
        guard confirm else { return .failure(.confirmRequired) }
        let fm = FileManager.default
        let fileURL = externalLayerURL
        guard let data = try? Data(contentsOf: fileURL),
              let layer = PromotionCalendarICSImportCore.decodeLayer(data) else {
            return .failure(.emptyLayer)
        }
        let backupURL = externalLayerBackupURL
        do {
            if fm.fileExists(atPath: backupURL.path) { try? fm.removeItem(at: backupURL) }
            try fm.moveItem(at: fileURL, to: backupURL)
            return .success(layer.events.count)
        } catch {
            return .failure(.writeFailed)
        }
    }

    static func resetForTesting() {
        let fm = FileManager.default
        try? fm.removeItem(at: externalLayerURL)
        try? fm.removeItem(at: externalLayerBackupURL)
    }
}
