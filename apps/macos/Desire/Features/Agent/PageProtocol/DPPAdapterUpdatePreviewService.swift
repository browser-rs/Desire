import Foundation

/// DPP 更新预检服务（v0.9.48 F-19）：plan 只存内存 10 分钟，不自动安装。
@MainActor
enum DPPAdapterUpdatePreviewService {
    struct Plan {
        var planID: UUID
        var name: String
        var sourceURL: String
        var rawSHA256: String
        var installedPackageHash: String
        var signatureState: String
        var signerFingerprint: String?
        var pinState: String
        var createdAt: Date
        var report: DPPAdapterHistoryDiffCore.Report
        var prepared: DPPAdapterStore.PreparedRemoteUpdate
    }

    private static var plans: [UUID: Plan] = [:]

    static func preview(name: String) async -> Result<Plan, Error> {
        let store = DPPAdapterStore.shared
        guard let current = store.adapters.first(where: { $0.name == name }) else {
            return .failure(DPPAdapterUpdatePreviewCore.Failure.adapterNotFound)
        }
        guard let source = current.sourceURL, !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(DPPAdapterUpdatePreviewCore.Failure.missingSourceURL)
        }
        guard DPPAdapterUpdatePreviewCore.validSourceURL(source) != nil else {
            return .failure(DPPAdapterUpdatePreviewCore.Failure.invalidURL)
        }
        do {
            let prepared = try await store.prepareRemoteUpdate(source)
            switch DPPAdapterUpdatePreviewCore.validateRemoteName(
                current: current.name, remote: prepared.preview.adapter.name) {
            case .failure(let failure): return .failure(failure)
            case .success: break
            }
            let now = Date()
            let report: DPPAdapterHistoryDiffCore.Report
            switch DPPAdapterUpdatePreviewCore.evaluate(
                current: current, remote: prepared.preview.adapter,
                signatureState: prepared.signatureState,
                signerFingerprint: prepared.signerFingerprint,
                pinState: prepared.pinState, now: now, createdAt: now) {
            case .failure(let failure): return .failure(failure)
            case .success(let value): report = value
            }
            let installedHash = current.packageHash ?? DPPAdapterUpdatePreviewCore.planHash(
                name: current.name, sourceURL: source, rawSHA256: "",
                installedPackageHash: "", signatureState: "", signerFingerprint: nil, pinState: "")
            let planID = UUID()
            let plan = Plan(planID: planID, name: name, sourceURL: source,
                            rawSHA256: prepared.rawSHA256,
                            installedPackageHash: installedHash,
                            signatureState: prepared.signatureState,
                            signerFingerprint: prepared.signerFingerprint,
                            pinState: prepared.pinState, createdAt: now,
                            report: report, prepared: prepared)
            plans[planID] = plan
            return .success(plan)
        } catch {
            return .failure(error)
        }
    }

    static func apply(planID: UUID, confirm: Bool, expectedSHA256: String? = nil) throws -> DPPAdapter {
        guard confirm else { throw DPPAdapterUpdatePreviewCore.Failure.confirmRequired }
        guard let plan = plans[planID] else { throw DPPAdapterUpdatePreviewCore.Failure.planChanged }
        guard !DPPAdapterUpdatePreviewCore.planExpired(createdAt: plan.createdAt, now: Date()) else {
            plans.removeValue(forKey: planID)
            throw DPPAdapterUpdatePreviewCore.Failure.planExpired
        }
        if let expectedSHA256, expectedSHA256.lowercased() != plan.rawSHA256.lowercased() {
            throw DPPAdapterUpdatePreviewCore.Failure.planChanged
        }
        guard let current = DPPAdapterStore.shared.adapters.first(where: { $0.name == plan.name }),
              (current.packageHash ?? "") == plan.installedPackageHash else {
            throw DPPAdapterUpdatePreviewCore.Failure.planChanged
        }
        let updated = try DPPAdapterStore.shared.installPreparedRemoteUpdate(plan.prepared, confirmUpdate: true)
        plans.removeValue(forKey: planID)
        return updated
    }

    static func discard(planID: UUID) { plans.removeValue(forKey: planID) }
    static func clearAll() { plans.removeAll() }
}
