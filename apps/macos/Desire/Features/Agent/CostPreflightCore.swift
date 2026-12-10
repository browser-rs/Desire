import Foundation

/// 发送前的成本预演（v0.9.10 ②-1，Foundation-only 进 harness）。
///
/// 口径有意保守：
/// - 有上一次请求的分层字符账时用它作基线（含 system/history/schema），
///   加上当前草稿；没有时用 history+schema+固定 system 粗估，并标 `rough`。
/// - token 用 `TokenCalibration` 的实测 chars/token（样本 ≥3），否则默认 2.5。
/// - 只估**输入**；输出 token、缓存折扣、工具结果都不预测。
/// - 没有单价时返回 token 估算、`inputUSD = nil`——不显示 $0，避免读成免费。
nonisolated enum CostPreflightCore {
    struct Estimate: Equatable, Sendable {
        var chars: Int
        var promptTokens: Int
        var ratio: Double
        var inputUSD: Double?
        /// measured = 有上一请求分层账；rough = 首轮/无分层账。
        var basis: String

        var dictionary: [String: Any] {
            ["chars": chars, "promptTokens": promptTokens, "ratio": ratio,
             "inputUSD": inputUSD ?? NSNull(), "basis": basis]
        }
    }

    /// 首轮没有分层账时的 system/工具索引粗估（字符）。只用于标 `rough`。
    static let roughSystemChars = 24_000

    static func estimate(draftChars: Int,
                         lastRequestChars: Int?,
                         historyChars: Int,
                         toolSchemaChars: Int,
                         calibration: TokenCalibration.Entry?,
                         price: ModelPrice?) -> Estimate? {
        guard draftChars > 0 else { return nil }
        let baseline: Int
        let basis: String
        if let lastRequestChars, lastRequestChars > 0 {
            baseline = max(lastRequestChars, historyChars + toolSchemaChars)
            basis = "measured"
        } else {
            baseline = max(0, historyChars) + max(0, toolSchemaChars) + roughSystemChars
            basis = "rough"
        }
        let chars = max(draftChars, baseline + draftChars)
        let ratio: Double
        if let calibration, calibration.samples >= TokenCalibration.minSamples,
           calibration.ratio > 0 {
            ratio = min(TokenCalibration.ratioUpper,
                        max(TokenCalibration.ratioLower, calibration.ratio))
        } else {
            ratio = TokenCalibration.defaultRatio
        }
        let tokens = max(1, Int((Double(chars) / ratio).rounded(.up)))
        let usd = price.flatMap { value -> Double? in
            guard value.inputPerMTok > 0 else { return nil }
            return Double(tokens) / 1_000_000 * value.inputPerMTok
        }
        return Estimate(chars: chars, promptTokens: tokens, ratio: ratio,
                        inputUSD: usd, basis: basis)
    }
}
