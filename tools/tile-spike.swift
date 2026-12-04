//  tile-spike.swift
//  分块渲染 spike（v0.8.91 件 14，"先量后做"）：1024² 分块 + copy-on-write 的落笔原型，
//  对照整图位图。独立进程、`swiftc -O` 编译——量的是**光栅核心**（落笔延迟、位图与
//  快照的驻留内存），不是应用内数字。
//
//  两种后端的历史都按应用现状记：整图后端每步一份完整快照（ImageEditorDocument 的
//  pushHistory 就是整图拷贝；笔画本身走 PixelPatch 脏区，两者一样便宜，所以这里只比
//  "每步一份快照"这类操作）；分块后端的快照是瓦片数组的值拷贝，写到被共享的瓦片才复制。
//
//  用法：tile-spike <full|tiled> <width> <height>   → stdout 一行 JSON
//       tile-spike table                                      → 跑整套并打印对照表

import CoreGraphics
import Foundation

/// 进程的 RSS 峰值（高水位，MB；macOS 的 ru_maxrss 单位是字节）。
func peakMB() -> Double {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    return Double(usage.ru_maxrss) / 1_048_576
}

func makeContext(_ w: Int, _ h: Int) -> CGContext? {
    CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
              space: CGColorSpaceCreateDeviceRGB(),
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
}

/// 整图位图：一块 W×H 的上下文；快照 = 整图拷一份独立的副本。
final class FullCanvas {
    let ctx: CGContext
    let w: Int, h: Int
    var snapshots: [CGImage?] = []
    init(w: Int, h: Int) { self.w = w; self.h = h; ctx = makeContext(w, h)! }
    func stroke(x: CGFloat, y: CGFloat, r: CGFloat) {
        ctx.setFillColor(CGColor(red: 0.9, green: 0.3, blue: 0.2, alpha: 0.6))
        ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
        // 位图上下文会推迟光栅化：不 flush 量到的只是命令记录。
        ctx.flush()
    }
    /// 独立的一份快照：`makeImage()` 出来的图并不急着拷（实测两次快照后 RSS 没动），
    /// 而撤销快照必须与之后的落笔无关——所以画进一块新位图，整图拷一份。
    func snapshot() {
        guard let copy = makeContext(w, h), let image = ctx.makeImage() else { return }
        copy.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        copy.flush()
        snapshots.append(copy.makeImage() as CGImage?)
    }
    /// "载入一张图"：整幅填一遍，位图全部驻留（calloc 的零页此前并不占驻留）。
    func fill() {
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    }
}

/// 分块 + copy-on-write：瓦片首次写到才建上下文；快照只拷瓦片数组。
final class TileRef { let ctx: CGContext; init(ctx: CGContext) { self.ctx = ctx } }

final class TiledCanvas {
    let w: Int, h: Int, tile = 1024
    let cols: Int, rows: Int
    var tiles: [TileRef?]
    var liveBytes = 0        // 已分配的瓦片像素总量（估 RSS 用）
    var copies = 0           // 写时复制发生次数
    init(w: Int, h: Int) {
        self.w = w; self.h = h
        cols = (w + tile - 1) / tile
        rows = (h + tile - 1) / tile
        tiles = [TileRef?](repeating: nil, count: cols * rows)
    }
    func stroke(x: CGFloat, y: CGFloat, r: CGFloat) {
        let dirty = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
        let c0 = max(0, Int(dirty.minX) / tile), c1 = min(cols - 1, Int(dirty.maxX) / tile)
        let r0 = max(0, Int(dirty.minY) / tile), r1 = min(rows - 1, Int(dirty.maxY) / tile)
        for row in r0...r1 {
            for col in c0...c1 {
                let index = row * cols + col
                let tw = min(tile, w - col * tile), th = min(tile, h - row * tile)
                var ref = tiles[index]
                if ref == nil {
                    ref = TileRef(ctx: makeContext(tw, th)!)
                    liveBytes += tw * th * 4
                } else if !isKnownUniquelyReferenced(&ref!) {
                    // 被快照共享着：先复制一份再写（copy-on-write）
                    let fresh = makeContext(tw, th)!
                    if let image = ref!.ctx.makeImage() {
                        fresh.draw(image, in: CGRect(x: 0, y: 0, width: tw, height: th))
                    }
                    ref = TileRef(ctx: fresh)
                    copies += 1
                    liveBytes += tw * th * 4
                }
                tiles[index] = ref
                let originX = CGFloat(col * tile), originY = CGFloat(row * tile)
                ref!.ctx.setFillColor(CGColor(red: 0.9, green: 0.3, blue: 0.2, alpha: 0.6))
                // CoreGraphics 的 y 轴朝上：瓦片内坐标 = 画布坐标 − 瓦片原点。
                ref!.ctx.fillEllipse(in: CGRect(x: x - r - originX, y: y - r - originY, width: r * 2, height: r * 2))
                ref!.ctx.flush()
            }
        }
    }
    func fill() {
        for row in 0..<rows {
            for col in 0..<cols {
                let tw = min(tile, w - col * tile), th = min(tile, h - row * tile)
                let ctx = makeContext(tw, th)!
                ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
                ctx.fill(CGRect(x: 0, y: 0, width: tw, height: th))
                tiles[row * cols + col] = TileRef(ctx: ctx)
                liveBytes += tw * th * 4
            }
        }
    }
}

var generator = SystemRandomNumberGenerator()
func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000 }

func run(_ mode: String, _ w: Int, _ h: Int, strokes: Int, snapshots: Int) -> [String: Any] {
    var samples: [Double] = []
    var base = 0.0, afterStrokes = 0.0
    if mode == "full" {
        let canvas = FullCanvas(w: w, h: h)
        canvas.fill()
        base = peakMB()
        for i in 0..<(strokes + 50) {
            let x = CGFloat(Int.random(in: 20..<(w - 20), using: &generator))
            let y = CGFloat(Int.random(in: 20..<(h - 20), using: &generator))
            let t0 = now()
            canvas.stroke(x: CGFloat(x), y: CGFloat(y), r: 14)
            if i >= 50 { samples.append(now() - t0) }
        }
        afterStrokes = peakMB()
        for _ in 0..<snapshots {
            canvas.snapshot()
            // 快照后继续落笔：整图后端在这里整图拷一份，分块后端只拷被写到的瓦片。
            for _ in 0..<20 {
                canvas.stroke(x: CGFloat(Int.random(in: 20..<(w - 20), using: &generator)),
                              y: CGFloat(Int.random(in: 20..<(h - 20), using: &generator)), r: 14)
            }
        }
    } else {
        let canvas = TiledCanvas(w: w, h: h)
        canvas.fill()
        base = peakMB()
        for i in 0..<(strokes + 50) {
            let x = Int.random(in: 20..<(w - 20), using: &generator)
            let y = Int.random(in: 20..<(h - 20), using: &generator)
            let t0 = now()
            canvas.stroke(x: CGFloat(x), y: CGFloat(y), r: 14)
            if i >= 50 { samples.append(now() - t0) }
        }
        afterStrokes = peakMB()
        var keeps: [[TileRef?]] = []
        for _ in 0..<snapshots {
            keeps.append(canvas.tiles)      // 快照 = 瓦片数组的一份值拷贝
            // 快照后继续落笔：写到共享瓦片触发 copy-on-write。
            for _ in 0..<20 {
                canvas.stroke(x: CGFloat(Int.random(in: 20..<(w - 20), using: &generator)),
                              y: CGFloat(Int.random(in: 20..<(h - 20), using: &generator)), r: 14)
            }
        }
        _ = keeps.count
    }
    let after = peakMB()
    let sorted = samples.sorted()
    return ["mode": mode, "w": w, "h": h, "mp": Double(w) * Double(h) / 1_000_000,
            "strokeMedianMs": sorted[sorted.count / 2], "strokeP90Ms": sorted[Int(Double(sorted.count) * 0.9)],
            "peakAfterLoadMB": base, "peakAfterStrokesMB": afterStrokes,
            "peakAfterSnapshotsMB": after, "snapshots": snapshots]
}

let args = CommandLine.arguments
if args.count == 4 {
    print(String(data: try! JSONSerialization.data(withJSONObject: run(args[1], Int(args[2])!, Int(args[3])!,
                                                                         strokes: 400, snapshots: 2),
                    options: [.sortedKeys]), encoding: .utf8)!)
} else {
    print("usage: tile-spike <full|tiled> <width> <height>")
    exit(2)
}
