//  pbkit.swift
//  系统剪贴板的备份 / 写图 / 还原（E2E 用的独立小工具，不进应用 target）。
//
//  为什么需要它：贴图的"从剪贴板贴"只有一条真实路径（NSPasteboard.general），自动化要
//  验它就得先往剪贴板放图——而剪贴板是用户的东西。规矩：先备份；任一类型读不出来就
//  不动剪贴板（退出码 3）；测完只在"剪贴板还是我们写的那份"时才还原（用户中途复制
//  了别的东西，就以用户的为准，退出码 5），还原后由调用方核对指纹。
//
//  用法：
//    pbkit save <dir>                          备份到 <dir>/manifest.json，stdout = 指纹 JSON
//    pbkit fingerprint                         stdout = 指纹 JSON（每项每类型的字节数）
//    pbkit set-image <png>                     清空并写入一张 PNG，stdout = {"changeCount":N}
//    pbkit restore <dir> --expect-change <N>   changeCount 仍为 N 才按 manifest.json 还原
//  退出码：0 成功；2 参数/读写错误；3 备份不完整（未改动剪贴板）；5 剪贴板已被别人改过（未还原）。

import AppKit
import Foundation

let board = NSPasteboard.general
let args = CommandLine.arguments

func fail(_ code: Int32, _ message: String) -> Never {
    FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
    exit(code)
}

func emit(_ object: Any) {
    guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return }
    print(String(decoding: data, as: UTF8.self))
}

/// 每项每类型的字节数——还原前后比它（changeCount 必然不同，不进指纹）。
func fingerprint() -> [[String: Int]] {
    (board.pasteboardItems ?? []).map { item in
        var entry: [String: Int] = [:]
        for type in item.types { entry[type.rawValue] = item.data(forType: type)?.count ?? -1 }
        return entry
    }
}

let usage = "usage: pbkit save <dir> | fingerprint | set-image <png> | restore <dir> --expect-change <n>"

switch (args.count, args.count > 1 ? args[1] : "") {
case (3, "save"):
    let dir = URL(fileURLWithPath: args[2])
    do {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var items: [[String: String]] = []
        var incomplete = false
        for item in board.pasteboardItems ?? [] {
            var entry: [String: String] = [:]
            for type in item.types {
                // 读不出的类型（别的进程承诺了却没给数据）不硬等：整份备份作废。
                guard let data = item.data(forType: type) else { incomplete = true; continue }
                entry[type.rawValue] = data.base64EncodedString()
            }
            items.append(entry)
        }
        guard !incomplete else {
            fail(3, "clipboard has types that cannot be read; leaving it untouched")
        }
        let json = try JSONSerialization.data(withJSONObject: items)
        try json.write(to: dir.appendingPathComponent("manifest.json"), options: .atomic)
        emit(["items": items.count, "types": fingerprint()])
    } catch {
        fail(2, "save failed: \(error)")
    }

case (2, "fingerprint"):
    emit(["items": board.pasteboardItems?.count ?? 0, "types": fingerprint()])

case (3, "set-image"):
    guard let image = FileManager.default.contents(atPath: args[2]), !image.isEmpty else {
        fail(2, "cannot read \(args[2])")
    }
    board.clearContents()
    board.setData(image, forType: .png)
    emit(["changeCount": board.changeCount])

case (5, "restore") where args[3] == "--expect-change":
    guard let manifest = FileManager.default.contents(atPath: URL(fileURLWithPath: args[2])
        .appendingPathComponent("manifest.json").path),
        let items = try? JSONSerialization.jsonObject(with: manifest) as? [[String: String]] else {
        fail(2, "cannot read the saved manifest")
    }
    guard let expected = Int(args[4]), board.changeCount == expected else {
        fail(5, "clipboard changed since the test wrote it (expected changeCount \(args[4]), got \(board.changeCount)); not restoring")
    }
    let restored = items.map { entry -> NSPasteboardItem in
        let item = NSPasteboardItem()
        for (type, base64) in entry {
            if let data = Data(base64Encoded: base64) { item.setData(data, forType: NSPasteboard.PasteboardType(type)) }
        }
        return item
    }
    board.clearContents()
    guard board.writeObjects(restored) else { fail(2, "restore failed") }
    emit(["restored": restored.count])

default:
    fail(2, usage)
}
