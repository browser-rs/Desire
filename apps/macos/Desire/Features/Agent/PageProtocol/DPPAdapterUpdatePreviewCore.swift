import CryptoKit
import Foundation

/// DPP 适配器更新预检纯逻辑（v0.9.48 F-19，Foundation-only 进 harness）。
nonisolated enum DPPAdapterUpdatePreviewCore {
    enum Failure: Error, Equatable, Sendable {
        case adapterNotFound
        case missingSourceURL
        case invalidURL
        case nameMismatch
        case versionPinned
        case invalidSignature
        case untrustedKey
        case planExpired
        case planChanged
        case confirmRequired

        var code: String {
            switch self {
            case .adapterNotFound: return "adapter-not-found"
            case .missingSourceURL: return "missing-source-url"
            case .invalidURL: return "invalid-url"
            case .nameMismatch: return "name-mismatch"
            case .versionPinned: return "version-pinned"
            case .invalidSignature: return "invalid-signature"
            case .untrustedKey: return "untrusted-key"
            case .planExpired: return "plan-expired"
            case .planChanged: return "pack-changed"
            case .confirmRequired: return "confirm-required"
            }
        }
    }

    static let planTTL: TimeInterval = 600

    static func validSourceURL(_ raw: String?) -> URL? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty, let url = URL(string: raw),
              url.scheme?.lowercased() == "https", url.host != nil else { return nil }
        return url
    }

    static func validateRemoteName(current: String, remote: String) -> Result<Void, Failure> {
        current == remote ? .success(()) : .failure(.nameMismatch)
    }

    static func planExpired(createdAt: Date, now: Date) -> Bool {
        now.timeIntervalSince(createdAt) > planTTL
    }

    static func planHash(name: String, sourceURL: String, rawSHA256: String,
                         installedPackageHash: String, signatureState: String,
                         signerFingerprint: String?, pinState: String) -> String {
        let canonical = [name, sourceURL, rawSHA256, installedPackageHash,
                         signatureState, signerFingerprint ?? "", pinState].joined(separator: "\n")
        return SHA256.hash(data: Data(canonical.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func evaluate(current: DPPAdapter, remote: DPPAdapter,
                         signatureState: String, signerFingerprint: String?,
                         pinState: String, now: Date, createdAt: Date) -> Result<DPPAdapterHistoryDiffCore.Report, Failure> {
        if now.timeIntervalSince(createdAt) > planTTL { return .failure(.planExpired) }
        if current.name != remote.name { return .failure(.nameMismatch) }
        if signatureState == "signed-untrusted" { return .failure(.untrustedKey) }
        if signatureState == "invalid-signature" || signatureState == "malformed" {
            return .failure(.invalidSignature)
        }
        if pinState == "downgrade" { return .failure(.versionPinned) }
        let report = DPPAdapterHistoryDiffCore.diff(
            base: current, baseKey: "installed", baseLabel: "Installed",
            target: remote, targetID: "remote", targetLabel: "Remote")
        return .success(report)
    }
}
