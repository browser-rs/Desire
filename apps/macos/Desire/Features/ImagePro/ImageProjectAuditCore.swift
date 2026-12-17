import Foundation

/// `.desimage` 工程预检与链接源收集规则（v0.9.36 I-07，Foundation-only 进 harness）。
/// audit 只读；collect 只做前置判定与统计，绝不原地修改源工程。
nonisolated enum ImageProjectAuditCore {
    struct LayerInput: Equatable {
        var id: UUID
        var name: String
        var hasBitmap: Bool
        var hasMask: Bool
        var sourceKind: String?      // embedded | linked | missing
        var sourceStatus: String?    // unchanged | changed | missing | unreadable | embedded
        var sourceFileName: String?
        var sourceBytes: Int?
        var hasLinkedPath: Bool

        init(id: UUID, name: String, hasBitmap: Bool, hasMask: Bool,
             sourceKind: String? = nil, sourceStatus: String? = nil,
             sourceFileName: String? = nil, sourceBytes: Int? = nil,
             hasLinkedPath: Bool = false) {
            self.id = id
            self.name = name
            self.hasBitmap = hasBitmap
            self.hasMask = hasMask
            self.sourceKind = sourceKind
            self.sourceStatus = sourceStatus
            self.sourceFileName = sourceFileName
            self.sourceBytes = sourceBytes
            self.hasLinkedPath = hasLinkedPath
        }
    }

    struct Input: Equatable {
        var manifestVersion: Int
        var canvasWidth: Double
        var canvasHeight: Double
        var activeLayerID: UUID?
        var layers: [LayerInput]
        var files: Set<String>
        var masks: Set<String>

        init(manifestVersion: Int = 1, canvasWidth: Double, canvasHeight: Double,
             activeLayerID: UUID?, layers: [LayerInput],
             files: Set<String>, masks: Set<String>) {
            self.manifestVersion = manifestVersion
            self.canvasWidth = canvasWidth
            self.canvasHeight = canvasHeight
            self.activeLayerID = activeLayerID
            self.layers = layers
            self.files = files
            self.masks = masks
        }
    }

    struct Diagnostic: Equatable, Sendable {
        var code: String
        var severity: String   // error | warning
        var message: String
        var layerID: UUID? = nil
        var layerName: String? = nil

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = ["code": code, "severity": severity, "message": message]
            if let layerID { out["layerID"] = layerID.uuidString }
            if let layerName { out["layerName"] = layerName }
            return out
        }
    }

    struct Report: Equatable, Sendable {
        var ok: Bool
        var errors: Int
        var warnings: Int
        var layerCount: Int
        var linkedSourceCount: Int
        var embeddedSourceCount: Int
        var missingLinkedCount: Int
        var changedLinkedCount: Int
        var unreadableLinkedCount: Int
        var totalEmbeddedBytes: Int
        var canCollect: Bool
        var requiresAcceptChanged: Bool
        var diagnostics: [Diagnostic]
        var summary: String

        var bridgeJSON: [String: Any] {
            [
                "ok": ok, "errors": errors, "warnings": warnings,
                "layerCount": layerCount,
                "linkedSourceCount": linkedSourceCount,
                "embeddedSourceCount": embeddedSourceCount,
                "missingLinkedCount": missingLinkedCount,
                "changedLinkedCount": changedLinkedCount,
                "unreadableLinkedCount": unreadableLinkedCount,
                "totalEmbeddedBytes": totalEmbeddedBytes,
                "canCollect": canCollect,
                "requiresAcceptChanged": requiresAcceptChanged,
                "diagnostics": diagnostics.map(\.bridgeJSON),
                "summary": summary,
            ]
        }
    }

    static let maxObjectBytes = 50 * 1024 * 1024
    static let maxProjectBytes = 500 * 1024 * 1024
    static let supportedVersion = 1

    static func audit(_ input: Input) -> Report {
        var diagnostics: [Diagnostic] = []
        func add(_ code: String, _ severity: String, _ message: String,
                 layer: LayerInput? = nil) {
            diagnostics.append(Diagnostic(code: code, severity: severity, message: message,
                                          layerID: layer?.id, layerName: layer?.name))
        }
        if input.manifestVersion > supportedVersion || input.manifestVersion < 1 {
            add("manifest-version-unsupported", "error",
                "Project version \(input.manifestVersion) is not supported")
        }
        if input.layers.isEmpty {
            add("no-layers", "error", "Project contains no layers")
        }
        if let active = input.activeLayerID,
           !input.layers.contains(where: { $0.id == active }) {
            add("active-layer-missing", "error", "Active layer is missing from the project")
        }
        var linkedCount = 0
        var embeddedCount = 0
        var missingLinked = 0
        var changedLinked = 0
        var unreadableLinked = 0
        var totalEmbedded = 0
        for layer in input.layers {
            if layer.hasBitmap, !input.files.contains("layers/\(layer.id.uuidString).png") {
                add("missing-layer-file", "error",
                    "Layer bitmap is missing from the project package", layer: layer)
            }
            if layer.hasMask, !input.masks.contains("masks/\(layer.id.uuidString).png") {
                add("missing-mask-file", "error",
                    "Layer mask is missing from the project package", layer: layer)
            }
            guard let kind = layer.sourceKind?.lowercased() else { continue }
            switch kind {
            case "embedded":
                embeddedCount += 1
                let bytes = max(0, layer.sourceBytes ?? 0)
                totalEmbedded += bytes
                if bytes > maxObjectBytes {
                    add("source-too-large", "error",
                        "Embedded source exceeds \(maxObjectBytes) bytes", layer: layer)
                }
            case "linked":
                linkedCount += 1
                if !layer.hasLinkedPath {
                    add("legacy-linked-source", "warning",
                        "Linked source has no stored path or bookmark", layer: layer)
                }
                let status = (layer.sourceStatus ?? "unreadable").lowercased()
                switch status {
                case "unchanged", "embedded":
                    break
                case "changed":
                    changedLinked += 1
                    add("changed-linked-source", "error",
                        "Linked source changed since it was linked", layer: layer)
                case "missing":
                    missingLinked += 1
                    add("missing-linked-source", "error",
                        "Linked source file is missing", layer: layer)
                default:
                    unreadableLinked += 1
                    add("unreadable-linked-source", "error",
                        "Linked source cannot be read", layer: layer)
                }
                if let bytes = layer.sourceBytes, bytes > maxObjectBytes {
                    add("source-too-large", "error",
                        "Linked source exceeds \(maxObjectBytes) bytes", layer: layer)
                }
            case "missing":
                missingLinked += 1
                add("missing-linked-source", "error",
                    "Linked source is marked missing", layer: layer)
            default:
                unreadableLinked += 1
                add("unreadable-linked-source", "error",
                    "Unknown linked source kind '\(kind)'", layer: layer)
            }
        }
        if totalEmbedded > maxProjectBytes {
            add("project-too-large", "error",
                "Embedded sources exceed \(maxProjectBytes) bytes")
        }
        let errors = diagnostics.filter { $0.severity == "error" }
        let warnings = diagnostics.filter { $0.severity == "warning" }
        let blocking = errors.contains { $0.code != "changed-linked-source" }
        let requiresAccept = errors.contains { $0.code == "changed-linked-source" }
        let canCollect = !blocking
        let ok = errors.isEmpty
        let summary: String
        if ok && warnings.isEmpty {
            summary = "ok · \(input.layers.count) layer(s)"
        } else {
            summary = "\(errors.count) error(s) · \(warnings.count) warning(s)"
        }
        // 去重同码同层（例如既有 legacy 警告又有同层多问题保留各自消息）
        return Report(ok: ok, errors: errors.count, warnings: warnings.count,
                      layerCount: input.layers.count,
                      linkedSourceCount: linkedCount,
                      embeddedSourceCount: embeddedCount,
                      missingLinkedCount: missingLinked,
                      changedLinkedCount: changedLinked,
                      unreadableLinkedCount: unreadableLinked,
                      totalEmbeddedBytes: totalEmbedded,
                      canCollect: canCollect,
                      requiresAcceptChanged: requiresAccept,
                      diagnostics: diagnostics, summary: summary)
    }

    static func collectDecision(_ report: Report, acceptChanged: Bool) -> (ok: Bool, code: String?) {
        if report.errors == 0 { return (true, nil) }
        let blocking = report.diagnostics.filter {
            $0.severity == "error" && $0.code != "changed-linked-source"
        }
        if let first = blocking.first { return (false, first.code) }
        if report.changedLinkedCount > 0 {
            return acceptChanged ? (true, nil) : (false, "source-changed")
        }
        return (false, "collect-blocked")
    }

}
