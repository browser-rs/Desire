//
//  PageContextMenuModel.swift
//  Desire
//
//  右键菜单的条目表（v0.8.91 件 5）：给定目标（图片/链接/选区/页面空白处）给出
//  该出现哪些条目——纯数据，`PageContextMenu.show` 只负责把它变成 NSMenu 并执行
//  动作。条目带稳定 id（桥/无障碍走查/测试按 id 认条目），文案集中在 `title(for:)`。
//  纯 Foundation，进 tests/run.sh。
//

import Foundation

nonisolated enum PageContextMenuModel {

    /// 右键目标的纯数据描述（与 `PageContextMenu.Info` 同字段，不含屏幕坐标）。
    struct CampaignChoice: Equatable {
        var id: String
        var title: String
    }

    struct Info: Equatable {
        var imageUrl = ""
        var linkUrl = ""
        var linkText = ""
        var selection = ""
        var pageUrl = ""
        /// Available campaigns for "Add to Campaign…" dynamic submenu; empty hides it.
        var campaigns: [CampaignChoice] = []

        var hasImage: Bool { !imageUrl.isEmpty }
        var hasLink: Bool { !linkUrl.isEmpty }
        var hasSelection: Bool { !selection.isEmpty }
        /// 页面空白处：既不是图片/链接，也没有选区。
        var isPage: Bool { !hasImage && !hasLink && !hasSelection }
    }

    enum Entry: Equatable {
        case separator
        /// `submenu` 为 nil 是普通条目；非 nil 是子菜单（引擎列表由宿主按 `id` 生成时
        /// 可以留空数组占位——工具箱条目是动态的，宿主自己填）。
        case item(id: String, submenu: [Entry]? = nil)
    }

    /// 反向搜索引擎：id + 上传地址模板（%@ = 转义后的图片地址）。
    static let reverseEngines: [(id: String, template: String)] = [
        ("googleLens", "https://lens.google.com/uploadbyurl?url=%@"),
        ("bingVisual", "https://www.bing.com/images/search?q=imgurl:%@&view=detailv2&iss=sbi"),
        ("yandex", "https://yandex.com/images/search?rpt=imageview&url=%@"),
        ("saucenao", "https://saucenao.com/search.php?url=%@"),
    ]

    /// 图片/链接/选区同时命中时与注入脚本的优先级一致：图片 > 链接 > 选区 > 页面。
    static func entries(for info: Info) -> [Entry] {
        var target = info
        if target.hasImage {
            target.linkUrl = ""
            target.selection = ""
        } else if target.hasLink {
            target.selection = ""
        }
        if target.hasImage {
            var items: [Entry] = [
                .item(id: "image.edit"),
                .item(id: "image.agentFix"),
                .item(id: "image.reverseSearch",
                      submenu: reverseEngines.map { .item(id: "image.reverse.\($0.id)") }),
                .separator,
                .item(id: "image.openNewTab"),
                .item(id: "image.copyAddress"),
                .item(id: "image.copy"),
                .item(id: "image.saveAs"),
                .item(id: "image.share"),
                .item(id: "image.addToVideoPro"),
                // 素材互通（v0.8.91 件 10）：白板与贴屏；"发到手机"留在最后。
                .item(id: "image.addToWhiteboard"),
            ]
            if !target.campaigns.isEmpty {
                items.append(.item(id: "image.addToCampaign",
                    submenu: target.campaigns.map { .item(id: "image.addToCampaign.\($0.id)") }))
            }
            items.append(contentsOf: [
                .item(id: "image.pin"),
                .item(id: "image.sendToPhone"),
            ])
            return items
        }
        if target.hasLink {
            return [
                .item(id: "link.copyMarkdown"),
                .item(id: "link.openNewTab"),
                .item(id: "link.openNewWindow"),
                .item(id: "link.copyAddress"),
                .item(id: "link.share"),
                .item(id: "link.sendToPhone"),
            ]
        }
        if target.hasSelection {
            return [
                .item(id: "selection.copyMarkdown"),
                .item(id: "selection.search"),
                .item(id: "selection.translate"),
                .item(id: "selection.share"),
                .separator,
                .item(id: "selection.sendToPhone"),
                .separator,
                .item(id: "selection.toolbox"),
            ]
        }
        return [
            .item(id: "page.back"),
            .item(id: "page.forward"),
            .item(id: "page.reload"),
            .separator,
            .item(id: "page.share"),
            .item(id: "page.fullPagePNG"),
            .item(id: "page.fullPagePDF"),
            .item(id: "page.makeExplainer"),
            .item(id: "page.print"),
            .separator,
            .item(id: "page.inspect"),
        ]
    }

    /// 条目 → id 序列（跳过分隔线与子菜单内部；测试/走查用）。
    static func ids(for entries: [Entry]) -> [String] {
        entries.compactMap {
            if case .item(let id, _) = $0 { return id }
            return nil
        }
    }

    /// 条目文案。同一个 id 的文案只写在这里。
    static func title(for id: String) -> String {
        switch id {
        case "image.edit": String(localized: "Edit with Desire")
        case "image.agentFix": String(localized: "Ask Agent to Fix This Image")
        case "image.reverseSearch": String(localized: "Reverse Search")
        case "image.reverse.googleLens": "Google Lens"
        case "image.reverse.bingVisual": "Bing Visual"
        case "image.reverse.yandex": "Yandex"
        case "image.reverse.saucenao": "SauceNAO"
        case "image.openNewTab": String(localized: "Open Image in New Tab")
        case "image.copyAddress": String(localized: "Copy Image Address")
        case "image.copy": String(localized: "Copy Image")
        case "image.saveAs": String(localized: "Save Image As…")
        case "image.share": String(localized: "Share Image…")
        case "image.addToVideoPro": String(localized: "Add to VideoPro")
        case "image.addToWhiteboard": String(localized: "Add to Whiteboard")
        case "image.addToCampaign": String(localized: "Add to Campaign…")
        case "image.pin": String(localized: "Pin to Screen")
        case "image.sendToPhone": String(localized: "Send Image to Phone")
        case "link.copyMarkdown": String(localized: "Copy Link as Markdown")
        case "link.openNewTab": String(localized: "Open Link in New Tab")
        case "link.openNewWindow": String(localized: "Open Link in New Window")
        case "link.copyAddress": String(localized: "Copy Link Address")
        case "link.share": String(localized: "Share Link…")
        case "link.sendToPhone": String(localized: "Send Link to Phone")
        case "selection.copyMarkdown": String(localized: "Copy Selection as Markdown")
        case "selection.search": String(localized: "Search with Default Engine")
        case "selection.translate": String(localized: "Translate Selection")
        case "selection.share": String(localized: "Share Selection…")
        case "selection.sendToPhone": String(localized: "Send Selection to Phone")
        case "selection.toolbox": String(localized: "Use in Toolbox")
        case "page.back": String(localized: "Back")
        case "page.forward": String(localized: "Forward")
        case "page.reload": String(localized: "Reload")
        case "page.share": String(localized: "Share Page…")
        case "page.fullPagePNG": String(localized: "Full-Page Screenshot (PNG)")
        case "page.fullPagePDF": String(localized: "Full Page PDF…")
        case "page.makeExplainer": String(localized: "Explain This Page as Video…")
        case "page.print": String(localized: "Print…")
        case "page.inspect": String(localized: "Inspect Element")
        default: id
        }
    }
}
