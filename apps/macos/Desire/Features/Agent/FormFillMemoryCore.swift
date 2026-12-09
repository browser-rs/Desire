import Foundation

/// 多步表单值携带（v0.9.6 件 ③-1）的纯逻辑。
///
/// 只记住用户**实际应用过**的非敏感值，按「归一化 name（没有 name 用 label）+
/// kind」索引，同一标签页内复用；30 分钟 TTL、每标签页 100 条。工具给出的建议
/// 永远优先于记忆；记忆只补「工具没给值」且页面当前为空的字段，避免覆盖服务器
/// 回显或浏览器自动填充。
nonisolated enum FormFillMemoryCore {
    static let capacity = 100
    static let ttl: TimeInterval = 30 * 60

    struct Entry: Equatable {
        var key: String
        var kind: FormFillPreviewCore.FieldKind
        var value: String
        var checked: Bool?
        var savedAt: Date
    }

    /// name 优先、label 兜底；去空白、大小写折叠、去掉结尾的冒号/星号（必填标记）。
    static func normalizedKey(name: String, label: String) -> String {
        var raw = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty {
            raw = label.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !raw.isEmpty else { return "" }
        raw = raw.lowercased()
        while let last = raw.last, " :：*＊".contains(last) {
            raw.removeLast()
        }
        return raw.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }

    static func key(name: String, label: String,
                    kind: FormFillPreviewCore.FieldKind) -> String {
        let base = normalizedKey(name: name, label: label)
        return base.isEmpty ? "" : "\(kind.rawValue)|\(base)"
    }

    /// 过期条目剔除（TTL 从最后一次写入算）。
    static func prune(_ entries: [Entry], now: Date) -> [Entry] {
        entries.filter { now.timeIntervalSince($0.savedAt) <= ttl }
    }

    /// 记一次成功应用：只收非敏感、能匹配到草稿行的变更；同键后写覆盖。
    static func remember(entries: [Entry],
                         rows: [FormFillPreviewCore.Row],
                         changes: [FormFillPreviewCore.Change],
                         now: Date) -> [Entry] {
        var list = prune(entries, now: now)
        for change in changes {
            guard let row = rows.first(where: { $0.id == change.id }),
                  row.issue == nil,
                  row.field.kind != .sensitive,
                  !row.field.sensitive else { continue }
            let key = key(name: row.field.name, label: row.field.label,
                          kind: row.field.kind)
            guard !key.isEmpty else { continue }
            list.removeAll { $0.key == key }
            // 单选组只记「选中了哪个选项」（DOM value），不记 checked 布尔；否则
            // 下一步同名的另一个 radio 也会被点亮。
            let rememberedValue = row.field.kind == .radio ? row.field.optionValue : change.value
            list.append(Entry(key: key, kind: row.field.kind, value: rememberedValue,
                              checked: change.checked, savedAt: now))
        }
        if list.count > capacity {
            list.removeFirst(list.count - capacity)
        }
        return list
    }

    /// 撤销一次应用后，把这次记下的键删掉——页面回滚了，下一步不该再带过去。
    static func forgetting(_ keys: Set<String>, from entries: [Entry]) -> [Entry] {
        entries.filter { !keys.contains($0.key) }
    }

    /// 给没有工具建议的行补记忆值。返回新的 rows（顺序不变）。
    ///
    /// 只在字段当前「空」时补：文本/多行文本要求值为空；下拉框默认选项不算用户
    /// 输入，直接补；勾选/单选要求组内没有任何选中项（避免改掉页面预选）。
    static func applyingMemory(_ rows: [FormFillPreviewCore.Row],
                               entries: [Entry],
                               now: Date) -> [FormFillPreviewCore.Row] {
        let live = prune(entries, now: now)
        guard !live.isEmpty else { return rows }
        var out = rows
        for index in out.indices {
            let row = out[index]
            guard row.issue == nil, !row.enabled else { continue }
            let field = row.field
            let key = key(name: field.name, label: field.label, kind: field.kind)
            guard !key.isEmpty,
                  let entry = live.last(where: { $0.key == key }) else { continue }
            switch field.kind {
            case .text, .textarea:
                let current = field.value.trimmingCharacters(in: .whitespacesAndNewlines)
                guard current.isEmpty, !entry.value.isEmpty else { continue }
                out[index].suggestedValue = String(entry.value.prefix(FormFillPreviewCore.maxValueLength))
            case .select:
                out[index].suggestedValue = String(entry.value.prefix(FormFillPreviewCore.maxValueLength))
            case .checkbox, .radio:
                // 只携带「勾上」的意图；取消勾选不跨步骤传播（新页面默认多为未勾选）。
                guard !field.checked, !groupHasCheckedRow(field, in: out),
                      entry.checked == true else { continue }
                // 单选必须按选项值匹配，不能给同组每个 radio 都点 true。
                if field.kind == .radio,
                   entry.value.isEmpty || field.optionValue != entry.value { continue }
                out[index].suggestedChecked = true
            case .sensitive:
                continue
            }
            guard !out[index].suggestedValue.isEmpty || out[index].suggestedChecked != nil else {
                continue
            }
            out[index].enabled = true
            out[index].source = .memory
        }
        return out
    }

    private static func groupHasCheckedRow(_ field: FormFillPreviewCore.CaptureField,
                                           in rows: [FormFillPreviewCore.Row]) -> Bool {
        guard field.kind == .radio, !field.name.isEmpty else { return false }
        return rows.contains {
            $0.field.kind == .radio && $0.field.name == field.name && $0.field.checked
        }
    }
}
