import CryptoKit
import Foundation

/// 模型服务档案迁移包服务（v0.9.39 A-10）。
///
/// 导出只读 `AgentPreferenceStore.profiles`（不访问 Keychain）；导入只预览/
/// 追加新档案（新 UUID/新 keychainAccount，不写 Key/不覆盖现有档案/不联网）。
@MainActor
enum ModelProfilePortableService {
    struct ExportOutcome: Equatable, Sendable {
        var ok: Bool
        var code: String?
        var path: String?
        var profileCount: Int
        var strippedHeaderCount: Int
        var bytes: Int
        var sha256: String?

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = ["ok": ok, "profileCount": profileCount,
                                      "strippedHeaderCount": strippedHeaderCount,
                                      "bytes": bytes]
            if let code {
                out["code"] = code
                out["error"] = "Error: \(code)"
                out["message"] = ModelProfilePortableService.message(code)
            }
            if let path { out["path"] = path }
            if let sha256 { out["sha256"] = sha256 }
            return out
        }
    }

    struct PreviewOutcome: Equatable, Sendable {
        var ok: Bool
        var code: String?
        var preview: ModelProfilePortableCore.Preview?

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = ["ok": ok]
            if let code {
                out["code"] = code
                out["error"] = "Error: \(code)"
                out["message"] = ModelProfilePortableService.message(code)
            }
            if let preview {
                out["schema"] = ModelProfilePortableCore.schema
                for (key, value) in preview.bridgeJSON { out[key] = value }
            }
            return out
        }
    }

    struct ApplyOutcome: Equatable, Sendable {
        struct Imported: Equatable, Sendable {
            var id: UUID
            var name: String
        }
        var ok: Bool
        var code: String?
        var imported: [Imported]
        var skippedCount: Int
        var strippedHeaderCount: Int

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "ok": ok,
                "importedCount": imported.count,
                "skippedCount": skippedCount,
                "strippedHeaderCount": strippedHeaderCount,
                "imported": imported.map { ["id": $0.id.uuidString, "name": $0.name] },
            ]
            if let code {
                out["code"] = code
                out["error"] = "Error: \(code)"
                out["message"] = ModelProfilePortableService.message(code)
            }
            return out
        }
    }

    static func message(_ code: String) -> String {
        switch code {
        case "invalid-json": return String(localized: "The file is not a valid model profile pack.")
        case "unsupported-schema": return String(localized: "This profile pack uses an unsupported schema.")
        case "too-large": return String(localized: "The profile pack is larger than 1 MB.")
        case "too-many-profiles": return String(localized: "The profile pack contains more than 50 profiles.")
        case "invalid-profile": return String(localized: "A profile in the pack has invalid fields.")
        case "invalid-endpoint": return String(localized: "A profile endpoint is invalid.")
        case "invalid-header": return String(localized: "A profile contains invalid headers.")
        case "empty-pack": return String(localized: "There are no profiles to export or import.")
        case "output-exists": return String(localized: "The destination file already exists.")
        case "read-failed": return String(localized: "The profile pack could not be read.")
        case "write-failed": return String(localized: "The profile pack could not be written.")
        case "invalid-input": return String(localized: "The profile pack path or option is invalid.")
        default: return code
        }
    }

    private static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func portable(_ profile: AIProviderProfile,
                                 includeHeaders: Bool) -> ModelProfilePortableCore.PortableProfile {
        ModelProfilePortableCore.PortableProfile(
            name: profile.name, endpoint: profile.endpoint, model: profile.model,
            modelList: profile.modelList,
            headers: includeHeaders ? profile.headers : [:],
            apiFormat: profile.apiFormat?.rawValue,
            contextWindowTokens: profile.contextWindowTokens)
    }

    static func exportProfiles(includeBuiltins: Bool = false,
                               includeHeaders: Bool = true,
                               to rawPath: String, overwrite: Bool = false,
                               store: AgentPreferenceStore) -> ExportOutcome {
        let path = (rawPath.trimmingCharacters(in: .whitespacesAndNewlines) as NSString)
            .expandingTildeInPath
        guard !path.isEmpty, !path.contains("\0") else {
            return ExportOutcome(ok: false, code: "invalid-input", path: nil,
                                 profileCount: 0, strippedHeaderCount: 0, bytes: 0, sha256: nil)
        }
        let url = URL(fileURLWithPath: path).standardizedFileURL
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.deletingLastPathComponent().path, isDirectory: &isDir),
              isDir.boolValue else {
            return ExportOutcome(ok: false, code: "invalid-input", path: nil,
                                 profileCount: 0, strippedHeaderCount: 0, bytes: 0, sha256: nil)
        }
        if fm.fileExists(atPath: url.path) && !overwrite {
            return ExportOutcome(ok: false, code: "output-exists", path: nil,
                                 profileCount: 0, strippedHeaderCount: 0, bytes: 0, sha256: nil)
        }
        let source = includeBuiltins ? store.profiles : store.profiles.filter { !$0.isBuiltin }
        guard !source.isEmpty else {
            return ExportOutcome(ok: false, code: "empty-pack", path: nil,
                                 profileCount: 0, strippedHeaderCount: 0, bytes: 0, sha256: nil)
        }
        let pack = ModelProfilePortableCore.makePack(
            profiles: source.map { portable($0, includeHeaders: includeHeaders) })
        guard let data = ModelProfilePortableCore.encode(pack) else {
            return ExportOutcome(ok: false, code: "write-failed", path: nil,
                                 profileCount: 0, strippedHeaderCount: 0, bytes: 0, sha256: nil)
        }
        do {
            let temp = url.deletingLastPathComponent()
                .appendingPathComponent(".\(url.lastPathComponent).tmp-\(UUID().uuidString)")
            try data.write(to: temp, options: .atomic)
            if fm.fileExists(atPath: url.path) {
                _ = try fm.replaceItemAt(url, withItemAt: temp)
            } else {
                try fm.moveItem(at: temp, to: url)
            }
            return ExportOutcome(ok: true, code: nil, path: url.path,
                                 profileCount: pack.profiles.count,
                                 strippedHeaderCount: pack.strippedHeaderCount,
                                 bytes: data.count, sha256: sha256Hex(data))
        } catch {
            return ExportOutcome(ok: false, code: "write-failed", path: nil,
                                 profileCount: 0, strippedHeaderCount: 0, bytes: 0, sha256: nil)
        }
    }

    private struct LoadFailure: Error, Equatable {
        let code: String
    }

    private static func loadPack(from rawPath: String) -> Result<ModelProfilePortableCore.Pack, LoadFailure> {
        let path = (rawPath.trimmingCharacters(in: .whitespacesAndNewlines) as NSString)
            .expandingTildeInPath
        guard !path.isEmpty, !path.contains("\0") else {
            return .failure(LoadFailure(code: "invalid-input"))
        }
        let url = URL(fileURLWithPath: path).standardizedFileURL
        let data: Data
        do {
            let values = try url.resourceValues(forKeys: [.fileSizeKey])
            if let size = values.fileSize, size > ModelProfilePortableCore.maxFileBytes {
                return .failure(LoadFailure(code: "too-large"))
            }
            data = try Data(contentsOf: url)
        } catch {
            return .failure(LoadFailure(code: "read-failed"))
        }
        switch ModelProfilePortableCore.parse(data) {
        case .failure(let failure): return .failure(LoadFailure(code: failure.rawValue))
        case .success(let pack): return .success(pack)
        }
    }

    private static func preview(pack: ModelProfilePortableCore.Pack,
                                store: AgentPreferenceStore) -> ModelProfilePortableCore.Preview {
        ModelProfilePortableCore.preview(
            pack,
            existingNames: Set(store.profiles.map(\.name)),
            existingEndpoints: Set(store.profiles.map(\.endpoint)))
    }

    static func previewImport(from rawPath: String,
                              store: AgentPreferenceStore) -> PreviewOutcome {
        switch loadPack(from: rawPath) {
        case .failure(let failure):
            return PreviewOutcome(ok: false, code: failure.code, preview: nil)
        case .success(let pack):
            return PreviewOutcome(ok: true, code: nil, preview: preview(pack: pack, store: store))
        }
    }

    static func applyImport(from rawPath: String,
                            policy: ModelProfilePortableCore.ConflictPolicy = .rename,
                            store: AgentPreferenceStore) -> ApplyOutcome {
        switch loadPack(from: rawPath) {
        case .failure(let failure):
            return ApplyOutcome(ok: false, code: failure.code, imported: [], skippedCount: 0,
                                strippedHeaderCount: 0)
        case .success(let pack):
            let plan = ModelProfilePortableCore.apply(
                pack, existingNames: Set(store.profiles.map(\.name)), policy: policy)
            var created: [AIProviderProfile] = []
            var imported: [ApplyOutcome.Imported] = []
            for item in plan.profiles {
                let profile = AIProviderProfile(
                    name: item.name, endpoint: item.endpoint, model: item.model,
                    modelList: item.modelList, headers: item.headers, isBuiltin: false,
                    apiFormat: item.apiFormat.flatMap(AIProviderProfile.APIFormat.init(rawValue:)),
                    contextWindowTokens: item.contextWindowTokens)
                created.append(profile)
                imported.append(.init(id: profile.id, name: profile.name))
            }
            if !created.isEmpty {
                var updated = store.profiles
                updated.append(contentsOf: created)
                store.profiles = updated
            }
            return ApplyOutcome(ok: true, code: nil, imported: imported,
                                skippedCount: plan.skippedNames.count,
                                strippedHeaderCount: preview(pack: pack, store: store)
                                    .strippedHeaderCount)
        }
    }
}
