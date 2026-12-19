import Foundation

/// 运营业务台账本地迁移包服务（v0.9.45 P-17）。
///
/// 导出只在新文件写入 pack，回读字节/SHA 校验后原子改名；导入先只读预览并保存
/// 内存计划（≤8 个、10 分钟），确认 apply 时重核文件 SHA/当前台账指纹再一次性
/// add-only 合并。不联网、不读 Keychain、不创建账号会话、不写墓碑/竞品历史。
@MainActor
enum PromotionBusinessPackService {
    typealias Core = PromotionBusinessPackCore

    struct Receipt: Equatable {
        var path: String
        var bytes: Int
        var sha256: String
        var counts: [String: Int]
        var total: Int

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "path": path,
                "bytes": bytes,
                "sha256": sha256,
                "counts": counts,
                "total": total,
            ]
        }
    }

    struct Preview: Equatable {
        var planID: UUID
        var planHash: String
        var createdAt: Date
        var expiresAt: Date
        var bytes: Int
        var sha256: String
        var exportedAt: String
        var appVersion: String
        var counts: [String: Int]
        var newCounts: [String: Int]
        var existingCounts: [String: Int]
        var conflictCounts: [String: Int]
        var warnings: [String]
        var danglingReferences: Int
        var totalNew: Int
        var totalConflicts: Int
        var totalRecords: Int

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "planID": planID.uuidString,
                "planHash": planHash,
                "createdAt": createdAt.timeIntervalSince1970,
                "expiresAt": expiresAt.timeIntervalSince1970,
                "bytes": bytes,
                "sha256": sha256,
                "exportedAt": exportedAt,
                "appVersion": appVersion,
                "counts": counts,
                "newCounts": newCounts,
                "existingCounts": existingCounts,
                "conflictCounts": conflictCounts,
                "warnings": warnings,
                "danglingReferences": danglingReferences,
                "totalNew": totalNew,
                "totalConflicts": totalConflicts,
                "totalRecords": totalRecords,
            ]
        }
    }

    struct ApplyReceipt: Equatable {
        var added: [String: Int]
        var skippedExisting: [String: Int]
        var totalAdded: Int
        var totalSkipped: Int
        var warnings: [String]

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "added": added,
                "skippedExisting": skippedExisting,
                "totalAdded": totalAdded,
                "totalSkipped": totalSkipped,
                "warnings": warnings,
            ]
        }
    }

    private struct Plan {
        var id: UUID
        var path: String
        var packSHA256: String
        var existingFingerprint: String
        var planHash: String
        var newCounts: [String: Int]
        var warnings: [String]
        var createdAt: Date
        var expiresAt: Date
    }

    private static var plans: [Plan] = []

    static func clearPlans() {
        plans.removeAll()
    }

    static func planCount() -> Int { plans.count }

    nonisolated static func failureJSON(_ failure: Core.Failure) -> [String: Any] {
        ["ok": false, "code": failure.rawValue, "error": "Error: \(failure.rawValue)"]
    }

    private static func prunePlans(now: Date) {
        plans.removeAll { $0.expiresAt <= now }
    }

    private static func isSymlink(_ url: URL) -> Bool {
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil {
            return true
        }
        return (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
    }

    private static func currentAppVersion() -> String {
        if let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !version.isEmpty {
            return version
        }
        let catalogVersion = WhatsNewStore.shared.versionName
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return catalogVersion.isEmpty ? "unknown" : catalogVersion
    }

    private static func timestampUTC(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }

    // MARK: - Export

    static func export(directory rawDirectory: String,
                       now: Date = Date()) -> Result<Receipt, Core.Failure> {
        let trimmed = rawDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.invalidInput) }
        let expanded = (trimmed as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else { return .failure(.invalidInput) }
        let directoryURL = URL(fileURLWithPath: expanded, isDirectory: true).standardizedFileURL
        let fm = FileManager.default
        if isSymlink(directoryURL), !["/tmp", "/var"].contains(directoryURL.path) {
            return .failure(.invalidInput)
        }
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: directoryURL.path, isDirectory: &isDirectory) else {
            return .failure(.notFound)
        }
        guard isDirectory.boolValue else { return .failure(.invalidInput) }

        let filename = "PromotionBusiness-\(timestampUTC(now)).json"
        let targetURL = directoryURL.appendingPathComponent(filename)
        if fm.fileExists(atPath: targetURL.path) || isSymlink(targetURL) {
            return .failure(.outputExists)
        }

        let payload = PromotionStore.shared.businessPackSnapshot()
        let pack = Core.makePack(payload: payload, appVersion: currentAppVersion(),
                                 exportedAt: now)
        guard let data = Core.encode(pack) else { return .failure(.writeFailed) }
        switch Core.validate(packData: data) {
        case .failure(let failure):
            return .failure(failure)
        case .success:
            break
        }

        let tempURL = directoryURL.appendingPathComponent(".tmp-\(UUID().uuidString)")
        guard !fm.fileExists(atPath: tempURL.path), !isSymlink(tempURL) else {
            return .failure(.writeFailed)
        }
        let expectedSHA = Core.sha256Hex(data)
        do {
            try data.write(to: tempURL, options: [])
            let readback = try Data(contentsOf: tempURL)
            guard readback == data, readback.count == data.count,
                  Core.sha256Hex(readback) == expectedSHA else {
                try? fm.removeItem(at: tempURL)
                return .failure(.verificationFailed)
            }
            if fm.fileExists(atPath: targetURL.path) || isSymlink(targetURL) {
                try? fm.removeItem(at: tempURL)
                return .failure(.outputExists)
            }
            do {
                try fm.moveItem(at: tempURL, to: targetURL)
            } catch {
                try? fm.removeItem(at: tempURL)
                if fm.fileExists(atPath: targetURL.path) || isSymlink(targetURL) {
                    return .failure(.outputExists)
                }
                return .failure(.writeFailed)
            }
        } catch {
            try? fm.removeItem(at: tempURL)
            return .failure(.writeFailed)
        }

        return .success(Receipt(path: targetURL.path, bytes: data.count, sha256: expectedSHA,
                                counts: pack.payload.countsJSON, total: pack.payload.totalCount))
    }

    // MARK: - Import preview

    private static func readPackFileForPreview(_ rawPath: String) -> Result<Data, Core.Failure> {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.invalidInput) }
        let expanded = (trimmed as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else { return .failure(.invalidInput) }
        let url = URL(fileURLWithPath: expanded).standardizedFileURL
        if isSymlink(url) { return .failure(.invalidInput) }
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            return .failure(.notFound)
        }
        guard !isDirectory.boolValue else { return .failure(.invalidInput) }
        guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else {
            return .failure(.invalidInput)
        }
        if let attrs = try? fm.attributesOfItem(atPath: url.path),
           let size = (attrs[.size] as? NSNumber)?.intValue, size > Core.maxFileBytes {
            return .failure(.packTooLarge)
        }
        do {
            let data = try Data(contentsOf: url)
            guard data.count <= Core.maxFileBytes else { return .failure(.packTooLarge) }
            return .success(data)
        } catch {
            return .failure(fm.fileExists(atPath: url.path) ? .invalidInput : .notFound)
        }
    }

    /// pack 记录解码校验（模型层容错由现有 Codable 承担，类型/枚举错 → corrupt-pack）。
    private static func validateModelRecords(_ payload: Core.Payload) -> Core.Failure? {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        func valid<T: Decodable>(_ type: T.Type, _ collection: Core.Collection) -> Bool {
            guard let data = try? encoder.encode(payload[collection]) else { return false }
            return (try? decoder.decode([T].self, from: data)) != nil
        }
        let ok = valid(PromotionGoal.self, .goals)
            && valid(PromotionPost.self, .posts)
            && valid(PromotionAccount.self, .accounts)
            && valid(PromotionLesson.self, .lessons)
            && valid(PromotionInteraction.self, .interactions)
            && valid(PromotionCampaign.self, .campaigns)
            && valid(MentionSource.self, .mentionSources)
            && valid(PromotionExperiment.self, .experiments)
            && valid(PromotionCompetitorSource.self, .competitorSources)
        return ok ? nil : .corruptPack
    }

    static func previewImport(path rawPath: String,
                              now: Date = Date()) -> Result<Preview, Core.Failure> {
        let data: Data
        switch readPackFileForPreview(rawPath) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): data = value
        }

        let validation: Core.Validation
        switch Core.validate(packData: data) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): validation = value
        }
        if let failure = validateModelRecords(validation.pack.payload) {
            return .failure(failure)
        }

        let snapshot = PromotionStore.shared.businessPackSnapshot()
        let ledger = Core.existingLedger(from: snapshot)
        let summary: Core.PreviewSummary
        switch Core.preview(packData: data, existingLedger: ledger) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): summary = value
        }

        let packSHA = Core.sha256Hex(data)
        let hash = Core.planHash(packSHA256: packSHA,
                                 existingFingerprint: ledger.fingerprint,
                                 counts: summary.newCounts)
        prunePlans(now: now)
        while plans.count >= Core.maxPlans {
            plans.removeFirst()
        }
        let id = UUID()
        let expiresAt = now.addingTimeInterval(Core.planTTLSeconds)
        plans.append(Plan(
            id: id, path: URL(fileURLWithPath: (rawPath.trimmingCharacters(
                in: .whitespacesAndNewlines) as NSString).expandingTildeInPath)
                .standardizedFileURL.path,
            packSHA256: packSHA, existingFingerprint: ledger.fingerprint,
            planHash: hash, newCounts: summary.newCounts, warnings: summary.warnings,
            createdAt: now, expiresAt: expiresAt))

        return .success(Preview(
            planID: id, planHash: hash, createdAt: now, expiresAt: expiresAt,
            bytes: data.count, sha256: packSHA,
            exportedAt: summary.pack.exportedAt, appVersion: summary.pack.appVersion,
            counts: validation.counts, newCounts: summary.newCounts,
            existingCounts: summary.existingCounts, conflictCounts: summary.conflictCounts,
            warnings: summary.warnings, danglingReferences: summary.danglingReferenceCount,
            totalNew: summary.totalNew, totalConflicts: summary.totalConflicts,
            totalRecords: validation.totalRecords))
    }

    // MARK: - Import apply

    private static func rereadPackForApply(path: String) -> Result<Data, Core.Failure> {
        let url = URL(fileURLWithPath: path).standardizedFileURL
        if isSymlink(url) { return .failure(.packChanged) }
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory),
              !isDirectory.boolValue,
              (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else {
            return .failure(.packChanged)
        }
        if let attrs = try? fm.attributesOfItem(atPath: url.path),
           let size = (attrs[.size] as? NSNumber)?.intValue, size > Core.maxFileBytes {
            return .failure(.packTooLarge)
        }
        do {
            let data = try Data(contentsOf: url)
            guard data.count <= Core.maxFileBytes else { return .failure(.packTooLarge) }
            return .success(data)
        } catch {
            return .failure(.packChanged)
        }
    }

    static func applyImport(planID rawPlanID: String, planHash: String, confirm: Bool,
                            now: Date = Date()) -> Result<ApplyReceipt, Core.Failure> {
        guard confirm else { return .failure(.confirmRequired) }
        let idText = rawPlanID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let id = UUID(uuidString: idText) else { return .failure(.invalidPlan) }
        // 清理其他过期计划；目标计划单独检查，以便区分过期 vs 未知。
        plans.removeAll { $0.expiresAt <= now && $0.id != id }
        guard let index = plans.firstIndex(where: { $0.id == id }) else {
            return .failure(.invalidPlan)
        }
        let plan = plans[index]
        guard now < plan.expiresAt else {
            plans.remove(at: index)
            return .failure(.planExpired)
        }
        let expectedHash = planHash.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !expectedHash.isEmpty else { return .failure(.invalidInput) }
        guard expectedHash == plan.planHash else { return .failure(.stalePlan) }

        let data: Data
        switch rereadPackForApply(path: plan.path) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): data = value
        }
        guard Core.sha256Hex(data) == plan.packSHA256 else { return .failure(.packChanged) }

        let validation: Core.Validation
        switch Core.validate(packData: data) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): validation = value
        }
        if let failure = validateModelRecords(validation.pack.payload) {
            return .failure(failure)
        }

        let snapshot = PromotionStore.shared.businessPackSnapshot()
        let ledger = Core.existingLedger(from: snapshot)
        guard ledger.fingerprint == plan.existingFingerprint else {
            return .failure(.stalePlan)
        }

        let summary: Core.PreviewSummary
        switch Core.preview(packData: data, existingLedger: ledger) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): summary = value
        }
        let currentHash = Core.planHash(packSHA256: plan.packSHA256,
                                        existingFingerprint: ledger.fingerprint,
                                        counts: summary.newCounts)
        guard currentHash == plan.planHash else { return .failure(.stalePlan) }

        switch PromotionStore.shared.applyBusinessImport(validation.pack.payload) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let outcome):
            plans.removeAll { $0.id == id }
            return .success(ApplyReceipt(
                added: outcome.added, skippedExisting: outcome.skippedExisting,
                totalAdded: outcome.totalAdded, totalSkipped: outcome.totalSkipped,
                warnings: summary.warnings))
        }
    }
}
