// animprobe — 读动图（GIF / APNG）的帧数、每帧延时、循环次数与尺寸。
//
// 用法：animprobe <path>    输出一行 JSON（ok/frames/delays/loop/width/height）。
// 为什么单独一个工具：E2E 断言的"帧数与时间"必须从产物字节里读回来，不能信导出函数的
// 返回值（返回值是同一份代码算的）。前提：无——只读文件。
import Foundation
import ImageIO

let args = CommandLine.arguments
guard args.count >= 2 else {
    print("usage: animprobe <path>")
    exit(2)
}
let url = URL(fileURLWithPath: args[1])
guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
    print(#"{"ok":false,"error":"cannot read"}"#)
    exit(1)
}
let count = CGImageSourceGetCount(source)
var delays: [Double] = []
for index in 0..<count {
    guard let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] else {
        delays.append(0)
        continue
    }
    let png = props[kCGImagePropertyPNGDictionary] as? [CFString: Any]
    let gif = props[kCGImagePropertyGIFDictionary] as? [CFString: Any]
    let webp = props[kCGImagePropertyWebPDictionary] as? [CFString: Any]
    let delay = (png?[kCGImagePropertyAPNGDelayTime] as? Double)
        ?? (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
        ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double)
        ?? (webp?[kCGImagePropertyWebPDelayTime] as? Double)
        ?? 0
    delays.append(delay)
}
var loop = -1
if let props = CGImageSourceCopyProperties(source, nil) as? [CFString: Any] {
    let png = props[kCGImagePropertyPNGDictionary] as? [CFString: Any]
    let gif = props[kCGImagePropertyGIFDictionary] as? [CFString: Any]
    if let value = png?[kCGImagePropertyAPNGLoopCount] as? Int {
        loop = value
    } else if let value = gif?[kCGImagePropertyGIFLoopCount] as? Int {
        loop = value
    }
}
var width = 0
var height = 0
if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
    width = props[kCGImagePropertyPixelWidth] as? Int ?? 0
    height = props[kCGImagePropertyPixelHeight] as? Int ?? 0
}
let payload: [String: Any] = [
    "ok": true, "frames": count, "delays": delays, "loop": loop,
    "width": width, "height": height,
]
let data = try! JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
print(String(data: data, encoding: .utf8)!)
