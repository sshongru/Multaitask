import SwiftUI

/// Draggable divider between two adjacent terminal columns.
struct VerticalDividerView: View {
    @ObservedObject var workspace: WorkspaceModel
    let dividerIndex: Int
    let totalWidth: CGFloat

    @State private var isDragging = false
    @State private var lastTranslation: CGFloat = 0

    var body: some View {
        Rectangle()
            .fill(isDragging ? Color.accentColor : Color(nsColor: .separatorColor))
            .frame(width: 4)
            .overlay(
                Rectangle()
                    .fill(Color.clear)
                    .frame(width: 12)
                    .contentShape(Rectangle())
            )
            .onHover { hovering in
                if hovering {
                    NSCursor.resizeLeftRight.push()
                } else {
                    NSCursor.pop()
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !isDragging {
                            isDragging = true
                            lastTranslation = 0
                        }
                        guard totalWidth > 0 else { return }
                        let incremental = value.translation.width - lastTranslation
                        lastTranslation = value.translation.width
                        workspace.adjustColumnWidths(dividerIndex: dividerIndex, delta: incremental / totalWidth)
                    }
                    .onEnded { _ in
                        isDragging = false
                        lastTranslation = 0
                    }
            )
    }
}
