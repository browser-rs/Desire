import Combine
import Foundation

/// 自定义图像模板本地库（v0.9.43 I-14）：DiskStore key `image.documentTemplates`。
///
/// 只存模板规格（≤50、层 ≤12、无位图/路径）；坏文件回退空列表并给出
/// `loadWarning`，不阻断编辑器。删除/替换只改模板库，不触碰当前文档/工程。
@MainActor
final class ImageTemplateStore: ObservableObject {
    static let shared = ImageTemplateStore()
    static let storeKey = "image.documentTemplates"

    @Published private(set) var templates: [ImageTemplateCore.Template] = [] {
        didSet {
            guard !isLoading else { return }
            DiskStore.save(templates, key: Self.storeKey)
        }
    }
    @Published private(set) var loadWarning: String?
    private var isLoading = true

    private init() {
        load()
        isLoading = false
    }

    var all: [ImageTemplateCore.Template] { templates }

    func template(id: UUID) -> ImageTemplateCore.Template? {
        templates.first { $0.id == id }
    }

    private static func nameKey(_ name: String) -> String {
        ImageTemplateCore.normalizedName(name).lowercased()
    }

    private func load() {
        let fm = FileManager.default
        let url = DiskStore.directory.appendingPathComponent("\(Self.storeKey).json")
        let fileExists = fm.fileExists(atPath: url.path)
        guard let raw = DiskStore.load([ImageTemplateCore.Template].self, key: Self.storeKey) else {
            templates = []
            if fileExists {
                loadWarning = String(localized: "Templates could not be read and were reset.")
            }
            return
        }
        var valid = raw.count <= ImageTemplateCore.maxTemplates
        if valid {
            for item in raw where ImageTemplateCore.validate(item) != nil {
                valid = false
                break
            }
        }
        let normalized = raw.map { ImageTemplateCore.normalize($0) }
        var seen = Set<String>()
        if valid {
            for item in normalized {
                guard ImageTemplateCore.validate(item) == nil else {
                    valid = false
                    break
                }
                let key = Self.nameKey(item.name)
                guard !key.isEmpty, seen.insert(key).inserted else {
                    valid = false
                    break
                }
            }
        }
        if valid {
            templates = normalized
        } else {
            templates = []
            loadWarning = String(localized: "Templates could not be read and were reset.")
        }
    }

    @discardableResult
    func add(_ template: ImageTemplateCore.Template)
        -> Result<ImageTemplateCore.Template, ImageTemplateCore.Failure> {
        if let failure = ImageTemplateCore.validate(template) {
            return .failure(failure)
        }
        let normalized = ImageTemplateCore.normalize(template)
        guard templates.count < ImageTemplateCore.maxTemplates else {
            return .failure(.tooManyTemplates)
        }
        guard !templates.contains(where: { $0.id == normalized.id }) else {
            return .failure(.invalidInput)
        }
        let key = Self.nameKey(normalized.name)
        guard !key.isEmpty,
              !templates.contains(where: { Self.nameKey($0.name) == key }) else {
            return .failure(.invalidName)
        }
        templates.append(normalized)
        loadWarning = nil
        return .success(normalized)
    }

    @discardableResult
    func update(_ template: ImageTemplateCore.Template)
        -> Result<ImageTemplateCore.Template, ImageTemplateCore.Failure> {
        if let failure = ImageTemplateCore.validate(template) {
            return .failure(failure)
        }
        guard let index = templates.firstIndex(where: { $0.id == template.id }) else {
            return .failure(.invalidInput)
        }
        var normalized = ImageTemplateCore.normalize(template)
        normalized.id = templates[index].id
        normalized.createdAt = templates[index].createdAt
        let key = Self.nameKey(normalized.name)
        guard !key.isEmpty,
              !templates.enumerated().contains(where: { offset, item in
                  offset != index && Self.nameKey(item.name) == key
              }) else {
            return .failure(.invalidName)
        }
        templates[index] = normalized
        loadWarning = nil
        return .success(normalized)
    }

    @discardableResult
    func delete(id: UUID) -> Bool {
        guard let index = templates.firstIndex(where: { $0.id == id }) else { return false }
        templates.remove(at: index)
        return true
    }

    /// 导入/替换后一次性赋值（一次持久化）；写入前全量校验，失败零写。
    @discardableResult
    func applyImported(_ next: [ImageTemplateCore.Template])
        -> Result<Void, ImageTemplateCore.Failure> {
        guard next.count <= ImageTemplateCore.maxTemplates else {
            return .failure(.tooManyTemplates)
        }
        var normalized: [ImageTemplateCore.Template] = []
        var seenNames = Set<String>()
        var seenIDs = Set<UUID>()
        for item in next {
            if let failure = ImageTemplateCore.validate(item) {
                return .failure(failure)
            }
            let value = ImageTemplateCore.normalize(item)
            if let failure = ImageTemplateCore.validate(value) {
                return .failure(failure)
            }
            let key = Self.nameKey(value.name)
            guard !key.isEmpty, seenNames.insert(key).inserted,
                  seenIDs.insert(value.id).inserted else {
                return .failure(.invalidName)
            }
            normalized.append(value)
        }
        if normalized != templates {
            templates = normalized
        }
        loadWarning = nil
        return .success(())
    }
}
