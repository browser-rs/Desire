import Foundation

/// 工程 Look 迁移包 IO 服务（v0.9.48 V-20）：目录包 + 内容寻址 LUT。
@MainActor
enum VideoColorLookPackService {
    struct Preview {
        var packURL: URL
        var manifest: VideoColorLookPackCore.Manifest
        var looks: [VideoColorLookPackCore.PackLook]
        var lutData: [String: Data]
    }

    struct Failure: LocalizedError {
        var code: String
        var message: String
        var errorDescription: String? { message }
        init(_ code: String, _ message: String) {
            self.code = code
            self.message = message
        }
        init(core: VideoColorLookPackCore.Failure) {
            let text: String
            switch core {
            case .invalidName: text = String(localized: "A Look name is invalid.")
            case .duplicateName: text = String(localized: "The pack contains duplicate Look names.")
            case .lookLimit: text = String(localized: "The project would exceed 50 Looks.")
            case .invalidGrade: text = String(localized: "A Look grade is invalid or neutral.")
            case .lutMissing: text = String(localized: "A referenced LUT file is missing.")
            case .lutInvalid: text = String(localized: "A LUT file is not a valid .cube.")
            case .lutTooLarge: text = String(localized: "A LUT file exceeds the 4 MB limit.")
            case .packTooLarge: text = String(localized: "The Look pack exceeds the size limit.")
            case .invalidPackage: text = String(localized: "The Look pack is invalid or has been changed.")
            case .packChanged: text = String(localized: "The Look pack changed since preview.")
            case .confirmRequired: text = String(localized: "Confirm replacing existing Looks.")
            case .conflictCount: text = String(localized: "The project would exceed 50 Looks.")
            }
            self.code = core.code
            self.message = text
        }
    }

    private static func isSymbolicLink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
    }

    static func export(store: VideoEditorStore, toParent parent: URL) throws -> URL {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: parent.path, isDirectory: &isDir), isDir.boolValue,
              !isSymbolicLink(parent) else {
            throw Failure("invalid-input", String(localized: "Choose an existing parent folder."))
        }
        let looks = store.project.colorLooks ?? []
        guard !looks.isEmpty else { throw Failure("invalid-input", String(localized: "No Looks to export.")) }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(secondsFromGMT: 0)
        fmt.dateFormat = "yyyyMMdd-HHmmss"
        let base = "DesireColorLookPack-\(fmt.string(from: Date()))"
        var packURL = parent.appendingPathComponent(base, isDirectory: true)
        if fm.fileExists(atPath: packURL.path) {
            packURL = parent.appendingPathComponent("\(base)-\(UUID().uuidString.prefix(4))", isDirectory: true)
        }
        let lutsDir = packURL.appendingPathComponent("luts", isDirectory: true)
        try fm.createDirectory(at: lutsDir, withIntermediateDirectories: true)
        var packed: [VideoColorLookPackCore.PackLook] = []
        var lutRefs: [String: VideoColorLookPackCore.LutRef] = [:]
        var totalLutBytes = 0
        for look in looks {
            guard let name = VideoColorLookPackCore.validName(look.name) else {
                throw Failure(core: .invalidName)
            }
            let grade = look.grade.clamped()
            guard !grade.isNeutral else { throw Failure(core: .invalidGrade) }
            var entry = VideoColorLookPackCore.PackLook(name: name, grade: VideoColorLookPackCore.filteredGrade(grade))
            if !grade.lutPath.isEmpty {
                let lutURL = URL(fileURLWithPath: (grade.lutPath as NSString).expandingTildeInPath)
                guard let values = try? lutURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                      values.isRegularFile == true, values.isSymbolicLink != true else {
                    throw Failure(core: .lutMissing)
                }
                guard let data = try? Data(contentsOf: lutURL), !data.isEmpty else {
                    throw Failure(core: .lutMissing)
                }
                guard data.count <= VideoColorLookPackCore.maxLutBytes else { throw Failure(core: .lutTooLarge) }
                guard let text = String(data: data, encoding: .utf8),
                      case .success = TimelineCore.ColorLUT.parse(text) else {
                    throw Failure(core: .lutInvalid)
                }
                let sha = VideoColorLookPackCore.sha256Hex(data)
                if lutRefs[sha] == nil {
                    totalLutBytes += data.count
                    guard totalLutBytes <= VideoColorLookPackCore.maxTotalLutBytes else {
                        throw Failure(core: .packTooLarge)
                    }
                    let fileName = "luts/\(sha).cube"
                    try data.write(to: packURL.appendingPathComponent(fileName), options: .atomic)
                    lutRefs[sha] = VideoColorLookPackCore.LutRef(sha256: sha, fileName: fileName, bytes: data.count)
                }
                entry.lutSHA256 = sha
                entry.lutFileName = lutURL.lastPathComponent
                entry.lutBytes = data.count
            }
            packed.append(entry)
        }
        guard let looksData = VideoColorLookPackCore.encode(packed) else {
            throw Failure(core: .invalidPackage)
        }
        guard looksData.count <= VideoColorLookPackCore.maxTotalLutBytes else { throw Failure(core: .packTooLarge) }
        let looksSHA = VideoColorLookPackCore.sha256Hex(looksData)
        let refs = lutRefs.values.sorted { $0.sha256 < $1.sha256 }
        let manifest = VideoColorLookPackCore.Manifest(
            schema: VideoColorLookPackCore.schema, createdAt: Date(),
            lookCount: packed.count, looksSHA256: looksSHA, luts: refs,
            packHash: VideoColorLookPackCore.packHash(looksSHA256: looksSHA, luts: refs))
        guard let manifestData = VideoColorLookPackCore.encode(manifest) else {
            throw Failure(core: .invalidPackage)
        }
        try looksData.write(to: packURL.appendingPathComponent("looks.json"), options: .atomic)
        try manifestData.write(to: packURL.appendingPathComponent("manifest.json"), options: .atomic)
        return packURL
    }

    static func preview(packURL: URL) throws -> Preview {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: packURL.path, isDirectory: &isDir), isDir.boolValue,
              !isSymbolicLink(packURL) else {
            throw Failure(core: .invalidPackage)
        }
        guard let manifestData = try? Data(contentsOf: packURL.appendingPathComponent("manifest.json")),
              let manifest = VideoColorLookPackCore.decode(VideoColorLookPackCore.Manifest.self, from: manifestData),
              manifest.schema == VideoColorLookPackCore.schema else {
            throw Failure(core: .invalidPackage)
        }
        guard let looksData = try? Data(contentsOf: packURL.appendingPathComponent("looks.json")) else {
            throw Failure(core: .invalidPackage)
        }
        guard VideoColorLookPackCore.sha256Hex(looksData) == manifest.looksSHA256 else {
            throw Failure(core: .invalidPackage)
        }
        guard manifest.packHash == VideoColorLookPackCore.packHash(looksSHA256: manifest.looksSHA256, luts: manifest.luts) else {
            throw Failure(core: .invalidPackage)
        }
        guard let looks = VideoColorLookPackCore.decode([VideoColorLookPackCore.PackLook].self, from: looksData) else {
            throw Failure(core: .invalidPackage)
        }
        guard looks.count == manifest.lookCount, looks.count <= VideoColorLookPackCore.maxLooks else {
            throw Failure(core: .invalidPackage)
        }
        var lutData: [String: Data] = [:]
        var total = 0
        for ref in manifest.luts {
            guard ref.fileName == "luts/\(ref.sha256).cube",
                  ref.bytes > 0, ref.bytes <= VideoColorLookPackCore.maxLutBytes else {
                throw Failure(core: .invalidPackage)
            }
            let url = packURL.appendingPathComponent(ref.fileName)
            guard let data = try? Data(contentsOf: url), data.count == ref.bytes else {
                throw Failure(core: .invalidPackage)
            }
            guard VideoColorLookPackCore.sha256Hex(data) == ref.sha256 else {
                throw Failure(core: .invalidPackage)
            }
            guard let text = String(data: data, encoding: .utf8),
                  case .success = TimelineCore.ColorLUT.parse(text) else {
                throw Failure(core: .invalidPackage)
            }
            total += data.count
            guard total <= VideoColorLookPackCore.maxTotalLutBytes else { throw Failure(core: .packTooLarge) }
            lutData[ref.sha256] = data
        }
        var names = Set<String>()
        for look in looks {
            guard let valid = VideoColorLookPackCore.validName(look.name), valid == look.name,
                  !names.contains(valid.lowercased()) else {
                throw Failure(core: .duplicateName)
            }
            names.insert(valid.lowercased())
            let grade = look.grade.clamped()
            guard !grade.isNeutral else { throw Failure(core: .invalidGrade) }
            if let sha = look.lutSHA256 {
                guard lutData[sha] != nil else { throw Failure(core: .invalidPackage) }
            }
        }
        return Preview(packURL: packURL, manifest: manifest, looks: looks, lutData: lutData)
    }

    static func apply(preview: Preview, expectedPackHash: String,
                      policy: VideoColorLookPackCore.ConflictPolicy,
                      confirmReplace: Bool, store: VideoEditorStore) throws -> Int {
        guard preview.manifest.packHash == expectedPackHash else { throw Failure(core: .packChanged) }
        if policy == .replace && !confirmReplace { throw Failure(core: .confirmRequired) }
        let existing = store.project.colorLooks ?? []
        let plan: [VideoColorLookPackCore.PlanItem]
        switch VideoColorLookPackCore.makePlan(incoming: preview.looks.map(\.name),
                                                existing: existing.map(\.name), policy: policy) {
        case .failure(let failure): throw Failure(core: failure)
        case .success(let value): plan = value
        }
        let fm = FileManager.default
        let lutDir = StorageRoot.directory.appendingPathComponent("VideoProLUTs", isDirectory: true)
        try fm.createDirectory(at: lutDir, withIntermediateDirectories: true)
        var managedBySHA: [String: URL] = [:]
        for (sha, data) in preview.lutData {
            let dest = lutDir.appendingPathComponent("\(sha.prefix(8))-pack.cube")
            if fm.fileExists(atPath: dest.path) {
                managedBySHA[sha] = dest
                continue
            }
            let temp = fm.temporaryDirectory.appendingPathComponent("lookpack-\(sha.prefix(8)).cube")
            try data.write(to: temp, options: .atomic)
            defer { try? fm.removeItem(at: temp) }
            managedBySHA[sha] = try ColorGrading.importLUT(from: temp)
        }
        var next = existing
        let now = Date()
        for item in plan {
            if item.action == "skip" { continue }
            let packLook = preview.looks[item.incomingIndex]
            var grade = packLook.grade.clamped()
            if let sha = packLook.lutSHA256 {
                grade.lutPath = managedBySHA[sha]?.path ?? ""
            }
            if item.action == "replace",
               let idx = next.firstIndex(where: { $0.name.lowercased() == item.name.lowercased() }) {
                next[idx].grade = grade
                next[idx].updatedAt = now
            } else {
                next.append(TimelineCore.ColorLook(name: item.finalName, grade: grade,
                                                   createdAt: now, updatedAt: now))
            }
        }
        let sanitized = TimelineCore.ColorLookCore.sanitized(next) ?? []
        guard sanitized.count <= VideoColorLookPackCore.maxLooks else { throw Failure(core: .lookLimit) }
        var project = store.project
        project.colorLooks = sanitized
        store.commit(project)
        return plan.filter { $0.action != "skip" }.count
    }
}
