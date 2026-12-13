// menupress — 列出 / 按下目标进程菜单栏里的菜单项。
//
// 用法：menupress <pid> list                       打印菜单栏第一层菜单里的全部菜单项
//       menupress <pid> press <标题1>|<标题2>|…    按下标题**完全等于**其中之一的菜单项
// 找不到：exit 1（可当"这一项存不存在"用）。
//
// 为什么存在：验收要驱动真实菜单项（例如「退出」与 ⌘Q 是同一项），而按坐标点菜单要
// 前台、按应用名发 AppleScript 会同时命中正式版。这里只走无障碍树：不碰坐标、光标和
// 前台，后台实例的菜单栏也读得到。界面文案随系统语言变，所以按标题匹配时把几种文案
// 都给上（调用方从字符串目录取）。
// 前提：调用方所在终端已授予「辅助功能」权限。
import ApplicationServices
import Foundation

let args = CommandLine.arguments
guard args.count >= 3, let pid = Int32(args[1]) else {
    print("usage: menupress <pid> list|press <title1>|<title2>|…")
    exit(2)
}
let app = AXUIElementCreateApplication(pid)

func attr(_ el: AXUIElement, _ key: String) -> CFTypeRef? {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, key as CFString, &v) == .success else { return nil }
    return v
}
func children(_ el: AXUIElement) -> [AXUIElement] {
    guard let raw = attr(el, kAXChildrenAttribute as String) else { return [] }
    return raw as! [AXUIElement]   // AXChildren 在菜单上恒为数组
}
func title(_ el: AXUIElement) -> String { (attr(el, kAXTitleAttribute as String) as? String) ?? "" }

// 结构：AXMenuBar → AXMenuBarItem（「Desire」「文件」…）→ AXMenu → AXMenuItem。
var items: [(path: String, element: AXUIElement)] = []
if let raw = attr(app, "AXMenuBar"), let bar = raw as! AXUIElement? {
    for top in children(bar) {
        for menu in children(top) {
            for item in children(menu) where !title(item).isEmpty {
                items.append(("\(title(top)) > \(title(item))", item))
            }
        }
    }
}
if args[2] == "list" {
    for (path, _) in items { print(path) }
    exit(0)
}
let wanted = Set((args.count > 3 ? args[3] : "").split(separator: "|").map(String.init))
guard let hit = items.first(where: { wanted.contains(title($0.element)) }) else {
    print("not found: \(wanted.sorted().joined(separator: " | "))")
    exit(1)
}
let code = AXUIElementPerformAction(hit.element, kAXPressAction as CFString)
print("press \(hit.path): \(code.rawValue)")
exit(code == .success ? 0 : 1)
