import Foundation

/// v0.9.44 F-15：DPP Studio 失败选择器候选推荐 Core 纯逻辑用例。
/// 由 tests/main.swift 调用 `testV0944DPPSelectorCandidates()`（函数名固定）。
func testV0944DPPSelectorCandidates() {
    typealias Core = DPPSelectorCandidateCore
    func desc(_ tag: String, _ attrs: [String: String],
              visible: Bool = true, valueEmpty: Bool = true,
              order: Int = 0) -> Core.ElementDescriptor {
        Core.ElementDescriptor(tag: tag, attrs: attrs, visible: visible,
                               valueEmpty: valueEmpty, tagOrder: order)
    }
    func selectors(_ list: [Core.Suggestion]) -> [String] {
        list.map(\.selector)
    }
    func draftObject(_ text: String) -> [String: Any] {
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        return object
    }

    // 1. 属性优先级与评分排序（单元素全部稳定属性 → 5 条候选）
    let full = Core.generate(descriptors: [
        desc("input", ["data-testid": "reply-editor", "id": "reply-input",
                       "name": "comment", "aria-label": "Reply text",
                       "role": "button", "type": "submit"]),
    ])
    eq("F-15 候选：五类属性优先级/评分",
       selectors(full),
       ["[data-testid=\"reply-editor\"]", "#reply-input",
        "input[name=\"comment\"]", "[aria-label=\"Reply text\"]",
        "input[role=\"button\"][type=\"submit\"]"])
    eq("F-15 候选：评分 100/90/75/65/50", full.map(\.score), [100, 90, 75, 65, 50])
    eq("F-15 候选：属性标签",
       full.map(\.attribute), ["data-testid", "id", "name", "aria-label", "role+type"])
    check("F-15 候选：reasons 含 stable-attribute/unique-visible/visible",
          full.allSatisfy { suggestion in
              suggestion.reasons.contains("unique-visible")
                  && suggestion.reasons.contains("visible")
                  && suggestion.reasons.contains("stable-attribute:\(suggestion.attribute)")
          }, "\(full.map(\.reasons))")
    eq("F-15 候选：bridgeJSON 键稳定",
       Set((full.first?.bridgeJSON ?? [:]).keys),
       Set(["selector", "score", "reasons", "attribute"]))

    // 2. 唯一性：同 data-testid 多元素不推荐；各自唯一 id 仍可推荐
    let duplicateTestID = Core.generate(descriptors: [
        desc("input", ["data-testid": "dup-test", "id": "first-field"], order: 0),
        desc("input", ["data-testid": "dup-test", "id": "second-field"], order: 1),
    ])
    check("F-15 唯一性：重复 data-testid 不推荐、唯一 id 保留",
          !selectors(duplicateTestID).contains("[data-testid=\"dup-test\"]")
              && selectors(duplicateTestID) == ["#first-field", "#second-field"],
          "\(selectors(duplicateTestID))")

    // 3. 可见性：隐藏元素本身不推荐；隐藏重复让可见元素也不再唯一
    let hiddenOnly = Core.generate(descriptors: [
        desc("div", ["data-testid": "hidden-only"], visible: false),
    ])
    check("F-15 可见性：隐藏元素不推荐", hiddenOnly.isEmpty, "\(hiddenOnly)")
    let hiddenDuplicate = Core.generate(descriptors: [
        desc("div", ["data-testid": "both-visible-hidden"], visible: true, order: 0),
        desc("div", ["data-testid": "both-visible-hidden"], visible: false, order: 1),
    ])
    check("F-15 可见性：可见+隐藏重复仍不唯一 → 不推荐",
          hiddenDuplicate.isEmpty, "\(hiddenDuplicate)")

    // 4. 转义：name/aria-label 引号与反斜杠正确转义
    let escaped = Core.generate(descriptors: [
        desc("input", ["name": "quote\"slash\\box"], order: 0),
        desc("textarea", ["aria-label": "a\"b\\c"], order: 1),
    ])
    check("F-15 转义：name 引号/反斜杠转义",
          selectors(escaped).contains("input[name=\"quote\\\"slash\\\\box\"]"),
          "\(selectors(escaped))")
    check("F-15 转义：aria-label 引号/反斜杠转义",
          selectors(escaped).contains("[aria-label=\"a\\\"b\\\\c\"]"),
          "\(selectors(escaped))")
    eq("F-15 转义：escapeCSSString 保留普通字符并转义引号/反斜杠",
       Core.escapeCSSString("a\"b\\c"), "a\\\"b\\\\c")

    // 5. 非法值拒绝：空白/testid 字符集/长度/控制字符/非法 token
    let invalid = Core.generate(descriptors: [
        desc("input", ["data-testid": "bad id"], order: 0),
        desc("input", ["data-testid": String(repeating: "a", count: 81)], order: 1),
        desc("input", ["name": "bad\nname", "id": "ok-name"], order: 2),
        desc("input", ["aria-label": String(repeating: "x", count: 81),
                       "id": "ok-aria"], order: 3),
        desc("input", ["role": "bad role", "type": "bad type", "id": "ok-role"], order: 4),
    ])
    check("F-15 非法值：超长/控制字符/空格/非法 token 被拒，仍保留合法候选",
          selectors(invalid) == ["#ok-aria", "#ok-name", "#ok-role"],
          "\(selectors(invalid))")
    check("F-15 非法值：name 控制字符不产生候选",
          !selectors(invalid).contains { $0.contains("bad\nname") },
          "\(selectors(invalid))")

    // 6. id 稳定性：安全 id 保留；随机/长十六进制/UUID/数字开头/长数字串拒绝
    let ids = Core.generate(descriptors: [
        desc("div", ["id": "reply-input"], order: 0),
        desc("div", ["id": "a1b2c3d4e5f6a7b8"], order: 1),
        desc("div", ["id": "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee"], order: 2),
        desc("div", ["id": "123abc"], order: 3),
        desc("div", ["id": "user_12345678"], order: 4),
        desc("div", ["id": "card2"], order: 5),
    ])
    check("F-15 id 稳定性：稳定 id 保留，随机 hash/UUID/数字开头/长数字串拒绝",
          selectors(ids) == ["#card2", "#reply-input"],
          "\(selectors(ids))")

    // 7. role/type 低优先级形态与限制
    let roleType = Core.generate(descriptors: [
        desc("button", ["type": "submit"], order: 0),
        desc("input", ["role": "searchbox", "type": "search"], order: 1),
        desc("div", ["role": "dialog"], order: 2),
        desc("div", ["type": "submit"], order: 3),
    ])
    check("F-15 role/type：button[type]/input[role+type]/div[role] 且 div[type] 不猜",
          Set(selectors(roleType)) == Set([
              "button[type=\"submit\"]",
              "input[role=\"searchbox\"][type=\"search\"]",
              "div[role=\"dialog\"]",
          ]) && roleType.allSatisfy { $0.score == 50 },
          "\(selectors(roleType))")

    // 8. 确定性排序与去重：输入逆序结果一致；同 selector 只出现一次
    let orderedDescriptors: [Core.ElementDescriptor] = [
        desc("input", ["data-testid": "z-test"], order: 0),
        desc("input", ["id": "alpha-id"], order: 1),
        desc("button", ["type": "button"], order: 2),
        desc("input", ["data-testid": "a-test"], order: 3),
    ]
    let forward = Core.generate(descriptors: orderedDescriptors)
    let reverse = Core.generate(descriptors: Array(orderedDescriptors.reversed()))
    eq("F-15 确定性：输入逆序候选一致", forward, reverse)
    eq("F-15 排序：同分按 selector 升序",
       selectors(forward),
       ["[data-testid=\"a-test\"]", "[data-testid=\"z-test\"]",
        "#alpha-id", "button[type=\"button\"]"])
    check("F-15 去重：候选 selector 不重复",
          Set(selectors(forward)).count == forward.count, "\(selectors(forward))")

    // 9. 上限 12 条
    let manyDescriptors = (0..<15).map {
        desc("input", ["data-testid": "item-\($0)"], order: $0)
    }
    let capped = Core.generate(descriptors: manyDescriptors)
    check("F-15 上限：>12 条稳定属性截断为 12 且按 selector 升序",
          capped.count == Core.maxCandidates && capped.count == 12
              && selectors(capped) == selectors(capped).sorted()
              && capped.allSatisfy { $0.score == 100 },
          "\(selectors(capped))")

    // 10. 空输入 / valueEmpty 不影响输出
    check("F-15 空：无描述符返回空候选", Core.generate(descriptors: []).isEmpty)
    let withValueTrue = Core.generate(descriptors: [
        desc("input", ["id": "same-id"], visible: true, valueEmpty: true),
    ])
    let withValueFalse = Core.generate(descriptors: [
        desc("input", ["id": "same-id"], visible: true, valueEmpty: false),
    ])
    eq("F-15 隐私：valueEmpty 布尔变化不影响候选输出", withValueTrue, withValueFalse)

    // 11. 扫描 payload 解析：只保留白名单属性，过滤 value/text/class 等
    let scanText = """
    {"elements":[{"tag":"INPUT","attrs":{"id":"ok-id","value":"SENTINEL-VALUE",
      "class":"x","text":"SENTINEL-TEXT","data-testid":"scan-test"},
      "visible":true,"valueEmpty":true,"tagOrder":0,"text":"SENTINEL-TEXT"}],
      "truncated":false,"total":1}
    """
    if let payload = Core.parseScanPayload(scanText) {
        let attrs = payload.descriptors.first?.attrs ?? [:]
        check("F-15 解析：只保留白名单属性（无 value/text/class）",
              Set(attrs.keys) == Set(["id", "data-testid"])
                  && payload.descriptors.first?.tag == "input"
                  && payload.total == 1 && payload.truncated == false,
              "\(attrs)")
        let generated = Core.generate(descriptors: payload.descriptors)
        let joined = generated.map(\.selector).joined(separator: " ")
        check("F-15 解析：生成结果不含 sentinel 值/正文",
              !joined.contains("SENTINEL") && !joined.contains("x"),
              joined)
    } else {
        check("F-15 解析：只保留白名单属性（无 value/text/class）", false)
        check("F-15 解析：生成结果不含 sentinel 值/正文", false)
    }
    check("F-15 解析：坏 JSON 返回 nil", Core.parseScanPayload("{bad") == nil)
    if let truncatedPayload = Core.parseScanPayload(
        "{\"elements\":[],\"truncated\":false,\"total\":2005}") {
        check("F-15 解析：total 超出已返回条数 → truncated",
              truncatedPayload.truncated, "\(truncatedPayload)")
    } else {
        check("F-15 解析：total 超出已返回条数 → truncated", false)
    }

    // 12. 草稿 selector 写回（Use）：字段表达式保留 @attr 与多候选后缀
    let draftJSON = """
    {
      "contentMain": ".old-main",
      "sections": {"main": ".old-section"},
      "views": {
        "list": {
          "item": ".card",
          "fields": {
            "title": ".old-title@href",
            "multi": ".first, .second@href",
            "plain": ".plain"
          }
        }
      },
      "signals": {"ready": ".ready"},
      "actions": [
        {"name": "opsRefresh", "precondition": "#old", "run": "[{\\"click\\":\\"#old\\"},{\\"fill\\":{\\"#old\\":\\"Hello\\"}}]"}
      ]
    }
    """
    if let patched = Core.applying(selector: "[data-testid=\"title\"]",
                                   toDraftJSON: draftJSON,
                                   path: "views.list.fields.title") {
        let root = draftObject(patched)
        let views = root["views"] as? [String: Any] ?? [:]
        let list = views["list"] as? [String: Any] ?? [:]
        let fields = list["fields"] as? [String: Any] ?? [:]
        eq("F-15 写回：字符串简写字段表达式保留 @attr",
           fields["title"] as? String, "[data-testid=\"title\"]@href")
    } else {
        check("F-15 写回：字符串简写字段表达式保留 @attr", false)
    }
    if let patched = Core.applying(selector: "#new-item", toDraftJSON: draftJSON,
                                   path: "views.list.fields.multi#2") {
        let root = draftObject(patched)
        let views = root["views"] as? [String: Any] ?? [:]
        let list = views["list"] as? [String: Any] ?? [:]
        let fields = list["fields"] as? [String: Any] ?? [:]
        eq("F-15 写回：多候选字段按 1-based 后缀只替换绑定索引且保留 @attr",
           fields["multi"] as? String, ".first, #new-item@href")
    } else {
        check("F-15 写回：多候选字段按 1-based 后缀只替换绑定索引且保留 @attr", false)
    }
    let objectDraft = """
    {"views":{"list":{"item":".card","fields":{"title":{"selector":".old@href","type":"string"}}}}}
    """
    if let patched = Core.applying(selector: "[data-testid=\"title\"]",
                                   toDraftJSON: objectDraft,
                                   path: "views.list.fields.title") {
        let root = draftObject(patched)
        let views = root["views"] as? [String: Any] ?? [:]
        let list = views["list"] as? [String: Any] ?? [:]
        let fields = list["fields"] as? [String: Any] ?? [:]
        let title = fields["title"] as? [String: Any] ?? [:]
        check("F-15 写回：对象声明形态更新 selector 并保留 attr/type",
              title["selector"] as? String == "[data-testid=\"title\"]"
                  && title["attr"] as? String == "href"
                  && title["type"] as? String == "string",
              "\(title)")
    } else {
        check("F-15 写回：对象声明形态更新 selector 并保留 attr/type", false)
    }
    if let patched = Core.applying(selector: "#new-card", toDraftJSON: draftJSON,
                                   path: "views.list.item") {
        let root = draftObject(patched)
        let views = root["views"] as? [String: Any] ?? [:]
        let list = views["list"] as? [String: Any] ?? [:]
        eq("F-15 写回：view item selector 替换",
           list["item"] as? String, "#new-card")
    } else {
        check("F-15 写回：view item selector 替换", false)
    }
    if let patched = Core.applying(selector: "#ok", toDraftJSON: draftJSON,
                                   path: "signals.ready") {
        let root = draftObject(patched)
        let signals = root["signals"] as? [String: Any] ?? [:]
        eq("F-15 写回：signal selector 替换",
           signals["ready"] as? String, "#ok")
    } else {
        check("F-15 写回：signal selector 替换", false)
    }
    if let patched = Core.applying(selector: "#new-btn", toDraftJSON: draftJSON,
                                   path: "actions.opsRefresh.run[1]") {
        let root = draftObject(patched)
        let actions = root["actions"] as? [[String: Any]] ?? []
        let run = actions.first?["run"] as? String ?? ""
        let steps = (try? JSONSerialization.jsonObject(
            with: run.data(using: .utf8) ?? Data()) as? [Any]) ?? []
        let first = steps.first as? [String: Any] ?? [:]
        eq("F-15 写回：action run 步骤 selector 替换且其它步骤保留",
           first["click"] as? String, "#new-btn")
        check("F-15 写回：action run 仍是合法 JSON 数组",
              steps.count == 2 && steps.first is [String: Any], run)
    } else {
        check("F-15 写回：action run 步骤 selector 替换且其它步骤保留", false)
        check("F-15 写回：action run 仍是合法 JSON 数组", false)
    }
    if let patched = Core.applying(selector: ".new-main", toDraftJSON: draftJSON,
                                   path: "contentMain") {
        eq("F-15 写回：contentMain 替换",
           draftObject(patched)["contentMain"] as? String, ".new-main")
    } else {
        check("F-15 写回：contentMain 替换", false)
    }
    check("F-15 写回：未知 path / 坏 JSON 返回 nil",
          Core.applying(selector: "#x", toDraftJSON: draftJSON, path: "views.none.item") == nil
              && Core.applying(selector: "#x", toDraftJSON: "{bad", path: "contentMain") == nil)
}
