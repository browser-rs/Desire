import Foundation

/// PSD 8-bit RGB 写出子集（v0.9.11 起；v0.9.12 加组/蒙版，Foundation-only）。
///
/// 写：8BPS v1、RGB、8/16-bit（v0.9.27 ⑥-1）、raw channel、像素层、组（lsct）与
/// 图层蒙版（channel -2，16 位时按 8→16 扩展）、拼合预览。不写调整层/文字层/
/// 智能对象/图层效果/CMYK；不承诺 Photoshop 全兼容，验收以 `PSDLayerParser`
/// 往返 + ImageIO 为下限。
///
/// 16 位缓冲区布局：`compositeRGBA` 与 `Layer.rgba` 均为直通 alpha 的大端
/// 16-bit RGBA（每像素 8 字节：Rhi,Rlo,Ghi,Glo,Bhi,Blo,Ahi,Alo）。
nonisolated enum PSDWriterCore {
    struct Layer {
        var name: String
        var width: Int
        var height: Int
        /// 直通 alpha（非预乘）；长度必须 = width*height*4。
        var rgba: [UInt8]
        var opacity: UInt8 = 255
        var visible: Bool = true
        /// PSD blend key（norm/mul/scrn/...）。
        var blendKey: String = "norm"
        /// v0.9.15 ⑥-1：Clipping 字节（1 = 剪贴到下方图层）。
        var clipping: UInt8 = 0
        /// 图层蒙版灰度（0=隐藏/255=显示），画布尺寸；nil = 无蒙版。
        var mask: [UInt8]? = nil
        /// 调整层参数（v0.9.16 ⑥-1）：有值时 rgba 必须为空、channel 数 0。
        var adjustment: PSDAdjustmentCore.Adjustment? = nil
        /// 链接智能对象路径（v0.9.17 ⑥-1）：非 nil 时写 SoLd（实验，默认关）。
        var linkedPath: String? = nil
    }

    struct Group {
        var name: String
        var visible: Bool = true
    }

    enum Entry {
        case layer(Layer)
        case groupStart(Group)
        case groupEnd
    }

    struct Document {
        var width: Int
        var height: Int
        /// 拼合图（直通 alpha）。
        var compositeRGBA: [UInt8]
        /// 自下而上（与编辑器 layers 顺序一致）；组需由调用方排成连续块。
        var entries: [Entry]
        /// 8 或 16（v0.9.27 ⑥-1）；其它值按 8 处理。
        var depth: Int = 8
    }

    /// 仅支持 8/16；其它位深一律归 8。
    static func normalizedDepth(_ raw: Int) -> Int {
        raw == 16 ? 16 : 8
    }

    enum WriteError: Error, Equatable {
        case invalidSize
        case tooLarge
        case invalidLayer
        case writeFailed
    }

    static let maxSide = 30_000
    static let maxPixels = 100_000_000
    static let maxBytes = 2 * 1024 * 1024 * 1024

    static func estimatedBytes(_ doc: Document) -> Int {
        let bytesPerSample = normalizedDepth(doc.depth) / 8
        let base = doc.width * doc.height * 4 * bytesPerSample
        return base + doc.entries.reduce(0) { sum, entry in
            guard case .layer(let layer) = entry else { return sum + 256 }
            return sum + layer.width * layer.height * 4 * bytesPerSample * 2 + 512
        }
    }

    static func write(_ doc: Document, to url: URL) throws {
        guard doc.width > 0, doc.height > 0,
              doc.width <= maxSide, doc.height <= maxSide else {
            throw WriteError.invalidSize
        }
        guard doc.width * doc.height <= maxPixels else { throw WriteError.tooLarge }
        let depth = normalizedDepth(doc.depth)
        let bytesPerSample = depth / 8
        guard doc.compositeRGBA.count == doc.width * doc.height * 4 * bytesPerSample else {
            throw WriteError.invalidLayer
        }
        for entry in doc.entries {
            guard case .layer(let layer) = entry else { continue }
            guard layer.width > 0, layer.height > 0,
                  layer.width <= maxSide, layer.height <= maxSide else {
                throw WriteError.invalidLayer
            }
            if layer.adjustment == nil,
               layer.rgba.count != layer.width * layer.height * 4 * bytesPerSample {
                throw WriteError.invalidLayer
            }
            if let mask = layer.mask, mask.count != layer.width * layer.height {
                throw WriteError.invalidLayer
            }
        }
        guard estimatedBytes(doc) <= maxBytes else { throw WriteError.tooLarge }

        var out = Data()
        out.reserveCapacity(min(estimatedBytes(doc), 64 * 1024 * 1024))
        appendHeader(to: &out, width: doc.width, height: doc.height,
                     channels: 4, depth: depth, colorMode: 3)
        appendU32(0, to: &out)   // color mode data
        appendU32(0, to: &out)   // image resources
        appendLayerAndMask(to: &out, doc: doc)
        appendComposite(to: &out, doc: doc)
        do {
            try out.write(to: url, options: .atomic)
        } catch {
            throw WriteError.writeFailed
        }
    }

    /// 供 harness 断言：文件头固定 26 字节。
    static func header(width: Int, height: Int, depth: Int = 8) -> Data {
        var out = Data()
        appendHeader(to: &out, width: width, height: height,
                     channels: 4, depth: normalizedDepth(depth), colorMode: 3)
        return out
    }

    private static func appendHeader(to out: inout Data, width: Int, height: Int,
                                     channels: Int, depth: Int, colorMode: Int) {
        out.append(contentsOf: [0x38, 0x42, 0x50, 0x53])   // 8BPS
        appendU16(1, to: &out)
        out.append(contentsOf: [UInt8](repeating: 0, count: 6))
        appendU16(UInt16(channels), to: &out)
        appendU32(UInt32(height), to: &out)
        appendU32(UInt32(width), to: &out)
        appendU16(UInt16(depth), to: &out)
        appendU16(UInt16(colorMode), to: &out)
    }

    private static func appendLayerAndMask(to out: inout Data, doc: Document) {
        let depth = normalizedDepth(doc.depth)
        var info = Data()
        appendU16(UInt16(doc.entries.count), to: &info)
        var channelData = Data()
        for entry in doc.entries {
            switch entry {
            case .layer(let layer):
                appendLayerRecord(layer, canvasWidth: doc.width, canvasHeight: doc.height,
                                  depth: depth, to: &info)
                appendLayerChannels(layer, depth: depth, to: &channelData)
            case .groupStart(let group):
                appendGroupRecord(name: group.name, visible: group.visible,
                                  start: true, canvasWidth: doc.width,
                                  canvasHeight: doc.height, to: &info)
            case .groupEnd:
                appendGroupRecord(name: "", visible: true, start: false,
                                  canvasWidth: doc.width, canvasHeight: doc.height,
                                  to: &info)
            }
        }
        info.append(channelData)
        if info.count % 2 != 0 { info.append(0) }
        appendU32(UInt32(info.count), to: &out)
        out.append(info)
        appendU32(0, to: &out)   // global layer mask info
    }

    private static func appendLayerRecord(_ layer: Layer,
                                          canvasWidth: Int, canvasHeight: Int,
                                          depth: Int, to out: inout Data) {
        appendI32(0, to: &out)
        appendI32(0, to: &out)
        appendI32(Int32(canvasHeight), to: &out)
        appendI32(Int32(canvasWidth), to: &out)
        let channelIDs: [Int]
        if layer.adjustment != nil {
            channelIDs = []
        } else {
            channelIDs = layer.mask == nil ? [-1, 0, 1, 2] : [-2, -1, 0, 1, 2]
        }
        appendU16(UInt16(channelIDs.count), to: &out)
        let bytesPerSample = normalizedDepth(depth) / 8
        let channelLength = UInt32(2 + layer.width * layer.height * bytesPerSample)
        for id in channelIDs {
            appendI16(Int16(id), to: &out)
            appendU32(channelLength, to: &out)
        }
        out.append(contentsOf: [0x38, 0x42, 0x49, 0x4d])   // 8BIM
        out.append(contentsOf: blendKeyBytes(layer.blendKey))
        out.append(layer.opacity)
        out.append(layer.clipping)             // clipping（v0.9.15：保留剪贴）
        out.append(layer.visible ? 0x02 : 0x00)
        out.append(0)                          // filler

        var extra = Data()
        if layer.mask != nil {
            appendU32(20, to: &extra)          // layer mask data
            appendI32(0, to: &extra)
            appendI32(0, to: &extra)
            appendI32(Int32(canvasHeight), to: &extra)
            appendI32(Int32(canvasWidth), to: &extra)
            extra.append(0)                     // default color
            extra.append(0)                     // flags
            extra.append(contentsOf: [0, 0])    // padding to 20 bytes
        } else {
            appendU32(0, to: &extra)
        }
        appendU32(0, to: &extra)               // blending ranges
        appendName(layer.name, to: &extra)
        while extra.count % 4 != 0 { extra.append(0) }
        if let adjustment = layer.adjustment,
           let encoded = PSDAdjustmentCore.encodedKeyValue(adjustment) {
            extra.append(contentsOf: [0x38, 0x42, 0x49, 0x4d])   // 8BIM
            extra.append(contentsOf: Array(encoded.key.utf8.prefix(4)))
            appendU32(UInt32(encoded.data.count), to: &extra)
            extra.append(encoded.data)
        }
        if let linkedPath = layer.linkedPath {
            var payload = PSDLinkedObjectCore.payload(
                path: linkedPath, name: layer.name)
            while payload.count % 4 != 0 { payload.append(0) }
            extra.append(contentsOf: [0x38, 0x42, 0x49, 0x4d])   // 8BIM
            extra.append(contentsOf: Array("SoLd".utf8))
            appendU32(UInt32(payload.count), to: &extra)
            extra.append(payload)
        }
        while extra.count % 4 != 0 { extra.append(0) }
        appendU32(UInt32(extra.count), to: &out)
        out.append(extra)
    }

    private static func appendGroupRecord(name: String, visible: Bool, start: Bool,
                                          canvasWidth: Int, canvasHeight: Int,
                                          to out: inout Data) {
        appendI32(0, to: &out)
        appendI32(0, to: &out)
        appendI32(Int32(canvasHeight), to: &out)
        appendI32(Int32(canvasWidth), to: &out)
        appendU16(0, to: &out)                 // group records have no channels
        out.append(contentsOf: [0x38, 0x42, 0x49, 0x4d])   // 8BIM
        out.append(contentsOf: Array("norm".utf8))
        out.append(255)
        out.append(0)
        out.append(visible ? 0x02 : 0x00)
        out.append(0)
        var extra = Data()
        appendU32(0, to: &extra)               // mask
        appendU32(0, to: &extra)               // blending ranges
        appendName(name, to: &extra)
        while extra.count % 4 != 0 { extra.append(0) }
        extra.append(contentsOf: [0x38, 0x42, 0x49, 0x4d])   // 8BIM
        extra.append(contentsOf: Array("lsct".utf8))
        appendU32(8, to: &extra)               // lsct length
        appendU32(0, to: &extra)               // reserved/version
        appendU32(start ? 1 : 3, to: &extra)   // 1 = open group, 3 = end
        appendU32(UInt32(extra.count), to: &out)
        out.append(extra)
    }

    private static func appendName(_ name: String, to out: inout Data) {
        let bytes = Array(name.utf8.prefix(255))
        out.append(UInt8(bytes.count))
        out.append(contentsOf: bytes)
    }

    private static func appendLayerChannels(_ layer: Layer, depth: Int, to out: inout Data) {
        guard layer.adjustment == nil else { return }
        let bytesPerSample = normalizedDepth(depth) / 8
        let count = layer.width * layer.height
        if bytesPerSample == 1 {
            var planes = [[UInt8]](repeating: [UInt8](repeating: 0, count: count), count: 4)
            for index in 0..<count {
                let base = index * 4
                planes[0][index] = layer.rgba[base]
                planes[1][index] = layer.rgba[base + 1]
                planes[2][index] = layer.rgba[base + 2]
                planes[3][index] = layer.rgba[base + 3]
            }
            if let mask = layer.mask {
                appendU16(0, to: &out)
                out.append(contentsOf: mask)
            }
            for plane in [planes[3], planes[0], planes[1], planes[2]] {
                appendU16(0, to: &out)
                out.append(contentsOf: plane)
            }
            return
        }
        // 16-bit：mask（若存在）按 8→16 扩展（v*257 = 高字节+低字节同值）；
        // 通道顺序与 8-bit 一致（alpha, R, G, B），每样本大端 2 字节。
        if let mask = layer.mask {
            appendU16(0, to: &out)
            for value in mask {
                out.append(value)
                out.append(value)
            }
        }
        for channel in [3, 0, 1, 2] {
            appendU16(0, to: &out)
            for index in 0..<count {
                let base = (index * 4 + channel) * 2
                out.append(layer.rgba[base])
                out.append(layer.rgba[base + 1])
            }
        }
    }

    private static func appendComposite(to out: inout Data, doc: Document) {
        appendU16(0, to: &out)                 // raw
        let bytesPerSample = normalizedDepth(doc.depth) / 8
        let count = doc.width * doc.height
        if bytesPerSample == 1 {
            var planes = [[UInt8]](repeating: [UInt8](repeating: 0, count: count), count: 4)
            for index in 0..<count {
                let base = index * 4
                planes[0][index] = doc.compositeRGBA[base]
                planes[1][index] = doc.compositeRGBA[base + 1]
                planes[2][index] = doc.compositeRGBA[base + 2]
                planes[3][index] = doc.compositeRGBA[base + 3]
            }
            for plane in planes { out.append(contentsOf: plane) }
            return
        }
        for channel in 0..<4 {
            for index in 0..<count {
                let base = (index * 4 + channel) * 2
                out.append(doc.compositeRGBA[base])
                out.append(doc.compositeRGBA[base + 1])
            }
        }
    }

    static func blendKeyBytes(_ raw: String) -> [UInt8] {
        let keys: [String: String] = [
            "normal": "norm", "darken": "dark", "multiply": "mul",
            "lighten": "lite", "screen": "scrn",
            "overlay": "ovr", "softLight": "sLit",
            "hardLight": "hLit", "difference": "dif", "exclusion": "smud",
            "hue": "hue", "saturation": "sat", "color": "colr",
            "luminosity": "lum", "add": "lddg", "linearBurn": "lbrn",
            "subtract": "sub", "vividLight": "vLit",
            "linearLight": "lLit", "pinLight": "pLit", "hardMix": "hMix",
        ]
        let key = keys[raw] ?? raw
        let bytes = Array(key.utf8)
        if bytes.count == 4 { return bytes }
        if bytes.count < 4 {
            return bytes + [UInt8](repeating: 0x20, count: 4 - bytes.count)
        }
        return Array("norm".utf8)
    }

    private static func appendU16(_ value: UInt16, to out: inout Data) {
        out.append(UInt8(value >> 8))
        out.append(UInt8(value & 0xff))
    }

    private static func appendI16(_ value: Int16, to out: inout Data) {
        appendU16(UInt16(bitPattern: value), to: &out)
    }

    private static func appendU32(_ value: UInt32, to out: inout Data) {
        out.append(UInt8((value >> 24) & 0xff))
        out.append(UInt8((value >> 16) & 0xff))
        out.append(UInt8((value >> 8) & 0xff))
        out.append(UInt8(value & 0xff))
    }

    private static func appendI32(_ value: Int32, to out: inout Data) {
        appendU32(UInt32(bitPattern: value), to: &out)
    }
}
