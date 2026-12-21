import SwiftUI

/// 图标菜单按钮：与 `HoverIcon` 同一 28×28 命中区、悬停底色与动画，
/// 用于面板顶部工具条里需要下拉菜单的动作。
struct HoverMenu<Content: View>: View {
    let systemName: String
    var help: String = ""
    let menuContent: Content

    @State private var isHovering = false
    @Environment(\.isEnabled) private var isEnabled

    init(systemName: String, help: String = "",
         @ViewBuilder content: () -> Content) {
        self.systemName = systemName
        self.help = help
        self.menuContent = content()
    }

    var body: some View {
        Menu {
            menuContent
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 13))
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: .radiusButton)
                        .fill(isHovering && isEnabled
                              ? Color(nsColor: .controlBackgroundColor)
                              : Color.clear)
                )
                .contentShape(Rectangle())
                .animation(.hoverFast, value: isHovering)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(help)
        .accessibilityLabel(Text(help.isEmpty ? systemName : help))
        .onHover { isHovering = $0 }
    }
}
