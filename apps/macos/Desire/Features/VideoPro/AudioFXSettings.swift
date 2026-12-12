import Foundation

/// 片段音频处理链（v0.9.19 ⑤-1）：EQ（低架/峰值/高架）+ 压缩器 + 限制器。
/// 全字段带默认值且整体是 Optional——旧工程缺键安全。
/// **手写解码**：合成 Decodable 不会用属性默认值补缺键，桥/旧文件只带部分键
/// （如只有 `compressor`）时必须 decodeIfPresent，否则整份设置解不开。
nonisolated struct AudioFXSettings: Codable, Equatable, Sendable {
    struct EQBand: Codable, Equatable, Sendable {
        enum Kind: String, Codable, Sendable, CaseIterable {
            case lowShelf
            case peak
            case highShelf
        }
        var kind: Kind
        var frequency: Double
        var gainDB: Double
        var q: Double = 1

        init(kind: Kind, frequency: Double, gainDB: Double, q: Double = 1) {
            self.kind = kind
            self.frequency = frequency
            self.gainDB = gainDB
            self.q = q
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            kind = try container.decodeIfPresent(Kind.self, forKey: .kind) ?? .peak
            frequency = try container.decodeIfPresent(Double.self, forKey: .frequency) ?? 1_000
            gainDB = try container.decodeIfPresent(Double.self, forKey: .gainDB) ?? 0
            q = try container.decodeIfPresent(Double.self, forKey: .q) ?? 1
        }
    }

    struct Compressor: Codable, Equatable, Sendable {
        var thresholdDB: Double = -24
        var ratio: Double = 3
        var attackMs: Double = 10
        var releaseMs: Double = 120
        var kneeDB: Double = 6
        var makeupDB: Double = 0

        init(thresholdDB: Double = -24, ratio: Double = 3, attackMs: Double = 10,
             releaseMs: Double = 120, kneeDB: Double = 6, makeupDB: Double = 0) {
            self.thresholdDB = thresholdDB
            self.ratio = ratio
            self.attackMs = attackMs
            self.releaseMs = releaseMs
            self.kneeDB = kneeDB
            self.makeupDB = makeupDB
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            thresholdDB = try container.decodeIfPresent(Double.self, forKey: .thresholdDB) ?? -24
            ratio = try container.decodeIfPresent(Double.self, forKey: .ratio) ?? 3
            attackMs = try container.decodeIfPresent(Double.self, forKey: .attackMs) ?? 10
            releaseMs = try container.decodeIfPresent(Double.self, forKey: .releaseMs) ?? 120
            kneeDB = try container.decodeIfPresent(Double.self, forKey: .kneeDB) ?? 6
            makeupDB = try container.decodeIfPresent(Double.self, forKey: .makeupDB) ?? 0
        }
    }

    /// 预设（UI 与桥共用；`op:"preset"` 直接展开）。
    enum Preset: String, CaseIterable, Codable, Sendable {
        case vocal
        case podcast
        case music
    }

    /// 频段上限（超过截断，渲染耗时可控）。
    static let maxBands = 8

    var eq: [EQBand] = []
    var compressor: Compressor? = nil
    /// 峰值天花板（dBFS）；nil = 不限制。
    var limiterCeilingDB: Double? = nil
    /// 旁路：参数保留但不生效（检查器“启用”反选）。
    var bypassed: Bool = false

    init(eq: [EQBand] = [], compressor: Compressor? = nil,
         limiterCeilingDB: Double? = nil, bypassed: Bool = false) {
        self.eq = eq
        self.compressor = compressor
        self.limiterCeilingDB = limiterCeilingDB
        self.bypassed = bypassed
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        eq = try container.decodeIfPresent([EQBand].self, forKey: .eq) ?? []
        compressor = try container.decodeIfPresent(Compressor.self, forKey: .compressor)
        limiterCeilingDB = try container.decodeIfPresent(Double.self, forKey: .limiterCeilingDB)
        bypassed = try container.decodeIfPresent(Bool.self, forKey: .bypassed) ?? false
    }

    var isActive: Bool {
        !bypassed && (!eq.isEmpty || compressor != nil || limiterCeilingDB != nil)
    }

    /// 参数钳制：越界值不拒绝，落回安全区（桥/UI 都从这里过一遍）。
    func normalized() -> AudioFXSettings {
        var out = self
        out.eq = eq.prefix(Self.maxBands).map { band in
            var next = band
            next.frequency = min(max(band.frequency, 20), 20_000)
            next.gainDB = min(max(band.gainDB, -24), 24)
            next.q = min(max(band.q, 0.1), 10)
            return next
        }
        if var comp = out.compressor {
            comp.thresholdDB = min(max(comp.thresholdDB, -60), 0)
            comp.ratio = min(max(comp.ratio, 1), 20)
            comp.attackMs = min(max(comp.attackMs, 0.1), 200)
            comp.releaseMs = min(max(comp.releaseMs, 1), 2_000)
            comp.kneeDB = min(max(comp.kneeDB, 0), 24)
            comp.makeupDB = min(max(comp.makeupDB, 0), 24)
            out.compressor = comp
        }
        if let ceiling = out.limiterCeilingDB {
            out.limiterCeilingDB = min(max(ceiling, -60), 0)
        }
        return out
    }

    static func preset(_ preset: Preset) -> AudioFXSettings {
        switch preset {
        case .vocal:
            return AudioFXSettings(
                eq: [EQBand(kind: .lowShelf, frequency: 100, gainDB: -6),
                     EQBand(kind: .peak, frequency: 3_000, gainDB: 3, q: 1.2),
                     EQBand(kind: .highShelf, frequency: 9_000, gainDB: -2)],
                compressor: Compressor(thresholdDB: -20, ratio: 3, attackMs: 8,
                                       releaseMs: 150, kneeDB: 6, makeupDB: 3),
                limiterCeilingDB: -1)
        case .podcast:
            return AudioFXSettings(
                eq: [EQBand(kind: .lowShelf, frequency: 120, gainDB: -8),
                     EQBand(kind: .peak, frequency: 400, gainDB: -2, q: 0.9),
                     EQBand(kind: .peak, frequency: 2_500, gainDB: 3, q: 1)],
                compressor: Compressor(thresholdDB: -24, ratio: 4, attackMs: 5,
                                       releaseMs: 120, kneeDB: 4, makeupDB: 4),
                limiterCeilingDB: -1)
        case .music:
            return AudioFXSettings(
                eq: [EQBand(kind: .lowShelf, frequency: 100, gainDB: 2),
                     EQBand(kind: .highShelf, frequency: 10_000, gainDB: 1)],
                compressor: Compressor(thresholdDB: -18, ratio: 2, attackMs: 20,
                                       releaseMs: 200, kneeDB: 8, makeupDB: 1),
                limiterCeilingDB: -1)
        }
    }
}
