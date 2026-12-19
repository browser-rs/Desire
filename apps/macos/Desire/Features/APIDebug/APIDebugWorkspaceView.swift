import SwiftUI

/// Main right-side workspace: request editor above, response/stream pane below.
struct APIDebugWorkspaceView: View {
    @ObservedObject var store: APIDebugStore

    var body: some View {
        VStack(spacing: 0) {
            APIDebugRequestEditorView(store: store)
                .frame(maxHeight: 318)
            Divider()
            APIDebugResponseView(store: store)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
