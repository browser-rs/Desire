import Foundation

/// 运营业务台账本地迁移包桥处理器（v0.9.45 P-17）。
///
/// `POST /promotion/business/export {directory}` →
///   `{ok:true, path, bytes, sha256, counts, total}`（或 `{ok:false, code, error:"Error: <code>"}`）
/// `POST /promotion/business/import/preview {path}` →
///   `{ok:true, planID, planHash, createdAt, expiresAt, bytes, sha256, exportedAt, appVersion, counts, newCounts, existingCounts, conflictCounts, warnings}`
/// `POST /promotion/business/import/apply {planID, planHash, confirm:true}` →
///   `{ok:true, added, skippedExisting, totalAdded, totalSkipped, warnings}`
/// 失败统一 `{ok:false, code, error:"Error: <code>"}`；不返回记录正文或密钥。
extension AutomationServer {
    static func promotionBusinessExport(_ body: [String: Any]) -> [String: Any] {
        guard let directory = body["directory"] as? String,
              !directory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return PromotionBusinessPackService.failureJSON(.invalidInput)
        }
        switch PromotionBusinessPackService.export(directory: directory) {
        case .failure(let failure):
            return PromotionBusinessPackService.failureJSON(failure)
        case .success(let receipt):
            return receipt.bridgeJSON
        }
    }

    static func promotionBusinessImportPreview(_ body: [String: Any]) -> [String: Any] {
        guard let path = body["path"] as? String,
              !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return PromotionBusinessPackService.failureJSON(.invalidInput)
        }
        switch PromotionBusinessPackService.previewImport(path: path) {
        case .failure(let failure):
            return PromotionBusinessPackService.failureJSON(failure)
        case .success(let preview):
            return preview.bridgeJSON
        }
    }

    static func promotionBusinessImportApply(_ body: [String: Any]) -> [String: Any] {
        guard let planID = body["planID"] as? String,
              let planHash = body["planHash"] as? String,
              !planID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !planHash.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return PromotionBusinessPackService.failureJSON(.invalidInput)
        }
        let confirm: Bool
        if let rawConfirm = body["confirm"], !(rawConfirm is NSNull) {
            guard let flag = rawConfirm as? Bool else {
                return PromotionBusinessPackService.failureJSON(.invalidInput)
            }
            confirm = flag
        } else {
            confirm = false
        }
        switch PromotionBusinessPackService.applyImport(
            planID: planID, planHash: planHash, confirm: confirm) {
        case .failure(let failure):
            return PromotionBusinessPackService.failureJSON(failure)
        case .success(let receipt):
            return receipt.bridgeJSON
        }
    }

    /// 路由体：由共享 `AutomationServer.route` 在 promotion 路由块或 default 前调用；
    /// 非本项路径返回 nil。
    static func promotionBusinessPackRoute(method: String, path: String,
                                           body: [String: Any]) -> [String: Any]? {
        switch (method, path) {
        case ("POST", "/promotion/business/export"):
            return promotionBusinessExport(body)
        case ("POST", "/promotion/business/import/preview"):
            return promotionBusinessImportPreview(body)
        case ("POST", "/promotion/business/import/apply"):
            return promotionBusinessImportApply(body)
        default:
            return nil
        }
    }
}
