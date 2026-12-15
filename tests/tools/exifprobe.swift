import Foundation
import CoreGraphics
import ImageIO

// 批量 EXIF E2E 夹具/探针：
//   exifprobe make <path> <uti> <full|plain>
//   exifprobe probe <path>
func emit(_ object: [String: Any]) -> Never {
    let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data("{}".utf8)
    print(String(data: data, encoding: .utf8) ?? "{}")
    exit(0)
}

func makeImage() -> CGImage? {
    let width = 64, height = 48
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    for y in 0..<height {
        for x in 0..<width {
            let i = (y * width + x) * 4
            let topLeft = x < width / 2 && y < height / 2
            let topRight = x >= width / 2 && y < height / 2
            if topLeft {
                bytes[i] = 210; bytes[i + 1] = 60; bytes[i + 2] = 40
            } else if topRight {
                bytes[i] = 40; bytes[i + 1] = 120; bytes[i + 2] = 210
            } else if x < width / 2 {
                bytes[i] = 60; bytes[i + 1] = 195; bytes[i + 2] = 85
            } else {
                bytes[i] = 190; bytes[i + 1] = 150; bytes[i + 2] = 60
            }
            bytes[i + 3] = 255
        }
    }
    let provider = CGDataProvider(data: Data(bytes) as CFData)!
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                   bytesPerRow: width * 4, space: space,
                   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                   provider: provider, decode: nil, shouldInterpolate: false,
                   intent: .defaultIntent)
}

func fnv1a(_ data: Data) -> String {
    var hash: UInt64 = 0xcbf29ce484222325
    for byte in data {
        hash ^= UInt64(byte)
        hash = hash &* 0x100000001b3
    }
    return String(hash, radix: 16)
}

func pixelChecksum(_ image: CGImage) -> String? {
    let width = image.width, height = image.height
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: &bytes, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        return nil
    }
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return fnv1a(Data(bytes))
}

let args = CommandLine.arguments
guard args.count >= 3 else { emit(["ok": false, "error": "usage"]) }
let mode = args[1]
let path = args[2]
if mode == "make" {
    guard args.count >= 5, let image = makeImage() else {
        emit(["ok": false, "error": "make args/image"])
    }
    let url = URL(fileURLWithPath: path)
    let uti = args[3] as CFString
    let variant = args[4]
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, uti, 1, nil) else {
        emit(["ok": false, "error": "destination"])
    }
    var props: [CFString: Any] = [:]
    if variant != "plain" {
        let exif: [CFString: Any] = [
            kCGImagePropertyExifExposureTime: 0.01,
            kCGImagePropertyExifFNumber: 2.8,
            kCGImagePropertyExifISOSpeedRatings: [200],
            kCGImagePropertyExifDateTimeOriginal: "2026:12:16 10:00:00",
            kCGImagePropertyExifUserComment: "Original Description",
        ]
        let tiff: [CFString: Any] = [
            kCGImagePropertyTIFFMake: "FixtureCam",
            kCGImagePropertyTIFFModel: "Model X",
            kCGImagePropertyTIFFArtist: "Original Artist",
            kCGImagePropertyTIFFCopyright: "(c) Fixture",
            kCGImagePropertyTIFFImageDescription: "Original Title",
        ]
        let iptc: [CFString: Any] = [
            kCGImagePropertyIPTCCaptionAbstract: "Original Description",
            kCGImagePropertyIPTCKeywords: ["alpha", "beta"],
            "By-line" as CFString: "Original Artist",
        ]
        let gps: [CFString: Any] = [
            kCGImagePropertyGPSLatitude: 37.7749,
            kCGImagePropertyGPSLatitudeRef: "N",
            kCGImagePropertyGPSLongitude: 122.4194,
            kCGImagePropertyGPSLongitudeRef: "W",
        ]
        props[kCGImagePropertyExifDictionary] = exif
        props[kCGImagePropertyTIFFDictionary] = tiff
        props[kCGImagePropertyIPTCDictionary] = iptc
        props[kCGImagePropertyGPSDictionary] = gps
    }
    CGImageDestinationAddImage(dest, image, props as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { emit(["ok": false, "error": "finalize"]) }
    emit(["ok": true, "path": path])
}
if mode == "diff" {
    guard args.count >= 4,
          let a = CGImageSourceCreateWithURL(URL(fileURLWithPath: args[2]) as CFURL, nil),
          let b = CGImageSourceCreateWithURL(URL(fileURLWithPath: args[3]) as CFURL, nil),
          let ia = CGImageSourceCreateImageAtIndex(a, 0, nil),
          let ib = CGImageSourceCreateImageAtIndex(b, 0, nil) else {
        emit(["ok": false, "error": "diff open"])
    }
    func rawPixels(_ image: CGImage) -> [UInt8]? {
        let width = image.width, height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: &bytes, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return bytes
    }
    guard let pa = rawPixels(ia), let pb = rawPixels(ib) else { emit(["ok": false, "error": "diff pixels"]) }
    let count = min(pa.count, pb.count)
    var sum = 0, maxDiff = 0
    for i in 0..<count {
        let d = abs(Int(pa[i]) - Int(pb[i]))
        sum += d
        if d > maxDiff { maxDiff = d }
    }
    emit(["ok": true, "sameSize": ia.width == ib.width && ia.height == ib.height,
          "meanAbsDiff": count > 0 ? Double(sum) / Double(count) : 0,
          "maxDiff": maxDiff])
}
if mode == "probe" {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          CGImageSourceGetCount(source) > 0 else {
        emit(["ok": false, "error": "cannot open"])
    }
    let props = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
    let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
    let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
    let iptc = props[kCGImagePropertyIPTCDictionary] as? [CFString: Any] ?? [:]
    let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any] ?? [:]
    let xmp = props["XMP" as CFString]
    let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    var out: [String: Any] = [
        "ok": true,
        "width": props[kCGImagePropertyPixelWidth] as? Int ?? 0,
        "height": props[kCGImagePropertyPixelHeight] as? Int ?? 0,
        "format": (CGImageSourceGetType(source) as String?) ?? "",
        "hasExif": !Set(exif.keys.map { $0 as String })
            .subtracting(["ColorSpace", "PixelXDimension", "PixelYDimension"]).isEmpty,
        "hasTiff": !tiff.isEmpty,
        "hasIptc": !iptc.isEmpty,
        "hasGps": !gps.isEmpty,
        "hasXmp": xmp != nil,
        "keywords": iptc[kCGImagePropertyIPTCKeywords] as? [String] ?? [],
    ]
    if let title = (iptc[kCGImagePropertyIPTCObjectName] as? String)
        ?? (tiff[kCGImagePropertyTIFFImageDescription] as? String) { out["title"] = title }
    if let artist = tiff[kCGImagePropertyTIFFArtist] as? String { out["artist"] = artist }
    if let copyright = tiff[kCGImagePropertyTIFFCopyright] as? String { out["copyright"] = copyright }
    if let desc = (exif[kCGImagePropertyExifUserComment] as? String)
        ?? (iptc[kCGImagePropertyIPTCCaptionAbstract] as? String) { out["description"] = desc }
    if let lat = gps[kCGImagePropertyGPSLatitude] as? Double,
       let latRef = gps[kCGImagePropertyGPSLatitudeRef] as? String,
       let lon = gps[kCGImagePropertyGPSLongitude] as? Double,
       let lonRef = gps[kCGImagePropertyGPSLongitudeRef] as? String {
        out["gpsLat"] = latRef == "S" ? -lat : lat
        out["gpsLon"] = lonRef == "W" ? -lon : lon
    }
    if let image, let checksum = pixelChecksum(image) { out["pixels"] = checksum }
    emit(out)
}
emit(["ok": false, "error": "unknown mode"])
