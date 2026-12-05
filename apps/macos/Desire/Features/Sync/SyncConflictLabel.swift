import Foundation

/// 同步冲突条目的**可读标签提取**（v0.7.23 冲突明细；Foundation-only 进
/// harness）：服务端 LWW 回胜者的密文在本机解密后，从各域 payload 的常见
/// 形状里挑一句人能认出来的话——各域 payload 结构不同（书签 {title,url}、
/// 设置 KV {key,value}、记忆 {content}…），这里按优先级兜底，挑不出就
/// 返回 nil（调用方退回 client_id 短码）。
nonisolated enum SyncConflictLabel {

    /// 绝不进标签的键：它们的值是秘密。兜底规则"第一个非空字符串值"在这些键上
    /// 必须让路——否则一次 LWW 冲突就能把密码明文写进冲突记录（明文落盘在偏好里，
    /// 还经桥 `GET /sync/conflicts` 读出来）。
    private static let secretKeys: Set<String> = [
        "password", "number", "cvv", "secret", "token", "ct", "api_key", "apikey",
        "authorization", "headers",
    ]

    static func label(fromPlainJSON json: String) -> String? {
        guard let data = json.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        // 凭据域（v0.8.92 件 1）：先于一切兜底规则。密码载荷 {domain, username,
        // password} → "用户名 @ 域名"；支付卡载荷 {label, number, …} → 标签（没有
        // 标签就用有效期）。秘密字段在这两条里根本不被读取。
        if object["password"] != nil || (object["username"] != nil && object["domain"] != nil) {
            let domain = (object["domain"] as? String) ?? ""
            let username = (object["username"] as? String) ?? ""
            if !username.isEmpty, !domain.isEmpty { return "\(username) @ \(domain)" }
            return domain.isEmpty ? nil : String(domain.prefix(60))
        }
        if object["number"] != nil, object["id"] != nil {
            let label = (object["label"] as? String) ?? ""
            if !label.isEmpty { return String(label.prefix(60)) }
            let month = (object["expiryMonth"] as? Int) ?? 0
            let year = (object["expiryYear"] as? Int) ?? 0
            return year > 0 ? String(format: "Card %02d/%02d", month, year % 100) : "Card"
        }
        // 档案 / 自定义搜索引擎（v0.8.92 件 2）：只取显示名。端点 URL 里可能嵌着
        // 密钥，不读。
        if object["endpoint"] != nil || object["searchURL"] != nil,
           let name = object["name"] as? String, !name.isEmpty {
            return String(name.prefix(60))
        }
        // 技能文件（v0.8.92 件 2）：相对路径。正文是整份提示词，不进标签。
        if let path = object["path"] as? String, !path.isEmpty,
           object["text"] != nil || object["dataBase64"] != nil {
            return String(path.prefix(80))
        }
        // 书签/阅读列表形态：title（可拼 URL host 佐证）。
        if let title = object["title"] as? String, !title.isEmpty {
            if let urlString = object["url"] as? String,
               let host = URL(string: urlString)?.host, !host.isEmpty {
                return "\(title.prefix(60)) — \(host)"
            }
            return String(title.prefix(60))
        }
        // 设置 KV 形态：key = value 前缀。
        if let key = object["key"] as? String, !key.isEmpty {
            if let value = object["value"] {
                let valueText = (value as? String) ?? String(describing: value)
                return "\(key.prefix(30)) = \(valueText.prefix(30))"
            }
            return String(key.prefix(60))
        }
        // 记忆/摘要形态：content 前缀。
        if let content = object["content"] as? String, !content.isEmpty {
            return String(content.prefix(60))
        }
        // 兜底：第一个非空、且键不在秘密清单里的字符串值。
        for (key, value) in object {
            guard !secretKeys.contains(key.lowercased()) else { continue }
            if let text = value as? String, !text.isEmpty {
                return String(text.prefix(60))
            }
        }
        return nil
    }
}
