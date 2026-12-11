import Foundation

/// PSD 调整层的 8BIM 编解码子集（v0.9.16 ⑥-1，Foundation-only）。
///
/// 只覆盖曲线/色阶/色相饱和度/亮度对比度四种；写出端按公开 8BIM 键写最小
/// 结构，读取端只认自己写的版本。Photoshop 兼容以真机往返为最终验收，
/// 解析失败时调用方保持拍平，不阻断导出。
nonisolated enum PSDAdjustmentCore {
    enum Kind: String, CaseIterable, Codable, Sendable {
        case curves
        case levels
        case hueSaturation
        case brightnessContrast

        var key: String {
            switch self {
            case .curves: "curv"
            case .levels: "levl"
            case .hueSaturation: "hue2"
            case .brightnessContrast: "brit"
            }
        }

        static func fromKey(_ key: String) -> Kind? {
            switch key {
            case "curv": .curves
            case "levl": .levels
            case "hue2": .hueSaturation
            case "brit": .brightnessContrast
            default: nil
            }
        }
    }

    struct CurvePoint: Codable, Equatable, Sendable {
        /// 0–255。
        var input: Int
        var output: Int
    }

    struct Levels: Codable, Equatable, Sendable {
        var inputBlack: Int = 0
        var inputWhite: Int = 255
        /// 1.0 = 100（PSD 存 100 表示 1.0）。
        var gamma: Double = 1.0
        var outputBlack: Int = 0
        var outputWhite: Int = 255
    }

    struct HueSaturation: Codable, Equatable, Sendable {
        var hue: Int = 0          // -180...180
        var saturation: Int = 0   // -100...100
        var lightness: Int = 0    // -100...100
        var colorize: Bool = false
    }

    struct BrightnessContrast: Codable, Equatable, Sendable {
        var brightness: Int = 0   // -100...100
        var contrast: Int = 0     // -100...100
    }

    struct Adjustment: Codable, Equatable, Sendable {
        var kind: Kind
        var curve: [CurvePoint]?
        var levels: Levels?
        var hueSaturation: HueSaturation?
        var brightnessContrast: BrightnessContrast?

        static func curves(_ points: [CurvePoint]) -> Adjustment {
            Adjustment(kind: .curves, curve: points, levels: nil,
                       hueSaturation: nil, brightnessContrast: nil)
        }

        static func levels(_ levels: Levels) -> Adjustment {
            Adjustment(kind: .levels, curve: nil, levels: levels,
                       hueSaturation: nil, brightnessContrast: nil)
        }

        static func hueSaturation(_ value: HueSaturation) -> Adjustment {
            Adjustment(kind: .hueSaturation, curve: nil, levels: nil,
                       hueSaturation: value, brightnessContrast: nil)
        }

        static func brightnessContrast(_ value: BrightnessContrast) -> Adjustment {
            Adjustment(kind: .brightnessContrast, curve: nil, levels: nil,
                       hueSaturation: nil, brightnessContrast: value)
        }
    }

    static func encode(_ adjustment: Adjustment) -> Data? {
        switch adjustment.kind {
        case .curves:
            guard let points = adjustment.curve, !points.isEmpty else { return nil }
            var data = Data()
            appendU16(1, to: &data)
            appendU16(UInt16(min(256, points.count)), to: &data)
            for point in points.prefix(256) {
                appendU16(UInt16(clamp(point.input, 0, 255)), to: &data)
                appendU16(UInt16(clamp(point.output, 0, 255)), to: &data)
            }
            return data
        case .levels:
            guard let levels = adjustment.levels else { return nil }
            var data = Data()
            appendU16(1, to: &data)
            appendU16(UInt16(clamp(levels.inputBlack, 0, 255)), to: &data)
            appendU16(UInt16(clamp(levels.inputWhite, 0, 255)), to: &data)
            appendU16(UInt16(clamp(Int((levels.gamma * 100).rounded()), 10, 999)),
                      to: &data)
            appendU16(UInt16(clamp(levels.outputBlack, 0, 255)), to: &data)
            appendU16(UInt16(clamp(levels.outputWhite, 0, 255)), to: &data)
            return data
        case .hueSaturation:
            guard let value = adjustment.hueSaturation else { return nil }
            var data = Data()
            appendU16(1, to: &data)
            appendI16(Int16(clamp(value.hue, -180, 180)), to: &data)
            appendI16(Int16(clamp(value.saturation, -100, 100)), to: &data)
            appendI16(Int16(clamp(value.lightness, -100, 100)), to: &data)
            appendU16(value.colorize ? 1 : 0, to: &data)
            return data
        case .brightnessContrast:
            guard let value = adjustment.brightnessContrast else { return nil }
            var data = Data()
            appendI16(Int16(clamp(value.brightness, -100, 100)), to: &data)
            appendI16(Int16(clamp(value.contrast, -100, 100)), to: &data)
            return data
        }
    }

    static func decode(key: String, data: Data) -> Adjustment? {
        guard let kind = Kind.fromKey(key) else { return nil }
        var reader = Reader(data)
        switch kind {
        case .curves:
            guard reader.u16() == 1, let count = reader.u16(),
                  count > 0, count <= 256 else { return nil }
            var points: [CurvePoint] = []
            for _ in 0..<count {
                guard let input = reader.u16(), let output = reader.u16() else {
                    return nil
                }
                points.append(CurvePoint(input: Int(input), output: Int(output)))
            }
            return .curves(points)
        case .levels:
            guard reader.u16() == 1,
                  let inputBlack = reader.u16(), let inputWhite = reader.u16(),
                  let gamma = reader.u16(), let outputBlack = reader.u16(),
                  let outputWhite = reader.u16() else { return nil }
            return .levels(Levels(inputBlack: Int(inputBlack),
                                  inputWhite: Int(inputWhite),
                                  gamma: Double(gamma) / 100,
                                  outputBlack: Int(outputBlack),
                                  outputWhite: Int(outputWhite)))
        case .hueSaturation:
            guard reader.u16() == 1,
                  let hue = reader.i16(), let saturation = reader.i16(),
                  let lightness = reader.i16(), let colorize = reader.u16() else {
                return nil
            }
            return .hueSaturation(HueSaturation(
                hue: Int(hue), saturation: Int(saturation),
                lightness: Int(lightness), colorize: colorize != 0))
        case .brightnessContrast:
            guard let brightness = reader.i16(), let contrast = reader.i16() else {
                return nil
            }
            return .brightnessContrast(BrightnessContrast(
                brightness: Int(brightness), contrast: Int(contrast)))
        }
    }

    /// 键 + 数据（写入 PSD layer extra 用）。
    static func encodedKeyValue(_ adjustment: Adjustment) -> (key: String, data: Data)? {
        guard let data = encode(adjustment) else { return nil }
        return (adjustment.kind.key, data)
    }

    private static func clamp(_ value: Int, _ low: Int, _ high: Int) -> Int {
        min(high, max(low, value))
    }

    private static func appendU16(_ value: UInt16, to data: inout Data) {
        data.append(UInt8((value >> 8) & 0xff))
        data.append(UInt8(value & 0xff))
    }

    private static func appendI16(_ value: Int16, to data: inout Data) {
        appendU16(UInt16(bitPattern: value), to: &data)
    }

    private struct Reader {
        let bytes: [UInt8]
        var offset = 0

        init(_ data: Data) { bytes = [UInt8](data) }

        mutating func u16() -> UInt16? {
            guard offset + 2 <= bytes.count else { return nil }
            let value = UInt16(bytes[offset]) << 8 | UInt16(bytes[offset + 1])
            offset += 2
            return value
        }

        mutating func i16() -> Int16? {
            u16().map { Int16(bitPattern: $0) }
        }
    }
}
