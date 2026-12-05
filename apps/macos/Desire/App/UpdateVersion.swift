import Foundation

/// **更新版本比较**（v0.8.94 更新链路，Foundation-only 进 tests/run.sh）。
///
/// 发布标签形如 `v0.8.94`，安装版本是 `CFBundleShortVersionString`（`0.8.93`）。
/// 旧逻辑用"标签见过没有"（`update.seenTag`）判断有无更新，于是：全新安装最新版
/// 会提示"有新版"并可重装同版；比线上新的开发构建会被提示"降级"；点一次
/// "检查更新"之后（标签已记下）更新入口反而消失。这里只做一件事：按数字段比较。
///
/// 口径：
/// - 只比数字段，缺的段补 0（`1.0` == `1.0.0`，`0.8.94` > `0.8.9`）。
/// - 预发布/构建后缀不参与（`0.8.94-beta.1` → `0.8.94`）；解析不了的标签一律
///   视为"不更新"——宁可不动，也不误降级。
nonisolated enum UpdateVersion {

    /// 解析成数字段；非数字（或含空段）返回 nil。
    static func components(_ raw: String) -> [Int]? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("v") || text.hasPrefix("V") { text.removeFirst() }
        // 第一个既不是数字也不是点的字符起都是后缀。
        if let cut = text.firstIndex(where: { !($0.isNumber || $0 == ".") }) {
            text = String(text[..<cut])
        }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return nil }
        var out: [Int] = []
        out.reserveCapacity(parts.count)
        for part in parts {
            guard let value = Int(part) else { return nil }
            out.append(value)
        }
        return out
    }

    /// `tag` 是否比 `installed` 新。任一解析失败 → false（不提示更新）。
    static func isNewer(_ tag: String, than installed: String) -> Bool {
        guard let a = components(tag), let b = components(installed) else { return false }
        let count = max(a.count, b.count)
        for i in 0..<count {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    /// 当前安装版本（Info.plist `CFBundleShortVersionString`）。
    static func installedVersion(_ bundle: Bundle = .main) -> String {
        (bundle.infoDictionary?["CFBundleShortVersionString"] as? String) ?? ""
    }
}
