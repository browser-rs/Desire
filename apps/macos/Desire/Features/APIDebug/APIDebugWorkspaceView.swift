import SwiftUI

/// Main workspace: request tabs above a resizable request/response split.
struct APIDebugWorkspaceView: View {
    @ObservedObject var store: APIDebugStore

    var body: some View {
        VStack(spacing: 0) {
            APIDebugTabStripView(store: store)
            Divider().opacity(0.55)
            GeometryReader { geo in
                VSplitView {
                    APIDebugRequestEditorView(store: store)
                        .frame(minHeight: 190,
                               idealHeight: max(250, geo.size.height * 0.40),
                               maxHeight: max(260, geo.size.height * 0.46))
                    APIDebugResponseView(store: store)
                        .frame(maxWidth: .infinity, minHeight: 190, maxHeight: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(APIDebugDesign.panelBackground)
    }
}
