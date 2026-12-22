import SwiftUI

/// Colored method / protocol badge shared by the sidebar, tabs, history and AI rail.
struct APIDebugMethodBadge: View {
    let method: APIDebugMethod
    let protocolKind: APIDebugProtocol
    @Environment(\.appAccent) private var appAccent: Color
    var width: CGFloat = 32

    var body: some View {
        Text(verbatim: APIDebugDesign.methodLabel(method, protocolKind: protocolKind))
            .font(.system(size: 9, weight: .bold, design: .monospaced))
            .foregroundStyle(APIDebugDesign.methodColor(method, protocolKind: protocolKind, accent: appAccent))
            .frame(width: width, alignment: .leading)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
    }
}
