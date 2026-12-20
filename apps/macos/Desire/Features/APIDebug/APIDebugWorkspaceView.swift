import SwiftUI

/// Main right-side workspace: request editor above, response/stream pane below.
struct APIDebugWorkspaceView: View {
    @ObservedObject var store: APIDebugStore

    var body: some View {
        VSplitView {
            APIDebugRequestEditorView(store: store)
                .frame(minHeight: 160, idealHeight: 280, maxHeight: .infinity)
            APIDebugResponseView(store: store)
                .frame(maxWidth: .infinity, minHeight: 160, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
