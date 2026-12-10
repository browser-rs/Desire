import Foundation

/// checkout profile 的字段级契约（v0.9.11 ③-1）：缺三件套只告警，不阻止
/// 旧适配包保存/运行；执行时按“金额未声明”处理。
nonisolated enum DPPCheckoutContract {
    static let requiredFields = ["merchant", "total", "currency"]

    static func warnings(for proto: DesireProtocol) -> [String] {
        guard (proto.profile ?? "").lowercased() == "checkout" else { return [] }
        guard let view = proto.views["orderSummary"] else {
            return ["checkout profile requires an orderSummary view with merchant/total/currency"]
        }
        let missing = requiredFields.filter { view.fields[$0] == nil }
        if !missing.isEmpty {
            return ["checkout orderSummary missing field(s): \(missing.joined(separator: ", "))"]
        }
        var out: [String] = []
        if view.fields["total"]?.type?.lowercased() != "price" {
            out.append("checkout orderSummary.total should use type \"price\" so the host can parse it")
        }
        return out
    }
}
