import Foundation

/// QuickTime `tmcd` 时间码样本解析（v0.9.14 ⑤-1，Foundation-only）。
///
/// 样本头（大端）：frameNumber(4) + flags(4) + timeScale(4) +
/// frameDuration(4) + numberOfFrames(1) + reserved(1)。只读起始时间码，
/// 不处理 drop-frame 的显示格式（对齐只用秒数，drop-frame 不影响帧计数）。
nonisolated enum MulticamTimecodeCore {
    struct Info: Equatable, Sendable {
        var frameNumber: UInt32
        var timeScale: UInt32
        var frameDuration: UInt32
        var numberOfFrames: UInt8
        var dropFrame: Bool

        var seconds: Double {
            guard timeScale > 0 else { return 0 }
            return Double(frameNumber) * Double(frameDuration) / Double(timeScale)
        }
    }

    static func parse(sample data: Data) -> Info? {
        guard data.count >= 18 else { return nil }
        let bytes = [UInt8](data.prefix(18))
        func u32(_ offset: Int) -> UInt32 {
            (UInt32(bytes[offset]) << 24) | (UInt32(bytes[offset + 1]) << 16)
                | (UInt32(bytes[offset + 2]) << 8) | UInt32(bytes[offset + 3])
        }
        let frameNumber = u32(0)
        let flags = u32(4)
        let timeScale = u32(8)
        let frameDuration = u32(12)
        guard timeScale > 0, frameDuration > 0 else { return nil }
        return Info(frameNumber: frameNumber, timeScale: timeScale,
                    frameDuration: frameDuration,
                    numberOfFrames: bytes[16], dropFrame: flags & 1 != 0)
    }

    /// `sourceTime = timeline + offset` 语义：候选起始时间码晚于参考 → 正偏移。
    static func offset(reference: Info, candidate: Info) -> Double {
        candidate.seconds - reference.seconds
    }
}
