import SwiftUI

/// 统一 Sheet 外框：窗口背景 + 标题头（图标/标题/副标题/操作/关闭）+ 可滚动内容 + 固定底栏。
///
/// 只负责版式，不触碰业务状态；调用方通过 `content`/`actions`/`footer` 填充，
/// 统一 `appAccent`、字号层级、分隔线和内边距，避免各弹窗各写一套。
struct DesireSheetScaffold<Content: View, Actions: View, Footer: View>: View {
    let icon: String
    let title: String
    var subtitle: String? = nil
    var titleIdentifier: String? = nil
    var accent: Color? = nil
    /// 可选的头部自定义图标视图（如 Web App 图标）；nil 时使用 `icon` 的 SF Symbol 底块。
    var leading: AnyView? = nil
    var width: CGFloat? = nil
    var height: CGFloat? = nil
    var minHeight: CGFloat? = nil
    var closeTitle: String? = nil
    var closeIsDefault: Bool = false
    var showsFooter: Bool = true
    /// true = 内容放进统一 ScrollView；false = 由调用方自行管理滚动/列表（书签/历史等面板）。
    var scrollsContent: Bool = true
    let content: Content
    let actions: Actions
    let footer: Footer

    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent: Color

    init(icon: String,
         title: String,
         subtitle: String? = nil,
         titleIdentifier: String? = nil,
         accent: Color? = nil,
         leading: AnyView? = nil,
         width: CGFloat? = nil,
         height: CGFloat? = nil,
         minHeight: CGFloat? = nil,
         closeTitle: String? = nil,
         closeIsDefault: Bool = false,
         showsFooter: Bool = true,
         scrollsContent: Bool = true,
         @ViewBuilder actions: () -> Actions,
         @ViewBuilder content: () -> Content,
         @ViewBuilder footer: () -> Footer) {
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
        self.titleIdentifier = titleIdentifier
        self.accent = accent
        self.leading = leading
        self.width = width
        self.height = height
        self.minHeight = minHeight
        self.closeTitle = closeTitle
        self.closeIsDefault = closeIsDefault
        self.showsFooter = showsFooter
        self.scrollsContent = scrollsContent
        self.actions = actions()
        self.content = content()
        self.footer = footer()
    }

    private var tint: Color { accent ?? appAccent }

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor).ignoresSafeArea()
            VStack(spacing: 0) {
                header
                Divider().opacity(0.5)
                if scrollsContent {
                    ScrollView {
                        content
                            .padding(.horizontal, 20)
                            .padding(.vertical, 14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    content
                        .padding(.horizontal, 20)
                        .padding(.vertical, 14)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                if showsFooter {
                    Divider().opacity(0.5)
                    footer
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                }
            }
        }
        .frame(width: width, height: height)
        .frame(minHeight: minHeight)
    }

    private var header: some View {
        HStack(spacing: 12) {
            if let leading {
                leading
                    .frame(width: 38, height: 38)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(tint.opacity(0.14))
                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(tint)
                }
                .frame(width: 38, height: 38)
            }

            VStack(alignment: .leading, spacing: 2) {
                if let titleIdentifier {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .lineLimit(1)
                        .accessibilityIdentifier(titleIdentifier)
                } else {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .lineLimit(1)
                }
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: 12)
            actions
            if let closeTitle {
                Button(closeTitle) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(closeIsDefault ? .defaultAction : .cancelAction)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }
}
