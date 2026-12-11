import Foundation

/// PSD 智能对象描述符的最小只读解析（v0.9.15 ⑥-1，Foundation-only）。
///
/// 不实现完整 descriptor 语法：只从 `SoLd`/`SoLE` 块里提取可读文件名/路径，
/// 用来把图层标成 linked/missing 并允许 Relink；不写回 PSD。
nonisolated enum PSDLinkCore {
    struct SmartObject: Equatable, Sendable {
        var isLinked: Bool
        var fileName: String?
        var path: String?
    }

    private static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "psd", "psb", "tif", "tiff", "webp", "heic",
    ]

    static func parse(descriptor data: Data) -> SmartObject? {
        let text = String(data: data, encoding: .utf8) ?? ""
        let isLinked = text.contains("SoLd") || text.contains("lnk2") || text.contains("lnkD")
        let isEmbedded = text.contains("SoLE")
        guard isLinked || isEmbedded else { return nil }

        let candidates = asciiStrings(data) + utf16Strings(data)
        let file = candidates.first { candidate in
            let ext = (candidate as NSString).pathExtension.lowercased()
            return imageExtensions.contains(ext) && candidate.count < 512
        }
        let path = file.flatMap { value -> String? in
            // 描述符字符串可能带前置控制字节；从第一个 "/" 起取路径。
            guard let slash = value.firstIndex(of: "/") else { return nil }
            let candidate = String(value[slash...])
            return candidate.isEmpty ? nil : candidate
        }
        return SmartObject(isLinked: isLinked,
                           fileName: file.map { ($0 as NSString).lastPathComponent },
                           path: path)
    }

    /// 连续可打印 ASCII 片段（≥4）。
    static func asciiStrings(_ data: Data) -> [String] {
        var out: [String] = []
        var current: [UInt8] = []
        for byte in data {
            if byte >= 32, byte < 127 {
                current.append(byte)
            } else {
                if current.count >= 4,
                   let text = String(bytes: current, encoding: .utf8) {
                    out.append(text)
                }
                current.removeAll(keepingCapacity: true)
            }
        }
        if current.count >= 4, let text = String(bytes: current, encoding: .utf8) {
            out.append(text)
        }
        return out
    }

    /// UTF-16BE 可打印片段（Photoshop descriptor 字符串常见）。
    static func utf16Strings(_ data: Data) -> [String] {
        let bytes = [UInt8](data)
        guard bytes.count >= 4 else { return [] }
        var out: [String] = []
        var units: [UInt16] = []
        var offset = 0
        while offset + 1 < bytes.count {
            let unit = UInt16(bytes[offset]) << 8 | UInt16(bytes[offset + 1])
            if unit >= 32, unit < 0x7F || unit > 0xA0, unit != 0xFFFF {
                units.append(unit)
            } else {
                if units.count >= 4,
                   let text = String(data: Data(units.flatMap {
                       [UInt8($0 >> 8), UInt8($0 & 0xFF)]
                   }), encoding: .utf16BigEndian) {
                    out.append(text)
                }
                units.removeAll(keepingCapacity: true)
            }
            offset += 2
        }
        if units.count >= 4,
           let text = String(data: Data(units.flatMap {
               [UInt8($0 >> 8), UInt8($0 & 0xFF)]
           }), encoding: .utf16BigEndian) {
            out.append(text)
        }
        return out
    }
}
