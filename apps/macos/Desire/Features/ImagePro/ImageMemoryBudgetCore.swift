import Foundation

/// 大图内存预算区间与假设说明（v0.9.35 I-04，Foundation-only 进 harness）。
/// 只做估算/解释，不改变 100MP/250MP 护栏，不解码像素、不自动降采样。
nonisolated enum ImageMemoryBudgetCore {
    enum Confidence: String, Codable {
        case low
        case medium
    }

    struct BudgetError: Error, Equatable {
        let code: String
        let message: String

        static let invalidDimensions = BudgetError(code: "invalid-dimensions",
            message: String(localized: "Image dimensions are invalid."))
        static let bitsUnknown = BudgetError(code: "bits-unknown",
            message: String(localized: "Bit depth must be 8 or 16."))
    }

    struct Input: Equatable {
        var width: Int
        var height: Int
        var layers: Int
        /// nil = unknown (assume 8-bit and lower confidence); 8/16 otherwise.
        var bitsPerComponent: Int?
        var masks: Int
        var hasSelection: Bool
        var historySteps: Int?
        var exportBuffer: Bool

        init(width: Int, height: Int, layers: Int = 1, bitsPerComponent: Int? = 8,
             masks: Int = 0, hasSelection: Bool = false,
             historySteps: Int? = nil, exportBuffer: Bool = true) {
            self.width = width
            self.height = height
            self.layers = layers
            self.bitsPerComponent = bitsPerComponent
            self.masks = masks
            self.hasSelection = hasSelection
            self.historySteps = historySteps
            self.exportBuffer = exportBuffer
        }
    }

    struct Budget: Equatable {
        var pixelCount: Int
        var bytesPerPixel: Int
        var layerBytes: Int
        var maskBytes: Int
        var selectionScratchBytes: Int
        var compositeScratchBytes: Int
        var exportScratchBytes: Int
        var historyEstimateBytes: Int
        var minBytes: Int
        var expectedBytes: Int
        var maxBytes: Int
        var assumptions: [String]
        var confidence: Confidence

        var megapixels: Double { Double(pixelCount) / 1_000_000 }

        var megapixelsText: String {
            String(format: "%.1f", megapixels)
        }

        static func gigabytesText(_ bytes: Int) -> String {
            let gb = Double(bytes) / 1_000_000_000
            return gb < 0.1 ? "< 0.1" : String(format: "%.1f", gb)
        }

        var minGigabytesText: String { Self.gigabytesText(minBytes) }
        var expectedGigabytesText: String { Self.gigabytesText(expectedBytes) }
        var maxGigabytesText: String { Self.gigabytesText(maxBytes) }

        var rangeText: String {
            if minBytes == maxBytes { return "~\(expectedGigabytesText) GB" }
            return "\(minGigabytesText)–\(maxGigabytesText) GB"
        }

        var bridgeJSON: [String: Any] {
            [
                "pixelCount": pixelCount,
                "megapixels": megapixels,
                "megapixelsText": megapixelsText,
                "bytesPerPixel": bytesPerPixel,
                "layerBytes": layerBytes,
                "maskBytes": maskBytes,
                "selectionScratchBytes": selectionScratchBytes,
                "compositeScratchBytes": compositeScratchBytes,
                "exportScratchBytes": exportScratchBytes,
                "historyEstimateBytes": historyEstimateBytes,
                "minBytes": minBytes,
                "expectedBytes": expectedBytes,
                "maxBytes": maxBytes,
                "minGigabytesText": minGigabytesText,
                "expectedGigabytesText": expectedGigabytesText,
                "maxGigabytesText": maxGigabytesText,
                "rangeText": rangeText,
                "assumptions": assumptions,
                "confidence": confidence.rawValue,
            ]
        }
    }

    static func defaultHistorySteps(pixels: Int) -> Int {
        if pixels > 64_000_000 { return 2 }
        if pixels > 16_000_000 { return 10 }
        return 40
    }

    static func budget(_ input: Input) -> Result<Budget, BudgetError> {
        guard input.width > 0, input.height > 0 else { return .failure(.invalidDimensions) }
        let (pixels, overflow) = input.width.multipliedReportingOverflow(by: input.height)
        guard !overflow, pixels > 0 else { return .failure(.invalidDimensions) }
        let bits: Int
        var assumptions: [String] = []
        var confidence: Confidence = .medium
        if let rawBits = input.bitsPerComponent {
            guard rawBits == 8 || rawBits == 16 else { return .failure(.bitsUnknown) }
            bits = rawBits
        } else {
            bits = 8
            confidence = .low
            assumptions.append(String(localized: "Bit depth unknown — assumed 8-bit."))
        }
        let bytesPerPixel = bits == 16 ? 8 : 4
        let layers = max(1, input.layers)
        let masks = max(0, input.masks)
        let history = input.historySteps.map { max(0, $0) }
            ?? defaultHistorySteps(pixels: pixels)

        func safeMul(_ value: Int, _ factor: Int) -> Int {
            let (result, overflow) = value.multipliedReportingOverflow(by: factor)
            return overflow ? Int.max : result
        }
        func safeAdd(_ values: [Int]) -> Int {
            var total = 0
            for value in values {
                let (sum, overflow) = total.addingReportingOverflow(value)
                total = overflow ? Int.max : sum
            }
            return total
        }

        let layerBytes = safeMul(safeMul(pixels, bytesPerPixel), layers)
        let maskBytes = safeMul(pixels, masks)
        let selectionScratch = input.hasSelection ? pixels : 0
        let composite = safeMul(pixels, bytesPerPixel)
        let export = input.exportBuffer ? safeMul(pixels, bytesPerPixel) : 0
        let historyEstimate = safeMul(layerBytes, history)
        let baseMin = safeAdd([layerBytes, maskBytes, composite, selectionScratch])
        let minBytes = baseMin
        let expectedHistory = safeMul(layerBytes, min(2, history))
        let expectedBytes = safeAdd([baseMin, export, expectedHistory])
        let maxBytes = safeAdd([baseMin, export, historyEstimate])

        assumptions.append(String(localized: "\(bits)-bit RGBA working format (\(bytesPerPixel) bytes/pixel)."))
        assumptions.append(String(localized: "\(layers) layer bitmap(s); \(masks) mask(s)."))
        assumptions.append(String(localized: "Up to \(history) undo snapshot(s) estimated by full layer size."))
        assumptions.append(input.exportBuffer
            ? String(localized: "One display composite and one export buffer.")
            : String(localized: "One display composite."))
        if input.hasSelection {
            assumptions.append(String(localized: "Selection scratch cache included."))
        }
        return .success(Budget(
            pixelCount: pixels, bytesPerPixel: bytesPerPixel,
            layerBytes: layerBytes, maskBytes: maskBytes,
            selectionScratchBytes: selectionScratch,
            compositeScratchBytes: composite, exportScratchBytes: export,
            historyEstimateBytes: historyEstimate,
            minBytes: minBytes, expectedBytes: expectedBytes, maxBytes: maxBytes,
            assumptions: assumptions, confidence: confidence))
    }
}
