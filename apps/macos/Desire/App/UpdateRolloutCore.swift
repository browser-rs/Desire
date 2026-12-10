import CryptoKit
import Foundation

/// 灰度发布纯逻辑（v0.9.12 ⑧-1，Foundation-only）。
///
/// release 资产 `rollout.json` 只影响“是否提示更新”，不参与安装包验签；
/// 缺失/非法/版本不匹配 = 100%。安装 ID 是本地随机 UUID，不用硬件/账号。
nonisolated enum UpdateRolloutCore {
    static let assetName = "rollout.json"
    static let installIDKey = "update.installID"

    /// 解析 rollout.json；只有 version == tag 且 percent 合法才生效。
    static func percent(from data: Data, tag: String) -> Int {
        guard data.count <= 4096,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let version = object["version"] as? String,
              version == tag,
              let raw = object["percent"] as? NSNumber else {
            return 100
        }
        let value = raw.intValue
        guard value >= 0, value <= 100 else { return 100 }
        return value
    }

    /// 确定性分桶：help(installID + tag) 前 4 字节 % 100。
    static func bucket(installID: String, tag: String) -> Int {
        let digest = SHA256.hash(data: Data((installID + "|" + tag).utf8))
        let bytes = Array(digest.prefix(4))
        let value = bytes.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        return Int(value % 100)
    }

    static func eligible(bucket: Int, percent: Int) -> Bool {
        let p = max(0, min(100, percent))
        if p == 100 { return true }
        if p == 0 { return false }
        return bucket < p
    }

    /// 本地安装 ID（随机 UUID；首次读取时生成并持久化）。
    static func installID(defaults: UserDefaults = AppPrefs.defaults) -> String {
        if let existing = defaults.string(forKey: installIDKey), !existing.isEmpty {
            return existing
        }
        let value = UUID().uuidString
        defaults.set(value, forKey: installIDKey)
        return value
    }
}
