import SwiftUI

/// 划词就地卡的拖动宿主：把拖动 offset 状态限制在这个小覆盖层里，避免每帧
/// 反向更新 SelectedTabContent 整棵大视图；手势使用固定命名坐标空间（对照
/// AgentBallOverlay 的 overlaySpace），卡片移动不会让 translation 自我抵消。
struct SelectionInPlaceCardDragContainer<Content: View>: View {
    let anchor: CGPoint
    let pageZoom: CGFloat
    let resetToken: Int
    let content: (_ onDragChanged: @escaping (CGSize) -> Void,
                  _ onDragEnded: @escaping (CGSize) -> Void) -> Content

    @State private var dragOffset: CGSize = .zero
    @State private var dragBaseOffset: CGSize = .zero

    init(anchor: CGPoint, pageZoom: CGFloat, resetToken: Int,
         @ViewBuilder content: @escaping (_ onDragChanged: @escaping (CGSize) -> Void,
                                          _ onDragEnded: @escaping (CGSize) -> Void) -> Content) {
        self.anchor = anchor
        self.pageZoom = pageZoom
        self.resetToken = resetToken
        self.content = content
    }

    private func basePosition(in size: CGSize) -> CGPoint {
        CGPoint(
            x: min(max(anchor.x * pageZoom, 8), max(size.width - 356, 8)),
            y: min(max(anchor.y * pageZoom + 10, 8), max(size.height - 336, 8)))
    }

    private func clampedOrigin(in size: CGSize, drag: CGSize) -> CGPoint {
        let base = basePosition(in: size)
        return CGPoint(
            x: min(max(base.x + drag.width, 8), max(size.width - 356, 8)),
            y: min(max(base.y + drag.height, 8), max(size.height - 336, 8)))
    }

    var body: some View {
        GeometryReader { geo in
            let base = basePosition(in: geo.size)
            let origin = clampedOrigin(in: geo.size, drag: dragOffset)
            content(
                { translation in
                    let proposed = CGSize(
                        width: dragBaseOffset.width + translation.width,
                        height: dragBaseOffset.height + translation.height)
                    let clamped = clampedOrigin(in: geo.size, drag: proposed)
                    var transaction = Transaction(animation: nil)
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        dragOffset = CGSize(
                            width: clamped.x - base.x,
                            height: clamped.y - base.y)
                    }
                },
                { _ in
                    dragBaseOffset = dragOffset
                }
            )
            .offset(x: origin.x, y: origin.y)
        }
        .coordinateSpace(.named(SelectionInPlaceCard.dragCoordinateSpace))
        .onChange(of: resetToken) { _, _ in
            dragOffset = .zero
            dragBaseOffset = .zero
        }
    }
}
