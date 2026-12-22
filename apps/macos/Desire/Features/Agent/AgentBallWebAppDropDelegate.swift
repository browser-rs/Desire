import SwiftUI
import UniformTypeIdentifiers

/// Live drag-reorder delegate for the floating ball Web Apps grid.
struct AgentBallWebAppDropDelegate: DropDelegate {
    let targetID: UUID
    let store: WebAppStore
    @Binding var draggingID: UUID?

    func dropEntered(info: DropInfo) {
        guard let draggingID, draggingID != targetID else { return }
        store.moveWebApp(draggingID, relativeTo: targetID)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        let active = draggingID
        draggingID = nil
        if active == nil,
           let provider = info.itemProviders(for: [.text]).first {
            provider.loadObject(ofClass: NSString.self) { reading, _ in
                guard let raw = reading as? String, let moving = UUID(uuidString: raw) else { return }
                Task { @MainActor in
                    store.moveWebApp(moving, relativeTo: targetID)
                }
            }
        }
        return true
    }
}
