// axfield — 按无障碍标识（accessibilityIdentifier）操作目标进程里的界面元素。
//
// 用法：axfield <pid> get   <id>                     打印 AXValue / 标题 / 描述（找不到 exit 1）；开关 / 复选框打印 0（关）、1（开）
//       axfield <pid> set   <id> <text>              给输入框 / 文本视图赋值
//       axfield <pid> press <id>                     AXPress
//       axfield <pid> tap   <按钮标题>                按下标题**完全等于**它的按钮（找不到 exit 1）
//       axfield <pid> menu  <id> <菜单项标题包含的文本> 按下该元素菜单里匹配的菜单项
//       axfield <pid> tree  <id> [maxDepth]          打印该元素的子树（调试 / 断言菜单项存在）
//       axfield <pid> sel   <id>                      选区 "location+length"（UTF-16 单位；没有则 "-"）
//       axfield <pid> enabled <id>                    可用状态 "1" / "0"（没有该属性则 "-"）
//       axfield <pid> text  <子串>                    任一静态文本包含该子串 → exit 0
//       axfield <pid> ping  <任意占位>                 自检：能读到窗口列表 → exit 0；否则 exit 3
//       axfield <pid> texts <任意占位>                全部静态文本（断言失败时看界面写了什么）
//       axfield <pid> focus <id>                       把键盘焦点移到元素上
//                                                   （多半是调用方没有「辅助功能」权限）
//       axfield <pid> reveal <id>                      元素不在树里（LazyVStack）时滚到可见（不聚焦/不抢前台）
//       找不到标识元素：get / sel / enabled / tree / press / menu 都是 exit 1，可当"存在与否"用。
//
// 为什么存在：界面尾巴的验收要驱动 SwiftUI 的输入框、下拉菜单与右键菜单，而按"按钮名"
// 找的 axpress 表达不了输入框，也分不清同名元素。标识是我们自己给的，不随语言变。
// 赋值走"聚焦 → 全选 → 插入"（等价于键入，界面层的状态会跟着变）；元素不支持选区时
// 退回直接写 AXValue。只走无障碍树：不碰坐标、光标和前台。
// 前提：调用方所在终端已授予「辅助功能」权限。
import ApplicationServices
import Foundation

let args = CommandLine.arguments
guard args.count >= 4, let pid = Int32(args[1]) else {
    print("usage: axfield <pid> get|set|press|tap|menu|tree|sel|enabled|text|texts|focus|ping <id> [arg]")
    exit(2)
}
let command = args[2]
let identifier = args[3]
let app = AXUIElementCreateApplication(pid)
// 这三个常量只在 AppKit 的 NSAccessibility 里命名，HIServices 头里没有——按字符串写。
let axMenuAttribute = "AXMenu" as CFString
let axMenuRole = "AXMenu", axMenuItemRole = "AXMenuItem"

func attr(_ el: AXUIElement, _ key: String) -> CFTypeRef? {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, key as CFString, &v) == .success else { return nil }
    return v
}
func str(_ el: AXUIElement, _ key: String) -> String { (attr(el, key) as? String) ?? "" }
func children(_ el: AXUIElement) -> [AXUIElement] {
    (attr(el, kAXChildrenAttribute as String) as? [AXUIElement]) ?? []
}
/// 元素的下拉 / 右键菜单（没有菜单时为 nil）。
func menuOf(_ el: AXUIElement) -> AXUIElement? {
    guard let value = attr(el, axMenuAttribute as String),
          CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return (value as! AXUIElement)   // 上一行已确认是 AXUIElement
}
func labelText(_ el: AXUIElement) -> String {
    for key in [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute] {
        let s = str(el, key as String)
        if !s.isEmpty { return s }
    }
    return ""
}

var roots: [AXUIElement] = []
if let windows = attr(app, kAXWindowsAttribute as String) as? [AXUIElement] {
    roots += windows
}
// 已弹出的菜单 / 弹层不在窗口的子树里，也在应用元素的直接子元素中。
roots += children(app).filter { candidate in
    let role = str(candidate, kAXRoleAttribute as String)
    return role == axMenuRole || role == kAXWindowRole as String
}

/// 深度优先找第一个标识相同的元素。
func find(identifier: String) -> AXUIElement? {
    var hit: AXUIElement?
    func walk(_ el: AXUIElement, _ depth: Int) {
        guard hit == nil, depth < 40 else { return }
        if str(el, kAXIdentifierAttribute as String) == identifier {
            hit = el
            return
        }
        for kid in children(el) + (menuOf(el).map { [$0] } ?? []) {
            walk(kid, depth + 1)
        }
    }
    for root in roots where hit == nil { walk(root, 0) }
    return hit
}

/// 收集可写的 AXScrollBar（懒加载列表滚动到目标行用；只改 AXValue 不聚焦窗口）。
func scrollBars() -> [AXUIElement] {
    var bars: [AXUIElement] = []
    func collect(_ el: AXUIElement, _ depth: Int) {
        guard depth < 40 else { return }
        if str(el, kAXRoleAttribute as String).contains("ScrollBar") {
            var settable = DarwinBoolean(false)
            if AXUIElementIsAttributeSettable(el, kAXValueAttribute as CFString, &settable) == .success,
               settable.boolValue {
                bars.append(el)
            }
        }
        for kid in children(el) { collect(kid, depth + 1) }
    }
    for root in roots { collect(root, 0) }
    return bars
}

func setAttr(_ el: AXUIElement, _ key: String, _ value: Any) -> AXError {
    AXUIElementSetAttributeValue(el, key as CFString, value as CFTypeRef)
}

switch command {
case "ping":
    // 先问可不可读：没有辅助功能权限时，所有查询都只是"找不到"，分不清是权限还是界面。
    var writable: DarwinBoolean = false
    if AXUIElementIsAttributeSettable(app, kAXWindowsAttribute as CFString, &writable) == .apiDisabled {
        print("accessibility api disabled for this caller")
        exit(3)
    }
    let count = (attr(app, kAXWindowsAttribute as String) as? [AXUIElement])?.count ?? -1
    print("windows=\(count)")
    exit(count >= 1 ? 0 : 3)

case "reveal":
    if find(identifier: identifier) != nil {
        print("visible")
        exit(0)
    }
    let bars = scrollBars()
    guard !bars.isEmpty else {
        print("not found: \(identifier) (no scrollbars)")
        exit(1)
    }
    for step in 1...20 {
        let value = Double(step) / 20.0
        for bar in bars {
            AXUIElementSetAttributeValue(bar, kAXValueAttribute as CFString, value as CFTypeRef)
        }
        usleep(120_000)
        if find(identifier: identifier) != nil {
            print("revealed at \(value)")
            exit(0)
        }
    }
    print("not found: \(identifier) (after scrolling)")
    exit(1)

case "tree":
    guard let el = find(identifier: identifier) else {
        print("not found: \(identifier)")
        exit(1)
    }
    let maxDepth = args.count > 5 ? Int(args[5]) ?? 8 : 8
    var lines: [String] = []
    func dump(_ el: AXUIElement, _ depth: Int) {
        guard depth <= maxDepth else { return }
        var parts = [String](repeating: "  ", count: depth).joined() + str(el, kAXRoleAttribute as String)
        let title = str(el, kAXTitleAttribute as String), desc = str(el, kAXDescriptionAttribute as String)
        let value = str(el, kAXValueAttribute as String), ident = str(el, kAXIdentifierAttribute as String)
        if !title.isEmpty { parts += " title=\(title)" }
        if !desc.isEmpty { parts += " desc=\(desc)" }
        if !value.isEmpty { parts += " value=\(value.prefix(100))" }
        if !ident.isEmpty { parts += " id=\(ident)" }
        lines.append(parts)
        for kid in children(el) { dump(kid, depth + 1) }
        if let menu = menuOf(el) { dump(menu, depth + 1) }
    }
    dump(el, 0)
    print(lines.joined(separator: "\n"))
    exit(0)

case "get":
    guard let el = find(identifier: identifier) else {
        print("not found: \(identifier)")
        exit(1)
    }
    // 开关 / 复选框的 AXValue 是数字（0 关、1 开）：原样打印，调用方据此断言开合。
    let rawValue = attr(el, kAXValueAttribute as String)
    let value: String
    if let rawValue, CFGetTypeID(rawValue) == CFNumberGetTypeID() {
        value = (rawValue as! NSNumber).stringValue
    } else {
        value = str(el, kAXValueAttribute as String)
    }
    print(value.isEmpty ? labelText(el) : value)
    exit(0)

case "sel":
    guard let el = find(identifier: identifier) else {
        print("not found: \(identifier)")
        exit(1)
    }
    if let value = attr(el, kAXSelectedTextRangeAttribute as String),
       CFGetTypeID(value) == AXValueGetTypeID() {
        var range = CFRange()
        AXValueGetValue(value as! AXValue, .cfRange, &range)
        print("\(range.location)+\(range.length)")
    } else {
        print("-")
    }
    exit(0)

case "enabled":
    guard let el = find(identifier: identifier) else {
        print("not found: \(identifier)")
        exit(1)
    }
    print((attr(el, kAXEnabledAttribute as String) as? Bool).map { $0 ? "1" : "0" } ?? "-")
    exit(0)

case "text":
    guard args.count >= 4 else {
        print("usage: axfield <pid> text <substring>")
        exit(2)
    }
    let needle = args[3]
    var seen = false
    func scan(_ el: AXUIElement, _ depth: Int) {
        guard !seen, depth < 40 else { return }
        if str(el, kAXRoleAttribute as String) == kAXStaticTextRole as String,
           str(el, kAXValueAttribute as String).contains(needle) {
            seen = true
            return
        }
        for kid in children(el) { scan(kid, depth + 1) }
    }
    for root in roots where !seen { scan(root, 0) }
    print(seen ? "yes" : "no")
    exit(seen ? 0 : 1)

case "texts":
    // 全部静态文本（每行一条、截到 100 字符）——断言失败时用来看界面上到底写了什么。
    var values: [String] = []
    func collect(_ el: AXUIElement, _ depth: Int) {
        guard depth < 40 else { return }
        if str(el, kAXRoleAttribute as String) == kAXStaticTextRole as String {
            let value = str(el, kAXValueAttribute as String)
            if !value.isEmpty { values.append(String(value.prefix(100))) }
        }
        for kid in children(el) { collect(kid, depth + 1) }
    }
    for root in roots { collect(root, 0) }
    print(values.joined(separator: "\n"))
    exit(0)

case "focus":
    // 把键盘焦点移到元素上（输入框的编辑会话随之结束，它积压的撤销记录先落栈）。
    guard let el = find(identifier: identifier) else {
        print("not found: \(identifier)")
        exit(1)
    }
    let focused = setAttr(el, kAXFocusedAttribute as String, kCFBooleanTrue!)
    print("focus \(identifier): \(focused.rawValue)")
    exit(focused == .success ? 0 : 1)

case "tap":
    // 按标题完全相等找按钮：axpress 按子串找，会先撞上 help 里带同一个词的别的按钮
    // （能力页「已禁用 N」筛选片的 help 里就有"禁用"，确认框的「禁用」反而按不到）。
    var tapped: AXUIElement?
    func findButton(_ el: AXUIElement, _ depth: Int) {
        guard tapped == nil, depth < 40 else { return }
        if str(el, kAXRoleAttribute as String).contains("Button"), labelText(el) == identifier {
            tapped = el
            return
        }
        for kid in children(el) { findButton(kid, depth + 1) }
    }
    for root in roots where tapped == nil { findButton(root, 0) }
    guard let target = tapped else {
        print("not found: \(identifier)")
        exit(1)
    }
    // 标题先取：按下之后对话框就没了，届时再读是空的。
    let tappedTitle = labelText(target)
    let tappedCode = AXUIElementPerformAction(target, kAXPressAction as CFString)
    print("tap \(tappedTitle): \(tappedCode.rawValue)")
    exit(tappedCode == .success ? 0 : 1)

case "press":
    guard let el = find(identifier: identifier) else {
        print("not found: \(identifier)")
        exit(1)
    }
    let err = AXUIElementPerformAction(el, kAXPressAction as CFString)
    print("press \(identifier): \(err.rawValue)")
    exit(err == .success ? 0 : 1)

case "menu":
    guard args.count >= 5 else {
        print("usage: axfield <pid> menu <id> <item-title-substring>")
        exit(2)
    }
    let want = args[4]
    guard let owner = find(identifier: identifier) else {
        print("not found: \(identifier)")
        exit(1)
    }
    var item: AXUIElement?
    func walk(_ el: AXUIElement, _ depth: Int) {
        guard item == nil, depth < 12 else { return }
        if str(el, kAXRoleAttribute as String) == axMenuItemRole,
           labelText(el).contains(want) {
            item = el
            return
        }
        for kid in children(el) + (menuOf(el).map { [$0] } ?? []) {
            walk(kid, depth + 1)
        }
    }
    walk(owner, 0)
    guard let target = item else {
        print("menu item not found under \(identifier): \(want)")
        exit(1)
    }
    let err = AXUIElementPerformAction(target, kAXPressAction as CFString)
    print("menu \(identifier) → \(want): \(err.rawValue)")
    exit(err == .success ? 0 : 1)

case "set":
    guard args.count >= 5 else {
        print("usage: axfield <pid> set <id> <text>")
        exit(2)
    }
    let text = args[4]
    guard let el = find(identifier: identifier) else {
        print("not found: \(identifier)")
        exit(1)
    }
    let current = str(el, kAXValueAttribute as String)
    let length = (current as NSString).length
    // 先让元素成为第一响应者：NSTextField 系只在有 field editor 时支持选区与插入。
    _ = setAttr(el, kAXFocusedAttribute as String, kCFBooleanTrue!)
    // 先问"可不可设置"再写：安全输入框对选区 / 选中文本的写入**返回成功但静默忽略**
    //（2026-12-13 实测），只看错误码会误报"已键入"。
    var writable: DarwinBoolean = false
    let asks = AXUIElementIsAttributeSettable(el, kAXSelectedTextAttribute as CFString, &writable)
    let typedRoute = asks == .success && writable.boolValue
    if typedRoute {
        // 全选范围必须**精确**等于正文长度：给个超大范围让控件去钳，NSTextField 会直接拒绝
    //（插入落在原选区上），NSTextView 则报成功却什么都没改（2026-12-13 实测）。
    var whole = CFRange(location: 0, length: length)
        guard let fullRange = AXValueCreate(.cfRange, &whole) else {
            print("set \(identifier) failed: could not build a range value")
            exit(1)
        }
        _ = setAttr(el, kAXSelectedTextRangeAttribute as String, fullRange)
        if AXUIElementSetAttributeValue(el, kAXSelectedTextAttribute as CFString, text as CFTypeRef) == .success {
            print("set \(identifier): typed (\(text.count) chars)")
            exit(0)
        }
    }
    // 退路：直接写值。注意它不经过 field editor——SwiftUI 的绑定**不会**跟着变
    //（安全输入框就是这种情况），所以这里如实报告并返回 3，调用方别当成已键入。
    let direct = setAttr(el, kAXValueAttribute as String, text)
    if direct == .success {
        print("set \(identifier): value written directly (binding not updated; typed route unavailable)")
        exit(3)
    }
    print("set \(identifier) failed: value=\(direct.rawValue)")
    exit(1)

default:
    print("unknown command: \(command)")
    exit(2)
}
