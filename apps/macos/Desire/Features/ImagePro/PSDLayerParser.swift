import CoreGraphics
import Foundation

/// **PSD 图层解析（只读子集，v0.8.88 批 3 件 9 spike）**
///
/// 支持：8/16 位 RGB、raw/RLE/ZIP 通道、像素层、组（lsct 分节）、Unicode 名
/// （luni）、图层蒙版（channel -2）。调整层/智能对象/文字层/图层效果**不承诺**
/// ——无像素数据的层跳过并记 warning。解析失败返回 nil，调用方回退 ImageIO
/// 合成图。只用 Foundation + CoreGraphics（进 tests/run.sh）。
nonisolated enum PSDLayerParser {

    struct Layer {
        var name: String
        var rect: CGRect
        var opacity: Double
        var blendKey: String
        /// v0.9.15 ⑥-1：1 = 剪贴到下方图层（写回时保留）。
        var clipping: UInt8 = 0
        var visible: Bool
        var bitmap: CGImage?
        var mask: CGImage?
        var isGroupStart = false
        var isGroupEnd = false
        var groupOpen = false
        /// v0.9.15 ⑥-1：SoLd/SoLE 的最小元数据（不保证路径完整）。
        var smartObject: PSDLinkCore.SmartObject? = nil
        var adjustment: PSDAdjustmentCore.Adjustment? = nil
    }

    struct Result {
        var width: Int
        var height: Int
        var depth: Int
        var layers: [Layer]
        var warnings: [String]
    }

    // MARK: - 入口

    static func parse(data: Data) -> Result? {
        var reader = Reader([UInt8](data))
        guard reader.take(4) == [0x38, 0x42, 0x50, 0x53],   // 8BPS
              reader.u16() == 1,
              reader.skip(6),
              let channelCount = reader.u16(),
              let height = reader.u32(),
              let width = reader.u32(),
              let depth = reader.u16(),
              let colorMode = reader.u16(),
              colorMode == 3, channelCount >= 3, channelCount <= 4,
              depth == 8 || depth == 16,
              width > 0, height > 0,
              width <= 30000, height <= 30000,
              let colorLength = reader.u32(), reader.skip(Int(colorLength)),
              let resourcesLength = reader.u32(), reader.skip(Int(resourcesLength)),
              let layerMaskLength = reader.u32(),
              let layerMask = reader.take(Int(layerMaskLength)) else {
            return nil
        }
        var warnings: [String] = []
        // 全局图层蒙版信息（4 字节长度 + 数据）：Photoshop 写手可能放 0 或 4 字节 0。
        if let maskInfoLength = reader.u32() {
            if maskInfoLength > 0, reader.skip(Int(maskInfoLength)) == false { return nil }
        }
        let parsed = parseLayerInfo(layerMask, depth: Int(depth), warnings: &warnings)
        return Result(width: Int(width), height: Int(height), depth: Int(depth),
                      layers: parsed ?? [], warnings: warnings)
    }

    // MARK: - 图层记录

    private struct ChannelInfo { var id: Int; var length: Int }

    private final class Record {
        var name = ""
        var unicodeName: String?
        var rect = CGRect.zero
        var channels: [ChannelInfo] = []
        var opacity = 1.0
        var blendKey = "norm"
        /// v0.9.15 ⑥-1：Clipping 字节（1 = 剪贴到下方图层）。
        var clipping: UInt8 = 0
        var visible = true
        var maskRect: CGRect?
        var isGroupStart = false
        var isGroupEnd = false
        var groupOpen = false
        var pixels: [Int: [UInt8]] = [:]
        var smartObject: PSDLinkCore.SmartObject? = nil
        var adjustment: PSDAdjustmentCore.Adjustment? = nil
    }

    private static func parseLayerInfo(_ bytes: [UInt8], depth: Int,
                                       warnings: inout [String]) -> [Layer]? {
        var r = Reader(bytes)
        guard let rawCount = r.u16() else {
            warnings.append("no layer info")
            return []
        }
        let count = abs(Int(Int16(bitPattern: rawCount)))
        guard count > 0, count <= 2000 else { return nil }
        var records: [Record] = []
        for _ in 0..<count {
            let record = Record()
            guard let top = r.i32(), let left = r.i32(),
                  let bottom = r.i32(), let right = r.i32(),
                  let channelCount = r.u16() else {
                return nil
            }
            record.rect = CGRect(x: CGFloat(left), y: CGFloat(top),
                                 width: CGFloat(right - left),
                                 height: CGFloat(bottom - top))
            for _ in 0..<channelCount {
                guard let id = r.u16(), let length = r.u32() else {
                    return nil
                }
                record.channels.append(
                    ChannelInfo(id: Int(Int16(bitPattern: id)), length: Int(length)))
            }
            guard r.take(4) != nil, let blend = r.take(4),
                  let opacity = r.u8(), let clipping = r.u8(),
                  let flags = r.u8(), r.skip(1),
                  let extraLength = r.u32() else {
                return nil
            }
            record.blendKey = (String(data: Data(blend), encoding: .ascii) ?? "norm")
                .trimmingCharacters(in: .whitespaces)
            record.clipping = clipping
            record.opacity = Double(opacity) / 255
            record.visible = (flags & 0x02) != 0
            let extraEnd = r.offset + Int(extraLength)
            guard extraEnd <= bytes.count else {
                return nil
            }
            // 蒙版数据
            guard let maskLength = r.u32() else {
                return nil
            }
            if maskLength > 0 {
                guard let mt = r.i32(), let ml = r.i32(),
                      let mb = r.i32(), let mr = r.i32(),
                      r.skip(Int(maskLength) - 16) else { return nil }
                record.maskRect = CGRect(x: CGFloat(ml), y: CGFloat(mt),
                                         width: CGFloat(mr - ml),
                                         height: CGFloat(mb - mt))
            }
            // 混合范围
            guard let blendLength = r.u32(), r.skip(Int(blendLength)) else {
                return nil
            }
            // Pascal 名（补齐到 4）
            if r.offset < extraEnd {
                let nameLength = Int(bytes[r.offset]); r.offset += 1
                let nameBytes = r.take(nameLength) ?? []
                record.name = String(data: Data(nameBytes), encoding: .utf8) ?? ""
                let padded = (4 - (nameLength + 1) % 4) % 4
                guard r.skip(padded) else { return nil }
            }
            // 附加层信息
            while r.offset + 12 <= extraEnd {
                guard let sig = r.take(4),
                      ["8BIM", "8B64"].contains(String(data: Data(sig), encoding: .ascii) ?? ""),
                      let keyBytes = r.take(4), let length = r.u32() else {
                    break
                }
                let key = String(data: Data(keyBytes), encoding: .ascii) ?? ""
                let dataStart = r.offset
                if key == "luni", let count = r.u32() {
                    var units: [UInt16] = []
                    for _ in 0..<Int(count) { if let unit = r.u16() { units.append(unit) } }
                    record.unicodeName = String(decoding: units, as: UTF16.self)
                } else if key == "lsct" {
                    _ = r.u32()
                    if let type = r.u32() {
                        switch type {
                        case 1, 2:
                            record.isGroupStart = true
                            record.groupOpen = type == 1
                        case 3: record.isGroupEnd = true
                        default: break
                        }
                    }
                } else if key == "SoLd" || key == "SoLE" {
                    if let payload = r.take(Int(length)) {
                        record.smartObject = PSDLinkCore.parse(descriptor: Data(payload))
                    }
                } else if PSDAdjustmentCore.Kind.fromKey(key) != nil {
                    if let payload = r.take(Int(length)) {
                        record.adjustment = PSDAdjustmentCore.decode(
                            key: key, data: Data(payload))
                    }
                }
                // 块长度已含对齐（Photoshop/生成器都按 4 对齐），不再二次补齐。
                r.offset = dataStart + Int(length)
            }
            r.offset = extraEnd
            records.append(record)
        }
        // 通道图像数据
        for record in records {
            let width = Int(record.rect.width.rounded())
            let height = Int(record.rect.height.rounded())
            for channel in record.channels {
                guard let compression = r.u16(),
                      let channelData = r.take(max(0, channel.length - 2)) else { return nil }
                guard width > 0, height > 0 else { continue }
                let bytesPerSample = depth / 8
                let rowBytes = width * bytesPerSample
                let expected = rowBytes * height
                var samples: [UInt8]
                switch compression {
                case 0:
                    samples = channelData
                case 1:
                    var inner = 0
                    func takeInner(_ count: Int) -> [UInt8]? {
                        guard inner + count <= channelData.count else { return nil }
                        defer { inner += count }
                        return Array(channelData[inner..<inner + count])
                    }
                    var counts: [Int] = []
                    for _ in 0..<height {
                        guard let pair = takeInner(2) else { return nil }
                        counts.append(Int(pair[0]) << 8 | Int(pair[1]))
                    }
                    var decoded: [UInt8] = []
                    for rowCount in counts {
                        guard let row = takeInner(rowCount),
                              let unpacked = PSDPackBits.decode(row, expected: rowBytes) else {
                            return nil
                        }
                        decoded.append(contentsOf: unpacked)
                    }
                    samples = decoded
                case 2, 3:
                    var raw = Data(channelData)
                    if compression == 3, bytesPerSample > 1 {
                        var array = [UInt8](raw)
                        for index in bytesPerSample..<array.count {
                            array[index] = array[index] &+ array[index - bytesPerSample]
                        }
                        raw = Data(array)
                    }
                    guard let inflated = try? (raw as NSData).decompressed(using: .zlib) as Data else {
                        return nil
                    }
                    samples = [UInt8](inflated)
                default:
                    return nil
                }
                guard samples.count >= expected else { return nil }
                record.pixels[channel.id] = samples
            }
        }
        // 组装图层
        var layers: [Layer] = []
        for record in records {
            let name = record.unicodeName ?? record.name
            if record.isGroupEnd {
                layers.append(Layer(name: name, rect: record.rect,
                                    opacity: record.opacity, blendKey: record.blendKey,
                                    clipping: record.clipping,
                                    visible: record.visible, bitmap: nil, mask: nil,
                                    isGroupStart: false, isGroupEnd: true))
                continue
            }
            if record.isGroupStart {
                layers.append(Layer(name: name, rect: record.rect,
                                    opacity: record.opacity, blendKey: record.blendKey,
                                    clipping: record.clipping,
                                    visible: record.visible, bitmap: nil, mask: nil,
                                    isGroupStart: true, isGroupEnd: false,
                                    groupOpen: record.groupOpen))
                continue
            }
            let width = Int(record.rect.width.rounded())
            let height = Int(record.rect.height.rounded())
            if record.pixels[0] == nil, let adjustment = record.adjustment {
                layers.append(Layer(name: name, rect: record.rect,
                                    opacity: record.opacity, blendKey: record.blendKey,
                                    clipping: record.clipping,
                                    visible: record.visible, bitmap: nil, mask: nil,
                                    adjustment: adjustment))
                continue
            }
            guard width > 0, height > 0,
                  let red = record.pixels[0], let green = record.pixels[1],
                  let blue = record.pixels[2] else {
                warnings.append("skipped \(name.isEmpty ? "layer" : name): no pixel data")
                continue
            }
            let alpha = record.pixels[-1]
            guard let bitmap = makeBitmap(red: red, green: green, blue: blue,
                                          alpha: alpha, width: width, height: height,
                                          depth: depth) else {
                warnings.append("skipped \(name): unsupported pixel format")
                continue
            }
            var mask: CGImage?
            if let maskRect = record.maskRect, let maskPixels = record.pixels[-2] {
                mask = makeMask(maskPixels, maskRect: maskRect,
                                layerRect: record.rect, depth: depth)
            }
            layers.append(Layer(name: name, rect: record.rect,
                                opacity: record.opacity, blendKey: record.blendKey,
                                clipping: record.clipping,
                                visible: record.visible, bitmap: bitmap, mask: mask,
                                smartObject: record.smartObject))
        }
        return layers
    }

    /// PSD blend key → 编辑器混合模式（不认识的按 normal）。
    static func blend(for key: String) -> ImageEditorBlend {
        switch key.trimmingCharacters(in: .whitespaces).lowercased() {
        case "mul": return .multiply
        case "scrn": return .screen
        case "dark": return .darken
        case "lite": return .lighten
        case "ovr": return .overlay
        // key 已经 lowercased()：这里必须用小写，否则六个混合模式
        // （soft/hard/vivid/linear/pin light、hard mix）永远回读为 normal。
        case "slit": return .softLight
        case "hlit": return .hardLight
        case "vlit": return .vividLight
        case "llit": return .linearLight
        case "plit": return .pinLight
        case "hmix": return .hardMix
        case "dif": return .difference
        case "smud": return .exclusion
        case "hue": return .hue
        case "sat": return .saturation
        case "colr": return .color
        case "lum": return .luminosity
        case "lbrn": return .linearBurn
        case "lddg", "add": return .add
        case "sub", "fsub": return .subtract
        case "div", "idiv", "fdiv": return .divide
        case "dmg": return .colorDodge
        default: return .normal
        }
    }

    // MARK: - 像素

    private static func makeBitmap(red: [UInt8], green: [UInt8], blue: [UInt8],
                                   alpha: [UInt8]?, width: Int, height: Int,
                                   depth: Int) -> CGImage? {
        let count = width * height
        if depth == 8 {
            var rgba = [UInt8](repeating: 255, count: count * 4)
            for index in 0..<count {
                let a = alpha.map { Int($0[index]) } ?? 255
                rgba[index * 4] = UInt8(Int(red[index]) * a / 255)
                rgba[index * 4 + 1] = UInt8(Int(green[index]) * a / 255)
                rgba[index * 4 + 2] = UInt8(Int(blue[index]) * a / 255)
                rgba[index * 4 + 3] = UInt8(a)
            }
            return makeImage(bytes: rgba, width: width, height: height,
                             bitsPerComponent: 8, bitsPerPixel: 32,
                             bytesPerRow: width * 4)
        }
        var rgba = [UInt16](repeating: 65535, count: count * 4)
        func sample(_ channel: [UInt8], _ index: Int) -> Int {
            let offset = index * 2
            return Int(channel[offset]) << 8 | Int(channel[offset + 1])
        }
        for index in 0..<count {
            let a = alpha.map { sample($0, index) } ?? 65535
            rgba[index * 4] = UInt16(sample(red, index) * a / 65535)
            rgba[index * 4 + 1] = UInt16(sample(green, index) * a / 65535)
            rgba[index * 4 + 2] = UInt16(sample(blue, index) * a / 65535)
            rgba[index * 4 + 3] = UInt16(a)
        }
        var bytes = [UInt8](repeating: 0, count: count * 8)
        for index in 0..<(count * 4) {
            bytes[index * 2] = UInt8(rgba[index] >> 8)
            bytes[index * 2 + 1] = UInt8(rgba[index] & 0xFF)
        }
        return makeImage(bytes: bytes, width: width, height: height,
                         bitsPerComponent: 16, bitsPerPixel: 64,
                         bytesPerRow: width * 8)
    }

    private static func makeMask(_ pixels: [UInt8], maskRect: CGRect,
                                 layerRect: CGRect, depth: Int) -> CGImage? {
        let layerW = Int(layerRect.width.rounded())
        let layerH = Int(layerRect.height.rounded())
        let maskW = Int(maskRect.width.rounded())
        let maskH = Int(maskRect.height.rounded())
        guard layerW > 0, layerH > 0, maskW > 0, maskH > 0 else { return nil }
        var full = [UInt8](repeating: 255, count: layerW * layerH)
        let offsetX = Int(maskRect.minX - layerRect.minX)
        let offsetY = Int(maskRect.minY - layerRect.minY)
        for y in 0..<maskH {
            let targetY = offsetY + y
            guard targetY >= 0, targetY < layerH else { continue }
            for x in 0..<maskW {
                let targetX = offsetX + x
                guard targetX >= 0, targetX < layerW else { continue }
                let sourceIndex = y * maskW + x
                let value: UInt8
                if depth == 8 {
                    value = pixels[sourceIndex]
                } else {
                    let offset = sourceIndex * 2
                    value = pixels[offset]
                }
                full[targetY * layerW + targetX] = value
            }
        }
        return makeImage(bytes: full, width: layerW, height: layerH,
                         bitsPerComponent: 8, bitsPerPixel: 8,
                         bytesPerRow: layerW, gray: true)
    }

    private static func makeImage(bytes: [UInt8], width: Int, height: Int,
                                 bitsPerComponent: Int, bitsPerPixel: Int,
                                 bytesPerRow: Int, gray: Bool = false) -> CGImage? {
        // 用 CFData provider（由 CG 持有），别把 Swift 数组的临时指针交给
        // releaseData 去 deallocate——会 double free（Abort trap: 6 实测）。
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: width, height: height,
                       bitsPerComponent: bitsPerComponent,
                       bitsPerPixel: bitsPerPixel, bytesPerRow: bytesPerRow,
                       space: gray ? CGColorSpaceCreateDeviceGray()
                                   : CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: (gray
                           ? CGImageAlphaInfo.none.rawValue
                           : CGImageAlphaInfo.premultipliedLast.rawValue)),
                       provider: provider, decode: nil,
                       shouldInterpolate: false, intent: .defaultIntent)
    }

    // MARK: - Reader

    private struct Reader {
        let bytes: [UInt8]
        var offset = 0
        init(_ bytes: [UInt8]) { self.bytes = bytes }
        mutating func u8() -> UInt8? {
            guard offset < bytes.count else { return nil }
            defer { offset += 1 }
            return bytes[offset]
        }
        mutating func u16() -> UInt16? {
            guard offset + 1 < bytes.count else { return nil }
            defer { offset += 2 }
            return UInt16(bytes[offset]) << 8 | UInt16(bytes[offset + 1])
        }
        mutating func u32() -> UInt32? {
            guard offset + 3 < bytes.count else { return nil }
            defer { offset += 4 }
            return UInt32(bytes[offset]) << 24 | UInt32(bytes[offset + 1]) << 16
                | UInt32(bytes[offset + 2]) << 8 | UInt32(bytes[offset + 3])
        }
        mutating func i32() -> Int32? { u32().map { Int32(bitPattern: $0) } }
        mutating func take(_ count: Int) -> [UInt8]? {
            guard count >= 0, offset + count <= bytes.count else { return nil }
            defer { offset += count }
            return Array(bytes[offset..<offset + count])
        }
        mutating func skip(_ count: Int) -> Bool {
            guard count >= 0, offset + count <= bytes.count else { return false }
            offset += count
            return true
        }
    }
}

/// PackBits 解码（RLE 通道行）。
nonisolated enum PSDPackBits {
    static func decode(_ input: [UInt8], expected: Int) -> [UInt8]? {
        var out: [UInt8] = []
        out.reserveCapacity(expected)
        var index = 0
        while index < input.count, out.count < expected {
            let header = Int8(bitPattern: input[index]); index += 1
            if header >= 0 {
                let count = Int(header) + 1
                guard index + count <= input.count else { return nil }
                out.append(contentsOf: input[index..<index + count])
                index += count
            } else if header != -128 {
                guard index < input.count else { return nil }
                out.append(contentsOf: [UInt8](repeating: input[index],
                                               count: 1 - Int(header)))
                index += 1
            }
        }
        return out.count >= expected ? out : nil
    }
}
