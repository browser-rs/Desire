import Foundation

/// `.desimage` 原子保存/恢复规则（v0.9.37 I-08，Foundation-only 进 harness）。
/// 只做路径/期望文件集合/恢复状态判定；实际写盘与校验在服务层。
nonisolated enum ImageProjectSaveCore {
    static let backupSuffix = ".bak"
    static let corruptSuffix = ".corrupt"

    struct ExpectedSet: Equatable, Sendable {
        var files: Set<String>
    }

    enum RecoveryAction: Equatable, Sendable {
        case clean
        case restoreBackupAvailable
        case unrecoverable
    }

    struct RecoveryState: Equatable, Sendable {
        var targetValid: Bool
        var backupValid: Bool
        var action: RecoveryAction
        var orphanTemps: [String]
    }

    static func validateManifest(_ manifest: ImageEditorProjectManifest) -> String? {
        if let error = manifest.validationError() { return error }
        var ids = Set<UUID>()
        for layer in manifest.layers {
            guard ids.insert(layer.id).inserted else { return "Duplicate layer id" }
        }
        return nil
    }

    static func expectedSet(for manifest: ImageEditorProjectManifest) -> ExpectedSet {
        var files: Set<String> = [ImageEditorProjectManifest.FileLayout.manifest]
        for layer in manifest.layers {
            if layer.hasBitmap && !layer.isAdjustment {
                files.insert(ImageEditorProjectManifest.FileLayout.layer(layer.id))
            }
            if layer.hasMask {
                files.insert(ImageEditorProjectManifest.FileLayout.mask(layer.id))
            }
        }
        return ExpectedSet(files: files)
    }

    static func missingFiles(expected: ExpectedSet, present: Set<String>) -> [String] {
        expected.files.subtracting(present).sorted()
    }

    static func extraFiles(expected: ExpectedSet, present: Set<String>) -> [String] {
        present.subtracting(expected.files).sorted()
    }

    static func backupURL(for target: URL) -> URL {
        target.deletingLastPathComponent()
            .appendingPathComponent(target.lastPathComponent + backupSuffix)
    }

    static func tempURL(for target: URL, id: UUID = UUID()) -> URL {
        target.deletingLastPathComponent()
            .appendingPathComponent(".\(target.lastPathComponent).tmp-\(id.uuidString)",
                                    isDirectory: true)
    }

    static func corruptURL(for target: URL, id: UUID = UUID()) -> URL {
        target.deletingLastPathComponent()
            .appendingPathComponent(target.lastPathComponent + corruptSuffix
                                    + "-" + id.uuidString.prefix(8))
    }

    static func recoveryState(targetValid: Bool, backupValid: Bool,
                              tempNames: [String]) -> RecoveryState {
        let action: RecoveryAction
        if targetValid {
            action = .clean
        } else if backupValid {
            action = .restoreBackupAvailable
        } else {
            action = .unrecoverable
        }
        return RecoveryState(targetValid: targetValid, backupValid: backupValid,
                             action: action, orphanTemps: tempNames.sorted())
    }
}
